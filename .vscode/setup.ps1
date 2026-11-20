param(
    [ValidateSet('Release', 'Debug')]
    [string]$Configuration = 'Release',
    [switch]$VerifyOnly
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$workspaceRoot = Split-Path -Parent $PSScriptRoot
$qilingRoot = Join-Path $workspaceRoot 'Qiling'
$unicornRoot = Join-Path $workspaceRoot 'Unicorn'
$bindingsDirectory = Join-Path $unicornRoot 'bindings/python'
$libraryDirectory = Join-Path $workspaceRoot "build/$Configuration"
$libraryPath = Join-Path $libraryDirectory 'unicorn.dll'
$python = Join-Path $workspaceRoot '.venv/Scripts/python.exe'

if (-not (Test-Path -LiteralPath $libraryPath -PathType Leaf)) {
    throw "Run Build/Unicorn/Host/$Configuration or Build/All/$Configuration first. Missing library: $libraryPath"
}

if (-not (Test-Path -LiteralPath $python -PathType Leaf)) {
    if ($VerifyOnly) {
        throw "The Python environment is missing. Run Build/Qiling/Host/$Configuration or Build/All/$Configuration first."
    }
    & py -3.15 -m venv (Join-Path $workspaceRoot '.venv')
    if ($LASTEXITCODE -ne 0) { throw 'Could not create the Python 3.15 environment.' }
}

$previousLibraryPath = $env:LIBUNICORN_PATH
$previousPythonPath = $env:PYTHONPATH
try {
    $env:LIBUNICORN_PATH = $libraryDirectory
    $env:PYTHONPATH = $null

    & $python -c 'import struct; assert struct.calcsize("P") == 8, "64-bit Python is required"'
    if ($LASTEXITCODE -ne 0) { throw 'The Python environment is not x64.' }

    if (-not $VerifyOnly) {
        & $python -m pip install --editable "$qilingRoot[test,RE]"
        if ($LASTEXITCODE -ne 0) { throw 'Installing Qiling and its declared dependencies failed.' }
    }

    & $python -m pip check
    if ($LASTEXITCODE -ne 0) { throw 'Python dependency validation failed.' }

    # Test supervision starts the base interpreter outside the venv, and its startup hook imports psutil.
    $basePython = & $python -c 'import sys; print(sys._base_executable)'
    if ($LASTEXITCODE -ne 0) { throw 'Could not locate the base Python interpreter of the environment.' }
    if (-not $VerifyOnly) {
        & $basePython -m pip install "psutil>=6,<8"
        if ($LASTEXITCODE -ne 0) { throw "Installing psutil into the base Python interpreter $basePython failed." }
    }
    & $basePython -c 'import psutil; print("Base interpreter psutil: " + psutil.__version__)'
    if ($LASTEXITCODE -ne 0) { throw "psutil is missing from the base Python interpreter $basePython." }

    $env:PYTHONPATH = $bindingsDirectory
    $verification = @'
import importlib.metadata
import sys
from pathlib import Path

import pytest, xdist, psutil
import qiling
import unicorn
from unicorn.unicorn_py3.unicorn import uclib

qiling_root, unicorn_root, expected_library = map(Path, sys.argv[1:])
for package, source_root in ((qiling, qiling_root), (unicorn, unicorn_root / "bindings/python")):
    package_path = Path(package.__file__).resolve()
    if not package_path.is_relative_to(source_root.resolve()):
        raise RuntimeError(f"{package.__name__} is not loaded from local source: {package_path}")
    print(f"{package.__name__} source: {package_path}")

actual_library = Path(uclib._name).resolve()
if not actual_library.samefile(expected_library):
    raise RuntimeError(f"Unexpected Unicorn DLL: {actual_library}; expected {expected_library}")
if not unicorn.uc_arch_supported(unicorn.UC_ARCH_ARM64):
    raise RuntimeError("The local Unicorn backend does not support ARM64")
print(f"Qiling: {importlib.metadata.version('qiling')}")
print(f"pytest: {importlib.metadata.version('pytest')}")
print(f"pytest-xdist: {importlib.metadata.version('pytest-xdist')}")
print(f"psutil: {importlib.metadata.version('psutil')}")
print(f"r2libr: {importlib.metadata.version('r2libr')}")
print(f"Unicorn source bindings: {unicorn.__version__}")
print(f"Unicorn DLL: {actual_library}")
print("Local Qiling, Unicorn source bindings, ARM64 backend, and test dependencies verified.")
'@
    & $python -P -c $verification $qilingRoot $unicornRoot $libraryPath
    if ($LASTEXITCODE -ne 0) { throw 'Local backend validation failed.' }
} finally {
    $env:LIBUNICORN_PATH = $previousLibraryPath
    $env:PYTHONPATH = $previousPythonPath
}
