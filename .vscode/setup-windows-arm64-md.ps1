param(
    [string]$System32,
    [string]$Registry,
    [string]$Ucrt,
    [string]$VcRuntimeDirectory = 'C:/Program Files/Microsoft Visual Studio/2022/Community/VC/Redist/MSVC/14.44.35112/arm64/Microsoft.VC143.CRT',
    [string]$Sample,
    [string]$Rootfs,
    [switch]$VerifyOnly,
    [switch]$Overwrite
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$workspace = Split-Path -Parent $PSScriptRoot
$python = Join-Path $workspace '.venv/Scripts/python.exe'
$collector = Join-Path $workspace 'Qiling/examples/scripts/dllscollector.py'
$staticRoot = [IO.Path]::GetFullPath((Join-Path $workspace 'Qiling/examples/rootfs/arm64_windows')).TrimEnd('\', '/')
if (-not $Rootfs) { $Rootfs = Join-Path $workspace 'Qiling/examples/rootfs/arm64_windows_md' }
if (-not $Sample) { $Sample = Join-Path $workspace 'build/guests/arm64_windows_md/hello.exe' }
$root = [IO.Path]::GetFullPath($Rootfs).TrimEnd('\', '/')

if ($root.Equals($staticRoot, [StringComparison]::OrdinalIgnoreCase) -or
    ($root + '\').StartsWith($staticRoot + '\', [StringComparison]::OrdinalIgnoreCase) -or
    ($staticRoot + '\').StartsWith($root + '\', [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Dynamic output must not overlap the static fixture.'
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

$arguments = @($collector, '--arch', 'arm64', '--rootfs', $root, '--sample', $Sample)

if ($VerifyOnly) {
    Assert-UcrtPin -Path (Join-Path $root 'Windows/System32/ucrtbase.dll')
    & $python @arguments '--verify-only'
    if ($LASTEXITCODE -ne 0) { throw 'Dynamic fixture verification failed.' }
} else {
    if (-not $System32) { $System32 = Join-Path $staticRoot 'Windows/System32' }
    if (-not $Registry) { $Registry = Join-Path $staticRoot 'Windows/registry' }
    if (-not $Ucrt) { $Ucrt = Join-Path $workspace 'build/windows11-arm64-23h2-ucrt/ucrtbase.dll' }

    Assert-UcrtPin -Path $Ucrt

    $arguments += @('--system32', $System32, '--registry', $Registry,
                    '--dll-override', 'ucrtbase.dll', $Ucrt)

    foreach ($name in @('vcruntime140.dll', 'vcruntime140_1.dll', 'vcruntime140_threads.dll')) {
        $source = Join-Path $VcRuntimeDirectory $name
        if (Test-Path -LiteralPath $source -PathType Leaf) {
            $arguments += @('--dll-override', $name, $source)
        }
    }

    if ($Overwrite) { $arguments += '--overwrite' }

    & $python @arguments
    if ($LASTEXITCODE -ne 0) { throw 'Dynamic dependency collection failed.' }

    $manifestPath = Join-Path $root 'windows-manifest.json'
    $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -AsHashtable
    $manifest.runtime = @{
        linkage = 'MD'
        ucrt_release = 'Windows 11 23H2'
        ucrt_sha256 = $expectedHash
        ucrt_source = [IO.Path]::GetFullPath($Ucrt)
        ucrt_download_uri = 'https://msdl.microsoft.com/download/symbols/ucrtbase.dll/15FCE4811f3000/ucrtbase.dll'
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

    & $python $collector '--arch' 'arm64' '--rootfs' $root '--sample' $Sample '--verify-only'
    if ($LASTEXITCODE -ne 0) { throw 'Collected dynamic fixture did not verify.' }
}

$manifest = Get-Content -LiteralPath (Join-Path $root 'windows-manifest.json') -Raw | ConvertFrom-Json -AsHashtable
if ($manifest.runtime.linkage -cne 'MD' -or
    $manifest.runtime.ucrt_release -cne 'Windows 11 23H2' -or
    $manifest.runtime.ucrt_sha256 -ne $expectedHash) {
    throw 'Dynamic runtime manifest does not match the selected contract.'
}

foreach ($entry in $manifest.required_dlls) {
    Assert-MicrosoftSignature -Path (Join-Path $root ('Windows/System32/' + $entry.path))
}

Write-Output "Verified Windows ARM64 /MD fixture: $root"