param(
    [string]$System32,
    [string]$Registry,
    [string]$Ucrt,
    [string]$VcRuntimeDirectory = 'C:/Program Files/Microsoft Visual Studio/2022/Community/VC/Redist/MSVC/14.44.35112/arm64/Microsoft.VC143.CRT',
    [string]$Sample,
    [string]$Rootfs,
    [switch]$VerifyOnly,
    [switch]$Overwrite,
    [ValidateSet('C', 'Cpp', 'Arm64EC')]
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
    param([Parameter(Mandatory = $true)][string]$IndexPath)

    $indexPathFull = [IO.Path]::GetFullPath($IndexPath)
    $directory = Split-Path -Parent $indexPathFull
    $index = Get-Content -LiteralPath $indexPathFull -Raw | ConvertFrom-Json -AsHashtable
    $expectedIds = @('mixed-image', 'ec-exe-x64-dll', 'x64-exe-ec-dll')
    $ids = @($index.samples | ForEach-Object { [string]$_.id })
    if ($index.schema -ne 1 -or $index.architecture -cne 'arm64ec' -or
        $index.runtime -cne 'none' -or $index.cpuModel -cne 'ARM64_A72' -or
        $ids.Count -ne 3 -or (($ids | Sort-Object) -join ',') -cne (($expectedIds | Sort-Object) -join ',')) {
        throw 'ARM64EC sample IDs do not match the required foundation matrix.'
    }

    $samples = @()
    $peers = @{}
    foreach ($entry in $index.samples) {
        $identity = [string]$entry.id
        if ([string]$entry.manifest -cne "$identity/build.json") { throw "Invalid ARM64EC build manifest path: $identity" }
        $manifestPath = Join-Path $directory $entry.manifest
        $build = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -AsHashtable
        if ($build.id -cne $identity -or $build.runtime -cne 'none' -or $build.cpuModel -cne 'ARM64_A72' -or
            $build.entryArchitecture -cne $entry.entryArchitecture) {
            throw "ARM64EC build identity mismatch: $identity"
        }

        foreach ($module in $build.modules) {
            $file = [IO.Path]::GetFullPath((Join-Path (Split-Path -Parent $manifestPath) $module.file))
            if ((Split-Path -Parent $file) -ine (Split-Path -Parent ([IO.Path]::GetFullPath($manifestPath)))) {
                throw "ARM64EC output path escaped its identity: $identity"
            }
            if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ine $module.sha256) {
                throw "ARM64EC output hash mismatch: $identity"
            }
            if ($module.name -ceq 'fixture.exe') {
                $samples += [pscustomobject]@{ Id = $identity; Path = $file }
            } elseif ($module.name -cin @('x64peer.dll', 'ecpeer.dll')) {
                $peers[$module.name] = [pscustomobject]@{ Name = [string]$module.name; Path = $file; Sha256 = [string]$module.sha256 }
            }
        }
    }

    if ($samples.Count -ne 3 -or $peers.Count -ne 2 -or -not $peers.ContainsKey('x64peer.dll') -or -not $peers.ContainsKey('ecpeer.dll')) {
        throw 'ARM64EC sample manifest does not contain the three fixtures and two peer DLLs.'
    }

    [pscustomobject]@{ Samples = $samples; Peers = @($peers['x64peer.dll'], $peers['ecpeer.dll']) }
}

$workspace = Split-Path -Parent $PSScriptRoot
$python = Join-Path $workspace '.venv/Scripts/python.exe'
$collector = Join-Path $workspace 'Qiling/examples/scripts/dllscollector.py'
$staticRoot = [IO.Path]::GetFullPath((Join-Path $workspace 'Qiling/examples/rootfs/arm64_windows')).TrimEnd('\', '/')
$dynamicCRoot = Join-Path $workspace 'Qiling/examples/rootfs/arm64_windows_md'
$cppRoot = Join-Path $workspace 'Qiling/examples/rootfs/arm64_windows_cpp'
$x64Root = Join-Path $workspace 'Qiling/examples/rootfs/x8664_windows'

if ($SampleSet -in @('Cpp', 'Arm64EC') -and $Sample) { throw 'Sample applies only to the C fixture.' }
if ($SampleSet -eq 'C' -and $SampleManifest) { throw 'SampleManifest applies only to sample-set fixtures.' }
if ($SampleSet -eq 'Arm64EC' -and ($PSBoundParameters.ContainsKey('Ucrt') -or $PSBoundParameters.ContainsKey('VcRuntimeDirectory'))) {
    throw 'ARM64EC foundation setup does not accept UCRT or VC runtime overrides.'
}

if ($SampleSet -eq 'Cpp') {
    if (-not $Rootfs) { $Rootfs = $cppRoot }
    if (-not $SampleManifest) { $SampleManifest = Join-Path $workspace 'build/guests/arm64_windows_cpp/samples.json' }
    $cppSamples = @(Read-CppSampleSet -IndexPath $SampleManifest)
} elseif ($SampleSet -eq 'Arm64EC') {
    if (-not $Rootfs) { $Rootfs = Join-Path $workspace 'Qiling/examples/rootfs/arm64ec_windows' }
    if (-not $SampleManifest) { $SampleManifest = Join-Path $workspace 'build/guests/arm64ec_windows/samples.json' }
    $arm64ecBuilds = Read-Arm64ECSampleSet -IndexPath $SampleManifest
    $hybridSamples = @($arm64ecBuilds.Samples)
    $hybridPeers = @($arm64ecBuilds.Peers)
} else {
    if (-not $Rootfs) { $Rootfs = $dynamicCRoot }
    if (-not $Sample) { $Sample = Join-Path $workspace 'build/guests/arm64_windows_md/hello.exe' }
}

$root = [IO.Path]::GetFullPath($Rootfs).TrimEnd('\', '/')

$protectedRoots = @($staticRoot)
if ($SampleSet -eq 'Cpp') { $protectedRoots += $dynamicCRoot }
if ($SampleSet -eq 'Arm64EC') { $protectedRoots += @($dynamicCRoot, $cppRoot, $x64Root) }
foreach ($protected in $protectedRoots) {
    $protected = [IO.Path]::GetFullPath($protected).TrimEnd('\', '/')
    if ($root.Equals($protected, [StringComparison]::OrdinalIgnoreCase) -or
        ($root + '\').StartsWith($protected + '\', [StringComparison]::OrdinalIgnoreCase) -or
        ($protected + '\').StartsWith($root + '\', [StringComparison]::OrdinalIgnoreCase)) {
        if ($SampleSet -eq 'Cpp') { throw 'C++ output must not overlap an existing C fixture.' }
        if ($SampleSet -eq 'Arm64EC') { throw 'ARM64EC foundation fixture must not overlap an existing fixture.' }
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

$collectorArch = if ($SampleSet -eq 'Arm64EC') { 'arm64ec' } else { 'arm64' }
$verificationArguments = @($collector, '--arch', $collectorArch, '--rootfs', $root)
if ($SampleSet -eq 'Arm64EC') {
    foreach ($entry in $hybridSamples) { $verificationArguments += @('--sample-set', $entry.Id, $entry.Path) }
} elseif ($SampleSet -eq 'Cpp') {
    foreach ($entry in $cppSamples) { $verificationArguments += @('--sample-set', $entry.Id, $entry.Path) }
} else {
    $verificationArguments += @('--sample', $Sample)
}
$arguments = @($verificationArguments)

if ($VerifyOnly) {
    if ($SampleSet -ne 'Arm64EC') { Assert-UcrtPin -Path (Join-Path $root 'Windows/System32/ucrtbase.dll') }
    & $python @arguments '--verify-only'
    if ($LASTEXITCODE -ne 0) { throw 'ARM64EC fixture operation failed.' }
} else {
    if (-not $System32) { $System32 = Join-Path $staticRoot 'Windows/System32' }
    if (-not $Registry) { $Registry = Join-Path $staticRoot 'Windows/registry' }

    $arguments += @('--system32', $System32, '--registry', $Registry)

    if ($SampleSet -eq 'Arm64EC') {
        foreach ($peer in $hybridPeers) {
            $arguments += @('--dll-override', $peer.Name, $peer.Path)
        }
    } else {
        if (-not $Ucrt) { $Ucrt = Join-Path $workspace 'build/windows11-arm64-23h2-ucrt/ucrtbase.dll' }
        Assert-UcrtPin -Path $Ucrt
        $arguments += @('--dll-override', 'ucrtbase.dll', $Ucrt)

        $runtimeNames = @('vcruntime140.dll', 'vcruntime140_1.dll', 'vcruntime140_threads.dll')
        if ($SampleSet -eq 'Cpp') {
            $runtimeNames += @('msvcp140.dll', 'msvcp140_1.dll', 'msvcp140_2.dll',
                               'msvcp140_atomic_wait.dll', 'msvcp140_codecvt_ids.dll', 'concrt140.dll')
        }

        foreach ($name in $runtimeNames) {
            $source = Join-Path $VcRuntimeDirectory $name
            if (Test-Path -LiteralPath $source -PathType Leaf) {
                $arguments += @('--dll-override', $name, $source)
            }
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
    } else {
        $manifest.runtime = @{
            ucrt_release = 'Windows 11 23H2'
            ucrt_sha256 = $expectedHash
            ucrt_source = [IO.Path]::GetFullPath($Ucrt)
            ucrt_download_uri = 'https://msdl.microsoft.com/download/symbols/ucrtbase.dll/15FCE4811f3000/ucrtbase.dll'
        }
        if ($SampleSet -eq 'Cpp') {
            $manifest.runtime.sample_set = 'Cpp'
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
} else {
    $runtime = $manifest.runtime
    if ($runtime['ucrt_release'] -cne 'Windows 11 23H2' -or
        $runtime['ucrt_sha256'] -ine $expectedHash) {
        throw 'Runtime manifest UCRT pin does not match the selected contract.'
    }
}
if ($SampleSet -eq 'Cpp') {
    if ($runtime['sample_set'] -cne 'Cpp' -or (@($runtime['linkages']) -join ',') -cne 'MT,MD') {
        throw 'C++ runtime manifest does not match the selected contract.'
    }
} elseif ($SampleSet -eq 'C' -and $runtime['linkage'] -cne 'MD') {
    throw 'Dynamic runtime manifest does not match the selected contract.'
}

foreach ($entry in $manifest.required_dlls) {
    if (-not $entry.ContainsKey('origin_kind') -or $entry['origin_kind'] -ne 'guest-built') {
        Assert-MicrosoftSignature -Path (Join-Path $root ('Windows/System32/' + $entry.path))
    }
}

Write-Output "Verified Windows ARM64 $SampleSet fixture: $root"