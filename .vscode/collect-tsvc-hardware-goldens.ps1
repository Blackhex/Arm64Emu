[CmdletBinding()]
param(
    [string]$BuildRoot = (Join-Path $PSScriptRoot '..\build\guests\tsvc'),
    [string]$OutputPath = (Join-Path $PSScriptRoot '..\Qiling\tests\manifests\tsvc-hardware-golden.json'),
    [switch]$LibraryOnly
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$script:TsvcVariants = @(
    'arm64-mt-precise',
    'arm64-mt-fast',
    'arm64-md-precise',
    'arm64-md-fast',
    'arm64ec-mt-precise',
    'arm64ec-mt-fast',
    'arm64ec-md-precise',
    'arm64ec-md-fast'
)

function Assert-ExactKeys {
    param(
        [Collections.IDictionary]$Value,
        [string[]]$Expected,
        [string]$Label
    )
    $actual = @($Value.Keys | ForEach-Object { [string]$_ })
    $missing = @($Expected | Where-Object { $_ -cnotin $actual })
    $unknown = @($actual | Where-Object { $_ -cnotin $Expected })
    if ($missing.Count -or $unknown.Count) {
        throw "Invalid ${Label}: missing [$($missing -join ', ')]; unknown [$($unknown -join ', ')]."
    }
}

function Assert-Sha256 {
    param([object]$Value, [string]$Label)
    if ($Value -isnot [string] -or $Value -cnotmatch '^[0-9a-f]{64}$') {
        throw "$Label must be a lowercase SHA-256 digest."
    }
}

function Assert-NonEmptyText {
    param([object]$Value, [string]$Label)
    if ($Value -isnot [string] -or [string]::IsNullOrWhiteSpace($Value)) {
        throw "$Label must be non-empty text."
    }
}

function ConvertTo-TsvcHardwareGoldenDocument {
    [CmdletBinding()]
    param([Parameter(Mandatory)][Collections.IDictionary]$ReceiptDocument)

    Assert-ExactKeys $ReceiptDocument @('schema', 'host', 'variants') 'TSVC hardware receipt'
    if ($ReceiptDocument.schema -isnot [int] -and $ReceiptDocument.schema -isnot [long]) {
        throw 'TSVC hardware receipt schema must be integer 1.'
    }
    if ([int64]$ReceiptDocument.schema -ne 1) {
        throw "Unsupported TSVC hardware receipt schema: $($ReceiptDocument.schema)."
    }
    if ($ReceiptDocument.host -isnot [Collections.IDictionary]) {
        throw 'TSVC hardware receipt host must be an object.'
    }
    Assert-ExactKeys $ReceiptDocument.host @('architecture', 'cpu', 'windows_build', 'ucrt') 'TSVC hardware host'
    if ($ReceiptDocument.host.architecture -cne 'ARM64') {
        throw "TSVC hardware host architecture must be ARM64, got '$($ReceiptDocument.host.architecture)'."
    }
    Assert-NonEmptyText $ReceiptDocument.host.cpu 'TSVC hardware host CPU'
    Assert-NonEmptyText $ReceiptDocument.host.windows_build 'TSVC hardware Windows build'
    if ($ReceiptDocument.host.ucrt -isnot [Collections.IDictionary]) {
        throw 'TSVC hardware host UCRT must be an object.'
    }
    Assert-ExactKeys $ReceiptDocument.host.ucrt @('name', 'version', 'sha256') 'TSVC hardware host UCRT'
    if ($ReceiptDocument.host.ucrt.name -cne 'ucrtbase.dll') {
        throw 'TSVC hardware host UCRT name must be ucrtbase.dll.'
    }
    Assert-NonEmptyText $ReceiptDocument.host.ucrt.version 'TSVC hardware host UCRT version'
    Assert-Sha256 $ReceiptDocument.host.ucrt.sha256 'TSVC hardware host UCRT hash'

    if ($ReceiptDocument.variants -isnot [Collections.IDictionary]) {
        throw 'TSVC hardware receipt variants must be an object.'
    }
    $actualVariants = @($ReceiptDocument.variants.Keys | ForEach-Object { [string]$_ })
    $missingVariants = @($script:TsvcVariants | Where-Object { $_ -cnotin $actualVariants })
    $unknownVariants = @($actualVariants | Where-Object { $_ -cnotin $script:TsvcVariants })
    if ($missingVariants.Count -or $unknownVariants.Count) {
        throw "Invalid TSVC hardware variants: missing [$($missingVariants -join ', ')]; unknown [$($unknownVariants -join ', ')]."
    }

    $variants = [ordered]@{}
    foreach ($variant in $script:TsvcVariants) {
        $record = $ReceiptDocument.variants[$variant]
        if ($record -isnot [Collections.IDictionary]) {
            throw "TSVC hardware variant $variant must be an object."
        }
        Assert-ExactKeys $record @('executable_sha256', 'vc_runtime', 'runs') "TSVC hardware variant $variant"
        Assert-Sha256 $record.executable_sha256 "TSVC hardware variant $variant executable hash"
        $runtime = @($record.vc_runtime)
        if ($variant -like '*-mt-*' -and $runtime.Count -ne 0) {
            throw "TSVC hardware variant $variant is /MT and must not record a VC runtime."
        }
        if ($variant -like '*-md-*' -and $runtime.Count -eq 0) {
            throw "TSVC hardware variant $variant is /MD and requires app-local VC runtime records."
        }
        $runtimeNames = @()
        foreach ($item in $runtime) {
            if ($item -isnot [Collections.IDictionary]) {
                throw "TSVC hardware variant $variant VC runtime entry must be an object."
            }
            Assert-ExactKeys $item @('name', 'version', 'sha256') "TSVC hardware variant $variant VC runtime"
            Assert-NonEmptyText $item.name "TSVC hardware variant $variant VC runtime name"
            Assert-NonEmptyText $item.version "TSVC hardware variant $variant VC runtime version"
            Assert-Sha256 $item.sha256 "TSVC hardware variant $variant VC runtime hash"
            if ($variant -like '*-md-*' -and $item.name -cnotmatch '^vcruntime.*\.dll$') {
                throw "TSVC hardware variant $variant has a non-vcruntime app-local DLL: $($item.name)."
            }
            $runtimeNames += [string]$item.name
        }
        if (@($runtimeNames | Sort-Object -Unique).Count -ne $runtimeNames.Count) {
            throw "TSVC hardware variant $variant repeats a VC runtime DLL."
        }
        if (($runtimeNames -join "`n") -cne (@($runtimeNames | Sort-Object) -join "`n")) {
            throw "TSVC hardware variant $variant VC runtime records must be sorted."
        }

        $runs = @($record.runs)
        if ($runs.Count -ne 3) {
            throw "TSVC hardware variant $variant must contain exactly three runs."
        }
        $normalized = @()
        foreach ($run in $runs) {
            if ($run -isnot [Collections.IDictionary]) {
                throw "TSVC hardware variant $variant run must be an object."
            }
            Assert-ExactKeys $run @('raw_stdout_base64', 'normalized_stdout_base64') "TSVC hardware variant $variant run"
            foreach ($field in @('raw_stdout_base64', 'normalized_stdout_base64')) {
                try {
                    $bytes = [Convert]::FromBase64String([string]$run[$field])
                } catch {
                    throw "TSVC hardware variant $variant $field is not base64."
                }
                if ($bytes.Length -eq 0 -or [Convert]::ToBase64String($bytes) -cne [string]$run[$field]) {
                    throw "TSVC hardware variant $variant $field is not non-empty canonical base64."
                }
            }
            $normalized += [string]$run.normalized_stdout_base64
        }
        if (@($normalized | Sort-Object -Unique).Count -ne 1) {
            throw "TSVC hardware variant $variant normalized runs disagree."
        }
        $variants[$variant] = [ordered]@{
            executable_sha256 = [string]$record.executable_sha256
            vc_runtime = @($runtime)
            runs = @($runs)
        }
    }
    return [ordered]@{
        schema = 1
        host = [ordered]@{
            architecture = 'ARM64'
            cpu = [string]$ReceiptDocument.host.cpu
            windows_build = [string]$ReceiptDocument.host.windows_build
            ucrt = [ordered]@{
                name = 'ucrtbase.dll'
                version = [string]$ReceiptDocument.host.ucrt.version
                sha256 = [string]$ReceiptDocument.host.ucrt.sha256
            }
        }
        variants = $variants
    }
}

function Get-FileIdentity {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Name)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Required runtime is unavailable: $Path"
    }
    $item = Get-Item -LiteralPath $Path
    $version = $item.VersionInfo.FileVersionRaw
    if ($null -eq $version -or $version -eq [version]'0.0.0.0') {
        throw "Required runtime has no file version: $Path"
    }
    return [ordered]@{
        name = $Name
        version = $version.ToString()
        sha256 = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
    }
}

function ConvertTo-NormalizedTsvcOutput {
    param([Parameter(Mandatory)][byte[]]$Output)
    $encoding = [Text.Encoding]::GetEncoding(
        20127,
        [Text.EncoderFallback]::ExceptionFallback,
        [Text.DecoderFallback]::ExceptionFallback
    )
    try {
        $text = $encoding.GetString($Output)
    } catch {
        throw 'TSVC native stdout is not ASCII.'
    }
    $pattern = '(?m)^(\S+[ \t]+)[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?([ \t]+\S+)(\r?)$'
    $normalized = [Text.RegularExpressions.Regex]::Replace($text, $pattern, '$1<time>$2$3')
    return $encoding.GetBytes($normalized)
}

function Invoke-NativeTsvcRun {
    param([Parameter(Mandatory)][string]$Executable, [Parameter(Mandatory)][string]$WorkingDirectory)
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $Executable
    $start.WorkingDirectory = $WorkingDirectory
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $process = [Diagnostics.Process]::new()
    $process.StartInfo = $start
    $stdout = [IO.MemoryStream]::new()
    $stderr = [IO.MemoryStream]::new()
    try {
        if (-not $process.Start()) {
            throw "Failed to start native TSVC executable: $Executable"
        }
        $stdoutTask = $process.StandardOutput.BaseStream.CopyToAsync($stdout)
        $stderrTask = $process.StandardError.BaseStream.CopyToAsync($stderr)
        $process.WaitForExit()
        [Threading.Tasks.Task]::WaitAll(@($stdoutTask, $stderrTask))
        if ($process.ExitCode -ne 0) {
            throw "Native TSVC executable exited with $($process.ExitCode): $Executable"
        }
        if ($stderr.Length -ne 0) {
            throw "Native TSVC executable wrote stderr: $Executable"
        }
        $raw = $stdout.ToArray()
        if ($raw.Length -eq 0) {
            throw "Native TSVC executable wrote no stdout: $Executable"
        }
        $normalized = ConvertTo-NormalizedTsvcOutput -Output $raw
        return [ordered]@{
            raw_stdout_base64 = [Convert]::ToBase64String($raw)
            normalized_stdout_base64 = [Convert]::ToBase64String($normalized)
        }
    } finally {
        $process.Dispose()
        $stdout.Dispose()
        $stderr.Dispose()
    }
}

function Read-JsonHashtable {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Label)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "$Label is unavailable: $Path"
    }
    try {
        $value = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json -AsHashtable
    } catch {
        throw "Invalid $Label at ${Path}: $($_.Exception.Message)"
    }
    if ($value -isnot [Collections.IDictionary]) {
        throw "$Label must be a JSON object: $Path"
    }
    return $value
}

function Get-TsvcVariantBuild {
    param([string]$Root, [string]$Variant)
    $manifestPath = Join-Path $Root "$Variant\build.json"
    $manifest = Read-JsonHashtable $manifestPath "TSVC build manifest for $Variant"
    $expectedArchitecture = if ($Variant.StartsWith('arm64ec-')) { 'arm64ec' } else { 'arm64' }
    $expectedRuntime = if ($Variant.Contains('-md-')) { 'MD' } else { 'MT' }
    $expectedFloating = if ($Variant.EndsWith('-fast')) { 'fast' } else { 'precise' }
    $expected = [ordered]@{
        schema = 1
        id = $Variant
        architecture = $expectedArchitecture
        runtimeLibrary = $expectedRuntime
        floatingPoint = $expectedFloating
        sizeMode = 'reduced'
        cpuModel = 'ARM64_A72'
    }
    foreach ($field in $expected.Keys) {
        if ($manifest[$field] -cne $expected[$field]) {
            throw "TSVC build manifest mismatch for ${Variant}: $field."
        }
    }
    $executable = [IO.Path]::GetFullPath((Join-Path $Root "$Variant\tsvc.exe"))
    $output = $manifest.outputs.executable
    if ($output -isnot [Collections.IDictionary] -or [IO.Path]::GetFullPath([string]$output.path) -cne $executable) {
        throw "TSVC build manifest executable path mismatch for $Variant."
    }
    Assert-Sha256 $output.sha256 "TSVC build manifest executable hash for $Variant"
    if (-not (Test-Path -LiteralPath $executable -PathType Leaf)) {
        throw "TSVC executable is unavailable for ${Variant}: $executable"
    }
    $actual = (Get-FileHash -LiteralPath $executable -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -cne [string]$output.sha256) {
        throw "TSVC executable hash mismatch for ${Variant}: expected $($output.sha256), got $actual."
    }
    return [ordered]@{
        path = $executable
        sha256 = $actual
        architecture = $expectedArchitecture
        runtime = $expectedRuntime
    }
}

function Get-TsvcVcRuntime {
    param([string]$Workspace, [string]$Variant, [string]$Architecture)
    if ($Variant -notlike '*-md-*') {
        return @()
    }
    $fixtureName = if ($Architecture -eq 'arm64ec') { 'arm64ec_windows_tsvc' } else { 'arm64_windows_tsvc' }
    $fixture = Join-Path $Workspace "Qiling\examples\rootfs\$fixtureName"
    $manifest = Read-JsonHashtable (Join-Path $fixture 'windows-manifest.json') "TSVC rootfs manifest for $Variant"
    if ($manifest.samples -isnot [Collections.IDictionary] -or $manifest.samples[$Variant] -isnot [Collections.IDictionary]) {
        throw "TSVC rootfs manifest is missing variant $Variant."
    }
    $required = @($manifest.samples[$Variant].required_dlls)
    $vcNames = @($required | Where-Object {
        $_ -is [string] -and [IO.Path]::GetFileName([string]$_) -match '^vcruntime.*\.dll$'
    } | ForEach-Object { [string]$_ } | Sort-Object)
    if ($vcNames.Count -eq 0) {
        throw "TSVC rootfs manifest has no app-local VC runtime for $Variant."
    }
    $records = @{}
    foreach ($record in @($manifest.required_dlls)) {
        if ($record -is [Collections.IDictionary] -and $record.path -is [string]) {
            $records[[string]$record.path.ToLowerInvariant()] = $record
        }
    }
    $result = @()
    foreach ($relative in $vcNames) {
        $key = $relative.ToLowerInvariant()
        if (-not $records.ContainsKey($key)) {
            throw "TSVC rootfs manifest has no VC runtime record for ${Variant}: $relative."
        }
        $source = Join-Path $fixture "Windows\System32\$relative"
        $record = $records[$key]
        Assert-Sha256 $record.sha256 "TSVC rootfs VC runtime hash for $Variant/$relative"
        $identity = Get-FileIdentity -Path $source -Name ([IO.Path]::GetFileName($relative))
        if ($identity.sha256 -cne [string]$record.sha256) {
            throw "TSVC rootfs VC runtime hash mismatch for ${Variant}: $relative."
        }
        $result += [ordered]@{ source = $source; identity = $identity }
    }
    return $result
}

function Invoke-TsvcHardwareCollection {
    param([string]$Root, [string]$Destination)
    if (-not [Runtime.InteropServices.RuntimeInformation]::IsOSPlatform(
        [Runtime.InteropServices.OSPlatform]::Windows
    ) -or [Runtime.InteropServices.RuntimeInformation]::OSArchitecture -ne
        [Runtime.InteropServices.Architecture]::Arm64) {
        throw 'Collect/TSVC hardware goldens requires a native Windows ARM64 host.'
    }

    $workspace = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
    $rootPath = [IO.Path]::GetFullPath($Root)
    $systemUcrt = Join-Path $env:SystemRoot 'System32\ucrtbase.dll'
    $ucrt = Get-FileIdentity -Path $systemUcrt -Name 'ucrtbase.dll'
    $cpuNames = @(Get-CimInstance Win32_Processor | ForEach-Object { [string]$_.Name.Trim() } | Sort-Object -Unique)
    if ($cpuNames.Count -eq 0 -or @($cpuNames | Where-Object { [string]::IsNullOrWhiteSpace($_) }).Count) {
        throw 'Native ARM64 CPU identity is unavailable.'
    }

    $privateRoot = Join-Path $workspace "build\tsvc-hardware-runs\$([guid]::NewGuid().ToString('N'))"
    $variants = [ordered]@{}
    try {
        [void][IO.Directory]::CreateDirectory($privateRoot)
        foreach ($variant in $script:TsvcVariants) {
            $build = Get-TsvcVariantBuild -Root $rootPath -Variant $variant
            $runtime = @(Get-TsvcVcRuntime -Workspace $workspace -Variant $variant -Architecture $build.architecture)
            $runRoot = Join-Path $privateRoot $variant
            [void][IO.Directory]::CreateDirectory($runRoot)
            $privateExecutable = Join-Path $runRoot 'tsvc.exe'
            Copy-Item -LiteralPath $build.path -Destination $privateExecutable
            foreach ($item in $runtime) {
                Copy-Item -LiteralPath $item.source -Destination (Join-Path $runRoot $item.identity.name)
            }
            $runs = @(1..3 | ForEach-Object {
                Invoke-NativeTsvcRun -Executable $privateExecutable -WorkingDirectory $runRoot
            })
            $variants[$variant] = [ordered]@{
                executable_sha256 = $build.sha256
                vc_runtime = @($runtime | ForEach-Object { $_.identity })
                runs = $runs
            }
        }
        $receipt = @{
            schema = 1
            host = @{
                architecture = 'ARM64'
                cpu = $cpuNames -join '; '
                windows_build = [Environment]::OSVersion.Version.ToString()
                ucrt = $ucrt
            }
            variants = $variants
        }
        $document = ConvertTo-TsvcHardwareGoldenDocument -ReceiptDocument $receipt
        $destinationPath = [IO.Path]::GetFullPath($Destination)
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($destinationPath))
        $temporary = "$destinationPath.new"
        $document | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $temporary -Encoding utf8
        Move-Item -LiteralPath $temporary -Destination $destinationPath -Force
        Write-Host "Collected native ARM64 TSVC hardware goldens: $destinationPath"
    } finally {
        if (Test-Path -LiteralPath $privateRoot) {
            Remove-Item -LiteralPath $privateRoot -Recurse -Force
        }
    }
}

if (-not $LibraryOnly) {
    Invoke-TsvcHardwareCollection -Root $BuildRoot -Destination $OutputPath
}
