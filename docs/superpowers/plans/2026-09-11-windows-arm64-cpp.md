# Windows ARM64 C++ Runtime and Exceptions Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Verify native ARM64 C++ runtime/type features and standard exception recovery with both `/MT` and `/MD` on Cortex-A72, preserving existing Windows C and x64 coverage.

**Architecture:** Extend the existing MSVC builder, dependency collector, native-runtime policy, and Windows exception hooks. Run C++ library and language-handler code natively, with opt-in delegation to validated native Windows unwind routines and focused OS-boundary corrections only when demonstrated. Keep each linkage/sample/optimization identity and its cold/warm cache pair distinct.

**Tech Stack:** MSVC ARM64 cross tools, Windows 11 ARM64 system DLLs, Python 3.13, unittest, pefile, Capstone/Keystone, ctypes, Qiling, local Unicorn 2.1.4 bindings/backends, PowerShell 7, VS Code process tasks.

**Status (2026-09-12):** All ten implementation tasks, required acceptance gates and independent whole-change review are complete. Integration, completion documentation and final review approval are recorded separately.

## Global Constraints

- Keep the Windows x64 host and Cortex-A72 guest CPU. No ARM64_MAX workaround.
- Build each required native AA64 PE32+ sample with both MSVC `/MT` and `/MD`, using `/EHsc /GR /arch:armv8.0` for each build. Use the same source and semantic assertions for both linkages, not separate emulator implementations.
- Use normal compiler/linker CRT startup and normal termination. Do not use `/ENTRY`, `/NODEFAULTLIB`, substituted entry points, or disabled security checks to bypass runtime requirements.
- Use genuine Windows 11 system DLLs and compatible native ARM64 MSVC runtime DLLs. Do not substitute a Windows 10 runtime to evade an ISA requirement.
- Execute C++ library operations, RTTI, language handlers, and destructor bodies as guest code, not Python implementations that reproduce results.
- Prefer the native Windows exception dispatch/unwind machinery, as the x64 implementation does. Emulate required OS boundaries through shared hooks.
- Preserve the existing Windows loader, scalar ABI, native-runtime policy, cache, thread/context abstractions, and strict ARM64 diagnostics.
- Keep C++ build outputs, profiles, fixtures, and writable runtime state separate from both existing C fixtures.
- Both gates must pass for each linkage. Passing only the core gate or only one linkage does not complete this milestone.
- Retain the five-field cache contract and private per-load payloads.
- Keep `/MTd`, `/MDd`, software SEH, unhandled-exception parity, general threading, ARM64EC guest images, alternate-view transformation, and general Windows application compatibility outside this milestone.
- Retain the two existing x64 wchar skips and do not introduce new skips, expected-failure substitutions, timeouts, or weakened assertions.
- Architecture changes require an explicit design amendment, not silent fallback.

---

## Scope and Baseline

The [approved specification](../specs/2026-09-11-windows-arm64-cpp-design.md) requires one sequential milestone with two acceptance gates, not independent emulator implementations. Gate 1 covers core output/type/lifetime behavior; Gate 2 adds standard `/EHsc` exception recovery and RAII. Both are required for both linkages.

The planning parent baseline is `a5c87d0`; Qiling is `45e1246f9a8a527c8d3fe45291434381dfdfcc59` and Unicorn is `7c5db94191defc1e04a4f66f4eb1220903cba837`. The completed C milestone has 50 dynamic tests, 115 static Windows ARM64 tests, and 26 passing x64 cases plus two existing wchar skips on each backend. Those are starting counts, not permission to remove assertions when the new suite grows.

At design/planning time, no C++ executable had been built or run. Native exception feasibility was not established by the existing ARM64 function-table lookup or by removing the RtlVirtualUnwind rejection. The completed execution used the real C++ runs as discriminating gates, without introducing a Python C++ engine or changing the CPU.

Select the execution workspace at execution time using the chosen execution skill. Do not create a worktree or branch while writing this plan. Parent, Qiling, Unicorn, and nested rootfs have separate Git ownership. Commit only named paths, keep reports/fixtures private, and never force-add ignored SDD artifacts. The previous native C plans are complete; do not recreate their ledgers or redispatch their tasks.

## File Responsibilities

| File | Responsibility |
| --- | --- |
| [.vscode/build-windows-arm64.ps1](../../../.vscode/build-windows-arm64.ps1) | Shared compiler discovery/build implementation; add the eight-variant C++ set without changing default C builds. |
| [Qiling/examples/scripts/dllscollector.py](../../../Qiling/examples/scripts/dllscollector.py) | Multi-sample union closure, per-identity requirements, and source-independent verification, preserving single-sample APIs. |
| [.vscode/setup-windows-arm64-md.ps1](../../../.vscode/setup-windows-arm64-md.ps1) | Add an explicit C++ sample-set mode using the existing pin/signature/copy verification; default remains C `/MD`. |
| `Qiling/examples/profiles/windows_arm64_cpp.ql` (new) | Minimal shared C++ native-runtime/exception opt-in overlay. |
| [Qiling/qiling/os/windows/windows.py](../../../Qiling/qiling/os/windows/windows.py) | Bounded C++ runtime module policy and per-instance exception permission; keep defaults and overrides. |
| [Qiling/qiling/loader/pe.py](../../../Qiling/qiling/loader/pe.py) | Reuse validated native ranges and function-table ownership for selected exception entry points; preserve cache reconstruction. |
| [Qiling/qiling/os/windows/dlls/ntdll.py](../../../Qiling/qiling/os/windows/dlls/ntdll.py) | Explicitly gated native ARM64 unwind delegation through the existing hook abstraction. |
| `Qiling/examples/src/windows/except/CppTestEvents.h` (new) | Small shared guest event/state contract for exact object-lifetime and exception assertions, with no Python behavior simulation. |
| [CppHelloWorld.cpp](../../../Qiling/examples/src/windows/except/CppHelloWorld.cpp), [TestCppTypes.cpp](../../../Qiling/examples/src/windows/except/TestCppTypes.cpp), [TestCppEx.cpp](../../../Qiling/examples/src/windows/except/TestCppEx.cpp) | Reuse existing workloads and strengthen the agreed semantic probes without changing legacy x64 output meanings. |
| `Qiling/tests/test_windows_arm64_cpp.py` (new) | Build/collector/setup/policy checks and reusable C++ acceptance helpers/core tests. |
| `Qiling/tests/test_windows_arm64_cpp_exceptions.py` (new) | Native ARM64 unwind/context probes and exception-matrix acceptance; imports helpers, not TestCase classes. |
| [Qiling/tests/test_windows_arm64_dynamic_crt.py](../../../Qiling/tests/test_windows_arm64_dynamic_crt.py) | Add an optional Windows-profile argument to its existing synthetic Qiling helper so new tests reuse setup rather than copy it. |
| [Qiling/tests/test_pe.py](../../../Qiling/tests/test_pe.py) | Add a per-sample DLL subset to the existing private cache-fixture stager; default C staging remains unchanged. |
| [.vscode/tasks.json](../../../.vscode/tasks.json), [README.md](../../../README.md) | Add C++ build/setup/verify/run/test workflows, linkage and workload selection, and bounded usage. |
| [docs/windows-x64-arm64-support-matrix.md](../../windows-x64-arm64-support-matrix.md) | Current-only, separately evidenced `/MT` and `/MD` C++/exception assessment after all gates pass. |

The two new Python test modules separate runtime/build integration from architecture-specific exception checks. Reuse the existing process-isolation and cache-staging utilities; do not copy their implementations into another stand-alone runner. Any additional OS-boundary file belongs in a reviewed, evidence-backed amendment, not speculative setup.

## Build Identities and Execution Inputs

| Workload ID | Source | Optimization | Executable basename |
| --- | --- | --- | --- |
| `hello` | CppHelloWorld.cpp | `Od` | CppHelloWorld |
| `types` | TestCppTypes.cpp | `Od` | TestCppTypes |
| `exceptions-od` | TestCppEx.cpp | `Od` | TestCppEx |
| `exceptions-o2` | TestCppEx.cpp | `O2` | TestCppEx |

Each row is built under both `MT` and `MD`. Stable IDs are `MT/hello`, `MT/types`, `MT/exceptions-od`, `MT/exceptions-o2`, and the corresponding `MD/...` identities. Each gets `build/guests/arm64_windows_cpp/<ID>/build.json`, its EXE, map, object, and PDBs. The suite index is `build/guests/arm64_windows_cpp/samples.json`.

All commands below use an absolute execution-workspace path; subagents share terminal state. Save and restore environment and cwd around commands. The in-place example is:

```powershell
$workspace = 'C:/Projekty/Arm64Emu'
$python = Join-Path $workspace '.venv/Scripts/python.exe'
$env:ARM64EMU_WORKSPACE = $workspace
$env:PYTHONPATH = Join-Path $workspace 'Unicorn/bindings/python'
$env:LIBUNICORN_PATH = Join-Path $workspace 'build/Release'
$env:QL_WINDOWS_ARM64_SAMPLE = Join-Path $workspace 'build/guests/arm64_windows/hello.exe'
$env:QL_WINDOWS_ARM64_ROOTFS = Join-Path $workspace 'Qiling/examples/rootfs/arm64_windows'
$env:QL_WINDOWS_ARM64_MD_SAMPLE = Join-Path $workspace 'build/guests/arm64_windows_md/hello.exe'
$env:QL_WINDOWS_ARM64_MD_ROOTFS = Join-Path $workspace 'Qiling/examples/rootfs/arm64_windows_md'
$env:QL_WINDOWS_ARM64_MD_UCRT = Join-Path $workspace 'build/windows11-arm64-23h2-ucrt/ucrtbase.dll'
$env:QL_WINDOWS_ARM64_CPP_SAMPLES = Join-Path $workspace 'build/guests/arm64_windows_cpp/samples.json'
$env:QL_WINDOWS_ARM64_CPP_ROOTFS = Join-Path $workspace 'Qiling/examples/rootfs/arm64_windows_cpp'
Remove-Item Env:QL_FAST_TEST -ErrorAction SilentlyContinue
& $python -c "import os; from pathlib import Path; import qiling, unicorn; from unicorn.unicorn_py3.unicorn import uclib; root=Path(os.environ['ARM64EMU_WORKSPACE']).resolve(); assert Path(qiling.__file__).resolve().is_relative_to(root/'Qiling'); assert Path(unicorn.__file__).resolve().is_relative_to(root/'Unicorn'); assert Path(uclib._name).resolve().samefile(Path(os.environ['LIBUNICORN_PATH'])/'unicorn.dll'); print('Local runtime verified')"
if ($LASTEXITCODE -ne 0) { throw 'Unexpected runtime imports or Unicorn DLL.' }
```

Use synchronous one-shot commands. A missing prerequisite is not the intended RED failure and is not a skip. The first action after a substantive test or implementation edit is the focused executable check. Run broader required gates once per accepted slice, not after every one-line change. Preserve current test entrypoints at the end of their modules so both unittest import and direct-file modes discover all classes.

Before Task1's real-workspace build or any implementation edit, the execution controller records a fresh baseline under ignored `build/windows-arm64-cpp-acceptance/baseline.json`: actual parent/Qiling/Unicorn/rootfs revisions, hashes of both C EXE/map/build-manifest sets, C fixture manifests, and every DLL plus the six immutable hives in the existing C static, C dynamic, and x64 fixtures. Exclude `.cache2` and registry diff overlays. Copy existing x64 result summaries alongside it. Never overwrite a previous run's baseline; use a new plan-owned run directory if one already exists. This is execution setup, not work to run during planning.

Use this snapshot construction at execution start with `$baselinePath` naming a new file; JSON contains paths/hashes only, not hive contents:

```powershell
$baselinePath = Join-Path $workspace 'build/windows-arm64-cpp-acceptance/baseline.json'
if (Test-Path -LiteralPath $baselinePath) { throw 'Choose a fresh plan-owned baseline path; do not overwrite prior evidence.' }
$hiveNames = @('SYSTEM', 'SECURITY', 'SOFTWARE', 'HARDWARE', 'SAM', 'NTUSER.DAT')
$paths = @()
foreach ($leaf in @('arm64_windows', 'arm64_windows_md')) {
    foreach ($name in @('hello.exe', 'hello.map', 'build.json')) { $paths += Join-Path $workspace "build/guests/$leaf/$name" }
}
foreach ($leaf in @('arm64_windows', 'arm64_windows_md', 'x8664_windows')) {
    $fixture = Join-Path $workspace "Qiling/examples/rootfs/$leaf"
    $paths += Join-Path $fixture 'windows-manifest.json'
    $paths += @(Get-ChildItem -LiteralPath (Join-Path $fixture 'Windows/System32') -Filter '*.dll' -File -Recurse | ForEach-Object FullName)
    $paths += @($hiveNames | ForEach-Object { Join-Path $fixture "Windows/registry/$_" })
}
$baseline = [ordered]@{
    parent = (git -C $workspace rev-parse HEAD)
    qiling = (git -C (Join-Path $workspace 'Qiling') rev-parse HEAD)
    unicorn = (git -C (Join-Path $workspace 'Unicorn') rev-parse HEAD)
    rootfs = (git -C (Join-Path $workspace 'Qiling/examples/rootfs') rev-parse HEAD)
    files = @($paths | Sort-Object -Unique | ForEach-Object {
        [ordered]@{ path = [IO.Path]::GetRelativePath($workspace, $_).Replace('\', '/');
                    sha256 = (Get-FileHash -LiteralPath $_ -Algorithm SHA256).Hash }
    })
}
New-Item -ItemType Directory -Path (Split-Path -Parent $baselinePath) -Force | Out-Null
$baseline | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $baselinePath -Encoding utf8
foreach ($configuration in @('Release', 'Debug')) {
    Copy-Item -LiteralPath (Join-Path $workspace "build/x64-parity/$configuration/summary.json") -Destination (Join-Path (Split-Path -Parent $baselinePath) "baseline-x64-$configuration.json")
}
```

### Task 1: Build the Eight C++ Variants With the Existing Toolchain

**Files:** Modify [.vscode/build-windows-arm64.ps1](../../../.vscode/build-windows-arm64.ps1); create `Qiling/tests/test_windows_arm64_cpp.py`. Do not change guest sources in this task.

**Interfaces:** Add `-SampleSet C|Cpp`, default `C`. Existing `-RuntimeLibrary MT|MD` applies to `C` exactly as before. `-SampleSet Cpp` always builds the eight identities above and rejects an explicitly supplied `-RuntimeLibrary` rather than silently ignoring it. The suite index uses schema version1, architecture `arm64`, and a `samples` array containing `id`, `sample`, `runtimeLibrary`, `optimization`, and relative `manifest` for each identity. The individual build manifests retain existing source/compiler/SDK/output fields and add C++ identity fields.

- [x] **Step 1: Add isolated build-matrix tests**

Create the test module with the following imports, constants, and tests. Copy the existing guest source directory so the later shared event header is automatically included when it is introduced; do not invent a parallel source list inside toolchain discovery.

```python
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

import pefile


CPP_WORKLOADS = ('hello', 'types', 'exceptions-od', 'exceptions-o2')
CPP_LINKAGES = ('MT', 'MD')
CPP_IDS = {f'{linkage}/{workload}' for linkage in CPP_LINKAGES for workload in CPP_WORKLOADS}


class CppBuildTests(unittest.TestCase):
    def stage_builder(self, root):
        workspace = Path(os.environ['ARM64EMU_WORKSPACE'])
        script = root / '.vscode/build-windows-arm64.ps1'
        script.parent.mkdir(parents=True)
        shutil.copy2(workspace / '.vscode/build-windows-arm64.ps1', script)
        source = root / 'Qiling/examples/src/windows'
        source.mkdir(parents=True)
        shutil.copy2(workspace / 'Qiling/examples/src/windows/hello.c', source / 'hello.c')
        shutil.copytree(workspace / 'Qiling/examples/src/windows/except', source / 'except')
        return script

    def test_cpp_builds_both_linkages_without_changing_c_outputs(self):
        with tempfile.TemporaryDirectory(prefix='Arm64 Cpp matrix ') as temporary:
            root = Path(temporary)
            script = self.stage_builder(root)
            sentinels = []
            for name in ('arm64_windows', 'arm64_windows_md'):
                path = root / 'build/guests' / name / 'hello.exe'
                path.parent.mkdir(parents=True)
                path.write_bytes(b'preserve-existing-C-output')
                sentinels.append(path)
            result = subprocess.run(['pwsh', '-NoProfile', '-File', str(script), '-SampleSet', 'Cpp'],
                                    cwd=root, capture_output=True, text=True, timeout=180)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            for path in sentinels:
                self.assertEqual(path.read_bytes(), b'preserve-existing-C-output')
            output = root / 'build/guests/arm64_windows_cpp'
            index = json.loads((output / 'samples.json').read_text(encoding='utf-8-sig'))
            self.assertEqual(index['schema'], 1)
            self.assertEqual(index['architecture'], 'arm64')
            self.assertEqual(len(index['samples']), 8)
            self.assertEqual({item['id'] for item in index['samples']}, CPP_IDS)
            executable_paths = set()
            for item in index['samples']:
                with self.subTest(identity=item['id']):
                    manifest_path = output / item['manifest']
                    self.assertEqual(manifest_path, output / item['id'] / 'build.json')
                    build = json.loads(manifest_path.read_text(encoding='utf-8-sig'))
                    self.assertEqual(build['id'], item['id'])
                    self.assertEqual(build['runtimeLibrary'], item['runtimeLibrary'])
                    arguments = build['compiler']['arguments']
                    for flag in ('/TP', '/EHsc', '/GR', '/arch:armv8.0', '/' + item['runtimeLibrary']):
                        self.assertIn(flag, arguments)
                    optimization = 'O2' if item['sample'] == 'exceptions-o2' else 'Od'
                    self.assertEqual(item['optimization'], optimization)
                    self.assertIn('/' + optimization, arguments)
                    self.assertNotIn('/MTd', arguments)
                    self.assertNotIn('/MDd', arguments)
                    self.assertFalse(any(value.upper().startswith(('/ENTRY', '/NODEFAULTLIB')) for value in arguments))
                    if optimization == 'O2':
                        self.assertNotIn('/Od', arguments)
                        self.assertNotIn('/Ob0', arguments)
                    executable = Path(build['outputs']['executable'])
                    self.assertEqual(executable.parent, manifest_path.parent)
                    self.assertNotIn(executable, executable_paths)
                    executable_paths.add(executable)
                    for field in ('map', 'object', 'compilerPdb', 'programPdb'):
                        self.assertTrue(Path(build['outputs'][field]).is_file(), field)
                    with Path(build['outputs']['map']).open('rb') as handle:
                        self.assertEqual(hashlib.file_digest(handle, 'sha256').hexdigest().casefold(),
                                         build['outputs']['mapSha256'].casefold())
                    self.assertIn(build['source']['path'], [item['path'] for item in build['inputs']])
                    with executable.open('rb') as handle:
                        self.assertEqual(hashlib.file_digest(handle, 'sha256').hexdigest().casefold(),
                                         build['outputs']['executableSha256'].casefold())
                    image = pefile.PE(str(executable))
                    try:
                        self.assertEqual(image.FILE_HEADER.Machine, 0xAA64)
                        self.assertEqual(image.OPTIONAL_HEADER.Magic, 0x20B)
                        imports = {entry.dll.decode().casefold() for entry in image.DIRECTORY_ENTRY_IMPORT}
                        runtime_imports = {name for name in imports if name.startswith(
                            ('msvcp', 'msvcr', 'vcruntime', 'ucrtbase', 'api-ms-win-crt-'))}
                        if item['runtimeLibrary'] == 'MT':
                            self.assertFalse(runtime_imports, imports)
                        else:
                            self.assertTrue(any(name.startswith('msvcp') for name in runtime_imports), imports)
                    finally:
                        image.close()

    def test_cpp_mode_rejects_a_single_linkage_override(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            script = self.stage_builder(root)
            result = subprocess.run(['pwsh', '-NoProfile', '-File', str(script),
                                     '-SampleSet', 'Cpp', '-RuntimeLibrary', 'MT'],
                                    cwd=root, capture_output=True, text=True, timeout=30)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn('Cpp builds both MT and MD', result.stdout + result.stderr)
            self.assertFalse((root / 'build').exists())


if __name__ == '__main__':
    unittest.main()
```

- [x] **Step 2: Run the focused RED in temporary workspaces**

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try { & $python -m unittest -v test_windows_arm64_cpp.CppBuildTests }
finally { Pop-Location }
```

Expected: the old script has no C++ sample-set mode and cannot produce the eight identities; it may overwrite the temporary C sentinel because PowerShell accepts unbound script arguments. Never run the unsupported flag against the real workspace before implementing the selector. Fix missing environment/toolchain prerequisites before interpreting RED.

- [x] **Step 3: Create build descriptors and reuse the current compiler loop**

Add the new parameter and early argument guard before discovery or writes:

```powershell
[ValidateSet('C', 'Cpp')]
[string]$SampleSet = 'C'
```

```powershell
if ($SampleSet -eq 'Cpp' -and $PSBoundParameters.ContainsKey('RuntimeLibrary')) {
    throw 'Cpp builds both MT and MD; RuntimeLibrary applies only to the C sample.'
}
$cppRoot = Join-Path $workspaceRoot 'build/guests/arm64_windows_cpp'
$builds = if ($SampleSet -eq 'Cpp') {
    foreach ($linkage in @('MT', 'MD')) {
        foreach ($sample in @(
            @{ Name = 'hello'; BaseName = 'CppHelloWorld'; Optimization = 'Od' },
            @{ Name = 'types'; BaseName = 'TestCppTypes'; Optimization = 'Od' },
            @{ Name = 'exceptions-od'; BaseName = 'TestCppEx'; Optimization = 'Od' },
            @{ Name = 'exceptions-o2'; BaseName = 'TestCppEx'; Optimization = 'O2' }
        )) {
            [pscustomobject]@{
                Id = "$linkage/$($sample.Name)"
                Sample = $sample.Name
                BaseName = $sample.BaseName
                Optimization = $sample.Optimization
                RuntimeLibrary = $linkage
                SourceFile = Join-Path $workspaceRoot "Qiling/examples/src/windows/except/$($sample.BaseName).cpp"
                OutputDirectory = Join-Path $cppRoot "$linkage/$($sample.Name)"
                IsCpp = $true
            }
        }
    }
} else {
    $outputLeaf = if ($RuntimeLibrary -eq 'MD') { 'arm64_windows_md' } else { 'arm64_windows' }
    [pscustomobject]@{
        Id = 'hello'; Sample = 'hello'; BaseName = 'hello'; Optimization = 'Od'
        RuntimeLibrary = $RuntimeLibrary
        SourceFile = Join-Path $workspaceRoot 'Qiling/examples/src/windows/hello.c'
        OutputDirectory = Join-Path $workspaceRoot "build/guests/$outputLeaf"
        IsCpp = $false
    }
}
```

Run existing toolchain/SDK discovery once. Extend `Get-ValidatedToolsetDirectory` with optional `[string[]]$RequiredLibraries = @()`; preserve its existing `CrtLibraryName` fallback for C. C++ requires all of `libcmt.lib`, `msvcrt.lib`, `libcpmt.lib`, and `msvcprt.lib` in a candidate's ARM64 library directory. Reject a higher toolset lacking those libraries instead of selecting it and discovering the omission after writing outputs. The candidate check is:

```powershell
$libraryNames = if ($RequiredLibraries.Count) { $RequiredLibraries } else { @($CrtLibraryName) }
$missingLibraries = @($libraryNames | Where-Object {
    -not (Test-Path -LiteralPath (Join-Path $directory.FullName "lib/arm64/$_") -PathType Leaf)
})
```

Use `$missingLibraries.Count -eq 0` alongside the existing compiler/include checks. C++ caller passes the four-library array; C caller passes its existing selected CRT name. Preserve numeric toolset selection, SDK checks, and C error semantics.

Put the current output-path/compile/assert/manifest block inside `foreach ($build in $builds)` rather than duplicating it. Source and basename come from the descriptor. Preserve all C paths and compiler arguments; choose the language/optimization prefix for C++ as follows:

```powershell
$compilerArguments = @('/nologo', '/W4', "/$($build.RuntimeLibrary)", '/GL-', '/Zi')
if ($build.IsCpp) {
    $compilerArguments += @('/TP', '/EHsc', '/GR', '/arch:armv8.0',
                            "/$($build.Optimization)", '/DQL_CPP_ACCEPTANCE=1')
    if ($build.Optimization -eq 'Od') { $compilerArguments += '/Ob0' }
} else {
    $compilerArguments += @('/TC', '/Od', '/Ob0')
    if ($build.RuntimeLibrary -eq 'MD') { $compilerArguments += '/arch:armv8.0' }
}
```

Keep the current include/link directories, console subsystem, map/PDB output, nonincremental linking, `/OPT:NOICF`, and PATH restoration around the actual compiler call. Linkage and optimization are independent of the host backend. Emit per-build `build.json` with the original shape; for C++ add `id`, `sample`, `optimization`, and `language = 'C++'`. The existing `runtimeLibrary` field comes from the descriptor. Record C++ map and project input hashes without changing C manifests:

```powershell
if ($build.IsCpp) {
    $inputPaths = @($build.SourceFile)
    $eventHeader = Join-Path (Split-Path -Parent $build.SourceFile) 'CppTestEvents.h'
    if (Test-Path -LiteralPath $eventHeader -PathType Leaf) { $inputPaths += $eventHeader }
    $manifest.inputs = @($inputPaths | ForEach-Object {
        [ordered]@{ path = $_; sha256 = (Get-FileHash -LiteralPath $_ -Algorithm SHA256).Hash }
    })
    $manifest.outputs.mapSha256 = (Get-FileHash -LiteralPath $mapFile -Algorithm SHA256).Hash
}
```

These hashes describe build-time inputs. Verification of installed programs uses current EXE/map hashes and does not require the original source tree. Write the suite index only after every build succeeds:

```powershell
if ($SampleSet -eq 'Cpp') {
    $index = [ordered]@{
        schema = 1
        architecture = 'arm64'
        samples = @($builds | ForEach-Object {
            [ordered]@{
                id = $_.Id
                sample = $_.Sample
                runtimeLibrary = $_.RuntimeLibrary
                optimization = $_.Optimization
                manifest = "$($_.Id)/build.json"
            }
        })
    }
    $index | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $cppRoot 'samples.json') -Encoding utf8
}
```

- [x] **Step 4: Run GREEN and existing C builder checks**

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try {
    & $python -m unittest -v test_windows_arm64_cpp.CppBuildTests test_windows_arm64_dynamic_crt.DynamicBuildTests
    if ($LASTEXITCODE -ne 0) { throw 'C++ matrix or existing C build contract failed.' }
} finally { Pop-Location }
$before = @{}
foreach ($sample in @($env:QL_WINDOWS_ARM64_SAMPLE, $env:QL_WINDOWS_ARM64_MD_SAMPLE)) {
    $before[$sample] = (Get-FileHash -LiteralPath $sample -Algorithm SHA256).Hash
}
& (Join-Path $workspace '.vscode/build-windows-arm64.ps1') -SampleSet Cpp
if ($LASTEXITCODE -ne 0) { throw 'C++ suite build failed.' }
foreach ($sample in $before.Keys) {
    if ((Get-FileHash -LiteralPath $sample -Algorithm SHA256).Hash -ne $before[$sample]) { throw 'C++ build changed a C sample.' }
}
```

The first substantive implementation edit is followed by `CppBuildTests`, before the real build. Require eight distinct output identities, correct imports/flags, both existing C builder tests, and unchanged active C sample hashes. This is build evidence, not C++ emulation acceptance.

- [x] **Step 5: Commit the tested builder slice in its owning repositories**

```powershell
git -C (Join-Path $workspace 'Qiling') diff --check
git -C (Join-Path $workspace 'Qiling') add -- tests/test_windows_arm64_cpp.py
git -C (Join-Path $workspace 'Qiling') commit --only -m 'test(windows): cover dual-linkage ARM64 C++ builds' -- tests/test_windows_arm64_cpp.py
git -C $workspace diff --check
git -C $workspace add -- .vscode/build-windows-arm64.ps1
git -C $workspace commit --only -m 'feat: build the ARM64 C++ sample matrix' -- .vscode/build-windows-arm64.ps1
```

Check every exit code and preserve pending parent gitlink/planning changes. Do not commit generated build artifacts or ignored reports.

Execution record: Task 1 committed as parent `682600f` and Qiling `0ab3242c` and independently reviewed. Four C++/C builder tests pass and all eight actual builds preserve the existing C samples. Intended old-builder RED was verified retrospectively against identical baseline source, not before implementation; the user explicitly accepted this one-time process deviation. The completed RED checkbox records that accepted evidence, not test-first chronology. Unchanged TestCppEx C4702 warnings remain for Task 7/final-review triage. Subsequent tasks retain the required test-first ordering.

### Task 2: Collect a Sample-Set Union Without Losing Per-Sample Requirements

**Files:** Modify [Qiling/examples/scripts/dllscollector.py](../../../Qiling/examples/scripts/dllscollector.py) and `Qiling/tests/test_windows_arm64_cpp.py`.

**Interfaces:** Add `parse_sample_set_args(pairs: Sequence[Sequence[str]]) -> Dict[str, Path]` and `collect_arm64_sample_set(system32: Path, samples: Mapping[str, Path], dll_overrides=None) -> Tuple[List[SourceFile], Dict[str, List[str]]]`. Append keyword-only `samples: Optional[Mapping[str, Path]] = None` to `collect_windows_files` and `verify_manifest`, preserving all existing positional arguments and single-sample behavior. CLI adds repeatable `--sample-set ID PATH`; it cannot be combined with explicit `--sample`. Suppress the legacy C sample environment fallback when a sample set is supplied.

The new manifest retains `required_dlls` as the exact union and adds `samples[ID] = {path, sha256_at_collection, required_dlls}`. The per-ID DLL lists are normalized relative paths, not file counts guessed from another workload. `sha256_at_collection` records provenance, not an immutable compiler-output pin: current explicitly supplied samples may be rebuilt, but their current machine/import closure must still match the recorded per-ID requirements. Task 3 separately checks their fresh build manifests and current output hashes before invoking the collector.

- [x] **Step 1: Add union, identity, and source-independent verification tests**

Add imports `mock` and the existing test module by module reference, not an imported TestCase class:

```python
from unittest import mock
import test_windows_arm64 as arm64_tests

collector = arm64_tests.load_collector_module()


class CppCollectorTests(unittest.TestCase):
    def stage_sources(self, root):
        system32, registry, rootfs, static = arm64_tests.WindowsCollectorTests.make_sources(self, root)
        dynamic = root / 'cpp-md.exe'
        dynamic.write_bytes(b'dynamic-cpp-sample')
        for name in (*collector.ARM64_NATIVE_VIEW_PRELOADS, 'ucrtbase.dll', 'msvcp140.dll', 'unused.dll'):
            (system32 / name).write_bytes(name.encode('ascii'))
        samples = {'MT/types': static, 'MD/types': dynamic}
        def inspect(path, expected_architecture=None):
            imports = []
            if path.name == 'cpp-md.exe':
                imports = [{'dll': 'msvcp140.dll', 'symbols': ['print']}]
            elif path.name == 'msvcp140.dll':
                imports = [{'dll': 'api-ms-win-crt-stdio-l1-1-0.dll', 'symbols': ['format']}]
            return {'machine': 0xAA64, 'version': '10.0.22621.7582',
                    'pe_view': 'native-arm64', 'has_clr': False,
                    'imports': imports, 'exports': {'print': None, 'format': None}}
        return system32, registry, rootfs, samples, inspect

    def test_union_keeps_static_and_dynamic_requirements_separate(self):
        with tempfile.TemporaryDirectory() as temporary:
            system32, registry, rootfs, samples, inspect = self.stage_sources(Path(temporary))
            with mock.patch.object(collector, 'inspect_pe_binary', side_effect=inspect):
                manifest = collector.collect_windows_files('arm64', system32, registry, rootfs, samples=samples)
            core = set(collector.ARM64_NATIVE_VIEW_PRELOADS)
            self.assertEqual(set(manifest['samples']['MT/types']['required_dlls']), core)
            self.assertEqual(set(manifest['samples']['MD/types']['required_dlls']), core | {'msvcp140.dll', 'ucrtbase.dll'})
            self.assertEqual({item['path'] for item in manifest['required_dlls']}, core | {'msvcp140.dll', 'ucrtbase.dll'})
            self.assertEqual(manifest['sample'], None)
            self.assertFalse((rootfs / 'Windows/System32/unused.dll').exists())
            for identity, path in samples.items():
                self.assertEqual(manifest['samples'][identity]['sha256_at_collection'], collector.hash_file(path))

    def test_verify_rebuilds_each_current_closure_without_source_directories(self):
        with tempfile.TemporaryDirectory() as temporary:
            system32, registry, rootfs, samples, inspect = self.stage_sources(Path(temporary))
            with mock.patch.object(collector, 'inspect_pe_binary', side_effect=inspect):
                manifest = collector.collect_windows_files('arm64', system32, registry, rootfs, samples=samples)
                shutil.rmtree(system32)
                shutil.rmtree(registry)
                collector.verify_manifest(rootfs, 'arm64', samples=samples)
                samples['MT/types'].write_bytes(b'rebuilt-static-sample-with-the-same-closure')
                collector.verify_manifest(rootfs, 'arm64', samples=samples)
                manifest['samples']['MT/types']['required_dlls'].append('msvcp140.dll')
                (rootfs / 'windows-manifest.json').write_text(json.dumps(manifest), encoding='utf-8')
                with self.assertRaisesRegex(ValueError, 'per-sample dependency mismatch'):
                    collector.verify_manifest(rootfs, 'arm64', samples=samples)

    def test_missing_identity_and_ambiguous_inputs_are_rejected(self):
        with self.assertRaisesRegex(ValueError, 'Duplicate sample ID'):
            collector.parse_sample_set_args([('MT/types', 'one.exe'), ('mt/types', 'two.exe')])
        with self.assertRaisesRegex(ValueError, 'Empty sample ID'):
            collector.parse_sample_set_args([('', 'one.exe')])
        with tempfile.TemporaryDirectory() as temporary:
            system32, registry, rootfs, samples, inspect = self.stage_sources(Path(temporary))
            with mock.patch.object(collector, 'inspect_pe_binary', side_effect=inspect):
                collector.collect_windows_files('arm64', system32, registry, rootfs, samples=samples)
                with self.assertRaisesRegex(ValueError, 'sample IDs'):
                    collector.verify_manifest(rootfs, 'arm64', samples={'MT/types': samples['MT/types']})
                with self.assertRaisesRegex(ValueError, 'sample and samples'):
                    collector.collect_windows_files('arm64', system32, registry, rootfs,
                                                    sample=samples['MT/types'], samples=samples)
                with self.assertRaisesRegex(ValueError, 'ARM64'):
                    collector.collect_windows_files('x8664', system32, registry, rootfs, samples=samples)

    def test_cli_sample_set_does_not_pick_up_legacy_c_sample_environment(self):
        with mock.patch.dict(os.environ, {'QL_WINDOWS_ARM64_SAMPLE': 'legacy-c.exe'}), \
             mock.patch.object(collector, 'collect_windows_files') as collect:
            result = collector.main(['--arch', 'arm64', '--rootfs', 'fixture', '--verify-only',
                                     '--sample-set', 'MT/types', 'cpp-mt.exe'])
        self.assertEqual(result, 0)
        self.assertIsNone(collect.call_args.kwargs['sample'])
        self.assertEqual(collect.call_args.kwargs['samples'], {'MT/types': Path('cpp-mt.exe')})
```

The mocked PE metadata above isolates collection and manifest contracts, not architecture validation. Real PE validation remains covered by existing tests and Task 3's installed eight-binary verification. Preserve their malformed-machine, missing-DLL/export, and nested-forwarder tests.

- [x] **Step 2: Run focused RED**

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try { & $python -m unittest -v test_windows_arm64_cpp.CppCollectorTests }
finally { Pop-Location }
```

Expected: missing sample-set interfaces/keyword and CLI option. Do not rewrite the test to collect only the dynamic sample or assert the union for every identity.

- [x] **Step 3: Compose the existing closure builder and extend the manifest branch**

Add these helpers near the existing override/closure helpers:

```python
def parse_sample_set_args(pairs: Sequence[Sequence[str]]) -> Dict[str, Path]:
    samples = {}
    seen = set()
    for identity, source in pairs:
        identity = identity.strip()
        if not identity:
            raise ValueError('Empty sample ID')
        if identity.casefold() in seen:
            raise ValueError(f'Duplicate sample ID: {identity}')
        seen.add(identity.casefold())
        samples[identity] = Path(source)
    return samples

def collect_arm64_sample_set(system32, samples, dll_overrides=None):
    normalized = parse_sample_set_args([(identity, str(path)) for identity, path in samples.items()])
    if not normalized:
        raise ValueError('ARM64 sample set must not be empty')
    union = {}
    requirements = {}
    for identity, sample in sorted(normalized.items()):
        if not sample.is_file():
            raise FileNotFoundError(f'Missing sample {identity}: {sample}')
        files = collect_arm64_specs(system32, sample, dll_overrides=dll_overrides)
        requirements[identity] = sorted(normalize_name(item.destination_relative) for item in files)
        for item in files:
            key = normalize_name(item.destination_relative)
            previous = union.get(key)
            if previous is not None and previous.source_path.resolve() != item.source_path.resolve():
                raise ValueError(f'Conflicting sources for dependency {key}')
            union[key] = item
    return [union[key] for key in sorted(union)], requirements
```

In `collect_windows_files`, reject `samples is not None` with non-ARM64 or a non-None `sample` before source checks/writes, and pass `samples` to `verify_manifest` on the existing early verify-only return. In collection mode choose the file list once:

```python
sample_requirements = None
if samples is not None:
    source_files, sample_requirements = collect_arm64_sample_set(system32, samples, dll_overrides=dll_overrides)
else:
    source_files = resolve_source_files(architecture, system32, sample, dll_overrides=dll_overrides)
```

Reuse the existing copy/hive/provenance and `build_manifest` code. Before its existing final JSON write, add:

```python
if samples is not None:
    manifest['samples'] = {
        identity: {'path': str(path), 'sha256_at_collection': hash_file(Path(path)),
                   'required_dlls': sample_requirements[identity]}
        for identity, path in sorted(samples.items())
    }
```

Normalize the supplied mapping once using `parse_sample_set_args` at the public boundary and reuse that same mapping for collection and manifest writing, so whitespace normalization cannot create mismatched dictionary keys. Preserve the old single-sample manifest shape when `samples is None`.

In the ARM64 block of `verify_manifest`, branch only the computation of `required_dll_paths`; the existing shared union/hash/machine/hive checks stay below it. For a manifest with a `samples` field use:

```python
recorded = manifest['samples']
if sample is not None:
    raise ValueError('sample and samples cannot be combined')
if not isinstance(recorded, dict) or not recorded:
    raise ValueError('Manifest sample IDs must be a nonempty mapping')
current = samples if samples is not None else {
    identity: Path(entry['path']) for identity, entry in recorded.items()
}
current = parse_sample_set_args([(identity, str(path)) for identity, path in current.items()])
if set(current) != set(recorded):
    raise ValueError('Current sample IDs do not match the manifest sample IDs')
files, requirements = collect_arm64_sample_set(rootfs / 'Windows/System32', current)
for identity, dependencies in requirements.items():
    expected = sorted(normalize_name(path) for path in recorded[identity]['required_dlls'])
    if dependencies != expected:
        raise ValueError(f'{identity}: per-sample dependency mismatch')
required_dll_paths = {normalize_name(item.destination_relative) for item in files}
```

Reject a supplied sample set for a single-sample manifest instead of silently taking the old branch. The old branch still calls `resolve_verification_sample` and `collect_arm64_specs`. Never use original source override paths during installed verification.

Add the CLI option and select inputs without legacy environment contamination:

```python
parser.add_argument('--sample-set', nargs=2, action='append', default=[])
```

```python
samples = parse_sample_set_args(args.sample_set) if args.sample_set else None
if samples is not None and args.sample is not None:
    parser.error('--sample and --sample-set cannot be combined')
sample = None if samples is not None else optional_path(args.sample, env_var_name(architecture, 'SAMPLE'))
```

Forward `samples=samples` through both existing collection calls, including verify-only. Do not resolve sample-set files in the argument parser; the actual collector verifies them, keeping CLI unit tests and current separation of responsibilities intact.

- [x] **Step 4: Run GREEN and existing collection regressions**

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try {
    & $python -m unittest -v test_windows_arm64_cpp.CppCollectorTests
    if ($LASTEXITCODE -ne 0) { throw 'Per-sample collection contract failed.' }
    & $python -m unittest -v test_windows_arm64.WindowsCollectorTests test_windows_arm64_dynamic_crt.DynamicFixtureTests
    if ($LASTEXITCODE -ne 0) { throw 'Existing single-sample/override collection regressed.' }
} finally { Pop-Location }
```

Require unchanged single-sample APIs, exact union, distinct per-ID closures, rebuilt-current-sample acceptance with the same closure, missing-identity rejection, and source-independent verification. Do not interpret synthetic metadata tests as real C++ runtime success.

- [x] **Step 5: Commit sample-set collection**

```powershell
git -C (Join-Path $workspace 'Qiling') diff --check
git -C (Join-Path $workspace 'Qiling') add -- examples/scripts/dllscollector.py tests/test_windows_arm64_cpp.py
git -C (Join-Path $workspace 'Qiling') commit --only -m 'feat(windows): collect ARM64 sample-set dependencies' -- examples/scripts/dllscollector.py tests/test_windows_arm64_cpp.py
```

### Task 3: Add C++ Fixture Mode to the Existing Setup Script

**Files:** Modify [.vscode/setup-windows-arm64-md.ps1](../../../.vscode/setup-windows-arm64-md.ps1) and `Qiling/tests/test_windows_arm64_cpp.py`. Do not change the existing C fixture or the selected runtime pin.

**Interfaces:** Add `-SampleSet C|Cpp`, default `C`, and `-SampleManifest` for C++'s suite index. C mode retains existing `-Sample` and all defaults. Cpp mode defaults to the suite index and `arm64_windows_cpp` rootfs; it rejects `-Sample`. `Read-CppSampleSet(IndexPath) -> object[]` returns validated `{Id, Path}` entries from the current eight build manifests. Reuse Task 2's repeatable `--sample-set` collector input. C++ fixture runtime metadata has `sample_set='Cpp'`, `linkages=['MT','MD']`, and the same existing UCRT pin/source metadata; C's `runtime.linkage='MD'` contract stays unchanged.

- [x] **Step 1: Add setup and verify-only contract tests**

Add these tests to the C++ module. Task 1's actual eight builds and the existing C source fixtures are explicit prerequisites; missing inputs fail this required selection, not skip it.

```python
class CppSetupTests(unittest.TestCase):
    def invoke(self, rootfs, *extra):
        workspace = Path(os.environ['ARM64EMU_WORKSPACE'])
        return subprocess.run([
            'pwsh', '-NoProfile', '-File', str(workspace / '.vscode/setup-windows-arm64-md.ps1'),
            '-SampleSet', 'Cpp', '-SampleManifest', os.environ['QL_WINDOWS_ARM64_CPP_SAMPLES'],
            '-Rootfs', str(rootfs), *map(str, extra)],
            cwd=workspace, capture_output=True, text=True, timeout=180)

    def test_cpp_fixture_verifies_all_identities_without_source_directories(self):
        c_roots = [Path(os.environ[name]) for name in ('QL_WINDOWS_ARM64_ROOTFS', 'QL_WINDOWS_ARM64_MD_ROOTFS')]
        before = {root: collector.hash_file(root / 'windows-manifest.json') for root in c_roots}
        with tempfile.TemporaryDirectory() as temporary:
            rootfs = Path(temporary) / 'cpp'
            result = self.invoke(rootfs)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            manifest = json.loads((rootfs / 'windows-manifest.json').read_text(encoding='utf-8-sig'))
            self.assertEqual(set(manifest['samples']), CPP_IDS)
            self.assertEqual(manifest['runtime']['sample_set'], 'Cpp')
            self.assertEqual(manifest['runtime']['linkages'], ['MT', 'MD'])
            result = self.invoke(rootfs, '-VerifyOnly', '-System32', 'absent-system32',
                                 '-Registry', 'absent-registry', '-Ucrt', 'absent-ucrt',
                                 '-VcRuntimeDirectory', 'absent-redist')
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            manifest['runtime']['linkages'] = ['MD']
            (rootfs / 'windows-manifest.json').write_text(json.dumps(manifest), encoding='utf-8')
            result = self.invoke(rootfs, '-VerifyOnly')
            self.assertNotEqual(result.returncode, 0)
            self.assertIn('runtime manifest', result.stdout + result.stderr)
        self.assertEqual({root: collector.hash_file(root / 'windows-manifest.json') for root in c_roots}, before)

    def test_cpp_setup_rejects_both_existing_c_roots_before_writes(self):
        for name in ('QL_WINDOWS_ARM64_ROOTFS', 'QL_WINDOWS_ARM64_MD_ROOTFS'):
            with self.subTest(root=name):
                result = self.invoke(Path(os.environ[name]))
                self.assertNotEqual(result.returncode, 0)
                self.assertIn('C fixture', result.stdout + result.stderr)

    def test_missing_sample_identity_fails_before_collection(self):
        workspace = Path(os.environ['ARM64EMU_WORKSPACE'])
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            index = json.loads(Path(os.environ['QL_WINDOWS_ARM64_CPP_SAMPLES']).read_text(encoding='utf-8-sig'))
            index['samples'].pop()
            path = root / 'samples.json'
            path.write_text(json.dumps(index), encoding='utf-8')
            result = subprocess.run([
                'pwsh', '-NoProfile', '-File', str(workspace / '.vscode/setup-windows-arm64-md.ps1'),
                '-SampleSet', 'Cpp', '-SampleManifest', str(path), '-Rootfs', str(root / 'fixture')],
                cwd=workspace, capture_output=True, text=True, timeout=30)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn('C++ sample IDs', result.stdout + result.stderr)
            self.assertFalse((root / 'fixture/windows-manifest.json').exists())
```

Run RED:

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try {
    & $python -m unittest -v test_windows_arm64_cpp.CppSetupTests.test_cpp_fixture_verifies_all_identities_without_source_directories test_windows_arm64_cpp.CppSetupTests.test_missing_sample_identity_fails_before_collection
}
finally { Pop-Location }
```

Expected: no C++ mode or missing sample identities/runtime metadata. Both selected tests write only to temporary output roots, even if the old script ignores its new options. Use this same safe two-test selection immediately after each early script edit. Do not execute the real-C-root negative test until Step 3's early protected-root guard is implemented; it joins the full GREEN selection in Step 4. Never run an unsupported new setup mode with a real C fixture as its output.

- [x] **Step 2: Validate the current suite index without duplicating build logic**

Append parameters to the existing script and reject ambiguous combinations before any writes:

```powershell
param(
    [string]$System32,
    [string]$Registry,
    [string]$Ucrt,
    [string]$VcRuntimeDirectory = 'C:/Program Files/Microsoft Visual Studio/2022/Community/VC/Redist/MSVC/14.44.35112/arm64/Microsoft.VC143.CRT',
    [string]$Sample,
    [string]$Rootfs,
    [switch]$VerifyOnly,
    [switch]$Overwrite,
    [ValidateSet('C', 'Cpp')]
    [string]$SampleSet = 'C',
    [string]$SampleManifest
)
```

```powershell
if ($SampleSet -eq 'Cpp' -and $Sample) { throw 'Sample applies only to the C fixture.' }
if ($SampleSet -eq 'C' -and $SampleManifest) { throw 'SampleManifest applies only to the C++ fixture.' }
```

Add this reader in the same setup script. It validates identities before resolving any per-build paths so missing/duplicate input tests fail at the intended boundary. It reads project source hashes as recorded metadata, not by reopening the original sources.

```powershell
function Read-CppSampleSet {
    param([Parameter(Mandatory = $true)][string]$IndexPath)
    $indexPathFull = [IO.Path]::GetFullPath($IndexPath)
    $directory = Split-Path -Parent $indexPathFull
    $index = Get-Content -LiteralPath $indexPathFull -Raw | ConvertFrom-Json -AsHashtable
    $expectedIds = @(foreach ($linkage in @('MT', 'MD')) {
        foreach ($workload in @('hello', 'types', 'exceptions-od', 'exceptions-o2')) { "$linkage/$workload" }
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
```

The EXE still goes through the collector's actual AA64/native-view validation. Do not treat the JSON linkage label alone as proof; Task 1's PE import checks and later acceptance's own linkage checks remain mandatory.

- [x] **Step 3: Branch inputs and reuse existing pin/provenance/signature checks**

Set mode-specific defaults before the existing normalized destination checks:

```powershell
$dynamicCRoot = Join-Path $workspace 'Qiling/examples/rootfs/arm64_windows_md'
if ($SampleSet -eq 'Cpp') {
    if (-not $Rootfs) { $Rootfs = Join-Path $workspace 'Qiling/examples/rootfs/arm64_windows_cpp' }
    if (-not $SampleManifest) { $SampleManifest = Join-Path $workspace 'build/guests/arm64_windows_cpp/samples.json' }
    $cppSamples = @(Read-CppSampleSet -IndexPath $SampleManifest)
} else {
    if (-not $Rootfs) { $Rootfs = $dynamicCRoot }
    if (-not $Sample) { $Sample = Join-Path $workspace 'build/guests/arm64_windows_md/hello.exe' }
}
```

Move helper definitions above their first invocation. Replace the single protected-root comparison with a loop over the static C root and, only for C++ mode, the dynamic C root. Retain the existing reparse-point ancestor guard and case-insensitive equal/ancestor/descendant rejection:

```powershell
$protectedRoots = @($staticRoot)
if ($SampleSet -eq 'Cpp') { $protectedRoots += $dynamicCRoot }
foreach ($protected in $protectedRoots) {
    $protected = [IO.Path]::GetFullPath($protected).TrimEnd('\', '/')
    if ($root.Equals($protected, [StringComparison]::OrdinalIgnoreCase) -or
        ($root + '\').StartsWith($protected + '\', [StringComparison]::OrdinalIgnoreCase) -or
        ($protected + '\').StartsWith($root + '\', [StringComparison]::OrdinalIgnoreCase)) {
        if ($SampleSet -eq 'Cpp') { throw 'C++ output must not overlap an existing C fixture.' }
        throw 'Dynamic output must not overlap the static fixture.'
    }
}
$verificationArguments = @($collector, '--arch', 'arm64', '--rootfs', $root)
if ($SampleSet -eq 'Cpp') {
    foreach ($entry in $cppSamples) { $verificationArguments += @('--sample-set', $entry.Id, $entry.Path) }
} else {
    $verificationArguments += @('--sample', $Sample)
}
$arguments = @($verificationArguments)
```

Reuse `Assert-UcrtPin`, `Assert-MicrosoftSignature`, hive-origin preservation, source defaults, and collector execution. C++ adds these installed-redist candidates to the existing three VC-runtime candidates:

```powershell
$runtimeNames = @('vcruntime140.dll', 'vcruntime140_1.dll', 'vcruntime140_threads.dll')
if ($SampleSet -eq 'Cpp') {
    $runtimeNames += @('msvcp140.dll', 'msvcp140_1.dll', 'msvcp140_2.dll',
                      'msvcp140_atomic_wait.dll', 'msvcp140_codecvt_ids.dll', 'concrt140.dll')
}
```

Iterate `$runtimeNames` using the existing file-exists/source-override logic. These files are actually present in the local ARM64 redist; they are candidates, not unconditional loads. Do not include `vccorlib140.dll` or debug CRTs for this native console workload. A missing required candidate fails through exact closure resolution.

Build the runtime manifest once with the common UCRT pin/source fields. For C mode add its existing `linkage='MD'`; for C++ add:

```powershell
$null = $manifest.runtime.Remove('linkage')
$manifest.runtime.sample_set = 'Cpp'
$manifest.runtime.linkages = @('MT', 'MD')
```

Use `$verificationArguments` for both initial verify-only and post-collection verification; do not leave a C-only `--sample $Sample` call at the end. Final runtime checks branch on mode and use dictionary indexing for optional fields under PowerShell strict mode:

```powershell
$runtime = $manifest.runtime
if ($SampleSet -eq 'Cpp') {
    if ($runtime['sample_set'] -cne 'Cpp' -or (@($runtime['linkages']) -join ',') -cne 'MT,MD') {
        throw 'C++ runtime manifest does not match the selected contract.'
    }
} elseif ($runtime['linkage'] -cne 'MD') {
    throw 'Dynamic runtime manifest does not match the selected contract.'
}
if ($runtime['ucrt_release'] -cne 'Windows 11 23H2' -or $runtime['ucrt_sha256'] -ine $expectedHash) {
    throw 'Runtime manifest UCRT pin does not match the selected contract.'
}
```

Retain the common UCRT release/hash check and signature check for every actually collected DLL. Preserve the agreed provenance boundary: annotations are copied on matching hashes, not independently recertified on source-independent verify-only. C mode's public inputs and semantics stay unchanged; the final success message may name the selected mode.

- [x] **Step 4: Validate both setup modes and create only the new fixture**

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try {
    & $python -m unittest -v test_windows_arm64_cpp.CppSetupTests test_windows_arm64_dynamic_crt.DynamicSetupTests
    if ($LASTEXITCODE -ne 0) { throw 'C++ or existing C setup contract failed.' }
} finally { Pop-Location }
& (Join-Path $workspace '.vscode/setup-windows-arm64-md.ps1') -SampleSet Cpp
if ($LASTEXITCODE -ne 0) { throw 'C++ fixture collection failed.' }
& (Join-Path $workspace '.vscode/setup-windows-arm64-md.ps1') -SampleSet Cpp -VerifyOnly
if ($LASTEXITCODE -ne 0) { throw 'C++ fixture verify-only failed.' }
git -C (Join-Path $workspace 'Qiling/examples/rootfs') check-ignore arm64_windows_cpp/windows-manifest.json
```

After the first substantive script edit, run the focused setup check immediately. If the last ignore check fails, add only `arm64_windows_cpp/` to the nested rootfs's local exclude using its actual `git rev-parse --git-path info/exclude` location. Do not alter its revision or track DLLs/hives/manifests. Record actual per-ID closures and each consumed file's version/hash/source without exposing registry contents. This verifies fixture preparation, not native C++ execution.

- [x] **Step 5: Commit the setup mode and its tests**

```powershell
git -C (Join-Path $workspace 'Qiling') diff --check
git -C (Join-Path $workspace 'Qiling') add -- tests/test_windows_arm64_cpp.py
git -C (Join-Path $workspace 'Qiling') commit --only -m 'test(windows): verify isolated C++ fixture setup' -- tests/test_windows_arm64_cpp.py
git -C $workspace diff --check
git -C $workspace add -- .vscode/setup-windows-arm64-md.ps1
git -C $workspace commit --only -m 'feat: prepare an ARM64 C++ sample-set fixture' -- .vscode/setup-windows-arm64-md.ps1
```

### Task 4: Add Bounded Native C++ and Exception Permissions

**Files:** Modify [windows.py](../../../Qiling/qiling/os/windows/windows.py), [pe.py](../../../Qiling/qiling/loader/pe.py), [ntdll.py](../../../Qiling/qiling/os/windows/dlls/ntdll.py), and [the existing synthetic test helper](../../../Qiling/tests/test_windows_arm64_dynamic_crt.py). Extend `Qiling/tests/test_windows_arm64_cpp.py`; create `Qiling/examples/profiles/windows_arm64_cpp.ql`.

**Interfaces:** `[WINDOWS] native_cpp_exceptions` is a boolean, default false, accepted only for ARM64. `QlOsWindows.is_native_cpp_exception_target(api_name, address) -> bool` initially permits only `RtlVirtualUnwind` at its actual validated ntdll export. `Process.register_native_exception_image(dll, base, name)` and `is_native_exception_address(address) -> bool` use a separate process-local map. Extract `_validated_native_code_ranges(dll, base, name, required_addresses=None)` from existing CRT registration so validation is not duplicated. Cache format is unchanged. Extend `make_test_ql(..., windows_profile=None)` in the existing test helper to merge only the supplied Windows profile keys.

Approved amendment (2026-09-11): the real ntdll warm-cache probe found an unrelated type0/1 range at `0x304000 + 0x1100` outside executable sections. The user explicitly approved target-scoped exception validation with regressions. Keep complete validation for CRT registration and structural PE/CHPE validation for both paths; exception registration validates/stores only the admitted native range containing the actual authorized export. Missing exports must not fall back to whole-image eligibility. Add focused cases for an invalid selected range, an unrelated out-of-section range, unchanged full CRT rejection, and an absent export. This replaces only the original whole-range exception-registration requirement, not strict target ownership, defaults, or later native acceptance gates.

- [x] **Step 1: Add native-policy tests using the existing synthetic helper**

Add imports `SimpleNamespace`, Qiling constants/exceptions, `Image`, `QlOsWindows`, `fncc`, `ntdll`, and `test_windows_arm64_dynamic_crt as crt_tests`. Do not import its TestCase classes directly. The new test module's helper use is `crt_tests.make_test_ql(self, windows_profile={...})`.

```python
from types import SimpleNamespace
from qiling import Qiling
from qiling.const import QL_ARCH, QL_INTERCEPT, QL_OS, QL_VERBOSE
from qiling.exception import QlErrorArch, QlErrorSyscallError, QlErrorSyscallNotFound
from qiling.loader import pe as pe_loader
from qiling.loader.loader import Image
from qiling.os.windows import fncc
from qiling.os.windows.dlls import ntdll
from qiling.os.windows.windows import QlOsWindows
import qiling.os.windows.dlls as winapi
import test_windows_arm64_dynamic_crt as crt_tests

CPP_RUNTIME_MODULES = frozenset((
    'ucrtbase.dll', 'vcruntime140.dll', 'vcruntime140_1.dll', 'vcruntime140_threads.dll',
    'msvcp140.dll', 'msvcp140_1.dll', 'msvcp140_2.dll',
    'msvcp140_atomic_wait.dll', 'msvcp140_codecvt_ids.dll', 'concrt140.dll'))


class CppNativePolicyTests(unittest.TestCase):
    def stage_unwind(self, ql, owner='ntdll.dll', machine=0xAA64):
        base, entry, returned = 0x67000000, 0x67001000, 0x67001100
        ql.mem.map(base, 0x3000)
        ql.mem.write(entry, bytes.fromhex('00040011c0035fd6'))
        ql.mem.write(returned, bytes.fromhex('1f2003d5'))
        image = SimpleNamespace(
            FILE_HEADER=SimpleNamespace(Machine=machine),
            OPTIONAL_HEADER=SimpleNamespace(Magic=0x20B, ImageBase=base, SizeOfImage=0x3000,
                AddressOfEntryPoint=0x1000,
                DATA_DIRECTORY=[SimpleNamespace(VirtualAddress=0, Size=0) for index in range(16)]),
            sections=[SimpleNamespace(VirtualAddress=0x1000, Misc_VirtualSize=0x1000,
                                      SizeOfRawData=0x1000, Characteristics=0x60000020)])
        ql.loader.images.append(Image(base, base + 0x3000, owner))
        ql.loader.import_address_table[owner] = {b'RtlVirtualUnwind': entry}
        ql.loader.register_native_exception_image(image, base, owner)
        ql.loader.import_symbols[entry] = {'name': b'RtlVirtualUnwind', 'ordinal': 1, 'dll': 'misleading_label'}
        ql.arch.regs.x0 = 7
        ql.arch.regs.x30 = returned
        return entry, returned

    def test_cpp_runtime_names_are_bounded_and_execute_natively(self):
        self.assertEqual(QlOsWindows.parse_native_crt_modules(','.join(sorted(CPP_RUNTIME_MODULES))), CPP_RUNTIME_MODULES)
        for invalid in ('msvcp140d.dll', 'kernel32.dll', '../msvcp140.dll'):
            with self.subTest(name=invalid), self.assertRaises(ValueError):
                QlOsWindows.parse_native_crt_modules(invalid)
        ql = crt_tests.make_test_ql(self, windows_profile={'native_crt_modules': 'msvcp140.dll'})
        entry, returned = crt_tests.NativeCrtPolicyTests.stage_function(self, ql, owner='msvcp140.dll')
        ql.emu_start(entry, returned + 4)
        self.assertEqual(ql.arch.regs.w0, 8)

    def test_exception_permission_is_default_off_and_owner_scoped(self):
        for enabled, owner in ((False, 'ntdll.dll'), (True, 'kernel32.dll')):
            with self.subTest(enabled=enabled, owner=owner):
                ql = crt_tests.make_test_ql(self, windows_profile={'native_cpp_exceptions': str(enabled)})
                entry, returned = self.stage_unwind(ql, owner)
                self.assertFalse(ql.os.is_native_cpp_exception_target('RtlVirtualUnwind', entry))
                with self.assertRaises(QlErrorSyscallError):
                    ql.emu_start(entry, returned + 4)

    def test_native_unwind_uses_actual_return_observers(self):
        ql = crt_tests.make_test_ql(self, windows_profile={'native_cpp_exceptions': 'true'})
        entry, returned = self.stage_unwind(ql)
        observed = []
        ql.os.set_api('RtlVirtualUnwind', lambda ql, address, params, result: observed.append(result), QL_INTERCEPT.EXIT)
        prototype = winapi.hook_RtlVirtualUnwind.ql_api_params
        @fncc.winsdkapi(cc=fncc.STDCALL, params=prototype)
        def forbidden(ql, address, params):
            raise AssertionError('Python unwind substitute executed')
        with mock.patch.object(winapi, 'hook_RtlVirtualUnwind', forbidden), ql.os.native_api_observer_scope():
            ql.emu_start(entry, returned + 4)
        self.assertEqual(observed, [8])
        self.assertEqual(ql.arch.regs.w0, 8)
        self.assertEqual(ql.os._native_return_frames, {})

    def test_explicit_override_wins_and_unknown_os_exports_stay_strict(self):
        ql = crt_tests.make_test_ql(self, windows_profile={'native_cpp_exceptions': 'true'})
        entry, returned = self.stage_unwind(ql)
        @fncc.winsdkapi(cc=fncc.STDCALL, params={})
        def replacement(ql, address, params):
            return 91
        ql.os.set_api('RtlVirtualUnwind', replacement)
        ql.emu_start(entry, returned + 4)
        self.assertEqual(ql.arch.regs.w0, 91)
        ql.loader.import_symbols[entry]['name'] = b'UnimplementedCppWindowsService'
        with self.assertRaises(QlErrorSyscallNotFound):
            ql.emu_start(entry, returned + 4)

    def test_exception_opt_in_rejects_non_arm64_guests(self):
        with tempfile.TemporaryDirectory() as temporary, \
             mock.patch.object(pe_loader.Process, 'load_dll', return_value=0):
            with self.assertRaises(QlErrorArch):
                Qiling(code=b'\x90', rootfs=temporary, archtype=QL_ARCH.X8664, ostype=QL_OS.WINDOWS,
                       profile={'WINDOWS': {'native_cpp_exceptions': 'true'}}, verbose=QL_VERBOSE.OFF)

    def test_exception_permission_rejects_wrong_machine_and_nonentry_addresses(self):
        for machine in (0x8664, 0xA641):
            with self.subTest(machine=machine):
                ql = crt_tests.make_test_ql(self, windows_profile={'native_cpp_exceptions': 'true'})
                with self.assertRaises(QlErrorArch):
                    self.stage_unwind(ql, machine=machine)
                self.assertFalse(ql.loader.is_native_exception_address(0x67001000))
        ql = crt_tests.make_test_ql(self, windows_profile={'native_cpp_exceptions': 'true'})
        entry, returned = self.stage_unwind(ql)
        self.assertTrue(ql.os.is_native_cpp_exception_target('RtlVirtualUnwind', entry))
        self.assertFalse(ql.os.is_native_cpp_exception_target('RtlVirtualUnwind', entry + 4))
        self.assertFalse(ql.os.is_native_cpp_exception_target('RtlUnwindEx', entry))
```

The stub checks dispatch and true return timing, not actual unwind semantics. Actual native frame restoration is a separate mandatory gate in Task 6; this task cannot claim exception support from `ADD; RET` alone.

- [x] **Step 2: Run RED, then extend the helper and profile policy**

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try { & $python -m unittest -v test_windows_arm64_cpp.CppNativePolicyTests }
finally { Pop-Location }
```

The existing helper lacks the new keyword; after that additive helper change, the new policy/registration tests must still expose missing production behavior. Merge `windows_profile` into the helper's existing `profile['WINDOWS']`, retaining its UCRT-only `native=True` default and all old arguments:

```python
profile = {'WINDOWS': {'native_crt_modules': 'ucrtbase.dll'} if native else {}}
profile['WINDOWS'].update(windows_profile or {})
```

Add the six nondebug C++ names from `CPP_RUNTIME_MODULES` to the existing production allowlist, not a prefix wildcard. Before Windows `load()` in `QlOsWindows.__init__`, parse:

```python
self.native_cpp_exceptions = self.profile.getboolean('WINDOWS', 'native_cpp_exceptions', fallback=False)
if self.native_cpp_exceptions and self.ql.arch.type != QL_ARCH.ARM64:
    raise QlErrorArch('native C++ exception delegation requires an ARM64 guest')
```

Create this exact minimal profile; it must not copy the entire default Windows profile:

```ini
[WINDOWS]
native_crt_modules = ucrtbase.dll,vcruntime140.dll,vcruntime140_1.dll,vcruntime140_threads.dll,msvcp140.dll,msvcp140_1.dll,msvcp140_2.dll,msvcp140_atomic_wait.dll,msvcp140_codecvt_ids.dll,concrt140.dll
native_crt_init_timeout = 30000000
native_cpp_exceptions = true
```

- [x] **Step 3: Reuse native range validation and delegate only the actual unwind export**

Extract the existing validation/range computation from `register_native_crt_image` into `_validated_native_code_ranges`; keep its exact AA64/default-view validation, type0/1 admission, type2 exclusion, executable-section checks, and rejection of an empty range set. Without `required_addresses`, the helper validates every admitted range exactly as before. When supplied for exception registration, select only ranges containing an authorized address before applying executable-section bounds; structural PE/CHPE checks remain mandatory. The helper returns the tuple that the current method stores. Keep the old public method as an unfiltered thin caller, and add:

```python
def register_native_exception_image(self, dll, image_base, dll_name):
    if not self.ql.os.native_cpp_exceptions or ntpath.basename(dll_name).casefold() != 'ntdll.dll':
        return
    target = self.import_address_table.get('ntdll.dll', {}).get(b'RtlVirtualUnwind')
    if target is None:
        return
    self.native_exception_images[image_base] = self._validated_native_code_ranges(
        dll, image_base, dll_name, required_addresses=(target,))

def is_native_exception_address(self, address):
    image = self.find_containing_image(address)
    if image is None:
        return False
    return any(start <= address < end for start, end in self.native_exception_images.get(image.base, ()))
```

Initialize `native_exception_images` with the loader's existing per-process maps, register after mapping/adding the image alongside existing CRT registration, and remove its entry in the existing load-failure cleanup. Do not serialize it or change `QlPeCacheEntry`.

Add the target check to `QlOsWindows`:

```python
def is_native_cpp_exception_target(self, api_name, address):
    if not self.native_cpp_exceptions or api_name != 'RtlVirtualUnwind':
        return False
    target = self.ql.loader.import_address_table.get('ntdll.dll', {}).get(b'RtlVirtualUnwind')
    return target == address and self.ql.loader.is_native_exception_address(address)
```

In `hook_winapi`, after decoding `api_name` and before the existing ordinal/override logic, extend the existing native decision without changing that logic:

```python
native = native or self.is_native_cpp_exception_target(api_name, address)
```

This uses the existing native argument/return observer path rather than calling a Python passthrough wrapper whose EXIT hook would run too soon. Explicit CALL replacements still win. In `hook_RtlVirtualUnwind`, preserve the old default rejection; for opted-in direct hook invocation validate the target before allowing native continuation:

```python
if ql.arch.type is QL_ARCH.ARM64:
    if not ql.os.native_cpp_exceptions:
        raise QlErrorNotImplemented('RtlVirtualUnwind is not implemented for ARM64')
    if not ql.os.is_native_cpp_exception_target('RtlVirtualUnwind', address):
        raise QlErrorArch(f'RtlVirtualUnwind at {address:#x} is not a validated native ntdll target')
return
```

Import `QlErrorArch` using the hook module's existing conventions. Do not bypass every ntdll export or implement an unwinder in this hook. Existing native Raise/Dispatch/Restore passthrough hooks keep their current behavior; if another explicitly gated API is needed by the real workload, add it only through a reduced, reviewed amendment with a real native probe.

- [x] **Step 4: Add real-image cache/policy isolation and run the complete policy gate**

Add a cache-isolation method to `CppNativePolicyTests` using the existing helper and actual ntdll bytes. It intentionally suppresses import/entrypoint execution only to isolate registration/cache state:

```python
def test_warm_ntdll_cannot_enable_exception_policy_in_another_instance(self):
    from qiling.loader.pe import QlPeCache
    with tempfile.TemporaryDirectory() as temporary:
        root = Path(temporary)
        system32 = root / 'Windows/System32'
        system32.mkdir(parents=True)
        target = system32 / 'ntdll.dll'
        shutil.copy2(Path(os.environ['QL_WINDOWS_ARM64_ROOTFS']) / 'Windows/System32/ntdll.dll', target)
        for enabled in (True, False, True):
            ql = crt_tests.make_test_ql(self, rootfs=root, libcache=QlPeCache(),
                                       windows_profile={'native_cpp_exceptions': str(enabled)})
            with mock.patch.object(ql.loader, 'init_imports'), mock.patch.object(ql.loader, 'call_dll_entrypoint'):
                ql.loader.load_dll('ntdll.dll')
            address = ql.loader.import_address_table['ntdll.dll'][b'RtlVirtualUnwind']
            self.assertEqual(ql.os.is_native_cpp_exception_target('RtlVirtualUnwind', address), enabled)
            cached = ql.loader.libcache.restore(str(target))
            self.assertIsNotNone(cached)
            self.assertEqual(len(cached), 5)
```

Add a profile check using ConfigParser: its only section is `WINDOWS`, its `native_crt_modules` parses to `CPP_RUNTIME_MODULES`, `native_cpp_exceptions` is true, and its timeout is 30000000. Use the exact profile path, not a per-test replacement policy. This configuration check catches omission of a required runtime family before real initialization.

```python
def test_cpp_profile_is_the_complete_minimal_overlay(self):
    import configparser
    path = Path(__file__).resolve().parents[1] / 'examples/profiles/windows_arm64_cpp.ql'
    profile = configparser.ConfigParser()
    self.assertEqual(profile.read(str(path)), [str(path)])
    self.assertEqual(profile.sections(), ['WINDOWS'])
    self.assertEqual(QlOsWindows.parse_native_crt_modules(profile.get('WINDOWS', 'native_crt_modules')), CPP_RUNTIME_MODULES)
    self.assertTrue(profile.getboolean('WINDOWS', 'native_cpp_exceptions'))
    self.assertEqual(profile.getint('WINDOWS', 'native_crt_init_timeout'), 30_000_000)
```

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try {
    & $python -m unittest -v test_windows_arm64_cpp.CppNativePolicyTests
    if ($LASTEXITCODE -ne 0) { throw 'Native C++ policy contract failed.' }
    & $python -m unittest -v test_windows_arm64_dynamic_crt.NativeCrtPolicyTests test_windows_arm64.WindowsArm64MetadataTests
    if ($LASTEXITCODE -ne 0) { throw 'Existing C/default/native-view policy regressed.' }
} finally { Pop-Location }
```

Run the focused tests after each substantive policy/registration edit before proceeding. No production acceptance claim yet: enabling native delegation and testing dispatch is not proof of real unwind behavior.

- [x] **Step 5: Commit the permission slice**

```powershell
git -C (Join-Path $workspace 'Qiling') diff --check
git -C (Join-Path $workspace 'Qiling') add -- qiling/os/windows/windows.py qiling/loader/pe.py qiling/os/windows/dlls/ntdll.py examples/profiles/windows_arm64_cpp.ql tests/test_windows_arm64_cpp.py tests/test_windows_arm64_dynamic_crt.py
git -C (Join-Path $workspace 'Qiling') commit --only -m 'feat(windows): opt native ARM64 C++ runtime and unwind targets in' -- qiling/os/windows/windows.py qiling/loader/pe.py qiling/os/windows/dlls/ntdll.py examples/profiles/windows_arm64_cpp.ql tests/test_windows_arm64_cpp.py tests/test_windows_arm64_dynamic_crt.py
```

### Task 5: Instrument and Verify Core C++ With Both Linkages

**Files:** Create `Qiling/examples/src/windows/except/CppTestEvents.h`; modify [CppHelloWorld.cpp](../../../Qiling/examples/src/windows/except/CppHelloWorld.cpp), [TestCppTypes.cpp](../../../Qiling/examples/src/windows/except/TestCppTypes.cpp), [test_pe.py](../../../Qiling/tests/test_pe.py), [test_windows_arm64_dynamic_crt.py](../../../Qiling/tests/test_windows_arm64_dynamic_crt.py), and `Qiling/tests/test_windows_arm64_cpp.py`.

**Interfaces:** Guest globals `ql_cpp_event_count`, `ql_cpp_events[128]`, and `ql_cpp_failures` are 32-bit unsigned values with C linkage. `ql_cpp_record(event)` is no-inline and records without host intervention. Events1/2 are process-probe construction/destruction,3/4 main begin/end,10-18 core object events. `load_cpp_builds() -> dict` reads current suite/build manifests; `stage_cpp_case(directory, identity)` returns `(sample, rootfs, dll_paths, build)` using only that identity's required DLLs. `run_cpp_case(...) -> dict` executes a real case with native/code/event/exit observations. Exception checks extend this same helper in Task7.

### Reviewed Blocker Amendment: Native Pointer APIs

The first real core gate reached `kernel32!EncodePointer`, forwarded to
`ntdll!RtlEncodePointer`, before guest main. The actual A72 routine and matching
`RtlDecodePointer` round-trip null and high-bit pointers; import interception,
not missing C++ behavior, blocked them. An independent review approved this
bounded correction before production implementation:

- Extend only the existing C++ opt-in on ARM64; default C/x64 behavior remains strict. Keep `is_native_cpp_exception_target` limited to its authorized unwind export and use a separate pointer-target decision.
- Add loader-owned, process-local exact eligibility for actual ntdll `RtlEncodePointer` and `RtlDecodePointer` exports via `_validated_native_code_ranges(..., required_addresses=...)`. Missing exports, wrong owners, invalid selected ranges and nonnative code grant no permission. Reconstruct on cold/warm load and clear failed-load state without serializing cache fields.
- Delegate only the corresponding `EncodePointer`/`DecodePointer` names at those exact validated addresses through the existing native observer path. Preserve explicit CALL overrides. Add shared winsdkapi `PVOID Ptr -> PVOID` prototype metadata with rejecting unsupported fallbacks, not Python pointer encoding or identity stubs.
- Additional owning production files for this reduced correction are windows.py, pe.py and the existing kernel32/winbase.py hook module. Forwarder binding and guest instructions remain unchanged. This is not blanket ntdll delegation or a new exception engine.
- Add a desired-success real native round-trip/typed-observer test first and observe the missing-API RED before the fix; do not remove interception in acceptance. Derive addresses from the loaded export tables. Cover strict default/wrong-owner/nonentry/type2 cases, overrides and warm-instance isolation, then rerun native-policy tests, the existing static C smoke and the unchanged complete core gate.
- Commit the reduced runtime fix and focused regressions separately from the pending Task5 guest/harness slice. Any next runtime blocker requires a new reduction and reviewed amendment; this permission is only for the two named APIs.

### Reviewed Blocker Amendment: Native SList State

After pointer delegation, both type workloads reached the forwarded native
`InterlockedPushEntrySList` boundary. The existing `InitializeSListHead` hook
stores a Python list handle and leaves the guest header unchanged, so native
push cannot safely be enabled alone. Real A72 ntdll init/push/flush operate on
the SDK's aligned 16-byte header. Independent review approved this correction:

- Under the same ARM64 C++ opt-in only, admit exactly the validated ntdll exports for `RtlInitializeSListHead`, `RtlInterlockedPushEntrySList` and `RtlInterlockedFlushSList`. Require the complete three-export family to prevent mixed Python/native state. Reuse the existing target-range validation/registration logic and keep unwind and pointer allowlists distinct.
- Normal native dispatch bypasses the legacy Python initializer only for an eligible target. Off-scope initializer behavior is unchanged. Typed push/flush prototype fallbacks reject every noneligible path on every architecture; no generic success or global passthrough. Explicit CALL overrides and actual ENTER/EXIT timing remain intact.
- Keep target state process-local, reconstructed on cold/warm load and cleared on load failure; do not change the five-field cache. Owning files are pe.py, windows.py, the existing kernel32/interlockedapi.py and the existing C++ test module.
- Add a desired-success real native regression before production: nonzero aligned header becomes zero without a Python handle, push links a real entry and returns null, flush returns that entry and clears the header, then empty flush returns null. Observe non-control body instructions beyond branch thunks, use actual export addresses and honor the VOID initializer contract.
- Prove default/non-ARM64/wrong-owner/nonentry/type2/malformed target rejection, absent-family-export rejection, override precedence, warm-instance isolation and real failed-load cleanup. Rerun the native policy/static C gate and unchanged both-linkage core gate. No Pop/QueryDepth/FirstEntry or general threading support is implied.
- Commit only this reduced Qiling correction and focused regressions separately; preserve pending guest/harness work and do not update the parent gitlink. A later unrelated API failure needs its own reviewed reduction.

### Reviewed Blocker Amendment: ARM64 Assembler Mode

The actual classifier test exposed `KS_ERR_MODE` in the existing ARM64
assembler. Both `QlArchARM64.assembler` and the shared CLI assembler map use
Keystone's ARM32 mode value 1 for ARM64; little-endian mode 0 accepts the same
instruction. Independent review approved correcting only those two existing
ARM64 selections to `KS_MODE_LITTLE_ENDIAN`, preserving all other architecture
mappings, Unicorn/Capstone modes and Cortex-A72. Restore the required real
assembler/decoder classifier test first, add a focused shared-utility check,
observe the invalid-mode RED through both entry points, and rerun GREEN.
Fabricated instruction-group objects are not a substitute for this evidence.
The additional owning files are qiling/arch/arm64.py and qiling/arch/utils.py;
this is a tool-abstraction correction, not an ISA or guest-code workaround.

- [x] **Step 1: Define the core acceptance assertions before changing guest sources**

Add `CORE_EVENTS` and the two core tests. First implement only `load_cpp_builds`/`stage_cpp_case` and the observer helper below, then run the existing uninstrumented Hello World to the intended missing-event-symbol RED before changing guest code. A missing input or helper NameError is not the intended RED.

```python
CORE_EVENTS = {
    'hello': [1, 3, 4, 2],
    'types': [1, 3, 10, 10, 11, 12, 13, 14, 15, 16, 17, 18, 4, 18, 2],
}


class CppCoreAcceptanceTests(unittest.TestCase):
    def test_core_runtime_and_types_for_both_linkages(self):
        from test_pe import QLWinSingleTest
        for linkage in CPP_LINKAGES:
            for workload in ('hello', 'types'):
                identity = f'{linkage}/{workload}'
                with self.subTest(identity=identity), tempfile.TemporaryDirectory() as temporary:
                    sample, rootfs, paths, build = stage_cpp_case(Path(temporary), identity)
                    result = QLWinSingleTest(lambda: run_cpp_case(
                        sample, rootfs, paths, build, CORE_EVENTS[workload], libcache=False)).run(timeout=180)
                    self.assertEqual(result['events'], CORE_EVENTS[workload])
                    self.assertEqual(result['restores'], [])
                    self.assertEqual(result['saves'], [])
                    if workload == 'hello':
                        self.assertIn(result['output'], (b'Hello World!\n', b'Hello World!\r\n'))
                    else:
                        self.assertEqual(result['output'].count(b'GOOD'), 12)
                        self.assertEqual(result['output'].count(b'BAD'), 0)
                        self.assertTrue(result['rtti_visits'])

    def test_staging_uses_the_selected_sample_closure(self):
        for identity in ('MT/types', 'MD/types'):
            with self.subTest(identity=identity), tempfile.TemporaryDirectory() as temporary:
                sample, rootfs, paths, build = stage_cpp_case(Path(temporary), identity)
                required = collector.collect_arm64_specs(rootfs / 'Windows/System32', sample)
                self.assertEqual({path.name.casefold() for path in paths}, {item.key for item in required})
                self.assertFalse(list(rootfs.rglob('*.cache2')))
```

Add these data readers to the C++ test module, importing `struct`, `sys`, `Counter`, `ARM64_CPU_MODEL`, and `pipe`. Use current output hashes to bind the map/EXE to the build record; recorded source-input hashes do not require original sources at runtime.

```python
def load_cpp_builds():
    index_path = Path(os.environ['QL_WINDOWS_ARM64_CPP_SAMPLES'])
    index = json.loads(index_path.read_text(encoding='utf-8-sig'))
    assert index['schema'] == 1 and index['architecture'] == 'arm64'
    assert len(index['samples']) == 8 and {entry['id'] for entry in index['samples']} == CPP_IDS
    builds = {}
    for entry in index['samples']:
        assert entry['manifest'] == entry['id'] + '/build.json'
        build = json.loads((index_path.parent / entry['manifest']).read_text(encoding='utf-8-sig'))
        assert build['id'] == entry['id']
        assert build['runtimeLibrary'] + '/' + build['sample'] == entry['id']
        for path_key, hash_key in (('executable', 'executableSha256'), ('map', 'mapSha256')):
            assert collector.hash_file(Path(build['outputs'][path_key])) == build['outputs'][hash_key].casefold()
        builds[entry['id']] = build
    return builds

def stage_cpp_case(directory, identity):
    from test_pe import _stage_windows_arm64_cache_rootfs
    build = load_cpp_builds()[identity]
    source_root = Path(os.environ['QL_WINDOWS_ARM64_CPP_ROOTFS'])
    manifest = json.loads((source_root / 'windows-manifest.json').read_text(encoding='utf-8-sig'))
    dependencies = manifest['samples'][identity]['required_dlls']
    sample, rootfs, paths = _stage_windows_arm64_cache_rootfs(
        directory, source_sample=Path(build['outputs']['executable']), source_rootfs=source_root,
        required_dlls=dependencies)
    return sample, rootfs, paths, build

def map_functions(path, preferred_base, image_size):
    entries = {}
    for line in path.read_text(encoding='utf-8', errors='replace').splitlines():
        fields = line.split()
        if len(fields) < 5 or ':' not in fields[0] or 'f' not in fields[3:-1]:
            continue
        try:
            rva = int(fields[2], 16) - preferred_base
        except ValueError:
            continue
        if 0 <= rva < image_size:
            entries.setdefault(rva, []).append((fields[1], fields[-1].casefold()))
    starts = sorted(entries)
    return [(start, starts[index + 1] if index + 1 < len(starts) else image_size, entries[start])
            for index, start in enumerate(starts)]
```

Extend the existing stager with keyword-only `required_dlls=None`. Before copying, normalize its selected paths and verify they exist in the manifest; then filter the existing DLL loop, not the hive/sample copying logic:

```python
available = {entry['path'].replace('\\', '/').casefold() for entry in manifest['required_dlls']}
selected = available if required_dlls is None else {path.replace('\\', '/').casefold() for path in required_dlls}
if not selected <= available:
    raise ValueError(f'Requested DLL subset is absent from manifest: {sorted(selected - available)}')
```

Use `if dll_entry['path'].replace('\\', '/').casefold() not in selected: continue` inside the current DLL loop. This prevents staging the full MD union for an MT test. Keep default behavior and return values unchanged.

Promote the current nested `ObservedCache` from `run_dynamic_case` to module-level `ObservedPeCache` in that existing dynamic-C test module, with per-instance `restores` and `saves` lists. Its restore fields remain `path`, `hit`, `fields`, `private_type`; its save records remain paths. Update `run_dynamic_case` to reference those instance lists, preserving its result keys and assertions. The C++ helper imports that class rather than copying the observer implementation.

The extracted class retains the original methods' behavior:

```python
class ObservedPeCache(QlPeCache):
    def __init__(self):
        self.restores = []
        self.saves = []

    def restore(self, path):
        entry = super().restore(path)
        self.restores.append({'path': os.path.normcase(path), 'hit': entry is not None,
                              'fields': None if entry is None else len(entry),
                              'private_type': None if entry is None else type(entry.data).__name__})
        return entry

    def save(self, path, entry):
        self.saves.append(os.path.normcase(path))
        return super().save(path, entry)
```

In `run_dynamic_case`, use `cache = ObservedPeCache() if libcache else None`, pass `cache if cache is not None else False`, and return the instance lists (or empty lists when disabled) under the existing `restores`/`saves` keys. Delete the now-redundant nested class; do not keep two copies.

- [x] **Step 2: Add native execution observation and run the intended RED**

Implement the common runner in the C++ test module. The map format's last field is the owning library/object (for example `LIBCMT:atomics.obj`); this is the grounding for static-library attribution. Combine that attribution with actual executed non-control instructions and guest effects, rather than guessing a template's decorated symbol.

Use Capstone's instruction groups for both core and exception body evidence. A mnemonic prefix test such as `startswith('b')` incorrectly counts CBZ/TBZ as computation while excluding ordinary BIC instructions. Add this shared helper and its focused check to the core test module:

```python
from capstone import CS_GRP_CALL, CS_GRP_INT, CS_GRP_IRET, CS_GRP_JUMP, CS_GRP_RET

def is_native_body_instruction(instruction):
    if instruction is None:
        return False
    control_groups = {CS_GRP_CALL, CS_GRP_INT, CS_GRP_IRET, CS_GRP_JUMP, CS_GRP_RET}
    return (not control_groups.intersection(instruction.groups)
            and not instruction.mnemonic.startswith(('nop', 'bti', 'pac', 'aut')))

class CppEvidenceTests(unittest.TestCase):
    def test_branches_and_hints_do_not_count_as_native_computation(self):
        ql = crt_tests.make_test_ql(self)
        decoder = ql.arch.disassembler
        decoder.detail = True
        for assembly, expected in (('cbz x0, 0x1008', False), ('tbz x0, #1, 0x1008', False),
                                   ('ret', False), ('nop', False), ('bic x0, x1, x2', True),
                                   ('ldr x0, [x1]', True)):
            with self.subTest(assembly=assembly):
                encoded, count = ql.arch.assembler.asm(assembly, 0x1000)
                instruction = next(decoder.disasm(bytes(encoded), 0x1000))
                self.assertEqual(is_native_body_instruction(instruction), expected)
```

```python
def run_cpp_case(sample, rootfs, dll_paths, build, expected_events, *, libcache):
    from collections import Counter
    from qiling.arch.models import ARM64_CPU_MODEL
    from qiling.extensions import pipe
    from test_windows_arm64_dynamic_crt import ObservedPeCache
    image = pefile.PE(str(sample))
    try:
        preferred, image_size = image.OPTIONAL_HEADER.ImageBase, image.OPTIONAL_HEADER.SizeOfImage
        assert image.FILE_HEADER.Machine == 0xAA64 and image.OPTIONAL_HEADER.Magic == 0x20B
        imports = {entry.dll.decode().casefold() for entry in image.DIRECTORY_ENTRY_IMPORT}
    finally:
        image.close()
    runtime_imports = {name for name in imports if name.startswith(('msvcp', 'msvcr', 'ucrtbase', 'vcruntime', 'api-ms-win-crt-'))}
    assert not runtime_imports if build['runtimeLibrary'] == 'MT' else any(name.startswith('msvcp') for name in runtime_imports)
    rows = map_functions(sample.with_suffix('.map'), preferred, image_size)
    map_rva = lambda name: arm64_tests.map_symbol_rva(sample.with_suffix('.map'), name, preferred)
    event_count_rva, events_rva, failure_rva = [map_rva(name) for name in
        ('ql_cpp_event_count', 'ql_cpp_events', 'ql_cpp_failures')]
    static_cpp_ranges = [(start, end) for start, end, symbols in rows
                         if any('libcpmt' in owner for name, owner in symbols)]
    static_rtti = {start for start, end, symbols in rows if any('RTDynamicCast' in name for name, owner in symbols)}
    python_crt, native_body, rtti_visits, main_returns, termination = [], set(), set(), [], []
    visited = set()
    phase = {'main': False}
    def audit(frame, event, argument):
        if event != 'call':
            return
        path = Path(frame.f_code.co_filename)
        if ('dlls' in path.parts and path.stem.casefold().startswith(('msvcp', 'msvcr', 'ucrt', 'vcruntime', 'concrt'))
                and frame.f_code.co_name != '<module>'):
            python_crt.append(frame.f_code.co_name)
    cache = ObservedPeCache() if libcache else None
    previous_profile = sys.getprofile()
    sys.setprofile(audit)
    try:
        profile = Path(__file__).resolve().parents[1] / 'examples/profiles/windows_arm64_cpp.ql'
        ql = Qiling([str(sample)], str(rootfs), profile=str(profile), cputype=ARM64_CPU_MODEL.ARM64_A72,
                    verbose=QL_VERBOSE.OFF, libcache=cache if cache is not None else False)
        assert ql.arch.uc.ctl_get_cpu_model() == ARM64_CPU_MODEL.ARM64_A72.value
        assert ql.os.native_cpp_exceptions
        assert not ql.os.user_defined_api[QL_INTERCEPT.CALL]
        ql.debug_stop = True
        ql.os.stdout = pipe.SimpleStringBuffer()
        ql.arch.disassembler.detail = True
        base = ql.loader.pe_image_address
        rtti_targets = {base + rva for rva in static_rtti} if build['runtimeLibrary'] == 'MT' else {
            address for table in ql.loader.import_address_table.values() for name, address in table.items()
            if isinstance(name, bytes) and b'RTDynamicCast' in name}
        def main_entered(ql):
            visited.add('main')
            phase['main'] = True
            stack, returned = ql.arch.regs.sp, ql.arch.regs.x30
            def main_returned(ql):
                if ql.arch.regs.sp == stack:
                    main_returns.append(ql.arch.regs.w0)
                    phase['main'] = False
                    ql.hook_del(handle)
            handle = ql.hook_address(main_returned, returned)
        def code(ql, address, size):
            if not phase['main']:
                return
            if address in rtti_targets:
                rtti_visits.add(address)
            if len(native_body) >= 8:
                return
            if build['runtimeLibrary'] == 'MT':
                eligible = any(start <= address - base < end for start, end in static_cpp_ranges)
            else:
                owner = ql.loader.find_containing_image(address)
                eligible = owner is not None and Path(owner.path).name.casefold().startswith('msvcp') and ql.loader.is_native_crt_address(address)
            if eligible:
                instruction = next(ql.arch.disassembler.disasm(bytes(ql.mem.read(address, size)), address), None)
                if is_native_body_instruction(instruction):
                    native_body.add(address)
        ql.hook_address(lambda ql: visited.add('mainCRTStartup'), base + map_rva('mainCRTStartup'))
        ql.hook_address(main_entered, base + map_rva('main'))
        ql.hook_code(code)
        ql.os.set_api('ExitProcess', lambda ql, address, params: termination.append(params['uExitCode'] & 0xFFFFFFFF), QL_INTERCEPT.ENTER)
        ql.run(timeout=30_000_000)
        count = ql.mem.read_ptr(base + event_count_rva, 4)
        assert 0 < count <= 128
        events = list(struct.unpack(f'<{count}I', ql.mem.read(base + events_rva, count * 4)))
        failures = ql.mem.read_ptr(base + failure_rva, 4)
        output = ql.os.stdout.read()
    finally:
        sys.setprofile(previous_profile)
    required_crt = set()
    for path in dll_paths:
        image = pefile.PE(str(path))
        try:
            rva = image.OPTIONAL_HEADER.AddressOfEntryPoint
            if path.name.casefold() in CPP_RUNTIME_MODULES and rva and image.get_section_by_rva(rva):
                required_crt.add(path.name.casefold())
        finally:
            image.close()
    initializers = ql.os.native_crt_initializations
    assert Counter(entry['module'].casefold() for entry in initializers) == Counter(required_crt), initializers
    assert all(entry['completed'] and entry['result'] for entry in initializers), initializers
    assert events == list(expected_events) and failures == 0, (events, failures)
    assert visited == {'mainCRTStartup', 'main'} and main_returns == [0], (visited, main_returns)
    assert termination == [0] and ql.os.exit_code == 0, termination
    assert len(native_body) >= 3 and python_crt == [], (native_body, python_crt)
    if build['sample'] == 'types':
        assert rtti_visits, 'No native dynamic_cast implementation was observed'
    assert {Path(item.path).name.casefold() for item in ql.loader.images if item.path.casefold().endswith('.dll')} == {path.name.casefold() for path in dll_paths}
    return {'events': events, 'output': output, 'native_body': sorted(native_body),
            'rtti_visits': sorted(rtti_visits), 'initializers': initializers,
            'termination': termination, 'restores': [] if cache is None else cache.restores,
            'saves': [] if cache is None else cache.saves}
```

`sys` and `struct` must be imported in the module before running this helper. The before-constructor profiler is observation only; it must never remove hooks, alter return values, or catch a runtime error and report success. If a library body is absent from the map or an export naming convention differs, record actual map/export evidence and improve attribution without dropping native-code or semantic assertions.

Run the core test now; expected RED is a missing `ql_cpp_event_count` map symbol in the uninstrumented source build. Validate the shared stager/observer refactors immediately with the existing C cached cases before changing guest sources:

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try {
    & $python -m unittest -v test_windows_arm64_cpp.CppCoreAcceptanceTests
    & $python -m unittest -v test_pe.PETest.test_pe_win_arm64_hello_static_cached test_windows_arm64_dynamic_crt.DynamicAcceptanceTests
    if ($LASTEXITCODE -ne 0) { throw 'Shared C harness behavior regressed.' }
} finally { Pop-Location }
```

- [x] **Step 3: Add the shared guest state contract and core instrumentation**

Create the following header. It does not print extra markers or perform the operation under test. Legacy builds without `QL_CPP_ACCEPTANCE` retain their original output behavior.

```cpp
#pragma once
#include <cstdint>

#ifdef QL_CPP_ACCEPTANCE
extern "C" {
    volatile std::uint32_t ql_cpp_event_count = 0;
    volatile std::uint32_t ql_cpp_events[128] = {};
    volatile std::uint32_t ql_cpp_failures = 0;

    __declspec(noinline) void ql_cpp_record(std::uint32_t event) noexcept {
        const std::uint32_t index = ql_cpp_event_count;
        if (index >= 128) {
            ql_cpp_failures = ql_cpp_failures + 1;
            return;
        }
        ql_cpp_events[index] = event;
        ql_cpp_event_count = index + 1;
    }
}
inline void ql_cpp_require(bool condition) noexcept {
    if (!condition) ql_cpp_failures = ql_cpp_failures + 1;
}
inline int ql_cpp_result() noexcept { return ql_cpp_failures ? 1 : 0; }
struct QlCppProcessProbe {
    QlCppProcessProbe() noexcept { ql_cpp_record(1); }
    ~QlCppProcessProbe() noexcept { ql_cpp_record(2); }
};
static QlCppProcessProbe ql_cpp_process_probe;
#else
inline void ql_cpp_record(std::uint32_t) noexcept {}
inline void ql_cpp_require(bool) noexcept {}
inline int ql_cpp_result() noexcept { return 0; }
#endif
```

Include it after `<iostream>` in Hello World, and replace only main's body:

```cpp
int main() {
    ql_cpp_record(3);
    std::cout << "Hello World!\n";
    ql_cpp_record(4);
    return ql_cpp_result();
}
```

In TestCppTypes include `<cstring>` and the event header. Add constructors to its existing classes, retaining existing fields and output statements:

```cpp
TestClass() : x(0), y(0) { ql_cpp_record(10); }
Something() : z(0) { ql_cpp_record(11); }
TestClass2() : z(0) { ql_cpp_record(12); }
```

Insert `ql_cpp_record(18);`, `ql_cpp_record(17);`, and `ql_cpp_record(16);` at the start of the existing TestClass, Something, and TestClass2 destructors respectively. Insert `ql_cpp_record(13);` at the start of TestClass2::zzz. These existing GOOD messages must remain unchanged. Add a no-inline failed-cast helper:

```cpp
__declspec(noinline) Something* ql_cpp_failed_cast(TestClass* object) {
    return dynamic_cast<Something*>(object);
}
```

Record3 at main entry before its existing stack object construction. Alongside the existing typeid assertions, call:

```cpp
ql_cpp_require(std::strcmp(typeid(x).name(), "int") == 0);
ql_cpp_require(std::strcmp(typeid(p).name(), "class TestClass") == 0);
ql_cpp_require(std::strcmp(typeid(s).name(), "struct TestStruct") == 0);
```

These names are the existing source locals, not new one-letter variables. Immediately after the existing pointer cross-cast, before dereferencing it:

```cpp
ql_cpp_require(pk == static_cast<TestClass*>(kz));
ql_cpp_record(14);
ql_cpp_require(ql_cpp_failed_cast(&p) == nullptr);
ql_cpp_record(15);
if (pk == nullptr) {
    delete ks;
    return 1;
}
```

After the existing final GOOD message, record4 and return `ql_cpp_result()`. The automatic base object's destructor runs after record4, then the process probe records2 during CRT teardown. The exact expected sequence above accounts for this order. No extra GOOD output is added, preserving the legacy twelve-marker contract.

- [x] **Step 4: Rebuild and run the real core gate**

```powershell
& (Join-Path $workspace '.vscode/build-windows-arm64.ps1') -SampleSet Cpp
if ($LASTEXITCODE -ne 0) { throw 'Instrumented C++ builds failed.' }
& (Join-Path $workspace '.vscode/setup-windows-arm64-md.ps1') -SampleSet Cpp
if ($LASTEXITCODE -ne 0) { throw 'Current core sample closure did not collect.' }
Push-Location (Join-Path $workspace 'Qiling/tests')
try {
    & $python -m unittest -v test_windows_arm64_cpp.CppCoreAcceptanceTests
    if ($LASTEXITCODE -ne 0) { throw 'Core C++ native gate failed.' }
} finally { Pop-Location }
```

The build plus focused core test is the immediate validation for a guest source edit. Setup is needed only when the rebuilt required closure changes; do not require the original sources merely to verify unchanged installed dependencies.

If native initialization/output/type handling exposes a real blocker, retain the failing gate and record module/API/PC, actual A72 model, imported target owner, and expected OS contract. First check native eligibility and actual imports: a missing Python CRT hook may mean code was incorrectly intercepted, not that a substitute should be added. Reduce the fault at the existing owner, add the exact regression and minimal correction to a reviewed amendment, and rerun this same gate. No speculative success stubs, Python RTTI/iostream, or CPU changes. Do not mark this task complete while either linkage fails.

- [x] **Step 5: Commit the passing core gate and shared helpers**

```powershell
git -C (Join-Path $workspace 'Qiling') diff --check
git -C (Join-Path $workspace 'Qiling') add -- examples/src/windows/except/CppTestEvents.h examples/src/windows/except/CppHelloWorld.cpp examples/src/windows/except/TestCppTypes.cpp tests/test_windows_arm64_cpp.py tests/test_windows_arm64_dynamic_crt.py tests/test_pe.py
git -C (Join-Path $workspace 'Qiling') commit --only -m 'test(windows): verify native ARM64 C++ core behavior for MT and MD' -- examples/src/windows/except/CppTestEvents.h examples/src/windows/except/CppHelloWorld.cpp examples/src/windows/except/TestCppTypes.cpp tests/test_windows_arm64_cpp.py tests/test_windows_arm64_dynamic_crt.py tests/test_pe.py
```

### Task 6: Verify Native ARM64 Unwinding and Context Restoration

**Files:** Create `Qiling/tests/test_windows_arm64_cpp_exceptions.py`. Production changes are allowed only through the concrete blocker procedure below, not by implementing a Python unwinder in the test or hook.

**Interfaces:** `Arm64Context` is a test-only ctypes layout matching the installed Windows SDK ARM64_NT_CONTEXT: size0x390, X0 at0x8, FP at0xf0, LR at0xf8, SP at0x100, PC at0x108, V0 at0x110. `NativeArm64UnwindTests` directly invokes the real validated ntdll RtlVirtualUnwind export with synthetic, fully specified frame metadata and state. This is a native function probe, not application acceptance; Task7 verifies actual compiler-generated exception frames.

The Windows 11 ntdll currently exports RtlVirtualUnwind at RVA0x45770. Static inspection shows it calls an internal worker at0x47a38, not the separately exported RtlVirtualUnwind2. Resolve the export from the loaded table instead of hardcoding those RVAs in production. The existing opt-in can therefore remain initially restricted to RtlVirtualUnwind; widen it only on actual exercised evidence.

- [x] **Step 1: Add SDK layout assertions and a native frame probe**

Use the following code in the new exception test module, importing test helpers as modules to avoid duplicate unittest discovery:

```python
import ctypes
import os
from pathlib import Path
import struct
import unittest

from qiling.arch.models import ARM64_CPU_MODEL
from qiling.exception import QlErrorSyscallError
from qiling.os.const import POINTER
from qiling.os.windows import fncc
import test_windows_arm64_cpp as cpp_tests
import test_windows_arm64_dynamic_crt as crt_tests


class Arm64Vector(ctypes.LittleEndianStructure):
    _fields_ = [('Low', ctypes.c_uint64), ('High', ctypes.c_uint64)]


class Arm64Context(ctypes.LittleEndianStructure):
    _fields_ = [
        ('ContextFlags', ctypes.c_uint32), ('Cpsr', ctypes.c_uint32),
        ('X', ctypes.c_uint64 * 31), ('Sp', ctypes.c_uint64), ('Pc', ctypes.c_uint64),
        ('V', Arm64Vector * 32), ('Fpcr', ctypes.c_uint32), ('Fpsr', ctypes.c_uint32),
        ('Bcr', ctypes.c_uint32 * 8), ('Bvr', ctypes.c_uint64 * 8),
        ('Wcr', ctypes.c_uint32 * 2), ('Wvr', ctypes.c_uint64 * 2),
    ]


class NativeArm64UnwindTests(unittest.TestCase):
    def test_context_layout_matches_windows_arm64_sdk(self):
        self.assertEqual(ctypes.sizeof(Arm64Context), 0x390)
        self.assertEqual(Arm64Context.X.offset, 0x8)
        self.assertEqual(Arm64Context.X.offset + 29 * 8, 0xF0)
        self.assertEqual(Arm64Context.X.offset + 30 * 8, 0xF8)
        self.assertEqual(Arm64Context.Sp.offset, 0x100)
        self.assertEqual(Arm64Context.Pc.offset, 0x108)
        self.assertEqual(Arm64Context.V.offset, 0x110)
        self.assertEqual(Arm64Context.Fpcr.offset, 0x310)

    def run_frame(self, metadata_kind, *, enabled=True):
        ql = crt_tests.make_test_ql(self, rootfs=Path(os.environ['QL_WINDOWS_ARM64_CPP_ROOTFS']),
                                   windows_profile={'native_cpp_exceptions': str(enabled)})
        ql.loader.load_dll('ntdll.dll')
        self.assertEqual(ql.arch.uc.ctl_get_cpu_model(), ARM64_CPU_MODEL.ARM64_A72.value)
        unwind = ql.loader.import_address_table['ntdll.dll'][b'RtlVirtualUnwind']
        self.assertEqual(ql.os.is_native_cpp_exception_target('RtlVirtualUnwind', unwind), enabled)
        image_base = 0x68000000
        ql.mem.map(image_base, 0x4000)
        function_rva = 0x1000
        assembly = '; '.join((
            'stp x19, x20, [sp, #-32]!', 'stp d8, d9, [sp, #16]',
            'stp x29, x30, [sp, #-32]!', 'mov x29, sp', 'nop',
            'ldp x29, x30, [sp], #32', 'ldp d8, d9, [sp, #16]',
            'ldp x19, x20, [sp], #32', 'ret'))
        instructions, count = ql.arch.assembler.asm(assembly, image_base + function_rva)
        self.assertEqual(count, 9)
        ql.mem.write(image_base + function_rva, bytes(instructions))
        function_entry = image_base + 0x2000
        if metadata_kind == 'packed':
            packed = 1 | (9 << 2) | (1 << 13) | (2 << 16) | (3 << 21) | (4 << 23)
            ql.mem.write(function_entry, struct.pack('<II', function_rva, packed))
        else:
            xdata_rva = 0x2020
            header = 9 | (1 << 21) | (1 << 22) | (2 << 27)
            ql.mem.write(image_base + xdata_rva, struct.pack('<I', header) + bytes.fromhex('e183d80224e4e3e3'))
            ql.mem.write(function_entry, struct.pack('<II', function_rva, xdata_rva))
        frame = ql.mem.align_up(ql.os.heap.alloc(64 + 15), 16)
        caller_sp = frame + 64
        saved = {register: 0x1122334400000000 + register for register in (19, 20, 29)}
        saved_lr = image_base + 0x1800
        saved_fp = {8: 0x1020304050607080, 9: 0xA0B0C0D0E0F00010}
        ql.mem.write(frame, struct.pack('<QQ', saved[29], saved_lr))
        ql.mem.write(frame + 32, struct.pack('<QQ', saved[19], saved[20]))
        ql.mem.write(frame + 48, struct.pack('<QQ', saved_fp[8], saved_fp[9]))
        context = Arm64Context()
        context.ContextFlags = 0x00400007
        for register in range(31):
            context.X[register] = 0x5566778800000000 + register
        context.X[18] = ql.arch.regs.x18
        context.X[29] = frame
        context.Sp = frame
        context.Pc = image_base + function_rva + 16
        for register in range(32):
            context.V[register].Low = 0x12340000 + register
            context.V[register].High = 0x56780000 + register
        context_address = ql.mem.align_up(ql.os.heap.alloc(ctypes.sizeof(context) + 15), 16)
        ql.mem.write(context_address, bytes(context))
        outputs = ql.os.heap.alloc(16)
        ql.mem.write(outputs, bytes(16))
        returned = image_base + 0x1900
        ql.mem.write(returned, bytes.fromhex('1f2003d5'))
        args = tuple((POINTER, value) for value in (0, image_base, context.Pc, function_entry,
                                                   context_address, outputs, outputs + 8, 0))
        caller = ql.arch.uc.context_save()
        try:
            with ql.os.native_api_observer_scope():
                ql.os.fcall_select(fncc.CDECL).call_native(unwind, args, returned)
                ql.emu_start(unwind, returned, timeout=5_000_000)
            self.assertEqual(ql.arch.regs.pc, returned)
            self.assertEqual(ql.arch.regs.x0, 0)
            restored = Arm64Context.from_buffer_copy(ql.mem.read(context_address, ctypes.sizeof(context)))
        finally:
            ql.arch.uc.context_restore(caller)
        self.assertEqual(restored.Pc, saved_lr)
        self.assertEqual(restored.X[30], saved_lr)
        self.assertEqual(restored.Sp, caller_sp)
        self.assertEqual(restored.X[29], saved[29])
        self.assertEqual(restored.X[19], saved[19])
        self.assertEqual(restored.X[20], saved[20])
        self.assertEqual(restored.X[18], context.X[18])
        for register in range(21, 29):
            self.assertEqual(restored.X[register], context.X[register])
        for register in (8, 9):
            self.assertEqual(restored.V[register].Low, saved_fp[register])

    def test_native_packed_and_full_xdata_restore_integer_and_simd_state(self):
        for metadata_kind in ('packed', 'xdata'):
            with self.subTest(metadata=metadata_kind):
                self.run_frame(metadata_kind)

    def test_default_policy_still_rejects_arm64_native_unwind(self):
        with self.assertRaisesRegex(QlErrorSyscallError, 'RtlVirtualUnwind'):
            self.run_frame('packed', enabled=False)


if __name__ == '__main__':
    unittest.main()
```

The saved stack represents the end of the four-instruction prologue. The packed record has RegI2, RegF1 (two D registers), CR3, FrameSize4 (64 bytes), length9 instructions. The full xdata describes the same frame: `set_fp`, `save_fplr_x 32`, `save_fregp d8/d9 +16`, `save_r19r20_x 32`, `end`; the epilogue starts at unwind index1 because it omits `set_fp`. These encodings are from Microsoft's ARM64 exception format, not guesses from x64. Only the lower64 bits of D8/D9 are required preserved by this frame/ABI; do not require the volatile upper vector halves to match.

- [x] **Step 2: Run the real native probe and preserve the default-off negative control**

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try { & $python -m unittest -v test_windows_arm64_cpp_exceptions.NativeArm64UnwindTests }
finally { Pop-Location }
```

This verification task may pass immediately after Task4; do not deliberately break the runtime to manufacture RED. If it fails, distinguish an incorrect test frame from a real native path failure using the documented encoding and the exact guest PC/context delta. A timeout, missing API, unhandled native error, zeroed continuation PC, or incorrect restored register is a failed gate. No context-memory patch after the call is allowed to satisfy it.

Only direct native RtlVirtualUnwind is measured here. Existing x64 passthrough behavior and native C defaults must remain unchanged. Do not claim full Windows exception compatibility from these two deterministic frames.

- [x] **Step 3: Reduce any real blocker before changing the OS boundary**

If the real export calls an unavailable OS service or another intercepted native helper, capture the first failure with its loaded module, PC/RVA, arguments, and context state. Prove actual ownership and native instruction bytes before expanding a target allowlist. If the fault is an unsupported instruction, reproduce the exact instruction with correct state on A72 and select a compatible Windows 11 dependency when required; no MAX or instruction patch.

Any production correction must be specified as an exact failing test plus owning implementation in an amendment reviewed before execution. Do not add a Python unwind interpreter, fake handler address, or unconditional success return. If the problem requires a different exception architecture or an excluded kernel dispatcher, stop for a user-approved design amendment. Otherwise fix the reduced owner, immediately rerun its focused RED/GREEN, then rerun this probe. This is an explicit blocking gate, not an unspecified later implementation.

- [x] **Step 4: Run the native/default metadata checks and commit only verified probes**

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try {
    & $python -m unittest -v test_windows_arm64_cpp_exceptions.NativeArm64UnwindTests test_windows_arm64_cpp.CppNativePolicyTests test_windows_arm64.WindowsArm64MetadataTests
    if ($LASTEXITCODE -ne 0) { throw 'Native unwind or default metadata policy failed.' }
} finally { Pop-Location }
git -C (Join-Path $workspace 'Qiling') diff --check
git -C (Join-Path $workspace 'Qiling') add -- tests/test_windows_arm64_cpp_exceptions.py
git -C (Join-Path $workspace 'Qiling') commit --only -m 'test(windows): verify native ARM64 unwind context restoration' -- tests/test_windows_arm64_cpp_exceptions.py
```

Existing malformed function-table/xdata checks must still reject invalid metadata. Any production fix from a reviewed amendment gets a separate path-scoped commit and report; do not sweep it into a passing probe commit or advance before this gate is green.

### Task 7: Verify Typed Exceptions, Rethrow, and Exact RAII Cleanup

**Files:** Modify [TestCppEx.cpp](../../../Qiling/examples/src/windows/except/TestCppEx.cpp), `Qiling/tests/test_windows_arm64_cpp.py`, and `Qiling/tests/test_windows_arm64_cpp_exceptions.py`. Reuse `CppTestEvents.h`; do not create another guest event mechanism.

**Interfaces:** Event IDs20-58 below describe deterministic lifetimes and catch order;90/91 represent forbidden paths and accompany `ql_cpp_require(false)`. The same `run_cpp_case` adds `exception_bodies` for roles `throw`, `handler`, `dispatch`, and `unwind`. Both exception workloads use identical source/assertions with different optimizer flags and both linkages. A `throw;` identity check compares the same live caught object by reference, not compiler-optional copies of throw operands.

### Reviewed Blocker Amendment: ARM64 NtContinue

The first real exception run reached the native ntdll NtContinue/ZwContinue
syscall stub with `TestAlert=0` and an SDK ARM64 context whose flags are
`0x20400007` (FULL plus UNWOUND_TO_CALL). Native code had already selected the
continuation; the missing behavior is this specific OS context handoff, not
Python exception dispatch. Independent review approved the bounded contract:

- Authorize exact validated ntdll NtContinue/ZwContinue addresses under the existing ARM64 C++ opt-in only, with cold/warm reconstruction and failed-load cleanup outside the five-field cache. Treat the aliases as equivalent for CALL/ENTER lookup, preferring the intercepted alias when both are registered. Unknown names, other owners/nonentry addresses and default/non-ARM64 paths remain strict.
- Use a dedicated QlOsWindows branch after explicit CALL selection and before ordinary API return/native-return processing. Typed ntdll prototypes describe ContextRecord and TestAlert but must not implement success as a normal winsdkapi return. Honor ENTER argument changes or stop, suppress EXIT on success and do not create a continuation return frame. RtlRestoreContext stays native and unchanged.
- Validate the complete aligned/readable 0x390-byte SDK context and all flags before mutation. Require the ARM64 tag, CONTROL and TestAlert zero; accept INTEGER, FLOATING_POINT, explicit X18 and observed UNWOUND_TO_CALL metadata. Reject debug/xstate, other unreviewed flags and unsupported alerting rather than simulate them.
- CONTROL restores FP/LR/SP/PC/CPSR, INTEGER restores X0-X28 except X18, FLOATING_POINT restores full Q0-Q31 and FPCR/FPSR, and only the explicit X18 flag restores X18. Preserve unrequested groups. Roll back register-write failures with a full Unicorn context; never modify the supplied context buffer after validation to fake success.
- Transfer directly to restored PC/SP with no normal API writeback/unwind. Remove only abandoned same-thread native observer frames and the matching continuation frame using existing stack/return metadata, preserve other-thread/non-abandoned frames, and prune unused return hooks.
- Focused tests first prove the missing boundary, then group-masked full readback, X18 preservation, invalid-input no-change, write rollback, alias/override precedence, ENTER/no EXIT, sentinel continuation instead of old LR, observer cleanup, default strictness and cache isolation. The unchanged four-identity exception gate remains mandatory afterward.
- Owning files are existing pe.py registration, windows.py dispatch/context helper, ntdll.py prototypes and the existing Windows structure module if a reusable SDK layout is needed. Focused regressions stay in the exception test module; production never imports its test-only layout. Commit this reduced correction separately, preserving the pending exception guest/harness slice and parent gitlink.

### Approved Amendment: Exact Native Memset Thunk

The full-run audit found calls to the existing empty Python memset passthrough
wrapper. The real ntdll memset export is a direct AArch64 branch thunk; its
enclosing CHPE kind1 range spans an executable-section gap. Independent review
and the user approved the following exact-target rule, without changing the
existing CRT or other native-family range validators:

- Under ARM64 C++ opt-in only, validate the actual loaded ntdll memset export instruction and its same-image native destination. Require strict AA64/default-view and structural CHPE metadata, type0/1 membership, aligned executable entry and destination, and a single direct unconditional B to a real non-control body instruction. Reject type2, gaps, non-export entries, cross-image destinations, conditional/indirect/call branches and multi-hop veneers.
- Store only exact export eligibility, not the enclosing range. Reconstruct it on cold/warm loads and clear it on failure, preserving the five-field cache. Reuse the existing memset prototype for native ENTER/EXIT observation without invoking its Python body. Default/x64 behavior and explicit CALL overrides stay unchanged.
- Add desired-success RED/GREEN tests through ordinary interception with the full Python-hook audit: exact fill bounds, low-byte truncation, zero-count no writes, return-pointer identity, and actually executed non-control destination instructions. Cover wrong owners, unsupported instructions, type2/gap targets, missing export, cache isolation and failure cleanup. Do not invent a null/nonzero-size C contract.
- Owning production changes are confined to the existing loader and Windows dispatch policy, with focused tests in the existing C++ modules. Preserve A72, the original timeout, all events and the full no-Python-CRT assertion.

### Reviewed Amendment: Private Dispatcher Evidence

The pinned ARM64 ntdll does not export RtlDispatchException. Its exact Microsoft
public PDB identifies that function at RVA 0x44420, size 0x478, not the earlier
disproved RtlLookupFunctionEntry candidate at 0x44920. Independent review
approved a test-only verified symbol record keyed by the actual file hash,
CodeView GUID/age, timestamp and image size. Validate that identity and the
complete native executable function span before observing its entry and real
non-control instructions. Unknown identities fail closed. Do not fabricate a
loader export, grant runtime permission, download symbols during tests, or
replace the named dispatch role with a heuristic. The same helper must serve
all exception linkages, optimizations and later cache modes.

- [x] **Step 1: Add the exception acceptance contract and capture RED**

In the exception test module, define the complete expected sequence and run the shared native harness:

```python
EXCEPTION_EVENTS = (
    [1, 3]
    + [20, 21, 22, 23, 27, 24, 25, 26, 28, 29]
    + [30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40]
    + [41, 42, 43, 44, 45, 46, 47, 48]
    + [49, 50, 51, 52, 53, 54, 55, 56, 57, 58]
    + [4, 2]
)


class CppExceptionAcceptanceTests(unittest.TestCase):
    def test_standard_exceptions_for_both_linkages_and_optimizations(self):
        from test_pe import QLWinSingleTest
        import tempfile
        for linkage in cpp_tests.CPP_LINKAGES:
            for workload in ('exceptions-od', 'exceptions-o2'):
                identity = f'{linkage}/{workload}'
                with self.subTest(identity=identity), tempfile.TemporaryDirectory() as temporary:
                    sample, rootfs, paths, build = cpp_tests.stage_cpp_case(Path(temporary), identity)
                    result = QLWinSingleTest(lambda: cpp_tests.run_cpp_case(
                        sample, rootfs, paths, build, EXCEPTION_EVENTS, libcache=False)).run(timeout=180)
                    self.assertEqual(result['events'], EXCEPTION_EVENTS)
                    self.assertEqual(result['output'], b'y' * 14)
                    for role in ('throw', 'handler', 'dispatch', 'unwind'):
                        self.assertTrue(result['exception_bodies'][role], role)
```

The first RED should be the uninstrumented exception sample's missing event symbol or new expected sequence, not a missing Python import. The shared runner is already validated by the core gate; extend observation in the next step before adding guest behavior. Use a narrowed one-identity diagnostic if the first genuine runtime failure would otherwise repeat identically four times.

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try { & $python -m unittest -v test_windows_arm64_cpp_exceptions.CppExceptionAcceptanceTests }
finally { Pop-Location }
```

- [x] **Step 2: Extend native observation without changing guest behavior**

In the shared runner, classify actual main-image map symbols and loaded export symbols by role:

```python
def exception_role(name):
    if 'CxxThrowException' in name:
        return 'throw'
    if 'CxxFrameHandler' in name:
        return 'handler'
    if name == 'RtlDispatchException':
        return 'dispatch'
    if name in ('RtlVirtualUnwind', 'RtlVirtualUnwind2', 'RtlUnwindEx'):
        return 'unwind'
    return None
```

After Qiling construction and `base` selection, build role-entry sets from real addresses, for both static and dynamic handler ownership:

```python
exception_entries = {role: set() for role in ('throw', 'handler', 'dispatch', 'unwind')}
for start, end, symbols in rows:
    for name, owner in symbols:
        role = exception_role(name)
        if role is not None:
            exception_entries[role].add(base + start)
for table in ql.loader.import_address_table.values():
    for name, address in table.items():
        if isinstance(name, bytes):
            role = exception_role(name.decode(errors='replace'))
            if role is not None:
                exception_entries[role].add(address)
exception_seen = {role: set() for role in exception_entries}
exception_bodies = {role: set() for role in exception_entries}
```

In the existing code observer, before its `len(native_body)` early return, record real entry and subsequent non-control instructions in that entry's bounded native body. Keep the existing general C++ native-body attribution too:

```python
for role, entries in exception_entries.items():
    if address in entries:
        exception_seen[role].add(address)
    if any(entry < address < entry + 0x80 for entry in exception_seen[role]):
        owner = ql.loader.find_containing_image(address)
        eligible = owner is not None and (
            owner.base == base or ql.loader.is_native_crt_address(address)
            or ql.loader.is_native_exception_address(address))
        if eligible:
            instruction = next(ql.arch.disassembler.disasm(bytes(ql.mem.read(address, size)), address), None)
            if is_native_body_instruction(instruction):
                exception_bodies[role].add(address)
```

Only main-time execution is measured by this observer; before-constructor profiling and strict DLL initializer checks remain active for startup. The instruction window supplements semantic checks; it is not a replacement for real catches/destruction or context probes. If an actual export is only a branch thunk, identify its real target with PE/map/disassembly evidence and follow that bounded target in the observer; never accept an entry-hook count alone or add an unused Python implementation to satisfy observation.

Before returning the common runner's result, assert the exception role contract and include sorted body sets in the result:

```python
if build['sample'].startswith('exceptions-'):
    for role in exception_entries:
        assert exception_seen[role] and exception_bodies[role], (role, exception_seen, exception_bodies)
```

```python
{'exception_bodies': {role: sorted(addresses) for role, addresses in exception_bodies.items()}}
```

The dictionary above supplies the additional result field, not a replacement for the other observations. These shared-runner assertions also apply to cold/warm exception runs in Task8. No exception-role requirement is imposed on Hello World/type workloads. The existing Python audit includes the C++/CRT module families; pure Windows OS service hooks remain allowed.

- [x] **Step 3: Add the deterministic guest exception cases**

Include `CppTestEvents.h` and keep the existing test1/test2/test3 functions unchanged. Under `#ifdef QL_CPP_ACCEPTANCE`, add these probes before `main`:

```cpp
#ifdef QL_CPP_ACCEPTANCE
struct QlCppPayload {
    unsigned value;
};

class QlCppGuard {
    std::uint32_t destroyed_event;
public:
    QlCppGuard(std::uint32_t constructed, std::uint32_t destroyed) noexcept
        : destroyed_event(destroyed) { ql_cpp_record(constructed); }
    QlCppGuard(const QlCppGuard&) = delete;
    QlCppGuard& operator=(const QlCppGuard&) = delete;
    ~QlCppGuard() noexcept { ql_cpp_record(destroyed_event); }
};

__declspec(noinline) void ql_cpp_throw_leaf() {
    QlCppGuard first(22, 25);
    QlCppGuard second(23, 24);
    ql_cpp_record(27);
    throw QlCppPayload{0x12345678};
}

__declspec(noinline) void ql_cpp_typed_case() {
    ql_cpp_record(20);
    try {
        QlCppGuard outer(21, 26);
        try {
            ql_cpp_throw_leaf();
            ql_cpp_require(false);
        } catch (unsigned) {
            ql_cpp_record(90);
            ql_cpp_require(false);
        }
    } catch (const QlCppPayload& payload) {
        ql_cpp_require(payload.value == 0x12345678);
        ql_cpp_record(28);
    }
    ql_cpp_record(29);
}

__declspec(noinline) void ql_cpp_rethrow_case() {
    ql_cpp_record(30);
    const QlCppPayload* original = nullptr;
    try {
        QlCppGuard outer(31, 38);
        try {
            QlCppGuard inner(32, 34);
            ql_cpp_record(33);
            throw QlCppPayload{0x31415926};
        } catch (const QlCppPayload& payload) {
            ql_cpp_record(35);
            original = &payload;
            ql_cpp_require(payload.value == 0x31415926);
            QlCppGuard catch_scope(36, 37);
            throw;
        }
    } catch (const QlCppPayload& payload) {
        ql_cpp_require(original == &payload && payload.value == 0x31415926);
        ql_cpp_record(39);
    }
    ql_cpp_record(40);
}

__declspec(noinline) void ql_cpp_nested_case() {
    ql_cpp_record(41);
    const QlCppPayload* original = nullptr;
    try {
        try {
            throw QlCppPayload{0x27182818};
        } catch (const QlCppPayload& outer) {
            original = &outer;
            ql_cpp_record(42);
            try {
                QlCppGuard nested(43, 44);
                throw 0x00ABCDEFu;
            } catch (unsigned inner) {
                ql_cpp_require(inner == 0x00ABCDEFu);
                ql_cpp_record(45);
            }
            ql_cpp_require(outer.value == 0x27182818);
            ql_cpp_record(46);
            throw;
        }
    } catch (const QlCppPayload& payload) {
        ql_cpp_require(original == &payload && payload.value == 0x27182818);
        ql_cpp_record(47);
    }
    ql_cpp_record(48);
}

struct QlCppThrowingObject : QlCppGuard {
    QlCppGuard first;
    QlCppGuard second;
    __declspec(noinline) QlCppThrowingObject()
        : QlCppGuard(50, 56), first(51, 55), second(52, 54) {
        ql_cpp_record(53);
        throw QlCppPayload{0x10203040};
    }
    ~QlCppThrowingObject() noexcept {
        ql_cpp_record(91);
        ql_cpp_require(false);
    }
};

__declspec(noinline) void ql_cpp_constructor_failure_case() {
    ql_cpp_record(49);
    try {
        QlCppThrowingObject incomplete;
        ql_cpp_require(false);
    } catch (const QlCppPayload& payload) {
        ql_cpp_require(payload.value == 0x10203040);
        ql_cpp_record(57);
    }
    ql_cpp_record(58);
}
#endif
```

Replace only the existing main body with this sequence, keeping its fourteen `y` and zero `n` output contract:

```cpp
int main() {
    ql_cpp_record(3);
    test1();
    test2();
    test3();
#ifdef QL_CPP_ACCEPTANCE
    ql_cpp_typed_case();
    ql_cpp_rethrow_case();
    ql_cpp_nested_case();
    ql_cpp_constructor_failure_case();
#endif
    ql_cpp_record(4);
    return ql_cpp_result();
}
```

The volatile event writes prevent dead-code elimination of lifetime observations. No-inline applies only to the cross-frame/constructor boundaries that the test needs; `/O2` otherwise remains enabled. Do not count exception-object constructor copies or destructors, because copy elision is not the behavior under test. The guard objects themselves are noncopyable and have a deterministic lifetime sequence.

- [x] **Step 4: Build both optimizations/linkages and run the exception gate**

```powershell
& (Join-Path $workspace '.vscode/build-windows-arm64.ps1') -SampleSet Cpp
if ($LASTEXITCODE -ne 0) { throw 'Exception probe build failed.' }
& (Join-Path $workspace '.vscode/setup-windows-arm64-md.ps1') -SampleSet Cpp
if ($LASTEXITCODE -ne 0) { throw 'Exception sample closure did not collect.' }
Push-Location (Join-Path $workspace 'Qiling/tests')
try {
    & $python -m unittest -v test_windows_arm64_cpp_exceptions.CppExceptionAcceptanceTests test_windows_arm64_cpp_exceptions.NativeArm64UnwindTests test_windows_arm64_cpp.CppCoreAcceptanceTests
    if ($LASTEXITCODE -ne 0) { throw 'Native C++ core or exception gate failed.' }
} finally { Pop-Location }
```

This is the immediate check after guest code edits. If a new real runtime blocker appears, preserve the first failing linkage/optimization identity and its exact event prefix, PC/module/API, native ownership, and context delta. Reduce at the existing Windows owner before changing code, add a precise reviewed amendment, and rerun the same failure. Do not modify guest event expectations to match wrong behavior, drop `/O2`, disable stack/security checks, accept missing catches, or substitute a Python frame handler.

An actual ARM64 continuation/context service reached at a syscall boundary can be implemented only with the SDK layout/flag contract and a focused restore/readback regression. Task6's test layout is evidence, not permission to pass an x64 CONTEXT or overwrite X18 when the flags do not request it. If the missing behavior needs a general kernel dispatcher or a custom Python unwinder, stop for user approval of a changed design. All four exception build identities must pass before this task completes.

- [x] **Step 5: Commit the verified standard C++ exception gate**

```powershell
git -C (Join-Path $workspace 'Qiling') diff --check
git -C (Join-Path $workspace 'Qiling') add -- examples/src/windows/except/TestCppEx.cpp tests/test_windows_arm64_cpp.py tests/test_windows_arm64_cpp_exceptions.py
git -C (Join-Path $workspace 'Qiling') commit --only -m 'test(windows): verify ARM64 C++ exceptions and RAII for MT and MD' -- examples/src/windows/except/TestCppEx.cpp tests/test_windows_arm64_cpp.py tests/test_windows_arm64_cpp_exceptions.py
```

### Task 8: Verify Per-Identity Cold/Warm Caches and Persist Exact Results

**Files:** Modify `Qiling/tests/test_windows_arm64_cpp.py` and `Qiling/tests/test_windows_arm64_cpp_exceptions.py`. No new runtime cache format or registry implementation is needed.

**Interfaces:** `reset_cpp_overlay(rootfs, sample) -> None` removes only the selected temporary rootfs's `<targetname>_diff.json` overlay, preserving source hives and DLL caches. `assert_cpp_workload_output(workload, output)` centralizes existing output assertions. Optional `QL_WINDOWS_ARM64_CPP_RESULTS` selects an empty results directory; `record_cpp_result(identity, mode, result)` writes one exclusive JSON file per identity/mode after all assertions pass. A core/exception uncached run is recorded once, and each cold/warm pair adds two records, totaling24 per backend and48 across both.

- [x] **Step 1: Add an overlay-isolation test and matrix acceptance**

Add this focused test to the core module:

```python
class CppCacheIsolationTests(unittest.TestCase):
    def test_reset_removes_only_selected_process_overlay(self):
        with tempfile.TemporaryDirectory() as temporary:
            rootfs = Path(temporary)
            overlay = rootfs / 'registry/probe.exe_diff.json'
            other = rootfs / 'registry/other.exe_diff.json'
            hive = rootfs / 'Windows/registry/SYSTEM'
            cache = rootfs / 'Windows/System32/probe.dll.cache2'
            for path in (overlay, other, hive, cache):
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(b'preserve-except-selected-overlay')
            reset_cpp_overlay(rootfs, Path('probe.exe'))
            self.assertFalse(overlay.exists())
            for path in (other, hive, cache):
                self.assertEqual(path.read_bytes(), b'preserve-except-selected-overlay')
            reset_cpp_overlay(rootfs, Path('probe.exe'))

    def test_result_recorder_preserves_identity_and_rejects_duplicates(self):
        with tempfile.TemporaryDirectory() as temporary, \
             mock.patch.dict(os.environ, {'QL_WINDOWS_ARM64_CPP_RESULTS': temporary,
                                           'LIBUNICORN_PATH': 'backend-for-recorder-unit-test'}):
            result = {'output': b'unit-test-data', 'events': [1, 3, 4, 2]}
            record_cpp_result('MT/hello', 'uncached', result)
            path = Path(temporary) / 'MT/hello/uncached.json'
            recorded = json.loads(path.read_text(encoding='utf-8'))
            self.assertEqual((recorded['id'], recorded['mode']), ('MT/hello', 'uncached'))
            self.assertEqual(recorded['output'], 'unit-test-data')
            self.assertEqual(result['output'], b'unit-test-data')
            with self.assertRaises(FileExistsError):
                record_cpp_result('MT/hello', 'uncached', result)
            with self.assertRaises(ValueError):
                record_cpp_result('../unknown', 'uncached', result)
```

Run `test_windows_arm64_cpp.CppCacheIsolationTests` RED before implementing the missing helper. Add the matrix to the exception test module, where both core and exception expected sequences are available without circular imports:

```python
class CppCacheMatrixTests(unittest.TestCase):
    def test_all_build_identities_with_cold_and_warm_cache(self):
        from qiling.loader.pe import QlPeCache
        from test_pe import QLWinSingleTest
        import tempfile
        for identity in sorted(cpp_tests.CPP_IDS):
            workload = identity.split('/', 1)[1]
            expected_events = EXCEPTION_EVENTS if workload.startswith('exceptions-') else cpp_tests.CORE_EVENTS[workload]
            with self.subTest(identity=identity), tempfile.TemporaryDirectory() as temporary:
                sample, rootfs, paths, build = cpp_tests.stage_cpp_case(Path(temporary), identity)
                expected_paths = sorted(os.path.normcase(str(path)) for path in paths)
                caches = [Path(QlPeCache.cache_filename(str(path))) for path in paths]
                self.assertFalse(any(path.exists() for path in caches))
                cold = QLWinSingleTest(lambda: cpp_tests.run_cpp_case(
                    sample, rootfs, paths, build, expected_events, libcache=True)).run(timeout=180)
                cpp_tests.assert_cpp_workload_output(workload, cold['output'])
                self.assertEqual(sorted(event['path'] for event in cold['restores']), expected_paths)
                self.assertTrue(all(not event['hit'] for event in cold['restores']))
                self.assertEqual(sorted(cold['saves']), expected_paths)
                fingerprints = {path: (path.stat().st_mtime_ns, cpp_tests.collector.hash_file(path)) for path in caches}
                cpp_tests.record_cpp_result(identity, 'cold', cold)
                cpp_tests.reset_cpp_overlay(rootfs, sample)
                self.assertFalse((rootfs / 'registry' / (sample.name + '_diff.json')).exists())
                warm = QLWinSingleTest(lambda: cpp_tests.run_cpp_case(
                    sample, rootfs, paths, build, expected_events, libcache=True)).run(timeout=180)
                cpp_tests.assert_cpp_workload_output(workload, warm['output'])
                self.assertEqual(sorted(event['path'] for event in warm['restores']), expected_paths)
                self.assertTrue(all(event['hit'] and event['fields'] == 5 and event['private_type'] == 'bytearray'
                                    for event in warm['restores']))
                self.assertEqual(warm['saves'], [])
                self.assertEqual({path: (path.stat().st_mtime_ns, cpp_tests.collector.hash_file(path)) for path in caches}, fingerprints)
                self.assertEqual(cold['events'], warm['events'])
                self.assertEqual(sorted(entry['module'] for entry in cold['initializers']),
                                 sorted(entry['module'] for entry in warm['initializers']))
                cpp_tests.record_cpp_result(identity, 'warm', warm)
```

Because `run_cpp_case` checks required initialization records, real native bodies, events, normal main return, and observed exit on every call, the warm run cannot pass by inheriting a cold initialized instance. The per-ID rootfs only contains its own DLL closure. No comparison uses the entire eight-sample union as an expected load set.

- [x] **Step 2: Implement the small shared helpers and extend serializable evidence**

```python
def reset_cpp_overlay(rootfs, sample):
    overlay = Path(rootfs) / 'registry' / (Path(sample).name + '_diff.json')
    if overlay.exists():
        overlay.unlink()

def assert_cpp_workload_output(workload, output):
    if workload == 'hello':
        assert output in (b'Hello World!\n', b'Hello World!\r\n'), output
    elif workload == 'types':
        assert output.count(b'GOOD') == 12 and output.count(b'BAD') == 0, output
    elif workload in ('exceptions-od', 'exceptions-o2'):
        assert output == b'y' * 14, output
    else:
        raise ValueError(f'Unknown C++ workload: {workload}')

def record_cpp_result(identity, mode, result):
    directory = os.environ.get('QL_WINDOWS_ARM64_CPP_RESULTS')
    if not directory:
        return
    if identity not in CPP_IDS or mode not in ('uncached', 'cold', 'warm'):
        raise ValueError('Unknown C++ result identity or cache mode')
    record = dict(result)
    record.update({'id': identity, 'mode': mode, 'output': result['output'].decode('utf-8'),
                   'backend': os.environ['LIBUNICORN_PATH']})
    path = Path(directory) / identity / (mode + '.json')
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open('x', encoding='utf-8') as handle:
        json.dump(record, handle, indent=2, sort_keys=True)
```

Exclusive result creation rejects an accidentally repeated identity/mode instead of silently overwriting evidence. Call `record_cpp_result(identity, 'uncached', result)` in the existing core and exception uncached tests only after output, event, and native-role assertions pass. Replace their duplicated output checks with `assert_cpp_workload_output` while preserving RTTI checks and the exception role requirements.

Add actual `cpu_model`, `main_returns`, and `python_crt_calls` to `run_cpp_case`'s return dict; all are already computed or directly queryable from the actual instance:

```python
{
    'cpu_model': ql.arch.uc.ctl_get_cpu_model(),
    'main_returns': main_returns,
    'python_crt_calls': python_crt,
}
```

Return `exception_bodies` as sorted lists and `initializers`/`termination`/`restores`/`saves` as the already validated observations. Do not serialize emulator objects, process context objects, or registry content.

- [x] **Step 3: Run the isolation unit and complete Release cache matrix**

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try {
    & $python -m unittest -v test_windows_arm64_cpp.CppCacheIsolationTests
    if ($LASTEXITCODE -ne 0) { throw 'Temporary registry overlay reset failed.' }
    & $python -m unittest -v test_windows_arm64_cpp_exceptions.CppCacheMatrixTests
    if ($LASTEXITCODE -ne 0) { throw 'C++ per-identity cache matrix failed.' }
} finally { Pop-Location }
```

Run the unit immediately after the helper edit, then the matrix. Both linkage/optimization sets must succeed with exact DLL counts and no warm rewrites. If a metadata rebasing or runtime-state bug appears, reduce and repair at its existing owner through a reviewed amendment; do not invalidate all caches on warm load or relax the hit/count assertions.

- [x] **Step 4: Commit the cache-matrix gate**

```powershell
git -C (Join-Path $workspace 'Qiling') diff --check
git -C (Join-Path $workspace 'Qiling') add -- tests/test_windows_arm64_cpp.py tests/test_windows_arm64_cpp_exceptions.py
git -C (Join-Path $workspace 'Qiling') commit --only -m 'test(windows): verify C++ cache and process isolation for every build' -- tests/test_windows_arm64_cpp.py tests/test_windows_arm64_cpp_exceptions.py
```

### Task 9: Add C++ Workflows and Linkage-Aware Usage

**Files:** Modify [.vscode/tasks.json](../../../.vscode/tasks.json), [README.md](../../../README.md), and `Qiling/tests/test_windows_arm64_cpp.py`.

**Interfaces:** Add seven task labels: `Build/Windows ARM64 C++ samples`, `Setup/Windows ARM64 C++ rootfs`, `Verify/Windows ARM64 C++ rootfs`, `Run/Windows ARM64 C++/Release`, `Run/Windows ARM64 C++/Debug`, `Test/Windows ARM64 C++/Release`, and `Test/Windows ARM64 C++/Debug`. Add `windowsArm64CppLinkage` and `windowsArm64CppWorkload` inputs. The sample selector values include the workload directory and basename; neither selection changes the shared profile. All old task definitions/defaults and C environment variables remain unchanged.

- [x] **Step 1: Add task-graph and ordinary-run tests**

```python
class CppWorkflowTests(unittest.TestCase):
        def test_tasks_keep_both_linkages_and_all_workload_choices(self):
                workspace = Path(os.environ['ARM64EMU_WORKSPACE'])
                document = json.loads((workspace / '.vscode/tasks.json').read_text(encoding='utf-8'))
                labels = [task['label'] for task in document['tasks']]
                self.assertEqual(len(labels), len(set(labels)))
                tasks = {task['label']: task for task in document['tasks']}
                inputs = {item['id']: item for item in document['inputs']}
                self.assertEqual(inputs['windowsArm64CppLinkage']['options'], ['MT', 'MD'])
                self.assertEqual({item['value'] for item in inputs['windowsArm64CppWorkload']['options']}, {
                        'hello/CppHelloWorld', 'types/TestCppTypes', 'exceptions-od/TestCppEx', 'exceptions-o2/TestCppEx'})
                self.assertEqual(tasks['Build/Windows ARM64 C++ samples']['args'][-2:], ['-SampleSet', 'Cpp'])
                for configuration in ('Release', 'Debug'):
                        run = tasks[f'Run/Windows ARM64 C++/{configuration}']
                        self.assertIn('${workspaceFolder}/build/guests/arm64_windows_cpp/${input:windowsArm64CppLinkage}/${input:windowsArm64CppWorkload}.exe', run['args'])
                        self.assertIn('${workspaceFolder}/Qiling/examples/profiles/windows_arm64_cpp.ql', run['args'])
                        self.assertEqual(run['options']['env']['LIBUNICORN_PATH'], '${workspaceFolder}/build/' + configuration)
                        test = tasks[f'Test/Windows ARM64 C++/{configuration}']
                        self.assertEqual(test['args'][-2:], ['test_windows_arm64_cpp', 'test_windows_arm64_cpp_exceptions'])
                        self.assertEqual(test['options']['env']['QL_WINDOWS_ARM64_CPP_SAMPLES'],
                                                         '${workspaceFolder}/build/guests/arm64_windows_cpp/samples.json')
                for task in document['tasks']:
                        dependencies = task.get('dependsOn', [])
                        if isinstance(dependencies, str):
                                dependencies = [dependencies]
                        self.assertTrue(set(dependencies) <= set(labels), task['label'])
                self.assertTrue(tasks['Build/All/Release']['group']['isDefault'])
                self.assertTrue(tasks['Test/Release']['group']['isDefault'])

        def test_ordinary_cli_uses_the_same_profile_for_static_and_dynamic(self):
                workspace = Path(os.environ['ARM64EMU_WORKSPACE'])
                for identity in ('MT/hello', 'MD/exceptions-o2'):
                        with self.subTest(identity=identity), tempfile.TemporaryDirectory() as temporary:
                                sample, rootfs, paths, build = stage_cpp_case(Path(temporary), identity)
                                result = subprocess.run([
                                        sys.executable, str(workspace / 'Qiling/qltool'), 'run', '-f', str(sample),
                                        '--rootfs', str(rootfs), '--profile', str(workspace / 'Qiling/examples/profiles/windows_arm64_cpp.ql'),
                                        '--timeout', '30000000', '--verbose', 'off'],
                                        cwd=workspace, capture_output=True, timeout=180)
                                self.assertEqual(result.returncode, 0, result.stderr.decode(errors='replace'))
                                assert_cpp_workload_output(build['sample'], result.stdout)
```

Run only the graph test RED first; missing C++ labels/inputs are the expected failure. The ordinary CLI check demonstrates that the usable command selects the same policy; guest-native semantics and true termination are proved by Tasks5-8, not CLI process status alone.

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try { & $python -m unittest -v test_windows_arm64_cpp.CppWorkflowTests.test_tasks_keep_both_linkages_and_all_workload_choices }
finally { Pop-Location }
```

- [x] **Step 2: Append the task objects and selectors**

Append these objects to the existing tasks array, keeping the neighboring format and all existing objects unchanged:

```json
[
    {
        "label": "Build/Windows ARM64 C++ samples",
        "detail": "Build all eight ARM64 C++ MT/MD sample variants.",
        "type": "process", "command": "pwsh",
        "args": ["-NoProfile", "-File", "${workspaceFolder}/.vscode/build-windows-arm64.ps1", "-SampleSet", "Cpp"],
        "group": "build", "problemMatcher": []
    },
    {
        "label": "Setup/Windows ARM64 C++ rootfs",
        "detail": "Collect and verify the C++ sample set's private Windows 11 dependencies.",
        "type": "process", "command": "pwsh",
        "args": ["-NoProfile", "-File", "${workspaceFolder}/.vscode/setup-windows-arm64-md.ps1", "-SampleSet", "Cpp"],
        "options": {"env": {"PYTHONPATH": "${workspaceFolder}/Unicorn/bindings/python", "LIBUNICORN_PATH": "${workspaceFolder}/build/Release"}},
        "dependsOn": ["Build/All/Release", "Build/Windows ARM64 C++ samples"],
        "dependsOrder": "sequence", "problemMatcher": []
    },
    {
        "label": "Verify/Windows ARM64 C++ rootfs",
        "detail": "Verify current C++ sample identities and installed dependency closures.",
        "type": "process", "command": "pwsh",
        "args": ["-NoProfile", "-File", "${workspaceFolder}/.vscode/setup-windows-arm64-md.ps1", "-SampleSet", "Cpp", "-VerifyOnly"],
        "options": {"env": {"PYTHONPATH": "${workspaceFolder}/Unicorn/bindings/python", "LIBUNICORN_PATH": "${workspaceFolder}/build/Release"}},
        "dependsOn": ["Build/All/Release", "Build/Windows ARM64 C++ samples"],
        "dependsOrder": "sequence", "problemMatcher": []
    },
    {
        "label": "Run/Windows ARM64 C++/Release",
        "detail": "Choose an MT/MD C++ workload and run it on Cortex-A72 with the Release backend.",
        "type": "process", "command": "${workspaceFolder}/.venv/Scripts/python.exe",
        "args": ["${workspaceFolder}/Qiling/qltool", "run", "-f", "${workspaceFolder}/build/guests/arm64_windows_cpp/${input:windowsArm64CppLinkage}/${input:windowsArm64CppWorkload}.exe", "--rootfs", "${workspaceFolder}/Qiling/examples/rootfs/arm64_windows_cpp", "--profile", "${workspaceFolder}/Qiling/examples/profiles/windows_arm64_cpp.ql", "--verbose", "off"],
        "options": {"env": {"PYTHONPATH": "${workspaceFolder}/Unicorn/bindings/python", "LIBUNICORN_PATH": "${workspaceFolder}/build/Release"}},
        "dependsOn": ["Build/All/Release", "Build/Windows ARM64 C++ samples", "Verify/Windows ARM64 C++ rootfs"],
        "dependsOrder": "sequence", "problemMatcher": []
    },
    {
        "label": "Run/Windows ARM64 C++/Debug",
        "detail": "Choose the same MT/MD C++ workloads with the Debug backend.",
        "type": "process", "command": "${workspaceFolder}/.venv/Scripts/python.exe",
        "args": ["${workspaceFolder}/Qiling/qltool", "run", "-f", "${workspaceFolder}/build/guests/arm64_windows_cpp/${input:windowsArm64CppLinkage}/${input:windowsArm64CppWorkload}.exe", "--rootfs", "${workspaceFolder}/Qiling/examples/rootfs/arm64_windows_cpp", "--profile", "${workspaceFolder}/Qiling/examples/profiles/windows_arm64_cpp.ql", "--verbose", "off"],
        "options": {"env": {"PYTHONPATH": "${workspaceFolder}/Unicorn/bindings/python", "LIBUNICORN_PATH": "${workspaceFolder}/build/Debug"}},
        "dependsOn": ["Build/All/Debug", "Build/Windows ARM64 C++ samples", "Verify/Windows ARM64 C++ rootfs"],
        "dependsOrder": "sequence", "problemMatcher": []
    },
    {
        "label": "Test/Windows ARM64 C++/Release",
        "detail": "Run both-linkage C++ runtime, native unwind, exception, and cache tests on Release.",
        "type": "process", "command": "${workspaceFolder}/.venv/Scripts/python.exe",
        "args": ["-m", "unittest", "-v", "test_windows_arm64_cpp", "test_windows_arm64_cpp_exceptions"],
        "options": {"cwd": "${workspaceFolder}/Qiling/tests", "env": {
            "ARM64EMU_WORKSPACE": "${workspaceFolder}",
            "PYTHONPATH": "${workspaceFolder}/Unicorn/bindings/python",
            "LIBUNICORN_PATH": "${workspaceFolder}/build/Release",
            "QL_WINDOWS_ARM64_SAMPLE": "${workspaceFolder}/build/guests/arm64_windows/hello.exe",
            "QL_WINDOWS_ARM64_ROOTFS": "${workspaceFolder}/Qiling/examples/rootfs/arm64_windows",
            "QL_WINDOWS_ARM64_MD_SAMPLE": "${workspaceFolder}/build/guests/arm64_windows_md/hello.exe",
            "QL_WINDOWS_ARM64_MD_ROOTFS": "${workspaceFolder}/Qiling/examples/rootfs/arm64_windows_md",
            "QL_WINDOWS_ARM64_MD_UCRT": "${workspaceFolder}/build/windows11-arm64-23h2-ucrt/ucrtbase.dll",
            "QL_WINDOWS_ARM64_CPP_SAMPLES": "${workspaceFolder}/build/guests/arm64_windows_cpp/samples.json",
            "QL_WINDOWS_ARM64_CPP_ROOTFS": "${workspaceFolder}/Qiling/examples/rootfs/arm64_windows_cpp"
        }},
        "dependsOn": ["Build/All/Release", "Build/Windows ARM64 C++ samples", "Verify/Windows ARM64 C++ rootfs"],
        "dependsOrder": "sequence", "problemMatcher": []
    },
    {
        "label": "Test/Windows ARM64 C++/Debug",
        "detail": "Run the same C++ acceptance matrix on the Debug backend.",
        "type": "process", "command": "${workspaceFolder}/.venv/Scripts/python.exe",
        "args": ["-m", "unittest", "-v", "test_windows_arm64_cpp", "test_windows_arm64_cpp_exceptions"],
        "options": {"cwd": "${workspaceFolder}/Qiling/tests", "env": {
            "ARM64EMU_WORKSPACE": "${workspaceFolder}",
            "PYTHONPATH": "${workspaceFolder}/Unicorn/bindings/python",
            "LIBUNICORN_PATH": "${workspaceFolder}/build/Debug",
            "QL_WINDOWS_ARM64_SAMPLE": "${workspaceFolder}/build/guests/arm64_windows/hello.exe",
            "QL_WINDOWS_ARM64_ROOTFS": "${workspaceFolder}/Qiling/examples/rootfs/arm64_windows",
            "QL_WINDOWS_ARM64_MD_SAMPLE": "${workspaceFolder}/build/guests/arm64_windows_md/hello.exe",
            "QL_WINDOWS_ARM64_MD_ROOTFS": "${workspaceFolder}/Qiling/examples/rootfs/arm64_windows_md",
            "QL_WINDOWS_ARM64_MD_UCRT": "${workspaceFolder}/build/windows11-arm64-23h2-ucrt/ucrtbase.dll",
            "QL_WINDOWS_ARM64_CPP_SAMPLES": "${workspaceFolder}/build/guests/arm64_windows_cpp/samples.json",
            "QL_WINDOWS_ARM64_CPP_ROOTFS": "${workspaceFolder}/Qiling/examples/rootfs/arm64_windows_cpp"
        }},
        "dependsOn": ["Build/All/Debug", "Build/Windows ARM64 C++ samples", "Verify/Windows ARM64 C++ rootfs"],
        "dependsOrder": "sequence", "problemMatcher": []
    }
]
```

Append these two input objects; do not replace the existing sample/System32/registry inputs:

```json
[
    {
        "id": "windowsArm64CppLinkage", "type": "pickString",
        "description": "C++ runtime linkage", "default": "MT", "options": ["MT", "MD"]
    },
    {
        "id": "windowsArm64CppWorkload", "type": "pickString",
        "description": "C++ workload", "default": "hello/CppHelloWorld",
        "options": [
            {"label": "Hello World", "value": "hello/CppHelloWorld"},
            {"label": "Types and object lifetime", "value": "types/TestCppTypes"},
            {"label": "Exceptions and RAII (/Od)", "value": "exceptions-od/TestCppEx"},
            {"label": "Exceptions and RAII (/O2)", "value": "exceptions-o2/TestCppEx"}
        ]
    }
]
```

The CLI still uses its actual A72 default; Task6's real backend query and all acceptance's explicit model selection verify the same CPU. If a future CLI model option is introduced, using it must not silently change the current task/acceptance match. Do not add a new runner merely for model selection.

- [x] **Step 3: Run workflow GREEN and document available commands accurately**

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try {
        & $python -m unittest -v test_windows_arm64_cpp.CppWorkflowTests
        if ($LASTEXITCODE -ne 0) { throw 'C++ task graph or ordinary run failed.' }
} finally { Pop-Location }
```

Add the seven labels and their meanings to the existing README task table. Add this section without changing the C sections' validated claims:

```markdown
## Windows ARM64 C++

The C++ workflows build the same sources with `/MT` and `/MD`, using
`/EHsc /GR /arch:armv8.0`. Choose Hello World, type/lifetime checks, or
exception/RAII checks in `/Od` or `/O2` form. Both linkage choices are available
with the Release and Debug host backends; those backends do not select debug
CRT linkage.

Run `Build/Windows ARM64 C++ samples`, then `Setup/Windows ARM64 C++ rootfs`.
Use `Run/Windows ARM64 C++/Release` or `Run/Windows ARM64 C++/Debug` and select
the linkage and workload. The matching `Test/Windows ARM64 C++/*` tasks include
both linkages, native context probes, and per-build cold/warm checks.

C++ outputs are isolated below `build/guests/arm64_windows_cpp/MT` and `MD`.
The private fixture is `Qiling/examples/rootfs/arm64_windows_cpp`; setup records
each sample's dependencies and their union. `/MT` does not force-load DLLs
needed only by `/MD`. Existing C and default native/Linux workflows are unchanged.

The C++ profile opts into required native runtime modules and the bounded
ARM64 exception path. It does not enable general ARM64EC guests, software SEH,
unhandled-exception parity, GUI applications, or an entire Windows system.
```

Link the new profile and existing setup/build scripts once they exist. Explain `-SampleSet Cpp`, optional `-SampleManifest`, source overrides, and source-independent `-VerifyOnly`; refer to the existing pinned Windows 11 UCRT instructions rather than duplicate a second pin. Do not claim both-backend verification has completed until Task10 actually passes. Add no setup/history narrative to the parity matrix in this task.

- [x] **Step 4: Check diagnostics and commit workflow changes**

```powershell
git -C (Join-Path $workspace 'Qiling') diff --check
git -C (Join-Path $workspace 'Qiling') add -- tests/test_windows_arm64_cpp.py
git -C (Join-Path $workspace 'Qiling') commit --only -m 'test(windows): keep C++ workflow identities and policies aligned' -- tests/test_windows_arm64_cpp.py
git -C $workspace diff --check
git -C $workspace add -- .vscode/tasks.json README.md
git -C $workspace commit --only -m 'feat: expose ARM64 C++ MT and MD workflows' -- .vscode/tasks.json README.md
```

Check editor diagnostics in the task JSON and scripts. No duplicate labels, missing dependencies, or changed default groups are allowed. When running an editor task, use its task runner and verify the final child task's exit, not merely a successful prerequisite.

### Task 10: Verify Both Backends, Preserve Regressions, and Record Bounded Support

**Files:** Update [docs/windows-x64-arm64-support-matrix.md](../../windows-x64-arm64-support-matrix.md), parent Qiling gitlink, and completion documentation. Any runtime correction goes back through its owning task and focused gate; this is not an unrelated cleanup pass.

**Interfaces:** The complete C++ selection is `test_windows_arm64_cpp` plus `test_windows_arm64_cpp_exceptions`. Per backend it must produce exactly24 exclusive result records: every `CPP_IDS` identity in `uncached`, `cold`, and `warm` modes. The existing C dynamic/static selections and original x64 28-case selection remain required. Both backends use exactly the same guest builds and fixture bytes; only the local Unicorn DLL path changes.

### Approved Compatibility Correction

The final x64 regression gate exposed that the new ARM64-only prototype hooks
changed previously missing APIs into hard failures on x64. The user explicitly
chose to restore original x64 behavior, superseding earlier amendment wording
that required unconditional non-ARM64 rejection for these six new names:
EncodePointer, DecodePointer, InterlockedPushEntrySList, InterlockedFlushSList,
NtContinue and ZwContinue. Keep their prototypes invisible to ordinary
non-ARM64 lookup and the early continuation branch, but preserve explicit CALL
overrides. The existing missing-API policy still warns/continues when debug_stop
is false and raises QlErrorSyscallNotFound when true. ARM64 strict validation,
eligible native observers, continuation aliases and preexisting hooks remain
unchanged. Add per-name, both-mode and override regressions before fixing the
dispatcher, then rerun original x64 and both-backend C++/C gates on final code.

- [x] **Step 1: Run final same-code suites and capture complete output**

Use the execution-start `$baselinePath` and shared input variables. The existing x64 runner at `build/x64-parity/run_suite.py` is private tooling whose selection must remain unchanged; do not reimplement the suite or count unhandled-exception output as success independently of its own assertions. Preserve prior summaries before it writes new ones. Create a fresh result-run directory, not one previously populated by a partial run:

```powershell
$resultsRoot = Join-Path $workspace ('build/windows-arm64-cpp-acceptance/' + [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffffffZ'))
if (Test-Path -LiteralPath $resultsRoot) { throw 'Result directory already exists.' }
New-Item -ItemType Directory -Path $resultsRoot | Out-Null
$originalBackend = $env:LIBUNICORN_PATH
$originalResults = $env:QL_WINDOWS_ARM64_CPP_RESULTS
$testedQiling = git -C (Join-Path $workspace 'Qiling') rev-parse HEAD
try {
    foreach ($configuration in @('Release', 'Debug')) {
        $directory = Join-Path $resultsRoot $configuration
        New-Item -ItemType Directory -Path $directory | Out-Null
        $env:LIBUNICORN_PATH = Join-Path $workspace "build/$configuration"
        $env:QL_WINDOWS_ARM64_CPP_RESULTS = Join-Path $directory 'cases'
        & (Join-Path $workspace '.vscode/setup.ps1') -Configuration $configuration -VerifyOnly *> (Join-Path $directory 'runtime-verify.log')
        if ($LASTEXITCODE -ne 0) { throw "Runtime verification failed: $configuration" }
        & $python -c "import os; from pathlib import Path; import qiling, unicorn; from unicorn.unicorn_py3.unicorn import uclib; root=Path(os.environ['ARM64EMU_WORKSPACE']).resolve(); assert Path(qiling.__file__).resolve().is_relative_to(root/'Qiling'); assert Path(unicorn.__file__).resolve().is_relative_to(root/'Unicorn'); assert Path(uclib._name).resolve().samefile(Path(os.environ['LIBUNICORN_PATH'])/'unicorn.dll'); print(qiling.__file__); print(unicorn.__file__); print(uclib._name)" *> (Join-Path $directory 'imports.log')
        if ($LASTEXITCODE -ne 0) { throw 'Unexpected source or backend selection.' }
        & (Join-Path $workspace '.vscode/setup-windows-arm64-md.ps1') -SampleSet Cpp -VerifyOnly *> (Join-Path $directory 'cpp-fixture.log')
        if ($LASTEXITCODE -ne 0) { throw 'C++ fixture verification failed.' }
        Push-Location (Join-Path $workspace 'Qiling/tests')
        try {
            & $python -m unittest -v test_windows_arm64_cpp test_windows_arm64_cpp_exceptions *> (Join-Path $directory 'cpp-suite.log')
            if ($LASTEXITCODE -ne 0) { throw "C++ acceptance failed: $configuration" }
            & $python -m unittest -v test_windows_arm64_dynamic_crt *> (Join-Path $directory 'c-md-suite.log')
            if ($LASTEXITCODE -ne 0) { throw "C /MD regression failed: $configuration" }
            & $python -m unittest -v test_windows_arm64 test_pe.QLWinSingleTestHelperTests test_pe.PETest.test_pe_win_arm64_hello_static test_pe.PETest.test_pe_win_arm64_hello_static_cached *> (Join-Path $directory 'c-mt-suite.log')
            if ($LASTEXITCODE -ne 0) { throw "C /MT regression failed: $configuration" }
        } finally { Pop-Location }
        & $python (Join-Path $workspace 'build/x64-parity/run_suite.py') --configuration $configuration --timeout 90 *> (Join-Path $directory 'x64-suite.log')
        if ($LASTEXITCODE -ne 0) { throw "x64 regression failed: $configuration" }
        Copy-Item -LiteralPath (Join-Path $workspace "build/x64-parity/$configuration/summary.json") -Destination (Join-Path $directory 'x64-summary.json')
        Get-Content -LiteralPath (Join-Path $directory 'cpp-suite.log') -Tail 5
        Get-Content -LiteralPath (Join-Path $directory 'c-md-suite.log') -Tail 5
        Get-Content -LiteralPath (Join-Path $directory 'c-mt-suite.log') -Tail 5
    }
} finally {
    $env:LIBUNICORN_PATH = $originalBackend
    $env:QL_WINDOWS_ARM64_CPP_RESULTS = $originalResults
}
if ((git -C (Join-Path $workspace 'Qiling') rev-parse HEAD) -ne $testedQiling) { throw 'Runtime source revision changed during final gates.' }
```

Run these one-shot commands synchronously and wait for completion. Do not infer the full task's success from a preceding runtime/setup log. Record actual test totals and every exit status; no required test may skip for missing fixtures, missing imports, or unfinished code. If a command fails, inspect its log and fix only the owning defect via focused tests before rerunning the necessary final selection on the final code.

- [x] **Step 2: Check all48 records and the unchanged fixture hashes**

Validate each backend's record set and x64 outcomes with structured JSON, and compare the pre-implementation file hashes. These are verification artifacts, not data to rewrite until green:

```powershell
$expectedIdentities = @(foreach ($linkage in @('MT', 'MD')) {
    foreach ($workload in @('hello', 'types', 'exceptions-od', 'exceptions-o2')) { "$linkage/$workload" }
})
$expectedKeys = @(foreach ($identity in $expectedIdentities) {
    foreach ($mode in @('uncached', 'cold', 'warm')) { "$identity|$mode" }
})
$allRecords = @()
foreach ($configuration in @('Release', 'Debug')) {
    $directory = Join-Path $resultsRoot $configuration
    $records = @(Get-ChildItem -LiteralPath (Join-Path $directory 'cases') -Filter '*.json' -File -Recurse | ForEach-Object {
        Get-Content -LiteralPath $_.FullName -Raw | ConvertFrom-Json -AsHashtable
    })
    $keys = @($records | ForEach-Object { "$($_.id)|$($_.mode)" })
    if ($records.Count -ne 24 -or (($keys | Sort-Object) -join ',') -cne (($expectedKeys | Sort-Object) -join ',')) {
        throw "Incomplete or duplicate C++ matrix records: $configuration"
    }
    foreach ($record in $records) {
        if ($record.cpu_model -ne 2 -or (@($record.main_returns) -join ',') -ne '0' -or
            (@($record.termination) -join ',') -ne '0' -or @($record.python_crt_calls).Count -ne 0) {
            throw "Invalid native success evidence: $($record.id)/$($record.mode)"
        }
        if ([IO.Path]::GetFullPath($record.backend) -ine [IO.Path]::GetFullPath((Join-Path $workspace "build/$configuration"))) {
            throw 'Case record backend mismatch.'
        }
        if (@($record.native_body).Count -lt 3) { throw 'Native implementation-body evidence missing.' }
        if ($record.id -match '/exceptions-') {
            foreach ($role in @('throw', 'handler', 'dispatch', 'unwind')) {
                if (@($record.exception_bodies[$role]).Count -eq 0) { throw "Missing native exception role: $role" }
            }
        }
    }
    $x64 = Get-Content -LiteralPath (Join-Path $directory 'x64-summary.json') -Raw | ConvertFrom-Json -AsHashtable
    if (@($x64.tests).Count -ne 28 -or $x64.counts.passed -ne 26 -or $x64.counts.skipped -ne 2 -or
        @($x64.tests | Where-Object { $_.status -notin @('passed', 'skipped') }).Count) {
        throw "Unexpected x64 outcomes: $configuration"
    }
    $skips = @($x64.tests | Where-Object status -eq 'skipped' | ForEach-Object test | Sort-Object)
    if (($skips -join ',') -cne 'test_struct.StructTestWindows.test_wchar,test_struct.StructTestWindows.test_wchar_array') {
        throw 'The x64 skip identities changed.'
    }
    $allRecords += $records
}
if ($allRecords.Count -ne 48) { throw 'The required48 workload executions were not all recorded.' }
$baseline = Get-Content -LiteralPath $baselinePath -Raw | ConvertFrom-Json -AsHashtable
$mismatches = @($baseline.files | Where-Object {
    (Get-FileHash -LiteralPath (Join-Path $workspace $_.path) -Algorithm SHA256).Hash -ine $_.sha256
})
if ($mismatches.Count) { throw "Existing C/x64 fixture or sample hashes changed: $($mismatches.Count)" }
$summary = [ordered]@{
    qiling = $testedQiling
    unicorn = (git -C (Join-Path $workspace 'Unicorn') rev-parse HEAD)
    requiredCppExecutions = $allRecords.Count
    unchangedFixtureFiles = @($baseline.files).Count
    configurations = @('Release', 'Debug')
    resultsRoot = $resultsRoot
    baselinePath = $baselinePath
}
$summary | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $resultsRoot 'summary.json') -Encoding utf8
```

The case runner already asserts exact events, initializer records, native output, and cache operations before writing each record. The final structured check prevents missing identities from being hidden by unittest's aggregate test count. Record actual C suite totals from logs; starting50/115 counts are not substitutes for checking each case's pass/fail/skip status. Preserve both the individual records and the original full logs.

Verify both existing C fixtures again with their original modes, and verify the C++ union with `-SampleSet Cpp -VerifyOnly`. Check `git diff --check`, diagnostics for touched files, parent/Qiling/Unicorn/rootfs status, and the actual five-field cache/state-isolation implementations. The tested source revision must match the final reviewed code; if a later runtime fix is required, rerun its focused check and the affected mandatory gates before claiming support.

```powershell
& (Join-Path $workspace '.vscode/setup-windows-arm64-md.ps1') -VerifyOnly
if ($LASTEXITCODE -ne 0) { throw 'Existing C /MD fixture verification failed.' }
& $python (Join-Path $workspace 'Qiling/examples/scripts/dllscollector.py') --arch arm64 --rootfs $env:QL_WINDOWS_ARM64_ROOTFS --sample $env:QL_WINDOWS_ARM64_SAMPLE --verify-only
if ($LASTEXITCODE -ne 0) { throw 'Existing C /MT fixture verification failed.' }
& (Join-Path $workspace '.vscode/setup-windows-arm64-md.ps1') -SampleSet Cpp -VerifyOnly
if ($LASTEXITCODE -ne 0) { throw 'Final C++ fixture verification failed.' }
git -C (Join-Path $workspace 'Qiling') diff --check
if ($LASTEXITCODE -ne 0) { throw 'Qiling whitespace check failed.' }
git -C $workspace diff --check
if ($LASTEXITCODE -ne 0) { throw 'Parent whitespace check failed.' }
git -C (Join-Path $workspace 'Unicorn') status --short
git -C (Join-Path $workspace 'Qiling/examples/rootfs') status --short
```

- [x] **Step 3: Update the current-only parity assessment from the completed gates**

Use the measured Qiling/Unicorn revisions and actual result counts. Preserve the x64/ARM64 status columns and existing x64 tolerated-startup qualification; do not turn a native-first ARM64 exception pass into general SEH or kernel coverage. Use this bounded wording for the relevant runtime/type and exception rows:

```markdown
Native ARM64 C++ output, allocation, RTTI/cross-casts, virtual dispatch, and
object lifetime are verified with both `/MT` and `/MD` on Cortex-A72. Standard
`/EHsc` typed/nested catches, cross-function unwinding, rethrow identity, and
exact RAII/constructor-failure cleanup pass in `/Od` and `/O2` builds. Every
required build identity passes uncached and cold/warm-cache execution on both
local backends, with native runtime/exception evidence and observed normal exit.

This is bounded C++ workload coverage, not exhaustive STL, software SEH,
unhandled-exception parity, full ARM64 unwind-format conformance, or arbitrary
Windows application compatibility. Native AA64 default-view support does not
enable ARM64EC guests or x64 transitions.
```

Use **Implemented** only for the stated core runtime/type workload row. The broad dynamic CRT and exception-unwinding/SEH rows remain **Partial**, with the standard C++ cases explicitly verified and other exception classes unverified/out of scope. Do not leave ARM64 exception support labeled wholly **Missing** if the actual native gate passed, and do not label it universally implemented. List MT and MD evidence separately. Keep acquisition history, setup commands, and provenance details out of the assessment.

README may now state the actual verified backend matrix and link the recorded limits. Do not change already correct configured-task descriptions just for wording churn. Update only statements whose evidence status changed.

- [x] **Step 4: Commit integration and completion documentation separately**

```powershell
git -C $workspace diff --check
git -C $workspace add -- Qiling docs/windows-x64-arm64-support-matrix.md
git -C $workspace commit --only -m 'feat: integrate verified ARM64 C++ MT and MD support' -- Qiling docs/windows-x64-arm64-support-matrix.md
git -C $workspace add -- docs/superpowers/plans/2026-09-11-windows-arm64-cpp.md docs/superpowers/specs/2026-09-11-windows-arm64-cpp-design.md
git -C $workspace commit --only -m 'docs: record completed ARM64 C++ plan and verification' -- docs/superpowers/plans/2026-09-11-windows-arm64-cpp.md docs/superpowers/specs/2026-09-11-windows-arm64-cpp-design.md
```

Check every exit code. If README needed a factual verification update, include only that intentional change in the integration commit. Mark only actually completed plan steps, retain explicit scope limits and any honest validation chronology deviations, and record independent review outcomes. The controller owns final checkbox/spec edits after the task reviewer has approved the work; an implementer must not delete or revert pending planning documents to make a commit clean.

Run the execution skill's broad whole-change review after all task gates pass, with complete parent and Qiling diff ranges from the execution baselines and exact validation artifacts. Resolve findings under that skill's bounded review process. Commit the final approval record separately if it changes completion documentation. Remove only this plan's temporary ignored execution scratch after approval; retain source, fixtures, committed docs, baselines, and acceptance logs. No push or branch change without the user's requested finishing choice.

## Coverage and Handoff

| Approved specification requirement | Task and discriminating gate |
| --- | --- |
| Both linkages, eight identities, `/EHsc /GR /arch:armv8.0`, `/Od` plus `/O2`, unchanged C defaults | Task1 real compiler/import/manifest tests and C sentinels; Task9 selectors. |
| Single shared builder/collector/Windows implementation, no second runner | Tasks1-5 compose current abstractions; no new PE runner or Python C++ engine. |
| Exact union plus per-identity DLL requirements, no MD preload for MT, private fixtures and verify-only | Tasks2-3 union/source-independent tests, protected roots, current build hashes, actual imported closure. |
| Windows11/A72, recorded compatible DLL pins/signatures, no MAX/instruction patch | Tasks3-4 setup/policy, Tasks5-7 actual native gates, Task10 identity/fixture evidence. |
| Native library/type/lifetime behavior in EXE or DLL as appropriate | Task5 map/library or validated DLL instruction attribution, RTTI visits, exact core events and output. |
| Default-off, actual-owner native exception permission and preserved overrides | Task4 synthetic native-return/default/owner tests plus real-image cache-policy isolation. |
| Actual ARM64 context restoration, scalar/SIMD saved state, no x64 context assumption | Task6 SDK layout and real native packed/full-xdata frame probes; Task7 real compiler-generated frames. |
| Typed/mismatched/nested exceptions, cross-frame unwinding, rethrow identity, RAII and incomplete-construction cleanup | Task7 exact43-event/payload/failure assertions with both optimizations and linkages. |
| Strict initializers, native startup/teardown, no Python substitution, normal main return and observed exit | Shared runner in Task5, extended native role evidence in Task7, repeated for every cache mode. |
| 48 complete workload executions across linkages/cache/backends; five-field cache/private buffers/no warm rewrite | Tasks8/10 per-identity pairs, fresh overlays, exact cache counts/fingerprints, exclusive24 records per backend. |
| Preserve C dynamic/static and x64 original outcomes without new skips or mutated fixtures | Task10 complete same-code suite/log gates and execution-start hash snapshot. |
| Current-only bounded parity, usage docs, explicit planning/completion commits | Tasks9-10 and the writing-phase documentation commit. |

## Completion Record

The user selected Subagent-Driven Development and explicitly authorized scoped
edits and commits in the existing master checkout. All 46 implementation steps
are complete. Each task and each required fix round received independent
review. The final task review accepted the assessment and integration after
the report explicitly qualified expected negative-test diagnostic noise.

- Tested Qiling: `9ab80b57f8932efefb4ae05132940762ae440c4e`.
- Unicorn: `7c5db94191defc1e04a4f66f4eb1220903cba837`, unchanged.
- Nested rootfs: `f71f45fe1a39d58d8b8cae717f55cebeb37f63c7`, unchanged.
- Parent integration: `50c0e07d8fd8268b5a5329fcd754b6505e55009e`; the completion documentation is committed separately.
- Final retained evidence: [acceptance summary](../../../build/windows-arm64-cpp-acceptance/20260911T2302026275470Z/summary.json), with full per-suite logs and 48 exclusive workload records alongside it.

| Final Selection | Release | Debug |
| --- | --- | --- |
| Complete C++ modules | 77 passed | 77 passed |
| Native C /MD | 50 passed | 50 passed |
| Static Windows ARM64 selection | 115 passed | 115 passed |
| Original x64 selection | 26 passed, 2 existing wchar skips | 26 passed, 2 existing wchar skips |

All eight build identities passed uncached, cold-cache and warm-cache on both
backends. Structured verification confirmed native runtime and exception body
evidence, exact events, main return and observed ExitProcess zero, no Python
CRT hook execution, per-identity dependency/cache contracts and all 3283
protected C/x64 file hashes unchanged. Fixture verify-only checks passed.

The accepted Task1 test-first chronology deviation remains documented in its
execution record: the old-builder discriminator was verified retrospectively,
and the user approved that one-time deviation. Required subsequent behavioral
gates were not replaced by retrospective claims. The direct Task8 matrix
driver was rejected as acceptance evidence; the official subprocess-isolated
unittest matrix completed successfully and is the authoritative cache gate.

Reviewed amendments above cover target-scoped native validation, exact memset
thunk admission, native pointer/SList services, the existing ARM64 assembler
mode correction, private dispatcher evidence and the specific NtContinue
handoff. The final user-approved x64 compatibility correction supersedes the
earlier non-ARM64 hard-reject wording for only the six new prototype names;
the existing x64 missing-API policy and ARM64 strictness are preserved.

Raw successful logs retain expected strict-negative warnings/tracebacks and
the established x64 DLL-initialization bailout qualification; they are not
pristine output or evidence of broader compatibility. General STL, threading,
software SEH, unhandled-exception parity, kernel execution, ARM64EC transitions
and exhaustive ARM64 unwind-format support remain outside the verified scope.

### Final Review Approval

Independent whole-change review on 2026-09-12 approved the complete parent
range `68c6b6b..ef66f3c` and Qiling range `45e1246f..9ab80b57`. It found no
Critical or Important issues and no additional Minor issues beyond the
documented reporting items. The reviewer confirmed that the net change
matches the amended native-first scope, preserves x64 fallback behavior and
does not overstate the verified compatibility boundary.

No final runtime fix wave was required; the reviewed runtime is exactly the
revision tested by the final Release and Debug gates. The integration commit
is `50c0e07`, and the separate completion record is `ef66f3c`. This approval
record is committed independently. Acceptance summaries, case records and
full final suite logs are retained under the linked results directory; only
this plan's ignored execution scratch is eligible for cleanup. No push or
branch change has been performed.