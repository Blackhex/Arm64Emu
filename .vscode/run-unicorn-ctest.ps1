[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('Release', 'Debug')]
    [string]$Backend,
    # Deterministic test seams; zero measures the host when the runner starts.
    [ValidateRange(0, 2147483647)]
    [int]$HostLogicalProcessors = 0,
    [ValidateRange(0, 9223372036854775807)]
    [long]$HostAvailableMemoryBytes = 0
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-NativeCTestAllocation {
    param(
        [int]$LogicalProcessors,
        [long]$AvailableMemoryBytes,
        [Parameter(Mandatory)][int]$TestCount,
        [Parameter(Mandatory)][long]$PerSlotEstimateBytes,
        [Parameter(Mandatory)][long]$LargestProcessBytes,
        [long]$ProcessLimitBytes = [long]3.5GB,
        [long]$CoordinatorReserveBytes = [long]512MB
    )

    # Reserve the largest measured native process once, then one measured slot estimate per further test:
    # parallel = min(logical processors, tests, 1 + floor((available - reserve - largest) / per-slot)).
    # The 3.5-GiB per-process limit and the available-memory tree limit stay the sampled guards.
    $remaining = $AvailableMemoryBytes - $CoordinatorReserveBytes - $LargestProcessBytes
    if ($remaining -lt 0) {
        throw "Available physical memory ($AvailableMemoryBytes bytes) cannot reserve the largest native test process estimate of $LargestProcessBytes bytes."
    }
    $memoryFit = 1 + [int][math]::Floor($remaining / $PerSlotEstimateBytes)
    $parallel = [math]::Min([math]::Min($LogicalProcessors, $TestCount), $memoryFit)
    if ($parallel -lt 1) { throw 'Native CTest parallelism requires at least one logical processor and test.' }
    return [pscustomobject][ordered]@{
        logical_processors = $LogicalProcessors
        available_physical_memory_bytes = $AvailableMemoryBytes
        test_count = $TestCount
        per_slot_estimate_bytes = $PerSlotEstimateBytes
        largest_process_estimate_bytes = $LargestProcessBytes
        memory_fit = $memoryFit
        parallel = $parallel
        process_limit_bytes = $ProcessLimitBytes
        coordinator_reserve_bytes = $CoordinatorReserveBytes
        tree_limit_bytes = $AvailableMemoryBytes
    }
}

function Get-NativeCTestEstimate {
    param([string]$Workspace)

    $relative = 'Qiling/tests/manifests/measurements.json'
    $path = Join-Path $Workspace $relative
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Missing measurement manifest: $relative." }
    $manifest = Get-Content -LiteralPath $path -Raw -Encoding utf8 | ConvertFrom-Json
    $estimate = if ($manifest.schema -eq 1 -and $null -ne $manifest.PSObject.Properties['worker_estimates']) {
        $manifest.worker_estimates.PSObject.Properties['native_ctest'] } else { $null }
    $values = @{}
    foreach ($field in @('bytes', 'largest_process_bytes')) {
        $value = if ($null -ne $estimate) { $estimate.Value.PSObject.Properties[$field] } else { $null }
        if ($null -eq $value -or ($value.Value -isnot [int] -and $value.Value -isnot [long]) -or $value.Value -le 0) {
            throw "Measurement manifest native_ctest estimate must have positive integer $($field): $relative."
        }
        $values[$field] = [long]$value.Value
    }
    return [pscustomobject]@{ bytes = $values.bytes; largest_process_bytes = $values.largest_process_bytes; source = $relative }
}

function Get-NativeCTestCount {
    param([string]$CTest, [string]$TestDirectory, [string]$Configuration)

    $listing = @(& $CTest --test-dir $TestDirectory -C $Configuration -N 2>&1)
    if ($LASTEXITCODE -ne 0) { throw "Unable to list native CTest tests: $($listing -join [Environment]::NewLine)" }
    $match = [regex]::Match(($listing -join "`n"), 'Total Tests:\s*(\d+)')
    if (-not $match.Success -or [int]$match.Groups[1].Value -lt 1) { throw 'Native CTest selection lists no tests.' }
    return [int]$match.Groups[1].Value
}

function Invoke-SampledProcess {
    param(
        [string]$Executable,
        [string[]]$Arguments,
        [string]$WorkingDirectory,
        [long]$ProcessLimitBytes,
        [long]$TreeLimitBytes
    )

    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $Executable
    $start.WorkingDirectory = $WorkingDirectory
    $start.UseShellExecute = $false
    foreach ($argument in $Arguments) { $start.ArgumentList.Add($argument) }
    $process = [Diagnostics.Process]::new()
    $process.StartInfo = $start
    $observed = [System.Collections.Generic.Dictionary[uint32, datetime]]::new()
    $samples = 0
    $peakProcess = [long]0
    $peakTree = [long]0
    $exceeded = $null
    $started = $false
    try {
        if (-not $process.Start()) { throw "Unable to start $Executable." }
        $started = $true
        $rootCreated = $process.StartTime.ToUniversalTime()
        while (-not $process.HasExited) {
            $snapshot = @(Get-CimInstance Win32_Process -ErrorAction Stop |
                Select-Object ProcessId, ParentProcessId, CreationDate, WorkingSetSize)
            $root = @($snapshot | Where-Object { $_.ProcessId -eq $process.Id })
            if ($root.Count -ne 1) {
                if ($process.HasExited) { break }
                throw "Unable to sample process $($process.Id)."
            }
            if ($root[0].CreationDate -isnot [datetime]) { throw 'Root process creation time is unavailable.' }
            $difference = $rootCreated.Ticks - $root[0].CreationDate.ToUniversalTime().Ticks
            if ($difference -lt 0 -or $difference -ge 10) { throw 'Root process identity changed during sampling.' }
            $owned = [System.Collections.Generic.Dictionary[uint32, datetime]]::new()
            $owned.Add([uint32]$process.Id, $root[0].CreationDate)
            foreach ($entry in $snapshot) {
                $id = [uint32]$entry.ProcessId
                if ($owned.ContainsKey($id) -or -not $observed.ContainsKey($id)) { continue }
                if ($entry.CreationDate -eq $observed[$id]) { $owned.Add($id, $entry.CreationDate) }
            }
            do {
                $changed = $false
                foreach ($entry in $snapshot) {
                    $id = [uint32]$entry.ProcessId
                    $parent = [uint32]$entry.ParentProcessId
                    if ($owned.ContainsKey($id) -or -not $owned.ContainsKey($parent)) { continue }
                    if ($entry.CreationDate -isnot [datetime]) { throw "Descendant $id has no creation time." }
                    if ($entry.CreationDate -lt $owned[$parent]) { continue }
                    $owned.Add($id, $entry.CreationDate)
                    $changed = $true
                }
            } while ($changed)
            foreach ($id in $owned.Keys) { $observed[$id] = $owned[$id] }
            $tree = [long]0
            foreach ($entry in $snapshot) {
                if (-not $owned.ContainsKey([uint32]$entry.ProcessId)) { continue }
                if ($null -eq $entry.WorkingSetSize) { throw "Resident size unavailable for process $($entry.ProcessId)." }
                $resident = [long]$entry.WorkingSetSize
                $tree += $resident
                $peakProcess = [math]::Max($peakProcess, $resident)
            }
            $peakTree = [math]::Max($peakTree, $tree)
            $samples++
            if ($null -eq $exceeded -and $peakProcess -gt $ProcessLimitBytes) {
                $exceeded = 'per-process-resident-limit'
            } elseif ($null -eq $exceeded -and $peakTree -gt $TreeLimitBytes) {
                $exceeded = 'process-tree-resident-limit'
            }
            [void]$process.WaitForExit(50)
        }
        $process.WaitForExit()
        return [pscustomobject]@{
            exit = $process.ExitCode
            samples = $samples
            peak_process_rss = $peakProcess
            peak_tree_rss = $peakTree
            limit_exceeded = $exceeded
        }
    } finally {
        if ($started -and -not $process.HasExited) { $process.WaitForExit() }
        $process.Dispose()
    }
}

$workspace = Split-Path -Parent $PSScriptRoot
# CTest comes from Visual Studio 2026 or newer, located with vswhere. Tests copy this script alone.
$ctestComponent = 'Microsoft.VisualStudio.Component.VC.CMake.Project'
$vswhere = if (${env:ProgramFiles(x86)}) {
    Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
} else {
    '%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe'
}
if (-not (Test-Path -LiteralPath $vswhere -PathType Leaf)) {
    throw "vswhere.exe was not found at $vswhere. Install Visual Studio Build Tools 2026 with $ctestComponent."
}
$foundCTest = @(& $vswhere -latest -products '*' -version '[18.0,)' -requires $ctestComponent `
    -find 'Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\ctest.exe' | Where-Object { $_ })
if ($LASTEXITCODE -ne 0 -or $foundCTest.Count -eq 0) {
    throw "No Visual Studio 2026 installation provides ctest.exe. Install Visual Studio Build Tools 2026 with $ctestComponent."
}
$ctest = $foundCTest[0]
$injected = @(($HostLogicalProcessors -gt 0), ($HostAvailableMemoryBytes -gt 0))
$hostResources = [ordered]@{
    logical_processors = $(if ($HostLogicalProcessors -gt 0) { $HostLogicalProcessors } else { [Environment]::ProcessorCount })
    available_physical_memory_bytes = $(if ($HostAvailableMemoryBytes -gt 0) { $HostAvailableMemoryBytes } else {
        [long](Get-CimInstance Win32_OperatingSystem -ErrorAction Stop).FreePhysicalMemory * 1KB })
    source = $(if ($injected -notcontains $false) { 'injected' } elseif ($injected -contains $true) { 'mixed' } else { 'measured' })
}
$estimate = Get-NativeCTestEstimate -Workspace $workspace
$testCount = Get-NativeCTestCount -CTest $ctest -TestDirectory (Join-Path $workspace 'build') -Configuration $Backend
$allocation = Get-NativeCTestAllocation -LogicalProcessors $hostResources.logical_processors `
    -AvailableMemoryBytes $hostResources.available_physical_memory_bytes -TestCount $testCount `
    -PerSlotEstimateBytes $estimate.bytes -LargestProcessBytes $estimate.largest_process_bytes
$runRoot = Join-Path $workspace ('build\test-runs\unicorn\' + $Backend + '-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($runRoot)
$ctestLog = Join-Path $runRoot 'ctest.log'
$receiptPath = Join-Path $runRoot 'native.json'
$ctestArguments = @('--test-dir', (Join-Path $workspace 'build'), '-C', $Backend, '--output-on-failure',
    '--parallel', [string]$allocation.parallel, '--timeout', '120', '--output-log', $ctestLog)
$watch = [Diagnostics.Stopwatch]::StartNew()
$result = $null
$failure = $null
Write-Warning 'Native CTest memory is sampled; instrumented test cases request a hard working-set cap. Descendant accounting remains incomplete, and observed threshold breaches are reported after CTest exits.'
Write-Host ("Native CTest parallelism {0} = min({1} logical processors, {2} tests, {3} slots: the largest {4}-byte process plus {5}-byte measured slots in {6} available bytes); tree limit {7} bytes." -f
    $allocation.parallel, $allocation.logical_processors, $allocation.test_count, $allocation.memory_fit,
    $allocation.largest_process_estimate_bytes, $allocation.per_slot_estimate_bytes,
    $allocation.available_physical_memory_bytes, $allocation.tree_limit_bytes)
$previousCap = [Environment]::GetEnvironmentVariable('ARM64EMU_CTEST_HARD_WORKING_SET')
try {
    $env:ARM64EMU_CTEST_HARD_WORKING_SET = '1'
    $result = Invoke-SampledProcess -Executable $ctest -WorkingDirectory $workspace -Arguments $ctestArguments `
        -ProcessLimitBytes ([long]3.5GB) -TreeLimitBytes ([long]$allocation.tree_limit_bytes)
} catch {
    $failure = $_.Exception.Message
    throw
} finally {
    [Environment]::SetEnvironmentVariable('ARM64EMU_CTEST_HARD_WORKING_SET', $previousCap)
    $exitCode = if ($null -eq $result -or $result.samples -eq 0 -or $null -ne $result.limit_exceeded) { 1 } else { $result.exit }
    $receipt = [ordered]@{
        schema = 1
        backend = $Backend
        exit = $exitCode
        outcome = $(if ($exitCode -eq 0) { 'passed' } else { 'failed' })
        wall_seconds = $watch.Elapsed.TotalSeconds
        host_resources = $hostResources
        estimate_source = $estimate.source
        test_count = $allocation.test_count
        allocation = $allocation
        ctest_arguments = $ctestArguments
        sample = $result
        error = $failure
        ctest_log = $ctestLog
        supervision = @{
            resident_memory_limits = 'sampled'
            descendant_exit_accounting = 'partial'
            native_case_hard_working_set_requested_bytes = [long]3GB
        }
    }
    $stream = [IO.File]::Open($receiptPath, [IO.FileMode]::CreateNew)
    try {
        $writer = [IO.StreamWriter]::new($stream, [Text.UTF8Encoding]::new($false))
        try { $writer.Write(($receipt | ConvertTo-Json -Depth 6)) } finally { $writer.Dispose() }
    } finally { $stream.Dispose() }
    Write-Host "Native CTest receipt: $receiptPath"
}
Write-Host ("Native CTest sampled {0} times; peak process RSS {1} bytes; peak tree RSS {2} bytes." -f
    $result.samples, $result.peak_process_rss, $result.peak_tree_rss)
if ($result.samples -eq 0) {
    Write-Error 'Native CTest completed without a resident-memory sample.' -ErrorAction Continue
    exit 1
}
if ($null -ne $result.limit_exceeded) {
    Write-Error "Observed native CTest resident threshold exceeded: $($result.limit_exceeded)." -ErrorAction Continue
    exit 1
}
exit $exitCode
