# Windows ARM64 PE Emulation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Run an MSVC `/MT` Windows ARM64 Hello World through normal CRT startup, real static `printf`, and normal process termination on Windows x64 using Qiling and the local Unicorn backend.

**Architecture:** Extend the shared Qiling Windows runtime, PE loader, API hooks, and Windows DLL collection workflow. Keep architecture differences in their existing owning abstractions. Fix Unicorn only for reproduced backend defects; a compatible real ARM64 Windows rootfs is a prerequisite for end-to-end completion.

**Tech Stack:** Windows x64, PowerShell 7, x64 Python 3.13, MSVC ARM64 cross-tools, Windows SDK, Qiling, pefile, Unicorn, unittest, CMake/CTest.

## Global Constraints

- Run a native Windows ARM64 console PE executable on the Windows x64 host through the existing Qiling framework and the local Unicorn backend.
- Use a statically linked release CRT (`/MT`), not `/MD` or `/MTd`.
- Both Release and Debug refer to the host Unicorn backend configurations; both run the same `/MT` guest executable.
- Extend the existing Qiling Windows backend instead of creating a separate ARM64 OS backend or a standalone Unicorn PE runner.
- Use the same real-Windows-DLL rootfs model as existing x86/x64 emulation.
- Changes in both Qiling and Unicorn are allowed when required by this workload.
- No binary patching, custom entry-point bypass, synthetic DLL substitute, replacement `printf`, or ignored required failure is permitted for acceptance.
- Keep current default native and Linux tasks usable without Windows DLLs.
- Do not commit or redistribute collected Microsoft system DLLs in source control.
- Out of scope: GUI, drivers, .NET, ARM64EC execution, switching an Arm64X image to its alternate architecture, full exception unwinding, and general multithreaded application compatibility. The documented native ARM64 default view of an AA64 Arm64X system DLL is in scope.
- Preserve existing public interfaces and architecture-neutral behavior unless a focused test requires changing them.
- Implementation execution requires a separate user choice after this plan. The design-document commit does not authorize source commits, new branches, publishing, or gitlink updates.

**Approved specification:** `docs/superpowers/specs/2026-09-09-windows-arm64-pe-emulation-design.md` (initial document commit `d1894b4`).

**Execution status (2026-09-09):** Tasks 1-10 are complete for the approved /MT milestone. The real sample passes normal and cold/warm-cache execution on Release and Debug with genuine CRT startup/printf, exact Hello World output, and exit status zero. The final Debug command passed 109 checks; the corrected Release VS Code suite and existing native CTest, CPU-model, and ARM64 Linux regressions passed. Dedicated build/setup/verify/run/test tasks are available, all blocking review findings are resolved, and no Unicorn source changes were required. The strict static-CRT manifest contains ntdll, kernelbase, and kernel32; dynamic CRT and .NET remain unsupported. Full legacy x86/x64 Windows fixture suites and elevated live registry collection were not run; focused shared-path regressions passed. Source changes remain uncommitted on master by user instruction. Detailed executed-task evidence and nonblocking review notes are retained in the ignored plan-specific progress ledger.

---

## Execution Rules

Resume clarification approved by the user's request to continue after acquiring
the real image: replace blanket CHPE/Arm64X rejection with tested validation of
the native ARM64 default image view. Continue rejecting wrong machines,
malformed metadata, and alternate-architecture execution. Required preloads
must match the workload: an ARM64 native console program must not unconditionally
load the .NET shim mscoree.dll. If the executable imports it or has a CLR header,
report the unsupported managed dependency instead of silently omitting it.
This clarification supersedes the earlier blanket-rejection tests and preload
assumption in Task 2; it does not permit binary patching or mixed-mode execution.

Run each focused test immediately after its associated edit. A failed test must fail for the intended behavior, not an unrelated missing fixture or import. Keep temporary unit-test data separate from the real-DLL acceptance rootfs. Mock filesystem dependencies only in unit tests; never use those mocks in the end-to-end test.

Tasks 1 and 2 are the feasibility checkpoint. If no compatible Windows ARM64 DLL/hive source is available, report the missing prerequisite and obtain a source or an explicit decision to proceed with partial work. Do not mark the feature complete, choose synthetic DLLs, or add ARM64X support as an implicit workaround.

Each task ends with focused verification and a diff review. Make commits only if separately authorized, in the repository that owns the changes. Do not commit collected data or update parent gitlinks to uncommitted/unpublished submodule work.

## File Map

| File | Responsibility |
| --- | --- |
| `Qiling/examples/src/windows/hello.c` | Reuse the existing sample; make it MSVC-portable and retain a genuine formatted `printf` call. |
| `.vscode/build-windows-arm64.ps1` (new) | Build the single `/MT` guest fixture and record compiler/SDK inputs under ignored `build/`. |
| `Qiling/examples/scripts/dllscollector.bat` | Preserve legacy live x86/x64 collection, delegate shared copy logic to the common collector. |
| `Qiling/examples/scripts/dllscollector.py` (new) | Common offline collection/inspection for architecture-specific Windows rootfs directories. |
| `Qiling/qiling/cc/arm.py` | Windows ARM64 scalar calling convention and aligned argument reservation. |
| `Qiling/qiling/os/windows/windows.py` | ARM64 calling-convention selection, architecture-specific initialization, API failure reporting. |
| `Qiling/qiling/os/windows/thread.py` | ARM64 thread registers, complete CPU context, TEB association, return sentinel. |
| `Qiling/qiling/loader/pe.py` | Reusable image validation, ARM64 process setup, shared loading, imports, metadata, initialization failures. |
| `Qiling/qiling/os/windows/structs.py` | Only verified field/layout adjustments required by the ARM64 workload. |
| `Qiling/qiling/os/windows/dlls/kernel32/processthreadsapi.py` | Guest exit status and any demonstrated startup API defects. |
| `Qiling/qiling/os/windows/dlls/kernel32/sysinfoapi.py` | ARM64 processor identity when the actual CRT path requests it. |
| `Qiling/qiling/os/windows/dlls/ntdll.py` | ARM64 function-table entry sizing; guard unsupported unwind paths. |
| `Qiling/tests/test_windows_arm64.py` (new) | Focused ABI, state, loader, collection, API, and fixture tests with shared local helpers. |
| `Qiling/tests/test_pe.py` | Add the real ARM64 `/MT` executable acceptance test beside existing PE integration tests. |
| `Unicorn/tests/unit/test_arm64.c` | Reduced native regressions only when a backend defect is demonstrated. |
| `Unicorn/qemu/target/arm/unicorn_aarch64.c` | Conditional register/context/backend-interface fixes owned here. |
| `Unicorn/qemu/target/arm/translate-a64.c` | Conditional instruction-translation fixes owned here; do not edit speculatively. |
| `.vscode/tasks.json`, `README.md` | Explicit Windows ARM64 build/run/test tasks and supported-workload/setup documentation. |

Do not split or reorganize existing large modules as part of this milestone. The new test module provides one home for fixture-independent ARM64 Windows tests; reuse existing PE integration helpers rather than adding a second runner framework.

## Test Environment

PowerShell commands below run from the superproject root unless a task states otherwise. Establish the following session variables before Python/native checks:

```powershell
$workspaceRoot = (Get-Location).Path
$python = Join-Path $workspaceRoot '.venv/Scripts/python.exe'
$cmakeDirectory = "$env:ProgramFiles/Microsoft Visual Studio/2022/Community/Common7/IDE/CommonExtensions/Microsoft/CMake/CMake/bin"
$cmake = Join-Path $cmakeDirectory 'cmake.exe'
$ctest = Join-Path $cmakeDirectory 'ctest.exe'
$env:PYTHONPATH = Join-Path $workspaceRoot 'Unicorn/bindings/python'
$env:LIBUNICORN_PATH = Join-Path $workspaceRoot 'build/Release'
$env:QL_WINDOWS_ARM64_SAMPLE = Join-Path $workspaceRoot 'build/guests/arm64_windows/hello.exe'
```

`QL_WINDOWS_ARM64_ROOTFS` is an absolute path to the real rootfs validated in Task 2. The user selected the analogous x86/x64 location: default it explicitly to `Qiling/examples/rootfs/arm64_windows` under the workspace. It has no silent fallback to the host System32 directory. `QL_WINDOWS_ARM64_SOURCE` and `QL_WINDOWS_ARM64_REGISTRY` identify user-provided source directories during collection. Missing source values or files in explicit collection/integration commands are errors that name the prerequisite.

Use the existing `./.vscode/setup.ps1 -Configuration Release -VerifyOnly` check to verify imports and the actual local DLL. If prerequisites are absent, use the existing build/setup tasks rather than altering package dependency pins.

For module-qualified tests, change to `Qiling/tests` using `Push-Location`, invoke the absolute `$python` path, and restore the directory using `Pop-Location`. Keep commands separate and inspect each exit status.

## Task 1: Build and Prove the Static-CRT Fixture

**Files:** Modify `Qiling/examples/src/windows/hello.c`; create `.vscode/build-windows-arm64.ps1` and `Qiling/tests/test_windows_arm64.py`.

**Interfaces:** The build script accepts optional `-VisualStudioRoot` and `-WindowsSdkVersion`, returns nonzero on failure, and emits `hello.exe`, `hello.map`, PDB/object files, and `build.json` under `build/guests/arm64_windows/`. Tests read `QL_WINDOWS_ARM64_SAMPLE`. Define `map_symbol_rva(map_path: Path, symbol: str, image_base: int) -> int` in the test module for later integration assertions.

- [x] **Write the fixture-format and CRT-linkage test.** Add `WindowsArm64FixtureTests.test_static_crt_fixture` and the map helper below. Parse the real output with pefile, require machine `0xAA64`, PE32+ magic `0x20B`, console subsystem `3`, and entry point equal to the map's `mainCRTStartup` RVA. Require `main` and `printf` symbols and reject dynamic CRT DLL imports.

```python
def map_symbol_rva(map_path: Path, symbol: str, image_base: int) -> int:
    for line in map_path.read_text(encoding='utf-8', errors='replace').splitlines():
        fields = line.split()
        if len(fields) >= 3 and ':' in fields[0] and fields[1] == symbol:
            return int(fields[2], 16) - image_base
    raise AssertionError(f'{map_path}: missing map symbol {symbol}')

def test_static_crt_fixture(self):
    sample = Path(os.environ['QL_WINDOWS_ARM64_SAMPLE'])
    image = pefile.PE(str(sample))
    self.addCleanup(image.close)
    self.assertEqual(image.FILE_HEADER.Machine, 0xAA64)
    self.assertEqual(image.OPTIONAL_HEADER.Magic, 0x20B)
    self.assertEqual(image.OPTIONAL_HEADER.Subsystem, 3)
    image_base = image.OPTIONAL_HEADER.ImageBase
    startup = map_symbol_rva(sample.with_suffix('.map'), 'mainCRTStartup', image_base)
    self.assertEqual(image.OPTIONAL_HEADER.AddressOfEntryPoint, startup)
    for symbol in ('main', 'printf'):
        self.assertGreater(map_symbol_rva(sample.with_suffix('.map'), symbol, image_base), 0)
    imports = [entry.dll.decode().casefold()
               for entry in getattr(image, 'DIRECTORY_ENTRY_IMPORT', ())]
    self.assertFalse(any(name.startswith(('ucrtbase', 'vcruntime', 'msvcr', 'api-ms-win-crt-'))
                         for name in imports), imports)
```

- [x] **Run the fixture test before building.** Run `& $python -m unittest -v test_windows_arm64.WindowsArm64FixtureTests` from `Qiling/tests`; expect a missing guest fixture, not a passing skip.
- [x] **Make the existing sample portable and retain `printf`.** Replace the unused POSIX/stdlib/string includes and unused arguments with this complete sample. The volatile function pointer prevents folding the output into `puts`.

```c
#include <stdio.h>

int main(void)
{
    int (*volatile print_message)(const char *, ...) = printf;
    int result = print_message("%s\n", "Hello, World!");

    return result < 0 ? 1 : 0;
}
```

- [x] **Implement the build script using the installed cross-tools.** Follow the strict-mode/error handling of `.vscode/setup.ps1`. Discover the highest installed numeric MSVC version with `bin/Hostx64/arm64/cl.exe` and matching `lib/arm64/libcmt.lib`; select an SDK with both ARM64 UCRT and UM libraries. Validate each include/library directory before invoking the compiler. Do not use `/ENTRY`, `/NODEFAULTLIB`, `/MD`, `/MTd`, guest binary patches, or source generation through shell text tricks.

```powershell
$compilerArguments = @(
    '/nologo', '/TC', '/W4', '/MT', '/Od', '/Ob0', '/GL-', '/Zi',
    "/I$toolsetDirectory/include",
    "/I$sdkDirectory/Include/$sdkVersion/ucrt",
    "/I$sdkDirectory/Include/$sdkVersion/shared",
    "/I$sdkDirectory/Include/$sdkVersion/um",
    "/Fo$outputDirectory/hello.obj",
    "/Fd$outputDirectory/hello-compiler.pdb",
    "/Fe$outputDirectory/hello.exe",
    "$workspaceRoot/Qiling/examples/src/windows/hello.c",
    '/link', '/MACHINE:ARM64', '/SUBSYSTEM:CONSOLE', '/INCREMENTAL:NO',
    '/DEBUG:FULL', '/OPT:NOICF', "/MAP:$outputDirectory/hello.map",
    "/PDB:$outputDirectory/hello.pdb",
    "/LIBPATH:$toolsetDirectory/lib/arm64",
    "/LIBPATH:$sdkDirectory/Lib/$sdkVersion/ucrt/arm64",
    "/LIBPATH:$sdkDirectory/Lib/$sdkVersion/um/arm64"
)
& $compiler @compilerArguments
if ($LASTEXITCODE -ne 0) { throw 'Building the ARM64 /MT sample failed.' }
```

The script defines `$workspaceRoot` from `$PSScriptRoot`, `$outputDirectory` as the ignored guest output directory, `$toolsetDirectory` and `$sdkDirectory` from validated installations, `$sdkVersion` from validated SDK input/discovery, and `$compiler` as the cross-compiler's absolute path. Prepend its directory to PATH only within a `try/finally` that restores the original value. Build the manifest with `ConvertTo-Json`, recording full arguments, compiler/SDK versions, and SHA-256 of the source and EXE. Generated manifest writing is normal build output, not manual code editing.

- [x] **Build and rerun the same fixture test.** Run `& ./.vscode/build-windows-arm64.ps1`, then the fixture test. Expected: the real sample exists, the test passes, the map shows normal CRT entry and static `printf`. Inspect its import and TLS directories and record any TLS initialization requirement for Task 5. Do not run the ARM64 EXE directly on the x64 host.
- [x] **Review the fixture-only diff.** No runtime changes belong in this task. A missing compiler/SDK component is a prerequisite error, not evidence of an emulator defect.

## Task 2: Share Windows Collection and Validate a Real ARM64 Rootfs

**Files:** Create `Qiling/examples/scripts/dllscollector.py`; modify the existing collector batch file, `Qiling/qiling/loader/pe.py`, and `Qiling/tests/test_windows_arm64.py`.

**Interfaces:** Define `validate_pe_architecture(image: pefile.PE, expected_arch: QL_ARCH, path: str) -> None` in the shared PE module. Define `collect_windows_files(architecture: str, system32: Path, registry: Path, rootfs: Path) -> dict` in the Python collector. Its CLI accepts `--arch {x86,x8664,arm64}`, `--system32`, `--registry`, `--rootfs`, `--sample`, and `--verify-only`; failures exit nonzero. Success writes/validates `windows-manifest.json` in the rootfs, without writing into source-controlled fixture data.

- [x] **Write image-validation tests first.** Add `WindowsArm64LoaderTests.test_rejects_wrong_machine` using the actual ARM64 fixture and a header-only test copy with the machine field changed to `0x8664`, `0xA641`, and `0xA64E`. Unit fixture edits may use pefile's structured write API and `TemporaryDirectory`; never modify the acceptance EXE.

```python
def test_rejects_wrong_machine(self):
    sample = Path(os.environ['QL_WINDOWS_ARM64_SAMPLE'])
    for machine in (0x8664, 0xA641, 0xA64E):
        with self.subTest(machine=machine):
            image = pefile.PE(str(sample))
            self.addCleanup(image.close)
            image.FILE_HEADER.Machine = machine
            with self.assertRaisesRegex(QlErrorArch, 'ARM64'):
                validate_pe_architecture(image, QL_ARCH.ARM64, str(sample))
```

- [x] **Run that one test red, then implement validation.** Compare machine and optional-header format, parse load-config metadata, and reject hybrid execution requirements. The minimum machine check is:

```python
expected_machine = {
    QL_ARCH.X86: 0x014C,
    QL_ARCH.X8664: 0x8664,
    QL_ARCH.ARM64: 0xAA64,
}[expected_arch]
if image.FILE_HEADER.Machine != expected_machine:
    raise QlErrorArch(
        f'{path}: machine {image.FILE_HEADER.Machine:#06x}; '
        f'expected {expected_arch.name} ({expected_machine:#06x})'
    )
if expected_arch == QL_ARCH.ARM64 and image.OPTIONAL_HEADER.Magic != 0x20B:
    raise QlErrorArch(f'{path}: ARM64 requires PE32+')
```

Add separate tests for a conventional ARM64 image, nonzero CHPE metadata, and ARM64X dynamic-relocation metadata even when the outer machine is ARM64. Use pefile's load-config/dynamic-relocation facilities where available. An unparsed nonempty dynamic-relocation table must fail with an explicit unsupported-metadata error until inspected; do not label every dynamic relocation as ARM64X or silently approve it. Do not add hybrid execution support in this task.

- [x] **Rerun image validation before editing collection.** Expected: conventional ARM64 accepted; wrong machines and unsupported hybrid metadata rejected with a path and reason.
- [x] **Add collector tests before moving copy logic.** Use temporary source/target directories and a patched PE inspection boundary for copy-only tests. Test architecture-directory selection, required-file absence, preservation of source data, metadata/hash output, and missing environment/CLI inputs. Real DLL validation is tested separately, not replaced by the copy mocks.

```python
def test_missing_system32_is_an_error(self):
    with tempfile.TemporaryDirectory() as temporary:
        base = Path(temporary)
        with self.assertRaisesRegex(FileNotFoundError, 'System32'):
            collect_windows_files('arm64', base / 'absent', base / 'registry', base / 'rootfs')
```

- [x] **Run collector tests red, then extract shared collection behavior.** Put the existing DLL lists in one common core plus architecture-specific additions. Preserve existing x86/x64 filenames and the legacy batch script's special extra-file handling. Keep live registry saving in the explicit legacy batch path; the new offline path never requires elevation. Copy with `shutil.copy2`, canonicalize filename lookup case-insensitively, and retain the standard Windows directory/registry layout.

```python
required_hives = ('SYSTEM', 'SECURITY', 'SOFTWARE', 'HARDWARE', 'SAM', 'NTUSER.DAT')
system_directory = rootfs / 'Windows' / 'System32'
registry_directory = rootfs / 'Windows' / 'registry'
for directory in (system_directory, registry_directory, rootfs / 'Windows' / 'Temp'):
    directory.mkdir(parents=True, exist_ok=True)
for hive_name in required_hives:
    source = registry / hive_name
    if not source.is_file():
        raise FileNotFoundError(f'Missing Windows registry hive: {source}')
    shutil.copy2(source, registry_directory / hive_name)
```

Validate sources before copying, reject a destination resolving to its own source, and fail rather than overwrite a different existing file without an explicit overwrite option. Hash with `hashlib.file_digest`, serialize JSON with `json.dump`, and inspect file versions through pefile. The manifest records machine metadata, versions, hashes, source Windows build, required DLLs, and required hives; it must not contain registry contents. Verify existing manifest hashes on `--verify-only`.

- [ ] **Run collector tests and validate the real dependency set.** The following command requires user-provided absolute source and destination paths in the documented variables; first reject missing variables in the CLI.

```powershell
& $python ./Qiling/examples/scripts/dllscollector.py --arch arm64 --system32 $env:QL_WINDOWS_ARM64_SOURCE --registry $env:QL_WINDOWS_ARM64_REGISTRY --rootfs $env:QL_WINDOWS_ARM64_ROOTFS --sample $env:QL_WINDOWS_ARM64_SAMPLE
```

Inspect the fixture's direct imports, recursive nonvirtual dependencies, forwarder targets, and the loader's existing preloads (`ntdll`, `kernelbase`, `kernel32`, `mscoree`, `ucrtbase`). API-set contracts are not mandatory physical DLL filenames: check their resolution against the selected real DLL exports, reusing Qiling's existing redirection model. Do not remove a preload merely to hide an incompatible dependency.

- [ ] **Close the feasibility gate.** Record the exact source build and successful validation, or stop with the missing file/source/hybrid-format blocker. Do not invent a working ARM64 rootfs or use x64 DLLs. Obtain user direction before proceeding with partial runtime work when this gate is blocked.

## Task 3: Add the Windows ARM64 Scalar ABI

**Files:** Modify `Qiling/qiling/cc/arm.py`, `Qiling/qiling/os/windows/windows.py`, and `Qiling/tests/test_windows_arm64.py`.

**Interfaces:** Add `arm.ms64(aarch64)` implementing the existing QlCC API. `QlOsWindows.fcall_select(cc)` continues to accept the existing STDCALL/CDECL/MS64 identifiers; on ARM64 each selects the same ARM64 function-call object.

- [ ] **Define a fixture-independent ABI test helper.** In `WindowsArm64AbiTests.setUp`, instantiate `Qiling(code=bytes.fromhex('1f2003d5'), archtype=QL_ARCH.ARM64, ostype=QL_OS.LINUX, verbose=QL_VERBOSE.OFF)` solely to obtain a real ARM64 architecture/memory object, then create `arm.ms64(ql.arch)`. These tests do not run Linux code or use a Windows rootfs.
- [ ] **Add and run the alignment test red.** Set SP to a mapped aligned stack address from that instance before testing.

```python
def test_odd_stack_argument_count_keeps_alignment(self):
    self.ql.arch.regs.arch_sp &= ~0xF
    original_sp = self.ql.arch.regs.arch_sp
    self.cc.reserve(9)
    self.cc.setRawParam(8, 0x123456789ABCDEF0)
    self.assertEqual(self.ql.arch.regs.arch_sp, original_sp - 16)
    self.assertEqual(self.ql.arch.stack_read(0), 0x123456789ABCDEF0)
    self.assertEqual(self.ql.arch.regs.arch_sp % 16, 0)
```

- [ ] **Implement only the Windows-specific reservation difference.** Keep generic AArch64 Linux behavior unchanged.

```python
class ms64(aarch64):
    def reserve(self, nslots: int) -> None:
        assert 0 <= nslots <= len(self._argregs), 'too many slots'
        assert self.arch.regs.arch_sp % 16 == 0, 'unaligned ARM64 stack'
        stack_slots = self._argregs[:nslots].count(None)
        self.arch.regs.arch_sp -= (stack_slots * self._asize + 15) & ~15
```

- [ ] **Rerun alignment, then add register/return tests.** Test slots 0-7 against X0-X7 with values exceeding 32 bits; slots 8-10 at SP offsets 0/8/16; a 32-bit parameter mask; return value in X0; LR as return address; no x64 shadow space; no SP change when unwinding an intercepted API call because the guest caller owns its frame. Use existing `QlFunctionCall.readParams`, `writeParams`, and `call_native` for an integration-level ABI check.

```python
def test_api_return_uses_lr_without_popping_guest_stack(self):
    original_sp = self.ql.arch.regs.arch_sp
    self.cc.setReturnAddress(0x1234567890)
    self.cc.setReturnValue(0xFEDCBA9876543210)
    self.assertEqual(self.cc.unwind(9), 0x1234567890)
    self.assertEqual(self.ql.arch.regs.x0, 0xFEDCBA9876543210)
    self.assertEqual(self.ql.arch.regs.arch_sp, original_sp)
```

- [ ] **Wire the ARM64 selector after a focused selector test.** Import `arm` beside `intel` and take an early ARM64 branch inside the existing selector factory, retaining x86/x64 behavior.

```python
if atype == QL_ARCH.ARM64:
    arm64_fcall = QlFunctionCall(ql, arm.ms64(ql.arch))
    return lambda cc: arm64_fcall
```

- [ ] **Run `WindowsArm64AbiTests` and review the diff.** Include x86 CDECL/STDCALL and x64 MS64 selector regressions using the existing QlFunctionCall contract. Do not claim complete aggregate/floating-point hook ABI support; native static-CRT variadic calls remain guest execution.

## Task 4: Initialize ARM64 Windows Process and Thread State

**Files:** Modify Windows runtime/thread modules, `Qiling/qiling/loader/pe.py`, and the focused test module. Modify `structs.py` only for a demonstrated layout mismatch.

**Interfaces:** Retain `Process.init_teb()` and `QlWindowsThread.create(ql: Qiling, stack_size: int, func_addr: int, func_params: int, status: THREAD_STATUS) -> QlWindowsThread`. Add `QlWindowsThread.init_teb(address: int, stack_base: int, stack_limit: int, peb_address: int)` returning the existing `make_teb(64)` volatile view; store the address as `thread.teb_address`. Use this helper for ARM64 main and created threads only.

- [ ] **Add a Windows-state unit fixture and run it red.** Construct ARM64 Windows shellcode with a temporary rootfs and patch only `Process.load_dll` to avoid external DLL files. This is a unit fixture, never the acceptance runner. Expect the existing missing selector/GDT/stack-register assumptions to be exposed until fixed.

```python
with tempfile.TemporaryDirectory() as rootfs:
    with patch.object(Process, 'load_dll', return_value=0):
        ql = Qiling(code=bytes.fromhex('1f2003d5'), rootfs=rootfs,
                    archtype=QL_ARCH.ARM64, ostype=QL_OS.WINDOWS,
                    verbose=QL_VERBOSE.OFF)
    teb_address = ql.arch.regs.x18
    self.assertEqual(ql.mem.read_ptr(teb_address + 0x30), teb_address)
    self.assertEqual(ql.mem.read_ptr(teb_address + 0x60), ql.loader.TEB.PebAddress)
    self.assertEqual(ql.arch.regs.arch_sp % 16, 0)
    self.assertEqual((ql.arch.regs.cpacr_el1 >> 20) & 3, 3)
```

- [ ] **Skip x86-only segment setup on ARM64 and rerun the same fixture.** Use `ql.arch.enable_vfp()`, initialize FPCR/FPSR consistently with the documented Windows default, and do not instantiate `GDTManager` on ARM64. Keep the existing x86 branch unchanged.

```python
if self.ql.arch.type == QL_ARCH.ARM64:
    self.ql.arch.enable_vfp()
    self.ql.arch.regs.fpcr = 0
    self.ql.arch.regs.fpsr = 0
else:
    self.__setup_gdt()
```

- [ ] **Initialize ARM64 process structures and stack through the PE loader.** Allocate an aligned ARM64 process-structure region from the existing Windows heap, with room for a full TEB reservation before the PEB. Do not place the PEB immediately after the currently abbreviated TEB class where later TEB fields could overlap it. Reserve at least `0x2000` bytes for the ARM64 TEB within a `0x10000` process-structure allocation; check the selected guest build's used offsets. Retain existing FS/GS placement for x86/x64.

```python
allocation = self.ql.os.heap.alloc(0x10000 + 15)
self.structure_last_addr = self.ql.mem.align_up(allocation, 16)
top_of_stack &= ~0xF
self.ql.arch.regs.sp = top_of_stack
self.ql.arch.regs.x29 = 0
```

The ARM64 `init_teb` helper sets StackBase/StackLimit, TebAddress, PebAddress, ProcessID, and ThreadID using the shared structure. Set X18 to the resulting address; do not use Linux TPIDR_EL0 as the Windows TEB pointer. Initialize the main thread's address after loader setup. Apply the same stack-register selection to both PE and shellcode branches to avoid leaving the unit fixture on a different initialization path.

- [ ] **Add ARM64 thread-start/context tests and run them red.** Assert X0 is the argument, PC is the entry, SP is 16-byte aligned, LR is `thread_ret_addr`, X18 is a distinct TEB sharing the PEB, and the creating thread's registers are unchanged. Test round-trip preservation of a 64-bit X0 value and all 128 bits of Q8.
- [ ] **Implement ARM64 thread creation with complete Unicorn contexts.** The existing register dictionaries contain overlapping X/W and Q/D/S aliases; changing only one key can be undone when later aliases are restored. Use native `context_save/context_restore` for ARM64 creation/suspend/resume while preserving existing x86/x64 paths.

```python
caller_context = ql.arch.uc.context_save()
try:
    ql.arch.regs.x0 = func_params
    ql.arch.regs.pc = func_addr
    ql.arch.regs.sp = new_stack & ~0xF
    ql.arch.regs.x29 = 0
    ql.arch.regs.lr = os.thread_manager.thread_ret_addr
    ql.arch.regs.x18 = thread.teb_address
    thread.saved_context = ql.arch.uc.context_save()
finally:
    ql.arch.uc.context_restore(caller_context)
```

Allocate/initialize `thread.teb_address` with the helper before staging registers. Write an aligned ARM64 sentinel using `bytes.fromhex('1f2003d5')` instead of x86 NOPs. The scheduler must stop emulation when the returning thread is terminated and no runnable thread remains; it must not fall through into sentinel bytes indefinitely. Keep general synchronization/scheduling expansion outside scope.

- [ ] **Run `WindowsArm64StateTests` plus ABI tests.** Test canonical TEB offsets `0x30`, `0x40`, `0x48`, `0x58`, and `0x60` for the fields actually consumed, and preserve matching x64 layout behavior. Inspect only failures local to these initialization paths before advancing.

## Task 5: Validate Shared Loading, Imports, and Startup Failures

**Files:** Modify `Qiling/qiling/loader/pe.py`, `Qiling/qiling/os/windows/windows.py`, and the focused tests.

**Interfaces:** Reuse Task 2's `validate_pe_architecture`; preserve `Process.load_dll`, `init_imports`, `resolve_forwarded_exports`, and `QlLoaderPE.load`. ARM64 failures use existing Qiling exception classes with path/symbol/address context.

- [ ] **Write the cached-DLL rejection test before wiring validation.** Patch `QlPeCache.restore` to raise if reached, supply an AMD64 test DLL to an ARM64 load, and require `QlErrorArch` first. Add the equivalent fresh-load and main-image cases. Use structured header copies in a temporary rootfs, not hand-built executable images.

```python
with patch.object(QlPeCache, 'restore', side_effect=AssertionError('cache used before validation')):
    with self.assertRaisesRegex(QlErrorArch, 'ARM64'):
        ql.loader.load_dll('wrong_machine.dll')
```

- [ ] **Run the rejection test red, validate before cache lookup, and rerun.** Parse headers from the real file before accepting cached bytes. Reuse that PE object on the uncached path. Restore per-process function metadata and perform required ARM64 DLL initialization even when mapped image bytes come from a cache; caching must not reuse a prior process's initialization state. Save and restore ARM64 DLL-call state with complete native CPU contexts, avoiding the register-alias restore problem covered in Task 4. This cache check protects architecture correctness, not untrusted pickle safety; do not expand the cache format/security scope.
- [ ] **Add missing-file/import/API diagnostic tests before changing behavior.** Cover absent required DLLs, absent named exports, absent ordinals, failed API-set redirection, and forwarded exports whose target loads later. Assert the error contains both the importing module and requested symbol. An unknown API that is actually called must raise with DLL/name/guest address on ARM64, independent of a permissive debug setting.

```python
with self.assertRaisesRegex(QlErrorSyscallNotFound, r'kernel32.*MissingApi'):
    ql.os.hook_winapi(ql, missing_api_address, 4)
```

Set `ql.loader.import_symbols[missing_api_address]` to a real-format entry with `name=b'MissingApi'`, `ordinal=1`, and `dll='kernel32'` in the test setup. Test x86/x64 existing policies separately; do not make strictness a global behavioral change.

- [ ] **Run the diagnostic tests red, then fix the shared paths narrowly.** Preserve unresolved forwarders for retry after their target arrives; do not discard them permanently. ARM64 required imports must fail after resolution is exhausted, not before legitimate deferred targets can load. Use the existing API-set model; never require an API-set name to exist as a physical DLL merely because it appears in the import table.

```python
if self.ql.arch.type == QL_ARCH.ARM64 and not dll_base:
    raise QlErrorFileNotFound(f'{self.path}: required DLL {dll_name} could not be loaded')
```

Propagate applicable ARM64 DLL-initialization CPU failures after restoring the caller context instead of logging and proceeding. Include module/entry point and preserve the original exception as the cause. Retain explicit existing initialization policies until a test establishes a necessary architecture-scoped change; never add a blanket DllMain bypass.

- [ ] **Exercise relocation and startup metadata with real parser output.** Force the sample off its preferred base by reserving that range in a unit fixture; assert a recorded DIR64 relocation becomes `original_value + load_delta` and imported function addresses point at the resolved guest export. Do not infer support from a load that happened at its preferred address.

```python
self.assertEqual(ql.mem.read_ptr(actual_base + relocation_rva), original_value + load_delta)
self.assertEqual(ql.mem.read_ptr(iat_address), resolved_export_address)
```

Derive `relocation_rva`, `original_value`, `iat_address`, and `resolved_export_address` from pefile's actual relocation/import data in the fixture setup. If Task 1 reports a nonempty TLS directory, add focused tests for its initial template, zero-fill, TLS index, and callback order before enabling its execution. Reuse QlFunctionCall for required callbacks with `(image_base, DLL_PROCESS_ATTACH, 0)` and preserve the calling context. Empty TLS directories require no new TLS loader subsystem. A needed general exception-dispatch path remains a scope decision, not an ignored startup failure.

- [ ] **Run `WindowsArm64LoaderTests` plus state tests.** Real initialization behavior is additionally checked by the unmocked Task 9 integration test. Run it once at this point to capture the next actual failure; do not treat missing APIs as a reason to reopen unrelated loader architecture.

## Task 6: Handle ARM64 Function-Table Metadata Without an Unwinder

**Files:** Modify `Qiling/qiling/loader/pe.py`, `Qiling/qiling/os/windows/dlls/ntdll.py`, and focused tests.

**Interfaces:** Add `Process.runtime_function_entry_size() -> int` returning 8 for ARM64 and 12 for AMD64. Preserve the existing `lookup_function_entry(base_addr, control_pc)` return contract. Represent ARM64 records with the existing `.struct.BeginAddress`/`.struct.EndAddress` consumer shape, plus UnwindData, without changing x64 record objects.

- [ ] **Write boundary/size tests red.** Use a temporary PE data fixture containing an ARM64 packed record at RVA `0x1000`, length four instructions, and a full-xdata record at `0x1100`, length eight instructions. Check start inclusion, end exclusion, and entry addresses separated by 8 bytes. Include packed flag 2, reserved flag 3, truncated data, and unsupported xdata version cases.

```python
packed_unwind_data = (4 << 2) | 1
self.assertEqual(((packed_unwind_data >> 2) & 0x7FF) * 4, 16)
self.assertEqual(loader.runtime_function_entry_size(), 8)
self.assertEqual(loader.lookup_function_entry(base_address, base_address + 0x100F)[0], 0)
self.assertEqual(loader.lookup_function_entry(base_address, base_address + 0x1010), (None, None))
```

- [ ] **Parse the ARM64 directory using structured binary APIs.** Use pefile's ARM64 parser when it supplies the required fields correctly; otherwise use `struct.Struct('<II')` for the documented fixed-width records within the existing PE module. Import it with an explicit alias to avoid colliding with the Windows structure module imported there. Validate directory length, bounds, record flags, and xdata header version before calculating an end address.

```python
flag = unwind_data & 3
if flag in (1, 2):
    function_size = ((unwind_data >> 2) & 0x7FF) * 4
elif flag == 0:
    header_bytes = image.get_data(unwind_data & ~3, 4)
    if len(header_bytes) != 4:
        raise QlErrorArch('Truncated ARM64 xdata header')
    header = int.from_bytes(header_bytes, 'little')
    if (header >> 18) & 3:
        raise QlErrorArch('Unsupported ARM64 xdata version')
    function_size = (header & 0x3FFFF) * 4
else:
    raise QlErrorArch('Reserved ARM64 packed-unwind flag')
end_address = begin_address + function_size
```

Require nonzero length and ranges within the image. Populate loader function-table indices at the right time even if `DIRECTORY_ENTRY_EXCEPTION` was not populated by a previous fast load. This provides lookup metadata only; it does not execute unwind codes.

- [ ] **Rerun metadata tests, then replace x64 stride assumptions in the two ntdll lookup hooks.** Compute returned table addresses and byte lengths using `ql.loader.runtime_function_entry_size()`. Guard any exercised x64-only unwind implementation on ARM64 with an explicit unsupported operation instead of interpreting ARM64 data as AMD64 records.

```python
entry_address = function_table_addr + runtime_function_idx * ql.loader.runtime_function_entry_size()
table_size = len(function_table) * ql.loader.runtime_function_entry_size()
```

- [ ] **Run `WindowsArm64MetadataTests` and x64 lookup regressions.** Assert x64 still uses 12-byte records and its original EndAddress semantics. Do not broaden into a complete Windows unwinder.

## Task 7: Make the Actual CRT-to-Win32 Path Observable and Correct

**Files:** Modify `kernel32/processthreadsapi.py`, the focused tests, and only the existing API modules named by real startup-to-exit failures. `sysinfoapi.py`, `ntdll.py`, and `structs.py` are conditional on those failures.

**Interfaces:** Use the existing `ql.os.exit_code` property; do not add a competing exit-status field. Observe normal termination through a non-replacing API ENTER hook in the integration test. Reuse existing signatures and API decorators.

- [ ] **Write the exit-code regression red.** Call the undecorated hook via its existing `__wrapped__` attribute with a minimal object exposing `os.exit_code` and `emu_stop`.

```python
def test_exit_process_records_guest_status(self):
    ql = SimpleNamespace(os=SimpleNamespace(exit_code=0), emu_stop=Mock())
    hook_ExitProcess.__wrapped__(ql, 0x1000, {'uExitCode': 7})
    self.assertEqual(ql.os.exit_code, 7)
    ql.emu_stop.assert_called_once_with()
```

- [ ] **Run that test, implement the missing status assignment, and rerun.** The base OS already initializes `exit_code` to zero, so checking its default alone cannot prove termination.

```python
def hook_ExitProcess(ql: Qiling, address: int, params):
    ql.os.exit_code = params['uExitCode'] & 0xFFFFFFFF
    ql.emu_stop()
```

Keep the existing `winsdkapi` decorator and parameters. Add status zero and DWORD truncation cases, plus a test that mere `emu_stop` is not accepted as a completed process by the integration assertions.

- [ ] **Run the real integration test and record the first remaining failure.** Use its unmodified sample/rootfs and verbose diagnostics. Record the module, PC, API/arguments, and failure. Qiling's current `IsProcessorFeaturePresent` returns true for almost everything; do not allow it to advertise ARM64 extensions unsupported by the selected CPU model. If the CRT uses that API, test each feature it queries and return a model-consistent result, not a blanket true/false.
- [ ] **For each demonstrated API defect, add one contract test before its fix.** Exercise the actual pointer width, input buffers, return value, last-error behavior, and guest-memory writes from the trace. Use existing hook functions rather than creating a generic fallback API handler. A concrete TLS round-trip test can reuse the existing thread dictionaries:

```python
slot = hook_TlsAlloc.__wrapped__(ql, 0x1000, {})
self.assertEqual(hook_TlsSetValue.__wrapped__(ql, 0x1000,
                 {'dwTlsIndex': slot, 'lpTlsValue': 0x123456789ABCDEF0}), 1)
self.assertEqual(hook_TlsGetValue.__wrapped__(ql, 0x1000,
                 {'dwTlsIndex': slot}), 0x123456789ABCDEF0)
self.assertEqual(ql.os.last_error, 0)
```

The TLS test's `ql` is the Task 4 Windows-state fixture; its hook imports come from `processthreadsapi.py`. Use this test only for the exercised TLS path, not as a substitute for static PE TLS initialization. For direct guest TEB/PEB accesses, correct the verified field backing instead of intercepting the accessing instruction. Fix output hooks at their existing stdio/handle layer, never by hooking `printf`.

- [ ] **Rerun the failing contract test and real integration after each fix.** Stop this loop once the approved startup/output/exit path passes. Do not preemptively implement unrelated Win32 APIs. If an excluded subsystem is required, report the trace and request a scope decision.
- [ ] **Review shared API regressions.** Run the new API tests for both ARM64 and the x86/x64 parameter-access paths touched by the change.

## Task 8: Repair Unicorn Only for a Reduced Backend Failure

**Files:** Conditional changes to `Unicorn/tests/unit/test_arm64.c` and the actual owning ARM backend file. No speculative backend changes.

**Interfaces:** Preserve the Unicorn public API and Qiling's local-backend selection. Every backend fix has a named native test registered in the existing test list.

- [ ] **Classify the failing workload instruction before changing Unicorn.** Capture its bytes, required predecessor instructions, CPU model, complete relevant registers, mapped memory, protections, and hook configuration. Verify the address/ABI/API environment first; a zero TEB or false CPU-feature advertisement is a Qiling problem.
- [ ] **Reduce the captured case using the native test pattern already in `test_arm64.c`.** Use `uc_open`, `uc_ctl_set_cpu_model`, `uc_mem_map`, `uc_mem_write`, `uc_reg_write`, `uc_emu_start`, and assertions on the architecturally specified result. Use the actual captured instruction bytes and state, not a fabricated prospective bug. Reduce register/context failures with the corresponding `uc_context_*` APIs. Register the named regression and run it against the unfixed backend.
- [ ] **Verify a real red test before editing backend behavior.** Build only the ARM64 unit target, then run it with the test name as the acutest filter. The test name is the concrete regression name added in the preceding step.

```powershell
& $cmake --build ./build --config Release --target test_arm64 --parallel 8
& ./build/Release/test_arm64.exe
```

Existing tests are not red evidence: the previously run 15-test Release executable passed, and `test_arm64_v8_pac` tests CASAL, not pointer authentication. No exact backend patch can honestly be predetermined before a defect exists; this task's deliverable is either a reduced red/green fix or recorded evidence that no backend change was required by the milestone.

- [ ] **Fix the owning backend operation and rerun the same native regression.** Instruction decoding/translation belongs in the ARM translator, register/context handling in the backend interface or context implementation identified by the reduction, and hook-control-flow defects in their demonstrated owner. Never NOP an unsupported instruction or patch the guest PE to obtain a pass.
- [ ] **Rebuild and validate both backends after a fix.** Run native ARM64 tests in Release and Debug, the real Windows sample, and the existing CPU-model/ARM64 Linux checks. Broaden native tests to the existing suite if the fix touches shared execution behavior. Record the exact test names and results.

## Task 9: Enforce Real Static-CRT End-to-End Acceptance

**Files:** Modify `Qiling/tests/test_pe.py`; reuse helpers from `test_windows_arm64.py`.

**Interfaces:** Add `PETest.test_pe_win_arm64_hello_static`. It reads `QL_WINDOWS_ARM64_SAMPLE` and `QL_WINDOWS_ARM64_ROOTFS`, uses the existing `QLWinSingleTest` child-process helper, and fails on missing prerequisites. Extend `QLWinSingleTest.run(timeout: Optional[float] = None)` with an optional wall-clock timeout in seconds, retaining existing callers' default. The new acceptance test uses `.run(timeout=60)`. No default native/Linux task selects this test automatically.

- [ ] **Add the failing acceptance test before treating any runtime run as success.** Introduce it early enough for Tasks 5-8 to invoke; do not defer observing the real workload until all code is written. Use the following body inside the existing subprocess pattern, returning true only after every assertion.

```python
sample = Path(os.environ['QL_WINDOWS_ARM64_SAMPLE'])
rootfs = Path(os.environ['QL_WINDOWS_ARM64_ROOTFS'])
visited = set()
termination = []
image = pefile.PE(str(sample))
preferred_base = image.OPTIONAL_HEADER.ImageBase
image.close()
ql = Qiling([str(sample)], str(rootfs), verbose=QL_VERBOSE.OFF,
            libcache=False, debug_stop=True)
ql.os.stdout = pipe.SimpleStringBuffer()

for symbol in ('mainCRTStartup', 'main', 'printf'):
    symbol_rva = map_symbol_rva(sample.with_suffix('.map'), symbol, preferred_base)

    def observe_symbol(ql, symbol_name=symbol):
        visited.add(symbol_name)

    ql.hook_address(observe_symbol, ql.loader.pe_image_address + symbol_rva)

def observe_exit(ql, address, params):
    termination.append(params['uExitCode'] & 0xFFFFFFFF)

ql.os.set_api('ExitProcess', observe_exit, QL_INTERCEPT.ENTER)
ql.run(timeout=30_000_000)
output = ql.os.stdout.read()
assert output in (b'Hello, World!\n', b'Hello, World!\r\n'), repr(output)
assert visited == {'mainCRTStartup', 'main', 'printf'}, visited
assert termination == [0], termination
assert ql.os.exit_code == 0, ql.os.exit_code
```

Import `Path`, `Optional`, `pefile`, and `map_symbol_rva` explicitly in the test module. The ENTER observer does not replace ExitProcess; symbol hooks only record visits. The `ql.run` timeout is in microseconds. Bound the child-process wall time too, including Qiling construction/DLL initialization, and treat a still-live child as a timeout failure. After `p.start()` in the existing subprocess helper, replace its unbounded join with:

```python
p.join(timeout)
if p.is_alive():
    p.terminate()
    p.join()
    raise RuntimeError(f'Windows PE test exceeded {timeout} seconds')
if p.exitcode != 0 and 'exception' not in results:
    raise RuntimeError(f'Windows PE test process exited with status {p.exitcode}')
```

Keep the existing captured-exception and result handling afterward. Test the timeout branch with a controlled child-process mock so the unit suite does not actually wait 60 seconds. If the actual CRT uses another legitimate process-termination API, add its normal implementation and a matching observational hook with a focused contract test rather than forcing it to call ExitProcess.

- [ ] **Run red on the unimplemented path, retain failure evidence, and rerun as preceding tasks progress.** Run `& $python -m unittest -v test_pe.PETest.test_pe_win_arm64_hello_static` from `Qiling/tests`. Unit mocks, symbol replacement hooks, and synthetic DLLs must not be active in this test.
- [ ] **Verify timeout/nonzero-exit rejection in focused tests.** Assert that an empty termination-event list fails even when `ql.os.exit_code` defaults to zero. Assert a captured status 7 fails even with correct stdout. Keep these tests fixture-independent by testing the acceptance predicates, not emulating alternate fake success paths.
- [ ] **Run the passing test against both locally built configurations.** Change only `LIBUNICORN_PATH` between `build/Release` and `build/Debug`; verify the loaded DLL using existing setup, and run the same test. Add a cached-load integration run to verify that architecture validation and process initialization remain correct when cached DLL images are reused.
- [ ] **Record reproducibility evidence.** Record guest EXE/source hashes, actual compiler/SDK inputs, guest Windows DLL manifest, Unicorn/Qiling revisions, actual CPU model, output, guest status, and invoked test names. A passing Python process without the guest assertions is not acceptance.

## Task 10: Add Explicit Workspace Tasks and Close Regression Gates

**Files:** Modify `.vscode/tasks.json` and `README.md`; do not alter the default Linux/native dependency chains.

**Interfaces:** Add `Build/Windows ARM64 sample`, `Setup/Windows ARM64 rootfs`, `Verify/Windows ARM64 rootfs`, `Run/Windows ARM64/{Release,Debug}`, and `Test/Windows ARM64/{Release,Debug}`. A rootfs-directory task input supplies an absolute path; source System32 and hive directories are explicit setup inputs.

- [ ] **Add a focused task-graph check before editing the task definitions.** Parse the existing JSON with `ConvertFrom-Json` or Python's `json` module, require the new labels, unique labels, resolvable dependencies, the correct per-configuration `LIBUNICORN_PATH`, and unchanged existing default task dependencies. Expected initially: missing Windows ARM64 labels.
- [ ] **Wire explicit process tasks using existing conventions.** Sample build invokes the new PowerShell build script. Setup/verify invoke the common collector. Run invokes `Qiling/qltool` on the compiled sample after backend build, sample build, and rootfs verification. Test invokes the fixture tests, focused Windows ARM64 tests, and the real PE integration selector with matching environment variables. Do not add the Windows rootfs to the existing Linux `Setup/Qiling rootfs` task.

```json
{
  "label": "Test/Windows ARM64/Release",
  "type": "process",
  "command": "${workspaceFolder}/.venv/Scripts/python.exe",
  "args": ["-m", "unittest", "-v", "test_windows_arm64", "test_pe.PETest.test_pe_win_arm64_hello_static"],
  "options": {
    "cwd": "${workspaceFolder}/Qiling/tests",
    "env": {
      "PYTHONPATH": "${workspaceFolder}/Unicorn/bindings/python",
      "LIBUNICORN_PATH": "${workspaceFolder}/build/Release",
      "QL_WINDOWS_ARM64_SAMPLE": "${workspaceFolder}/build/guests/arm64_windows/hello.exe",
      "QL_WINDOWS_ARM64_ROOTFS": "${input:windowsArm64Rootfs}"
    }
  },
  "dependsOn": ["Build/All/Release", "Build/Windows ARM64 sample", "Verify/Windows ARM64 rootfs"],
  "dependsOrder": "sequence",
  "problemMatcher": []
}
```

Create the Debug counterpart with only the backend configuration changed. `Verify/Windows ARM64 rootfs` uses the same rootfs input and `--verify-only`, and depends on the sample build needed for dependency inspection. Keep setup separate so a run does not repeatedly copy DLLs or request live registry elevation.

- [ ] **Rerun the task-graph check before further edits.** Confirm existing `Test/Release`, `Test/Debug`, `Run/Release`, and `Run/Debug` keep their original dependencies and remain usable without Windows files.
- [ ] **Document exact prerequisites and verified scope in README.** Include the cross-tools/SDK, source/hive collection and manifest verification commands, task names, `/MT` guest versus backend configuration distinction, real DLL source requirement, and unsupported hybrid/unwind/GUI/driver scenarios. State which actual Windows DLL build and CPU model passed; if none passed, document the blocker instead of calling the feature supported.
- [ ] **Run required regression gates through existing tasks.** Run both new Windows ARM64 test tasks, existing native CTest programs, CPU-model tests, dynamic/static ARM64 Linux tests, and focused x86/x64 Windows regressions for changed code. Real x86/x64 PE fixtures unavailable locally are an explicit remaining verification gap, not a successful skip.
- [ ] **Review the final diffs in all three repositories.** Run `git diff --check` and targeted editor diagnostics for edited source/docs. Confirm no Microsoft DLLs/hives, generated guest outputs, unrelated fixes, dependency metadata churn, or unauthorized gitlink changes are staged.
- [ ] **Report the outcome against the acceptance contract.** List actual output/status for each backend configuration, test results, and any missing real-fixture gates. Do not describe planning, loader initialization, or native ARM64 baseline tests as completed Windows ARM64 support.

## Plan Self-Review and Handoff

Spec coverage: Tasks 1-2 cover the real fixture, shared rootfs, and feasibility; Tasks 3-4 cover ABI/process/thread state; Tasks 5-6 cover loader/diagnostics/metadata; Tasks 7-8 cover workload-driven Qiling and Unicorn fixes; Tasks 9-10 cover real static-CRT acceptance, both backend configurations, reproducibility, workspace integration, and regressions.

Execution order: Task 1, Task 2 feasibility gate, Task 9's initial failing integration test, then Tasks 3-7 with that test available throughout. Execute Task 8 only when a reduced backend defect exists. Finish Task 9 acceptance and Task 10 integration/regression gates. This ordering avoids postponing the real workload until after speculative implementation.

The plan intentionally does not predict a particular missing Win32 API or Unicorn instruction bug without running the real fixture. Those conditional tasks specify the reduction, ownership, and verification process, and may produce no source change when the existing behavior is correct. Missing DLL sources and excluded subsystems remain explicit stop-and-decide gates.

Execution choices: subagent-driven task execution with review between tasks, or inline execution using the executing-plans workflow. Wait for the user's choice before implementing.