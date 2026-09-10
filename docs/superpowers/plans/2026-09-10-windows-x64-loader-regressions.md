# Windows x64 PE Loader Regression Fixes Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix the three local x64 cache/exception regressions while preserving the verified ARM64 Windows workload.

**Architecture:** Retain the shared Qiling PE loader and full dependency CPU-context restoration. Collect cache command-line descriptors from exports, rebuild process-owned data on every load, and establish a call frame only at the ordinary x64 EXE handoff. Keep the existing cache format, stop modes, and architecture-specific entry paths.

**Tech Stack:** Python 3.13, unittest/unittest.mock, pefile, Qiling, local Unicorn 2.1.4 source bindings and Release/Debug DLLs, Windows x64, PowerShell.

## Global Constraints

- The acceptance target for the existing 28-case x64 selection is 26 passes, zero failures or errors, two existing wchar skips, and zero timeouts on both Release and Debug.
- The Windows ARM64 acceptance suite must also pass on both backends, including normal execution and cold/warm DLL-cache execution.
- Keep the existing five-field cache format, filename scheme, and public boolean-or-cache-instance configuration.
- Preserve full CPU-context restoration around dependency DLL initialization, x86 behavior, ARM64 stack alignment, and existing return-from-main modes.
- The two existing wchar skips remain unchanged.
- Tests must not be weakened, skipped, or redirected to bypass the failing paths.
- Do not alter guest DLLs or fixtures to make the comparison pass.
- No Unicorn change is indicated by the current evidence.
- Out of scope are resolving tolerated DLL-initialization bailouts, changing missing-API policy, adding ARM64 dynamic-CRT or exception-unwinding support, general Windows application compatibility, and unrelated loader refactoring.
- The report must retain explicit x64/ARM64 status columns and its current-state, assessment-only scope: no setup walkthroughs or historical comparisons.

---

## Inputs and File Responsibilities

The approved [specification](../specs/2026-09-10-windows-x64-loader-regressions-design.md) is the behavior contract. Local Qiling starts at `b599de3f07011cedb53a5d407a64713eca983204`; public upstream HEAD/master was verified at `86c927cb329993b14e2586e04d1dd7a90deee5fb`. All three original failing tests pass on that unmodified upstream revision with the same local backends. Upstream's cache-subclass handling has a blind spot; do not reproduce it to hide the local metadata regression.

| File | Responsibility in this plan |
| --- | --- |
| [Qiling/qiling/loader/pe.py](../../../Qiling/qiling/loader/pe.py) | Cache descriptor collection, cache payload ownership, ordinary x64 EXE frame. Both runtime changes belong here. |
| [Qiling/tests/test_windows_arm64.py](../../../Qiling/tests/test_windows_arm64.py) | Existing home for synthetic and shared Windows regressions, including x86/x64. Add cache/frame test classes here and adapt the export helper's unpacking. |
| [Qiling/tests/test_pe.py](../../../Qiling/tests/test_pe.py) | Keep the existing x64 cache validator and strengthen its real command-line assertions. Existing return-from-main and ARM64 acceptance cases are verification gates. |
| [Qiling/tests/test_windows_cpp_x8664.py](../../../Qiling/tests/test_windows_cpp_x8664.py) | Run the two original exception tests unchanged. |
| [docs/windows-x64-arm64-support-matrix.md](../../windows-x64-arm64-support-matrix.md) | Update current results and status columns only after acceptance passes. |
| [Qiling/qiling/core.py](../../../Qiling/qiling/core.py) | Read-only reference: write_exit_trap writes the existing sentinel into the current return slot and records the current SP. |

No new runtime modules, fixture binaries, dependencies, or test files are needed. The cache and frame fixes share the same loader and ARM64 regression gates, so this is one plan with two independently reviewable fixes.

## Execution Conventions

Choose isolation at execution time through the applicable execution/worktree skill. Do not switch branches or create worktrees while writing this plan. The parent, Qiling, and Unicorn are separate Git repositories. A Qiling source commit belongs in Qiling; the final parent commit records its gitlink and the report. Do not stage native hive files, generated binaries, diagnostic snapshots, or logs. Do not push.

The commands below assume the current populated workspace. If execution uses another worktree, set `ARM64EMU_WORKSPACE` to that root and provision the existing ignored prerequisites there before testing. Never let Python import the upstream comparison copy in the ignored build directory.

Run this environment block from the workspace root at the start of each execution session. Use the existing files; do not rebuild or recollect the fixtures just for this plan.

```powershell
$ErrorActionPreference = 'Stop'
$env:ARM64EMU_WORKSPACE = (Get-Location).Path
$env:PYTHONPATH = Join-Path $env:ARM64EMU_WORKSPACE 'Unicorn/bindings/python'
$env:LIBUNICORN_PATH = Join-Path $env:ARM64EMU_WORKSPACE 'build/Release'
$env:QL_WINDOWS_ARM64_SAMPLE = Join-Path $env:ARM64EMU_WORKSPACE 'build/guests/arm64_windows/hello.exe'
$env:QL_WINDOWS_ARM64_ROOTFS = Join-Path $env:ARM64EMU_WORKSPACE 'Qiling/examples/rootfs/arm64_windows'
Remove-Item Env:QL_FAST_TEST -ErrorAction SilentlyContinue
Push-Location (Join-Path $env:ARM64EMU_WORKSPACE 'Qiling/tests')
```

Use the matching local interpreter in every test command. Verify imports before each backend's acceptance run:

```powershell
& (Join-Path $env:ARM64EMU_WORKSPACE '.venv/Scripts/python.exe') -c "import os; from pathlib import Path; import qiling, unicorn; from unicorn.unicorn_py3.unicorn import uclib; root = Path(os.environ['ARM64EMU_WORKSPACE']).resolve(); assert Path(qiling.__file__).resolve().is_relative_to(root / 'Qiling'); assert Path(unicorn.__file__).resolve().is_relative_to(root / 'Unicorn'); assert Path(uclib._name).resolve().samefile(Path(os.environ['LIBUNICORN_PATH']) / 'unicorn.dll'); print('Local Qiling, source Unicorn bindings, and requested DLL verified')"
if ($LASTEXITCODE -ne 0) { throw 'Unexpected runtime selection.' }
```

All one-shot commands run synchronously. Run backend suites sequentially because cache files are shared. After a first test edit, run its focused check before another edit. A concrete test failure is evidence; a diagnostic state adjustment is not an acceptance pass.

### Task 1: Restore DLL-Cache Metadata and Per-Load Buffer Ownership

**Files:**
- Modify: [Qiling/qiling/loader/pe.py](../../../Qiling/qiling/loader/pe.py), `Process._populate_dll_exports` and both branches of `Process.load_dll`.
- Modify/Test: [Qiling/tests/test_windows_arm64.py](../../../Qiling/tests/test_windows_arm64.py), new `WindowsPeCacheRegressionTests`, adjacent to `WindowsArm64LoaderTests`.
- Modify/Test: [Qiling/tests/test_pe.py](../../../Qiling/tests/test_pe.py), `PETest.test_pe_win_x8664_libcache` only; retain `RefreshCache` and `TestCache` assertions.

**Interfaces:**
- Consumes: `WindowsArm64LoaderTests.make_windows_shellcode_ql(rootfs, *, archtype, libcache) -> Qiling`, `make_export_symbol(*, name, ordinal, address, forwarder=None)`, and `make_export_pe(*symbols)`.
- Consumes: `QlPeCache.restore(path) -> Optional[QlPeCacheEntry]`, `save(path, entry) -> None`, and the five fields `ba`, `data`, `cmdlines`, `import_symbols`, `import_table`.
- Produces: `_populate_dll_exports(dll, dll_name, image_base, data)` returns `(import_symbols, import_table, cmdlines)`, where `cmdlines` is `List[Dict[str, Any]]` of existing `set_cmdline` descriptors (`name: bytes`, `address: int` RVA). Update all three existing callers, including the test export helper.
- Produces: `WindowsPeCacheRegressionTests` and a strengthened original real-cache test; no new cache format or public constructor API.

- [x] **Step 1: Add the synthetic cache tests below**

Add this class before `WindowsStateRegressionTests`. All imports it uses already exist. The fake PE supplies metadata; the real export processing, heap allocation, cache flow, and mapped memory are exercised. Only preload DLL loading is suppressed by the existing shellcode helper.

```python
class WindowsPeCacheRegressionTests(unittest.TestCase):
    class RetainedCache(pe_loader.QlPeCache):
        def __init__(self):
            self.entry = None
            self.restores = 0
            self.saves = 0

        def restore(self, path):
            self.restores += 1
            return self.entry

        def save(self, path, entry):
            self.saves += 1
            self.entry = entry

    @staticmethod
    def make_image():
        helpers = WindowsArm64LoaderTests
        image = helpers.make_export_pe(
            helpers.make_export_symbol(name=b'_acmdln', ordinal=1, address=0x100),
            helpers.make_export_symbol(name=b'_wcmdln', ordinal=2, address=0x108),
            helpers.make_export_symbol(name=b'OtherExport', ordinal=3, address=0x120),
        )
        image.FILE_HEADER = SimpleNamespace(Machine=0x8664)
        image.OPTIONAL_HEADER = SimpleNamespace(
            ImageBase=0x61000000,
            SizeOfImage=0x1000,
            AddressOfEntryPoint=0,
            DATA_DIRECTORY=[SimpleNamespace(VirtualAddress=0, Size=0) for index in range(16)],
        )
        image.parse_data_directories = lambda: None
        image.full_load = lambda: None
        image.get_warnings = lambda: []
        image.get_memory_mapped_image = lambda: bytes(0x1000)
        image.get_section_by_rva = lambda address: None
        image.close = lambda: None
        return image

    def load_image(self, rootfs, cache, command_line, heap_padding=0):
        system32 = Path(rootfs) / 'Windows' / 'System32'
        system32.mkdir(parents=True, exist_ok=True)
        (system32 / 'cmdline.dll').write_bytes(b'synthetic-export-metadata')
        ql = WindowsArm64LoaderTests.make_windows_shellcode_ql(
            rootfs, archtype=QL_ARCH.X8664, libcache=cache,
        )
        ql.loader.cmdline = command_line
        if heap_padding:
            self.assertNotEqual(ql.os.heap.alloc(heap_padding), 0)
        with mock.patch.object(pe_loader.pefile, 'PE', return_value=self.make_image()):
            base = ql.loader.load_dll('cmdline.dll')
        self.assertIs(ql.loader.libcache, cache)
        return ql, base

    def assert_command_line(self, ql, base, command_line):
        narrow_pointer = ql.mem.read_ptr(base + 0x100)
        wide_pointer = ql.mem.read_ptr(base + 0x108)
        wide_bytes = command_line.decode('ascii').encode('utf-16le')
        self.assertEqual(bytes(ql.mem.read(narrow_pointer, len(command_line))), command_line)
        self.assertEqual(bytes(ql.mem.read(wide_pointer, len(wide_bytes))), wide_bytes)
        self.assertEqual(ql.loader.import_address_table['cmdline.dll'][b'_acmdln'], base + 0x100)
        self.assertEqual(ql.loader.import_symbols[base + 0x108]['name'], b'_wcmdln')
        return narrow_pointer, wide_pointer

    def test_cold_cache_contains_export_descriptors(self):
        with tempfile.TemporaryDirectory() as rootfs:
            cache = self.RetainedCache()
            ql, base = self.load_image(rootfs, cache, b'cold argument\0')
            self.assertEqual(list(cache.entry.cmdlines), [
                {'name': b'_acmdln', 'address': 0x100},
                {'name': b'_wcmdln', 'address': 0x108},
            ])
            self.assertEqual(len(cache.entry), 5)
            self.assertIsInstance(cache.entry.data, bytearray)
            self.assertEqual((cache.restores, cache.saves), (1, 1))
            self.assert_command_line(ql, base, b'cold argument\0')

    def test_warm_cache_rebuilds_process_data_without_mutating_payload(self):
        for empty_descriptors in (False, True):
            with self.subTest(empty_descriptors=empty_descriptors):
                with tempfile.TemporaryDirectory() as rootfs:
                    cache = self.RetainedCache()
                    cold, base = self.load_image(rootfs, cache, b'cold argument\0')
                    cold_pointers = self.assert_command_line(cold, base, b'cold argument\0')
                    descriptors = () if empty_descriptors else cache.entry.cmdlines
                    cache.entry = cache.entry._replace(
                        cmdlines=descriptors,
                        import_symbols={base + 0x777: {'name': b'StaleExport'}},
                        import_table={b'StaleExport': base + 0x777},
                    )
                    retained_payload = bytes(cache.entry.data)
                    warm, warm_base = self.load_image(
                        rootfs, cache, b'warm different argument\0', heap_padding=0x2000,
                    )
                    warm_pointers = self.assert_command_line(warm, warm_base, b'warm different argument\0')
                    self.assertEqual(warm_base, base)
                    self.assertNotEqual(warm_pointers, cold_pointers)
                    self.assertNotIn(b'StaleExport', warm.loader.import_address_table['cmdline.dll'])
                    self.assertNotIn(base + 0x777, warm.loader.import_symbols)
                    self.assertEqual(bytes(cache.entry.data), retained_payload)
                    self.assertEqual((cache.restores, cache.saves), (2, 1))
                    self.assert_command_line(cold, base, b'cold argument\0')
```

- [x] **Step 2: Run the focused tests and observe the intended failures**

```powershell
& (Join-Path $env:ARM64EMU_WORKSPACE '.venv/Scripts/python.exe') -m unittest -v test_windows_arm64.WindowsPeCacheRegressionTests
```

Expected: the cold assertion reports zero descriptors instead of two, and the warm test exposes mutation of the retained cache buffer. If the synthetic PE lacks an attribute consumed by the actual loader, repair the test double, not the production loader; obtain the intended assertions before proceeding.

- [x] **Step 3: Preserve descriptors and copy per-load buffers**

Change `_populate_dll_exports`'s return annotation to the exact three-item type, initialize the descriptor list next to its two maps, and replace the discarded `set_cmdline` result at the end of the export loop:

```python
def _populate_dll_exports(self, dll: pefile.PE, dll_name: str, image_base: int, data: bytearray) -> Tuple[MutableMapping[int, Dict[str, Any]], MutableMapping[Union[str, int], int], List[Dict[str, Any]]]:
```

```python
cmdlines: List[Dict[str, Any]] = []
```

```python
cmdline_entry = self.set_cmdline(sym.name, sym.address, data)
if cmdline_entry is not None:
    cmdlines.append(cmdline_entry)
```

```python
return import_symbols, import_table, cmdlines
```

In both `load_dll` call sites, unpack the new third return value. The warm branch must copy before rebuilding pointers. The cold branch must serialize the descriptors and an independent bytearray. Leave required import, forwarder, function-table, and DllMain processing in place.

```python
data = bytearray(cached.data)
```

```python
import_symbols, import_table, cmdlines = self._populate_dll_exports(dll, dll_name, image_base, data)
```

```python
cached = QlPeCacheEntry(image_base, bytearray(data), cmdlines, {}, {})
```

Update the existing `WindowsArm64LoaderTests.populate_exports` helper to consume, but not publish, the third result:

```python
import_symbols, import_table, _cmdlines = ql.loader._populate_dll_exports(export_pe, dll_name, image_base, bytearray(0x1000))
```

Preserve the remainder of that helper. Do not add a branch that trusts `cached.import_symbols`, `cached.import_table`, or stale heap pointers. Empty descriptor sequences work through the same export reconstruction, without a cache rewrite.

- [x] **Step 4: Immediately rerun the focused cache tests**

```powershell
& (Join-Path $env:ARM64EMU_WORKSPACE '.venv/Scripts/python.exe') -m unittest -v test_windows_arm64.WindowsPeCacheRegressionTests
if ($LASTEXITCODE -ne 0) { throw 'Cache contract regression failed.' }
```

Expected: both tests pass, including both warm-cache descriptor variants.

- [x] **Step 5: Strengthen the original real cache test without removing its validator**

Replace only the body of `PETest.test_pe_win_x8664_libcache` with the code below. Its test ID remains unchanged, preserving the 28-case selection. The existing `patch` and `TestOut` imports/helpers are available.

```python
def test_pe_win_x8664_libcache(self):
    def _t():
        executable = '../examples/rootfs/x8664_windows/bin/cmdln64.exe'
        rootfs = '../examples/rootfs/x8664_windows'
        output_keys = (b'_acmdln', b'_wcmdln', b'GetCommandLineA', b'GetCommandLineW')
        cold_expected = b'<C:\\Users\\Qiling\\Desktop\\cmdln64.exe arg1 "arg2 with spaces">\n'
        warm_expected = b'<C:\\Users\\Qiling\\Desktop\\cmdln64.exe fresh "different text">\n'

        cold = Qiling(
            [executable, 'arg1', 'arg2 with spaces'], rootfs,
            libcache=PETest.RefreshCache(), verbose=QL_VERBOSE.DEFAULT,
        )
        cold.os.stdout = TestOut()
        cold.run()
        self.assertEqual(cold.os.stdout.output, {key: cold_expected for key in output_keys})
        del cold

        cache = PETest.TestCache(self)
        with patch.object(cache, 'restore', wraps=cache.restore) as restore:
            warm = Qiling(
                [executable, 'fresh', 'different text'], rootfs,
                libcache=cache, verbose=QL_VERBOSE.DEFAULT,
            )
            self.assertIs(warm.loader.libcache, cache)
            warm.os.stdout = TestOut()
            warm.run()
            self.assertEqual(warm.os.stdout.output, {key: warm_expected for key in output_keys})
            restored_names = {Path(call.args[0]).name.casefold() for call in restore.call_args_list}
            self.assertIn('msvcrt.dll', restored_names)
            del warm
        return True

    self.assertTrue(QLWinSingleTest(_t).run())
```

- [x] **Step 6: Run the real cache test and neighboring export regressions**

```powershell
& (Join-Path $env:ARM64EMU_WORKSPACE '.venv/Scripts/python.exe') -m unittest -v test_pe.PETest.test_pe_win_x8664_libcache test_pe.PETest.test_pe_win_x8664_cmdln test_windows_arm64.WindowsArm64LoaderTests
if ($LASTEXITCODE -ne 0) { throw 'Real cache or shared export regression failed.' }
```

Expected: cache hit/metadata/no-save assertions and both fresh command-line outputs pass; existing ARM64 forwarder/import tests pass. This task does not claim the two exception errors are fixed.

- [x] **Step 7: Review and commit the cache fix in Qiling**

```powershell
git -C (Join-Path $env:ARM64EMU_WORKSPACE 'Qiling') diff --check
git -C (Join-Path $env:ARM64EMU_WORKSPACE 'Qiling') diff --stat
git -C (Join-Path $env:ARM64EMU_WORKSPACE 'Qiling') add -- qiling/loader/pe.py tests/test_windows_arm64.py tests/test_pe.py
git -C (Join-Path $env:ARM64EMU_WORKSPACE 'Qiling') commit --only -m 'fix(windows): preserve PE cache command-line metadata' -- qiling/loader/pe.py tests/test_windows_arm64.py tests/test_pe.py
```

Check each command's exit code before proceeding. Commit only this task's changes; do not include unrelated user edits or the parent gitlink yet.

### Task 2: Establish the Ordinary x64 EXE Entry Frame

**Files:**
- Modify: [Qiling/qiling/loader/pe.py](../../../Qiling/qiling/loader/pe.py), the `QlLoaderPE.load` branch following driver and DLL target handling.
- Modify/Test: [Qiling/tests/test_windows_arm64.py](../../../Qiling/tests/test_windows_arm64.py), new `WindowsPeEntryFrameTests` alongside `WindowsStateRegressionTests`.
- Test unchanged: [Qiling/tests/test_pe.py](../../../Qiling/tests/test_pe.py), both x64 return-from-main modes.
- Test unchanged: [Qiling/tests/test_windows_cpp_x8664.py](../../../Qiling/tests/test_windows_cpp_x8664.py), caught C++ exceptions and software SEH.

**Interfaces:**
- Consumes: `Process.call_dll_entrypoint(dll, dll_base, dll_len, dll_name) -> None`, existing full Unicorn context restoration, `QlLoaderPE.load(pe) -> None`, and the existing `top_of_stack` local.
- Consumes: `Qiling.run`, `QL_STOP.STACK_POINTER`, `QL_STOP.EXIT_TRAP`, `write_exit_trap`, and `QlLoaderPE.init_sp`; none of their signatures changes.
- Produces: an ordinary x64 EXE starts at `(top_of_stack & ~0xF) - 0x28`, with 40 initialized bytes reserved for its return slot and shadow space. No new public method is required.
- Produces: `WindowsPeEntryFrameTests`; its helpers are local test infrastructure and are not used by Task 1.

- [x] **Step 1: Add synthetic PE-entry and context-preservation tests**

Extend the existing const import to include `QL_STATE` and `QL_STOP`. Add the following class before `WindowsStateRegressionTests`. Synthetic PE metadata replaces file parsing, and the registry parser is replaced only for these file-free tests. The loader, mapped memory, native-call construction, CPU execution, and stop handling stay real. No installed fixture is modified.

```python
from qiling.const import QL_ARCH, QL_OS, QL_STATE, QL_STOP, QL_VERBOSE
```

```python
class WindowsPeEntryFrameTests(unittest.TestCase):
    @staticmethod
    def make_image(architecture, kind):
        machine = {QL_ARCH.X86: 0x14C, QL_ARCH.X8664: 0x8664, QL_ARCH.ARM64: 0xAA64}[architecture]
        code = bytes.fromhex('c0035fd6') if architecture == QL_ARCH.ARM64 else b'\xc3'
        payload = bytearray(0x1000)
        payload[0x200:0x200 + len(code)] = code
        optional = SimpleNamespace(
            Magic=0x10B if architecture == QL_ARCH.X86 else 0x20B,
            ImageBase=0x400000,
            SizeOfImage=0x1000,
            AddressOfEntryPoint=0x200,
            DATA_DIRECTORY=[SimpleNamespace(VirtualAddress=0, Size=0) for index in range(16)],
        )
        return SimpleNamespace(
            FILE_HEADER=SimpleNamespace(Machine=machine),
            OPTIONAL_HEADER=optional,
            NT_HEADERS=SimpleNamespace(OPTIONAL_HEADER=optional),
            is_driver=lambda: kind == 'driver',
            is_dll=lambda: kind == 'dll',
            parse_data_directories=lambda: None,
            full_load=lambda: None,
            get_memory_mapped_image=lambda: bytes(payload),
            write=lambda: bytes(payload),
            close=lambda: None,
        )

    def exercise_dependency(self, ql, *, fail):
        base = 0x62000000
        ql.mem.map(base, 0x1000)
        arm64 = ql.arch.type == QL_ARCH.ARM64
        if arm64:
            tail = 'brk #0' if fail else 'ret'
            encoding, instruction_count = ql.arch.assembler.asm(f'mov x0, #0x1234; movi v0.16b, #0; {tail}')
            code = bytes(encoding)
            ql.arch.regs.x0 = 0x8877665544332211
            ql.arch.regs.q0 = 0x112233445566778899AABBCCDDEEFF00
            registers = ('pc', 'sp', 'x0', 'x30', 'q0', 'nzcv')
        else:
            code = bytes.fromhex('b878563412660fefc0f9') + (b'\x0f\x0b' if fail else b'\xc3')
            ql.arch.regs.rax = 0x8877665544332211
            ql.arch.regs.xmm0 = 0x112233445566778899AABBCCDDEEFF00
            registers = ('rip', 'rsp', 'rax', 'xmm0', 'eflags')
        ql.mem.write(base + 0x100, code)
        image = SimpleNamespace(
            OPTIONAL_HEADER=SimpleNamespace(AddressOfEntryPoint=0x100),
            get_section_by_rva=lambda address: SimpleNamespace(),
        )
        before = {name: ql.arch.regs.read(name) for name in registers}
        if arm64 and fail:
            with self.assertRaisesRegex(QlErrorSyscallError, r'probe\.dll DllMain failed'):
                ql.loader.call_dll_entrypoint(image, base, 0x1000, 'probe.dll')
        else:
            ql.loader.call_dll_entrypoint(image, base, 0x1000, 'probe.dll')
        self.assertEqual({name: ql.arch.regs.read(name) for name in registers}, before)
        self.assertEqual(ql.emu_state, QL_STATE.STOPPED)

    def make_ql(self, temporary, *, architecture=QL_ARCH.X8664, kind='exe', dependency=None, stop=QL_STOP.NONE):
        rootfs = Path(temporary) / 'rootfs'
        (rootfs / 'Windows' / 'registry').mkdir(parents=True)
        target = Path(temporary) / f'entry.{kind}'
        target.write_bytes(b'synthetic-pe-metadata')
        image = self.make_image(architecture, kind)
        dependency_seen = False

        def preload(loader, name, is_driver=False):
            nonlocal dependency_seen
            top = loader.stack_address + loader.stack_size - 0x1000
            self.assertEqual(loader.ql.arch.regs.arch_sp, top)
            if dependency is not None and not dependency_seen:
                dependency_seen = True
                self.exercise_dependency(loader.ql, fail=dependency == 'failure')
            return 0

        with mock.patch('qiling.os.windows.registry.RegHive', return_value=SimpleNamespace()), \
             mock.patch.object(pe_loader.pefile, 'PE', return_value=image), \
             mock.patch.object(pe_loader.Process, 'load_dll', autospec=True, side_effect=preload):
            ql = Qiling(
                [str(target)], str(rootfs), archtype=architecture,
                ostype=QL_OS.WINDOWS, verbose=QL_VERBOSE.OFF, libcache=False, stop=stop,
            )
        self.assertEqual(dependency_seen, dependency is not None)
        return ql

    def test_x8664_exe_frame_is_independent_of_dependency_outcome(self):
        for dependency in (None, 'success', 'failure'):
            with self.subTest(dependency=dependency):
                with tempfile.TemporaryDirectory() as temporary:
                    ql = self.make_ql(temporary, dependency=dependency)
                    top = ql.loader.stack_address + ql.loader.stack_size - 0x1000
                    stack = ql.arch.regs.arch_sp
                    self.assertEqual(stack, top - 0x28)
                    self.assertEqual(stack % 16, 8)
                    self.assertEqual(ql.loader.init_sp, stack)
                    self.assertEqual(bytes(ql.mem.read(stack, 0x28)), bytes(0x28))
                    self.assertGreaterEqual(stack, ql.loader.stack_address)
                    self.assertLessEqual(stack + 0x28, ql.loader.stack_address + ql.loader.stack_size)
                    self.assertEqual(ql.loader.TEB.StackBase, ql.loader.stack_address + ql.loader.stack_size)
                    self.assertEqual(ql.loader.TEB.StackLimit, ql.loader.stack_address)
                    ql.mem.write(stack + 8, bytes(range(32)))
                    self.assertEqual(bytes(ql.mem.read(stack + 8, 32)), bytes(range(32)))
                    self.assertEqual(ql.mem.read_ptr(stack), 0)

    def test_other_pe_entry_paths_keep_their_stack_layout(self):
        cases = (
            (QL_ARCH.X86, 'exe', 0),
            (QL_ARCH.ARM64, 'exe', 0),
            (QL_ARCH.X8664, 'dll', 0x20),
            (QL_ARCH.X8664, 'driver', 0x20),
        )
        for architecture, kind, reservation in cases:
            with self.subTest(architecture=architecture, kind=kind):
                with tempfile.TemporaryDirectory() as temporary:
                    ql = self.make_ql(temporary, architecture=architecture, kind=kind)
                    top = ql.loader.stack_address + ql.loader.stack_size - 0x1000
                    self.assertEqual(ql.arch.regs.arch_sp, top - reservation)
                    self.assertEqual(ql.loader.init_sp, ql.arch.regs.arch_sp)

    def test_x8664_return_uses_existing_stop_policy(self):
        for stop in (QL_STOP.STACK_POINTER, QL_STOP.EXIT_TRAP):
            with self.subTest(stop=stop):
                with tempfile.TemporaryDirectory() as temporary:
                    ql = self.make_ql(temporary, stop=stop)
                    entry_stack = ql.loader.init_sp
                    ql.run(count=16)
                    self.assertEqual(ql._initial_sp, entry_stack)
                    self.assertEqual(ql.mem.read_ptr(entry_stack), ql._exit_trap_addr)
                    self.assertEqual(ql.arch.regs.arch_sp, entry_stack + 8)
                    self.assertEqual(ql.arch.regs.arch_pc, ql._exit_trap_addr)
                    self.assertEqual(ql.emu_state, QL_STATE.STOPPED)

    def test_arm64_dependency_calls_preserve_context_and_error_policy(self):
        for fail in (False, True):
            with self.subTest(fail=fail):
                with tempfile.TemporaryDirectory() as rootfs:
                    ql = WindowsArm64LoaderTests.make_shellcode_ql(rootfs, libcache=False)
                    self.exercise_dependency(ql, fail=fail)
                    self.assertEqual(ql.arch.regs.arch_sp % 16, 0)
```

The successful dependency deliberately changes a general register, a vector register, and x64 flags; the faulting dependency additionally exits with a real CPU exception. These cases protect context restoration and the distinct x64/ARM64 error policies, not arbitrary DLL initialization.

- [x] **Step 2: Run the focused entry tests before changing the loader**

```powershell
& (Join-Path $env:ARM64EMU_WORKSPACE '.venv/Scripts/python.exe') -m unittest -v test_windows_arm64.WindowsPeEntryFrameTests test_windows_arm64.WindowsStateRegressionTests
```

Expected: the ordinary x64 EXE has SP equal to `top`, rather than `top - 0x28`; the first test fails. The other entry-layout/context/stop checks describe behavior that must remain unchanged. A missing synthetic metadata field is a test-double defect, not the intended red result; correct it and rerun before the production edit. Do not patch the real frame or context routines out of these tests.

- [x] **Step 3: Add the x64-only ordinary-EXE branch**

In `QlLoaderPE.load`, immediately after the existing `elif pe.is_dll()` block and its `call_native`, add this peer branch. The existing driver and DLL branches must execute first; the shellcode branch is outside this PE block. Keep `init_function_tables` and the final `init_sp` assignment after this branch.

```python
elif self.ql.arch.type == QL_ARCH.X8664:
    entry_stack = (top_of_stack & ~0xF) - 0x28
    self.ql.mem.write(entry_stack, bytes(0x28))
    self.ql.arch.regs.rsp = entry_stack
```

This reserves 8 bytes for the return address plus 32 bytes for shadow space. The reserved frame belongs below the loader's chosen stack top; TEB bounds do not change. Do not alter `init_stack_registers`, `call_dll_entrypoint`, either calling-convention module, or `core.write_exit_trap`. The latter overwrites the zero placeholder only when a stop policy is configured.

- [x] **Step 4: Immediately rerun the focused frame checks**

```powershell
& (Join-Path $env:ARM64EMU_WORKSPACE '.venv/Scripts/python.exe') -m unittest -v test_windows_arm64.WindowsPeEntryFrameTests test_windows_arm64.WindowsStateRegressionTests
if ($LASTEXITCODE -ne 0) { throw 'Entry-frame or adjacent-layout regression failed.' }
```

Expected: all cases pass, including both success/failure dependency paths, both stop modes, and the unchanged x86/x64 shellcode checks in `WindowsStateRegressionTests`.

- [x] **Step 5: Run the original x64 exception and return-from-main cases**

```powershell
& (Join-Path $env:ARM64EMU_WORKSPACE '.venv/Scripts/python.exe') -m unittest -v test_windows_cpp_x8664.CppTests_x8664.test_soft_cppex test_windows_cpp_x8664.CppTests_x8664.test_soft_seh test_pe.PETest.test_pe_win_x8664_return_from_main_stackpointer test_pe.PETest.test_pe_win_x8664_return_from_main_exit_trap test_windows_arm64.WindowsArm64AbiTests test_windows_arm64.WindowsSelectorTests
if ($LASTEXITCODE -ne 0) { throw 'Original exception, return, or ABI regression failed.' }
```

Expected: the SEH fixture produces four GOOD/zero BAD markers; the C++ exception fixture produces 14 y/zero n markers, with the original zero-status assertions. Both existing return-from-main cases and ARM64 convention/selector checks pass. Do not change any of these assertions.

- [x] **Step 6: Review and commit the frame fix in Qiling**

```powershell
git -C (Join-Path $env:ARM64EMU_WORKSPACE 'Qiling') diff --check
git -C (Join-Path $env:ARM64EMU_WORKSPACE 'Qiling') diff --stat
git -C (Join-Path $env:ARM64EMU_WORKSPACE 'Qiling') add -- qiling/loader/pe.py tests/test_windows_arm64.py
git -C (Join-Path $env:ARM64EMU_WORKSPACE 'Qiling') commit --only -m 'fix(windows): establish the x64 executable entry frame' -- qiling/loader/pe.py tests/test_windows_arm64.py
```

Check each command's exit code. The production diff should be confined to the ordinary x64 EXE handoff; context restoration and adjacent target paths must remain intact.

### Task 3: Verify Both Backends and Update the Current Parity Assessment

**Files:**
- Modify: [docs/windows-x64-arm64-support-matrix.md](../../windows-x64-arm64-support-matrix.md).
- Record in the parent Git repository: the Qiling submodule revision containing Tasks 1 and 2.
- Use unchanged: the existing x64 audit runner in the ignored build directory and the original Windows ARM64 acceptance selection.
- Refresh only generated local audit revision metadata and result files; do not edit fixture DLLs, hives, architecture identifiers, or their hashes.

**Interfaces:**
- Consumes: Task 1's cache tests and real cache validator; Task 2's `WindowsPeEntryFrameTests` and ordinary-EXE frame behavior.
- Consumes: `test_windows_arm64`, `test_pe.QLWinSingleTestHelperTests`, `test_pe.PETest.test_pe_win_arm64_hello_static`, and `test_pe.PETest.test_pe_win_arm64_hello_static_cached`.
- Consumes: `run_suite.py --configuration Release|Debug`, whose existing selection contains 28 x64 cases and whose summary contains `tests` records with `test` and `status` fields.
- Produces: fresh Release/Debug verification evidence, a current-state report, and a parent commit recording the tested Qiling revision. No new runtime interface.

- [x] **Step 1: Verify the existing prerequisites and stamp the tested revisions**

Run from the execution environment already defined above. These are verification commands, not new environment setup. If a required ignored artifact is unavailable, stop and report that requirement rather than substituting upstream sources or a different backend.

```powershell
& (Join-Path $env:ARM64EMU_WORKSPACE '.vscode/setup.ps1') -Configuration Release -VerifyOnly
if ($LASTEXITCODE -ne 0) { throw 'Release environment verification failed.' }
& (Join-Path $env:ARM64EMU_WORKSPACE '.vscode/setup.ps1') -Configuration Debug -VerifyOnly
if ($LASTEXITCODE -ne 0) { throw 'Debug environment verification failed.' }
$audit = Join-Path $env:ARM64EMU_WORKSPACE 'build/x64-parity'
foreach ($required in @('run_suite.py', 'environment.json')) {
    if (-not (Test-Path -LiteralPath (Join-Path $audit $required) -PathType Leaf)) {
        throw "Required local audit artifact is missing: $required"
    }
}
$qilingRevision = (& git -C (Join-Path $env:ARM64EMU_WORKSPACE 'Qiling') rev-parse HEAD).Trim()
if ($LASTEXITCODE -ne 0) { throw 'Cannot identify tested Qiling revision.' }
$unicornRevision = (& git -C (Join-Path $env:ARM64EMU_WORKSPACE 'Unicorn') rev-parse HEAD).Trim()
if ($LASTEXITCODE -ne 0) { throw 'Cannot identify tested Unicorn revision.' }
$metadataPath = Join-Path $audit 'environment.json'
$metadata = Get-Content -LiteralPath $metadataPath -Raw | ConvertFrom-Json
$metadata.qilingRevision = $qilingRevision
$metadata.unicornRevision = $unicornRevision
$metadata.auditDate = Get-Date -Format 'yyyy-MM-dd'
$metadata | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $metadataPath -Encoding utf8
```

The final lines mechanically regenerate audit metadata using its structured JSON representation. They do not alter registry/DLL provenance. Keep this ignored metadata separate from the user-facing assessment.

- [x] **Step 2: Run the complete Release gates**

```powershell
$env:LIBUNICORN_PATH = Join-Path $env:ARM64EMU_WORKSPACE 'build/Release'
& (Join-Path $env:ARM64EMU_WORKSPACE '.venv/Scripts/python.exe') -c "import os; from pathlib import Path; import qiling, unicorn; from unicorn.unicorn_py3.unicorn import uclib; root = Path(os.environ['ARM64EMU_WORKSPACE']).resolve(); assert Path(qiling.__file__).resolve().is_relative_to(root / 'Qiling'); assert Path(unicorn.__file__).resolve().is_relative_to(root / 'Unicorn'); assert Path(uclib._name).resolve().samefile(Path(os.environ['LIBUNICORN_PATH']) / 'unicorn.dll'); print('Release runtime selection verified')"
if ($LASTEXITCODE -ne 0) { throw 'Unexpected Release runtime.' }
& (Join-Path $env:ARM64EMU_WORKSPACE '.venv/Scripts/python.exe') (Join-Path $env:ARM64EMU_WORKSPACE 'build/x64-parity/run_suite.py') --configuration Release
if ($LASTEXITCODE -ne 0) { throw 'Release x64 acceptance failed.' }
& (Join-Path $env:ARM64EMU_WORKSPACE '.venv/Scripts/python.exe') -m unittest -v test_windows_arm64 test_pe.QLWinSingleTestHelperTests test_pe.PETest.test_pe_win_arm64_hello_static test_pe.PETest.test_pe_win_arm64_hello_static_cached
if ($LASTEXITCODE -ne 0) { throw 'Release Windows ARM64 acceptance failed.' }
```

Expected: the existing x64 selection has 26 passes and the same two wchar skips; the full Windows ARM64 selection, including both new regression classes, passes. Preserve the actual printed ARM64 test count rather than assuming the old count remains valid.

- [x] **Step 3: Run the complete Debug gates**

```powershell
$env:LIBUNICORN_PATH = Join-Path $env:ARM64EMU_WORKSPACE 'build/Debug'
& (Join-Path $env:ARM64EMU_WORKSPACE '.venv/Scripts/python.exe') -c "import os; from pathlib import Path; import qiling, unicorn; from unicorn.unicorn_py3.unicorn import uclib; root = Path(os.environ['ARM64EMU_WORKSPACE']).resolve(); assert Path(qiling.__file__).resolve().is_relative_to(root / 'Qiling'); assert Path(unicorn.__file__).resolve().is_relative_to(root / 'Unicorn'); assert Path(uclib._name).resolve().samefile(Path(os.environ['LIBUNICORN_PATH']) / 'unicorn.dll'); print('Debug runtime selection verified')"
if ($LASTEXITCODE -ne 0) { throw 'Unexpected Debug runtime.' }
& (Join-Path $env:ARM64EMU_WORKSPACE '.venv/Scripts/python.exe') (Join-Path $env:ARM64EMU_WORKSPACE 'build/x64-parity/run_suite.py') --configuration Debug
if ($LASTEXITCODE -ne 0) { throw 'Debug x64 acceptance failed.' }
& (Join-Path $env:ARM64EMU_WORKSPACE '.venv/Scripts/python.exe') -m unittest -v test_windows_arm64 test_pe.QLWinSingleTestHelperTests test_pe.PETest.test_pe_win_arm64_hello_static test_pe.PETest.test_pe_win_arm64_hello_static_cached
if ($LASTEXITCODE -ne 0) { throw 'Debug Windows ARM64 acceptance failed.' }
```

Expected: the same acceptance result on Debug. Do not execute the two backend suites concurrently against the same DLL-cache directory.

- [x] **Step 4: Check result counts, exact skips, and tolerated failures before editing the report**

```powershell
$expectedSkips = @('test_struct.StructTestWindows.test_wchar', 'test_struct.StructTestWindows.test_wchar_array')
foreach ($configuration in @('Release', 'Debug')) {
    $summary = Get-Content -LiteralPath (Join-Path $env:ARM64EMU_WORKSPACE "build/x64-parity/$configuration/summary.json") -Raw | ConvertFrom-Json
    $passed = @($summary.tests | Where-Object status -EQ 'passed')
    $skipped = @($summary.tests | Where-Object status -EQ 'skipped')
    $unexpected = @($summary.tests | Where-Object { $_.status -notin @('passed', 'skipped') })
    if ($summary.tests.Count -ne 28 -or $passed.Count -ne 26 -or $skipped.Count -ne 2 -or $unexpected.Count -ne 0) {
        throw "Acceptance counts are not satisfied: $configuration"
    }
    if (Compare-Object ($skipped.test | Sort-Object) ($expectedSkips | Sort-Object)) {
        throw "The skipped test selection changed: $configuration"
    }
    foreach ($case in $skipped) {
        if ($case.skips -notcontains 'broken wchar implementation') { throw 'Unexpected skip reason.' }
    }
    [pscustomobject]@{ Backend = $configuration; Passed = $passed.Count; Skipped = $skipped.Count; Errors = $unexpected.Count } | ConvertTo-Json
}
```

Use a scoped text search of each backend's generated logs for `DllMain.*bailing`, `EncodePointer`, and `DecodePointer`. Retain qualifications supported by those logs. Do not expose hive values or infer clean DLL initialization solely from passing tests. If warning counts differ, report the observed counts instead of preserving an unsupported exact number.

- [x] **Step 5: Update the assessment with current behavior, not a fix history**

Use `apply_patch` for the report. Update its source revision to the exact `$qilingRevision` from Step 1 and its audited date to the verification date. Do not change the Unicorn revision unless it actually changed. Keep the six status columns and all unrelated ARM64/CPU limits.

Replace the x64 result summary in the executive summary with:

```markdown
The x64-only selection contains 28 cases, tested on **both Release and Debug**.
Each configuration produced **26 passes, zero failures or errors, two skips,
and no timeouts**. The selected x64 suite passes with the documented skips.
```

Replace the paragraph beginning `The measured x64 advantage` with:

```markdown
The measured x64 advantage is broader passing coverage: CRT console output,
dynamic C++ runtime/type operations, caught C++ exceptions, software SEH,
TLS/FLS, clipboard, packed-PE execution, shellcode, and one emulated driver/IOCTL
test. x64 DLL-cache metadata and command-line behavior pass. ARM64's narrower
`/MT` and cold/warm-cache acceptance is verified. Several x64 passes tolerate
DLL-initialization errors, so pass counts are not equivalent to strict startup
or general Windows compatibility.
```

Use these literal rows in the results and group tables:

```markdown
| Release | 28 | 26 | 0 | 2 | 0 |
| Debug | 28 | 26 | 0 | 2 | 0 |
```

```markdown
| x64 PE tests | 10 | All pass; some runs tolerate DLL-initialization errors. |
| x64 C++ / exception tests | 6 | All pass, including caught C++ exceptions and software SEH. |
```

Replace `### Exact Failing Cases` and its cache/alignment diagnosis text with the following current coverage section. Keep the wchar-skip explanation and passing-test qualifications below it; revise the latter's caught-exception sentence to say that these tests also pass.

```markdown
### Cache and Exception Coverage

| Test | Verified behavior |
| --- | --- |
| `test_pe.PETest.test_pe_win_x8664_libcache` | Cold metadata contains both command-line records; warm execution uses the current narrow/wide command line and satisfies cache-hit/no-save assertions. |
| `test_windows_cpp_x8664.CppTests_x8664.test_soft_cppex` | Caught C++ exceptions complete all 14 success checks with no failure markers and exit status zero. |
| `test_windows_cpp_x8664.CppTests_x8664.test_soft_seh` | Software SEH completes all four success checks with no failure markers and exit status zero. |

The x64 EXE entry frame provides a return slot and shadow space with
`RSP % 16 == 8`. Dependency CPU contexts are restored independently of that
frame. ARM64 retains 16-byte SP alignment, but its full exception unwinder is
unimplemented. Passing the x64 exception samples does not establish complete
Windows exception compatibility.
```

Replace the three affected feature rows with these exact status assessments:

```markdown
| Stack and heap alignment | **Implemented** | **Implemented** | Ordinary x64 EXEs receive a return slot and shadow space with RSP modulo 16 equal to 8; Windows heap alignment is 16 bytes. | 16-byte stack and heap alignment tested, including exclusive load/store. | x64 EXE, dependency-call, and ARM64 entry requirements remain distinct; return-from-main modes pass. |
| DLL cache | **Implemented** | **Implemented** | Cache metadata, custom validator invocation, cold/warm command-line values, and per-process pointer reconstruction are verified. | Cold/warm execution verified with real payloads, per-process state, and exact cache-operation counts. | Verified for the exercised cache contract and workloads, not arbitrary DLL compatibility. |
| Exception unwinding / SEH | **Partial** | **Missing** | Unhandled filtered/unfiltered C++ tests, caught C++ exceptions, and software SEH pass. | RtlVirtualUnwind explicitly raises not-implemented. | x64 has measured exception recovery, not full Windows exception compatibility; ARM64 full SEH/C++ exception unwinding is missing. |
```

Replace `### Gap Priorities` and the unresolved-defects sentence with:

```markdown
### Gap Priorities

1. **Characterize tolerated DLL-initialization failures.** Passing x64 workloads
   do not establish complete Windows initialization or strict startup parity.
2. **Expand ARM64 workload coverage.** Dynamic CRT, C++ runtime/type operations,
   TLS/FLS, clipboard, and packed PE need corresponding application tests.
3. **Implement ARM64 exception unwinding.** Function-table lookup is not enough
   for SEH or C++ exception recovery.
4. **Keep kernel and driver claims bounded.** One x64 IOCTL sample and shared
   Win32 hooks do not establish general driver or hardware compatibility.
```

In `## Verification Boundary`, replace the x64 counts/failing-cases bullet with:

```markdown
- The x64-only audit: 28 selected cases per backend, with 26 passes and two
   unchanged wchar skips; no failures, errors, or timeouts.
```

Replace the old fixed ARM64 test-count sentence with `Passing Windows ARM64 acceptance on Release and Debug, including cache and entry-frame regressions, plus the recorded native CTest, CPU-model, and ARM64 Linux regression checks.` This avoids silently retaining the obsolete 109-test count. Do not imply those broader native/Linux checks were rerun in this task; their existing evidence is separate from the new Windows gates.

- [x] **Step 6: Validate the edited report immediately**

```powershell
$reportPath = Join-Path $env:ARM64EMU_WORKSPACE 'docs/windows-x64-arm64-support-matrix.md'
$report = Get-Content -LiteralPath $reportPath -Raw
$section = [regex]::Match($report, '(?s)## Windows Feature Parity\r?\n(.*?)\r?\n### Gap Priorities').Groups[1].Value
$rows = @($section -split '\r?\n' | Where-Object { $_.StartsWith('|') })
if ($rows.Count -ne 32) { throw 'Expected 30 feature rows and two header rows.' }
$features = @{}
foreach ($row in $rows | Select-Object -Skip 2) {
    $cells = @($row.Trim('|') -split '\|' | ForEach-Object { $_.Trim() })
    if ($cells.Count -ne 6) { throw 'Invalid parity table width.' }
    $features[$cells[0]] = @($cells[1].Trim('*'), $cells[2].Trim('*'))
}
foreach ($name in @('DLL cache', 'Stack and heap alignment')) {
    if (($features[$name] -join ',') -ne 'Implemented,Implemented') { throw "Incorrect status: $name" }
}
if (($features['Exception unwinding / SEH'] -join ',') -ne 'Partial,Missing') { throw 'Exception support is overstated or outdated.' }
foreach ($configuration in @('Release', 'Debug')) {
    $summary = Get-Content -LiteralPath (Join-Path $env:ARM64EMU_WORKSPACE "build/x64-parity/$configuration/summary.json") -Raw | ConvertFrom-Json
    $passed = @($summary.tests | Where-Object status -EQ 'passed').Count
    $skipped = @($summary.tests | Where-Object status -EQ 'skipped').Count
    $errors = @($summary.tests | Where-Object { $_.status -notin @('passed', 'skipped') }).Count
    if ($passed -ne 26 -or $skipped -ne 2 -or $errors -ne 0) { throw 'Saved evidence is not green.' }
    if (-not $report.Contains("| $configuration | 28 | 26 | 0 | 2 | 0 |")) { throw 'Report totals disagree with the verified results.' }
}
foreach ($excluded in @('### Exact Failing Cases', 'defects are unresolved', 'reg.exe', 'sparse-checkout', 'shared-registry-baseline', 'Reproduction')) {
    if ($report.Contains($excluded)) { throw "Stale or out-of-scope report content: $excluded" }
}
foreach ($match in [regex]::Matches($report, '\[[^\]]+\]\(([^)]+)\)')) {
    $target = $match.Groups[1].Value
    if ($target -match '^https?://|^#') { continue }
    $relative = [Uri]::UnescapeDataString(($target -split '#', 2)[0])
    if (-not (Test-Path -LiteralPath (Join-Path (Split-Path $reportPath -Parent) $relative) -PathType Leaf)) {
        throw "Broken report link: $target"
    }
}
'Report statuses, measured outcomes, scope, and source links validated.'
```

Also run the editor diagnostics tool on the report and the three touched Python files. Read the final diff for stale statements that are not covered by these exact-string checks; in particular, no passage may still describe caught x64 exceptions or the cache metadata assertion as failing.

- [x] **Step 7: Commit the tested Qiling revision and report in the parent**

Ensure Task 1 and Task 2 source commits are present and Qiling has no uncommitted changes. Use the execution workflow's review gates before making the final commit.

```powershell
git -C (Join-Path $env:ARM64EMU_WORKSPACE 'Qiling') status --short
git -C $env:ARM64EMU_WORKSPACE diff --check
git -C $env:ARM64EMU_WORKSPACE diff --submodule=log -- Qiling docs/windows-x64-arm64-support-matrix.md
git -C $env:ARM64EMU_WORKSPACE add -- Qiling docs/windows-x64-arm64-support-matrix.md
git -C $env:ARM64EMU_WORKSPACE commit --only -m 'fix: restore verified Windows x64 loader behavior' -- Qiling docs/windows-x64-arm64-support-matrix.md
git -C $env:ARM64EMU_WORKSPACE show --stat --oneline HEAD
git -C $env:ARM64EMU_WORKSPACE status --short
Pop-Location
```

Check each command's exit code and verify that the commit contains only the intended gitlink/report changes. Do not include pending plan/specification edits unless separately requested. No push is part of this plan.

## Spec Coverage and Plan Self-Review

| Specification requirement | Task and check |
| --- | --- |
| Correct cold cache descriptors and five-field compatibility | Task 1 synthetic cold test, real TestCache assertions, and unchanged cache schema. |
| Fresh narrow/wide command lines, private working buffer, old empty metadata | Task 1 retained-cache variants and the real cold/warm command-line test. |
| Supplied cache instance and validator actually used | Task 1 identity, restore-count, real restore spy, and existing no-save assertions. |
| x64 return slot, shadow space, stack bounds, and init_sp | Task 2 ordinary-EXE frame test and four-line loader branch. |
| Independent of dependency success/failure or absence | Task 2 preloader cases and real dependency CPU execution. |
| Full CPU context and distinct x64/ARM64 failure policy | Task 2 GPR/vector/flags checks and ARM64 failure assertion. |
| Preserve x86/ARM64, DLL, driver, shellcode entry paths | Task 2 synthetic alternate targets and existing shellcode/state/ABI tests. |
| Both return-from-main stop modes | Task 2 synthetic returns and two unchanged original PE tests. |
| Original failures fixed on Release and Debug | Task 3 complete original x64 selection with exactly 26 passes and two named skips. |
| Real ARM64 normal and cold/warm acceptance retained | Task 3 explicit full Windows ARM64 selections on both backends. |
| Current-state, status-column parity report only | Task 3 literal replacements, evidence checks, and scoped final commit. |

All code steps supply snippets or exact edits; the synthetic metadata helpers are defined in their own task. No runtime change, acceptance pass, or implementation commit is implied by the existence of this plan. Obtain the user's execution choice before starting Task 1.