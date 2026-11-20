# Runs the CMake bundled with Visual Studio 2026 or newer, located with vswhere, with this script's
# arguments unchanged, and exits with CMake's exit code. There is deliberately no param block: one
# would make PowerShell bind CMake options such as --build, so every argument stays in $args.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$component = 'Microsoft.VisualStudio.Component.VC.CMake.Project'
$vswhere = if (${env:ProgramFiles(x86)}) {
    Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
} else {
    '%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe'
}
if (-not (Test-Path -LiteralPath $vswhere -PathType Leaf)) {
    [Console]::Error.WriteLine("vswhere.exe was not found at $vswhere. Install Visual Studio Build Tools 2026 with $component.")
    exit 1
}
$found = @(& $vswhere -latest -products '*' -version '[18.0,)' -requires $component `
    -find 'Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe' | Where-Object { $_ })
if ($LASTEXITCODE -ne 0 -or $found.Count -eq 0) {
    [Console]::Error.WriteLine("No Visual Studio 2026 installation provides cmake.exe. Install Visual Studio Build Tools 2026 with $component.")
    exit 1
}
& $found[0] @args
exit $LASTEXITCODE
