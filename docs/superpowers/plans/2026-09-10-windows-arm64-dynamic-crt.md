# Windows ARM64 Dynamic CRT Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Run the existing C Hello World with the real Windows 11 dynamic CRT on Cortex-A72, without regressing static ARM64 or x64 execution.

**Architecture:** Extend the shared version-aware PE validator and add an opt-in Windows profile policy for native CRT modules. Keep Windows API emulation at the OS boundary, validate actual CRT initialization completion, and stage a separate dynamic fixture through the existing collector. Native formatting and real process exit are acceptance requirements, not conclusions inferred from output alone.

**Tech Stack:** Python 3.13, unittest, pefile, Capstone, Qiling, Unicorn 2.1.4 source bindings, MSVC ARM64 cross tools, Windows 11 ARM64 DLLs, PowerShell 7, VS Code tasks.

## Global Constraints

- Do not switch to ARM64_MAX or use a Windows 10 UCRT to make the workload pass.
- Compile the same source with `/MD` and `/arch:armv8.0`, with normal compiler and linker CRT startup.
- Do not use `/ENTRY`, `/NODEFAULTLIB`, or an alternate guest entry point to bypass initialization.
- Preserve existing `/MT` outputs, fixture contents, task defaults, and strict ARM64 failure diagnostics.
- Execute CRT computation natively; continue to emulate Windows OS services through the existing shared Win32 abstraction.
- Existing `QL_WINDOWS_ARM64_SAMPLE` and `QL_WINDOWS_ARM64_ROOTFS` retain their static meaning.
- Native AA64 default views remain distinct from ARM64EC execution and alternate image transformation.
- Reuse the current five-field PE-cache contract and per-load private buffers.
- Do not blacklist UCRT or VC runtime entry points to make the sample run.
- No diagnostic guard bypass, runtime monkeypatch, altered DLL instruction, manufactured exit status, or emulator timeout is allowed to satisfy acceptance.
- Existing 28-case selection retains 26 passes, two existing wchar skips, and zero errors, failures, or timeouts on each backend.
- Keep the parity report current-state and assessment-only, with separate x64 and ARM64 status columns and no setup or historical narrative.

---

## Scope and Execution State

The [approved design](../specs/2026-09-10-windows-arm64-dynamic-crt-design.md) defines one workload. Build, fixture, loader, dispatch, and OS-service tasks are sequential dependencies of that workload, not independent new products. Do not split off or expand C++, exception unwinding, general scheduling, or x64 initialization cleanup.

The verified pre-implementation Qiling revision is `0dc7e9bce5847aaf6c417346d8566aff989ce066`; Unicorn is `7c5db94191defc1e04a4f66f4eb1220903cba837`. The existing x64 selection passes 26 cases with two wchar skips on each backend; the existing Windows ARM64 selection passes 115 tests. New tests change the latter count: report actual counts, not a hardcoded expectation of 115.

The selected UCRT is **Windows 11 23H2**, file version `10.0.22621.7582`, machine `0xaa64`, size `2041904`, SHA-256 `5e693cedd61141542b3ba319cf24d91d2915ee27ed6b1a0b8e11b5d289359cf9`. It is retained at `build/windows11-arm64-23h2-ucrt/ucrtbase.dll`; its Microsoft signature and exact Windows 11 hash provenance were checked. A diagnostic prefix reached `RestoreLastError` on A72, but DllMain and a complete `/MD` program have not passed. Additional native-path blockers are a real risk, not assumed solved by this plan.

Select the execution workspace using the applicable execution/worktree skill when execution starts. Do not create a branch or worktree while writing the plan. Parent, Qiling, Unicorn, and nested rootfs are separate repositories. Never clean or revert pending user/planning files to make a task commit clean. Use explicit path-limited commits, keep fixtures private/Git-ignored, and do not push.

At execution start, create a plan-owned recovery ledger before edits. Record the parent and submodule bases, the pending-file list, task progress, review outcomes, and any discovered blocker. The previous x64 plan is complete; never redispatch its tasks. At the end, commit this plan's completed checkboxes and any specification amendments separately from runtime/gitlink/report commits.

## File Responsibilities

| File | Responsibility |
| --- | --- |
| [Qiling/qiling/loader/pe.py](../../../Qiling/qiling/loader/pe.py) | CHPE header decoding, validated native-image registration, and strict opted-in CRT initialization completion. |
| [Qiling/qiling/os/windows/windows.py](../../../Qiling/qiling/os/windows/windows.py) | Profile parsing and resolved-image native-dispatch policy; defaults and explicit API overrides remain intact. |
| [Qiling/qiling/os/windows/fncc.py](../../../Qiling/qiling/os/windows/fncc.py) | Expose existing API prototype metadata for native entry/return observers without calling Python CRT replacements. |
| [Qiling/qiling/os/windows/dlls/kernel32/errhandlingapi.py](../../../Qiling/qiling/os/windows/dlls/kernel32/errhandlingapi.py) | Shared RestoreLastError behavior. |
| [Qiling/qiling/os/windows/thread.py](../../../Qiling/qiling/os/windows/thread.py) | Explicit zero initialization of the ARM64 TEB LastError field, including reused heap memory. |
| [Qiling/qiling/os/windows/dlls/kernel32/processthreadsapi.py](../../../Qiling/qiling/os/windows/dlls/kernel32/processthreadsapi.py), [Qiling/qiling/os/windows/const.py](../../../Qiling/qiling/os/windows/const.py) | Bounded A72 LSE/RCpc feature-reporting correction using Windows SDK identifiers. |
| [Qiling/examples/scripts/dllscollector.py](../../../Qiling/examples/scripts/dllscollector.py) | Existing dependency closure and verify-only contracts; additive source overrides if needed by staging. |
| [Qiling/tests/test_windows_arm64.py](../../../Qiling/tests/test_windows_arm64.py) | Existing helpers and static/native-view failure regressions. Update v2 fixture builders and replace the real-DLL-failure assumption. |
| [Qiling/tests/test_pe.py](../../../Qiling/tests/test_pe.py) | Add optional source arguments to the existing private cache-fixture staging helper; retain static defaults. |
| `Qiling/tests/test_windows_arm64_dynamic_crt.py` (new) | Focused metadata, native policy, initialization, and dynamic end-to-end tests. Reuse existing helpers; do not duplicate the full static suite. |
| [.vscode/build-windows-arm64.ps1](../../../.vscode/build-windows-arm64.ps1) | Add RuntimeLibrary=MT/MD without changing the default output or flags. |
| `Qiling/examples/profiles/windows_arm64_md.ql` (new) | Shared native-CRT opt-in profile used by both normal runs and acceptance tests. |
| `.vscode/setup-windows-arm64-md.ps1` (new) | Pin verification and isolated source staging; delegates closure/collection to the existing Python collector. No emulator implementation. |
| [.vscode/tasks.json](../../../.vscode/tasks.json), [README.md](../../../README.md) | Add dynamic workflows and usage documentation without changing static/default chains. |
| [docs/windows-x64-arm64-support-matrix.md](../../windows-x64-arm64-support-matrix.md) | Evidence-gated current capability and status update, no setup narrative. |

The new dynamic test module is justified by its cohesive feature scope and the size of the existing ARM64 module. No new backend, generic plugin framework, test framework, or stand-alone PE runner is required.

## Shared Execution Inputs

All commands below run from the execution workspace unless a task explicitly changes directory. Set absolute paths; shared terminals and subagents may otherwise inherit a different cwd. Save and restore process environment/cwd around test invocations.

```powershell
$workspace = (Get-Location).Path
$python = Join-Path $workspace '.venv/Scripts/python.exe'
$env:ARM64EMU_WORKSPACE = $workspace
$env:PYTHONPATH = Join-Path $workspace 'Unicorn/bindings/python'
$env:LIBUNICORN_PATH = Join-Path $workspace 'build/Release'
$env:QL_WINDOWS_ARM64_SAMPLE = Join-Path $workspace 'build/guests/arm64_windows/hello.exe'
$env:QL_WINDOWS_ARM64_ROOTFS = Join-Path $workspace 'Qiling/examples/rootfs/arm64_windows'
$env:QL_WINDOWS_ARM64_MD_SAMPLE = Join-Path $workspace 'build/guests/arm64_windows_md/hello.exe'
$env:QL_WINDOWS_ARM64_MD_ROOTFS = Join-Path $workspace 'Qiling/examples/rootfs/arm64_windows_md'
$env:QL_WINDOWS_ARM64_MD_UCRT = Join-Path $workspace 'build/windows11-arm64-23h2-ucrt/ucrtbase.dll'
Remove-Item Env:QL_FAST_TEST -ErrorAction SilentlyContinue
```

Verify actual local imports and the selected DLL before executable tests:

```powershell
& $python -c "import os; from pathlib import Path; import qiling, unicorn; from unicorn.unicorn_py3.unicorn import uclib; root=Path(os.environ['ARM64EMU_WORKSPACE']).resolve(); assert Path(qiling.__file__).resolve().is_relative_to(root/'Qiling'); assert Path(unicorn.__file__).resolve().is_relative_to(root/'Unicorn'); assert Path(uclib._name).resolve().samefile(Path(os.environ['LIBUNICORN_PATH'])/'unicorn.dll'); print('Local runtime verified')"
if ($LASTEXITCODE -ne 0) { throw 'Unexpected interpreter imports or Unicorn DLL.' }
```

Use synchronous one-shot commands, immediate focused validation after the first test edit, RED before implementation, and the same focused GREEN check after each implementation edit. Run Release/Debug sequentially because caches are shared within a fixture. No sleep/poll loops, no broad suites after each small change.

### Task 1: Decode CHPE Versions 1 and 2 With Correct Bounds

**Files:** Modify [Qiling/qiling/loader/pe.py](../../../Qiling/qiling/loader/pe.py) and [Qiling/tests/test_windows_arm64.py](../../../Qiling/tests/test_windows_arm64.py); create `Qiling/tests/test_windows_arm64_dynamic_crt.py` for focused tests.

**Interfaces:** Consume `read_arm64_chpe_metadata(image, pointer, path) -> Tuple[int, ...]` and `validate_pe_architecture(image, expected_arch, path) -> None`. Keep those signatures and existing common-field positions. Return 20 fields for v1 and 23 for v2, after validation. Collector consumers read the actual version at index zero.

The [LLVM COFF metadata layout](https://github.com/llvm/llvm-project/blob/main/llvm/include/llvm/Object/COFF.h) identifies the shared 20-DWORD prefix and the three fields added in v2: AuxiliaryDelayloadIAT, AuxiliaryDelayloadIATCopy, HybridImageInfoBitfield. The current local `<20I` constant named V2 is only that prefix. Do not perpetuate the size error or remove v2 tests to accept v1.

- [x] **Step 1: Add deterministic header and boundary tests**

Create the dynamic test module with these imports and tests. Use synthetic metadata only for parser unit tests; real acceptance never changes a DLL header.

```python
import os
from pathlib import Path
import struct
from types import SimpleNamespace
import unittest

import pefile
from qiling.const import QL_ARCH
from qiling.exception import QlErrorArch
from qiling.loader import pe as pe_loader


class ChpeVersionTests(unittest.TestCase):
    @staticmethod
    def make_image(version, *, header_length=None, bad_tail=False):
        fields = [0] * (23 if version == 2 else 20)
        fields[0] = version
        fields[1:4] = [0x3100, 1, 0x3120]
        fields[10] = 0x1000
        fields[12] = 1
        if version == 2:
            fields[20:23] = [0x3200, 0x3280, 0]
            if bad_tail:
                fields[20] = 0x6000
        header = struct.pack(f'<{len(fields)}I', *fields)
        if header_length is not None:
            header = header[:header_length]
        payloads = {
            0x3000: header,
            0x3100: struct.pack('<II', 0x1000, 8),
            0x3120: struct.pack('<III', 0x1000, 0x1008, 0x1000),
        }
        image = SimpleNamespace(
            OPTIONAL_HEADER=SimpleNamespace(ImageBase=0x180000000, SizeOfImage=0x5000),
            sections=[
                SimpleNamespace(VirtualAddress=0x1000, Misc_VirtualSize=0x1000,
                                SizeOfRawData=0x1000, Characteristics=0x60000020),
                SimpleNamespace(VirtualAddress=0x3000, Misc_VirtualSize=0x2000,
                                SizeOfRawData=0x2000, Characteristics=0x40000040),
            ],
            get_data=lambda rva, size: payloads.get(rva, b'')[:size],
        )
        return image, image.OPTIONAL_HEADER.ImageBase + 0x3000

    def test_supported_versions_decode_their_complete_headers(self):
        for version, field_count in ((1, 20), (2, 23)):
            with self.subTest(version=version):
                image, pointer = self.make_image(version)
                result = pe_loader.read_arm64_chpe_metadata(image, pointer, 'synthetic.dll')
                self.assertEqual((result[0], len(result)), (version, field_count))
                self.assertEqual(result[1:4], (0x3100, 1, 0x3120))

    def test_truncated_headers_are_rejected(self):
        for version, size in ((1, 3), (1, 79), (2, 80), (2, 91)):
            with self.subTest(version=version, size=size):
                image, pointer = self.make_image(version, header_length=size)
                with self.assertRaises(QlErrorArch):
                    pe_loader.read_arm64_chpe_metadata(image, pointer, 'truncated.dll')

    def test_unknown_version_and_out_of_bounds_v2_tail_are_rejected(self):
        for image, pointer in (self.make_image(99), self.make_image(2, bad_tail=True)):
            with self.assertRaises(QlErrorArch):
                pe_loader.read_arm64_chpe_metadata(image, pointer, 'invalid.dll')

    def test_pinned_windows11_ucrt_has_valid_native_version1_metadata(self):
        candidate = Path(os.environ['QL_WINDOWS_ARM64_MD_UCRT'])
        image = pefile.PE(str(candidate))
        try:
            pe_loader.validate_pe_architecture(image, QL_ARCH.ARM64, str(candidate))
            pointer = image.DIRECTORY_ENTRY_LOAD_CONFIG.struct.CHPEMetadataPointer
            fields = pe_loader.read_arm64_chpe_metadata(image, pointer, str(candidate))
            self.assertEqual((fields[0], len(fields)), (1, 20))
        finally:
            image.close()
```

- [x] **Step 2: Run the focused parser tests and record RED**

Execution note: the implementer's first run failed on missing test environment, not the intended parser behavior. The intended BASE failures were subsequently established retrospectively (4 failures, 2 errors); this is not pre-implementation RED. Required current focused and neighboring checks passed before independent review.

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try { & $python -m unittest -v test_windows_arm64_dynamic_crt.ChpeVersionTests }
finally { Pop-Location }
```

Expected: v1 is rejected; v2 lacks the three tail fields and fails to reject an 80-byte header. Missing candidate files or test-double attributes are not the intended RED result; fix only that test setup before proceeding.

- [x] **Step 3: Make header decoding explicitly version-aware**

Define these format constants in the loader and retain existing common validators:

```python
ARM64EC_METADATA_V1_FORMAT = '<20I'
ARM64EC_METADATA_V2_FORMAT = '<23I'
ARM64EC_METADATA_FORMATS = {
    1: ARM64EC_METADATA_V1_FORMAT,
    2: ARM64EC_METADATA_V2_FORMAT,
}
```

In `read_arm64_chpe_metadata`, replace the entire fixed-format block from `metadata_size = pystruct.calcsize(ARM64EC_METADATA_V2_FORMAT)` through the version rejection, after the pointer's own RVA bounds check and before `code_map_rva = fields[1]`. Do not leave an unconditional 92-byte header check ahead of version selection:

```python
_require_mapped_rva(image, metadata_rva, 4, path, 'CHPE version')
version_bytes = image.get_data(metadata_rva, 4)
if len(version_bytes) != 4:
    raise QlErrorArch(f'{path}: truncated ARM64 CHPE version at {chpe_metadata_pointer:#x}')
version = pystruct.unpack('<I', version_bytes)[0]
metadata_format = ARM64EC_METADATA_FORMATS.get(version)
if metadata_format is None:
    raise QlErrorArch(f'{path}: unsupported ARM64 CHPE metadata version {version}')
metadata_size = pystruct.calcsize(metadata_format)
if metadata_rva + metadata_size > image_size:
    raise QlErrorArch(f'{path}: truncated ARM64 CHPE header at {chpe_metadata_pointer:#x}')
_require_mapped_rva(image, metadata_rva, metadata_size, path, 'CHPE header')
metadata = image.get_data(metadata_rva, metadata_size)
if len(metadata) != metadata_size:
    raise QlErrorArch(f'{path}: truncated ARM64 CHPE header at {chpe_metadata_pointer:#x}')
fields = pystruct.unpack(metadata_format, metadata)
```

After the existing `rva_fields` dictionary, add v2's pointer fields. The bitfield is not an RVA and must not be validated as one. Common code-map/range/entry checks remain in place.

```python
if version == 2:
    rva_fields.update({
        'AuxiliaryDelayloadIAT': fields[20],
        'AuxiliaryDelayloadIATCopy': fields[21],
    })
```

For nonzero v2 tail RVAs, also call `_require_mapped_rva(image, field_value, 1, path, field_name)` after the image-size check. Do not add alternate-view transformations. Keep false/unknown machine and existing malformed common-field rejections intact.

Update the existing test helper `pack_arm64ec_metadata_v2`: change its format to `<23I`; append keys/ordered names `AuxiliaryDelayloadIAT`, `AuxiliaryDelayloadIATCopy`, and `HybridImageInfoBitfield`, all defaulting to zero. Change any test that used v1 as an unsupported future version to use `Version=99`. Do not remove its rejection assertion. Add the following three entries to both the helper dictionary and its ordered tuple, using the existing style:

```python
{
    'AuxiliaryDelayloadIAT': 0,
    'AuxiliaryDelayloadIATCopy': 0,
    'HybridImageInfoBitfield': 0,
}
```

```python
'AuxiliaryDelayloadIAT',
'AuxiliaryDelayloadIATCopy',
'HybridImageInfoBitfield',
```

- [x] **Step 4: Immediately run GREEN and the existing native-view tests**

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try {
    & $python -m unittest -v test_windows_arm64_dynamic_crt.ChpeVersionTests
    if ($LASTEXITCODE -ne 0) { throw 'Version-aware metadata tests failed.' }
    & $python -m unittest -v test_windows_arm64.WindowsArm64FixtureTests test_windows_arm64.WindowsArm64MetadataTests test_windows_arm64.WindowsCollectorTests
    if ($LASTEXITCODE -ne 0) { throw 'Existing native-view or collector regressions failed.' }
} finally { Pop-Location }
```

Check real version-2 static dependencies as part of these regressions. Add a targeted negative case for a newly exposed invalid field rather than weakening validation to fit a fixture. Do not claim UCRT initialization now succeeds: this task covers valid loading metadata only.

- [x] **Step 5: Review and commit the metadata slice in Qiling**

```powershell
git -C (Join-Path $workspace 'Qiling') diff --check
git -C (Join-Path $workspace 'Qiling') add -- qiling/loader/pe.py tests/test_windows_arm64.py tests/test_windows_arm64_dynamic_crt.py
git -C (Join-Path $workspace 'Qiling') commit --only -m 'feat(windows): validate ARM64 CHPE metadata versions one and two' -- qiling/loader/pe.py tests/test_windows_arm64.py tests/test_windows_arm64_dynamic_crt.py
```

Inspect the exact diff and check each command's exit status before proceeding. The parent gitlink is recorded only after the full accepted implementation.

### Task 2: Build an Isolated Native C /MD Sample

**Files:** Modify [.vscode/build-windows-arm64.ps1](../../../.vscode/build-windows-arm64.ps1); extend `Qiling/tests/test_windows_arm64_dynamic_crt.py`. The [Hello World source](../../../Qiling/examples/src/windows/hello.c) remains unchanged.

**Interfaces:** Add `-RuntimeLibrary MT|MD`, default `MT`, to the existing script. `MT` keeps `build/guests/arm64_windows`; `MD` uses `build/guests/arm64_windows_md`. Each has its own `hello.exe`, map, object/PDB files, and `build.json`. The dynamic compile uses `/MD /arch:armv8.0`; the static default retains its current flags and output paths. The build manifest records `runtimeLibrary` as well as the actual compiler arguments.

- [x] **Step 1: Add isolated build tests**

Add `shutil`, `subprocess`, and `tempfile` imports to the dynamic test module. The tests copy only the build script and C source into a temporary workspace with spaces in its path, and compile there. Neither test modifies the active fixture or static sample.

```python
class DynamicBuildTests(unittest.TestCase):
    def run_build(self, root, runtime=None):
        workspace = Path(os.environ['ARM64EMU_WORKSPACE'])
        script = root / '.vscode' / 'build-windows-arm64.ps1'
        source = root / 'Qiling' / 'examples' / 'src' / 'windows' / 'hello.c'
        script.parent.mkdir(parents=True, exist_ok=True)
        source.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(workspace / '.vscode' / script.name, script)
        shutil.copy2(workspace / 'Qiling/examples/src/windows/hello.c', source)
        command = ['pwsh', '-NoProfile', '-File', str(script)]
        if runtime is not None:
            command.extend(['-RuntimeLibrary', runtime])
        result = subprocess.run(command, cwd=root, capture_output=True, text=True, timeout=120)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_md_build_keeps_existing_static_output(self):
        with tempfile.TemporaryDirectory(prefix='Arm64 MD build ') as temporary:
            root = Path(temporary)
            static = root / 'build/guests/arm64_windows/hello.exe'
            static.parent.mkdir(parents=True)
            static.write_bytes(b'preserve-static-output')
            self.run_build(root, 'MD')
            self.assertEqual(static.read_bytes(), b'preserve-static-output')
            output = root / 'build/guests/arm64_windows_md'
            manifest = json.loads((output / 'build.json').read_text(encoding='utf-8-sig'))
            arguments = manifest['compiler']['arguments']
            self.assertEqual(manifest['runtimeLibrary'], 'MD')
            self.assertIn('/MD', arguments)
            self.assertIn('/arch:armv8.0', arguments)
            self.assertNotIn('/MT', arguments)
            self.assertFalse(any(value.upper().startswith(('/ENTRY', '/NODEFAULTLIB')) for value in arguments))
            image = pefile.PE(str(output / 'hello.exe'))
            try:
                self.assertEqual(image.FILE_HEADER.Machine, 0xAA64)
                imports = {entry.dll.decode().casefold() for entry in image.DIRECTORY_ENTRY_IMPORT}
                self.assertTrue(any(name.startswith('api-ms-win-crt-') or name == 'ucrtbase.dll' for name in imports))
                self.assertIn('vcruntime140.dll', imports)
            finally:
                image.close()
            self.assertTrue((output / 'hello.map').is_file())

    def test_default_build_remains_mt(self):
        with tempfile.TemporaryDirectory(prefix='Arm64 MT control ') as temporary:
            root = Path(temporary)
            self.run_build(root)
            output = root / 'build/guests/arm64_windows'
            manifest = json.loads((output / 'build.json').read_text(encoding='utf-8-sig'))
            self.assertEqual(manifest['runtimeLibrary'], 'MT')
            self.assertIn('/MT', manifest['compiler']['arguments'])
            self.assertNotIn('/MD', manifest['compiler']['arguments'])
            self.assertTrue((output / 'hello.exe').is_file())
            self.assertFalse((root / 'build/guests/arm64_windows_md').exists())
```

Add `json` to the same module's imports. Existing dynamic CRT import checks must inspect the generated file rather than assuming that the C header calls a particular export. If the installed compiler emits a legitimately different VC-runtime import closure, record it and use that closure; do not remove dynamic-linkage verification.

- [x] **Step 2: Run the build tests and observe RED in the temporary workspace**

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try { & $python -m unittest -v test_windows_arm64_dynamic_crt.DynamicBuildTests }
finally { Pop-Location }
```

Expected: the current script lacks a supported MD mode and does not produce the dynamic output/manifest. Do not run an unsupported new flag against the active workspace before implementing it.

- [x] **Step 3: Parameterize the existing build script**

Add the parameter and compute the library/output selections before toolchain discovery:

```powershell
param(
    [string]$VisualStudioRoot,
    [string]$WindowsSdkVersion,
    [ValidateSet('MT', 'MD')]
    [string]$RuntimeLibrary = 'MT'
)
```

```powershell
$crtLibraryName = @{ MT = 'libcmt.lib'; MD = 'msvcrt.lib' }[$RuntimeLibrary]
$outputLeaf = if ($RuntimeLibrary -eq 'MD') { 'arm64_windows_md' } else { 'arm64_windows' }
```

Use `$crtLibraryName` in the existing toolset candidate check and final `Assert-File`, replacing only the fixed `libcmt.lib` selection. Include the selected library name in the corresponding error messages. Use `$outputLeaf` for `$outputDirectory`; retain all file basenames and other build behavior. Replace only the fixed `/MT` argument with `"/$RuntimeLibrary"` and insert the conditional architecture argument before `/link`:

```powershell
$outputDirectory = Join-Path $workspaceRoot "build/guests/$outputLeaf"
```

```powershell
'/nologo', '/TC', '/W4', "/$RuntimeLibrary", '/Od', '/Ob0', '/GL-', '/Zi'
if ($RuntimeLibrary -eq 'MD') { '/arch:armv8.0' }
```

The last snippet replaces the opening lines inside the existing `$compilerArguments = @(...)` array; preserve the include/output/linker arguments below it. Record `runtimeLibrary = $RuntimeLibrary` in the root of `$manifest`, and make the existing build-failure message name the selected linkage. Preserve the PATH try/finally and highest-compatible-toolset selection.

- [x] **Step 4: Run GREEN, then build the active MD output once**

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try {
    & $python -m unittest -v test_windows_arm64_dynamic_crt.DynamicBuildTests
    if ($LASTEXITCODE -ne 0) { throw 'Runtime-library build tests failed.' }
} finally { Pop-Location }
$staticSampleHash = (Get-FileHash -LiteralPath $env:QL_WINDOWS_ARM64_SAMPLE -Algorithm SHA256).Hash
& (Join-Path $workspace '.vscode/build-windows-arm64.ps1') -RuntimeLibrary MD
if ($LASTEXITCODE -ne 0) { throw 'Building the dynamic sample failed.' }
if ((Get-FileHash -LiteralPath $env:QL_WINDOWS_ARM64_SAMPLE -Algorithm SHA256).Hash -ne $staticSampleHash) { throw 'MD build changed the static sample.' }
```

Expected: isolated MT/MD tests pass, the real dynamic sample and manifest exist, and the existing static sample hash is unchanged.

- [x] **Step 5: Review and commit the build slice in its owning repositories**

```powershell
git -C (Join-Path $workspace 'Qiling') add -- tests/test_windows_arm64_dynamic_crt.py
git -C (Join-Path $workspace 'Qiling') commit --only -m 'test(windows): cover isolated ARM64 CRT linkage builds' -- tests/test_windows_arm64_dynamic_crt.py
git -C $workspace add -- .vscode/build-windows-arm64.ps1
git -C $workspace commit --only -m 'feat: build ARM64 dynamic CRT sample separately' -- .vscode/build-windows-arm64.ps1
```

Run diff/whitespace checks and check each exit code before committing. Do not include generated outputs, the parent gitlink, or unrelated planning files.

### Task 3: Add Opt-In Native CRT Dispatch and Real Return Observers

**Files:** Modify [Windows dispatch](../../../Qiling/qiling/os/windows/windows.py), [PE loading](../../../Qiling/qiling/loader/pe.py), and [winsdkapi metadata](../../../Qiling/qiling/os/windows/fncc.py). Extend `Qiling/tests/test_windows_arm64_dynamic_crt.py`; create `Qiling/examples/profiles/windows_arm64_md.ql`.

**Interfaces:** The profile section `[WINDOWS]` gains `native_crt_modules`, a comma-separated allowlist, empty by default, and `native_crt_init_timeout`, a positive microsecond timeout defaulting to `30000000`. Only ARM64 and the four named CRT DLLs below are accepted. `QlOsWindows.is_native_crt_module(name) -> bool` checks configuration; `Process.register_native_crt_image(dll, base, name) -> None` validates and registers native executable ranges; `Process.is_native_crt_address(address) -> bool` checks the actual containing image and registered ranges. `QlOsWindows.native_api_observer_scope()` is a context manager that discards unfinished return observations created within that scope. Registration and observer records are per instance and never serialized. Explicit user CALL replacements win over native dispatch. Non-native API behavior remains unchanged.

- [x] **Step 1: Add a shared synthetic ARM64 test helper and dispatch tests**

Add the imports below and the helper to the dynamic test module. It reuses the existing Qiling initialization path while suppressing unrelated preload files, not the dispatcher under test.

```python
from unittest import mock
from qiling import Qiling
from qiling.const import QL_INTERCEPT, QL_OS, QL_VERBOSE
from qiling.loader.loader import Image
from qiling.os.windows import fncc
from qiling.os.windows.windows import QlOsWindows
import qiling.os.windows.dlls as winapi


def make_test_ql(testcase, *, native=False, rootfs=None, libcache=False):
    if rootfs is None:
        temporary = tempfile.TemporaryDirectory()
        testcase.addCleanup(temporary.cleanup)
        rootfs = temporary.name
    profile = {'WINDOWS': {'native_crt_modules': 'ucrtbase.dll'}} if native else None
    with mock.patch.object(pe_loader.Process, 'load_dll', return_value=0):
        return Qiling(code=bytes.fromhex('1f2003d5'), rootfs=str(rootfs),
                      archtype=QL_ARCH.ARM64, ostype=QL_OS.WINDOWS,
                      profile=profile, verbose=QL_VERBOSE.OFF, libcache=libcache)


class NativeCrtPolicyTests(unittest.TestCase):
    def stage_function(self, ql, owner='ucrtbase.dll', imported_as='kernel32', machine=0xAA64):
        base = 0x62000000
        ql.mem.map(base, 0x3000)
        entry, returned = base + 0x1000, base + 0x1100
        ql.mem.write(entry, bytes.fromhex('00040011c0035fd6'))
        ql.mem.write(returned, bytes.fromhex('1f2003d5'))
        image = SimpleNamespace(
            FILE_HEADER=SimpleNamespace(Machine=machine),
            OPTIONAL_HEADER=SimpleNamespace(
                Magic=0x20B, ImageBase=base, SizeOfImage=0x3000,
                AddressOfEntryPoint=0x1000,
                DATA_DIRECTORY=[SimpleNamespace(VirtualAddress=0, Size=0) for index in range(16)],
            ),
            sections=[SimpleNamespace(VirtualAddress=0x1000, Misc_VirtualSize=0x1000,
                                      SizeOfRawData=0x1000, Characteristics=0x60000020)],
        )
        ql.loader.images.append(Image(base, base + 0x3000, owner))
        ql.loader.register_native_crt_image(image, base, owner)
        ql.loader.import_symbols[entry] = {'name': b'SetErrorMode', 'ordinal': 1, 'dll': imported_as}
        ql.arch.regs.x0 = 7
        ql.arch.regs.x30 = returned
        return entry, returned

    def test_opted_in_resolved_crt_owner_runs_native_code(self):
        ql = make_test_ql(self, native=True)
        entry, returned = self.stage_function(ql)
        with mock.patch.object(winapi, 'hook_SetErrorMode', side_effect=AssertionError('Python CRT substitute called')):
            ql.emu_start(entry, returned + 4)
        self.assertEqual(ql.arch.regs.w0, 8)
        self.assertFalse(ql.loader.is_native_crt_address(entry - 1))

    def test_default_policy_and_os_owner_still_use_python_hooks(self):
        for enabled, owner, label in ((False, 'ucrtbase.dll', 'ucrtbase'),
                                       (True, 'kernel32.dll', 'ucrtbase')):
            with self.subTest(enabled=enabled, owner=owner):
                ql = make_test_ql(self, native=enabled)
                entry, returned = self.stage_function(ql, owner, label)
                ql.emu_start(entry, returned + 4)
                self.assertEqual(ql.arch.regs.w0, 0)

    def test_explicit_call_override_wins(self):
        ql = make_test_ql(self, native=True)
        entry, returned = self.stage_function(ql)
        @fncc.winsdkapi(cc=fncc.STDCALL, params={})
        def replacement(ql, address, params):
            return 91
        ql.os.set_api('SetErrorMode', replacement)
        ql.emu_start(entry, returned + 4)
        self.assertEqual(ql.arch.regs.w0, 91)

    def test_api_observers_surround_real_native_execution(self):
        ql = make_test_ql(self, native=True)
        entry, returned = self.stage_function(ql)
        events = []
        def entered(ql, address, params):
            events.append(('enter', params['uMode']))
            params['uMode'] = 9
        def exited(ql, address, params, result):
            events.append(('exit', result))
        ql.os.set_api('SetErrorMode', entered, QL_INTERCEPT.ENTER)
        ql.os.set_api('SetErrorMode', exited, QL_INTERCEPT.EXIT)
        with ql.os.native_api_observer_scope():
            ql.emu_start(entry, returned + 4)
        self.assertEqual(events, [('enter', 7), ('exit', 10)])
        self.assertEqual(ql.arch.regs.w0, 10)

    def test_unfinished_native_exit_observer_is_discarded(self):
        ql = make_test_ql(self, native=True)
        entry, returned = self.stage_function(ql)
        events = []
        ql.os.set_api('SetErrorMode', lambda ql, address, params, result: events.append(result), QL_INTERCEPT.EXIT)
        stopper = ql.hook_address(lambda ql: ql.emu_stop(), entry + 4)
        with ql.os.native_api_observer_scope():
            ql.emu_start(entry, returned + 4)
        self.assertEqual(events, [])
        self.assertEqual(ql.os._native_return_frames, {})
        self.assertEqual(ql.os._native_return_hooks, {})
        ql.hook_del(stopper)
        ql.emu_start(returned, returned + 4)
        self.assertEqual(events, [])

    def test_wrong_machine_never_registers_native_eligibility(self):
        ql = make_test_ql(self, native=True)
        with self.assertRaises(QlErrorArch):
            self.stage_function(ql, machine=0x8664)
        self.assertFalse(ql.loader.is_native_crt_address(0x62001000))

    def test_cached_image_does_not_inherit_native_policy(self):
        from qiling.loader.pe import QlPeCache
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            system32 = root / 'Windows/System32'
            system32.mkdir(parents=True)
            source = Path(os.environ['QL_WINDOWS_ARM64_MD_UCRT'])
            target = system32 / 'ucrtbase.dll'
            shutil.copy2(source, target)
            for enabled in (True, False, True):
                ql = make_test_ql(self, native=enabled, rootfs=root, libcache=QlPeCache())
                with mock.patch.object(ql.loader, 'init_imports'), mock.patch.object(ql.loader, 'call_dll_entrypoint'):
                    ql.loader.load_dll('ucrtbase.dll')
                address = ql.loader.import_address_table['ucrtbase.dll'][b'__stdio_common_vfprintf']
                self.assertEqual(ql.loader.is_native_crt_address(address), enabled)
                cached = ql.loader.libcache.restore(str(target))
                self.assertIsNotNone(cached)
                self.assertEqual(len(cached), 5)
```

The guest stub is `ADD W0,W0,#1; RET`, so Python `SetErrorMode` (which returns zero) cannot satisfy the native result. The misleading import label verifies actual owner selection. The cached-policy unit test suppresses dependency execution only to isolate cache registration; Task 8's real acceptance does not do that. Add these focused methods to `NativeCrtPolicyTests`, importing `QlErrorSyscallNotFound` and `QlErrorNotImplemented`:

```python
def test_policy_rejects_non_crt_and_path_entries(self):
    for value in ('kernel32.dll', '../ucrtbase.dll'):
        with self.subTest(value=value), self.assertRaises(ValueError):
            QlOsWindows.parse_native_crt_modules(value)

def test_unknown_os_api_stays_strict(self):
    ql = make_test_ql(self, native=True)
    entry, returned = self.stage_function(ql, owner='kernel32.dll')
    ql.loader.import_symbols[entry]['name'] = b'UnimplementedWindowsService'
    with self.assertRaises(QlErrorSyscallNotFound):
        ql.emu_start(entry, returned + 4)

def test_native_ordinal_needs_no_python_prototype_without_observers(self):
    ql = make_test_ql(self, native=True)
    entry, returned = self.stage_function(ql)
    ql.loader.import_symbols[entry]['name'] = None
    ql.emu_start(entry, returned + 4)
    self.assertEqual(ql.arch.regs.w0, 8)
    ql.os.set_api(1, lambda ql, address, params: None, QL_INTERCEPT.ENTER)
    with self.assertRaisesRegex(QlErrorSyscallError, 'prototype'):
        ql.emu_start(entry, returned + 4)

def test_exit_override_applies_after_the_native_return(self):
    ql = make_test_ql(self, native=True)
    entry, returned = self.stage_function(ql)
    observed = []
    def exited(ql, address, params, result):
        observed.append(result)
        return 99
    ql.os.set_api('SetErrorMode', exited, QL_INTERCEPT.EXIT)
    with ql.os.native_api_observer_scope():
        ql.emu_start(entry, returned + 4)
    self.assertEqual(observed, [8])
    self.assertEqual(ql.arch.regs.w0, 99)

def test_enter_stop_never_schedules_an_exit(self):
    ql = make_test_ql(self, native=True)
    entry, returned = self.stage_function(ql)
    ql.os.set_api('SetErrorMode', lambda ql, address, params: ql.emu_stop(), QL_INTERCEPT.ENTER)
    ql.os.set_api('SetErrorMode', lambda ql, address, params, result: self.fail('premature EXIT'), QL_INTERCEPT.EXIT)
    with ql.os.native_api_observer_scope():
        ql.emu_start(entry, returned + 4)
    self.assertEqual(ql.os._native_return_frames, {})
```

The unknown-prototype error is wrapped with the same `QlErrorSyscallError` DLL/API context as other intercepted-call errors, with the original `QlErrorNotImplemented` as its cause. Import both exception classes in this task rather than waiting for Task 4.

- [x] **Step 2: Run focused RED**

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try { & $python -m unittest -v test_windows_arm64_dynamic_crt.NativeCrtPolicyTests }
finally { Pop-Location }
```

Expected: no native policy/registration exists, so the new method or native-execution assertion fails. Do not make the test pass by removing the original API hook or import-symbol entry.

- [x] **Step 3: Implement configuration, validated image ranges, and dispatch precedence**

Add this parser/static allowlist to `QlOsWindows`, set `self.native_crt_modules` before `self.load()`, and reject a nonempty policy on non-ARM64 guests with `QlErrorArch`. Parse and validate the positive initialization timeout alongside it. Use `ConfigParser.get(..., fallback=...)`; no default profile change is needed.

```python
self.native_crt_modules = self.parse_native_crt_modules(
    self.profile.get('WINDOWS', 'native_crt_modules', fallback=''))
self.native_crt_init_timeout = self.profile.getint(
    'WINDOWS', 'native_crt_init_timeout', fallback=30_000_000)
if self.native_crt_modules and self.ql.arch.type != QL_ARCH.ARM64:
    raise QlErrorArch('native CRT module execution requires an ARM64 guest')
if self.native_crt_init_timeout <= 0:
    raise ValueError('native_crt_init_timeout must be positive')
self.native_crt_initializations = []
self._native_return_frames = {}
self._native_return_hooks = {}
```

```python
@staticmethod
def parse_native_crt_modules(value: str) -> FrozenSet[str]:
    allowed = {'ucrtbase.dll', 'vcruntime140.dll',
               'vcruntime140_1.dll', 'vcruntime140_threads.dll'}
    names = frozenset(part.strip().casefold() for part in value.split(',') if part.strip())
    if not names <= allowed:
        raise ValueError('native_crt_modules contains an unsupported module name')
    return names

def is_native_crt_module(self, name: str) -> bool:
    return self.ql.arch.type == QL_ARCH.ARM64 and ntpath.basename(name).casefold() in self.native_crt_modules
```

Initialize `self.native_crt_images = {}` alongside the other process-local loader maps in `QlLoaderPE.run`. Add these methods to `Process`:

```python
def register_native_crt_image(self, dll, image_base: int, dll_name: str) -> None:
    if not self.ql.os.is_native_crt_module(dll_name):
        return
    validate_pe_architecture(dll, self.ql.arch.type, dll_name)
    config = getattr(dll, 'DIRECTORY_ENTRY_LOAD_CONFIG', None)
    pointer = getattr(config.struct, 'CHPEMetadataPointer', 0) if config else 0
    ranges = []
    if pointer:
        fields = read_arm64_chpe_metadata(dll, pointer, dll_name)
        data = dll.get_data(fields[1], fields[2] * 8)
        for tagged_rva, length in pystruct.iter_unpack('<II', data):
            if (tagged_rva & 3) in (0, 1):
                rva = tagged_rva & ~3
                _require_executable_rva(dll, rva, length, dll_name, 'native CRT code')
                ranges.append((image_base + rva, image_base + rva + length))
    else:
        for section in dll.sections:
            if section.Characteristics & IMAGE_SCN_MEM_EXECUTE:
                start = image_base + section.VirtualAddress
                ranges.append((start, start + _section_span(section)))
    if not ranges:
        raise QlErrorArch(f'{dll_name}: no validated native CRT code ranges')
    self.native_crt_images[image_base] = tuple(ranges)

def is_native_crt_address(self, address: int) -> bool:
    image = self.find_containing_image(address)
    if image is None:
        return False
    return any(start <= address < end for start, end in self.native_crt_images.get(image.base, ()))
```

Call registration after adding the validated mapped DLL to `self.images`, before its imports/initialization can execute. This call is shared by cold and warm paths. Initialize `dll_base = None` before the existing try in `load_dll`. Add an except before its existing `finally: dll.close()`:

```python
try:
    self.register_native_crt_image(dll, dll_base, dll_name)
except Exception:
    if dll_base is not None:
        self.native_crt_images.pop(dll_base, None)
    raise
```

The snippet shows the error boundary: integrate its except into the entire existing load try, not only the registration call, so a later import/initialization failure removes eligibility too. Do not serialize this map or use a DLL name in `import_symbols` as proof of ownership.

In `hook_winapi`, preserve the existing exception-wrapping and normal hook execution, but change the decision sequence to:

```python
entry = ql.loader.import_symbols.get(address)
if entry is None:
    return
native = ql.loader.is_native_crt_address(address)
api_name = entry['name'].decode() if entry['name'] is not None else None
if api_name is None and not native:
    api_name = const.Mapper[entry['dll']][entry['ordinal']]
api_key = api_name if api_name is not None else entry['ordinal']
api_func = self.user_defined_api[QL_INTERCEPT.CALL].get(api_key)
if api_func is None and native:
    try:
        self.observe_native_api(address, api_key, getattr(api, f'hook_{api_name}', None))
    except Exception as error:
        raise QlErrorSyscallError(f'{entry["dll"]}!{api_key} at {address:#x}: {error}') from error
    return
if api_name is None:
    api_name = f'#{api_key}'
if api_func is None:
    api_func = getattr(api, f'hook_{api_name}', None)
```

Continue through the existing `if api_func` block below this sequence. Native observer exceptions must receive the same DLL/API/address context as existing hook exceptions. A native ordinal with an explicit integer CALL override uses its printable `#<ordinal>` name; a non-native ordinal still resolves its mapped name before looking up the existing name-based override. Unknown non-native APIs keep their current ARM64 error path. Do not add eligibility to cache serialization.

Create the profile file:

```ini
[WINDOWS]
native_crt_modules = ucrtbase.dll,vcruntime140.dll,vcruntime140_1.dll,vcruntime140_threads.dll
native_crt_init_timeout = 30000000
```

This allowlist does not load optional modules. The collector and actual imports determine which modules exist.

- [x] **Step 4: Implement native API observers without running a Python substitute**

Attach typed metadata to wrappers in the existing `winsdkapi` decorator immediately before returning `wrapper`:

```python
wrapper.ql_api_cc = cc
wrapper.ql_api_params = dict(params)
```

Add `observe_native_api` to `QlOsWindows`. No observer means no argument parsing or return hook. When observers exist, use the known hook's prototype only; never call the hook body. An unprototyped native ordinal/function can still execute normally, but a request for typed API observers on it must raise a clear `QlErrorNotImplemented` rather than inventing a signature. Raw address/code hooks remain available.

```python
def observe_native_api(self, address, api_key, prototype_hook):
    onenter = self.user_defined_api[QL_INTERCEPT.ENTER].get(api_key)
    onexit = self.user_defined_api[QL_INTERCEPT.EXIT].get(api_key)
    if onenter is None and onexit is None:
        return
    if prototype_hook is None or not hasattr(prototype_hook, 'ql_api_params'):
        raise QlErrorNotImplemented(f'native API observers require a prototype: {api_key}')
    prototype = prototype_hook.ql_api_params
    fcall = self.fcall_select(prototype_hook.ql_api_cc)
    raw = dict(zip(prototype, fcall.readParams(prototype.values())))
    previous_fcall = self.fcall
    self.fcall = fcall
    try:
        params = self.resolve_fcall_params(prototype)
    finally:
        self.fcall = previous_fcall
    original = dict(params)
    return_address = fcall.cc.getReturnAddress()
    entry_stack = self.ql.arch.regs.arch_sp
    thread_id = self.thread_manager.cur_thread.id
    next_address = address
    if onenter is not None:
        replacement = onenter(self.ql, address, params)
        if replacement is not None:
            next_address, params = replacement
    if self.ql.emu_state is QL_STATE.STOPPED:
        return
    values = []
    for name, kind in prototype.items():
        value = params[name]
        if value == original[name]:
            value = raw[name]
        elif kind in (STRING, WSTRING) and isinstance(value, str):
            payload = (value + '\0').encode('utf-16le' if kind == WSTRING else 'utf-8')
            value = self.heap.alloc(len(payload))
            if not value:
                raise MemoryError('cannot allocate native API argument')
            self.ql.mem.write(value, payload)
        elif kind == GUID and isinstance(value, str):
            payload = UUID(value).bytes_le
            value = self.heap.alloc(len(payload))
            if not value:
                raise MemoryError('cannot allocate native API GUID argument')
            self.ql.mem.write(value, payload)
        values.append((kind, value))
    fcall.writeParams(values)
    if onexit is not None:
        token = object()
        self._native_return_frames[token] = {
            'return_address': return_address, 'stack': entry_stack, 'thread': thread_id,
            'address': next_address, 'params': params, 'fcall': fcall, 'onexit': onexit,
        }
        if return_address not in self._native_return_hooks:
            self._native_return_hooks[return_address] = self.ql.hook_address(
                self._native_api_returned, return_address)
    if next_address != address and self.ql.emu_state is not QL_STATE.STOPPED:
        self.ql.arch.regs.arch_pc = next_address
```

Add imports `UUID` from `uuid`, `contextmanager` from `contextlib`, `FrozenSet` from `typing`, `STRING, WSTRING, GUID` from `qiling.os.const`, `QL_STATE`, and `QlErrorNotImplemented`/`QlErrorArch`. The typing form preserves the runtime module's existing Python compatibility. Add these return/scope helpers to the same class:

```python
def _prune_native_return_hooks(self):
    active = {frame['return_address'] for frame in self._native_return_frames.values()}
    for address, handle in tuple(self._native_return_hooks.items()):
        if address not in active:
            self.ql.hook_del(handle)
            del self._native_return_hooks[address]

def _native_api_returned(self, ql):
    address = ql.arch.regs.arch_pc
    stack = ql.arch.regs.arch_sp
    thread_id = self.thread_manager.cur_thread.id
    try:
        for token, frame in reversed(tuple(self._native_return_frames.items())):
            if (frame['return_address'], frame['stack'], frame['thread']) != (address, stack, thread_id):
                continue
            del self._native_return_frames[token]
            result = frame['fcall'].cc.getReturnValue()
            replacement = frame['onexit'](ql, frame['address'], frame['params'], result)
            if replacement is not None:
                frame['fcall'].cc.setReturnValue(replacement)
    finally:
        self._prune_native_return_hooks()

@contextmanager
def native_api_observer_scope(self):
    existing = set(self._native_return_frames)
    try:
        yield
    finally:
        for token in tuple(self._native_return_frames):
            if token not in existing:
                del self._native_return_frames[token]
        self._prune_native_return_hooks()
```

Wrap the existing `QlOsWindows.run` emulation try/except in `with self.native_api_observer_scope():`, keeping its error/log/registry behavior unchanged. Task 4 also wraps each DllMain invocation in that context manager. Thus completion, exceptions, timeouts, and premature stops discard unfinished observations without inventing EXIT events, and a nested initializer preserves already pending caller observations. Low-level tests using `emu_start` directly use the explicit scope as shown above; callers intentionally pausing/resuming that primitive may keep a scope around the complete operation.

Allocated replacement pointer arguments are owned by the emulated process heap; do not free them before guest code or observers can use them. Preserve an explicit caller's return-value override without executing or popping a Python hook frame. The separate entry-argument test observes 7 becoming 9 and a native result of 10; the explicit EXIT-override test observes a native result of 8 before replacing it with 99.

Approved execution correction (2026-09-10): an ENTER override may redirect the native PC. Preserve the shared hook contract by storing `next_address` in the return frame and passing that effective address to EXIT. The original draft stored the original address, contrary to its observer-compatibility requirement. The user approved correcting both the snippet and implementation after independent review. Add this regression to `NativeCrtPolicyTests`:

```python
def test_redirected_enter_passes_effective_address_to_exit(self):
    ql = make_test_ql(self, native=True)
    entry, returned = self.stage_function(ql)
    alternate = entry + 0x40
    ql.mem.write(alternate, bytes.fromhex('00080011c0035fd6'))
    observed = []
    ql.os.set_api('SetErrorMode', lambda ql, address, params: (alternate, params), QL_INTERCEPT.ENTER)
    def exited(ql, address, params, result):
        observed.append((address, result))
    ql.os.set_api('SetErrorMode', exited, QL_INTERCEPT.EXIT)
    with ql.os.native_api_observer_scope():
        ql.emu_start(entry, returned + 4)
    self.assertEqual(observed, [(alternate, 9)])
    self.assertEqual(ql.arch.regs.w0, 9)
```

This is not a general exception unwinder or thread tracer. Keep it restricted to the already modeled scalar/pointer prototype machinery. One hook per return address processes matching frames in LIFO order, including same-SP tail-call returns. Add this focused record-order test; its synthetic observations are not application acceptance:

```python
def test_return_observers_match_stack_and_use_lifo_order(self):
    for same_stack in (False, True):
        with self.subTest(same_stack=same_stack):
            ql = make_test_ql(self, native=True)
            entry, returned = self.stage_function(ql)
            stack = ql.arch.regs.sp
            events = []
            with ql.os.native_api_observer_scope():
                ql.arch.regs.sp = stack if same_stack else stack - 16
                ql.os.set_api('SetErrorMode', lambda ql, address, params, result: events.append('outer'), QL_INTERCEPT.EXIT)
                ql.os.observe_native_api(entry, 'SetErrorMode', winapi.hook_SetErrorMode)
                ql.arch.regs.sp = stack
                ql.os.set_api('SetErrorMode', lambda ql, address, params, result: events.append('inner'), QL_INTERCEPT.EXIT)
                ql.os.observe_native_api(entry, 'SetErrorMode', winapi.hook_SetErrorMode)
                ql.emu_start(returned, returned + 4)
            self.assertEqual(events, ['inner', 'outer'] if same_stack else ['inner'])
```

- [x] **Step 5: Run GREEN and default-dispatch regressions immediately**

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try {
    & $python -m unittest -v test_windows_arm64_dynamic_crt.NativeCrtPolicyTests
    if ($LASTEXITCODE -ne 0) { throw 'Native dispatch or observer contract failed.' }
    & $python -m unittest -v test_windows_arm64.WindowsArm64LoaderTests test_windows_arm64.WindowsSelectorTests test_pe.PETest.test_pe_win_x8664_customapi
    if ($LASTEXITCODE -ne 0) { throw 'Default hook or selector regression failed.' }
} finally { Pop-Location }
```

Run the focused policy tests after the first substantive implementation edit as well; if Step 3 needs the observer method to typecheck, add the method in the same edit rather than leaving an unimplemented stub. Default policy, required Windows API errors, named and ordinal overrides, and ownership checks are mandatory gates.

- [x] **Step 6: Review and commit native dispatch**

```powershell
git -C (Join-Path $workspace 'Qiling') diff --check
git -C (Join-Path $workspace 'Qiling') add -- qiling/loader/pe.py qiling/os/windows/windows.py qiling/os/windows/fncc.py tests/test_windows_arm64_dynamic_crt.py examples/profiles/windows_arm64_md.ql
git -C (Join-Path $workspace 'Qiling') commit --only -m 'feat(windows): opt ARM64 CRT modules into native execution' -- qiling/loader/pe.py qiling/os/windows/windows.py qiling/os/windows/fncc.py tests/test_windows_arm64_dynamic_crt.py examples/profiles/windows_arm64_md.ql
```

No other DLL is eligible and no unknown-API permissiveness change is part of this task.

### Task 4: Preserve Last Error and Validate Native CRT Initialization

**Files:** Modify [errhandlingapi.py](../../../Qiling/qiling/os/windows/dlls/kernel32/errhandlingapi.py), [Windows state](../../../Qiling/qiling/os/windows/windows.py), [TEB initialization](../../../Qiling/qiling/os/windows/thread.py), and [DLL initialization](../../../Qiling/qiling/loader/pe.py). Extend the dynamic tests and replace the real-UCRT-failure assumption in [existing tests](../../../Qiling/tests/test_windows_arm64.py).

**Interfaces:** `hook_RestoreLastError(ql, address, params)` consumes `dwErrCode: DWORD` and returns None. In opted-in ARM64 mode, `QlOsWindows.last_error` reads/writes the current thread's `make_teb(64).LastError` field; other modes keep existing storage semantics. `native_crt_initializations` records each applicable opted-in CRT DllMain as `{module, entry, return_address, result, completed}` with an optional `error`. These records are per process, not cache fields. `call_dll_entrypoint` keeps its public signature and full context-restoration contract.

- [x] **Step 1: Add last-error and real native DllMain tests**

Import `errhandlingapi`, `make_teb`, and `QlErrorSyscallError` into the dynamic test module, plus `QLWinSingleTest` from `test_pe` for the externally bounded timeout case. Add:

```python
class NativeCrtInitializationTests(unittest.TestCase):
    def call_initializer(self, ql, code, premature=False):
        base = 0x63000000
        ql.mem.map(base, 0x1000)
        ql.mem.write(base + 0x100, code)
        image = SimpleNamespace(
            OPTIONAL_HEADER=SimpleNamespace(AddressOfEntryPoint=0x100),
            get_section_by_rva=lambda address: SimpleNamespace(),
        )
        if premature:
            ql.hook_address(lambda ql: ql.emu_stop(), base + 0x100)
        ql.arch.regs.x0 = 0x11223344
        ql.arch.regs.q0 = 0x123456789ABCDEF0
        before = {name: ql.arch.regs.read(name) for name in ('pc', 'sp', 'x0', 'x30', 'q0')}
        try:
            ql.loader.call_dll_entrypoint(image, base, 0x1000, 'ucrtbase.dll')
        finally:
            self.assertEqual({name: ql.arch.regs.read(name) for name in before}, before)

    def test_required_crt_must_return_success(self):
        ql = make_test_ql(self, native=True)
        self.call_initializer(ql, bytes.fromhex('20008052c0035fd6'))
        event = ql.os.native_crt_initializations[-1]
        self.assertEqual(event['module'], 'ucrtbase.dll')
        self.assertEqual(event['result'], 1)
        self.assertTrue(event['completed'])

    def test_default_policy_keeps_existing_false_return_behavior(self):
        ql = make_test_ql(self, native=False)
        self.call_initializer(ql, bytes.fromhex('00008052c0035fd6'))
        self.assertEqual(ql.os.native_crt_initializations, [])

    def test_false_fault_and_premature_stop_are_failures(self):
        cases = (
            ('false', '00008052c0035fd6', False),
            ('false-low-word', '2000c0d2c0035fd6', False),
            ('fault', '000020d4', False),
            ('stopped', '20008052c0035fd6', True),
        )
        for label, encoded, premature in cases:
            with self.subTest(label=label):
                ql = make_test_ql(self, native=True)
                ql.os.native_crt_init_timeout = 10_000
                with self.assertRaisesRegex(QlErrorSyscallError, r'ucrtbase\.dll.*DllMain.*0x'):
                    self.call_initializer(ql, bytes.fromhex(encoded), premature)
                self.assertFalse(ql.os.native_crt_initializations[-1]['completed'])

    def test_timeout_cannot_count_as_success(self):
        def timeout_case():
            case = NativeCrtInitializationTests()
            try:
                ql = make_test_ql(case, native=True)
                ql.os.native_crt_init_timeout = 10_000
                with case.assertRaisesRegex(QlErrorSyscallError, r'ucrtbase\.dll.*DllMain.*0x'):
                    case.call_initializer(ql, bytes.fromhex('00000014'))
                case.assertFalse(ql.os.native_crt_initializations[-1]['completed'])
                return True
            finally:
                case.doCleanups()
        self.assertTrue(QLWinSingleTest(timeout_case).run(timeout=5))

    def test_restore_last_error_matches_native_teb_reads_and_writes(self):
        ql = make_test_ql(self, native=True)
        error_address = ql.os.thread_manager.cur_thread.teb_address + make_teb(64).LastError.offset
        result = errhandlingapi.hook_RestoreLastError.__wrapped__(ql, 0, {'dwErrCode': 0x80000005})
        self.assertIsNone(result)
        self.assertEqual(ql.mem.read_ptr(error_address, 4), 0x80000005)
        self.assertEqual(errhandlingapi.hook_GetLastError.__wrapped__(ql, 0, {}), 0x80000005)
        ql.mem.write_ptr(error_address, 123, 4)
        self.assertEqual(ql.os.last_error, 123)
        errhandlingapi.hook_SetLastError.__wrapped__(ql, 0, {'dwErrCode': 0})
        self.assertEqual(ql.mem.read_ptr(error_address, 4), 0)
```

The timeout case executes a real self-branch, bounded by native and external limits. The false-low-word case verifies BOOL is read from W0, not a nonzero upper half of X0. The default-policy control confirms a false-returning synthetic initializer retains existing non-opted-in behavior.

- [x] **Step 2: Run focused RED**

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try { & $python -m unittest -v test_windows_arm64_dynamic_crt.NativeCrtInitializationTests }
finally { Pop-Location }
```

Expected: missing RestoreLastError and completion records, and false-return/stop cases not rejected. The timeout case is externally bounded to five seconds even before production passes its timeout argument. RED may report the child-process timeout; GREEN must instead observe the contextual DllMain error from the 10,000-microsecond native limit. A harness timeout never passes.

- [x] **Step 3: Implement the shared error hook and mode-scoped TEB coherence**

Add the RestoreLastError hook next to SetLastError, reusing its semantics:

```python
@winsdkapi(cc=STDCALL, params={'dwErrCode': DWORD})
def hook_RestoreLastError(ql: Qiling, address: int, params):
    hook_SetLastError.__wrapped__(ql, address, {'dwErrCode': params['dwErrCode'] & 0xFFFFFFFF})
```

Add these members to `QlOsWindows`, importing `make_teb` from `.structs`. Existing assignments to `last_error` continue through the property. Native mode uses the modeled current thread; before its TEB exists, preserve the initialization fallback. No hardcoded guessed TEB offset is needed.

```python
def _native_last_error_address(self):
    if not getattr(self, 'native_crt_modules', ()):
        return None
    manager = getattr(self, 'thread_manager', None)
    if manager is None or not manager.cur_thread.teb_address:
        return None
    return manager.cur_thread.teb_address + make_teb(64).LastError.offset

@property
def last_error(self):
    address = self._native_last_error_address()
    return self.ql.mem.read_ptr(address, 4) if address is not None else self._last_error

@last_error.setter
def last_error(self, value):
    address = self._native_last_error_address()
    self._last_error = value
    if address is not None:
        self.ql.mem.write_ptr(address, value & 0xFFFFFFFF, 4)
```

Retain zero initialization. In the ARM64 branch of `Process.init_teb`, capture `pending_last_error = self.ql.os.last_error` before calling the main thread's `init_teb`, then assign `self.ql.os.last_error = pending_last_error` after the TEB address is installed, only when native policy is enabled. This copies a pre-TEB assignment into the first thread without changing static/x64 storage policy or the struct layout. New threads retain their own zero-initialized TEB error field; do not copy another thread's last error into them.

Approved execution correction (2026-09-10): heap allocation does not guarantee zero-filled reused memory. The user approved adding the owning ARM64 `QlWindowsThread.init_teb` surface to this task and explicitly assigning `teb_obj.LastError = 0` before exposing the new thread TEB. This does not change scheduling or zero unrelated thread fields. The main-thread pending-error replay above still runs after that initialization. Add this focused regression with `QlWindowsThread` imported from `qiling.os.windows.thread`:

```python
def test_new_thread_last_error_is_zero_in_reused_memory(self):
    ql = make_test_ql(self, native=True)
    parent = ql.os.thread_manager.cur_thread
    ql.os.last_error = 123
    allocation = ql.os.heap.alloc(0x2010)
    ql.mem.write(allocation, b'\xA5' * 0x2010)
    ql.os.heap.free(allocation)
    recycled = ql.os.heap.alloc(0x2010)
    self.assertEqual(recycled, allocation)
    address = ql.mem.align_up(recycled, 16)
    error_address = address + make_teb(64).LastError.offset
    self.assertEqual(ql.mem.read_ptr(error_address, 4), 0xA5A5A5A5)
    child = QlWindowsThread(ql)
    child.init_teb(address, ql.arch.regs.sp, ql.arch.regs.sp - 0x1000, parent.peb_address)
    self.assertEqual(ql.mem.read_ptr(error_address, 4), 0)
    try:
        ql.os.thread_manager.cur_thread = child
        self.assertEqual(ql.os.last_error, 0)
    finally:
        ql.os.thread_manager.cur_thread = parent
    self.assertEqual(ql.os.last_error, 123)
```

- [x] **Step 4: Check opted-in CRT completion before restoring caller registers**

In `call_dll_entrypoint`, retain the existing applicability checks, system-DLL policy, arguments, and full CPU-context save. For an opted-in CRT only, append a completion record and run with the configured timeout. Move `fcall.call_native` inside the existing try so a staging failure also restores context. The new decision block is:

```python
strict_crt = self.ql.os.is_native_crt_module(dll_name)
event = None
if strict_crt:
    event = {'module': dll_name, 'entry': entry_point,
             'return_address': exit_point, 'result': None, 'completed': False}
    self.ql.os.native_crt_initializations.append(event)
try:
    with self.ql.os.native_api_observer_scope():
        fcall.call_native(entry_point, args, exit_point)
        if strict_crt:
            self.ql.emu_start(entry_point, exit_point, self.ql.os.native_crt_init_timeout)
            event['result'] = self.ql.arch.regs.w0
            if self.ql.arch.regs.arch_pc != exit_point:
                raise QlErrorSyscallError(f'{dll_name} DllMain did not return at {entry_point:#x}')
            if event['result'] == 0:
                raise QlErrorSyscallError(f'{dll_name} DllMain returned FALSE at {entry_point:#x}')
            event['completed'] = True
        else:
            self.ql.emu_start(entry_point, exit_point)
except Exception as error:
    if event is not None:
        event['error'] = str(error)
    self.ql.arch.uc.context_restore(cpu_context)
    self.ql._state = QL_STATE.STOPPED
    if self.ql.arch.type == QL_ARCH.ARM64:
        raise QlErrorSyscallError(f'{dll_name} DllMain failed at {entry_point:#x}') from error
    if isinstance(error, UcError):
        self.ql.log.error(f'Error encountered while running {dll_name} DllMain, bailing')
        return
    raise
else:
    self.ql.arch.uc.context_restore(cpu_context)
    self.ql.log.info(f'Returned from {dll_name} DllMain')
```

Integrate this block with the existing except/else, not a second nested replacement loader. In the except block, populate `event['error'] = str(ex)` when present, then preserve the current full-context restoration, STOPPED state, ARM64 contextual exception, and x64 bailout behavior. The success branch restores the caller context as before. Completion is checked before restoration; looking at restored X0 would test the caller's value instead of DllMain's return.

Replace the existing real-UCRT-failure test with a deterministic synthetic failure. Its body can reuse current helpers without new rootfs inputs:

```python
with tempfile.TemporaryDirectory() as rootfs:
    ql = self.make_shellcode_ql(rootfs, libcache=False)
    base = 0x64000000
    ql.mem.map(base, 0x1000)
    ql.mem.write(base + 0x100, bytes.fromhex('000020d4'))
    image = SimpleNamespace(OPTIONAL_HEADER=SimpleNamespace(AddressOfEntryPoint=0x100),
                            get_section_by_rva=lambda address: SimpleNamespace())
    with self.assertRaisesRegex(QlErrorSyscallError, r'probe\.dll.*DllMain.*0x'):
        ql.loader.call_dll_entrypoint(image, base, 0x1000, 'probe.dll')
```

The test still verifies required ARM64 failure diagnostics, but no longer requires a particular real DLL to remain broken. Do not remove the existing full-context tests.

- [x] **Step 5: Immediately run GREEN and existing context/state regressions**

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try {
    & $python -m unittest -v test_windows_arm64_dynamic_crt.NativeCrtInitializationTests
    if ($LASTEXITCODE -ne 0) { throw 'CRT initialization or last-error tests failed.' }
    & $python -m unittest -v test_windows_arm64.WindowsPeEntryFrameTests test_windows_arm64.WindowsStateRegressionTests test_windows_arm64.WindowsArm64LoaderTests
    if ($LASTEXITCODE -ne 0) { throw 'Existing failure-policy or context regressions failed.' }
} finally { Pop-Location }
```

Run the last-error tests immediately after their own implementation edit before continuing to the initialization edit; keep both sub-slices under this reviewable contract task. Re-run all tests above before the task commit.

- [x] **Step 6: Review and commit the required-service slice**

```powershell
git -C (Join-Path $workspace 'Qiling') diff --check
git -C (Join-Path $workspace 'Qiling') add -- qiling/loader/pe.py qiling/os/windows/windows.py qiling/os/windows/thread.py qiling/os/windows/dlls/kernel32/errhandlingapi.py tests/test_windows_arm64.py tests/test_windows_arm64_dynamic_crt.py
git -C (Join-Path $workspace 'Qiling') commit --only -m 'feat(windows): validate native CRT initialization and last error' -- qiling/loader/pe.py qiling/os/windows/windows.py qiling/os/windows/thread.py qiling/os/windows/dlls/kernel32/errhandlingapi.py tests/test_windows_arm64.py tests/test_windows_arm64_dynamic_crt.py
```

This task fixes the known service gap, not every possible native CRT dependency. New real-workload failures must enter the bounded diagnostic gate in Task 8 rather than being hidden by return-value stubs.

### Task 5: Resolve ARM64 CRT API Sets Through the Real UCRT

**Files:** Modify [PE import resolution](../../../Qiling/qiling/loader/pe.py), [the collector](../../../Qiling/examples/scripts/dllscollector.py), and `Qiling/tests/test_windows_arm64_dynamic_crt.py`.

**Interfaces:** Add `crt_api_set_host(dll_name: str) -> Optional[str]` in the existing PE module. It returns `ucrtbase.dll` only for `api-ms-win-crt-*` names. Extend the collector's existing `resolve_api_set_dependency(symbols, index, cache, architecture, *, api_set_name='') -> str` with that optional keyword, preserving existing callers. ARM64 direct imports and required forwarders use the same host rule; normal core API-set and x86/x64 behavior remain unchanged. Every requested export must resolve, including required forwarders.

- [x] **Step 1: Add collector and runtime binding tests**

Load the existing collector through the existing test module:

```python
import test_windows_arm64 as windows_arm64_tests
collector = windows_arm64_tests.load_collector_module()
```

Do not import `WindowsCollectorTests` directly into the new module: unittest would discover that imported TestCase class and duplicate its whole selection. Add these tests; the in-memory metadata isolates host selection from filesystem acquisition, while runtime binding still exercises `Process.init_imports` and the required-export resolver.

```python
class UcrtApiSetTests(unittest.TestCase):
    def test_host_rule_is_bounded_to_crt_contracts(self):
        self.assertEqual(pe_loader.crt_api_set_host('API-MS-WIN-CRT-STDIO-L1-1-0.DLL'), 'ucrtbase.dll')
        self.assertIsNone(pe_loader.crt_api_set_host('api-ms-win-core-file-l1-1-0.dll'))
        self.assertIsNone(pe_loader.crt_api_set_host('other-ucrtbase.dll'))

    def test_collector_requires_all_crt_exports_from_ucrt(self):
        names = (*pe_loader.ARM64_NATIVE_VIEW_PRELOADS, 'ucrtbase.dll')
        index = {name: Path(name) for name in names}
        metadata = {Path(name): {'exports': {}} for name in names}
        metadata[Path('ucrtbase.dll')]['exports'] = {'__stdio_common_vfprintf': None, 'exit': None}
        with mock.patch.object(collector, 'inspect_cached', side_effect=lambda path, architecture, cache: metadata[path]):
            result = collector.resolve_api_set_dependency(
                ['__stdio_common_vfprintf', 'exit'], index, {}, 'arm64',
                api_set_name='api-ms-win-crt-stdio-l1-1-0.dll')
            self.assertEqual(result, 'ucrtbase.dll')
            with self.assertRaises(FileNotFoundError):
                collector.resolve_api_set_dependency(
                    ['__stdio_common_vfprintf', 'missing_export'], index, {}, 'arm64',
                    api_set_name='api-ms-win-crt-stdio-l1-1-0.dll')

    def test_direct_crt_import_loads_host_and_binds_actual_export(self):
        ql = make_test_ql(self, native=True)
        slot, target = 0x65000000, 0x65001000
        ql.mem.map(slot, 0x2000)
        symbol = b'__stdio_common_vfprintf'
        imported = SimpleNamespace(name=symbol, ordinal=None, bound=None, address=slot)
        image = SimpleNamespace(
            full_load=lambda: None,
            DIRECTORY_ENTRY_IMPORT=[SimpleNamespace(
                dll=b'api-ms-win-crt-stdio-l1-1-0.dll', imports=[imported])])
        def load_host(name, is_driver=False):
            self.assertEqual(name, 'ucrtbase.dll')
            ql.loader.import_address_table[name] = {symbol: target}
            return target - 0x1000
        with mock.patch.object(pe_loader.Process, 'directory_exists', return_value=True), \
             mock.patch.object(ql.loader, 'load_dll', side_effect=load_host) as load:
            ql.loader.init_imports(image, False)
        load.assert_called_once()
        self.assertEqual(ql.mem.read_ptr(slot), target)
```

Add these missing-export and forwarded-owner cases to the class, importing `QlErrorModuleFunctionNotFound`. Collector missing-symbol tests must not silently try another DLL with a coincidental export name.

```python
def test_missing_crt_export_keeps_original_import_context(self):
    ql = make_test_ql(self, native=True)
    slot = 0x65000000
    ql.mem.map(slot, 0x1000)
    imported = SimpleNamespace(name=b'__stdio_common_vfprintf', ordinal=None, bound=None, address=slot)
    image = SimpleNamespace(full_load=lambda: None, DIRECTORY_ENTRY_IMPORT=[SimpleNamespace(
        dll=b'api-ms-win-crt-stdio-l1-1-0.dll', imports=[imported])])
    ql.loader.import_address_table['ucrtbase.dll'] = {}
    with mock.patch.object(pe_loader.Process, 'directory_exists', return_value=True):
        with self.assertRaisesRegex(QlErrorModuleFunctionNotFound,
                                    r'api-ms-win-crt-stdio-l1-1-0.dll!__stdio_common_vfprintf'):
            ql.loader.init_imports(image, False)

def test_crt_forwarder_resolves_to_hooked_os_owner(self):
    ql = make_test_ql(self, native=True)
    entry, returned = NativeCrtPolicyTests.stage_function(self, ql, owner='kernel32.dll')
    ql.loader.import_address_table['ucrtbase.dll'] = {}
    ql.loader.import_address_table['kernel32.dll'] = {b'SetErrorMode': entry}
    export = pe_loader.ForwardedExport('ucrtbase.dll', 1, b'SetErrorMode', 'kernel32.dll', b'SetErrorMode')
    ql.loader._Process__register_forwarded_export(export)
    target = ql.loader._Process__resolve_required_forwarder('ucrtbase.dll', b'SetErrorMode', False)
    self.assertEqual(target, entry)
    self.assertFalse(ql.loader.is_native_crt_address(target))
    self.assertEqual(ql.loader.import_symbols[target]['dll'], 'ucrtbase')
    ql.emu_start(target, returned + 4)
    self.assertEqual(ql.arch.regs.w0, 0)
```

- [x] **Step 2: Run focused RED**

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try { & $python -m unittest -v test_windows_arm64_dynamic_crt.UcrtApiSetTests }
finally { Pop-Location }
```

Expected: the host helper/keyword is absent and direct UCRT imports cannot resolve from the core preloads alone.

- [x] **Step 3: Add the shared host rule and propagate contract names**

Add the helper near the PE module's existing preload constants and import it in the collector:

```python
def crt_api_set_host(dll_name: str) -> Optional[str]:
    return 'ucrtbase.dll' if dll_name.casefold().startswith('api-ms-win-crt-') else None
```

Inside `resolve_api_set_dependency`, choose its candidate sequence before the existing symbol-validation loop:

```python
host = crt_api_set_host(api_set_name) if architecture == 'arm64' else None
candidates = (host,) if host is not None else API_SET_SEARCH_ORDER
```

Iterate `candidates`, preserving recursive export/forwarder checks and failure behavior. Pass the original contract name through all three callers in `collect_arm64_specs`: required forwarder target, main sample import, and dependency import. These are the exact argument additions:

Approved execution correction (2026-09-10): the existing candidate validator rejected nested API-set forwarders while the runtime resolves them. The user approved making required nested ARM64 contract validation match the runtime, with missing-export and cycle tests. Reuse a local candidate-selection helper in `resolve_api_set_dependency` for its top-level and nested contract search:

```python
def api_set_candidates(contract_name):
    host = crt_api_set_host(contract_name) if architecture == 'arm64' else None
    return (host,) if host is not None else API_SET_SEARCH_ORDER
```

Replace the nested `if target_name.startswith('api-ms-win-'): return False` branch with the following, preserving the inherited `next_visited` set across every hop rather than restarting at a nested `resolve_api_set_dependency` call:

```python
if target_name.startswith('api-ms-win-'):
    if architecture != 'arm64':
        return False
    for target_candidate in api_set_candidates(target_name):
        try:
            if candidate_supports_symbol(target_candidate, target_symbol, next_visited):
                return True
        except FileNotFoundError:
            continue
    return False
```

Use `candidates = api_set_candidates(api_set_name)` in the existing outer loop. Keep architecture errors visible and missing required symbols rejected; a nested core contract may skip a missing candidate but cannot manufacture an export. Add these focused methods to `UcrtApiSetTests`:

```python
def test_collector_follows_required_nested_api_set_forwarders(self):
    names = (*pe_loader.ARM64_NATIVE_VIEW_PRELOADS, 'ucrtbase.dll')
    index = {name: Path(name) for name in names}
    for contract, owner in (('api-ms-win-core-probe-l1-1-0', 'kernelbase.dll'),
                            ('api-ms-win-crt-runtime-l1-1-0', 'ucrtbase.dll')):
        with self.subTest(contract=contract):
            metadata = {Path(name): {'exports': {}} for name in names}
            metadata[Path('ucrtbase.dll')]['exports']['probe'] = contract + '.RealProbe'
            metadata[Path(owner)]['exports']['RealProbe'] = None
            with mock.patch.object(collector, 'inspect_cached', side_effect=lambda path, architecture, cache: metadata[path]):
                self.assertEqual(collector.resolve_api_set_dependency(
                    ['probe'], index, {}, 'arm64', api_set_name='api-ms-win-crt-stdio-l1-1-0.dll'),
                    'ucrtbase.dll')

def test_collector_rejects_missing_and_cyclic_nested_contract_targets(self):
    names = (*pe_loader.ARM64_NATIVE_VIEW_PRELOADS, 'ucrtbase.dll')
    index = {name: Path(name) for name in names}
    for cyclic in (False, True):
        with self.subTest(cyclic=cyclic):
            metadata = {Path(name): {'exports': {}} for name in names}
            exports = metadata[Path('ucrtbase.dll')]['exports']
            exports['probe'] = 'api-ms-win-crt-runtime-l1-1-0.RealProbe'
            if cyclic:
                exports['RealProbe'] = 'api-ms-win-crt-stdio-l1-1-0.probe'
            with mock.patch.object(collector, 'inspect_cached', side_effect=lambda path, architecture, cache: metadata[path]):
                with self.assertRaises(FileNotFoundError):
                    collector.resolve_api_set_dependency(
                        ['probe'], index, {}, 'arm64', api_set_name='api-ms-win-crt-stdio-l1-1-0.dll')
```

Run the new success test RED before implementation, then both new tests and `UcrtApiSetTests` GREEN after the correction. Run `WindowsCollectorTests` once to cover existing candidate fallback and forwarder-cycle behavior. No unrelated API-set schema expansion is part of this correction.

```python
target_name = resolve_api_set_dependency(
    [target_symbol], index, cache, 'arm64', api_set_name=target_name)
dll_name = resolve_api_set_dependency(
    item['symbols'], index, cache, 'arm64', api_set_name=dll_name)
imported_name = resolve_api_set_dependency(
    item['symbols'], index, cache, 'arm64', api_set_name=imported_name)
```

Do not follow every unused export or collect optional VC runtime DLLs just because they exist in a redist directory. Keep collection driven by the actual sample/import/forwarder closure.

In the loader's `__resolve_api_set_forwarder`, replace the candidate tuple only when the guest is ARM64 and `crt_api_set_host(dll_name)` is non-None. Its existing required-forwarder resolver remains responsible for symbol existence, final target addresses, and cycle detection.

In `init_imports`, immediately before the current generic `api-ms-win-` block, handle the bounded ARM64 CRT case:

```python
crt_host = crt_api_set_host(dll_name) if self.ql.arch.type == QL_ARCH.ARM64 else None
if crt_host is not None:
    for imp in entry.imports:
        if imp.bound:
            continue
        symbol = imp.name if imp.name is not None else imp.ordinal
        try:
            target = self.__resolve_required_forwarder(crt_host, symbol, is_driver)
        except (QlErrorFileNotFound, QlErrorModuleFunctionNotFound) as error:
            self.__raise_arm64_import_error(type(error), orig_dll_name, imp, str(error))
        self.ql.mem.write_ptr(imp.address, target)
    continue
```

The resolver loads UCRT if needed; do not add UCRT to unconditional ARM64 preloads. If an export forwards into a core OS image, keep that actual target address and image ownership. No alias DLL, Python CRT redirection, or manufactured function pointer is allowed.

- [x] **Step 4: Run GREEN and existing closure/forwarder tests**

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try {
    & $python -m unittest -v test_windows_arm64_dynamic_crt.UcrtApiSetTests
    if ($LASTEXITCODE -ne 0) { throw 'UCRT API-set resolution failed.' }
    & $python -m unittest -v test_windows_arm64.WindowsCollectorTests test_windows_arm64.WindowsArm64LoaderTests
    if ($LASTEXITCODE -ne 0) { throw 'Existing dependency or forwarder regression failed.' }
} finally { Pop-Location }
```

Run the matching focused test after each collector or loader implementation edit. Require unchanged static closure, retained missing-export/cycle diagnostics, and no x64 default policy change.

- [x] **Step 5: Commit the binding contract**

```powershell
git -C (Join-Path $workspace 'Qiling') diff --check
git -C (Join-Path $workspace 'Qiling') add -- qiling/loader/pe.py examples/scripts/dllscollector.py tests/test_windows_arm64_dynamic_crt.py
git -C (Join-Path $workspace 'Qiling') commit --only -m 'feat(windows): resolve ARM64 CRT contracts through native UCRT' -- qiling/loader/pe.py examples/scripts/dllscollector.py tests/test_windows_arm64_dynamic_crt.py
```

### Task 6: Collect and Verify a Private Dynamic Runtime Fixture

**Files:** Modify [the collector](../../../Qiling/examples/scripts/dllscollector.py) and `Qiling/tests/test_windows_arm64_dynamic_crt.py`; create `.vscode/setup-windows-arm64-md.ps1`. Generated DLLs, hives, and manifests belong only under ignored build/rootfs directories.

**Interfaces:** Add optional `dll_overrides: Optional[Mapping[str, Path]] = None` to `collect_arm64_specs`, `resolve_source_files`, and `collect_windows_files`; propagate it without changing existing positional arguments. The CLI adds repeatable `--dll-override NAME PATH` pairs. Overrides replace source-index entries, not source files; destination names stay canonical and collection still follows actual imports. `verify_manifest` continues to rebuild closure from installed files without original source paths or overrides. The new PowerShell wrapper accepts `-System32`, `-Registry`, `-Ucrt`, `-VcRuntimeDirectory`, `-Sample`, `-Rootfs`, `-VerifyOnly`, and `-Overwrite`. It selects no backend and runs the existing collector with the current verified local interpreter environment.

- [x] **Step 1: Add override and isolation tests**

Use the existing collector source helper to create synthetic file-collection fixtures. These are collector unit tests, not evidence that a real PE executes.

```python
class DynamicFixtureTests(unittest.TestCase):
    def test_override_is_private_canonical_and_source_independent(self):
        with tempfile.TemporaryDirectory() as temporary:
            base = Path(temporary)
            system32, registry, rootfs, sample = windows_arm64_tests.WindowsCollectorTests.make_sources(self, base)
            for name in (*pe_loader.ARM64_NATIVE_VIEW_PRELOADS, 'ucrtbase.dll'):
                (system32 / name).write_bytes(('original-' + name).encode('ascii'))
            override = base / 'pinned-ucrt.dll'
            override.write_bytes(b'pinned-ucrt-content')
            original_hash = collector.hash_file(system32 / 'ucrtbase.dll')
            def inspect(path, expected_architecture=None):
                return {
                    'machine': 0xAA64, 'version': '10.0.22621.7582',
                    'imports': [{'dll': 'api-ms-win-crt-stdio-l1-1-0.dll', 'symbols': ['probe']}] if path.name == 'hello.exe' else [],
                    'exports': {'probe': None}, 'has_clr': False,
                    'pe_view': 'native-arm64', 'chpe_metadata_version': 1,
                }
            with mock.patch.object(collector, 'inspect_pe_binary', side_effect=inspect):
                manifest = collector.collect_windows_files(
                    'arm64', system32, registry, rootfs, sample=sample,
                    dll_overrides={'ucrtbase.dll': override})
                self.assertEqual(collector.hash_file(system32 / 'ucrtbase.dll'), original_hash)
                installed = rootfs / 'Windows/System32/ucrtbase.dll'
                self.assertEqual(installed.read_bytes(), override.read_bytes())
                entry = next(item for item in manifest['required_dlls'] if item['path'] == 'ucrtbase.dll')
                self.assertEqual(Path(entry['source']), override)
                self.assertEqual(len(manifest['required_dlls']), 4)
                shutil.rmtree(system32)
                shutil.rmtree(registry)
                override.unlink()
                collector.verify_manifest(rootfs, 'arm64', sample=sample)
                installed.write_bytes(b'wrong-hash')
                with self.assertRaisesRegex(ValueError, 'hash mismatch'):
                    collector.verify_manifest(rootfs, 'arm64', sample=sample)

    def test_override_rejects_paths_duplicates_and_non_arm64_use(self):
        for pairs in ((('../ucrtbase.dll', 'runtime.dll'),),
                      (('UCRTBASE.dll', 'one.dll'), ('ucrtbase.dll', 'two.dll'))):
            with self.subTest(pairs=pairs), self.assertRaises(ValueError):
                collector.parse_dll_overrides(pairs)
        with self.assertRaisesRegex(ValueError, 'ARM64'):
            collector.resolve_source_files('x8664', Path(), None,
                                           dll_overrides={'ucrtbase.dll': Path('runtime.dll')})

    def test_wrong_machine_runtime_is_rejected(self):
        with tempfile.TemporaryDirectory() as temporary:
            target = Path(temporary) / 'wrong-machine.dll'
            image = pefile.PE(os.environ['QL_WINDOWS_ARM64_MD_UCRT'])
            try:
                image.FILE_HEADER.Machine = 0x8664
                image.write(filename=str(target))
            finally:
                image.close()
            with self.assertRaises(QlErrorArch):
                collector.inspect_pe_binary(target, 'arm64')
```

The wrong-machine case alters only a temporary negative-test copy; it is never an acceptance input. Existing missing-DLL and missing-hive tests remain required.

- [x] **Step 2: Run collector RED, then implement indexed overrides**

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try { & $python -m unittest -v test_windows_arm64_dynamic_crt.DynamicFixtureTests }
finally { Pop-Location }
```

Expected: the override keyword/parser is absent. Add the parser and index overlay in the existing collector:

```python
def parse_dll_overrides(pairs: Sequence[Sequence[str]]) -> Dict[str, Path]:
    overrides = {}
    for name, source in pairs:
        key = normalize_name(name)
        if key != Path(key).name or not key.endswith('.dll') or ':' in key:
            raise ValueError(f'DLL override must use a basename: {name}')
        if key in overrides:
            raise ValueError(f'Duplicate DLL override: {name}')
        overrides[key] = Path(source)
    return overrides
```

At the beginning of `collect_arm64_specs`, after constructing the original index:

```python
overrides = parse_dll_overrides(tuple((name, str(path)) for name, path in (dll_overrides or {}).items()))
for name, source in overrides.items():
    if not source.is_file():
        raise FileNotFoundError(f'Missing DLL override: {source}')
    index[name] = source
```

Change only `SourceFile.destination_relative` selection for an override:

```python
destination_relative = dll_name if dll_name in overrides else source_path.relative_to(system32).as_posix()
```

Keep all subsequent PE inspection, architecture validation, required export traversal, hashes, and file-copy checks. Reject nonempty overrides for non-ARM64 in `resolve_source_files` before its current branch. Add `parser.add_argument('--dll-override', nargs=2, action='append', default=[])`, parse with `parse_dll_overrides`, and forward the mapping through the existing call chain. `--verify-only` must not resolve or require override paths: use the installed closure as today.

Immediately re-run `DynamicFixtureTests` and `WindowsCollectorTests`. Expected: GREEN, with the original source hash unchanged, the override recorded as the actual source, no unused runtime file collected, and source-independent verification still working.

- [x] **Step 3: Add setup-wrapper contract tests before its implementation**

Add `DynamicSetupTests` in the same dynamic test module. This class requires Task 2's built MD sample and the retained signed UCRT; missing prerequisites are explicit test setup errors in this required selection, not skips. Its command helper uses `subprocess.run(..., check=False, capture_output=True, text=True, timeout=120)`:

```python
class DynamicSetupTests(unittest.TestCase):
    def invoke(self, rootfs, *extra):
        workspace = Path(os.environ['ARM64EMU_WORKSPACE'])
        return subprocess.run([
            'pwsh', '-NoProfile', '-File', str(workspace / '.vscode/setup-windows-arm64-md.ps1'),
            '-Rootfs', str(rootfs), *map(str, extra)],
            cwd=workspace, capture_output=True, text=True, timeout=120)

    def test_setup_and_verify_only_preserve_sources(self):
        static = Path(os.environ['QL_WINDOWS_ARM64_ROOTFS'])
        before = collector.hash_file(static / 'Windows/System32/ucrtbase.dll')
        with tempfile.TemporaryDirectory() as temporary:
            rootfs = Path(temporary) / 'dynamic'
            result = self.invoke(rootfs)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            manifest = json.loads((rootfs / 'windows-manifest.json').read_text(encoding='utf-8-sig'))
            self.assertEqual(manifest['runtime']['ucrt_release'], 'Windows 11 23H2')
            installed = rootfs / 'Windows/System32/ucrtbase.dll'
            self.assertEqual(collector.hash_file(installed),
                             '5e693cedd61141542b3ba319cf24d91d2915ee27ed6b1a0b8e11b5d289359cf9')
            result = self.invoke(rootfs, '-VerifyOnly', '-System32', 'missing-source',
                                 '-Registry', 'missing-registry', '-Ucrt', 'missing-ucrt')
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(collector.hash_file(static / 'Windows/System32/ucrtbase.dll'), before)

    def test_wrong_hash_and_static_destination_are_rejected(self):
        with tempfile.TemporaryDirectory() as temporary:
            rootfs = Path(temporary) / 'dynamic'
            fake = Path(temporary) / 'ucrtbase.dll'
            fake.write_bytes(b'not-the-pinned-runtime')
            result = self.invoke(rootfs, '-Ucrt', fake)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn('UCRT pin mismatch', result.stdout + result.stderr)
            self.assertFalse((rootfs / 'windows-manifest.json').exists())
        result = self.invoke(Path(os.environ['QL_WINDOWS_ARM64_ROOTFS']))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('static fixture', result.stdout + result.stderr)
```

Run this focused check and expect failure because the wrapper is absent:

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try { & $python -m unittest -v test_windows_arm64_dynamic_crt.DynamicSetupTests }
finally { Pop-Location }
```

Do not run a guessed script against the static fixture: the negative test requires the new script's early destination guard before any copy.

- [x] **Step 4: Implement the bounded setup wrapper**

Use this wrapper structure. Default source directories may reuse the static fixture's files, but outputs must never overlap it. Preserve process environment and do not build, install packages, change CPU models, or emulate the guest in this script.

```powershell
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
$ErrorActionPreference = 'Stop'
$workspace = Split-Path -Parent $PSScriptRoot
$python = Join-Path $workspace '.venv/Scripts/python.exe'
$collector = Join-Path $workspace 'Qiling/examples/scripts/dllscollector.py'
$staticRoot = [IO.Path]::GetFullPath((Join-Path $workspace 'Qiling/examples/rootfs/arm64_windows'))
if (-not $Rootfs) { $Rootfs = Join-Path $workspace 'Qiling/examples/rootfs/arm64_windows_md' }
if (-not $Sample) { $Sample = Join-Path $workspace 'build/guests/arm64_windows_md/hello.exe' }
$root = [IO.Path]::GetFullPath($Rootfs).TrimEnd('\', '/')
$staticRoot = $staticRoot.TrimEnd('\', '/')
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
function Assert-MicrosoftSignature([string]$Path) {
    $signature = Get-AuthenticodeSignature -LiteralPath $Path
    if ($signature.Status -ne 'Valid' -or
        $signature.SignerCertificate.Subject -notmatch 'O=Microsoft Corporation(?:,|$)') {
        throw "Invalid Microsoft signature: $Path"
    }
}
function Assert-UcrtPin([string]$Path) {
    $file = Get-Item -LiteralPath $Path
    if ($file.Length -ne 2041904 -or (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash -ne $expectedHash) {
        throw "UCRT pin mismatch: $Path"
    }
    if ($file.VersionInfo.FileVersionRaw.ToString() -ne '10.0.22621.7582') {
        throw "UCRT version mismatch: $Path"
    }
    Assert-MicrosoftSignature $Path
}
$arguments = @($collector, '--arch', 'arm64', '--rootfs', $root, '--sample', $Sample)
if ($VerifyOnly) {
    Assert-UcrtPin (Join-Path $root 'Windows/System32/ucrtbase.dll')
    & $python @arguments --verify-only
    if ($LASTEXITCODE -ne 0) { throw 'Dynamic fixture verification failed.' }
} else {
    if (-not $System32) { $System32 = Join-Path $staticRoot 'Windows/System32' }
    if (-not $Registry) { $Registry = Join-Path $staticRoot 'Windows/registry' }
    if (-not $Ucrt) { $Ucrt = Join-Path $workspace 'build/windows11-arm64-23h2-ucrt/ucrtbase.dll' }
    Assert-UcrtPin $Ucrt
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
        $known = $hiveOrigins[$entry.name.ToLowerInvariant()]
        if ($known -and $known.sha256 -eq $entry.sha256 -and $known.origin) {
            $entry.origin = $known.origin
            if ($known.origin -eq 'empty-runtime-hive-created-with-Microsoft-offreg') {
                $entry.generated = 'empty'
            }
        }
    }
    $manifest | ConvertTo-Json -Depth 16 | Set-Content -LiteralPath $manifestPath -Encoding utf8
    & $python $collector --arch arm64 --rootfs $root --sample $Sample --verify-only
    if ($LASTEXITCODE -ne 0) { throw 'Collected dynamic fixture did not verify.' }
}
$manifest = Get-Content -LiteralPath (Join-Path $root 'windows-manifest.json') -Raw | ConvertFrom-Json -AsHashtable
if ($manifest.runtime.linkage -cne 'MD' -or
    $manifest.runtime.ucrt_release -cne 'Windows 11 23H2' -or
    $manifest.runtime.ucrt_sha256 -ne $expectedHash) {
    throw 'Dynamic runtime manifest does not match the selected contract.'
}
foreach ($entry in $manifest.required_dlls) {
    Assert-MicrosoftSignature (Join-Path $root ('Windows/System32/' + $entry.path))
}
Write-Output "Verified Windows ARM64 /MD fixture: $root"
```

Canonical names are supplied to the collector even when an override's input filename differs. All consumed files retain `source`, `version`, `machine`, and `sha256` in its existing manifest. Optional redist files are candidates, not preload requirements. Known registry provenance is preserved only on a matching hash; never label the copied empty HARDWARE hive as native populated hardware. The generic copy-origin label is a fallback for unannotated sources. Do not print hive contents or certificate details beyond the required validation result.

User-resolved review boundary (2026-09-10): preserve provenance annotations during collection, but verify-only is source-independent file/hash, runtime-pin, and closure verification. It does not independently recertify or authenticate origin annotations in `required_hives`. Do not introduce an additional trusted provenance store or reject edited origin labels as part of this milestone. This distinction is intentional, not a claim that hashes prove acquisition provenance.

The final structured manifest and signature checks run after both setup and verify-only. All existing output ancestors must be real directories, not reparse points, before writes. Add this wrong-contract verification test to `DynamicSetupTests`:

```python
def test_verify_only_rejects_changed_runtime_contract(self):
    with tempfile.TemporaryDirectory() as temporary:
        rootfs = Path(temporary) / 'dynamic'
        result = self.invoke(rootfs)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        path = rootfs / 'windows-manifest.json'
        manifest = json.loads(path.read_text(encoding='utf-8-sig'))
        manifest['runtime']['linkage'] = 'MT'
        path.write_text(json.dumps(manifest), encoding='utf-8')
        result = self.invoke(rootfs, '-VerifyOnly')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('runtime manifest', result.stdout + result.stderr)

def test_junction_cannot_alias_the_static_fixture(self):
    static_root = Path(os.environ['QL_WINDOWS_ARM64_ROOTFS']).resolve()
    with tempfile.TemporaryDirectory() as temporary:
        junction = Path(temporary) / 'alias'
        result = subprocess.run(['cmd.exe', '/d', '/c', 'mklink', '/J', str(junction), str(static_root)],
                                capture_output=True, text=True, timeout=15)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        try:
            result = self.invoke(junction)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn('junction or symbolic-link ancestor', result.stdout + result.stderr)
        finally:
            os.rmdir(junction)
```

The junction test removes only the junction with `os.rmdir`, never its target; it does not require symbolic-link elevation. Missing test prerequisites are failures, not a reason to run an elevated command.

- [x] **Step 5: Run wrapper GREEN and prepare the actual MD fixture**

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try {
    & $python -m unittest -v test_windows_arm64_dynamic_crt.DynamicFixtureTests test_windows_arm64_dynamic_crt.DynamicSetupTests test_windows_arm64.WindowsCollectorTests
    if ($LASTEXITCODE -ne 0) { throw 'Dynamic fixture contracts failed.' }
} finally { Pop-Location }
& (Join-Path $workspace '.vscode/setup-windows-arm64-md.ps1')
if ($LASTEXITCODE -ne 0) { throw 'Dynamic fixture setup failed.' }
& (Join-Path $workspace '.vscode/setup-windows-arm64-md.ps1') -VerifyOnly
if ($LASTEXITCODE -ne 0) { throw 'Dynamic fixture verify-only failed.' }
git -C (Join-Path $workspace 'Qiling/examples/rootfs') check-ignore arm64_windows_md/windows-manifest.json
```

Run focused wrapper tests immediately after its creation, before the real setup calls. If the final ignore check fails, add only the `arm64_windows_md/` exclusion to the nested rootfs repository's local exclude file; do not track Microsoft binaries, hives, or caches or advance the pinned rootfs revision. Record the resulting actual dependency filenames, hashes, versions, and CRT entry-point applicability in the execution ledger without exposing registry contents. Fixture verification is not runtime acceptance.

- [x] **Step 6: Commit collector/tests and setup wrapper in their owning repositories**

```powershell
git -C (Join-Path $workspace 'Qiling') diff --check
git -C (Join-Path $workspace 'Qiling') add -- examples/scripts/dllscollector.py tests/test_windows_arm64_dynamic_crt.py
git -C (Join-Path $workspace 'Qiling') commit --only -m 'feat(windows): collect isolated ARM64 runtime overrides' -- examples/scripts/dllscollector.py tests/test_windows_arm64_dynamic_crt.py
git -C $workspace diff --check
git -C $workspace add -- .vscode/setup-windows-arm64-md.ps1
git -C $workspace commit --only -m 'feat: prepare pinned Windows ARM64 dynamic CRT fixture' -- .vscode/setup-windows-arm64-md.ps1
```

Keep the new Qiling gitlink change pending until the final verified integration commit. Keep plan/spec documentation outside these runtime commits.

### Task 7: Keep A72 Feature Reporting Consistent With Its ISA

**Files:** Modify [Windows constants](../../../Qiling/qiling/os/windows/const.py), [IsProcessorFeaturePresent](../../../Qiling/qiling/os/windows/dlls/kernel32/processthreadsapi.py), and `Qiling/tests/test_windows_arm64_dynamic_crt.py`.

**Interfaces:** Keep `hook_IsProcessorFeaturePresent(ql, address, params)` unchanged. For the actual Unicorn ARM64_A72 model, Windows feature identifiers 34 (LSE atomics) and 45 (RCpc loads) return zero. Other architectures/models retain current behavior. This does not claim a complete feature table or enable unavailable instructions.

- [x] **Step 1: Add the model-specific RED test**

Execution note: original-hook probes demonstrated the two overclaims, but the initial implementer did not establish strict failing-test-first chronology. The later direct-script discovery correction captured its own intended RED/GREEN. Current direct and module A72 tests pass; neither record is relabeled as earlier test-first evidence.

Import `ARM64_CPU_MODEL` from `qiling.arch.models` and `processthreadsapi` from `qiling.os.windows.dlls.kernel32` into the dynamic test module:

```python
class A72FeatureTests(unittest.TestCase):
    def test_a72_never_advertises_lse_or_rcpc(self):
        ql = make_test_ql(self, native=True)
        self.assertEqual(ql.arch.uc.ctl_get_cpu_model(), ARM64_CPU_MODEL.ARM64_A72.value)
        for feature in (34, 45):
            with self.subTest(feature=feature):
                self.assertEqual(processthreadsapi.hook_IsProcessorFeaturePresent.__wrapped__(
                    ql, 0, {'ProcessorFeature': feature}), 0)

    def test_model_filter_does_not_claim_to_change_other_architectures(self):
        fake = SimpleNamespace(arch=SimpleNamespace(type=QL_ARCH.X8664))
        for feature in (34, 45):
            self.assertEqual(processthreadsapi.hook_IsProcessorFeaturePresent.__wrapped__(
                fake, 0, {'ProcessorFeature': feature}), 1)
```

Run:

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try { & $python -m unittest -v test_windows_arm64_dynamic_crt.A72FeatureTests }
finally { Pop-Location }
```

Expected: the first test gets one instead of zero. The default-model assertion verifies the same actual backend model that qltool will use; `ql.arch.cpu is None` is not CPU identity evidence.

- [x] **Step 2: Add the bounded correction**

Add these SDK constants alongside the existing PF constants in the shared Windows constants module (confirmed in SDK 10.0.26100.0):

```python
PF_ARM_V81_ATOMIC_INSTRUCTIONS_AVAILABLE = 34
PF_ARM_V83_LRCPC_INSTRUCTIONS_AVAILABLE = 45
```

Import `ARM64_CPU_MODEL` from `qiling.arch.models` and `QL_ARCH` from `qiling.const` in the existing hook module. Insert this branch before its existing `PF_XSAVE_ENABLED` handling:

```python
if (ql.arch.type == QL_ARCH.ARM64
        and ql.arch.uc.ctl_get_cpu_model() == ARM64_CPU_MODEL.ARM64_A72.value
        and feature in (PF_ARM_V81_ATOMIC_INSTRUCTIONS_AVAILABLE,
                        PF_ARM_V83_LRCPC_INSTRUCTIONS_AVAILABLE)):
    return 0
```

Use the module's existing QL_ARCH/constants import conventions. Keep the shared-data ProcessorFeatures bits for these identifiers clear; the current zero-initialized page already meets that constraint. Do not claim this change fixes the newer UCRT's unconditional LDAPR path or introduce a MAX fallback.

- [x] **Step 3: Run GREEN and commit this correction**

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try {
    & $python -m unittest -v test_windows_arm64_dynamic_crt.A72FeatureTests test_windows_arm64.WindowsArm64StateTests
    if ($LASTEXITCODE -ne 0) { throw 'A72 feature or Windows state contract failed.' }
} finally { Pop-Location }
git -C (Join-Path $workspace 'Qiling') diff --check
git -C (Join-Path $workspace 'Qiling') add -- qiling/os/windows/const.py qiling/os/windows/dlls/kernel32/processthreadsapi.py tests/test_windows_arm64_dynamic_crt.py
git -C (Join-Path $workspace 'Qiling') commit --only -m 'fix(windows): avoid advertising LSE and RCpc on Cortex A72' -- qiling/os/windows/const.py qiling/os/windows/dlls/kernel32/processthreadsapi.py tests/test_windows_arm64_dynamic_crt.py
```

The x64 control preserves existing behavior; it is not a statement that querying ARM-only feature IDs on x64 is generally correct. Broader reporting cleanup remains outside this milestone.

### Task 8: Prove the Complete Native Workload and Cache Lifecycle

**Files:** Extend `Qiling/tests/test_windows_arm64_dynamic_crt.py`; make the additive staging-helper change in [test_pe.py](../../../Qiling/tests/test_pe.py). Any additional production edit requires a captured failing case at its existing owner, as specified in Step 4. Do not create a new PE runner.

**Interfaces:** Extend `_stage_windows_arm64_cache_rootfs(temporary: Path, *, source_sample: Optional[Path] = None, source_rootfs: Optional[Path] = None)` with the current environment-based static defaults unchanged. Add `run_dynamic_case(sample: Path, rootfs: Path, dll_paths, *, libcache: bool) -> dict` in the dynamic test module. It returns serializable native-execution, initialization, exit, CPU, and cache observations. Reuse `QLWinSingleTest` to isolate actual emulator runs and enforce an external timeout. Normal, cold, and warm runs use the same profile and assertions.

### Approved Task 8 Blocker Correction: Shared AArch64 CRT Ranges

The first actual MD run reached UCRT DllMain at loaded RVA0x186a0, then failed dispatching `_initialize_onexit_table` at RVA0xc37e0. The pinned file's code map is type0 at0xb000..0xbc224, type1 at0xbd000..0x172150, and type2 at0x1000..0xab40 and0x173000..0x1730d6. The disputed export is AArch64 code in type1, not an absent Win32 service; replacing it with a Python CRT hook would violate native execution. Microsoft documents that ARM64EC's calling convention maps directly to ARM64, and Arm64X default views share compatible code with native ARM64 processes.

User approved correcting `Process.register_native_crt_image` to include types0 and1 only within already validated AA64 CRT default images. Keep type2 excluded, wrong guest-image machines rejected, and no alternate-view transformation or x64 transition/emulator helper support. This is not general ARM64EC guest support. The Task3 example condition above now reflects this correction. No new Python `_initialize_onexit_table` hook is authorized.

**Files for this blocker:** existing `Qiling/qiling/loader/pe.py` and `Qiling/tests/test_windows_arm64_dynamic_crt.py` only; preserve pending acceptance/staging changes.

Add this focused synthetic registration test to `NativeCrtPolicyTests`:

```python
def test_native_default_view_accepts_shared_aarch64_but_not_x64_ranges(self):
    for kind, eligible in ((0, True), (1, True), (2, False)):
        with self.subTest(kind=kind):
            ql = make_test_ql(self, native=True)
            image, pointer = ChpeVersionTests.make_image(1)
            base = image.OPTIONAL_HEADER.ImageBase
            image.FILE_HEADER = SimpleNamespace(Machine=0xAA64)
            image.OPTIONAL_HEADER.Magic = 0x20B
            image.OPTIONAL_HEADER.AddressOfEntryPoint = 0x1000
            image.OPTIONAL_HEADER.DATA_DIRECTORY = [SimpleNamespace(VirtualAddress=0, Size=0) for index in range(16)]
            image.OPTIONAL_HEADER.DATA_DIRECTORY[10] = SimpleNamespace(VirtualAddress=0x3000, Size=80)
            image.DIRECTORY_ENTRY_LOAD_CONFIG = SimpleNamespace(struct=SimpleNamespace(CHPEMetadataPointer=pointer))
            original_get_data = image.get_data
            def get_data(rva, size):
                return struct.pack('<II', 0x1000 | kind, 8)[:size] if rva == 0x3100 else original_get_data(rva, size)
            image.get_data = get_data
            ql.loader.images.append(Image(base, base + 0x5000, 'ucrtbase.dll'))
            if eligible:
                ql.loader.register_native_crt_image(image, base, 'ucrtbase.dll')
                self.assertTrue(ql.loader.is_native_crt_address(base + 0x1000))
            else:
                with self.assertRaises(QlErrorArch):
                    ql.loader.register_native_crt_image(image, base, 'ucrtbase.dll')
                self.assertFalse(ql.loader.is_native_crt_address(base + 0x1000))
```

Add a pinned-file helper test reusing actual PE loading with dependency/initializer execution suppressed only for this unit test (not acceptance). Load `ucrtbase.dll` into an opted-in shellcode instance from a temporary canonical path; assert `_initialize_onexit_table` resolves to `base+0xc37e0`, is native-eligible, and its first instruction bytes are `e05010b4`. Allocate a zeroed three-pointer table, set X0 to its address and X30 to a mapped NOP return boundary, then run the real export on A72 with a bounded timeout. Require W0=0 and all three table pointers equal the actual process-encoded empty pointer value read from loaded UCRT at `base+0x1d8008`. No Python CRT substitute may be invoked. Keep all bytes unmodified and actual-validator registration active; this isolates the native policy, not full initialization.

The synthetic type1 and real-helper eligibility checks must fail on the current type0-only implementation. Make the one-condition production correction, rerun those tests and `NativeCrtPolicyTests`, then retry the same uncached acceptance. If another real blocker appears, preserve the exact failure and stop for its own root-cause amendment; do not add speculative CRT hooks. Before accepting this blocker correction, obtain independent review of its exact code/test diff and ensure both source/behavior gates are satisfied. Commit only the reviewed loader correction and associated tests with an accurate scope; do not label the still-failing application accepted.

Task 8 also exposed a Task 3 implementation gap: the installed profile included only `ucrtbase.dll`, although Task 3 explicitly requires the four-module CRT allowlist. Restore the exact three-line `[WINDOWS]` profile specified in Task 3; inherit other values through existing profile merging rather than copying the complete default profile. This enforces an existing requirement, not an expanded runtime policy. Add this conformance test to `NativeCrtPolicyTests` before the correction, importing `configparser`:

```python
def test_dynamic_profile_opts_in_all_supported_crt_modules(self):
    path = Path(__file__).resolve().parents[1] / 'examples/profiles/windows_arm64_md.ql'
    profile = configparser.ConfigParser()
    self.assertEqual(profile.read(path), [str(path)])
    self.assertEqual(profile.sections(), ['WINDOWS'])
    self.assertEqual(QlOsWindows.parse_native_crt_modules(profile.get('WINDOWS', 'native_crt_modules')),
                     frozenset(('ucrtbase.dll', 'vcruntime140.dll',
                                'vcruntime140_1.dll', 'vcruntime140_threads.dll')))
    self.assertEqual(profile.getint('WINDOWS', 'native_crt_init_timeout'), 30_000_000)
```

After focused RED/GREEN, rerun the same uncached gate, now requiring successful initialization records for both actual CRT dependencies. Keep optional CRT files unloaded unless the closure requires them. Include the profile correction in Task8's reviewed diff; do not skip the vcruntime initialization assertion.

### Task 8 Blocker Correction B: Rebase Warm-Load PE Metadata

Uncached and cold native MD acceptance now pass, including UCRT and VC runtime initialization; the warm run faults fetching raw IAT value0x1d5996. The observed UCRT `GetSystemTimeAsFileTime` IAT write is at preferred VA0x1801744d0 on warm load, while cached bytes are mapped at base0x180cb0000 and the guest reads actual VA0x180e244d0. Cold pefile metadata was relocated; the fresh warm `pefile.PE` metadata was not. This is an existing cache reconstruction defect within the approved five-field/cache-private-state contract, not a new runtime/ISA capability.

**Files:** `Qiling/qiling/loader/pe.py` and the existing dynamic test module. Keep the cache shape and private `bytearray(cached.data)` unchanged. In the successful available-cache-address branch of `load_dll`, before export rebuilding, call the existing pefile relocation operation on the temporary PE object when its preferred base differs:

```python
if self.ql.mem.is_available(image_base, image_size):
    if dll.OPTIONAL_HEADER.ImageBase != image_base:
        dll.relocate_image(image_base)
    import_symbols, import_table, cmdlines = self._populate_dll_exports(dll, dll_name, image_base, data)
```

The relocation above synchronizes fresh parsed import/load-config metadata with the restored address, as the existing cold path does. It must never be applied to the already-relocated cached payload: do not rebuild `data` from the relocated PE, mutate cached.data, write a new warm cache, or change the serialized format. Both architecture/native-view validation and actual per-load eligibility remain active. If pefile reparsing reveals an actual discrepancy, stop and report it rather than setting only ImageBase while leaving absolute pointers stale.

Add this focused real-DLL cache regression using the installed dynamic closure and existing staging helper. It suppresses DllMain only to isolate loading/import fixups, not architecture validation, imports, exports, or cache behavior:

```python
class WarmCrtRelocationTests(unittest.TestCase):
    def test_relocated_warm_iat_uses_restored_base_and_preserves_payload(self):
        with tempfile.TemporaryDirectory() as temporary:
            sample, rootfs, paths = _stage_windows_arm64_cache_rootfs(
                Path(temporary), source_sample=Path(os.environ['QL_WINDOWS_ARM64_MD_SAMPLE']),
                source_rootfs=Path(os.environ['QL_WINDOWS_ARM64_MD_ROOTFS']))
            ucrt_path = rootfs / 'Windows/System32/ucrtbase.dll'
            image = pefile.PE(str(ucrt_path))
            try:
                preferred = image.OPTIONAL_HEADER.ImageBase
                image_size = image.OPTIONAL_HEADER.SizeOfImage
                imported = next(symbol for entry in image.DIRECTORY_ENTRY_IMPORT for symbol in entry.imports
                                if symbol.name == b'GetSystemTimeAsFileTime')
                slot_rva = imported.address - preferred
            finally:
                image.close()
            cache_path = Path(QlPeCache.cache_filename(str(ucrt_path)))
            cached_fingerprint = None
            for label in ('cold', 'warm'):
                with self.subTest(load=label):
                    ql = make_test_ql(self, native=True, rootfs=rootfs, libcache=QlPeCache())
                    ql.mem.map(preferred, ql.mem.align_up(image_size))
                    marker = b'\x5A' * 8
                    ql.mem.write(preferred + slot_rva, marker)
                    with mock.patch.object(ql.loader, 'call_dll_entrypoint'):
                        loaded = ql.loader.load_dll('ucrtbase.dll')
                    self.assertNotEqual(loaded, preferred)
                    targets = {table[b'GetSystemTimeAsFileTime'] for table in ql.loader.import_address_table.values()
                               if b'GetSystemTimeAsFileTime' in table}
                    self.assertTrue(targets)
                    self.assertIn(ql.mem.read_ptr(loaded + slot_rva), targets)
                    self.assertEqual(ql.mem.read(preferred + slot_rva, 8), marker)
                    fingerprint = (cache_path.stat().st_mtime_ns, collector.hash_file(cache_path))
                    if label == 'cold':
                        cached_fingerprint = fingerprint
                    else:
                        self.assertEqual(fingerprint, cached_fingerprint)
```

Run this test RED on the actual warm IAT mismatch, make the metadata-only correction, immediately rerun GREEN, then run the full dynamic acceptance no-cache/cold/warm and existing static cached check. Include `WindowsPeCacheRegressionTests` to guard command-line descriptors/private buffers, and the x64 libcache case because this shared load branch serves x64 too. Task10 still performs the full two-backend selection. Independent amendment review must approve the proposed metadata/payload distinction before implementation; the final Task8 code review includes this correction and tests.

- [x] **Step 1: Add the real execution observer and acceptance tests**

Import `sys`, `ntpath`, `Counter`, `pipe`, `QlPeCache`, `map_symbol_rva`, and the two existing test helpers:

```python
import sys
import ntpath
from collections import Counter
from qiling.extensions import pipe
from qiling.loader.pe import QlPeCache
from test_windows_arm64 import map_symbol_rva
from test_pe import QLWinSingleTest, _stage_windows_arm64_cache_rootfs


def run_dynamic_case(sample, rootfs, dll_paths, *, libcache):
    visited, formatting_reads, python_crt = set(), set(), []
    main_results, formatting_results, termination = [], [], []
    restores, saves = [], []
    required_crt = set()
    ucrt_path = rootfs / 'Windows/System32/ucrtbase.dll'
    assert collector.hash_file(ucrt_path) == '5e693cedd61141542b3ba319cf24d91d2915ee27ed6b1a0b8e11b5d289359cf9'
    allowed = QlOsWindows.parse_native_crt_modules(
        'ucrtbase.dll,vcruntime140.dll,vcruntime140_1.dll,vcruntime140_threads.dll')
    for path in dll_paths:
        image = pefile.PE(str(path))
        try:
            entry_rva = image.OPTIONAL_HEADER.AddressOfEntryPoint
            if path.name.casefold() in allowed and entry_rva and image.get_section_by_rva(entry_rva):
                required_crt.add(path.name.casefold())
        finally:
            image.close()
    image = pefile.PE(str(sample))
    try:
        preferred_base = image.OPTIONAL_HEADER.ImageBase
    finally:
        image.close()

    class ObservedCache(QlPeCache):
        def restore(self, path):
            entry = super().restore(path)
            restores.append({'path': os.path.normcase(path), 'hit': entry is not None,
                             'fields': None if entry is None else len(entry),
                             'private_type': None if entry is None else type(entry.data).__name__})
            return entry
        def save(self, path, entry):
            saves.append(os.path.normcase(path))
            return super().save(path, entry)

    def audit_python(frame, event, argument):
        filename = Path(frame.f_code.co_filename)
        if (event == 'call' and filename.stem.casefold().startswith(('msvcrt', 'msvcr', 'ucrt', 'vcruntime'))
                and 'dlls' in filename.parts and frame.f_code.co_name != '<module>'):
            python_crt.append(frame.f_code.co_name)

    previous_profile = sys.getprofile()
    sys.setprofile(audit_python)
    try:
        profile = Path(__file__).resolve().parents[1] / 'examples/profiles/windows_arm64_md.ql'
        ql = Qiling([str(sample)], str(rootfs), profile=str(profile),
                    cputype=ARM64_CPU_MODEL.ARM64_A72, verbose=QL_VERBOSE.OFF,
                    libcache=ObservedCache() if libcache else False)
        assert ql.arch.uc.ctl_get_cpu_model() == ARM64_CPU_MODEL.ARM64_A72.value
        ql.debug_stop = True
        ql.os.stdout = pipe.SimpleStringBuffer()
        ucrt_image = ql.loader.get_image_by_name('ucrtbase.dll', casefold=True)
        assert ucrt_image is not None
        formatter = ql.loader.import_address_table['ucrtbase.dll'][b'__stdio_common_vfprintf']
        assert formatter == ucrt_image.base + 0x8B200
        worker = ucrt_image.base + 0x84338
        assert ql.mem.read(worker, 4) == bytes.fromhex('a85a40a9')
        assert ql.loader.is_native_crt_address(worker)

        def watch_return(return_address, entry_stack, results):
            def returned(ql):
                if ql.arch.regs.sp == entry_stack:
                    results.append(ql.arch.regs.w0)
                    ql.hook_del(handle)
            handle = ql.hook_address(returned, return_address)

        def main_entered(ql):
            visited.add('main')
            assert ql.loader.find_containing_image(ql.arch.regs.x30).base == ql.loader.pe_image_address
            watch_return(ql.arch.regs.x30, ql.arch.regs.sp, main_results)

        def formatter_entered(ql):
            visited.add('native_vfprintf')
            format_pointer = ql.arch.regs.x2
            assert ql.os.utils.read_cstring(format_pointer) == '%s\n'
            watch_return(ql.arch.regs.x30, ql.arch.regs.sp, formatting_results)
            def format_read(ql, access, address, size, value):
                if address <= format_pointer < address + size:
                    pc = ql.arch.regs.pc
                    if ucrt_image.base <= pc < ucrt_image.end:
                        formatting_reads.add(pc - ucrt_image.base)
            ql.hook_mem_read(format_read, begin=format_pointer, end=format_pointer + 3)

        startup = map_symbol_rva(sample.with_suffix('.map'), 'mainCRTStartup', preferred_base)
        main = map_symbol_rva(sample.with_suffix('.map'), 'main', preferred_base)
        ql.hook_address(lambda ql: visited.add('mainCRTStartup'), ql.loader.pe_image_address + startup)
        ql.hook_address(main_entered, ql.loader.pe_image_address + main)
        ql.hook_address(formatter_entered, formatter)
        ql.hook_address(lambda ql: visited.add('format_worker'), worker)
        def exit_entered(ql, address, params):
            termination.append(params['uExitCode'] & 0xFFFFFFFF)
        ql.os.set_api('ExitProcess', exit_entered, QL_INTERCEPT.ENTER)
        assert not ql.os.user_defined_api[QL_INTERCEPT.CALL]
        ql.run(timeout=30_000_000)
        output = ql.os.stdout.read()
    finally:
        sys.setprofile(previous_profile)

    initializations = ql.os.native_crt_initializations
    assert Counter(event['module'].casefold() for event in initializations) == Counter(required_crt), initializations
    assert all(event['completed'] and event['result'] for event in initializations), initializations
    assert visited == {'mainCRTStartup', 'main', 'native_vfprintf', 'format_worker'}, visited
    assert formatting_reads, 'No native UCRT instruction read the format string'
    assert formatting_results == [14], formatting_results
    assert main_results == [0], main_results
    assert python_crt == [], python_crt
    assert output in (b'Hello, World!\n', b'Hello, World!\r\n'), output
    assert termination == [0] and ql.os.exit_code == 0, termination
    actual_dlls = {ntpath.basename(image.path).casefold() for image in ql.loader.images
                   if image.path.casefold().endswith('.dll')}
    assert actual_dlls == {path.name.casefold() for path in dll_paths}, actual_dlls
    return {'cpu_model': ql.arch.uc.ctl_get_cpu_model(), 'visited': sorted(visited),
            'format_read_rvas': sorted(formatting_reads), 'python_crt_calls': python_crt,
            'initializations': initializations, 'termination': termination,
            'output': output, 'restores': restores, 'saves': saves}


class DynamicAcceptanceTests(unittest.TestCase):
    def stage(self, directory):
        return _stage_windows_arm64_cache_rootfs(
            directory, source_sample=Path(os.environ['QL_WINDOWS_ARM64_MD_SAMPLE']),
            source_rootfs=Path(os.environ['QL_WINDOWS_ARM64_MD_ROOTFS']))

    def test_uncached_native_crt(self):
        with tempfile.TemporaryDirectory() as temporary:
            sample, rootfs, paths = self.stage(Path(temporary))
            result = QLWinSingleTest(lambda: run_dynamic_case(sample, rootfs, paths, libcache=False)).run(timeout=180)
            self.assertEqual(result['restores'], [])
            self.assertEqual(result['saves'], [])
            self.assertFalse(list(rootfs.rglob('*.cache2')))

    def test_cold_and_warm_native_crt(self):
        with tempfile.TemporaryDirectory() as temporary:
            sample, rootfs, paths = self.stage(Path(temporary))
            expected = sorted(os.path.normcase(str(path)) for path in paths)
            caches = [Path(QlPeCache.cache_filename(str(path))) for path in paths]
            self.assertFalse(any(path.exists() for path in caches))
            cold = QLWinSingleTest(lambda: run_dynamic_case(sample, rootfs, paths, libcache=True)).run(timeout=180)
            self.assertEqual(sorted(event['path'] for event in cold['restores']), expected)
            self.assertTrue(all(not event['hit'] for event in cold['restores']))
            self.assertEqual(sorted(cold['saves']), expected)
            before = {path: (path.stat().st_mtime_ns, collector.hash_file(path)) for path in caches}
            warm = QLWinSingleTest(lambda: run_dynamic_case(sample, rootfs, paths, libcache=True)).run(timeout=180)
            self.assertEqual(sorted(event['path'] for event in warm['restores']), expected)
            self.assertTrue(all(event['hit'] and event['fields'] == 5 and event['private_type'] == 'bytearray'
                                for event in warm['restores']))
            self.assertEqual(warm['saves'], [])
            self.assertEqual({path: (path.stat().st_mtime_ns, collector.hash_file(path)) for path in caches}, before)
            self.assertEqual(len(cold['initializations']), len(warm['initializations']))
```

The pinned worker observation is grounded in static disassembly: `__stdio_common_vfprintf` at RVA 0x8b200 calls RVA 0x81078, which calls the worker at 0x84318. The asserted instruction at 0x84338 is `LDP X8,X22,[X21]`, not a branch-only entry thunk. The additional guest format-string read and return of 14 establish more than reaching a wrapper. Keep the hash/byte assertions tied to the pin; changing runtime versions requires new verified evidence, not removal of assertions.

No observer changes arguments, returns, guest bytes, or stop conditions. Python profiling records calls and is restored even on failure. It starts before Qiling construction so constructor-time CRT substitution cannot escape the audit. Acceptance runs in child processes; it does not monkeypatch the loader, hooks, validator, or dispatcher.

- [x] **Step 2: Run RED, then make the additive staging change**

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try { & $python -m unittest -v test_windows_arm64_dynamic_crt.DynamicAcceptanceTests.test_uncached_native_crt }
finally { Pop-Location }
```

The first failure should name the missing optional staging arguments. Extend the existing helper with the declared signature and replace only its two initial source assignments:

```python
source_rootfs = source_rootfs if source_rootfs is not None else Path(os.environ['QL_WINDOWS_ARM64_ROOTFS'])
source_sample = source_sample if source_sample is not None else Path(os.environ['QL_WINDOWS_ARM64_SAMPLE'])
```

Keep all copy behavior, source timestamps, and return values unchanged. Immediately rerun the same uncached check. After that helper mismatch is fixed, any remaining failure is an actual workload blocker or a falsified observation point, not permission to weaken success criteria.

- [x] **Step 3: Complete no-cache, cold-cache, and warm-cache acceptance on Release**

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try {
    & $python -m unittest -v test_windows_arm64_dynamic_crt.DynamicAcceptanceTests
    if ($LASTEXITCODE -ne 0) { throw 'Real dynamic CRT acceptance failed.' }
    & $python -m unittest -v test_pe.PETest.test_pe_win_arm64_hello_static_cached
    if ($LASTEXITCODE -ne 0) { throw 'Shared staging helper regressed static cached acceptance.' }
} finally { Pop-Location }
```

Require all three modes to repeat successful native DllMain initialization. A cold save or warm cache hit is not an initialized runtime instance. Counts come from the actual staged closure and must match exactly, including no warm rewrites. Task 3's `test_cached_image_does_not_inherit_native_policy` loads the same cached image with opt-in enabled, disabled, and enabled again, proving cache bytes cannot enable dispatch in another instance.

- [x] **Step 4: Diagnose any remaining blocker at its owner, then repeat the same gate**

This is an evidence-dependent gate, not a promise that RestoreLastError is the last missing service. Keep the first failing test and its complete exception chain. For a constructor-time failure, reproduce with the same profile and the real qltool debug trace; this command does not count as acceptance and its exit code alone is not proof of normal termination:

```powershell
& $python (Join-Path $workspace 'Qiling/qltool') run -f $env:QL_WINDOWS_ARM64_MD_SAMPLE --rootfs $env:QL_WINDOWS_ARM64_MD_ROOTFS --profile (Join-Path $workspace 'Qiling/examples/profiles/windows_arm64_md.ql') --verbose debug
```

Record `{DLL, imported API or instruction bytes, guest PC/RVA, actual CPU model, first exception, expected Windows contract}` in the execution ledger. Use a focused existing module test to separate incorrect OS behavior, loader state, ABI/register handling, and a genuine backend instruction defect. The next substantive code edit must include a reproducible assertion against that owning behavior and be followed immediately by its focused RED/GREEN check. Do not batch speculative API stubs.

Specific controlling risks and discriminating checks:

- A CRT export resolving into another loaded image must use that image's policy. The Task 3 OS-owner test and Task 5 required-forwarder test decide this before changing hooks.
- `LoadLibrary` during active emulation currently skips DllMain. If exercised for an additional required CRT, a synthetic guest LoadLibrary caller must demonstrate that DLL_PROCESS_ATTACH returns TRUE before control resumes in the caller and that full caller context is preserved. Do not mark the image initialized or preload it artificially just to evade that path. Pause for a concrete plan amendment if a nested-call mechanism is required; general scheduling is not implicitly authorized.
- If a Windows API needs real state (TLS, locale, FLS, heap, handles, or conversion), assert its state/readback contract in its existing hook module before returning to the workload. An unconditional success result is not that contract.
- If a baseline instruction faults, reduce its exact bytes/registers/mapping independently on A72. Only a confirmed instruction valid for A72 can justify a Unicorn change. An actually newer instruction requires a compatible Windows 11 dependency and explicit pin amendment, not CPU relabeling or an instruction patch.
- If the selected source cannot satisfy the approved bounded workload without expanding scope, record the blocker and ask before expansion. Keep the report's dynamic status unverified/failing; do not relabel partial progress as implemented.

For each such blocker, add the exact minimal regression and correction to a reviewed plan amendment before continuing execution. This contingency has an explicit stopping condition; unknown implementations are not concealed as unspecified success stubs. Do not commit a claimed complete runtime task until the same acceptance command passes.

- [x] **Step 5: Commit verified acceptance coverage and any separately reviewed blocker fixes**

```powershell
git -C (Join-Path $workspace 'Qiling') diff --check
git -C (Join-Path $workspace 'Qiling') add -- tests/test_pe.py tests/test_windows_arm64_dynamic_crt.py
git -C (Join-Path $workspace 'Qiling') commit --only -m 'test(windows): verify native ARM64 dynamic CRT and cache lifecycle' -- tests/test_pe.py tests/test_windows_arm64_dynamic_crt.py
```

Production blocker fixes receive their own path-scoped commits named for the actual defect, after focused validation. Never use `git add .` to sweep them together with fixtures or planning documents.

### Task 9: Add Matching Dynamic Build, Setup, Run, and Test Workflows

**Files:** Modify [.vscode/tasks.json](../../../.vscode/tasks.json), [README.md](../../../README.md), and `Qiling/tests/test_windows_arm64_dynamic_crt.py`. Reuse the scripts/profile produced by Tasks 2, 3, and 6.

**Interfaces:** Add seven labels: `Build/Windows ARM64 MD sample`, `Setup/Windows ARM64 MD rootfs`, `Verify/Windows ARM64 MD rootfs`, `Run/Windows ARM64 MD/Release`, `Run/Windows ARM64 MD/Debug`, `Test/Windows ARM64 MD/Release`, and `Test/Windows ARM64 MD/Debug`. Preserve every existing label, dependency, default group, and static input meaning. Normal runs use qltool's existing `--profile` option and its A72 default, verified by Task 7 against the actual backend; acceptance explicitly selects that same model. Debug selects the host backend, not `/MDd`.

- [x] **Step 1: Add workflow configuration and ordinary CLI tests**

```python
class DynamicWorkflowTests(unittest.TestCase):
        def test_tasks_select_isolated_inputs_and_same_profile(self):
                workspace = Path(os.environ['ARM64EMU_WORKSPACE'])
                document = json.loads((workspace / '.vscode/tasks.json').read_text(encoding='utf-8'))
                tasks = {task['label']: task for task in document['tasks']}
                build = tasks['Build/Windows ARM64 MD sample']
                self.assertEqual(build['args'][-2:], ['-RuntimeLibrary', 'MD'])
                self.assertNotIn('-RuntimeLibrary', tasks['Build/Windows ARM64 sample']['args'])
                for configuration in ('Release', 'Debug'):
                        run = tasks[f'Run/Windows ARM64 MD/{configuration}']
                        self.assertIn('${workspaceFolder}/Qiling/examples/profiles/windows_arm64_md.ql', run['args'])
                        self.assertIn('${workspaceFolder}/build/guests/arm64_windows_md/hello.exe', run['args'])
                        self.assertEqual(run['options']['env']['LIBUNICORN_PATH'], '${workspaceFolder}/build/' + configuration)
                        test = tasks[f'Test/Windows ARM64 MD/{configuration}']
                        self.assertEqual(test['args'][-1], 'test_windows_arm64_dynamic_crt')
                        env = test['options']['env']
                        self.assertTrue(env['QL_WINDOWS_ARM64_MD_ROOTFS'].endswith('/arm64_windows_md'))
                        self.assertTrue(env['QL_WINDOWS_ARM64_ROOTFS'].endswith('/arm64_windows'))
                        self.assertEqual(tasks[f'Run/Windows ARM64/{configuration}']['dependsOn'],
                                                         [f'Build/All/{configuration}', 'Build/Windows ARM64 sample', 'Verify/Windows ARM64 rootfs'])

        def test_normal_qltool_run_uses_the_native_profile(self):
                workspace = Path(os.environ['ARM64EMU_WORKSPACE'])
                result = subprocess.run([
                        sys.executable, str(workspace / 'Qiling/qltool'), 'run',
                        '-f', os.environ['QL_WINDOWS_ARM64_MD_SAMPLE'],
                        '--rootfs', os.environ['QL_WINDOWS_ARM64_MD_ROOTFS'],
                        '--profile', str(workspace / 'Qiling/examples/profiles/windows_arm64_md.ql'),
                        '--timeout', '30000000', '--verbose', 'off'],
                        cwd=workspace, capture_output=True, timeout=180)
                self.assertEqual(result.returncode, 0, result.stderr.decode(errors='replace'))
                self.assertIn(result.stdout, (b'Hello, World!\n', b'Hello, World!\r\n'))
```

Run the configuration test first; missing labels are the expected RED failure:

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try { & $python -m unittest -v test_windows_arm64_dynamic_crt.DynamicWorkflowTests.test_tasks_select_isolated_inputs_and_same_profile }
finally { Pop-Location }
```

The ordinary CLI test proves the usable command shares the profile; Task 8, not host CLI status alone, proves native computation and normal guest termination.

- [x] **Step 2: Append these process tasks without changing existing entries**

```json
[
    {
        "label": "Build/Windows ARM64 MD sample",
        "detail": "Build the isolated /MD ARMv8.0 Windows ARM64 guest.",
        "type": "process", "command": "pwsh",
        "args": ["-NoProfile", "-File", "${workspaceFolder}/.vscode/build-windows-arm64.ps1", "-RuntimeLibrary", "MD"],
        "group": "build", "problemMatcher": []
    },
    {
        "label": "Setup/Windows ARM64 MD rootfs",
        "detail": "Collect the pinned Windows 11 UCRT and actual dynamic dependencies into an isolated fixture.",
        "type": "process", "command": "pwsh",
        "args": ["-NoProfile", "-File", "${workspaceFolder}/.vscode/setup-windows-arm64-md.ps1"],
        "options": {"env": {"PYTHONPATH": "${workspaceFolder}/Unicorn/bindings/python", "LIBUNICORN_PATH": "${workspaceFolder}/build/Release"}},
        "dependsOn": ["Build/All/Release", "Build/Windows ARM64 MD sample"],
        "dependsOrder": "sequence", "problemMatcher": []
    },
    {
        "label": "Verify/Windows ARM64 MD rootfs",
        "detail": "Verify the installed dynamic fixture without requiring its original source directories.",
        "type": "process", "command": "pwsh",
        "args": ["-NoProfile", "-File", "${workspaceFolder}/.vscode/setup-windows-arm64-md.ps1", "-VerifyOnly"],
        "options": {"env": {"PYTHONPATH": "${workspaceFolder}/Unicorn/bindings/python", "LIBUNICORN_PATH": "${workspaceFolder}/build/Release"}},
        "dependsOn": ["Build/All/Release", "Build/Windows ARM64 MD sample"],
        "dependsOrder": "sequence", "problemMatcher": []
    },
    {
        "label": "Run/Windows ARM64 MD/Release",
        "detail": "Run the native /MD C sample with the local Release backend on Cortex-A72.",
        "type": "process", "command": "${workspaceFolder}/.venv/Scripts/python.exe",
        "args": ["${workspaceFolder}/Qiling/qltool", "run", "-f", "${workspaceFolder}/build/guests/arm64_windows_md/hello.exe", "--rootfs", "${workspaceFolder}/Qiling/examples/rootfs/arm64_windows_md", "--profile", "${workspaceFolder}/Qiling/examples/profiles/windows_arm64_md.ql", "--verbose", "off"],
        "options": {"env": {"PYTHONPATH": "${workspaceFolder}/Unicorn/bindings/python", "LIBUNICORN_PATH": "${workspaceFolder}/build/Release"}},
        "dependsOn": ["Build/All/Release", "Build/Windows ARM64 MD sample", "Verify/Windows ARM64 MD rootfs"],
        "dependsOrder": "sequence", "problemMatcher": []
    },
    {
        "label": "Run/Windows ARM64 MD/Debug",
        "detail": "Run the same /MD C sample with the local Debug backend on Cortex-A72.",
        "type": "process", "command": "${workspaceFolder}/.venv/Scripts/python.exe",
        "args": ["${workspaceFolder}/Qiling/qltool", "run", "-f", "${workspaceFolder}/build/guests/arm64_windows_md/hello.exe", "--rootfs", "${workspaceFolder}/Qiling/examples/rootfs/arm64_windows_md", "--profile", "${workspaceFolder}/Qiling/examples/profiles/windows_arm64_md.ql", "--verbose", "off"],
        "options": {"env": {"PYTHONPATH": "${workspaceFolder}/Unicorn/bindings/python", "LIBUNICORN_PATH": "${workspaceFolder}/build/Debug"}},
        "dependsOn": ["Build/All/Debug", "Build/Windows ARM64 MD sample", "Verify/Windows ARM64 MD rootfs"],
        "dependsOrder": "sequence", "problemMatcher": []
    },
    {
        "label": "Test/Windows ARM64 MD/Release",
        "detail": "Run native dynamic CRT unit, integration, workflow, and cache checks against Release.",
        "type": "process", "command": "${workspaceFolder}/.venv/Scripts/python.exe",
        "args": ["-m", "unittest", "-v", "test_windows_arm64_dynamic_crt"],
        "options": {
            "cwd": "${workspaceFolder}/Qiling/tests",
            "env": {
                "ARM64EMU_WORKSPACE": "${workspaceFolder}",
                "PYTHONPATH": "${workspaceFolder}/Unicorn/bindings/python",
                "LIBUNICORN_PATH": "${workspaceFolder}/build/Release",
                "QL_WINDOWS_ARM64_SAMPLE": "${workspaceFolder}/build/guests/arm64_windows/hello.exe",
                "QL_WINDOWS_ARM64_ROOTFS": "${workspaceFolder}/Qiling/examples/rootfs/arm64_windows",
                "QL_WINDOWS_ARM64_MD_SAMPLE": "${workspaceFolder}/build/guests/arm64_windows_md/hello.exe",
                "QL_WINDOWS_ARM64_MD_ROOTFS": "${workspaceFolder}/Qiling/examples/rootfs/arm64_windows_md",
                "QL_WINDOWS_ARM64_MD_UCRT": "${workspaceFolder}/build/windows11-arm64-23h2-ucrt/ucrtbase.dll"
            }
        },
        "dependsOn": ["Build/All/Release", "Build/Windows ARM64 MD sample", "Verify/Windows ARM64 MD rootfs"],
        "dependsOrder": "sequence", "problemMatcher": []
    },
    {
        "label": "Test/Windows ARM64 MD/Debug",
        "detail": "Run the same native dynamic CRT checks against the Debug backend.",
        "type": "process", "command": "${workspaceFolder}/.venv/Scripts/python.exe",
        "args": ["-m", "unittest", "-v", "test_windows_arm64_dynamic_crt"],
        "options": {
            "cwd": "${workspaceFolder}/Qiling/tests",
            "env": {
                "ARM64EMU_WORKSPACE": "${workspaceFolder}",
                "PYTHONPATH": "${workspaceFolder}/Unicorn/bindings/python",
                "LIBUNICORN_PATH": "${workspaceFolder}/build/Debug",
                "QL_WINDOWS_ARM64_SAMPLE": "${workspaceFolder}/build/guests/arm64_windows/hello.exe",
                "QL_WINDOWS_ARM64_ROOTFS": "${workspaceFolder}/Qiling/examples/rootfs/arm64_windows",
                "QL_WINDOWS_ARM64_MD_SAMPLE": "${workspaceFolder}/build/guests/arm64_windows_md/hello.exe",
                "QL_WINDOWS_ARM64_MD_ROOTFS": "${workspaceFolder}/Qiling/examples/rootfs/arm64_windows_md",
                "QL_WINDOWS_ARM64_MD_UCRT": "${workspaceFolder}/build/windows11-arm64-23h2-ucrt/ucrtbase.dll"
            }
        },
        "dependsOn": ["Build/All/Debug", "Build/Windows ARM64 MD sample", "Verify/Windows ARM64 MD rootfs"],
        "dependsOrder": "sequence", "problemMatcher": []
    }
]
```

These objects are appended to the existing tasks array, not installed as a replacement document. Keep formatting consistent with neighboring entries. No dynamic task becomes the default build, run, or test chain.

- [x] **Step 3: Run the focused workflow check, then document usage**

```powershell
Push-Location (Join-Path $workspace 'Qiling/tests')
try {
        & $python -m unittest -v test_windows_arm64_dynamic_crt.DynamicWorkflowTests
        if ($LASTEXITCODE -ne 0) { throw 'Dynamic task or ordinary run contract failed.' }
} finally { Pop-Location }
```

Add the seven labels to the existing README task table with the meanings above. Revise the existing blanket statement that the ARM64 build always emits `/MT`: the default/static task still does; the new MD task is explicit and separate. Add this bounded usage section after the current static Windows instructions:

```markdown
## Windows ARM64 Dynamic CRT

The native C Hello World also has a separate `/MD /arch:armv8.0` build. It uses
normal CRT startup and real Windows 11 ARM64 UCRT formatting on Cortex-A72.
`Debug` selects the host Unicorn DLL; both backend configurations use the same
release-CRT `/MD` guest, not `/MDd`.

Run `Build/Windows ARM64 MD sample`, then `Setup/Windows ARM64 MD rootfs` once.
The setup requires the retained, Microsoft-signed Windows 11 23H2 UCRT
10.0.22621.7582 and the ARM64 VC runtime directory. It reuses copies of existing
ARM64 Windows system files and hives. Nothing is collected into the static
fixture. The setup script's `-System32`, `-Registry`, `-Ucrt`, and
`-VcRuntimeDirectory` options select explicit sources; `-VerifyOnly` checks the
installed fixture without requiring those source directories.

Use `Run/Windows ARM64 MD/Release` or `Run/Windows ARM64 MD/Debug` to run it, and
the matching `Test/Windows ARM64 MD/*` tasks for native initialization, formatting,
normal exit, and uncached/cold/warm acceptance. Run and test use the same native
CRT profile. Existing static and default Linux/native tasks are unchanged.

Dynamic outputs live under `build/guests/arm64_windows_md`; runtime files live
under `Qiling/examples/rootfs/arm64_windows_md`. Both are private, ignored local
artifacts. This verifies the selected C workload, not general C++, exception
unwinding, or arbitrary Windows 11 DLL compatibility.
```

Link the setup script and profile in the actual README once they exist. Document the exact required UCRT hash from Task 6, its Microsoft URL, rejection of mismatched downloads, and the local retained path. Do not distribute Microsoft binaries or hive contents. Add a concise API note: the profile is opt-in; explicit CALL overrides still replace APIs; ENTER/EXIT observers use declared prototypes and native return timing; unknown native prototypes can be observed with address hooks.

- [x] **Step 4: Commit workflows and their tests**

```powershell
git -C (Join-Path $workspace 'Qiling') diff --check
git -C (Join-Path $workspace 'Qiling') add -- tests/test_windows_arm64_dynamic_crt.py
git -C (Join-Path $workspace 'Qiling') commit --only -m 'test(windows): keep dynamic CRT workflows aligned' -- tests/test_windows_arm64_dynamic_crt.py
git -C $workspace diff --check
git -C $workspace add -- .vscode/tasks.json README.md
git -C $workspace commit --only -m 'feat: add Windows ARM64 dynamic CRT workflows' -- .vscode/tasks.json README.md
```

Check editor diagnostics for the touched task JSON and scripts. A parsed task graph must contain no duplicate labels or missing dependencies. Use the VS Code task runner for task execution if testing through the editor; do not infer a compound task's success solely from a prerequisite terminal.

### Task 10: Run Both-Backend Regression Gates and Update the Assessment

**Files:** Update [the current parity assessment](../../windows-x64-arm64-support-matrix.md), the parent Qiling gitlink, and this plan's completion record. Runtime code changes belong to their earlier task's focused test cycle, not a final cleanup sweep.

**Interfaces:** Both backend configurations must pass the full new dynamic module, the full existing static Windows ARM64 selection, and the unchanged 28-case x64 selection. Preserve its exact two wchar skips. Record actual source import/backend paths, counts, and command exit statuses. The assessment only advances claims justified by these gates.

- [x] **Step 1: Run the required suites sequentially on Release and Debug**

Use the shared input variables. The existing private x64 runner remains at `build/x64-parity/run_suite.py`; it discovers the original selection and records individual outcomes. If execution uses a new isolated workspace, bring over the existing runner/environment metadata and private fixture inputs without changing the runner's selection, then verify its workspace/import paths. Preserve the pre-run x64 summaries in the execution ledger before generating current results; do not erase previous acceptance logs.

```powershell
$previousBackend = $env:LIBUNICORN_PATH
try {
        foreach ($configuration in @('Release', 'Debug')) {
                $env:LIBUNICORN_PATH = Join-Path $workspace ('build/' + $configuration)
                & (Join-Path $workspace '.vscode/setup.ps1') -Configuration $configuration -VerifyOnly
                if ($LASTEXITCODE -ne 0) { throw "Runtime verification failed for $configuration" }
                & $python -c "import os; from pathlib import Path; import qiling, unicorn; from unicorn.unicorn_py3.unicorn import uclib; root=Path(os.environ['ARM64EMU_WORKSPACE']).resolve(); assert Path(qiling.__file__).resolve().is_relative_to(root/'Qiling'); assert Path(unicorn.__file__).resolve().is_relative_to(root/'Unicorn'); assert Path(uclib._name).resolve().samefile(Path(os.environ['LIBUNICORN_PATH'])/'unicorn.dll'); print(uclib._name)"
                if ($LASTEXITCODE -ne 0) { throw 'Unexpected imports or backend.' }
                Push-Location (Join-Path $workspace 'Qiling/tests')
                try {
                        & $python -m unittest -v test_windows_arm64_dynamic_crt
                        if ($LASTEXITCODE -ne 0) { throw "Dynamic CRT suite failed for $configuration" }
                        & $python -m unittest -v test_windows_arm64 test_pe.QLWinSingleTestHelperTests test_pe.PETest.test_pe_win_arm64_hello_static test_pe.PETest.test_pe_win_arm64_hello_static_cached
                        if ($LASTEXITCODE -ne 0) { throw "Static Windows ARM64 suite failed for $configuration" }
                } finally { Pop-Location }
                & $python (Join-Path $workspace 'build/x64-parity/run_suite.py') --configuration $configuration --timeout 90
                if ($LASTEXITCODE -ne 0) { throw "x64 suite failed for $configuration" }
                $summary = Get-Content -LiteralPath (Join-Path $workspace "build/x64-parity/$configuration/summary.json") -Raw | ConvertFrom-Json
                if ($summary.tests.Count -ne 28 -or $summary.counts.passed -ne 26 -or $summary.counts.skipped -ne 2) {
                        throw "Unexpected x64 counts for $configuration"
                }
                $skips = @($summary.tests | Where-Object status -eq 'skipped' | ForEach-Object test | Sort-Object)
                if (($skips -join ',') -ne 'test_struct.StructTestWindows.test_wchar,test_struct.StructTestWindows.test_wchar_array') {
                        throw 'The x64 skip set changed.'
                }
        }
} finally { $env:LIBUNICORN_PATH = $previousBackend }
```

Keep logs in a plan-owned ignored results directory and record their paths in the ledger. Tests must not be skipped for missing dynamic artifacts, wrong interpreter imports, absent backend DLLs, or an unfinished implementation. The external timeout is a failure boundary, not an accepted termination result. If a required gate fails, return to the narrow owning task and rerun that focused check before this final selection.

- [x] **Step 2: Verify fixture isolation and review the full scoped diff**

```powershell
& (Join-Path $workspace '.vscode/setup-windows-arm64-md.ps1') -VerifyOnly
& $python (Join-Path $workspace 'Qiling/examples/scripts/dllscollector.py') --arch arm64 --rootfs $env:QL_WINDOWS_ARM64_ROOTFS --sample $env:QL_WINDOWS_ARM64_SAMPLE --verify-only
if ($LASTEXITCODE -ne 0) { throw 'Static fixture no longer verifies.' }
git -C (Join-Path $workspace 'Qiling') diff --check
git -C $workspace diff --check
git -C (Join-Path $workspace 'Unicorn') status --short
git -C (Join-Path $workspace 'Qiling/examples/rootfs') status --short
git -C $workspace diff --submodule=log
```

Compare static sample/manifest/DLL/hive hashes with the execution-start snapshot; ensure the dynamic setup never changed those files. Caches and private registry overlays must have distinct directories. Confirm the existing five-field cache shape and no serialized eligibility state. If execution exposed a justified Unicorn defect, its separate reduced test and review must be included; otherwise Unicorn remains unchanged. Check diagnostics in all touched source and configuration files. Request the execution skill's required final code review only after these gates pass.

- [x] **Step 3: Update only current, evidence-supported parity claims**

Update the audited date/source revisions, executive summary, relevant matrix rows, current limitations, and test references. Retain separate x64/ARM64 status columns. Replace the blanket ARM64 dynamic-CRT-failing statement only after Step 1 passes. Use this bounded assessment wording:

```markdown
The ARM64 C Hello World is verified with both static `/MT` and dynamic `/MD`
linkage on Cortex-A72. The dynamic case uses Windows 11 UCRT 10.0.22621.7582,
normal CRT startup, successful required CRT initialization, native formatting,
and observed zero-status process termination. Uncached and cold/warm-cache runs
pass on both Release and Debug backends. This is one native C workload, not
general C++ or full Windows application parity.
```

For the broad dynamic-CRT capability row, use **Partial** for ARM64 with the C `/MD` workload explicitly verified and C++/other workloads unverified. Version-aware CHPE v1/v2 validation and process-local native CRT dispatch may be **Implemented** within their stated bounds. Full ARM64 unwinding remains **Missing**; ARM64EC/alternate-view execution stays **Unsupported**. Preserve x64's 26 passes, two existing skips, and documented tolerated initialization bailouts unless new evidence changes those facts within scope.

Do not add acquisition history, registry provenance, export commands, setup walkthroughs, or archived failure comparisons to this assessment. Such details belong in README/private manifests/ledger. New test counts do not imply equal workload breadth between architectures.

- [x] **Step 4: Commit integration, then completion documentation separately**

```powershell
git -C $workspace diff --check
git -C $workspace add -- Qiling docs/windows-x64-arm64-support-matrix.md
git -C $workspace commit --only -m 'feat: integrate verified Windows ARM64 dynamic CRT support' -- Qiling docs/windows-x64-arm64-support-matrix.md
git -C $workspace add -- docs/superpowers/plans/2026-09-10-windows-arm64-dynamic-crt.md docs/superpowers/specs/2026-09-10-windows-arm64-dynamic-crt-design.md
git -C $workspace commit --only -m 'docs: record completed ARM64 dynamic CRT plan and verification' -- docs/superpowers/plans/2026-09-10-windows-arm64-dynamic-crt.md docs/superpowers/specs/2026-09-10-windows-arm64-dynamic-crt-design.md
git -C $workspace status --short --branch
git -C (Join-Path $workspace 'Qiling') status --short --branch
```

Mark only completed steps, include actual verification counts and accepted review results, and retain any accurately described limitation. Check every command's exit status; a documentation commit failure does not become implicit success. No push, branch switch, unrelated cleanup, or removal of another task's ledger. After all required reviews, remove only this plan's temporary execution scratch artifacts under the execution skill's procedure; preserve committed documents and acceptance logs.

## Plan Coverage and Completion

| Approved requirement | Implementing task/gate |
| --- | --- |
| Existing C source, normal `/MD /arch:armv8.0` build, untouched `/MT` outputs | Task 2 build contract and temporary-workspace tests; Tasks 9-10 workflows/isolation. |
| Windows 11 pin, actual hashes/signatures/provenance, isolated required closure | Tasks 5-6 API-set/source-override collection and verify-only tests. |
| Correct CHPE v1/v2 sizes, bounds, native-view validation before cache | Task 1; Task 3 validated range registration. |
| Per-emulator native CRT selection by actual image, explicit overrides and real observers | Task 3 policy/observer/cleanup tests; Task 8 no-substitution audit. |
| Shared RestoreLastError and directly exercised TEB coherence | Task 4 last-error and synthetic native-state tests. |
| Required DllMain return boundary, nonzero BOOL, context and failure semantics | Task 4 synthetic success/failure/timeout tests; Task 8 complete per-module records. |
| A72, no LSE/RCpc overclaim, no MAX/Windows 10/instruction patch fallback | Task 7; actual-model assertions and bounded blocker gate in Task 8. |
| Genuine formatting body, exact output, normal main return and observed ExitProcess zero | Task 8 native instruction/read/return observations and Python CRT audit. |
| Fresh native state for uncached/cold/warm, five-field cache, no warm rewrites | Tasks 3 and 8 process-isolation/cache tests; Task 10 both-backend gate. |
| Additive normal run/test workflows with identical runtime policy | Task 9 task graph, ordinary CLI test, README. |
| Full static ARM64 and exact existing x64 outcome preservation on both backends | Task 10 mandatory selections and fixture hash checks. |
| Current-only, bounded feature-parity assessment and explicit documentation commits | Task 10 and the writing-phase commit below. |

All ten tasks and 49 steps are complete. Each task received an independent spec-compliance and code-quality review; corrective reviews and user-approved contract clarifications are recorded with their tasks above. The initial parser and CPU-feature implementers did not establish strict test-first chronology; their retrospective evidence is explicitly identified rather than presented as pre-implementation RED.

## Execution Results

The user selected Subagent-Driven Development and explicitly authorized in-place work on `master`. Parent integration commit `6764cfd` records Qiling `45e1246f9a8a527c8d3fe45291434381dfdfcc59`; Unicorn remains at `7c5db94191defc1e04a4f66f4eb1220903cba837`, unchanged. Nothing was pushed.

| Required gate | Release | Debug |
| --- | --- | --- |
| Dynamic CRT module, including uncached and cold/warm native acceptance | 50 passed | 50 passed |
| Existing Windows ARM64 selection, including real static `/MT` acceptance | 115 passed | 115 passed |
| Original x64 selection | 26 passed, 2 existing wchar skips | 26 passed, 2 existing wchar skips |

All selections completed with zero failures, errors, timeouts, new skips, or expected-failure substitutions. Both actual local source imports and backend DLL paths were verified. Native acceptance proves UCRT formatting instructions and format-string reads, formatter return14, main return0, observed ExitProcess0, successful required UCRT/VC initialization, and no Python CRT substitution. Five DLL cache entries are created cold and restored warm without rewriting payloads.

All 3,227 static snapshot file hashes remained unchanged; 34 x64 DLLs and all six recorded native-registry hive hashes also matched. Dynamic and static fixture verification passed. Installed-file verification is not independent authentication of provenance annotations, as clarified in Task6.

Detailed logs and the corrected aggregate summary remain in the ignored local `build/windows-arm64-md-acceptance` directory, with per-backend dynamic/static/x64 logs and preserved pre-run baselines. The current user-facing assessment is [docs/windows-x64-arm64-support-matrix.md](../../windows-x64-arm64-support-matrix.md). Complete C `/MD` acceptance does not imply broad C++, full ARM64 unwinding, ARM64EC guest, alternate-view, or arbitrary Windows application compatibility.

This completion record received its own documentation commit, `658390b`, separate from runtime/integration commits. The independent broad whole-change review by GPT-5.4 approved the full parent and Qiling changes with no Critical, Important, or Minor findings. No final fix wave was required. The corrected six-hive evidence count was accepted against the retained summary and individual hash verification.

Implementation and review are complete. Keep the local commits and acceptance logs; remove only this plan's temporary execution scratch under the SDD finishing procedure. Do not redispatch completed tasks after a context resume.