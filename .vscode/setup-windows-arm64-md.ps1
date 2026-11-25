param(
    [string]$System32,
    [string]$Registry,
    [string]$Ucrt,
    [string]$VcRuntimeDirectory,
    [string]$Sample,
    [string]$Rootfs,
    [switch]$VerifyOnly,
    [switch]$Overwrite,
    [ValidateSet('C', 'Cpp', 'Arm64EC', 'Arm64ECRuntime', 'Tsvc', 'TsvcArm64EC')]
    [string]$SampleSet = 'C',
    [string]$SampleManifest
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Assert-MicrosoftSignature {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    $signature = Get-AuthenticodeSignature -LiteralPath $Path
    if ($signature.Status -ne 'Valid' -or
        $signature.SignerCertificate.Subject -notmatch 'O=Microsoft Corporation(?:,|$)') {
        throw "Invalid Microsoft signature: $Path"
    }
}

function Get-VisualStudioInstallationPath {
    # Visual Studio 2026 or newer only; vswhere lists complete, non-prerelease instances.
    $vswhere = if (${env:ProgramFiles(x86)}) {
        Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    } else {
        '%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe'
    }
    if (-not (Test-Path -LiteralPath $vswhere -PathType Leaf)) {
        throw "vswhere.exe was not found at $vswhere. Install Visual Studio Build Tools 2026 or pass -VcRuntimeDirectory."
    }
    $installations = @(& $vswhere -products '*' -version '[18.0,)' -property installationPath)
    if ($LASTEXITCODE -ne 0) {
        throw "vswhere.exe failed with exit code $LASTEXITCODE."
    }
    return @($installations | Where-Object { $_ })
}

function Get-DefaultVcRuntimeDirectory {
    $candidates = foreach ($installation in @(Get-VisualStudioInstallationPath)) {
        $versionFile = Join-Path $installation 'VC/Auxiliary/Build/Microsoft.VCRedistVersion.default.txt'
        if (-not (Test-Path -LiteralPath $versionFile -PathType Leaf)) { continue }
        $versionText = (Get-Content -LiteralPath $versionFile -Raw).Trim()
        $version = $null
        if (-not [version]::TryParse($versionText, [ref]$version)) { continue }
        $architecture = Join-Path $installation "VC/Redist/MSVC/$versionText/arm64"
        if (-not (Test-Path -LiteralPath $architecture -PathType Container)) { continue }
        $runtimes = @(Get-ChildItem -LiteralPath $architecture -Directory -Filter 'Microsoft.VC*.CRT' |
            Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'vcruntime140.dll') -PathType Leaf })
        if ($runtimes.Count -eq 1) {
            [pscustomobject]@{ Version = $version; Directory = $runtimes[0].FullName }
        }
    }
    $selected = @($candidates | Sort-Object -Property Version -Descending)
    if (-not $selected) {
        throw 'No ARM64 VC runtime redistributable was found in a Visual Studio 2026 installation. Install Visual Studio Build Tools 2026 with Microsoft.VisualStudio.Component.VC.Tools.ARM64 or pass -VcRuntimeDirectory.'
    }
    return $selected[0].Directory
}

function Read-CppSampleSet {
    param([Parameter(Mandatory = $true)][string]$IndexPath)

    $indexPathFull = [IO.Path]::GetFullPath($IndexPath)
    $directory = Split-Path -Parent $indexPathFull
    $index = Get-Content -LiteralPath $indexPathFull -Raw | ConvertFrom-Json -AsHashtable
    $expectedIds = @(foreach ($linkage in @('MT', 'MD')) {
        foreach ($workload in @('hello', 'types', 'exceptions-od', 'exceptions-o2')) { "${linkage}/${workload}" }
    })
    $ids = @($index.samples | ForEach-Object { [string]$_.id })
    if ($index.schema -ne 1 -or $index.architecture -cne 'arm64' -or $ids.Count -ne 8 -or
        (($ids | Sort-Object) -join ',') -cne (($expectedIds | Sort-Object) -join ',')) {
        throw 'C++ sample IDs do not match the required matrix.'
    }

    foreach ($entry in $index.samples) {
        $identity = [string]$entry.id
        if ([string]$entry.manifest -cne "$identity/build.json") { throw "Invalid build manifest path: $identity" }
        $manifestPath = Join-Path $directory $entry.manifest
        $build = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -AsHashtable
        $parts = $identity.Split('/')
        $optimization = if ($parts[1] -eq 'exceptions-o2') { 'O2' } else { 'Od' }
        if ($build.id -cne $identity -or $build.language -cne 'C++' -or
            $build.runtimeLibrary -cne $parts[0] -or $build.sample -cne $parts[1] -or
            $build.optimization -cne $optimization -or $entry.runtimeLibrary -cne $parts[0] -or
            $entry.sample -cne $parts[1] -or $entry.optimization -cne $optimization) {
            throw "C++ build identity mismatch: $identity"
        }

        $arguments = @($build.compiler.arguments)
        foreach ($flag in @('/TP', '/EHsc', '/GR', '/arch:armv8.0', "/$($parts[0])", "/$optimization")) {
            if ($flag -cnotin $arguments) { throw "Missing C++ build flag $flag for $identity" }
        }
        if (@($arguments | Where-Object { $_ -match '^/(ENTRY|NODEFAULTLIB|MTd$|MDd$)' }).Count -or
            ($optimization -eq 'O2' -and ('/Od' -in $arguments -or '/Ob0' -in $arguments))) {
            throw "Unsupported C++ build flags: $identity"
        }

        foreach ($output in @(@{ Path = $build.outputs.executable; Hash = $build.outputs.executableSha256 },
                               @{ Path = $build.outputs.map; Hash = $build.outputs.mapSha256 })) {
            $file = [IO.Path]::GetFullPath($output.Path)
            if ((Split-Path -Parent $file) -ine (Split-Path -Parent ([IO.Path]::GetFullPath($manifestPath)))) {
                throw "C++ output path escaped its identity: $identity"
            }
            if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ine $output.Hash) {
                throw "C++ output hash mismatch: $identity"
            }
        }

        [pscustomobject]@{ Id = $identity; Path = [string]$build.outputs.executable }
    }
}

function Read-Arm64ECSampleSet {
    param(
        [Parameter(Mandatory = $true)][string]$IndexPath,
        [switch]$Runtime,
        [switch]$FixtureOnly
    )

    if ($FixtureOnly -and -not $Runtime) { throw 'FixtureOnly applies only to runtime sample sets.' }

    $workspace = Split-Path -Parent $PSScriptRoot
    $python = Join-Path $workspace '.venv/Scripts/python.exe'
    $validator = Join-Path $workspace 'Qiling/examples/scripts/arm64ec_build_contract.py'
    $contractArguments = @($validator, '--index', $IndexPath)
    if ($Runtime) {
        $contractArguments += '--runtime'
        if ($FixtureOnly) { $contractArguments += '--fixture-only' }
    }
    $output = @(& $python @contractArguments --json 2>&1)
    if ($LASTEXITCODE -ne 0) {
        $contract = if ($Runtime) { 'runtime' } else { 'foundation' }
        throw "ARM64EC sample manifest did not satisfy the $contract build contract: $($output -join [Environment]::NewLine)"
    }
    return (($output -join [Environment]::NewLine) | ConvertFrom-Json -AsHashtable)
}

function Read-TsvcSampleSet {
    param(
        [Parameter(Mandatory = $true)][string]$IndexPath,
        [Parameter(Mandatory = $true)][ValidateSet('arm64', 'arm64ec')][string]$Architecture,
        [switch]$FixtureOnly
    )

    $workspace = Split-Path -Parent $PSScriptRoot
    $validator = Join-Path $workspace 'Qiling/examples/scripts/arm64ec_build_contract.py'
    $arguments = @($validator, '--index', $IndexPath, '--tsvc-architecture', $Architecture, '--json')
    if ($FixtureOnly) { $arguments += '--fixture-only' }
    $output = @(& $script:python @arguments 2>&1)
    if ($LASTEXITCODE -ne 0) {
        throw "TSVC sample manifest did not satisfy the Task 2 build contract: $($output -join [Environment]::NewLine)"
    }
    return (($output -join [Environment]::NewLine) | ConvertFrom-Json -AsHashtable)
}

function Assert-Arm64ECRuntimeSourceSignatures {
    param(
        [Parameter(Mandatory = $true)][string]$Interpreter,
        [Parameter(Mandatory = $true)][string]$CollectorPath,
        [Parameter(Mandatory = $true)][string]$IndexPath,
        [Parameter(Mandatory = $true)][string]$System32Path,
        [Parameter(Mandatory = $true)][object[]]$Samples,
        [string[]]$Overrides = @()
    )

    # Read-only reuse of the collector's own validated-sample and per-identity
    # closure algorithms; the setup script neither duplicates them nor adds a flag.
    $closure = @'
import json
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
import dllscollector

index = Path(sys.argv[2])
system32 = Path(sys.argv[3])
samples = {}
overrides = {}
rest = sys.argv[4:]
while rest:
    kind, name, value = rest[0], rest[1], rest[2]
    rest = rest[3:]
    if kind == 'sample':
        samples[name] = Path(value)
    else:
        overrides[name] = Path(value)

resolved = dllscollector.validated_runtime_samples(index, samples)[0]
files = dllscollector.collect_arm64_sample_set(
    system32, resolved, dll_overrides=overrides, architecture='arm64ec',
    allow_existing_overrides=True)[0]
print(json.dumps(sorted({str(Path(item.source_path)) for item in files})))
'@

    $bridge = @('-c', $closure, (Split-Path -Parent $CollectorPath), $IndexPath, $System32Path)
    foreach ($entry in $Samples) { $bridge += @('sample', [string]$entry['Id'], [string]$entry['Path']) }
    for ($position = 0; $position -lt $Overrides.Count; $position += 2) {
        $bridge += @('override', $Overrides[$position], $Overrides[$position + 1])
    }

    $output = @(& $Interpreter @bridge 2>&1)
    if ($LASTEXITCODE -ne 0) {
        throw "ARM64EC runtime source closure could not be resolved: $($output -join [Environment]::NewLine)"
    }
    foreach ($source in @(($output -join [Environment]::NewLine) | ConvertFrom-Json)) {
        Assert-MicrosoftSignature -Path $source
    }
}

function Assert-TsvcNativeSourceSignatures {
    param(
        [Parameter(Mandatory = $true)][string]$Interpreter,
        [Parameter(Mandatory = $true)][string]$CollectorPath,
        [Parameter(Mandatory = $true)][string]$System32Path,
        [Parameter(Mandatory = $true)][object[]]$Samples,
        [string[]]$Overrides = @()
    )

    $closure = @'
import json
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
import dllscollector

system32 = Path(sys.argv[2])
samples = {}
overrides = {}
rest = sys.argv[3:]
while rest:
    kind, name, value = rest[0], rest[1], rest[2]
    rest = rest[3:]
    if kind == 'sample':
        samples[name] = Path(value)
    else:
        overrides[name] = Path(value)

files = dllscollector.collect_arm64_sample_set(
    system32, samples, dll_overrides=overrides, architecture='arm64',
    allow_existing_overrides=True)[0]
print(json.dumps(sorted({str(Path(item.source_path)) for item in files})))
'@

    $bridge = @('-c', $closure, (Split-Path -Parent $CollectorPath), $System32Path)
    foreach ($entry in $Samples) { $bridge += @('sample', [string]$entry['Id'], [string]$entry['Path']) }
    for ($position = 0; $position -lt $Overrides.Count; $position += 2) {
        $bridge += @('override', $Overrides[$position], $Overrides[$position + 1])
    }

    $output = @(& $Interpreter @bridge 2>&1)
    if ($LASTEXITCODE -ne 0) {
        throw "TSVC native source closure could not be resolved: $($output -join [Environment]::NewLine)"
    }
    foreach ($source in @(($output -join [Environment]::NewLine) | ConvertFrom-Json)) {
        Assert-MicrosoftSignature -Path $source
    }
}

$workspace = Split-Path -Parent $PSScriptRoot
$python = Join-Path $workspace '.venv/Scripts/python.exe'
$collector = Join-Path $workspace 'Qiling/examples/scripts/dllscollector.py'
$staticRoot = [IO.Path]::GetFullPath((Join-Path $workspace 'Qiling/examples/rootfs/arm64_windows')).TrimEnd('\', '/')
$dynamicCRoot = Join-Path $workspace 'Qiling/examples/rootfs/arm64_windows_md'
$cppRoot = Join-Path $workspace 'Qiling/examples/rootfs/arm64_windows_cpp'
$x64Root = Join-Path $workspace 'Qiling/examples/rootfs/x8664_windows'
$foundationRoot = Join-Path $workspace 'Qiling/examples/rootfs/arm64ec_windows'
$runtimeRoot = Join-Path $workspace 'Qiling/examples/rootfs/arm64ec_windows_runtime'
$tsvcRoot = Join-Path $workspace 'Qiling/examples/rootfs/arm64_windows_tsvc'
$tsvcArm64ECRoot = Join-Path $workspace 'Qiling/examples/rootfs/arm64ec_windows_tsvc'
# The runtime identities are fixed by the Stage 2 build contract.
$runtimeIdentities = @(foreach ($linkage in @('MT', 'MD')) {
    foreach ($workload in @('c-hello', 'cpp-hello', 'cpp-types')) { "${linkage}/${workload}" }
})

if ($SampleSet -in @('Cpp', 'Arm64EC', 'Arm64ECRuntime', 'Tsvc', 'TsvcArm64EC') -and $Sample) { throw 'Sample applies only to the C fixture.' }
if ($SampleSet -eq 'C' -and $SampleManifest) { throw 'SampleManifest applies only to sample-set fixtures.' }
if ($SampleSet -eq 'Arm64EC' -and ($PSBoundParameters.ContainsKey('Ucrt') -or $PSBoundParameters.ContainsKey('VcRuntimeDirectory'))) {
    throw 'ARM64EC foundation setup does not accept UCRT or VC runtime overrides.'
}
$runtimeDefaultUcrt = $false
if (-not $VerifyOnly) {
    if ($SampleSet -in @('C', 'Cpp') -and -not $PSBoundParameters.ContainsKey('VcRuntimeDirectory')) {
        $VcRuntimeDirectory = Get-DefaultVcRuntimeDirectory
    } elseif ($SampleSet -in @('Arm64ECRuntime', 'Tsvc', 'TsvcArm64EC')) {
        if (-not $PSBoundParameters.ContainsKey('Ucrt')) {
            $retainedUcrt = Join-Path $workspace 'build/windows11-arm64-23h2-ucrt/ucrtbase.dll'
            if (Test-Path -LiteralPath $retainedUcrt -PathType Leaf) {
                $Ucrt = $retainedUcrt
                $runtimeDefaultUcrt = $true
            }
        }
        if (-not $PSBoundParameters.ContainsKey('VcRuntimeDirectory')) {
            $effectiveSystem32 = if ($System32) { $System32 } else { Join-Path $staticRoot 'Windows/System32' }
            $missingVcRuntime = @(@('vcruntime140.dll', 'msvcp140.dll') | Where-Object {
                -not (Test-Path -LiteralPath (Join-Path $effectiveSystem32 $_) -PathType Leaf)
            })
            if ($missingVcRuntime.Count -ne 0) { $VcRuntimeDirectory = Get-DefaultVcRuntimeDirectory }
        }
    }
}

if ($SampleSet -eq 'Cpp') {
    if (-not $Rootfs) { $Rootfs = $cppRoot }
    if (-not $SampleManifest) { $SampleManifest = Join-Path $workspace 'build/guests/arm64_windows_cpp/samples.json' }
    $cppSamples = @(Read-CppSampleSet -IndexPath $SampleManifest)
} elseif ($SampleSet -eq 'Arm64EC') {
    if (-not $Rootfs) { $Rootfs = $foundationRoot }
    if (-not $SampleManifest) { $SampleManifest = Join-Path $workspace 'build/guests/arm64ec_windows/samples.json' }
    $arm64ecBuilds = Read-Arm64ECSampleSet -IndexPath $SampleManifest
    $hybridSamples = @($arm64ecBuilds.Samples)
    $hybridPeers = @($arm64ecBuilds.Peers)
} elseif ($SampleSet -eq 'Arm64ECRuntime') {
    if (-not $Rootfs) { $Rootfs = $runtimeRoot }
    if (-not $SampleManifest) { $SampleManifest = Join-Path $workspace 'build/guests/arm64ec_windows_runtime/samples.json' }
    if ($VerifyOnly) {
        $runtimeBuilds = Read-Arm64ECSampleSet -IndexPath $SampleManifest -Runtime -FixtureOnly
    } else {
        $runtimeBuilds = Read-Arm64ECSampleSet -IndexPath $SampleManifest -Runtime
    }
    $runtimeSamples = @($runtimeBuilds.Samples)
    # A runtime workload never grants guest-built provenance to a CRT DLL.
    if (@($runtimeBuilds.Peers | Where-Object { $null -ne $_ }).Count -ne 0) {
        throw 'ARM64EC runtime setup does not accept guest-built runtime DLLs.'
    }
    $observedIdentities = @($runtimeSamples | ForEach-Object { [string]$_['Id'] })
    if ($observedIdentities.Count -ne 6 -or
        (($observedIdentities | Sort-Object) -join ',') -cne (($runtimeIdentities | Sort-Object) -join ',')) {
        throw 'ARM64EC runtime sample IDs do not match the required matrix.'
    }
} elseif ($SampleSet -in @('Tsvc', 'TsvcArm64EC')) {
    $tsvcArchitecture = if ($SampleSet -eq 'Tsvc') { 'arm64' } else { 'arm64ec' }
    if (-not $Rootfs) {
        $Rootfs = if ($SampleSet -eq 'Tsvc') { $tsvcRoot } else { $tsvcArm64ECRoot }
    }
    if (-not $SampleManifest) { $SampleManifest = Join-Path $workspace 'build/guests/tsvc/samples.json' }
    $tsvcBuilds = if ($VerifyOnly) {
        Read-TsvcSampleSet -IndexPath $SampleManifest -Architecture $tsvcArchitecture -FixtureOnly
    } else {
        Read-TsvcSampleSet -IndexPath $SampleManifest -Architecture $tsvcArchitecture
    }
    $tsvcSamples = @($tsvcBuilds.Samples)
} else {
    if (-not $Rootfs) { $Rootfs = $dynamicCRoot }
    if (-not $Sample) { $Sample = Join-Path $workspace 'build/guests/arm64_windows_md/hello.exe' }
}

$root = [IO.Path]::GetFullPath($Rootfs).TrimEnd('\', '/')

$protectedRoots = @($staticRoot)
if ($SampleSet -eq 'Cpp') { $protectedRoots += $dynamicCRoot }
if ($SampleSet -eq 'Arm64EC') { $protectedRoots += @($dynamicCRoot, $cppRoot, $x64Root) }
if ($SampleSet -eq 'Arm64ECRuntime') {
    $protectedRoots += @($dynamicCRoot, $cppRoot, $x64Root, $foundationRoot)
    # A supplied acquisition or CRT input is protected in both directions as well.
    if ($System32) { $protectedRoots += $System32 }
    if ($Registry) { $protectedRoots += $Registry }
    if ($Ucrt) { $protectedRoots += $Ucrt }
    if ($VcRuntimeDirectory) { $protectedRoots += $VcRuntimeDirectory }
} elseif ($SampleSet -in @('Tsvc', 'TsvcArm64EC')) {
    $protectedRoots += @($dynamicCRoot, $cppRoot, $x64Root, $foundationRoot, $runtimeRoot)
    $protectedRoots += if ($SampleSet -eq 'Tsvc') { $tsvcArm64ECRoot } else { $tsvcRoot }
    $sampleManifestFull = [IO.Path]::GetFullPath($SampleManifest)
    $protectedRoots += @($sampleManifestFull, (Split-Path -Parent $sampleManifestFull))
    foreach ($entry in $tsvcSamples) {
        $samplePath = [IO.Path]::GetFullPath([string]$entry['Path'])
        $protectedRoots += @($samplePath, (Split-Path -Parent $samplePath))
    }
    if ($System32) { $protectedRoots += $System32 }
    if ($Registry) { $protectedRoots += $Registry }
    if ($Ucrt) { $protectedRoots += $Ucrt }
    if ($VcRuntimeDirectory) { $protectedRoots += $VcRuntimeDirectory }
} else {
    $protectedRoots += $runtimeRoot
    if ($SampleSet -in @('C', 'Cpp') -and $VcRuntimeDirectory) { $protectedRoots += $VcRuntimeDirectory }
}
foreach ($protected in $protectedRoots) {
    $protected = [IO.Path]::GetFullPath($protected).TrimEnd('\', '/')
    if ($root.Equals($protected, [StringComparison]::OrdinalIgnoreCase) -or
        ($root + '\').StartsWith($protected + '\', [StringComparison]::OrdinalIgnoreCase) -or
        ($protected + '\').StartsWith($root + '\', [StringComparison]::OrdinalIgnoreCase)) {
        if ($SampleSet -eq 'Cpp') { throw 'C++ output must not overlap an existing C fixture.' }
        if ($SampleSet -eq 'Arm64EC') { throw 'ARM64EC foundation fixture must not overlap an existing fixture.' }
        if ($SampleSet -eq 'Arm64ECRuntime') { throw 'ARM64EC runtime fixture must not overlap an existing fixture.' }
        if ($SampleSet -in @('Tsvc', 'TsvcArm64EC')) { throw 'TSVC fixture must not overlap an existing fixture.' }
        throw 'Dynamic output must not overlap the static fixture.'
    }
}

$ancestor = [IO.DirectoryInfo]::new($root)
while ($null -ne $ancestor) {
    if (Test-Path -LiteralPath $ancestor.FullName) {
        $item = Get-Item -LiteralPath $ancestor.FullName -Force
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw 'Dynamic output must not use a junction or symbolic-link ancestor.'
        }
    }
    $ancestor = $ancestor.Parent
}

$expectedHash = '5e693cedd61141542b3ba319cf24d91d2915ee27ed6b1a0b8e11b5d289359cf9'

function Assert-UcrtPin {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    $file = Get-Item -LiteralPath $Path
    if ($file.Length -ne 2041904 -or (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant() -ne $expectedHash) {
        throw "UCRT pin mismatch: $Path"
    }

    if ($file.VersionInfo.FileVersionRaw.ToString() -ne '10.0.22621.7582') {
        throw "UCRT version mismatch: $Path"
    }

    Assert-MicrosoftSignature -Path $Path
}

$collectorArch = if ($SampleSet -in @('Arm64EC', 'Arm64ECRuntime', 'TsvcArm64EC')) { 'arm64ec' } else { 'arm64' }
$verificationArguments = @($collector, '--arch', $collectorArch, '--rootfs', $root)
if ($SampleSet -in @('Arm64ECRuntime', 'TsvcArm64EC')) {
    $verificationArguments += @('--arm64ec-runtime-index', $SampleManifest)
    $selectedRuntimeSamples = if ($SampleSet -eq 'Arm64ECRuntime') { $runtimeSamples } else { $tsvcSamples }
    foreach ($entry in $selectedRuntimeSamples) { $verificationArguments += @('--sample-set', $entry['Id'], $entry['Path']) }
} elseif ($SampleSet -eq 'Arm64EC') {
    foreach ($entry in $hybridSamples) { $verificationArguments += @('--sample-set', $entry['Id'], $entry['Path']) }
} elseif ($SampleSet -eq 'Cpp') {
    foreach ($entry in $cppSamples) { $verificationArguments += @('--sample-set', $entry.Id, $entry.Path) }
} elseif ($SampleSet -eq 'Tsvc') {
    foreach ($entry in $tsvcSamples) { $verificationArguments += @('--sample-set', $entry['Id'], $entry['Path']) }
} else {
    $verificationArguments += @('--sample', $Sample)
}
$arguments = @($verificationArguments)

if ($VerifyOnly) {
    if ($SampleSet -notin @('Arm64EC', 'Arm64ECRuntime')) { Assert-UcrtPin -Path (Join-Path $root 'Windows/System32/ucrtbase.dll') }
    & $python @arguments '--verify-only'
    if ($LASTEXITCODE -ne 0) { throw 'ARM64EC fixture operation failed.' }
} else {
    if (-not $System32) { $System32 = Join-Path $staticRoot 'Windows/System32' }
    if (-not $Registry) { $Registry = Join-Path $staticRoot 'Windows/registry' }

    $arguments += @('--system32', $System32, '--registry', $Registry)

    if ($SampleSet -eq 'Arm64EC') {
        foreach ($peer in $hybridPeers) {
            $arguments += @('--dll-override', $peer['name'], $peer['path'])
        }
    } elseif ($SampleSet -in @('Arm64ECRuntime', 'TsvcArm64EC')) {
        # Reuse retained defaults when available, while preserving explicitly supplied inputs.
        $runtimeOverrides = @()
        if ($Ucrt) {
            if ($SampleSet -eq 'TsvcArm64EC' -or $runtimeDefaultUcrt) {
                Assert-UcrtPin -Path $Ucrt
            } else {
                Assert-MicrosoftSignature -Path $Ucrt
            }
            $runtimeOverrides += @('ucrtbase.dll', $Ucrt)
        }
        if ($VcRuntimeDirectory) {
            foreach ($name in @('vcruntime140.dll', 'vcruntime140_1.dll', 'vcruntime140_threads.dll',
                                'msvcp140.dll', 'msvcp140_1.dll', 'msvcp140_2.dll',
                                'msvcp140_atomic_wait.dll', 'msvcp140_codecvt_ids.dll', 'concrt140.dll')) {
                $source = Join-Path $VcRuntimeDirectory $name
                if (Test-Path -LiteralPath $source -PathType Leaf) {
                    Assert-MicrosoftSignature -Path $source
                    $runtimeOverrides += @($name, $source)
                }
            }
        }
        # A runtime fixture exempts no required module, so the signature of every
        # actually selected source - including the ones the collector resolves by
        # itself - is checked before the collector process can write anything.
        Assert-Arm64ECRuntimeSourceSignatures -Interpreter $python -CollectorPath $collector `
            -IndexPath $SampleManifest -System32Path $System32 `
            -Samples $(if ($SampleSet -eq 'Arm64ECRuntime') { $runtimeSamples } else { $tsvcSamples }) `
            -Overrides $runtimeOverrides
        for ($position = 0; $position -lt $runtimeOverrides.Count; $position += 2) {
            $arguments += @('--dll-override', $runtimeOverrides[$position], $runtimeOverrides[$position + 1])
        }
    } else {
        if (-not $Ucrt) { $Ucrt = Join-Path $workspace 'build/windows11-arm64-23h2-ucrt/ucrtbase.dll' }
        Assert-UcrtPin -Path $Ucrt
        $arguments += @('--dll-override', 'ucrtbase.dll', $Ucrt)
        $nativeOverrides = @('ucrtbase.dll', $Ucrt)

        $runtimeNames = @('vcruntime140.dll', 'vcruntime140_1.dll', 'vcruntime140_threads.dll')
        if ($SampleSet -eq 'Cpp') {
            $runtimeNames += @('msvcp140.dll', 'msvcp140_1.dll', 'msvcp140_2.dll',
                               'msvcp140_atomic_wait.dll', 'msvcp140_codecvt_ids.dll', 'concrt140.dll')
        }

        foreach ($name in $runtimeNames) {
            $source = Join-Path $VcRuntimeDirectory $name
            if (Test-Path -LiteralPath $source -PathType Leaf) {
                $arguments += @('--dll-override', $name, $source)
                $nativeOverrides += @($name, $source)
            }
        }
        if ($SampleSet -eq 'Tsvc') {
            Assert-TsvcNativeSourceSignatures -Interpreter $python -CollectorPath $collector `
                -System32Path $System32 -Samples $tsvcSamples -Overrides $nativeOverrides
        }
    }

    if ($Overwrite) { $arguments += '--overwrite' }

    & $python @arguments
    if ($LASTEXITCODE -ne 0) { throw 'ARM64EC fixture operation failed.' }

    $manifestPath = Join-Path $root 'windows-manifest.json'
    $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -AsHashtable
    if ($SampleSet -eq 'Arm64EC') {
        $manifest.foundation = @{
            runtime = 'none'
            cache = 'disabled'
            cpu = 'ARM64_A72'
            view_schema = 1
        }
    } elseif ($SampleSet -notin @('Arm64ECRuntime', 'TsvcArm64EC')) {
        $manifest.runtime = @{
            ucrt_release = 'Windows 11 23H2'
            ucrt_sha256 = $expectedHash
            ucrt_source = [IO.Path]::GetFullPath($Ucrt)
            ucrt_download_uri = 'https://msdl.microsoft.com/download/symbols/ucrtbase.dll/15FCE4811f3000/ucrtbase.dll'
        }
        if ($SampleSet -in @('Cpp', 'Tsvc')) {
            $manifest.runtime.sample_set = 'Cpp'
            if ($SampleSet -eq 'Tsvc') { $manifest.runtime.sample_set = 'Tsvc' }
            $manifest.runtime.linkages = @('MT', 'MD')
        } else {
            $manifest.runtime.linkage = 'MD'
        }
    }

    $hiveOrigins = @{}
    $sourceRoot = Split-Path -Parent (Split-Path -Parent ([IO.Path]::GetFullPath($Registry)))
    $sourceAcquisition = Join-Path $sourceRoot 'acquisition-manifest.json'
    if (Test-Path -LiteralPath $sourceAcquisition -PathType Leaf) {
        $acquisition = Get-Content -LiteralPath $sourceAcquisition -Raw | ConvertFrom-Json -AsHashtable
        foreach ($known in $acquisition.registryHives) {
            $key = [IO.Path]::GetFileName($known.path).ToLowerInvariant()
            $hiveOrigins[$key] = $known
        }
    }

    foreach ($entry in $manifest.required_hives) {
        $entry.origin = 'copied-private-ARM64-source-hive'
        $known = $hiveOrigins[[string]$entry.name.ToLowerInvariant()]
        if ($null -ne $known -and $known.sha256 -eq $entry.sha256 -and $known.origin) {
            $entry.origin = $known.origin
            if ($known.origin -eq 'empty-runtime-hive-created-with-Microsoft-offreg') {
                $entry.generated = 'empty'
            }
        }
    }

    $manifest | ConvertTo-Json -Depth 16 | Set-Content -LiteralPath $manifestPath -Encoding utf8

    & $python @verificationArguments '--verify-only'
    if ($LASTEXITCODE -ne 0) { throw 'Collected dynamic fixture did not verify.' }
}

$manifest = Get-Content -LiteralPath (Join-Path $root 'windows-manifest.json') -Raw | ConvertFrom-Json -AsHashtable
if ($SampleSet -eq 'Arm64EC') {
    $foundation = $manifest['foundation']
    if ($foundation['runtime'] -cne 'none' -or $foundation['cache'] -cne 'disabled' -or
        $foundation['cpu'] -cne 'ARM64_A72' -or $foundation['view_schema'] -ne 1) {
        throw 'ARM64EC foundation manifest does not match the selected contract.'
    }
} elseif ($SampleSet -in @('Arm64ECRuntime', 'TsvcArm64EC')) {
    $runtime = $manifest['runtime']
    $runtimeSampleSet = if ($SampleSet -eq 'Arm64ECRuntime') { 'arm64ec-runtime' } else { 'tsvc-arm64ec' }
    if ($manifest.ContainsKey('foundation') -or $runtime['schema'] -ne 1 -or
        $runtime['sample_set'] -cne $runtimeSampleSet -or
        (@($runtime['linkages']) -join ',') -cne 'MT,MD' -or
        $runtime['cpu'] -cne 'ARM64_A72' -or $runtime['view_schema'] -ne 1 -or
        $runtime['policy'] -cne 'arm64ec-runtime-v1') {
        throw 'ARM64EC runtime manifest does not match the selected contract.'
    }
} else {
    $runtime = $manifest.runtime
    if ($runtime['ucrt_release'] -cne 'Windows 11 23H2' -or
        $runtime['ucrt_sha256'] -ine $expectedHash) {
        throw 'Runtime manifest UCRT pin does not match the selected contract.'
    }
}
if ($SampleSet -in @('Cpp', 'Tsvc')) {
    $expectedSampleSet = if ($SampleSet -eq 'Cpp') { 'Cpp' } else { 'Tsvc' }
    if ($runtime['sample_set'] -cne $expectedSampleSet -or (@($runtime['linkages']) -join ',') -cne 'MT,MD') {
        throw "$SampleSet runtime manifest does not match the selected contract."
    }
} elseif ($SampleSet -eq 'C' -and $runtime['linkage'] -cne 'MD') {
    throw 'Dynamic runtime manifest does not match the selected contract.'
}

foreach ($entry in $manifest.required_dlls) {
    # A manifest claiming guest-built origin is not authority to skip a signature.
    if ($SampleSet -in @('Arm64ECRuntime', 'TsvcArm64EC') -or
        -not $entry.ContainsKey('origin_kind') -or $entry['origin_kind'] -ne 'guest-built') {
        Assert-MicrosoftSignature -Path (Join-Path $root ('Windows/System32/' + $entry.path))
    }
}

Write-Output "Verified Windows ARM64 $SampleSet fixture: $root"