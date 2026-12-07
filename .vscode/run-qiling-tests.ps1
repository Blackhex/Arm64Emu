[CmdletBinding()]
param(
    [ValidateSet('Release', 'Debug')]
    [string]$Backend = 'Release',
    [ValidateSet('smoke', 'deep', 'certification')]
    [string]$Tier = 'deep',
    [string]$Domain,
    [string[]]$Node = @(),
    [switch]$LastFailed,
    [string]$PreviousRunRoot,
    # 'auto' (default) or an explicit narrower positive integer.
    [string]$WorkerBudget = 'auto',
    [ValidateSet('budget', 'logical')]
    [string]$FastWorkers = 'budget',
    # Deterministic test seams; zero measures the host when the controller starts.
    [ValidateRange(0, 2147483647)]
    [int]$HostLogicalProcessors = 0,
    [ValidateRange(0, 9223372036854775807)]
    [long]$HostAvailableMemoryBytes = 0,
    [switch]$PlanOnly,
    [switch]$Live,
    [switch]$AllowUnisolated,
    [string]$RunRoot,
    # 0 disables the whole-run wall bound (Smoke still caps at 300 seconds).
    [ValidateRange(0, 2147483647)]
    [int]$WallBoundSeconds = 21600,
    [string]$Distro = 'Ubuntu-24.04',
    [switch]$CleanEvidence,
    [string]$WindowsManifestPath,
    [string]$WslManifestPath,
    [string]$WindowsCapabilitiesPath,
    [string]$WslCapabilitiesPath,
    [string]$PlanPath,
    [string]$WorkspaceRoot = (Split-Path -Parent $PSScriptRoot)
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Fatal errors reach stderr as the bare message; Write-Error wraps it at the console width and adds ANSI decoration.
trap {
    [Console]::Error.Write($_.Exception.Message + "`n")
    exit 1
}

$evidenceRoot = Join-Path $WorkspaceRoot 'build/test-runs/qiling'
# Hard sampled guard; worker counts reserve the measured estimates from Get-Measurements instead.
$script:ProcessResidentLimitBytes = [int64]3.5GB
$script:CoordinatorReserveBytes = [int64]512MB
$script:MeasurementsRelativePath = 'Qiling/tests/manifests/measurements.json'
$script:Measurements = $null
$script:PreviousReceiptPath = $null
$script:PreparedRunRoot = $null
$script:CertificationEnvironment = $null
$script:VerifiedFixtures = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)

function Get-Measurements {
    if ($null -ne $script:Measurements) { return $script:Measurements }
    $relative = $script:MeasurementsRelativePath
    $path = Join-Path $WorkspaceRoot $relative
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Missing measurement manifest: $relative." }
    $manifest = Read-JsonObject -Path $path
    if ($null -eq $manifest -or ($manifest.schema -isnot [int] -and $manifest.schema -isnot [long]) -or $manifest.schema -ne 1 -or
        $manifest.nodes -isnot [array] -or $null -eq $manifest.PSObject.Properties['worker_estimates']) {
        throw "Invalid measurement manifest schema: $relative."
    }
    $estimates = [ordered]@{}
    foreach ($kind in @('heavy', 'fast', 'native_ctest')) {
        $estimate = $manifest.worker_estimates.PSObject.Properties[$kind]
        $bytes = if ($null -ne $estimate) { $estimate.Value.PSObject.Properties['bytes'] } else { $null }
        if ($null -eq $bytes -or ($bytes.Value -isnot [int] -and $bytes.Value -isnot [long]) -or $bytes.Value -le 0) {
            throw "Measurement manifest $kind estimate must have positive integer bytes: $relative."
        }
        $estimates[$kind] = [int64]$bytes.Value
    }
    $script:Measurements = [pscustomobject]@{ source = $relative; manifest = $manifest; estimates = [pscustomobject]$estimates }
    return $script:Measurements
}

function Get-HostResources {
    param([int]$LogicalProcessors, [long]$AvailableMemoryBytes)

    $injected = @(($LogicalProcessors -gt 0), ($AvailableMemoryBytes -gt 0))
    $source = if ($injected -notcontains $false) { 'injected' } elseif ($injected -contains $true) { 'mixed' } else { 'measured' }
    if ($LogicalProcessors -le 0) { $LogicalProcessors = [Environment]::ProcessorCount }
    if ($AvailableMemoryBytes -le 0) {
        $AvailableMemoryBytes = [int64](Get-CimInstance Win32_OperatingSystem -ErrorAction Stop).FreePhysicalMemory * 1KB
    }
    if ($LogicalProcessors -le 0 -or $AvailableMemoryBytes -le 0) { throw 'Unable to measure logical processors and available physical memory.' }
    return [pscustomobject][ordered]@{
        logical_processors = $LogicalProcessors
        available_physical_memory_bytes = $AvailableMemoryBytes
        source = $source
    }
}

# Measured once at launch: the sampled process-tree limit is the available physical memory.
$script:HostResources = Get-HostResources -LogicalProcessors $HostLogicalProcessors -AvailableMemoryBytes $HostAvailableMemoryBytes
$script:ProcessTreeResidentLimitBytes = [int64]$script:HostResources.available_physical_memory_bytes

if ($Domain -and -not $Domain.StartsWith('domain_', [StringComparison]::Ordinal)) {
    $Domain = "domain_$Domain"
}
if ($Tier -eq 'smoke' -and ($WallBoundSeconds -eq 0 -or $WallBoundSeconds -gt 300)) {
    $WallBoundSeconds = 300
}
$script:WallBoundDisabled = $WallBoundSeconds -eq 0
if ($script:WallBoundDisabled) {
    # Every deadline computation multiplies by 1000 into an Int32; about 23 days keeps that in range.
    $WallBoundSeconds = 2000000
}

function Get-DirectoryBytes {
    param([string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) {
        return 0
    }
    $files = @(Get-ChildItem -LiteralPath $Path -Recurse -Force -File)
    if ($files.Count -eq 0) {
        return 0
    }
    return [int64](($files | Measure-Object -Property Length -Sum).Sum)
}

function Format-DirectoryAge {
    param([datetime]$Timestamp)

    $age = [DateTime]::UtcNow - $Timestamp.ToUniversalTime()
    return '{0:0}d {1:00}h {2:00}m' -f [math]::Floor($age.TotalDays), $age.Hours, $age.Minutes
}

function Test-ReparsePoint {
    param([System.IO.FileSystemInfo]$Item)

    return [bool]($Item.Attributes -band [IO.FileAttributes]::ReparsePoint)
}

function Remove-TreeWithoutFollowing {
    param([string]$Path)

    # Like the lane's _remove_tree: unlink nested reparse points instead of following them; clear read-only bits.
    $directory = [IO.DirectoryInfo]::new($Path)
    foreach ($entry in $directory.EnumerateFileSystemInfos()) {
        if ($entry.Attributes -band [IO.FileAttributes]::ReadOnly) {
            $entry.Attributes = $entry.Attributes -band (-bnot [IO.FileAttributes]::ReadOnly)
        }
        if ($entry -is [IO.DirectoryInfo]) {
            if (Test-ReparsePoint -Item $entry) { [IO.Directory]::Delete($entry.FullName, $false) }
            else { Remove-TreeWithoutFollowing -Path $entry.FullName }
        } else {
            [IO.File]::Delete($entry.FullName)
        }
    }
    if ($directory.Attributes -band [IO.FileAttributes]::ReadOnly) {
        $directory.Attributes = $directory.Attributes -band (-bnot [IO.FileAttributes]::ReadOnly)
    }
    [IO.Directory]::Delete($directory.FullName, $false)
}

function Test-RetainedMemberAlive {
    param([object]$Member)

    $process = Get-Process -Id ([int]$Member.pid) -ErrorAction SilentlyContinue
    if ($null -eq $process) { return $false }
    if ($null -eq $Member.creation_ticks) { return $true }
    try {
        # A reused PID has a different creation FILETIME; 10 ticks (1 us) mirrors the lane's tolerance.
        return [math]::Abs($process.StartTime.ToFileTimeUtc() - [int64]$Member.creation_ticks) -lt 10
    } catch {
        return $true
    }
}

function Get-RecordedPhaseRoots {
    param([string]$RunRoot)

    # Only roots a lane attempt under this run root recorded as its own; unrecorded qlp-* roots may be live.
    $base = [IO.Path]::GetFullPath((Join-Path $WorkspaceRoot 'build/qlp')).TrimEnd('\', '/')
    $guards = @($base, (Split-Path -Parent $base)) | ForEach-Object { Get-Item -LiteralPath $_ -Force -ErrorAction SilentlyContinue }
    if (@($guards).Count -ne 2 -or @($guards | Where-Object { Test-ReparsePoint -Item $_ }).Count -gt 0) { return @() }
    $roots = [ordered]@{}
    foreach ($owner in @(Get-ChildItem -LiteralPath $RunRoot -Recurse -Force -File -Filter 'pytest-temp-roots.json')) {
        if ($owner.Directory.Parent.Name -ne 'attempts') { continue }
        # A record of the wrong shape is skipped whole, so none of its roots are cleaned and other runs still are.
        $recordRoots = [ordered]@{}
        try {
            $record = Get-Content -LiteralPath $owner.FullName -Raw | ConvertFrom-Json
            if ($record -isnot [System.Management.Automation.PSCustomObject] -or $null -eq $record.PSObject.Properties['owner_attempt'] -or
                $record.owner_attempt -isnot [string] -or -not $record.owner_attempt -or
                $null -eq $record.PSObject.Properties['phases'] -or $record.phases -isnot [System.Management.Automation.PSCustomObject] -or
                -not [string]::Equals([IO.Path]::GetFullPath($record.owner_attempt).TrimEnd('\', '/'),
                    $owner.Directory.FullName.TrimEnd('\', '/'), [StringComparison]::OrdinalIgnoreCase)) { continue }
            foreach ($phase in $record.phases.PSObject.Properties) {
                if ($phase.Value -isnot [System.Management.Automation.PSCustomObject] -or $null -eq $phase.Value.PSObject.Properties['root'] -or
                    $phase.Value.root -isnot [string] -or -not $phase.Value.root) {
                    throw 'malformed phase temp ownership record'
                }
                $path = [IO.Path]::GetFullPath($phase.Value.root).TrimEnd('\', '/')
                if (-not [string]::Equals((Split-Path -Parent $path), $base, [StringComparison]::OrdinalIgnoreCase) -or
                    -not (Split-Path -Leaf $path).StartsWith('qlp-', [StringComparison]::Ordinal)) { continue }
                $item = Get-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
                if ($null -eq $item -or $item -isnot [IO.DirectoryInfo] -or (Test-ReparsePoint -Item $item)) { continue }
                $recordRoots[$path.ToLowerInvariant()] = $item
            }
        } catch {
            continue
        }
        foreach ($key in $recordRoots.Keys) { $roots[$key] = $recordRoots[$key] }
    }
    return @($roots.Values)
}

function Get-PhaseRootRetention {
    param([IO.DirectoryInfo]$Root)

    $retained = Join-Path $Root.FullName 'retained.json'
    if (-not (Test-Path -LiteralPath $retained -PathType Leaf)) { return $null }
    try { $members = @((Get-Content -LiteralPath $retained -Raw | ConvertFrom-Json).members) } catch { return 'unreadable retained.json' }
    if ($members.Count -eq 0) { return 'unreadable retained.json' }
    foreach ($member in $members) {
        if ($member -isnot [System.Management.Automation.PSCustomObject] -or $null -eq $member.PSObject.Properties['pid'] -or
            $null -eq $member.PSObject.Properties['creation_ticks'] -or
            ($member.pid -isnot [int] -and $member.pid -isnot [long]) -or $member.pid -lt 0 -or $member.pid -gt [int]::MaxValue -or
            ($null -ne $member.creation_ticks -and $member.creation_ticks -isnot [int] -and $member.creation_ticks -isnot [long])) {
            return 'unreadable retained.json'
        }
    }
    foreach ($member in $members) {
        if (Test-RetainedMemberAlive -Member $member) { return 'live retained member' }
    }
    return $null
}

function Invoke-CleanEvidence {
    if (-not (Test-Path -LiteralPath $evidenceRoot)) {
        Write-Host 'No retained Qiling pytest evidence roots were found under build/test-runs/qiling.'
        return
    }
    $directories = Get-ChildItem -LiteralPath $evidenceRoot -Directory | Sort-Object LastWriteTimeUtc
    if (-not $directories) {
        Write-Host 'No retained Qiling pytest evidence roots were found under build/test-runs/qiling.'
        return
    }
    $plan = foreach ($directory in $directories) {
        $bytes = Get-DirectoryBytes -Path $directory.FullName
        Write-Host ($directory.FullName + ' age=' + (Format-DirectoryAge -Timestamp $directory.LastWriteTimeUtc) + ' size=' + $bytes + 'B')
        $phaseRoots = foreach ($root in (Get-RecordedPhaseRoots -RunRoot $directory.FullName)) {
            $kept = Get-PhaseRootRetention -Root $root
            $line = '  phase temp root ' + $root.FullName + ' age=' + (Format-DirectoryAge -Timestamp $root.LastWriteTimeUtc) +
                ' size=' + (Get-DirectoryBytes -Path $root.FullName) + 'B'
            if ($kept) {
                # The lane's next-start sweep reclaims it once its recorded members have exited; never stop them here.
                Write-Host ($line + ' kept: ' + $kept)
            } else {
                Write-Host $line
                $root
            }
        }
        [pscustomobject]@{ run_root = $directory; phase_roots = @($phaseRoots) }
    }
    foreach ($entry in $plan) {
        foreach ($root in $entry.phase_roots) {
            Remove-TreeWithoutFollowing -Path $root.FullName
        }
        Remove-Item -LiteralPath $entry.run_root.FullName -Recurse -Force
    }
}

function Read-JsonObject {
    param([string]$Path)

    if (-not $Path) {
        return $null
    }
    return Get-Content -LiteralPath $Path -Raw -Encoding utf8 | ConvertFrom-Json
}

function Get-ManifestItems {
    param(
        [object]$Document,
        [string]$Label
    )

    if ($null -eq $Document) {
        return @()
    }
    if ($Document.schema -ne 1) {
        throw "$Label manifest schema must be 1."
    }
    $seen = New-Object 'System.Collections.Generic.HashSet[string]'
    $items = @()
    foreach ($item in @($Document.items)) {
        if (-not $item.node_id) {
            throw "$Label manifest contains a node without node_id."
        }
        if (-not $seen.Add([string]$item.node_id)) {
            throw "$Label manifest contains a duplicate node_id: $($item.node_id)"
        }
        $elfProperty = $item.PSObject.Properties['requires_elf']
        if ($null -eq $elfProperty -or $elfProperty.Value -isnot [bool]) {
            throw "$Label manifest item $($item.node_id) requires a boolean requires_elf field."
        }
        $fixtureProperty = $item.PSObject.Properties['fixtures']
        if ($null -eq $fixtureProperty -or $fixtureProperty.Value -isnot [array]) {
            throw "$Label manifest item $($item.node_id) requires a fixtures array."
        }
        $fixtures = @($fixtureProperty.Value)
        $fixtureNames = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        foreach ($fixture in $fixtures) {
            if ($fixture -isnot [string] -or -not $fixture -or $fixture.Trim() -cne $fixture -or
                -not $fixtureNames.Add($fixture)) {
                throw "$Label manifest item $($item.node_id) has invalid fixtures."
            }
        }
        $optionalProperty = $item.PSObject.Properties['optional_capabilities']
        $optionalCapabilities = @()
        if ($null -ne $optionalProperty) {
            if ($optionalProperty.Value -isnot [array]) {
                throw "$Label manifest item $($item.node_id) requires an optional_capabilities array."
            }
            $optionalCapabilities = @($optionalProperty.Value)
            $capabilityNames = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
            foreach ($capability in $optionalCapabilities) {
                if ($capability -isnot [string] -or $capability -cnotin @(
                    'requires_directory_symlink', 'requires_directory_junction'
                ) -or -not $capabilityNames.Add($capability)) {
                    throw "$Label manifest item $($item.node_id) has invalid optional_capabilities."
                }
            }
        }
        $workloadProperty = $item.PSObject.Properties['workload_rows']
        $workloadRows = 0
        if ($null -ne $workloadProperty) {
            if (($workloadProperty.Value -isnot [int] -and $workloadProperty.Value -isnot [long]) -or
                $workloadProperty.Value -lt 1 -or $workloadProperty.Value -gt [int]::MaxValue) {
                throw "$Label manifest item $($item.node_id) has invalid workload_rows."
            }
            $workloadRows = [int]$workloadProperty.Value
        }
        $items += [pscustomobject]@{
            node_id = [string]$item.node_id
            cost = [string]$item.cost
            host = [string]$item.host
            domain = [string]$item.domain
            tier = [string]$item.tier
            fixtures = $fixtures
            optional_capabilities = $optionalCapabilities
            requires_r2 = [bool]($item.PSObject.Properties.Name -contains 'requires_r2' -and $item.requires_r2)
            requires_elf = $elfProperty.Value
            workload_rows = $workloadRows
        }
    }
    return $items
}

function Get-Capabilities {
    param([object]$Document)

    if ($null -eq $Document) {
        return [pscustomobject]@{ requires_r2 = $false }
    }
    if ($Document.schema -ne 1) {
        throw 'Capability schema must be 1.'
    }
    return [pscustomobject]@{ requires_r2 = [bool]$Document.requires_r2 }
}

function Test-TierSelection {
    param([string]$SelectedTier, [object]$Item)

    if ($Item.tier -eq 'explicit_only') {
        return $Node.Count -gt 0
    }
    switch ($SelectedTier) {
        'smoke' {
            if ($Item.tier -eq 'certification') {
                return $false
            }
            return ($Item.cost -eq 'fast' -or $Item.tier -eq 'smoke')
        }
        'deep' {
            return $Item.tier -ne 'certification'
        }
        'certification' {
            return $true
        }
        default {
            throw "Unknown tier: $SelectedTier"
        }
    }
}

function Resolve-WorkerBudget {
    param([string]$Value)

    if ($Value -ceq 'auto') { return $null }
    $parsed = 0
    if ($Value -cnotmatch '^[0-9]+$' -or -not [int]::TryParse($Value, [ref]$parsed) -or $parsed -le 0) {
        throw "WorkerBudget must be 'auto' or a positive integer."
    }
    return $parsed
}

function Get-MemoryWorkerFit {
    param([int64]$AvailableBytes, [int64]$PerWorkerBytes, [int64]$ReservedBytes = 0)

    $remaining = $AvailableBytes - $script:CoordinatorReserveBytes - $ReservedBytes
    if ($remaining -lt $PerWorkerBytes) { return 0 }
    return [int][math]::Floor($remaining / $PerWorkerBytes)
}

function New-Allocation {
    param(
        [object[]]$WindowsSelected,
        [string]$WorkerBudget,
        [object]$Resources
    )

    # Every worker count is min(logical processors, measured per-worker estimates fitting in available memory).
    $budget = Resolve-WorkerBudget -Value $WorkerBudget
    $allocation = [ordered]@{ windows = [ordered]@{
        fast_workers = 0; heavy_workers = 0; heavy_memory_fit = 0; fast_memory_fit = 0
        fast_worker_limit = 0; heavy_wave_size = 100; heavy_worker_estimate_bytes = $null; fast_worker_estimate_bytes = $null
    } }
    if ($WindowsSelected.Count -eq 0) {
        return [pscustomobject]$allocation
    }
    $estimates = (Get-Measurements).estimates
    $logical = [int]$Resources.logical_processors
    $available = [int64]$Resources.available_physical_memory_bytes
    $heavyFit = Get-MemoryWorkerFit -AvailableBytes $available -PerWorkerBytes $estimates.heavy
    $fastFit = Get-MemoryWorkerFit -AvailableBytes $available -PerWorkerBytes $estimates.fast
    $heavyLimit = [math]::Min($logical, $heavyFit)
    $fastLimit = [math]::Min($logical, $fastFit)
    $allocation.windows.heavy_memory_fit = $heavyFit
    $allocation.windows.fast_memory_fit = $fastFit
    $allocation.windows.heavy_worker_estimate_bytes = $estimates.heavy
    $allocation.windows.fast_worker_estimate_bytes = $estimates.fast
    if ($fastLimit -lt 1) { throw 'Available physical memory cannot reserve one fast worker beside the coordinator reserve.' }
    $hasHeavy = @($WindowsSelected | Where-Object { $_.cost -ne 'fast' }).Count -gt 0
    if ($FastWorkers -eq 'logical') {
        $allocation.windows.fast_workers = 'logical'
        $allocation.windows.fast_worker_limit = $fastLimit
        if ($hasHeavy) {
            $allocation.windows.heavy_workers = if ($null -eq $budget) { $heavyLimit } else { [math]::Min($budget, $heavyLimit) }
        }
    } else {
        if ($hasHeavy -and ($null -eq $budget -or $budget -gt 1)) { $allocation.windows.heavy_workers = [math]::Min(1, $heavyLimit) }
        $fast = $fastLimit
        if ($null -ne $budget) { $fast = [math]::Min($fast, $budget - $allocation.windows.heavy_workers) }
        $allocation.windows.fast_workers = $fast
        $allocation.windows.fast_worker_limit = $fast
    }
    if ($hasHeavy -and $allocation.windows.heavy_workers -lt 1) {
        throw "Available physical memory ($available bytes) cannot reserve one heavy worker of $($estimates.heavy) estimated bytes beside the coordinator reserve."
    }
    $allocation.windows.heavy_wave_size = [math]::Max(100, 50 * [int]$allocation.windows.heavy_workers)

    return [pscustomobject]$allocation
}

function Get-HeavyDurationPriority {
    param([object[]]$Selected, [object[]]$Collected)

    $measurements = Get-Measurements
    $relative = $measurements.source
    $manifest = $measurements.manifest
    $collectedCost = [System.Collections.Generic.Dictionary[string, string]]::new([StringComparer]::Ordinal)
    foreach ($item in $Collected) { $collectedCost[[string]$item.node_id] = [string]$item.cost }
    $heavy = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($item in $Selected) { if ($item.cost -ne 'fast') { [void]$heavy.Add([string]$item.node_id) } }
    $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $measured = [System.Collections.Generic.List[object]]::new()
    foreach ($entry in $manifest.nodes) {
        $nodeId = $entry.node_id
        if ($nodeId -isnot [string] -or -not $nodeId -or -not $seen.Add($nodeId)) {
            throw "Invalid or duplicate measurement manifest node: $nodeId."
        }
        $seconds = $entry.measured_seconds
        foreach ($field in @('measured_seconds', 'peak_resident_bytes')) {
            $values = $entry.PSObject.Properties[$field]
            foreach ($measuredBackend in @('Release', 'Debug')) {
                $value = if ($null -ne $values -and $null -ne $values.Value) { $values.Value.PSObject.Properties[$measuredBackend] } else { $null }
                if ($null -eq $value -or ($value.Value -isnot [double] -and $value.Value -isnot [int] -and $value.Value -isnot [long]) -or
                    $value.Value -le 0) {
                    throw "Measurement manifest node $nodeId lacks positive $measuredBackend $field."
                }
            }
        }
        if ($collectedCost.ContainsKey($nodeId) -and $collectedCost[$nodeId] -ceq 'fast') {
            throw "Measurement manifest node $nodeId is fast in the current collection."
        }
        if ($heavy.Contains($nodeId)) {
            $measured.Add([pscustomobject]@{ node_id = $nodeId; seconds = [double]$seconds.$Backend })
        }
    }
    $ordered = [System.Collections.Generic.List[object]]::new($measured)
    $ordered.Sort([Comparison[object]] {
        param($left, $right)
        $bySeconds = $right.seconds.CompareTo($left.seconds)
        if ($bySeconds -ne 0) { return $bySeconds }
        return [string]::CompareOrdinal($left.node_id, $right.node_id)
    })
    return [pscustomobject]@{ source = $relative; node_ids = @($ordered | ForEach-Object { $_.node_id }) }
}

function Get-MeasuredHeavyPriority {
    param([object[]]$Selected, [object[]]$Collected = @())

    if (-not $Selected -or @($Selected | Where-Object { $_.cost -ne 'fast' }).Count -eq 0) {
        return [pscustomobject]@{ source = $null; node_ids = @() }
    }
    if ($Tier -ne 'smoke') { return Get-HeavyDurationPriority -Selected $Selected -Collected $Collected }
    $relative = 'Qiling/tests/manifests/local-smoke.json'
    $manifestPath = Join-Path $WorkspaceRoot $relative
    $manifest = Read-JsonObject -Path $manifestPath
    if ($null -eq $manifest -or $manifest.schema -ne 1) { throw 'Missing or invalid exact Smoke manifest.' }
    $heavy = @{}
    foreach ($item in $Selected) {
        if ($item.cost -ne 'fast') { $heavy[[string]$item.node_id] = $true }
    }
    $measured = @()
    foreach ($entry in @($manifest.nodes)) {
        if (-not $heavy.ContainsKey([string]$entry.node_id) -or
            -not ($entry.PSObject.Properties.Name -contains 'measured_seconds')) { continue }
        if ($null -ne $entry.measured_seconds.PSObject.Properties[$Backend]) {
            $seconds = [double]$entry.measured_seconds.$Backend
            if ($seconds -gt 0) { $measured += [pscustomobject]@{ node_id = [string]$entry.node_id; seconds = $seconds } }
        }
    }
    return [pscustomobject]@{ source = $relative; node_ids = @($measured |
        Sort-Object -Property @{ Expression = 'seconds'; Descending = $true }, node_id | ForEach-Object { $_.node_id }) }
}

function Get-SelectedPlan {
    param(
        [object[]]$WindowsItems,
        [object]$WindowsCapabilities
    )

    $selected = New-Object 'System.Collections.Generic.List[object]'
    $excluded = New-Object 'System.Collections.Generic.List[object]'
    $windowsSelected = New-Object 'System.Collections.Generic.List[object]'

    foreach ($item in @($WindowsItems)) {
        if ($Node.Count -gt 0 -and $Node -notcontains $item.node_id) {
            continue
        }
        if ($Node.Count -gt 0 -and $item.requires_elf) {
            throw "Exact node $($item.node_id) requires unsupported ELF loading."
        }
        if ($Domain -and $item.domain -ne $Domain) {
            continue
        }
        if (-not (Test-TierSelection -SelectedTier $Tier -Item $item)) {
            continue
        }
        if ($item.requires_elf) {
            $excluded.Add([pscustomobject]@{ node_id = $item.node_id; reason = 'unsupported_elf' })
            continue
        }
        if ($item.requires_r2 -and -not $WindowsCapabilities.requires_r2) {
            throw "requires_r2 node has no capable Windows host: $($item.node_id)"
        }

        switch ($item.host) {
            'windows' { }
            'linux' {
                throw "Non-Windows host classification is unsupported: $($item.node_id)"
            }
            'neutral' { }
            default {
                throw "unsupported host classification: $($item.host)"
            }
        }

        $record = [pscustomobject]@{
            node_id = $item.node_id
            lane = 'windows'
            cost = $item.cost
            host = $item.host
            domain = $item.domain
            tier = $item.tier
            fixtures = $item.fixtures
            optional_capabilities = $item.optional_capabilities
            requires_r2 = $item.requires_r2
            requires_elf = $item.requires_elf
            workload_rows = $item.workload_rows
        }
        $selected.Add($record)
        $windowsSelected.Add($record)
    }

    if ($Node.Count -gt 0) {
        $plannedIds = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        foreach ($record in $selected) { [void]$plannedIds.Add([string]$record.node_id) }
        $missing = @($Node | Where-Object { -not $plannedIds.Contains([string]$_) })
        if ($missing.Count -gt 0) {
            throw ('Exact node IDs missing from the current supported selection: ' + ($missing -join ', '))
        }
    }

    $allocation = New-Allocation -WindowsSelected $windowsSelected.ToArray() -WorkerBudget $WorkerBudget `
        -Resources $script:HostResources
    $budget = Resolve-WorkerBudget -Value $WorkerBudget
    $priority = Get-MeasuredHeavyPriority -Selected $windowsSelected.ToArray() -Collected @($WindowsItems)
    return [pscustomobject]@{
        schema = 1
        backend = $Backend
        tier = $Tier
        domain = $Domain
        last_failed = [bool]$LastFailed
        previous_receipt = $script:PreviousReceiptPath
        worker_budget = $(if ($null -eq $budget) { 'auto' } else { $budget })
        fast_workers_policy = $FastWorkers
        host_resources = $script:HostResources
        resource_limits = [ordered]@{
            process_resident_limit_bytes = $script:ProcessResidentLimitBytes
            tree_resident_limit_bytes = $script:ProcessTreeResidentLimitBytes
            coordinator_reserve_bytes = $script:CoordinatorReserveBytes
            heavy_worker_estimate_bytes = $allocation.windows.heavy_worker_estimate_bytes
            fast_worker_estimate_bytes = $allocation.windows.fast_worker_estimate_bytes
            estimates_source = $(if ($null -ne $allocation.windows.heavy_worker_estimate_bytes) { $script:MeasurementsRelativePath } else { $null })
        }
        wall_bound_seconds = $(if ($script:WallBoundDisabled) { 0 } else { $WallBoundSeconds })
        wall_bound = $(if ($script:WallBoundDisabled) { 'disabled' } else { 'enforced' })
        selected = $selected.ToArray()
        excluded = $excluded.ToArray()
        lanes = [ordered]@{
            windows = [ordered]@{
                selected_node_ids = @($windowsSelected | ForEach-Object { $_.node_id })
                fast_workers = $allocation.windows.fast_workers
                heavy_workers = $allocation.windows.heavy_workers
                heavy_memory_fit = $allocation.windows.heavy_memory_fit
                fast_memory_fit = $allocation.windows.fast_memory_fit
                fast_worker_limit = $allocation.windows.fast_worker_limit
                heavy_wave_size = $allocation.windows.heavy_wave_size
                heavy_first = @($priority.node_ids)
                heavy_first_source = $priority.source
            }
        }
    }
}

function Write-NewJson {
    param([string]$Path, [object]$Value)

    $stream = [System.IO.File]::Open($Path, [System.IO.FileMode]::CreateNew)
    try {
        $writer = [System.IO.StreamWriter]::new($stream, [System.Text.UTF8Encoding]::new($false))
        try { $writer.Write(($Value | ConvertTo-Json -Depth 20)) } finally { $writer.Dispose() }
    } finally { $stream.Dispose() }
}

function Invoke-LoggedProcess {
    param([string]$Executable, [string[]]$Arguments, [string]$WorkingDirectory,
          [hashtable]$Environment, [string]$Root, [string]$Prefix)

    function Open-PublishedFile {
        param([string]$Path)

        # Share delete: a publisher's os.replace keeps the newly renamed file open with DELETE access until it closes it.
        return [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read,
            [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
    }

    function Read-PublishedBytes {
        param([string]$Path)

        # Published authority files are immutable once renamed into place, but another process may briefly hold the new
        # name. Tolerate access-denied/sharing/lock violations (5/32/33) for a bounded interval, then re-raise.
        $settleSeconds = Get-Variable -Name PublishedReadSettleSeconds -Scope Script -ValueOnly -ErrorAction SilentlyContinue
        if ($null -eq $settleSeconds) { $settleSeconds = 2.0 }
        $settle = [Diagnostics.Stopwatch]::StartNew()
        while ($true) {
            try {
                $stream = Open-PublishedFile -Path $Path
                try {
                    $buffer = [IO.MemoryStream]::new()
                    $stream.CopyTo($buffer)
                    return , $buffer.ToArray()
                } finally { $stream.Dispose() }
            } catch {
                $failure = $_.Exception
                while ($failure -is [Management.Automation.MethodInvocationException] -and $null -ne $failure.InnerException) {
                    $failure = $failure.InnerException
                }
                $code = $failure.HResult -band 0xFFFF
                if (-not ($failure -is [UnauthorizedAccessException] -or $failure -is [IO.IOException]) -or
                    $failure -is [IO.FileNotFoundException] -or $failure -is [IO.DirectoryNotFoundException] -or
                    $code -notin @(5, 32, 33) -or $settle.Elapsed.TotalSeconds -ge $settleSeconds) { throw }
            }
            Start-Sleep -Milliseconds 10
        }
    }

    function Get-Sha256Hex {
        param([byte[]]$Bytes)

        return [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($Bytes))
    }

    function Get-LatestMemberInventories {
        $directory = Join-Path $authorityRoot 'retained'
        if (-not (Test-Path -LiteralPath $directory)) { return @() }
        foreach ($announcement in Get-ChildItem -LiteralPath $directory -Filter '*.stream.json') {
            $streamId = $announcement.Name.Substring(0, $announcement.Name.Length - '.stream.json'.Length)
            if ($streamId -cnotmatch '^[0-9a-f]{32}$') { throw 'Invalid retained inventory stream announcement.' }
            $stream = Get-Item -LiteralPath (Join-Path $authorityRoot "inventories\$streamId")
            $manifestPath = Join-Path $stream.FullName 'stream.json'
            $manifestBytes = Read-PublishedBytes -Path $manifestPath
            $manifest = [Text.Encoding]::UTF8.GetString($manifestBytes) | ConvertFrom-Json
            if (($manifest.schema -isnot [int] -and $manifest.schema -isnot [long]) -or $manifest.schema -ne 1 -or
                $manifest.kind -cne 'partial-native-inventory-stream' -or
                $manifest.stream_id -cne $stream.Name -or $manifest.scope_id -isnot [string] -or
                -not $manifest.scope_id -or $manifest.run_id -isnot [string] -or -not $manifest.run_id -or
                $manifest.job -isnot [string] -or -not $manifest.job -or
                ($manifest.producer_pid -isnot [int] -and $manifest.producer_pid -isnot [long]) -or
                $manifest.producer_pid -le 0 -or
                ($manifest.producer_creation_ticks -isnot [int] -and $manifest.producer_creation_ticks -isnot [long]) -or
                $manifest.producer_creation_ticks -le 0) {
                throw 'Invalid inventory stream declaration.'
            }
            if ($manifest.scope_id -cne $scopeId) { continue }
            $manifestDigest = Get-Sha256Hex -Bytes $manifestBytes
            if ((Get-Sha256Hex -Bytes (Read-PublishedBytes -Path $announcement.FullName)) -cne $manifestDigest) {
                throw 'Retained inventory announcement does not match its immutable stream.'
            }
            if (-not $inventoryReadStates.ContainsKey($stream.Name)) {
                $inventoryReadStates.Add($stream.Name, [pscustomobject]@{
                    manifest_digest = $manifestDigest; generation = 0; digest = $null; payload = $null
                    signatures = [Collections.Generic.Dictionary[string, string]]::new([StringComparer]::Ordinal)
                })
            }
            $state = $inventoryReadStates[$stream.Name]
            if ($state.manifest_digest -cne $manifestDigest) { throw 'Immutable inventory declaration changed.' }
            $generations = @(
                foreach ($file in Get-ChildItem -LiteralPath $stream.FullName -Filter '*.members.json') {
                    if ($file.Name -cnotmatch '^([0-9]{8})-([0-9a-f]{64})\.members\.json$' -or
                        [int]$Matches[1] -lt 1) { throw 'Invalid inventory generation filename.' }
                    [pscustomobject]@{ generation = [int]$Matches[1]; digest = $Matches[2]; file = $file }
                }
            ) | Sort-Object generation
            if (@($generations).Count -lt $state.generation) { throw 'Inventory generation chain was truncated.' }
            $expected = 1
            foreach ($entry in $generations) {
                if ($entry.generation -ne $expected++) { throw 'Inventory generation chain is missing or duplicate.' }
                $file = $entry.file
                $signature = '{0}:{1}' -f $file.Length, $file.LastWriteTimeUtc.Ticks
                if ($entry.generation -le $state.generation) {
                    if (-not $state.signatures.ContainsKey($file.FullName) -or
                        $state.signatures[$file.FullName] -cne $signature) { throw 'Immutable inventory generation changed.' }
                    continue
                }
                # Hash and parse the same bytes.
                $inventoryBytes = Read-PublishedBytes -Path $file.FullName
                $digest = (Get-Sha256Hex -Bytes $inventoryBytes).ToLowerInvariant()
                if ($digest -cne $entry.digest) { throw 'Inventory generation digest does not match its filename.' }
                $inventory = [Text.Encoding]::UTF8.GetString($inventoryBytes) | ConvertFrom-Json
                if (($inventory.schema -isnot [int] -and $inventory.schema -isnot [long]) -or $inventory.schema -ne 1 -or
                    $inventory.kind -cne $manifest.kind -or $inventory.stream_id -cne $stream.Name -or
                    ($inventory.generation -isnot [int] -and $inventory.generation -isnot [long]) -or
                    $inventory.generation -ne $entry.generation -or $inventory.previous_sha256 -cne $state.digest -or
                    $inventory.scope_id -cne $manifest.scope_id -or $inventory.run_id -cne $manifest.run_id -or
                    $inventory.job -cne $manifest.job -or $inventory.producer_pid -ne $manifest.producer_pid -or
                    $inventory.producer_creation_ticks -ne $manifest.producer_creation_ticks -or
                    $inventory.policy -cne 'partial-native-non-killing' -or
                    ($null -ne $inventory.kill_on_close -and ($inventory.kill_on_close -isnot [bool] -or $inventory.kill_on_close)) -or
                    $inventory.members -isnot [array]) {
                    throw 'Inventory generation has foreign or unsupported stream metadata.'
                }
                foreach ($member in $inventory.members) {
                    if ($member.pid -le 0 -or $member.scope_id -cne $scopeId -or $member.run_id -cne $manifest.run_id -or
                        $member.authority -cnotin @('observation-only', 'captured-before-resume') -or
                        $member.state -cnotin @('live', 'unknown', 'exited', 'exit-unobserved') -or
                        ($member.state -cne 'exited' -and $null -ne $member.exit_code)) {
                        throw 'Inventory generation contains invalid member state or authority.'
                    }
                }
                $state.generation = $entry.generation; $state.digest = $digest; $state.payload = $inventory
                $state.signatures[$file.FullName] = $signature
            }
            if ($null -ne $state.payload) {
                $last = @($generations)[-1].file
                if ((Get-Sha256Hex -Bytes (Read-PublishedBytes -Path $last.FullName)).ToLowerInvariant() -cne $state.digest) {
                    throw 'Latest immutable inventory digest changed.'
                }
                $state.payload
            }
        }
    }

    function Get-CapturedAuthorities {
        @(
            if (Test-Path -LiteralPath (Join-Path $authorityRoot 'captures')) {
                foreach ($file in Get-ChildItem -LiteralPath (Join-Path $authorityRoot 'captures') -Filter '*.json') {
                    $capture = [Text.Encoding]::UTF8.GetString((Read-PublishedBytes -Path $file.FullName)) | ConvertFrom-Json
                    if ($capture.schema -eq 1 -and $capture.scope_id -ceq $scopeId -and
                        $capture.authority -ceq 'captured-before-resume' -and $capture.membership_readback -eq $true) {
                        $capture
                    }
                }
            }
        )
    }

    function Set-CapturedAuthority {
        param([object]$Record, [object[]]$Captures)

        foreach ($capture in $Captures) {
            $tickDifference = $Record.creation_ticks - [int64]$capture.creation_ticks
            if ($Record.pid -eq $capture.pid -and $tickDifference -ge -9 -and $tickDifference -le 9 -and
                $Record.image -eq $capture.image -and $Record.argv -ceq $capture.command_line) {
                $Record.authority = 'captured-before-resume'
                $Record.classification = 'controlled-process'
                return
            }
            $creatorDifference = $Record.creation_ticks - [int64]$capture.creator.creation_ticks
            if ($Record.pid -eq $capture.creator.pid -and $creatorDifference -ge -9 -and
                $creatorDifference -le 9 -and $Record.image -eq $capture.creator.image -and
                $Record.argv -ceq $capture.creator_command_line) {
                $Record.authority = 'captured-python-creator'
                $Record.classification = 'controlled-python-process'
                return
            }
        }
    }

    function Update-ObservedPolicy {
        $captures = @(Get-CapturedAuthorities)
        $reported = @(
            foreach ($inventory in @(Get-LatestMemberInventories)) {
                if ($inventory.kill_on_close -ne $false) { continue }
                foreach ($member in $inventory.members) {
                    if ($member.authority -ceq 'observation-only' -and
                        $member.disposition -ceq 'retained-untouched' -and
                        $member.state -cin @('live', 'unknown')) { $member }
                }
            }
        )
        if ($reported.Count -gt 0) {
            $latest = if ($process.HasExited) {
                @(Get-CimInstance Win32_Process |
                    Select-Object ProcessId, ParentProcessId, CreationDate, WorkingSetSize, ExecutablePath, CommandLine)
            } else { $snapshot }
            foreach ($member in $reported) {
                $entry = @($latest | Where-Object ProcessId -eq $member.pid)
                if ($entry.Count -ne 1 -or $null -eq $member.creation_ticks) { continue }
                $tickDifference = $entry[0].CreationDate.ToFileTimeUtc() - [int64]$member.creation_ticks
                if ($tickDifference -lt -9 -or $tickDifference -gt 9 -or $entry[0].ExecutablePath -ne $member.image) { continue }
                $identity = '{0}:{1}' -f $member.pid, $entry[0].CreationDate.ToFileTimeUtc()
                if ($observedRecords.ContainsKey([uint32]$member.pid)) { continue }
                $record = [pscustomobject]@{
                    pid = [uint32]$member.pid; created = $member.created; creation_ticks = [int64]$member.creation_ticks
                    image = $entry[0].ExecutablePath; argv = $entry[0].CommandLine; state = 'live'; exit_code = $null
                    rss = [int64]$entry[0].WorkingSetSize; peak_rss = [int64]$entry[0].WorkingSetSize
                    authority = 'observation-only'; classification = 'unclassified-native'
                    disposition = 'retained-untouched'; qualification = $null; scope_id = $scopeId
                }
                $memberRecords.Add($identity, $record)
                $observedRecords[[uint32]$member.pid] = $record
                $observed[[uint32]$member.pid] = $entry[0].CreationDate
            }
        }
        $qualified = @($reported | Where-Object {
            $_.classification -ceq 'installed-msvc-compiler-helper' -and $_.state -ceq 'live' -and
            $null -eq $_.exit_code -and $null -ne $_.qualification
        })
        foreach ($record in $memberRecords.Values) {
            if ($record.pid -eq $process.Id) {
                $record.authority = 'controlled-root'
                $record.classification = 'controlled-process'
                if ($process.HasExited) {
                    $record.state = 'exited'; $record.exit_code = $process.ExitCode
                    $record.disposition = 'observed-exit'
                }
                continue
            }
            Set-CapturedAuthority -Record $record -Captures $captures
            if ($record.authority -cne 'observation-only' -or $record.state -cnotin @('live', 'unknown')) { continue }
            $record.disposition = 'retained-untouched'
            $record.classification = 'unclassified-native'
            $record.qualification = $null
            foreach ($member in $qualified) {
                $tickDifference = $record.creation_ticks - [int64]$member.creation_ticks
                if ($record.pid -ne $member.pid -or $tickDifference -lt -9 -or $tickDifference -gt 9 -or
                    $record.image -ne $member.image -or @($member.argv).Count -ne 1 -or
                    $record.argv.Trim().Trim('"') -ne [string]$member.argv[0]) { continue }
                $proof = $member.qualification
                if ($proof.kind -cne 'installed-msvc-compiler-helper' -or
                    $proof.helper_creation_ticks -ne $member.creation_ticks -or
                    $proof.helper_image -ne $record.image -or $proof.captured_tool.scope_id -cne $scopeId -or
                    -not (Test-HelperBuildProvenance -Proof $proof -Image $record.image) -or
                    (Get-FileHash -LiteralPath $record.image -Algorithm SHA256).Hash -ne $proof.helper_sha256) { continue }
                $record.classification = 'installed-msvc-compiler-helper'
                $record.qualification = $proof
                break
            }
        }
    }

    function Test-HelperBuildProvenance {
        param([object]$Proof, [string]$Image)

        if ((Test-Path -LiteralPath $Proof.build_manifest -PathType Leaf) -and
            (Get-FileHash -LiteralPath $Proof.build_manifest -Algorithm SHA256).Hash -eq $Proof.build_manifest_sha256) {
            return $true
        }
        # A test may delete its private build at teardown; its worker retained a snapshot in this scope's authority root.
        $names = @($Proof.PSObject.Properties.Name)
        if ($Proof.provenance_source -cne 'node-teardown-snapshot' -or
            $names -cnotcontains 'builder_snapshot' -or $names -cnotcontains 'builder_snapshot_sha256' -or
            $Proof.builder_snapshot -isnot [string] -or $Proof.builder_snapshot_sha256 -isnot [string]) { return $false }
        $path = $Proof.builder_snapshot
        $tool = $Proof.captured_tool
        $directory = [IO.Path]::GetFullPath((Join-Path $authorityRoot 'builder-provenance'))
        $jobDigest = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData(
            [Text.Encoding]::UTF8.GetBytes([string]$tool.job))).Substring(0, 16).ToLowerInvariant()
        if (-not [IO.Path]::IsPathFullyQualified($path) -or [IO.Path]::GetFullPath($path) -cne $path -or
            -not [string]::Equals([IO.Path]::GetDirectoryName($path), $directory, [StringComparison]::OrdinalIgnoreCase) -or
            [IO.Path]::GetFileName($path) -cne ('{0}-{1}-{2}.json' -f $tool.pid, $tool.creation_ticks, $jobDigest)) {
            return $false
        }
        $item = Get-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
        if ($null -eq $item -or $item.PSIsContainer -or
            ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { return $false }
        # Hash and parse the same bytes.
        $bytes = Read-PublishedBytes -Path $path
        if ([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)) -ne $Proof.builder_snapshot_sha256) {
            return $false
        }
        # A malformed snapshot or proof is unverifiable provenance, not a supervision failure.
        try {
            $snapshot = [Text.Encoding]::UTF8.GetString($bytes) | ConvertFrom-Json
            $fields = @($snapshot.PSObject.Properties.Name)
            foreach ($name in @('schema', 'kind', 'scope_id', 'run_id', 'job', 'pid', 'creation_ticks', 'creator',
                                'script', 'builder_sha256', 'manifests')) {
                if ($fields -cnotcontains $name) { return $false }
            }
            if ($snapshot.schema -ne 1 -or $snapshot.kind -cne 'builder-provenance' -or $snapshot.scope_id -cne $scopeId -or
                $snapshot.run_id -cne $tool.run_id -or $snapshot.job -cne $tool.job -or $snapshot.pid -ne $tool.pid -or
                $snapshot.creation_ticks -ne $tool.creation_ticks -or $snapshot.creator.pid -ne $tool.creator.pid -or
                $snapshot.creator.creation_ticks -ne $tool.creator.creation_ticks -or
                $snapshot.script -cne $Proof.builder_script -or $snapshot.builder_sha256 -cne $Proof.builder_sha256) {
                return $false
            }
            foreach ($manifest in @($snapshot.manifests)) {
                if ($manifest.path -cne $Proof.build_manifest -or $manifest.sha256 -ne $Proof.build_manifest_sha256 -or
                    $manifest.toolset_directory -ne $Proof.toolset_directory -or
                    $manifest.toolset_version -cne $Proof.toolset_version) { continue }
                foreach ($compiler in @($manifest.tools)) {
                    if ($compiler.role -ceq $Proof.compiler_role -and $compiler.path -eq $Proof.compiler_image -and
                        ($null -eq $compiler.sha256 -or $compiler.sha256 -eq $Proof.compiler_sha256) -and
                        (Join-Path (Split-Path -Parent $compiler.path) 'vctip.exe') -eq $Image) { return $true }
                }
            }
        } catch { return $false }
        return $false
    }

    function Write-MemberInventory {
        param([string]$Path)
        if (-not $inventoryPublications.Add($Path)) { return }
        Write-NewJson -Path $Path -Value @{
            schema = 1; scope_id = $scopeId; root_pid = $(if ($started) { $process.Id } else { $null })
            policy = 'partial-native-non-killing'; members = @($memberRecords.Values)
        }
    }

    function Stop-KnownRoot {
        if (-not $started -or $stopState.root_attempted) { return }
        $stopState.root_attempted = $true
        $stopped = $false
        if (-not $process.HasExited) {
            if ($null -ne $rootRecord -and $process.StartTime.ToFileTimeUtc() -ne $rootRecord.creation_ticks) {
                throw 'Controlled root creation identity changed before cleanup.'
            }
            try { $process.Kill(); $stopped = $true } catch [InvalidOperationException] {
                if (-not $process.HasExited) { throw }
            }
            if (-not $process.WaitForExit(5000)) { throw "Controlled root $($process.Id) did not stop." }
        }
        if ($null -ne $rootRecord) {
            $rootRecord.state = 'exited'; $rootRecord.exit_code = $process.ExitCode
            $rootRecord.disposition = if ($stopped) { 'stopped-authorized' } else { 'observed-exit' }
        }
    }

    function Stop-ObservedDescendants {
        param([System.Collections.Generic.Dictionary[uint32, datetime]]$Observed, [uint32]$RootId)

        $survived = $false
        foreach ($id in $Observed.Keys) {
            if ($id -eq $RootId -or $observedRecords[$id].state -cin $terminalStates) { continue }
            $child = $null
            try {
                $opened = Open-ObservedDescendant -Id $id -Expected $Observed[$id]
                if ($null -eq $opened) { continue }
                $child = $opened.process
                $created = $opened.created
                # WMI truncates creation times to microseconds; Process.StartTime retains 100 ns ticks.
                $tickDifference = $created.ToUniversalTime().Ticks - $Observed[$id].ToUniversalTime().Ticks
                if ($tickDifference -lt 0 -or $tickDifference -ge 10) {
                    $observedRecords[$id].state = 'identity-replaced'
                    $observedRecords[$id].exit_code = $null
                    $observedRecords[$id].disposition = 'observed-identity-mismatch'
                    continue
                }
                $record = $observedRecords[$id]
                $record.creation_ticks = $created.ToFileTimeUtc()
                if ($record.authority -ceq 'observation-only') {
                    if ($record.state -ceq 'unknown') { $record.state = 'live' }
                    $record.disposition = 'retained-untouched'
                    continue
                }
                if (-not $child.HasExited) {
                    $survived = $true
                    $record.disposition = 'stopping-authorized'
                    try {
                        $child.Kill()
                    } catch [InvalidOperationException] {
                        if (-not $child.HasExited) { throw }
                    }
                    if (-not $child.WaitForExit(5000)) { throw "Unable to stop observed descendant $id." }
                    $record.disposition = 'stopped-authorized'
                }
                $record.state = 'exited'; $record.exit_code = $child.ExitCode
            } catch {
                $cleanupErrors.Add("descendant ${id}: $($_.Exception.Message)")
            } finally {
                if ($null -ne $child) { $child.Dispose() }
            }
        }
        return $survived
    }

    function Add-DrainingDescendants {
        param([System.Collections.Generic.Dictionary[uint32, datetime]]$Observed, [uint32]$RootId,
              [System.Collections.Generic.Dictionary[string, System.Diagnostics.Process]]$Draining)

        foreach ($id in $Observed.Keys) {
            if ($id -eq $RootId -or $observedRecords[$id].state -cin $terminalStates) { continue }
            $identity = '{0}:{1}' -f $id, $Observed[$id].ToUniversalTime().Ticks
            if ($Draining.ContainsKey($identity)) { continue }
            # An observation-only member that stayed unopenable through a settle is retained until teardown.
            if ($observedRecords[$id].authority -ceq 'observation-only' -and
                $observedRecords[$id].state -ceq 'unknown') { continue }
            $opened = Open-ObservedDescendant -Id $id -Expected $Observed[$id]
            if ($null -eq $opened) { continue }
            $child = $opened.process
            try {
                $created = $opened.created
                $tickDifference = $created.ToUniversalTime().Ticks - $Observed[$id].ToUniversalTime().Ticks
                if ($tickDifference -lt 0 -or $tickDifference -ge 10) {
                    $observedRecords[$id].state = 'identity-replaced'
                    $observedRecords[$id].exit_code = $null
                    $observedRecords[$id].disposition = 'observed-identity-mismatch'
                    continue
                }
                $observedRecords[$id].creation_ticks = $created.ToFileTimeUtc()
                $Draining.Add($identity, $child)
                $child = $null
            } finally {
                if ($null -ne $child) { $child.Dispose() }
            }
        }
    }

    function Open-ObservedDescendant {
        param([uint32]$Id, [datetime]$Expected)

        # Windows denies opening or identifying a process during its final exit; settle as windows_job.py does.
        $settle = [Diagnostics.Stopwatch]::StartNew()
        while ($true) {
            try {
                $child = [Diagnostics.Process]::GetProcessById([int]$Id)
            } catch [ArgumentException] {
                $observedRecords[$Id].state = 'exit-unobserved'
                $observedRecords[$Id].exit_code = $null
                $observedRecords[$Id].disposition = 'observed-absence'
                return $null
            }
            $created = $null
            $unreadable = 'open'
            try {
                $handle = $child.Handle
                if ($null -ne $handle -and $handle -ne [IntPtr]::Zero) {
                    $unreadable = 'identify'
                    $created = $child.StartTime
                }
            } catch [InvalidOperationException], [ComponentModel.Win32Exception] {
                $created = $null
            }
            if ($null -ne $created) { return [pscustomobject]@{ process = $child; created = $created } }
            $remaining = [math]::Min($identitySettleSeconds - $settle.Elapsed.TotalSeconds, [math]::Min(
                $WallBoundSeconds - $watch.Elapsed.TotalSeconds,
                $WallBoundSeconds - $script:LiveStopwatch.Elapsed.TotalSeconds))
            if ($remaining -le 0) { break }
            $child.Dispose()
            Start-Sleep -Milliseconds ([int][math]::Min(50, [math]::Ceiling($remaining * 1000)))
        }
        try {
            $exited = $false
            try { $exited = $child.HasExited -eq $true } catch [InvalidOperationException], [ComponentModel.Win32Exception] { }
            if ($exited) { return $null }
            $record = $observedRecords[$Id]
            # An unopenable process may be an unrelated successor of a reused PID; WMI still reports its creation time.
            $current = @(Get-CimInstance Win32_Process | Where-Object ProcessId -eq $Id)
            if ($current.Count -eq 0) {
                $record.state = 'exit-unobserved'; $record.exit_code = $null; $record.disposition = 'observed-absence'
                return $null
            }
            if ($current.Count -eq 1 -and $current[0].CreationDate -is [datetime]) {
                $tickDifference = $current[0].CreationDate.ToUniversalTime().Ticks - $Expected.ToUniversalTime().Ticks
                if ($tickDifference -lt 0 -or $tickDifference -ge 10) {
                    $record.state = 'identity-replaced'; $record.exit_code = $null
                    $record.disposition = 'observed-identity-mismatch'
                    return $null
                }
            }
            if ($record.authority -cne 'observation-only') {
                throw "Unable to $unreadable observed descendant $Id for teardown."
            }
            # Retained untouched; end-of-phase retained-member classification decides the outcome.
            $record.state = 'unknown'; $record.exit_code = $null; $record.disposition = 'retained-untouched'
            return $null
        } finally {
            $child.Dispose()
        }
    }

    function Get-DrainingDescendantFailure {
        param([System.Collections.Generic.Dictionary[string, System.Diagnostics.Process]]$Draining,
              [datetime]$RootExitTime)

        foreach ($child in $Draining.Values) {
            if ($child.HasExited) {
                # HasExited reports the exit code before the handle signals; ExitTime is unset (and cached) until then.
                $remaining = [math]::Min($WallBoundSeconds - $watch.Elapsed.TotalSeconds,
                    $WallBoundSeconds - $script:LiveStopwatch.Elapsed.TotalSeconds)
                if (-not $child.WaitForExit([int][math]::Max(0, [math]::Ceiling($remaining * 1000)))) {
                    return "Observed descendant $($child.Id) did not finish exiting during teardown."
                }
                $observedRecords[[uint32]$child.Id].state = 'exited'
                $observedRecords[[uint32]$child.Id].exit_code = $child.ExitCode
                if ($child.ExitTime.ToUniversalTime().Ticks -le $RootExitTime.ToUniversalTime().Ticks) { continue }
                $exitCode = $child.ExitCode
                if ($null -eq $exitCode) {
                    return "Unable to determine the exit code of observed descendant $($child.Id) during teardown."
                }
                if ($exitCode -ne 0) {
                    return "Observed descendant $($child.Id) exited with code $exitCode during teardown."
                }
            }
        }
        return $null
    }

    function Complete-LogCopies {
        if ($null -eq $outputCopy -or $null -eq $errorCopy) { return }
        $copies = [Threading.Tasks.Task]::WhenAll([Threading.Tasks.Task[]]@($outputCopy, $errorCopy))
        try {
            while (-not $copies.IsCompleted) {
                $remaining = [math]::Min($WallBoundSeconds - $watch.Elapsed.TotalSeconds,
                    $WallBoundSeconds - $script:LiveStopwatch.Elapsed.TotalSeconds)
                if ($remaining -le 0) {
                    $logIo.deadline_reached = $true
                    break
                }
                try { [void]$copies.Wait([int][math]::Min(250, [math]::Ceiling($remaining * 1000))) } catch {
                    if (-not $copies.IsCompleted) { throw }
                }
                if ($copies.IsCompleted) { break }
                $tree = [int64]0
                foreach ($entry in @(Get-CimInstance Win32_Process)) {
                    $id = [uint32]$entry.ProcessId
                    if (-not $observed.ContainsKey($id) -or $entry.CreationDate -ne $observed[$id]) { continue }
                    $resident = [int64]$entry.WorkingSetSize
                    $tree += $resident
                    $logIo.peak_process_rss = [math]::Max($logIo.peak_process_rss, $resident)
                    $observedRecords[$id].rss = $resident
                    $observedRecords[$id].peak_rss = [math]::Max([int64]$observedRecords[$id].peak_rss, $resident)
                }
                $logIo.peak_tree_rss = [math]::Max($logIo.peak_tree_rss, $tree)
                if ($logIo.peak_process_rss -gt $script:ProcessResidentLimitBytes) {
                    $logIo.failure = 'per-process-resident-limit'; break
                }
                if ($logIo.peak_tree_rss -gt $script:ProcessTreeResidentLimitBytes) {
                    $logIo.failure = 'process-tree-resident-limit'; break
                }
            }
        } catch {
            $logIo.errors.Add($_.Exception.Message)
        } finally {
            if (-not $copies.IsCompleted) {
                $logIo.truncated = $true
                $ioCancellation.Cancel()
                foreach ($stream in @($process.StandardOutput.BaseStream, $process.StandardError.BaseStream)) {
                    try { $stream.Dispose() } catch { $logIo.errors.Add($_.Exception.Message) }
                }
                try { [void]$copies.Wait(1000) } catch {
                    if (-not $copies.IsCompleted) { $logIo.errors.Add($_.Exception.Message) }
                }
            }
            $logIo.copy_tasks_completed = $copies.IsCompleted
            $logIo.stdout = $outputCopy.Status.ToString(); $logIo.stderr = $errorCopy.Status.ToString()
            $logIo.complete = $outputCopy.Status -eq 'RanToCompletion' -and $errorCopy.Status -eq 'RanToCompletion'
            if (-not $logIo.complete) { $logIo.truncated = $true }
            foreach ($copy in @($outputCopy, $errorCopy)) {
                if ($copy.IsFaulted) { $logIo.errors.Add($copy.Exception.GetBaseException().Message) }
            }
            if (-not $logIo.copy_tasks_completed) { $logIo.errors.Add('Controller log copies did not stop after cancellation.') }
        }
    }

    $stdout = Join-Path $Root "$Prefix.stdout.log"
    $stderr = Join-Path $Root "$Prefix.stderr.log"
    $scopeId = [guid]::NewGuid().ToString('N')
    $authorityRoot = Join-Path $Root "$Prefix-$scopeId-authority"
    [void][IO.Directory]::CreateDirectory($authorityRoot)
    $memberInventory = Join-Path $Root "$Prefix.members.json"
    $start = [System.Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $Executable
    $start.WorkingDirectory = $WorkingDirectory
    $start.UseShellExecute = $false
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    foreach ($argument in $Arguments) { $start.ArgumentList.Add($argument) }
    foreach ($key in $Environment.Keys) { $start.Environment[$key] = [string]$Environment[$key] }
    $start.Environment['ARM64EMU_PROCESS_AUTHORITY_ROOT'] = $authorityRoot
    $start.Environment['ARM64EMU_PROCESS_SCOPE_ID'] = $scopeId
    $process = [System.Diagnostics.Process]::new()
    $process.StartInfo = $start
    $output = [System.IO.File]::Open($stdout, [System.IO.FileMode]::CreateNew)
    $errors = [System.IO.File]::Open($stderr, [System.IO.FileMode]::CreateNew)
    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    $peakTree = [int64]0
    $peakProcess = [int64]0
    $killed = $null
    $supervisionError = $null
    $failure = $null
    $rootRecord = $null
    $outputCopy = $null; $errorCopy = $null
    $ioCancellation = [Threading.CancellationTokenSource]::new()
    $cleanupErrors = [Collections.Generic.List[string]]::new()
    $inventoryPublications = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $stopState = @{ root_attempted = $false; descendants_attempted = $false }
    $logIo = [ordered]@{
        complete = $false; truncated = $false; copy_tasks_completed = $true
        stdout = 'not-started'; stderr = 'not-started'; deadline_reached = $false
        failure = $null; errors = [Collections.Generic.List[string]]::new()
        peak_tree_rss = [int64]0; peak_process_rss = [int64]0
    }
    $lastHeartbeat = 0.0
    # Matches IDENTITY_SETTLE_SECONDS in Qiling\tests\tools\windows_job.py.
    $identitySettleSeconds = 2.0
    $terminalStates = @('exited', 'exit-unobserved', 'identity-replaced')
    $observed = [System.Collections.Generic.Dictionary[uint32, datetime]]::new()
    $observedRecords = [System.Collections.Generic.Dictionary[uint32, object]]::new()
    $memberRecords = [System.Collections.Generic.Dictionary[string, object]]::new([StringComparer]::Ordinal)
    $inventoryReadStates = [Collections.Generic.Dictionary[string, object]]::new([StringComparer]::Ordinal)
    $draining = [System.Collections.Generic.Dictionary[string, System.Diagnostics.Process]]::new()
    $started = $false
    $snapshot = @()
    $drainUntil = $null
    $rootExitTime = $null
    if ($script:LiveStopwatch.Elapsed.TotalSeconds -ge $WallBoundSeconds) {
        try {
            $status = [ordered]@{ exit = 1; seconds = $watch.Elapsed.TotalSeconds; killed = 'wall-bound'; error = $null
                                 stdout = $stdout; stderr = $stderr; peak_tree_rss = 0; peak_process_rss = 0 }
            Write-NewJson -Path (Join-Path $Root "$Prefix.status.json") -Value $status
            return [pscustomobject]$status
        } finally {
            $ioCancellation.Dispose(); $output.Dispose(); $errors.Dispose(); $process.Dispose()
        }
    }
    try {
        if (-not $process.Start()) { throw "Unable to start $Prefix." }
        $started = $true
        $rootCreated = $process.StartTime
        $rootRecord = [pscustomobject]@{
            pid = [uint32]$process.Id
            created = ($rootCreated.ToUniversalTime().Ticks - [datetime]::UnixEpoch.Ticks) / [double][TimeSpan]::TicksPerSecond
            creation_ticks = $rootCreated.ToFileTimeUtc(); image = $null; argv = $null
            requested_image = $Executable; requested_argv = @($Arguments)
            state = 'live'; exit_code = $null; rss = $null; peak_rss = $null
            authority = 'controlled-root'; classification = 'controlled-process'
            disposition = 'observed'; qualification = $null; scope_id = $scopeId
        }
        $memberRecords.Add(('{0}:{1}' -f $process.Id, $rootCreated.ToFileTimeUtc()), $rootRecord)
        $observedRecords[[uint32]$process.Id] = $rootRecord
        $outputCopy = $process.StandardOutput.BaseStream.CopyToAsync($output, 81920, $ioCancellation.Token)
        $errorCopy = $process.StandardError.BaseStream.CopyToAsync($errors, 81920, $ioCancellation.Token)
        while ($true) {
            if ($null -eq $drainUntil) {
                if ($process.WaitForExit(250)) {
                    if ($process.ExitCode -ne 0 -or $observed.Count -le 1) { break }
                    $drainUntil = $watch.Elapsed.TotalMilliseconds + 250
                    $rootExitTime = $process.ExitTime
                }
            } else {
                $remainingDrain = $drainUntil - $watch.Elapsed.TotalMilliseconds
                if ($remainingDrain -le 0) { break }
                Start-Sleep -Milliseconds ([int][math]::Min(25, [math]::Ceiling($remainingDrain)))
            }
            $snapshot = @(Get-CimInstance Win32_Process |
                Select-Object ProcessId, ParentProcessId, CreationDate, WorkingSetSize, ExecutablePath, CommandLine)
            $owned = [System.Collections.Generic.Dictionary[uint32, datetime]]::new()
            if (-not $process.HasExited) {
                $rootProcess = @($snapshot | Where-Object { $_.ProcessId -eq $process.Id })
                if ($rootProcess.Count -ne 1 -or $rootProcess[0].CreationDate -isnot [datetime]) {
                    throw "Unable to identify creation time for $Prefix process $($process.Id)."
                }
                $owned.Add([uint32]$process.Id, $rootProcess[0].CreationDate)
            } elseif ($null -eq $drainUntil -and $process.WaitForExit(0)) {
                # An exiting root has an exit code before its handle signals and its ExitTime exists.
                if ($process.ExitCode -ne 0 -or $observed.Count -le 1) { break }
                $drainUntil = $watch.Elapsed.TotalMilliseconds + 250
                $rootExitTime = $process.ExitTime
            }
            foreach ($entry in $snapshot) {
                $id = [uint32]$entry.ProcessId
                if ($owned.ContainsKey($id) -or -not $observed.ContainsKey($id)) { continue }
                if ($entry.CreationDate -isnot [datetime]) {
                    throw "Unable to identify creation time for $Prefix descendant $id."
                }
                if ($entry.CreationDate -eq $observed[$id]) { $owned.Add($id, $entry.CreationDate) }
            }
            do {
                $changed = $false
                foreach ($entry in $snapshot) {
                    $id = [uint32]$entry.ProcessId
                    $parent = [uint32]$entry.ParentProcessId
                    if ($owned.ContainsKey($id) -or -not $owned.ContainsKey($parent)) { continue }
                    if ($entry.CreationDate -isnot [datetime]) {
                        throw "Unable to identify creation time for $Prefix descendant $id."
                    }
                    # A surviving process can retain the PID of a different, older parent.
                    if ($entry.CreationDate -lt $owned[$parent]) { continue }
                    $owned.Add($id, $entry.CreationDate)
                    $changed = $true
                }
            } while ($changed)
            foreach ($id in $owned.Keys) {
                $observed[$id] = $owned[$id]
                $entry = @($snapshot | Where-Object ProcessId -eq $id)[0]
                $identity = '{0}:{1}' -f $id, $owned[$id].ToFileTimeUtc()
                if ($id -eq $process.Id) {
                    $observedRecords[$id].image = $entry.ExecutablePath
                    $observedRecords[$id].argv = $entry.CommandLine
                } elseif (-not $memberRecords.ContainsKey($identity)) {
                    $record = [pscustomobject]@{
                        pid = $id
                        created = ($owned[$id].ToUniversalTime().Ticks - [datetime]::UnixEpoch.Ticks) / [double][TimeSpan]::TicksPerSecond
                        creation_ticks = $owned[$id].ToFileTimeUtc(); image = $entry.ExecutablePath; argv = $entry.CommandLine
                        state = 'live'; exit_code = $null; rss = [int64]$entry.WorkingSetSize; peak_rss = [int64]$entry.WorkingSetSize
                        authority = 'observation-only'; classification = 'unclassified-native'
                        disposition = 'observed'; qualification = $null; scope_id = $scopeId
                    }
                    $memberRecords.Add($identity, $record)
                    $observedRecords[$id] = $record
                } else {
                    # WMI can omit the image or command line early in a process' life; complete them from a later
                    # view of the same identity so capture authority can still match it.
                    $record = $memberRecords[$identity]
                    if ($null -eq $record.image -and $null -ne $entry.ExecutablePath) { $record.image = $entry.ExecutablePath }
                    if ($null -eq $record.argv -and $null -ne $entry.CommandLine) { $record.argv = $entry.CommandLine }
                }
                $observedRecords[$id].rss = [int64]$entry.WorkingSetSize
                $observedRecords[$id].peak_rss = [math]::Max(
                    [int64]($observedRecords[$id].peak_rss ?? 0), [int64]$entry.WorkingSetSize)
            }
            Add-DrainingDescendants -Observed $observed -RootId ([uint32]$process.Id) -Draining $draining
            Update-ObservedPolicy
            foreach ($identity in @($draining.Keys)) {
                $child = $draining[$identity]
                # Exit order is compared only between signaled handles, whose ExitTime values are set.
                if (-not $child.WaitForExit(0)) { continue }
                if ($process.HasExited -and (-not $process.WaitForExit(0) -or
                    $child.ExitTime.ToUniversalTime().Ticks -gt $process.ExitTime.ToUniversalTime().Ticks)) { continue }
                $observedRecords[[uint32]$child.Id].state = 'exited'
                $observedRecords[[uint32]$child.Id].exit_code = $child.ExitCode
                $observedRecords[[uint32]$child.Id].disposition = 'observed-exit'
                [void]$draining.Remove($identity)
                $child.Dispose()
            }
            $treeBytes = [int64]0
            foreach ($entry in $snapshot) {
                if ($owned.ContainsKey([uint32]$entry.ProcessId)) {
                    $resident = [int64]$entry.WorkingSetSize
                    $treeBytes += $resident
                    $peakProcess = [math]::Max($peakProcess, $resident)
                }
            }
            foreach ($record in $memberRecords.Values) {
                if ($record.state -ceq 'live' -and -not $owned.ContainsKey([uint32]$record.pid) -and
                    $record.disposition -ceq 'retained-untouched') {
                    $treeBytes += [int64]$record.rss
                    $peakProcess = [math]::Max($peakProcess, [int64]$record.rss)
                }
            }
            $peakTree = [math]::Max($peakTree, $treeBytes)
            if ($null -eq $killed -and $peakProcess -gt $script:ProcessResidentLimitBytes) { $killed = 'per-process-resident-limit' }
            if ($null -eq $killed -and $peakTree -gt $script:ProcessTreeResidentLimitBytes) { $killed = 'process-tree-resident-limit' }
            if ($null -eq $killed -and $null -ne $drainUntil) {
                $supervisionError = Get-DrainingDescendantFailure -Draining $draining -RootExitTime $rootExitTime
                if ($null -ne $supervisionError) { $killed = 'owned-child-failed' }
            }
            if ($watch.Elapsed.TotalSeconds -gt $WallBoundSeconds -or
                $script:LiveStopwatch.Elapsed.TotalSeconds -gt $WallBoundSeconds) { $killed = 'wall-bound' }
            if ($null -ne $killed) {
                Update-ObservedPolicy
                Write-MemberInventory -Path (Join-Path $Root "$Prefix.members-before-cleanup.json")
                Stop-KnownRoot
                break
            }
            if ($null -ne $drainUntil -and
                ($owned.Count -eq 0 -or $watch.Elapsed.TotalMilliseconds -ge $drainUntil)) { break }
            if ($watch.Elapsed.TotalSeconds - $lastHeartbeat -ge 20) {
                Write-Host ("$Prefix active {0:N0}s; tree RSS {1} bytes" -f $watch.Elapsed.TotalSeconds, $treeBytes)
                $lastHeartbeat = $watch.Elapsed.TotalSeconds
            }
        }
        if ($null -eq $killed -and $null -ne $drainUntil) {
            $supervisionError = Get-DrainingDescendantFailure -Draining $draining -RootExitTime $rootExitTime
            if ($null -ne $supervisionError) { $killed = 'owned-child-failed' }
        }
        Update-ObservedPolicy
        if (-not (Test-Path -LiteralPath (Join-Path $Root "$Prefix.members-before-cleanup.json"))) {
            Write-MemberInventory -Path (Join-Path $Root "$Prefix.members-before-cleanup.json")
        }
        $stopState.descendants_attempted = $true
        if ((Stop-ObservedDescendants -Observed $observed -RootId ([uint32]$process.Id)) -and $null -eq $killed) {
            $killed = 'owned-child-survived'
        }
        if ($null -eq $killed -and $null -ne $drainUntil) {
            $supervisionError = Get-DrainingDescendantFailure -Draining $draining -RootExitTime $rootExitTime
            if ($null -ne $supervisionError) { $killed = 'owned-child-failed' }
        }
        $retained = @($memberRecords.Values | Where-Object {
            $_.authority -ceq 'observation-only' -and $_.state -cin @('live', 'unknown')
        })
        if ($null -eq $killed -and @($retained | Where-Object {
            $_.classification -cne 'installed-msvc-compiler-helper'
        }).Count -gt 0) { $killed = 'unclassified-native-member' }
    } catch {
        $failure = $_
        $killed = $killed ?? 'supervision-error'
        $supervisionError = if ($supervisionError) {
            $supervisionError + '; ' + $_.Exception.Message
        } else { $_.Exception.Message }
    } finally {
        if ($started) {
            if ($null -ne $failure) {
                # One bounded attempt; a publication that already failed is never repeated before cleanup.
                try { Write-MemberInventory -Path (Join-Path $Root "$Prefix.members-before-cleanup.json") } catch {
                    $cleanupErrors.Add("before-cleanup inventory: $($_.Exception.Message)")
                }
            }
            # Known-root cleanup precedes any further metadata read and never depends on its success.
            try { Stop-KnownRoot } catch { $cleanupErrors.Add("controlled root: $($_.Exception.Message)") }
            if ($null -ne $failure) {
                # Pre-resume declarations are separate from the inventory streams that may have failed.
                try {
                    $captures = @(Get-CapturedAuthorities)
                    foreach ($record in @($memberRecords.Values)) {
                        if ($record.authority -ceq 'observation-only' -and $record.state -cne 'exited') {
                            Set-CapturedAuthority -Record $record -Captures $captures
                        }
                    }
                } catch { $cleanupErrors.Add("captured authority: $($_.Exception.Message)") }
            }
            try {
                if (-not $stopState.descendants_attempted) {
                    $stopState.descendants_attempted = $true
                    [void](Stop-ObservedDescendants -Observed $observed -RootId ([uint32]$process.Id))
                }
            } catch { $cleanupErrors.Add("authorized descendants: $($_.Exception.Message)") }
            Complete-LogCopies
            $peakTree = [math]::Max($peakTree, $logIo.peak_tree_rss)
            $peakProcess = [math]::Max($peakProcess, $logIo.peak_process_rss)
            if ($null -ne $logIo.failure) { $killed = $killed ?? $logIo.failure }
            if (-not $logIo.complete) { $killed = $killed ?? 'log-io-incomplete' }
            if ($logIo.errors.Count) {
                $ioError = 'log IO: ' + ($logIo.errors -join '; ')
                $supervisionError = if ($supervisionError) { "$supervisionError; $ioError" } else { $ioError }
            }
        }
        if ($cleanupErrors.Count) { $killed = $killed ?? 'cleanup-incomplete' }
        if ($script:LiveStopwatch.Elapsed.TotalSeconds -ge $WallBoundSeconds) { $killed = $killed ?? 'wall-bound' }
        foreach ($child in $draining.Values) {
            try {
                if ($child.HasExited) {
                    $observedRecords[[uint32]$child.Id].state = 'exited'
                    $observedRecords[[uint32]$child.Id].exit_code = $child.ExitCode
                }
            } catch {
                $cleanupErrors.Add("held descendant exit: $($_.Exception.Message)")
                $killed = $killed ?? 'cleanup-incomplete'
            }
        }
        if ($null -eq $killed -and $null -ne $rootExitTime) {
            try {
                $lateFailure = Get-DrainingDescendantFailure -Draining $draining -RootExitTime $rootExitTime
                if ($null -ne $lateFailure) { $killed = 'owned-child-failed'; $supervisionError = $lateFailure }
            } catch {
                $cleanupErrors.Add("late descendant exit: $($_.Exception.Message)")
                $killed = 'cleanup-incomplete'
            }
        }
        $retained = @($memberRecords.Values | Where-Object {
            $_.authority -ceq 'observation-only' -and $_.state -cin @('live', 'unknown')
        })
        try { Write-MemberInventory -Path $memberInventory } catch {
            $cleanupErrors.Add("final inventory: $($_.Exception.Message)")
            $killed = $killed ?? 'publication-error'
        }
        $processExit = if ($started -and $process.HasExited) { $process.ExitCode } else { $null }
        $exitCode = if ($null -ne $killed -or $null -eq $processExit) { 1 } else { $processExit }
        $status = [ordered]@{
            exit = $exitCode; process_exit = $processExit; seconds = $watch.Elapsed.TotalSeconds
            killed = $killed; error = $supervisionError; cleanup_errors = @($cleanupErrors.ToArray()); log_io = $logIo
            stdout = $stdout; stderr = $stderr; peak_tree_rss = $peakTree; peak_process_rss = $peakProcess
            scope_id = $scopeId; member_inventory = $memberInventory; retained_members = @($retained)
            supervision = $(if ($null -ne $killed -or $null -eq $processExit) { 'failed-incomplete' } elseif ($retained.Count) {
                'qualified-partial-native' } else { 'completed-partial-native' })
        }
        foreach ($child in $draining.Values) { $child.Dispose() }
        $ioCancellation.Dispose()
        $output.Dispose(); $errors.Dispose(); $process.Dispose()
        if (-not (Test-Path -LiteralPath (Join-Path $Root "$Prefix.status.json"))) {
            Write-NewJson -Path (Join-Path $Root "$Prefix.status.json") -Value $status
        }
    }
    if ($null -ne $failure) { throw $failure }
    return [pscustomobject]$status
}

function Get-VisualStudioInstallationPath {
    # Visual Studio 2026 or newer only; vswhere lists complete, non-prerelease instances.
    $vswhere = if (${env:ProgramFiles(x86)}) {
        Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    } else {
        '%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe'
    }
    if (-not (Test-Path -LiteralPath $vswhere -PathType Leaf)) { throw "vswhere.exe was not found at $vswhere" }
    $installations = @(& $vswhere -products '*' -version '[18.0,)' -property installationPath)
    if ($LASTEXITCODE -ne 0) { throw "vswhere.exe failed with exit code $LASTEXITCODE" }
    return @($installations | Where-Object { $_ })
}

function Get-RunnerVctipImages {
    try { $installations = @(Get-VisualStudioInstallationPath) } catch {
        return [pscustomobject]@{ images = @(); reason = $_.Exception.Message }
    }
    # Whichever toolset a builder validates or pins, its compiler reuses the VCTIP of its vctip.exe file version.
    $toolsets = foreach ($installation in $installations) {
        $msvc = Join-Path $installation 'VC\Tools\MSVC'
        if (-not (Test-Path -LiteralPath $msvc -PathType Container)) { continue }
        foreach ($directory in Get-ChildItem -LiteralPath $msvc -Directory) {
            $version = $null
            if ([version]::TryParse($directory.Name, [ref]$version)) {
                [pscustomobject]@{ version = $version; directory = $directory.FullName }
            }
        }
    }
    $toolsets = @($toolsets | Sort-Object -Property version -Descending)
    if ($toolsets.Count -eq 0) {
        return [pscustomobject]@{ images = @(); reason = 'no Visual Studio 2026 installation has a VC\Tools\MSVC toolset' }
    }
    # One image per file version, from the highest toolset that has it.
    $images = @()
    $versions = @{}
    foreach ($toolset in $toolsets) {
        $image = Join-Path $toolset.directory 'bin\Hostx64\x64\vctip.exe'
        if (-not (Test-Path -LiteralPath $image -PathType Leaf)) { continue }
        $raw = (Get-Item -LiteralPath $image).VersionInfo.FileVersionRaw
        # An image without a version resource reports 0.0.0.0, so it is keyed by its path.
        $key = if ($raw -and $raw -ne [version]'0.0.0.0') { $raw.ToString() } else { $image }
        if ($versions.ContainsKey($key)) { continue }
        $versions[$key] = $true
        $images += $image
    }
    if ($images.Count -eq 0) {
        return [pscustomobject]@{ images = @(); reason = 'no VC\Tools\MSVC toolset has bin\Hostx64\x64\vctip.exe' }
    }
    return [pscustomobject]@{ images = $images; reason = $null }
}

function Test-LiveProcess {
    param([int]$Id, [int64]$CreationTicks)

    $process = Get-Process -Id $Id -ErrorAction SilentlyContinue
    if ($null -eq $process) { return $false }
    try { return $process.StartTime.ToFileTimeUtc() -eq $CreationTicks } catch { return $false } finally { $process.Dispose() }
}

function Stop-RecordedVctip {
    param([object]$Record)

    # Only a process whose PID, creation time and image still match the record is stopped.
    $process = Get-Process -Id ([int]$Record.pid) -ErrorAction SilentlyContinue
    if ($null -eq $process) { return $false }
    try {
        try {
            $path = $process.Path
            $matched = $path -and $process.StartTime.ToFileTimeUtc() -eq [int64]$Record.creation_ticks -and
                [string]::Equals([IO.Path]::GetFullPath($path), [IO.Path]::GetFullPath([string]$Record.image),
                    [StringComparison]::OrdinalIgnoreCase)
        } catch [InvalidOperationException], [ComponentModel.Win32Exception] { $matched = $false }
        if (-not $matched) { return $false }
        try { $process.Kill() } catch [InvalidOperationException] { if (-not $process.HasExited) { throw } }
        if (-not $process.WaitForExit(5000)) { throw "Runner VCTIP $($Record.pid) did not stop." }
        return $true
    } finally {
        $process.Dispose()
    }
}

function Get-RunnerVctipRecordPath {
    param([string]$StateDirectory, [object]$Record)

    return Join-Path $StateDirectory ('{0}-{1}-{2}-{3}.json' -f
        $Record.controller_pid, $Record.controller_creation_ticks, $Record.pid, $Record.creation_ticks)
}

function Start-RunnerVctip {
    param([Parameter(Mandatory)][string]$StateDirectory)

    # Each started helper has its own record; one whose controller has exited was left by an interrupted run.
    $fields = @('pid', 'creation_ticks', 'image', 'controller_pid', 'controller_creation_ticks')
    foreach ($file in @(Get-ChildItem -LiteralPath $StateDirectory -Filter '*.json' -File -ErrorAction SilentlyContinue)) {
        $stale = $null
        try { $stale = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json } catch { }
        $valid = $stale -is [System.Management.Automation.PSCustomObject] -and
            @($fields | Where-Object { $null -ne $stale.PSObject.Properties[$_] }).Count -eq $fields.Count -and
            @($fields | Where-Object { $_ -ne 'image' -and $stale.$_ -isnot [int] -and $stale.$_ -isnot [long] }).Count -eq 0 -and
            $stale.image -is [string]
        if ($valid -and (Test-LiveProcess -Id $stale.controller_pid -CreationTicks $stale.controller_creation_ticks)) { continue }
        if ($valid -and (Stop-RecordedVctip -Record $stale)) {
            Write-Host "Runner VCTIP: stopped PID $($stale.pid), which an interrupted run started."
        } else {
            Write-Host "Runner VCTIP: removed a stale record $($file.Name); no process matches its PID, creation time and image."
        }
        Remove-Item -LiteralPath $file.FullName -Force
    }
    $lookup = Get-RunnerVctipImages
    if ($lookup.images.Count -eq 0) {
        Write-Host "Runner VCTIP: nothing to start: $($lookup.reason)."
        return @()
    }
    $user = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $running = @(Get-CimInstance Win32_Process -Filter "Name = 'vctip.exe'" | Where-Object {
        $owner = Invoke-CimMethod -InputObject $_ -MethodName GetOwnerSid -ErrorAction SilentlyContinue
        $_.ExecutablePath -and $null -ne $owner -and $owner.Sid -ceq $user
    })
    $controller = Get-Process -Id $PID
    $records = @()
    try {
        foreach ($image in $lookup.images) {
            $serving = @($running | Where-Object {
                [string]::Equals([IO.Path]::GetFullPath($_.ExecutablePath), [IO.Path]::GetFullPath($image),
                    [StringComparison]::OrdinalIgnoreCase)
            })
            if ($serving.Count) {
                Write-Host ("Runner VCTIP: reusing {0} (PID {1}), which this run neither started nor stops." -f
                    $image, (@($serving.ProcessId) -join ', '))
                continue
            }
            # Start-Process starts it without inheriting this process's handles, so it holds no caller's output pipe.
            $process = Start-Process -FilePath $image -ArgumentList '-timeout:0' -WindowStyle Hidden -PassThru
            # Caching the handle keeps StartTime and ExitCode readable if the helper exits at once.
            [void]$process.Handle
            $record = [pscustomobject][ordered]@{
                pid = $process.Id; creation_ticks = $process.StartTime.ToFileTimeUtc(); image = $image
                controller_pid = $controller.Id; controller_creation_ticks = $controller.StartTime.ToFileTimeUtc()
            }
            $recordPath = Get-RunnerVctipRecordPath -StateDirectory $StateDirectory -Record $record
            try {
                [void][IO.Directory]::CreateDirectory($StateDirectory)
                Write-NewJson -Path $recordPath -Value $record
            } catch {
                # The write failure stays the error; a failed stop is reported next to it.
                $original = $_
                try { [void](Stop-RecordedVctip -Record $record) } catch {
                    [Console]::Error.WriteLine("Runner VCTIP: could not stop PID $($record.pid): $($_.Exception.Message)")
                }
                throw $original
            }
            # A second VCTIP of one version exits within a second and leaves the first one serving.
            if ($process.WaitForExit(2000)) {
                Remove-Item -LiteralPath $recordPath -Force
                Write-Host ("Runner VCTIP: PID {0} exited with code {1} right after its start; another VCTIP may serve this run." -f
                    $process.Id, $process.ExitCode)
                continue
            }
            Write-Host "Runner VCTIP: started $image -timeout:0 (PID $($process.Id)) outside the test Job; ownership recorded in $recordPath."
            $records += $record
        }
    } catch {
        $original = $_
        try { Stop-RunnerVctip -Records $records -StateDirectory $StateDirectory } catch {
            [Console]::Error.WriteLine($_.Exception.Message)
        }
        throw $original
    }
    return $records
}

function Stop-RunnerVctip {
    param([object[]]$Records, [Parameter(Mandatory)][string]$StateDirectory)

    $failures = @()
    foreach ($record in $Records) {
        try {
            if (Stop-RecordedVctip -Record $record) {
                Write-Host "Runner VCTIP: stopped PID $($record.pid), which this run started."
            } else {
                Write-Host "Runner VCTIP: PID $($record.pid) no longer matches the process this run started; nothing stopped."
            }
        } catch {
            # The record stays, so the next run stops this helper; the other helpers are still stopped.
            $failures += "Runner VCTIP: could not stop PID $($record.pid): $($_.Exception.Message)"
            continue
        }
        Remove-Item -LiteralPath (Get-RunnerVctipRecordPath -StateDirectory $StateDirectory -Record $record) -Force `
            -ErrorAction SilentlyContinue
    }
    if ($failures.Count) { throw ($failures -join [Environment]::NewLine) }
}

function New-LiveRunRoot {
    if ($FastWorkers -ne 'logical') { throw 'Live execution requires -FastWorkers logical.' }
    if (-not $RunRoot) { $script:RunRoot = Join-Path $evidenceRoot ("$Backend-" + [guid]::NewGuid().ToString('N')) }
    if (-not [System.IO.Path]::IsPathFullyQualified($RunRoot) -or '..' -in ($RunRoot -split '[\\/]')) {
        throw 'RunRoot must be absolute without dotdot components.'
    }
    if (Test-Path -LiteralPath $RunRoot) {
        if ($script:PreparedRunRoot -ne $RunRoot) {
            throw 'Live RunRoot must be fresh; existing evidence is retained.'
        }
        $script:PreparedRunRoot = $null
        return $RunRoot
    }
    [void][System.IO.Directory]::CreateDirectory($RunRoot)
    return $RunRoot
}

function Test-LiveNodeReceipt {
    param([object]$NodeReceipt, [string]$Lane, [string]$RunId, [object]$SelectedNode)

    $knownXfails = @{
        'tests/test_struct.py::test_wchar[windows]' = 'QL-WCHAR-HOST-WIDTH: ctypes wchar layout differs from the emulated ABI'
        'tests/test_struct.py::test_wchar_array[windows]' = 'QL-WCHAR-HOST-WIDTH: ctypes wchar array layout differs from the emulated ABI'
    }
    $optionalReasons = @{
        requires_directory_symlink = 'directory symlink unavailable'
        requires_directory_junction = 'junction unavailable'
    }
    $passed = $true
    if ($NodeReceipt.backend -ne $Backend -or $NodeReceipt.host_lane -ne $Lane -or
        $NodeReceipt.run_id -ne $RunId) { $passed = $false }
    $expectedChildExits = @{}
    $expectation = $NodeReceipt.PSObject.Properties['expected_child_exit_codes']
    if ($null -ne $expectation) {
        $codes = $expectation.Value
        if ($codes -isnot [array] -or $codes.Count -eq 0) {
            $passed = $false
        } else {
            foreach ($code in $codes) {
                if (($code -isnot [int] -and $code -isnot [long]) -or $code -eq 0 -or
                    $code -lt -2147483648 -or $code -gt 4294967295) {
                    $passed = $false
                } else {
                    $key = if ($Lane -eq 'windows') { "$([int64]$code -band 4294967295)" } else { "$code" }
                    if ($expectedChildExits.ContainsKey($key)) {
                        $passed = $false
                    } else {
                        $expectedChildExits[$key] = $true
                    }
                }
            }
        }
    }
    foreach ($child in @($NodeReceipt.child_exits)) {
        $code = $child.exit_code
        $key = if ($Lane -eq 'windows' -and ($code -is [int] -or $code -is [long]) -and
                   $code -ge -2147483648 -and $code -le 4294967295) {
            "$([int64]$code -band 4294967295)"
        } else { "$code" }
        if ($code -ne 0 -and -not $expectedChildExits.ContainsKey($key)) {
            $passed = $false
        }
    }
    $skipKind = $NodeReceipt.PSObject.Properties['skip_kind']
    $skipReason = $NodeReceipt.PSObject.Properties['skip_reason']
    if ($NodeReceipt.outcome -eq 'skipped') {
        if ($null -eq $skipKind -or $null -eq $skipReason -or
            $skipKind.Value -isnot [string] -or $skipReason.Value -isnot [string]) {
            $passed = $false
        } elseif ($skipKind.Value -ceq 'xfail') {
            if ($Lane -ne 'windows' -or $NodeReceipt.node_id -cnotin @($knownXfails.Keys) -or
                $skipReason.Value -cne $knownXfails[$NodeReceipt.node_id]) { $passed = $false }
        } else {
            $declarations = if ($null -ne $SelectedNode) { $SelectedNode.PSObject.Properties['optional_capabilities'] } else { $null }
            $selectedLane = if ($null -ne $SelectedNode) { $SelectedNode.PSObject.Properties['lane'] } else { $null }
            if ($Lane -ne 'windows' -or $null -eq $SelectedNode -or
                $SelectedNode.node_id -cne $NodeReceipt.node_id -or $null -eq $declarations -or
                ($null -ne $selectedLane -and $selectedLane.Value -cne $Lane) -or
                $declarations.Value -isnot [array] -or $skipKind.Value -cnotin @($optionalReasons.Keys) -or
                $skipKind.Value -cnotin @($declarations.Value) -or
                $skipReason.Value -cne $optionalReasons[$skipKind.Value]) { $passed = $false }
        }
    } elseif ($NodeReceipt.outcome -ne 'passed' -or $null -ne $skipKind -or $null -ne $skipReason) {
        $passed = $false
    }
    return $passed
}

function Test-LiveLaneReceipt {
    param([string]$Path, [string]$Lane, [string[]]$Selected, [int]$ExitCode, [object[]]$SelectedNodes = @())

    if ($ExitCode -ne 0 -or -not (Test-Path -LiteralPath $Path)) { return $false }
    $receipt = Read-JsonObject -Path $Path
    $actual = @($receipt.nodes | ForEach-Object { $_.node_id })
    $passed = $receipt.schema -eq 1 -and $receipt.outcome -eq 'passed' -and
        $receipt.selected_count -eq $Selected.Count -and $receipt.collected_count -eq $Selected.Count -and
        $receipt.failed_count -eq 0 -and $actual.Count -eq $Selected.Count -and
        @(Compare-Object $actual $Selected -CaseSensitive).Count -eq 0
    $skipped = 0
    $metadata = [System.Collections.Generic.Dictionary[string, object]]::new([StringComparer]::Ordinal)
    foreach ($selectedNode in $SelectedNodes) {
        if ($selectedNode.node_id -cnotin $Selected -or -not $metadata.TryAdd([string]$selectedNode.node_id, $selectedNode)) {
            return $false
        }
    }
    foreach ($nodeReceipt in @($receipt.nodes)) {
        $selectedNode = if ($metadata.ContainsKey([string]$nodeReceipt.node_id)) { $metadata[[string]$nodeReceipt.node_id] } else { $null }
        if (-not (Test-LiveNodeReceipt -NodeReceipt $nodeReceipt -Lane $Lane -RunId $receipt.run_id -SelectedNode $selectedNode)) {
            $passed = $false
        }
        if ($nodeReceipt.outcome -eq 'skipped') {
            $skipped++
        }
    }
    if ($receipt.skipped_count -ne $skipped -or $receipt.executed_count -ne $Selected.Count - $skipped) { $passed = $false }
    return $passed
}

function Get-PreviousFailure {
    if ($Node.Count -gt 0) { throw 'LastFailed cannot be combined with exact node selection.' }
    $previousPath = $null
    if ($PreviousRunRoot) {
        if (-not [System.IO.Path]::IsPathFullyQualified($PreviousRunRoot) -or
            '..' -in ($PreviousRunRoot -split '[\\/]')) {
            throw 'PreviousRunRoot must be absolute without dotdot components.'
        }
        $previousPath = Join-Path $PreviousRunRoot 'combined.json'
        if (-not (Test-Path -LiteralPath $previousPath -PathType Leaf)) {
            throw 'PreviousRunRoot has no combined receipt.'
        }
    } elseif (Test-Path -LiteralPath $evidenceRoot -PathType Container) {
        $candidates = @(
            foreach ($directory in Get-ChildItem -LiteralPath $evidenceRoot -Directory) {
                $candidate = Join-Path $directory.FullName 'combined.json'
                if (Test-Path -LiteralPath $candidate -PathType Leaf) { Get-Item -LiteralPath $candidate }
            }
        ) | Sort-Object LastWriteTimeUtc -Descending
        foreach ($candidate in $candidates) {
            $document = Read-JsonObject -Path $candidate.FullName
            if ($document.backend -eq $Backend -and $document.tier -eq $Tier) {
                $previousPath = $candidate.FullName
                break
            }
        }
    }
    if (-not $previousPath) { throw "No previous $Backend/$Tier combined receipt is available." }
    $previousPath = [System.IO.Path]::GetFullPath($previousPath)
    $previousRoot = Split-Path -Parent $previousPath
    $previous = Read-JsonObject -Path $previousPath
    $previousPlan = Read-JsonObject -Path (Join-Path $previousRoot 'selected-plan.json')
    if ($previous.schema -ne 1 -or $previous.backend -ne $Backend -or $previous.tier -ne $Tier -or
        $previous.outcome -notin @('passed', 'failed') -or $previousPlan.schema -ne 1 -or
        $previousPlan.backend -ne $Backend -or $previousPlan.tier -ne $Tier) {
        throw 'Previous combined receipt or selected plan has a different identity or invalid schema.'
    }

    $legacyLinux = $previousPlan.lanes.PSObject.Properties['linux']
    if ($null -ne $legacyLinux -and @($legacyLinux.Value.selected_node_ids).Count -gt 0) {
        throw 'Previous non-Windows selections are unsupported.'
    }
    $assigned = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::Ordinal)
    foreach ($lane in @('windows')) {
        $lanePlan = $previousPlan.lanes.PSObject.Properties[$lane]
        if ($null -eq $lanePlan) { throw "Previous selected plan has no $lane lane." }
        foreach ($nodeId in @($lanePlan.Value.selected_node_ids)) {
            if (-not $nodeId -or -not $assigned.TryAdd([string]$nodeId, $lane)) {
                throw 'Previous selected plan has an empty or duplicate node ID.'
            }
        }
    }
    $ordered = @($previous.selected_node_ids)
    $selected = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    foreach ($nodeId in $ordered) {
        if (-not $nodeId -or -not $selected.Add([string]$nodeId) -or -not $assigned.ContainsKey([string]$nodeId)) {
            throw 'Previous combined selection does not match the lane plan.'
        }
    }
    if ($selected.Count -ne $assigned.Count) { throw 'Previous combined selection does not match the lane plan.' }

    $declarations = [System.Collections.Generic.Dictionary[string, object]]::new([StringComparer]::Ordinal)
    $savedSelected = $previousPlan.PSObject.Properties['selected']
    if ($null -ne $savedSelected) {
        if ($savedSelected.Value -isnot [array]) { throw 'Previous selected declaration must be an array.' }
        foreach ($declaration in $savedSelected.Value) {
            if ($null -eq $declaration) { throw 'Previous selected declaration must be an object.' }
            $nodeId = $declaration.PSObject.Properties['node_id']
            $laneIdentity = $declaration.PSObject.Properties['lane']
            if ($null -eq $nodeId -or $nodeId.Value -isnot [string] -or
                -not $assigned.ContainsKey($nodeId.Value) -or $null -eq $laneIdentity -or
                $laneIdentity.Value -cne $assigned[$nodeId.Value] -or
                -not $declarations.TryAdd($nodeId.Value, $declaration)) {
                throw 'Previous selected declaration has a foreign lane/node or duplicate identity.'
            }
            $capabilities = $declaration.PSObject.Properties['optional_capabilities']
            if ($null -ne $capabilities) {
                if ($capabilities.Value -isnot [array]) {
                    throw 'Previous selected declaration requires an optional_capabilities array.'
                }
                $names = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
                foreach ($capability in $capabilities.Value) {
                    if ($capability -isnot [string] -or $capability -cnotin @(
                        'requires_directory_symlink', 'requires_directory_junction'
                    ) -or -not $names.Add($capability)) {
                        throw 'Previous selected declaration has unsupported or duplicate optional_capabilities.'
                    }
                }
            }
        }
        if ($declarations.Count -ne $assigned.Count) { throw 'Previous selected declaration does not cover its lane plan.' }
    }

    $failed = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    $rootPrefix = [System.IO.Path]::GetFullPath($previousRoot).TrimEnd([System.IO.Path]::DirectorySeparatorChar) +
        [System.IO.Path]::DirectorySeparatorChar
    foreach ($lane in @('windows')) {
        $laneIds = @($ordered | Where-Object { $assigned[[string]$_] -eq $lane })
        if ($laneIds.Count -eq 0) { continue }
        $laneEntry = $previous.lanes.PSObject.Properties[$lane]
        if ($null -eq $laneEntry) { throw "Previous combined receipt has no $lane lane." }
        $receiptPath = [string]$laneEntry.Value.receipt
        if (-not $receiptPath -or -not [System.IO.Path]::IsPathFullyQualified($receiptPath)) {
            throw "Previous $lane receipt path is not absolute."
        }
        $receiptPath = [System.IO.Path]::GetFullPath($receiptPath)
        if (-not $receiptPath.StartsWith($rootPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
            throw "Previous $lane receipt is outside its retained run."
        }
        if (-not (Test-Path -LiteralPath $receiptPath -PathType Leaf)) {
            foreach ($nodeId in $laneIds) { [void]$failed.Add([string]$nodeId) }
            continue
        }
        $receipt = Read-JsonObject -Path $receiptPath
        if ($receipt.schema -ne 1 -or -not $receipt.run_id -or
            $receipt.selected_count -lt 0 -or $receipt.selected_count -gt $laneIds.Count -or
            $receipt.outcome -notin @('passed', 'failed')) {
            throw "Previous $lane lane receipt is invalid."
        }
        $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
        $before = $failed.Count
        foreach ($nodeReceipt in @($receipt.nodes)) {
            $nodeId = [string]$nodeReceipt.node_id
            if (-not $assigned.ContainsKey($nodeId) -or $assigned[$nodeId] -ne $lane -or -not $seen.Add($nodeId) -or
                $nodeReceipt.backend -ne $Backend -or $nodeReceipt.host_lane -ne $lane -or
                $nodeReceipt.run_id -ne $receipt.run_id) {
                throw "Previous $lane lane receipt has a foreign or duplicate node."
            }
            $declaration = if ($declarations.ContainsKey($nodeId)) { $declarations[$nodeId] } else { $null }
            if (-not (Test-LiveNodeReceipt -NodeReceipt $nodeReceipt -Lane $lane -RunId $receipt.run_id -SelectedNode $declaration)) {
                [void]$failed.Add($nodeId)
            }
        }
        foreach ($nodeId in $laneIds) {
            if (-not $seen.Contains([string]$nodeId)) { [void]$failed.Add([string]$nodeId) }
        }
        if (($receipt.outcome -ne 'passed' -or $laneEntry.Value.exit -ne 0) -and $failed.Count -eq $before) {
            foreach ($nodeId in $laneIds) { [void]$failed.Add([string]$nodeId) }
        }
    }
    if ($previous.outcome -eq 'passed' -and $failed.Count -ne 0) {
        throw 'Previous passing combined receipt conflicts with its lane evidence.'
    }
    if ($previous.outcome -eq 'failed' -and $failed.Count -eq 0) {
        foreach ($nodeId in $ordered) { [void]$failed.Add([string]$nodeId) }
    }
    if ($failed.Count -eq 0) { throw 'The previous combined run has no failed or unexecuted nodes.' }
    return [pscustomobject]@{
        previous_receipt = $previousPath
        node_ids = @($ordered | Where-Object { $failed.Contains([string]$_) })
    }
}

function Get-WindowsTestEnvironment {
    $qilingRoot = Join-Path $WorkspaceRoot 'Qiling'
    $fixtureDefaults = [ordered]@{
        QL_WINDOWS_ARM64_SAMPLE = 'build/guests/arm64_windows/hello.exe'
        QL_WINDOWS_ARM64_ROOTFS = 'Qiling/examples/rootfs/arm64_windows'
        QL_WINDOWS_ARM64_MD_SAMPLE = 'build/guests/arm64_windows_md/hello.exe'
        QL_WINDOWS_ARM64_MD_ROOTFS = 'Qiling/examples/rootfs/arm64_windows_md'
        QL_WINDOWS_ARM64_MD_UCRT = 'build/windows11-arm64-23h2-ucrt/ucrtbase.dll'
        QL_WINDOWS_ARM64_CPP_SAMPLES = 'build/guests/arm64_windows_cpp/samples.json'
        QL_WINDOWS_ARM64_CPP_ROOTFS = 'Qiling/examples/rootfs/arm64_windows_cpp'
        QL_WINDOWS_ARM64EC_SAMPLES = 'build/guests/arm64ec_windows/samples.json'
        QL_WINDOWS_ARM64EC_ROOTFS = 'Qiling/examples/rootfs/arm64ec_windows'
        QL_WINDOWS_ARM64EC_RUNTIME_SAMPLES = 'build/guests/arm64ec_windows_runtime/samples.json'
        QL_WINDOWS_ARM64EC_RUNTIME_ROOTFS = 'Qiling/examples/rootfs/arm64ec_windows_runtime'
        QL_WINDOWS_TSVC_SAMPLES = 'build/guests/tsvc/samples.json'
        QL_WINDOWS_ARM64_TSVC_ROOTFS = 'Qiling/examples/rootfs/arm64_windows_tsvc'
        QL_WINDOWS_ARM64EC_TSVC_ROOTFS = 'Qiling/examples/rootfs/arm64ec_windows_tsvc'
        QL_WINDOWS_ROOTFS_ROOT = 'build\qiling-pe-fixtures'
        QL_CORE_ROOTFS_ROOT = 'build\qiling-core-fixtures'
    }
    $environment = @{
        ARM64EMU_WORKSPACE = $WorkspaceRoot
        ARM64EMU_BACKEND = $Backend
        LIBUNICORN_PATH = (Join-Path $WorkspaceRoot "build/$Backend")
        PYTHONPATH = ($qilingRoot + [IO.Path]::PathSeparator + (Join-Path $WorkspaceRoot 'Unicorn/bindings/python'))
        PYTEST_ADDOPTS = ''
        PYTHONDONTWRITEBYTECODE = '1'
    }
    foreach ($name in $fixtureDefaults.Keys) {
        $value = [Environment]::GetEnvironmentVariable($name)
        $environment[$name] = if ($value) { $value } else { Join-Path $WorkspaceRoot $fixtureDefaults[$name] }
    }
    if ($null -ne $script:CertificationEnvironment) {
        foreach ($name in $script:CertificationEnvironment.Keys) {
            $environment[$name] = $script:CertificationEnvironment[$name]
        }
    }
    return $environment
}

function Test-CertificationMatrixRequested {
    if ($Tier -ne 'certification' -or ($Domain -and $Domain -ne 'domain_arm64ec_exceptions')) {
        return $false
    }
    if ($Node.Count -eq 0) { return $true }
    return @($Node | Where-Object {
        $_.StartsWith(
            'tests/test_windows_arm64ec_exception_matrix.py::TestExceptionMatrixCertification::',
            [StringComparison]::Ordinal)
    }).Count -gt 0
}

function Initialize-CertificationEnvironment {
    param([string]$Root)

    $buildName = 'QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_BUILD_ROOT'
    $runName = 'QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_RUN_ROOT'
    $resultsName = 'QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_RESULTS_ROOT'
    $claimsName = 'QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_PROCESS_CLAIMS'
    $names = @($runName, $resultsName, $claimsName)
    $provided = @($names | Where-Object { [Environment]::GetEnvironmentVariable($_) })
    if ($provided.Count -eq 0) {
        $ancestor = [IO.DirectoryInfo]::new($Root)
        while ($null -ne $ancestor) {
            if ($ancestor.Exists -and ($ancestor.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                throw "Certification run root has a reparse ancestor: $($ancestor.FullName)"
            }
            $ancestor = $ancestor.Parent
        }
        $runs = Join-Path $Root 'matrix-runs'
        $results = Join-Path $Root 'matrix-results'
        $claimsRoot = Join-Path $Root 'matrix-claims'
        foreach ($directory in @($runs, $results, $claimsRoot)) {
            if (Test-Path -LiteralPath $directory) { throw "Certification output already exists: $directory" }
            [void][IO.Directory]::CreateDirectory($directory)
        }
        $claims = Join-Path $claimsRoot 'processes.sqlite3'
    } elseif ($provided.Count -eq $names.Count) {
        $runs = [Environment]::GetEnvironmentVariable($runName)
        $results = [Environment]::GetEnvironmentVariable($resultsName)
        $claims = [Environment]::GetEnvironmentVariable($claimsName)
    } else {
        throw 'Certification run, results, and process-claims paths must be supplied together.'
    }
    foreach ($directory in @($runs, $results)) {
        if (-not [IO.Path]::IsPathFullyQualified($directory) -or
            -not (Test-Path -LiteralPath $directory -PathType Container)) {
            throw "Certification output root must be an existing absolute directory: $directory"
        }
        $slot = Join-Path $directory $Backend
        if (Test-Path -LiteralPath $slot) { throw "Certification backend slot already exists: $slot" }
    }

    return @{
        $buildName = [Environment]::GetEnvironmentVariable($buildName)
        $runName = $runs
        $resultsName = $results
        $claimsName = $claims
    }
}

function Invoke-CertificationPreparation {
    param([string]$Root, [string]$PreflightRoot, [string]$Python, [string]$QilingRoot, [string]$Library)

    $matrixBuildRoot = [Environment]::GetEnvironmentVariable('QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_BUILD_ROOT')
    if (-not $matrixBuildRoot -or -not (Test-Path -LiteralPath $matrixBuildRoot -PathType Container)) {
        throw 'Set QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_BUILD_ROOT to a prepared 12-identity matrix build before Certification.'
    }
    $script:CertificationEnvironment = Initialize-CertificationEnvironment -Root $Root
    $environment = Get-WindowsTestEnvironment
    $contextEnvironment = $environment.Clone()
    $contextEnvironment['ARM64EMU_RUN_ID'] = 'preflight'
    $contextEnvironment['ARM64EMU_RECEIPT_ROOT'] = Join-Path $PreflightRoot 'receipts'
    $contextProbe = @'
import os
import sys
from tests.test_windows_arm64ec_exception_matrix import _certification_context

_certification_context(os.environ, backend_path=sys.argv[1])
'@
    $contextPreflight = Invoke-LoggedProcess -Executable $Python -Arguments @('-c', $contextProbe, $Library) `
        -WorkingDirectory $QilingRoot -Environment $contextEnvironment -Root $PreflightRoot -Prefix 'matrix-context'
    if ($contextPreflight.exit -ne 0) {
        throw "Certification context did not verify; see $($contextPreflight.stderr)."
    }
    if (-not (Test-Path -LiteralPath (Join-Path $matrixBuildRoot 'index.json') -PathType Leaf)) {
        throw 'QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_BUILD_ROOT is missing index.json.'
    }
    $runtimePreflight = Invoke-LoggedProcess -Executable 'pwsh' -Arguments @(
        '-NoProfile', '-File', (Join-Path $WorkspaceRoot '.vscode/setup-windows-arm64-md.ps1'),
        '-SampleSet', 'Arm64ECRuntime', '-Rootfs', $environment.QL_WINDOWS_ARM64EC_RUNTIME_ROOTFS,
        '-SampleManifest', $environment.QL_WINDOWS_ARM64EC_RUNTIME_SAMPLES, '-VerifyOnly'
    ) -WorkingDirectory $WorkspaceRoot -Environment $environment -Root $PreflightRoot -Prefix 'runtime-fixture-preflight'
    if ($runtimePreflight.exit -ne 0) {
        throw "Verify/Windows ARM64EC runtime rootfs failed; see $($runtimePreflight.stderr)."
    }
    [void]$script:VerifiedFixtures.Add('arm64ec_windows_runtime')
    $matrixProbe = @'
import os
from pathlib import Path
from tests.support.windows_arm64ec_exceptions import MATRIX_IDS, _matrix_has_reparse_ancestor, load_exception_matrix_builds

root = Path(os.environ["QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_BUILD_ROOT"])
if not root.is_absolute() or ".." in root.parts or _matrix_has_reparse_ancestor(root):
    raise ValueError("matrix build root must be absolute and have no reparse ancestor")
if tuple(load_exception_matrix_builds(root)) != MATRIX_IDS:
    raise ValueError("matrix build root must contain all 12 identities")
'@
    $matrixPreflight = Invoke-LoggedProcess -Executable $Python -Arguments @('-c', $matrixProbe) `
        -WorkingDirectory $QilingRoot -Environment $environment -Root $PreflightRoot -Prefix 'matrix-preflight'
    if ($matrixPreflight.exit -ne 0) {
        throw "QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_BUILD_ROOT did not verify; see $($matrixPreflight.stderr)."
    }
}

function Invoke-SelectedFixturePreparation {
    param([object]$Plan, [string]$PreflightRoot, [string]$Python, [switch]$Parallel)

    $environment = Get-WindowsTestEnvironment
    $fixtures = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $jobs = [System.Collections.Generic.List[object]]::new()
    foreach ($item in @($Plan.selected | Where-Object { $_.lane -eq 'windows' })) {
        foreach ($fixture in @($item.fixtures)) { [void]$fixtures.Add([string]$fixture) }
    }
    $setupScript = Join-Path $WorkspaceRoot '.vscode/setup-windows-arm64-md.ps1'
    $qilingRoot = Join-Path $WorkspaceRoot 'Qiling'
    $peRootfsProbe = @'
from pathlib import Path
import sys

from tests.tools.core_fixtures import verify_windows_pe

verify_windows_pe(Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3])
'@
    foreach ($fixture in ($fixtures | Sort-Object)) {
        if ($script:VerifiedFixtures.Contains($fixture)) { continue }
        $executable = 'pwsh'
        $hint = ''
        switch ($fixture) {
            'arm64_windows' {
                $executable = $Python
                $arguments = @((Join-Path $qilingRoot 'examples/scripts/dllscollector.py'), '--arch', 'arm64',
                    '--rootfs', $environment.QL_WINDOWS_ARM64_ROOTFS, '--sample', $environment.QL_WINDOWS_ARM64_SAMPLE,
                    '--verify-only')
                $hint = 'Verify/Windows ARM64 rootfs'
            }
            'arm64_windows_md' {
                $arguments = @('-NoProfile', '-File', $setupScript, '-SampleSet', 'C', '-Rootfs',
                    $environment.QL_WINDOWS_ARM64_MD_ROOTFS, '-Sample', $environment.QL_WINDOWS_ARM64_MD_SAMPLE, '-VerifyOnly')
                $hint = 'Verify/Windows ARM64 MD rootfs'
            }
            'arm64_windows_cpp' {
                $arguments = @('-NoProfile', '-File', $setupScript, '-SampleSet', 'Cpp', '-Rootfs',
                    $environment.QL_WINDOWS_ARM64_CPP_ROOTFS, '-SampleManifest', $environment.QL_WINDOWS_ARM64_CPP_SAMPLES, '-VerifyOnly')
                $hint = 'Verify/Windows ARM64 C++ rootfs'
            }
            'arm64ec_windows' {
                $arguments = @('-NoProfile', '-File', $setupScript, '-SampleSet', 'Arm64EC', '-Rootfs',
                    $environment.QL_WINDOWS_ARM64EC_ROOTFS, '-SampleManifest', $environment.QL_WINDOWS_ARM64EC_SAMPLES, '-VerifyOnly')
                $hint = 'Verify/Windows ARM64EC rootfs'
            }
            'build:arm64ec_windows' {
                $executable = $Python
                $probe = 'import sys; from pathlib import Path; from tests.support.windows_arm64ec import load_hybrid_builds; load_hybrid_builds(Path(sys.argv[1]))'
                $arguments = @('-c', $probe, $environment.QL_WINDOWS_ARM64EC_SAMPLES)
                $hint = 'Verify/Windows ARM64EC build'
            }
            'arm64ec_windows_runtime' {
                $arguments = @('-NoProfile', '-File', $setupScript, '-SampleSet', 'Arm64ECRuntime', '-Rootfs',
                    $environment.QL_WINDOWS_ARM64EC_RUNTIME_ROOTFS, '-SampleManifest', $environment.QL_WINDOWS_ARM64EC_RUNTIME_SAMPLES, '-VerifyOnly')
                $hint = 'Verify/Windows ARM64EC runtime rootfs'
            }
            'arm64_windows_tsvc' {
                $arguments = @('-NoProfile', '-File', $setupScript, '-SampleSet', 'Tsvc', '-Rootfs',
                    $environment.QL_WINDOWS_ARM64_TSVC_ROOTFS, '-SampleManifest', $environment.QL_WINDOWS_TSVC_SAMPLES, '-VerifyOnly')
                $hint = 'Verify/Windows ARM64 TSVC rootfs'
            }
            'arm64ec_windows_tsvc' {
                $arguments = @('-NoProfile', '-File', $setupScript, '-SampleSet', 'TsvcArm64EC', '-Rootfs',
                    $environment.QL_WINDOWS_ARM64EC_TSVC_ROOTFS, '-SampleManifest', $environment.QL_WINDOWS_TSVC_SAMPLES, '-VerifyOnly')
                $hint = 'Verify/Windows ARM64EC TSVC rootfs'
            }
            { $_ -in @('x86_windows', 'x8664_windows', 'x86_windows_runtime', 'x8664_windows_runtime') } {
                $executable = $Python
                $arguments = @('-c', $peRootfsProbe, $qilingRoot, $environment.QL_WINDOWS_ROOTFS_ROOT, $fixture)
                $hint = 'Setup/Qiling rootfs'
            }
            'r2libr' {
                $executable = $Python
                $arguments = @('-c', 'import qiling.extensions.r2.r2')
                $hint = 'Install the optional r2libr capability'
            }
            default { throw "No verify-only prerequisite is defined for selected fixture: $fixture" }
        }
        $prefix = 'fixture-' + $fixture.Replace(':', '-')
        $jobs.Add(@{ prefix = $prefix; hint = $hint; fixture = $fixture; executable = $executable
            arguments = @($arguments); working_directory = $qilingRoot })
    }
    if (-not $Parallel -or $jobs.Count -eq 1) {
        foreach ($job in $jobs) {
            $status = Invoke-LoggedProcess -Executable $job.executable -Arguments $job.arguments -WorkingDirectory $qilingRoot `
                -Environment $environment -Root $PreflightRoot -Prefix $job.prefix
            if ($status.exit -ne 0) { throw "$($job.hint) failed; see $($status.stderr)." }
            [void]$script:VerifiedFixtures.Add($job.fixture)
        }
    } elseif ($jobs.Count -gt 1) {
        $jobsPath = Join-Path $PreflightRoot 'fixture-preflight-jobs.json'
        $batchJobs = @($jobs | Sort-Object -Stable -Property @{ Expression = {
            switch ($_.fixture) {
                'arm64ec_windows_runtime' { 0 }
                'arm64_windows_cpp' { 1 }
                'arm64ec_windows' { 2 }
                default { 3 }
            }
        } } | ForEach-Object {
            @{ prefix = $_.prefix; hint = $_.hint; executable = $_.executable
                arguments = @($_.arguments); working_directory = $_.working_directory }
        })
        Write-NewJson -Path $jobsPath -Value @{ schema = 1; jobs = $batchJobs }
        # Each check is a separate process: min(logical processors, 3.5-GiB reservations in available memory).
        $checkWorkers = [math]::Min([int]$script:HostResources.logical_processors, (Get-MemoryWorkerFit `
            -AvailableBytes ([int64]$script:HostResources.available_physical_memory_bytes) -PerWorkerBytes $script:ProcessResidentLimitBytes))
        if ($checkWorkers -lt 1) { throw 'Available physical memory cannot reserve one 3.5-GiB fixture check process.' }
        $status = Invoke-LoggedProcess -Executable $Python -Arguments @('-m', 'tests.tools.verify_fixture_preflights',
            '--jobs-file', $jobsPath, '--output-dir', $PreflightRoot, '--workers', [string]$checkWorkers) -WorkingDirectory $qilingRoot `
            -Environment $environment -Root $PreflightRoot -Prefix 'fixture-batch'
        foreach ($job in $jobs) {
            $jobStatusPath = Join-Path $PreflightRoot "$($job.prefix).status.json"
            if (Test-Path -LiteralPath $jobStatusPath) {
                $jobStatus = Read-JsonObject -Path $jobStatusPath
                if ($jobStatus.exit -ne 0) { throw "$($job.hint) failed; see $($jobStatus.stderr)." }
            } elseif ($status.exit -eq 0) {
                throw "$($job.hint) did not produce its verification receipt."
            }
        }
        if ($status.exit -ne 0) { throw "Fixture preflight batch failed; see $($status.stderr)." }
        foreach ($job in $jobs) { [void]$script:VerifiedFixtures.Add($job.fixture) }
    }
}

function Invoke-HostDiscovery {
    $root = New-LiveRunRoot
    $script:PreparedRunRoot = $root
    $discovery = Join-Path $root 'discovery'
    [void][IO.Directory]::CreateDirectory($discovery)
    $qilingRoot = Join-Path $WorkspaceRoot 'Qiling'
    $python = Join-Path $WorkspaceRoot '.venv/Scripts/python.exe'
    $library = Join-Path $WorkspaceRoot "build/$Backend/unicorn.dll"
    if (-not (Test-Path -LiteralPath $python -PathType Leaf) -or -not (Test-Path -LiteralPath $library -PathType Leaf)) {
        throw "Missing prepared Python/backend for $Backend. Run the existing setup/build tasks first."
    }
    if (Test-CertificationMatrixRequested) {
        Invoke-CertificationPreparation -Root $root -PreflightRoot $discovery -Python $python `
            -QilingRoot $qilingRoot -Library $library
    }
    $collectionNeedsRuntime = ($Node.Count -eq 0 -and
        (-not $Domain -or $Domain -eq 'domain_arm64ec_runtime')) -or @($Node | Where-Object {
        $_ -match '^tests/test_windows_arm64ec_runtime\.py::(TestHybridUcrtApiSet|TestHybridSupplementaryFunctionTable)::'
    }).Count -gt 0
    if ($collectionNeedsRuntime) {
        $collectionPlan = [pscustomobject]@{
            selected = @([pscustomobject]@{ lane = 'windows'; fixtures = @('arm64ec_windows_runtime') })
        }
        Invoke-SelectedFixturePreparation -Plan $collectionPlan -PreflightRoot $discovery -Python $python
    }
    $environment = Get-WindowsTestEnvironment
    $identityProbe = 'import json,os,sys,qiling; from unicorn.unicorn_py3 import unicorn as library; print(json.dumps({"backend":os.environ["ARM64EMU_BACKEND"],"backend_path":os.path.realpath(str(library.uclib._name)),"qiling_path":os.path.realpath(qiling.__file__),"python":sys.executable}))'
    $capabilityProbe = @'
import json
try:
    import qiling.extensions.r2.r2
except ImportError as error:
    print(json.dumps({"schema": 1, "requires_r2": False, "error": str(error)}))
else:
    print(json.dumps({"schema": 1, "requires_r2": True}))
'@
    $windowsPreflight = Invoke-LoggedProcess -Executable $python -Arguments @('-c', $identityProbe) `
        -WorkingDirectory $qilingRoot -Environment $environment -Root $discovery -Prefix 'windows-preflight'
    if ($windowsPreflight.exit -ne 0) { throw "Windows backend preflight failed; see $($windowsPreflight.stderr)." }
    $windowsIdentity = Read-JsonObject -Path $windowsPreflight.stdout
    if ($windowsIdentity.backend -ne $Backend -or
        [IO.Path]::GetFullPath($windowsIdentity.backend_path) -ne [IO.Path]::GetFullPath($library) -or
        [IO.Path]::GetFullPath($windowsIdentity.qiling_path) -ne [IO.Path]::GetFullPath((Join-Path $qilingRoot 'qiling/__init__.py'))) {
        throw 'Windows preflight loaded an unexpected Qiling source or backend.'
    }

    $nodesPath = $null
    if ($Node.Count -gt 0) {
        $nodesPath = Join-Path $discovery 'requested-nodes.json'
        Write-NewJson -Path $nodesPath -Value @{ schema = 1; node_ids = @($Node) }
    }
    $capability = Invoke-LoggedProcess -Executable $python -Arguments @('-c', $capabilityProbe) `
        -WorkingDirectory $qilingRoot -Environment $environment -Root $discovery -Prefix 'windows-capability'
    if ($capability.exit -ne 0) { throw "windows capability probe failed; see $($capability.stderr)." }
    Write-NewJson -Path (Join-Path $discovery 'windows-capabilities.json') -Value (Read-JsonObject -Path $capability.stdout)

    $manifest = Join-Path $discovery 'windows-collection.json'
    $windowsCollection = @('-m', 'tests.tools.run_pytest_lane', '--host', 'windows',
        '--backend', $Backend, '--tier', $Tier, '--run-root', (Join-Path $discovery 'windows-supervision'),
        '--fast-workers', '1', '--heavy-workers', '0', '--discover-manifest', $manifest)
    if ($AllowUnisolated) { $windowsCollection += '--allow-unisolated' }
    if ($nodesPath) {
        $windowsCollection += @('--nodes-file', $nodesPath)
    } elseif ($Domain -and -not $LastFailed) {
        $windowsCollection += @('--domain', $Domain)
    }
    $collection = Invoke-LoggedProcess -Executable $python -Arguments $windowsCollection `
        -WorkingDirectory $qilingRoot -Environment $environment -Root $discovery -Prefix 'windows-collection'
    if ($collection.exit -ne 0 -or -not (Test-Path -LiteralPath $manifest -PathType Leaf)) {
        throw "windows collection failed; see $($collection.stdout) and $($collection.stderr)."
    }
    return $discovery
}

function Invoke-LiveWindowsPlan {
    param([object]$Plan)

    if (@($Plan.lanes.windows.selected_node_ids).Count -eq 0) { throw 'Live execution requires selected nodes.' }
    $root = New-LiveRunRoot
    $qilingRoot = Join-Path $WorkspaceRoot 'Qiling'
    $python = Join-Path $WorkspaceRoot '.venv/Scripts/python.exe'
    $library = Join-Path $WorkspaceRoot "build/$Backend/unicorn.dll"
    if (-not (Test-Path -LiteralPath $python) -or -not (Test-Path -LiteralPath $library)) {
        throw "Missing prepared Python/backend for $Backend. Run the existing setup/build tasks first."
    }
    Write-NewJson -Path (Join-Path $root 'selected-plan.json') -Value $Plan
    $environment = Get-WindowsTestEnvironment
    $probe = 'import json,os,sys,qiling; from unicorn.unicorn_py3 import unicorn as library; print(json.dumps({"backend":os.environ["ARM64EMU_BACKEND"],"backend_path":os.path.realpath(str(library.uclib._name)),"qiling_path":os.path.realpath(qiling.__file__),"python":sys.executable}))'
    $preflight = Invoke-LoggedProcess -Executable $python -Arguments @('-c', $probe) -WorkingDirectory $qilingRoot `
        -Environment $environment -Root $RunRoot -Prefix 'windows-preflight'
    if ($preflight.exit -ne 0) { throw "Windows backend preflight failed; see $($preflight.stderr)." }
    $identity = Read-JsonObject -Path $preflight.stdout
    if ($identity.backend -ne $Backend -or [System.IO.Path]::GetFullPath($identity.backend_path) -ne [System.IO.Path]::GetFullPath($library)) {
        throw 'Windows preflight loaded a different backend than explicitly selected.'
    }
    Write-NewJson -Path (Join-Path $RunRoot 'windows-preflight.json') -Value $identity
    $nodesPath = Join-Path $RunRoot 'windows-nodes.json'
    $selected = @($Plan.lanes.windows.selected_node_ids)
    Write-NewJson -Path $nodesPath -Value @{ schema = 1; node_ids = $selected }
    $laneRoot = Join-Path $RunRoot 'windows'
    $windowsLane = $Plan.lanes.windows
    $arguments = @('-m', 'tests.tools.run_pytest_lane', '--host', 'windows', '--backend', $Backend,
        '--tier', $Tier, '--run-root', $laneRoot, '--nodes-file', $nodesPath,
        '--selection-plan', (Join-Path $RunRoot 'selected-plan.json'),
        '--fast-workers', 'logical', '--fast-waves', '--heavy-workers', [string]$windowsLane.heavy_workers,
        '--logical-cpus', [string]$Plan.host_resources.logical_processors,
        '--available-memory-bytes', [string]$Plan.host_resources.available_physical_memory_bytes,
        '--tree-limit-bytes', [string]$Plan.resource_limits.tree_resident_limit_bytes,
        '--heavy-estimate-bytes', [string]$Plan.resource_limits.heavy_worker_estimate_bytes,
        '--fast-estimate-bytes', [string]$Plan.resource_limits.fast_worker_estimate_bytes)
    if ($AllowUnisolated) { $arguments += '--allow-unisolated' }
    if ($Tier -eq 'smoke') {
        $arguments += '--overlap-phases'
    } else {
        $arguments += @('--heavy-wave-size', [string]$windowsLane.heavy_wave_size)
    }
    if ($Domain) { $arguments += @('--domain', $Domain) }
    if (@($windowsLane.heavy_first).Count -gt 0) {
        # Deep heavy-first lists can name every heavy node, so they travel in a node file, not argv.
        $heavyFirstPath = Join-Path $RunRoot 'windows-heavy-first.json'
        Write-NewJson -Path $heavyFirstPath -Value @{ schema = 1; node_ids = @($windowsLane.heavy_first) }
        $arguments += @('--heavy-first-file', $heavyFirstPath)
    }
    Write-NewJson -Path (Join-Path $RunRoot 'windows-command.json') -Value @{ executable = $python; argv = $arguments }
    $status = Invoke-LoggedProcess -Executable $python -Arguments $arguments -WorkingDirectory $qilingRoot `
        -Environment $environment -Root $RunRoot -Prefix 'windows'
    $receiptPath = Join-Path $laneRoot 'lane.json'
    $passed = Test-LiveLaneReceipt -Path $receiptPath -Lane 'windows' -Selected $selected -ExitCode $status.exit `
        -SelectedNodes @($Plan.selected | Where-Object { $_.lane -eq 'windows' })
    if ($script:LiveStopwatch.Elapsed.TotalSeconds -ge $WallBoundSeconds) { $passed = $false }
    $combined = [ordered]@{ schema = 1; backend = $Backend; tier = $Tier; previous_receipt = $script:PreviousReceiptPath
        outcome = $(if ($passed) { 'passed' } else { 'failed' }); selected_node_ids = $selected
        supervision = @{ test_data_isolation = 'disabled'; descendant_exit_accounting = 'partial'; resident_memory_limits = 'sampled' }
        lanes = @{ windows = @{ exit = $status.exit; stdout = $status.stdout; stderr = $status.stderr; receipt = $receiptPath } }
        wall_seconds = $script:LiveStopwatch.Elapsed.TotalSeconds }
    Write-NewJson -Path (Join-Path $RunRoot 'combined.json') -Value $combined
    Write-Host ("Combined $Backend/$Tier outcome: " + $combined.outcome + "; evidence: $RunRoot")
    return $(if ($passed) { 0 } else { 1 })
}

if ($CleanEvidence) {
    Invoke-CleanEvidence
    exit 0
}

if ($WslManifestPath -or $WslCapabilitiesPath -or $PSBoundParameters.ContainsKey('Distro')) {
    throw 'WSL controller inputs are no longer supported.'
}

if ($Live -and -not $AllowUnisolated) {
    throw 'Test-data isolation is unavailable; pass -AllowUnisolated to run without it. Windows Job supervision remains required.'
}

if ($Live -and $AllowUnisolated) {
    Write-Warning 'Running without test-data isolation; Windows Job supervision remains required for Python lanes. Native process creation is not exhaustively audited, and resident memory limits are sampled, not hard limits.'
}

if ($PreviousRunRoot -and -not $LastFailed) { throw 'PreviousRunRoot requires LastFailed.' }
if ($LastFailed) {
    # Resolve before discovery so it collects these exact nodes, including explicit_only ones.
    $previousFailure = Get-PreviousFailure
    $script:PreviousReceiptPath = $previousFailure.previous_receipt
    $script:Node = [string[]]$previousFailure.node_ids
}

if ($Live) {
    $script:LiveStopwatch = [Diagnostics.Stopwatch]::StartNew()
    $inputs = @($WindowsManifestPath, $WindowsCapabilitiesPath)
    $provided = @($inputs | Where-Object { $_ })
    if ($provided.Count -eq 0) {
        $discovery = Invoke-HostDiscovery
        $WindowsManifestPath = Join-Path $discovery 'windows-collection.json'
        $WindowsCapabilitiesPath = Join-Path $discovery 'windows-capabilities.json'
    } elseif ($provided.Count -ne $inputs.Count) {
        throw 'Live execution requires both the Windows manifest and capabilities, or neither.'
    }
}

$windowsItems = @(Get-ManifestItems -Document (Read-JsonObject -Path $WindowsManifestPath) -Label 'windows')
$windowsCapabilities = Get-Capabilities -Document (Read-JsonObject -Path $WindowsCapabilitiesPath)

$plan = Get-SelectedPlan -WindowsItems $windowsItems -WindowsCapabilities $windowsCapabilities
if ($LastFailed) {
    $plannedIds = @($plan.selected | ForEach-Object { $_.node_id })
    if ($plannedIds.Count -ne $Node.Count -or @(Compare-Object $plannedIds $Node -CaseSensitive).Count -ne 0) {
        throw 'Previous failed nodes are missing from the current supported selection.'
    }
}

if ($PlanOnly -and $Live) { throw 'PlanOnly and Live cannot be combined.' }
if ($Live -and @($plan.selected).Count -eq 0) {
    throw "No supported nodes selected for $Tier$(if ($Domain) { " / $Domain" }). ELF-loaded workloads are outside local tiers."
}
if ($Live -and $null -eq $script:CertificationEnvironment -and @($plan.selected | Where-Object {
        ([string]$_.node_id).StartsWith(
            'tests/test_windows_arm64ec_exception_matrix.py::TestExceptionMatrixCertification::',
            [StringComparison]::Ordinal)
    }).Count -gt 0) {
    $root = New-LiveRunRoot
    $script:PreparedRunRoot = $root
    $preflight = Join-Path $root 'preflight'
    [void][IO.Directory]::CreateDirectory($preflight)
    $python = Join-Path $WorkspaceRoot '.venv/Scripts/python.exe'
    $library = Join-Path $WorkspaceRoot "build/$Backend/unicorn.dll"
    if (-not (Test-Path -LiteralPath $python -PathType Leaf) -or -not (Test-Path -LiteralPath $library -PathType Leaf)) {
        throw "Missing prepared Python/backend for $Backend. Run the existing setup/build tasks first."
    }
    Invoke-CertificationPreparation -Root $root -PreflightRoot $preflight -Python $python `
        -QilingRoot (Join-Path $WorkspaceRoot 'Qiling') -Library $library
}
if ($Live -and @($plan.selected | Where-Object { $_.lane -eq 'windows' -and $_.fixtures.Count -gt 0 }).Count -gt 0) {
    $root = New-LiveRunRoot
    $script:PreparedRunRoot = $root
    $preflight = Join-Path $root 'preflight'
    [void][IO.Directory]::CreateDirectory($preflight)
    Invoke-SelectedFixturePreparation -Plan $plan -PreflightRoot $preflight `
        -Python (Join-Path $WorkspaceRoot '.venv/Scripts/python.exe') -Parallel:($Tier -eq 'smoke')
}
if ($PlanOnly) {
    if (-not $PlanPath) {
        throw 'PlanOnly requires -PlanPath.'
    }
    $directory = Split-Path -Parent $PlanPath
    if ($directory) {
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
    }
    $plan | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $PlanPath -Encoding utf8
    exit 0
}

if ($Live) {
    # Compilers reuse a running VCTIP; one that a test's compile starts in the test Job would outlive its phase there.
    $runnerVctipState = Join-Path $WorkspaceRoot 'build/test-runs/qiling-vctip'
    $runnerVctip = @()
    $liveExit = 1
    $liveFailure = $null
    try {
        $runnerVctip = @(Start-RunnerVctip -StateDirectory $runnerVctipState)
        $liveExit = Invoke-LiveWindowsPlan -Plan $plan
    } catch {
        $liveFailure = $_
    }
    $stopFailure = $null
    try { Stop-RunnerVctip -Records $runnerVctip -StateDirectory $runnerVctipState } catch { $stopFailure = $_ }
    if ($null -ne $stopFailure) {
        # A failed stop never hides the live run's own result; the run still fails closed.
        if ($null -ne $liveFailure -or $liveExit -ne 0) {
            [Console]::Error.WriteLine($stopFailure.Exception.Message)
        } else {
            throw "The live run exited 0, but stopping a runner VCTIP helper failed: $($stopFailure.Exception.Message)"
        }
    }
    if ($null -ne $liveFailure) { throw $liveFailure }
    exit $liveExit
}
throw 'Live controller execution requires -Live. Use -PlanOnly or the explicit cleanup task.'