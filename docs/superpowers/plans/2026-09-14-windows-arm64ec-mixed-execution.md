# Windows ARM64EC Mixed-Execution Foundation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Execute the three approved no-CRT ARM64EC/x64 fixture arrangements in one coherent emulated Windows process, uncached on Cortex-A72 with both local Unicorn backends, without regressing existing single-ISA workflows.

**Architecture:** Qiling owns one Windows process, a shared address space, and an outer coordinator driving existing ARM64 and x64 Unicorn engines. Checked PE views classify sub-page code ranges; compiler-generated entry/exit thunks perform signature conversion, while documented helpers perform engine and return-state handoffs. Start with conservative bounded execution and retain the early feasibility gate as a prerequisite for all Windows integration.

**Tech Stack:** Windows x64 host; existing Visual Studio 2022 MSVC/Windows SDK toolchain; local Unicorn C API and Python binding; Python 3.13 workspace virtual environment; Qiling, pefile, Capstone, unittest, Acutest, multiprocess, and PowerShell 7.

## Global Constraints

The following requirements are copied from the [approved specification](../specs/2026-09-14-windows-arm64ec-mixed-execution-design.md), with line wrapping normalized.

- Keep the Windows x64 host and local Release/Debug Unicorn backends.
- Run ARM64EC instructions on Cortex-A72. Keep the same explicit CPU model throughout an acceptance run; do not select `MAX` to manufacture success.
- Execute actual compiler-generated ARM64EC and x64 code, including entry, exit, and applicable adjustor thunks and fast-forward sequences.
- Support linked mixed code in one image and mixed executable/DLL processes.
- Use one logical process and a single actively executing guest thread at a time. Nested callbacks are required; a new general scheduler is not.
- Validate and apply the Arm64X alternate view needed by the selected Windows system dependencies. Leave source files and native views intact.
- Reject hybrid DLL-cache use until stage 2 implements its full contract.
- No bulk copy at each ISA transition is an acceptable substitute.
- Do not recursively call an emulator from an engine callback to handle a nested guest call.
- An invalid-instruction exception alone is not an ISA detector.
- Foundation runs are uncached.
- Verify installed files without requiring original acquisition directories.
- Preserve existing fixture contents and hashes; do not distribute Microsoft binaries or registry hives or use host-native execution of guest code.
- Both `/MT` and `/MD` remain requirements of the overall goal.
- Completing the foundation alone must not be reported as ARM64/ARM64EC feature parity.

Generated samples/manifests belong under `build/guests/arm64ec_windows`; private installed fixtures belong under `Qiling/examples/rootfs/arm64ec_windows`. Stages 2 and 3 retain separate specifications, approval gates, and plans. This plan does not implement CRT startup, hybrid DLL caching, cross-ISA exceptions, a general scheduler, CFG enforcement, persistent snapshots, or general debugger support. Unsupported operations must fail before partial work is reported as success.

---

## Execution Rules

- Written-spec approval was given through the user's writing-plans invocation on 2026-09-14. Plan authoring is not authorization to execute the implementation.
- At execution handoff, use the worktree skill to establish isolation or obtain explicit in-place approval. Do not create a branch or change submodule checkouts during planning.
- The parent repository and the Qiling and Unicorn submodules have separate commits. Commit commands below are execution checkpoints, not commands performed while writing this plan. Do not commit unrelated changes or private artifacts.
- Before each test edit, record owner/language, fixture architecture, independent oracle, and the exact next selector/backend, as required by [test-writing practices](../../test-writing-practices.md).
- Run a new failing behavior check before its production change, rerun the identical selector immediately afterward, and then run the enclosing class. Missing tools, missing fixtures, import failures, and wrong DLL selection are prerequisite failures, not a useful red test.
- Task 1 is a capability experiment against existing public APIs. It can pass without a production fix. Record that outcome honestly and establish sensitivity with the specified isolated mutations.
- Stop at a failed feasibility, SDK, metadata, or real-dependency gate. Preserve reduced evidence and seek an approved design amendment when a local repair cannot satisfy the contract. Do not switch to a Unicorn-native coordinator or silently narrow the matrix.
- All steps remain unchecked until actually executed and verified. Do not execute guest builds or emulator probes merely to mark this planning document complete.

## File Responsibilities

Existing owners remain in place. New production files have distinct responsibilities; do not split the existing PE loader or create another build/collection stack as incidental cleanup.

| Owner | Exact file(s) | Responsibility |
| --- | --- | --- |
| Existing Unicorn native suite | [test_mem.c](../../../Unicorn/tests/unit/test_mem.c) | Public shared-pointer, permissions, unmap/remap, and translation-cache proof. |
| Existing Unicorn Python regression suite | [memmap.py](../../../Unicorn/tests/regress/memmap.py), [hook_raises_exception.py](../../../Unicorn/tests/regress/hook_raises_exception.py) | Host-buffer lifetime, same-page routing, and callback exception behavior. |
| Existing Qiling memory owner | [memory.py](../../../Qiling/qiling/os/memory.py) | Add a private shared-backing owner; keep one logical map and the unchanged single-engine path. |
| New selected-view module | `Qiling/qiling/loader/pe_arm64ec.py` | Validated final-image classification, private Arm64X transformation, checked metadata, and executable-range index. No emulator scheduling. |
| New context module | `Qiling/qiling/os/windows/arm64ec_context.py` | Full-width engine snapshots and the documented EC/x64 register overlay. No PE parsing or signature conversion. |
| New coordinator module | `Qiling/qiling/os/windows/arm64ec.py` | Engine selection, bounded execution, helper dispatch, handoff/return records, and process-wide failure/stop state. |
| Existing construction/hooks | [core.py](../../../Qiling/qiling/core.py), [core_hooks.py](../../../Qiling/qiling/core_hooks.py) | Early opt-in selection, active-ISA access, logical hook registrations, and explicit unsupported-operation guards. |
| Existing PE owner | [pe.py](../../../Qiling/qiling/loader/pe.py) | Consume selected views, publish/rollback module state, initialize helpers and imports, and retain both exception-table identities. |
| Existing Windows state | [windows.py](../../../Qiling/qiling/os/windows/windows.py), [thread.py](../../../Qiling/qiling/os/windows/thread.py), [fncc.py](../../../Qiling/qiling/os/windows/fncc.py), [processthreadsapi.py](../../../Qiling/qiling/os/windows/dlls/kernel32/processthreadsapi.py) | Stable x64-layout process state, shared TEB, active-entry-ABI API dispatch, required initialization, and observed termination. |
| Existing CLI | [cli.py](../../../Qiling/qiling/cli.py); [qltool](../../../Qiling/qltool) remains its launcher | Explicit `--windows-arm64ec`; default invocation remains single ISA. |
| Existing builder | [build-windows-arm64.ps1](../../../.vscode/build-windows-arm64.ps1) | Add an opt-in `Arm64EC` sample set with separate EC/x64 compilation and artifact identities. |
| New guest sources | `Qiling/examples/src/windows/arm64ec/fixture.h`, `fixture.c`, `entry.c`, `adjustor.cpp` in that directory | Shared bounded ABI workload, executable entry, DLL initialization, and a compiler-generated adjustor-thunk case. |
| Existing collection/setup | [dllscollector.py](../../../Qiling/examples/scripts/dllscollector.py), [setup-windows-arm64-md.ps1](../../../.vscode/setup-windows-arm64-md.ps1) | Extend selected-view dependency closure and isolated setup/verify contracts. |
| New hybrid test boundary | `Qiling/tests/test_windows_arm64ec.py` | Focused hybrid memory, metadata, context, coordinator, and Windows contract classes. Import helpers, not TestCase classes. |
| New real fixture test boundary | `Qiling/tests/test_windows_arm64ec_integration.py` | Builder/setup/task contracts and bounded real mixed-execution acceptance. Reuse existing staging and child-process helpers. |
| Existing workflows/docs | [tasks.json](../../../.vscode/tasks.json), [README.md](../../../README.md), [support assessment](../../windows-x64-arm64-support-matrix.md) | Additive workflows, exact selection, and measured foundation status without claiming parity. |

Only change an additional DLL API owner when a selected fixture demonstrates a specific missing contract. Add its exact regression to the current task before repairing it. Do not preemptively add Windows API families.

## Shared Runbook

Run from the workspace root in a dedicated PowerShell test terminal. The functions below are session helpers, not additional repository files. They restore environment variables and working directory after each call. Resolve the actual execution checkout at the start rather than assuming the planning checkout path.

```powershell
$workspace = (Get-Location).Path
$python = Join-Path $workspace '.venv/Scripts/python.exe'
$cmake = Join-Path ${env:ProgramFiles} 'Microsoft Visual Studio/2022/Community/Common7/IDE/CommonExtensions/Microsoft/CMake/CMake/bin/cmake.exe'
$ctest = Join-Path (Split-Path -Parent $cmake) 'ctest.exe'
foreach ($requiredFile in @($python, $cmake, $ctest)) {
    if (-not (Test-Path -LiteralPath $requiredFile -PathType Leaf)) {
        throw "Required execution tool is absent: $requiredFile"
    }
}

function Invoke-PlanTests {
    param(
        [ValidateSet('Release', 'Debug')][string]$Configuration,
        [ValidateSet('Qiling', 'Unicorn')][string]$Suite = 'Qiling',
        [Parameter(Mandatory)][string[]]$Selectors,
        [string]$LogPath
    )
    $values = @{
        ARM64EMU_WORKSPACE = $workspace
        PYTHONPATH = (Join-Path $workspace 'Unicorn/bindings/python')
        LIBUNICORN_PATH = (Join-Path $workspace "build/$Configuration")
        QL_WINDOWS_ARM64_SAMPLE = (Join-Path $workspace 'build/guests/arm64_windows/hello.exe')
        QL_WINDOWS_ARM64_ROOTFS = (Join-Path $workspace 'Qiling/examples/rootfs/arm64_windows')
        QL_WINDOWS_ARM64_MD_SAMPLE = (Join-Path $workspace 'build/guests/arm64_windows_md/hello.exe')
        QL_WINDOWS_ARM64_MD_ROOTFS = (Join-Path $workspace 'Qiling/examples/rootfs/arm64_windows_md')
        QL_WINDOWS_ARM64_MD_UCRT = (Join-Path $workspace 'build/windows11-arm64-23h2-ucrt/ucrtbase.dll')
        QL_WINDOWS_ARM64_CPP_SAMPLES = (Join-Path $workspace 'build/guests/arm64_windows_cpp/samples.json')
        QL_WINDOWS_ARM64_CPP_ROOTFS = (Join-Path $workspace 'Qiling/examples/rootfs/arm64_windows_cpp')
        QL_WINDOWS_ARM64EC_SAMPLES = (Join-Path $workspace 'build/guests/arm64ec_windows/samples.json')
        QL_WINDOWS_ARM64EC_ROOTFS = (Join-Path $workspace 'Qiling/examples/rootfs/arm64ec_windows')
    }
    $previous = @{}
    foreach ($name in $values.Keys) {
        $previous[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
        [Environment]::SetEnvironmentVariable($name, $values[$name], 'Process')
    }
    $testDirectory = if ($Suite -eq 'Qiling') { 'Qiling/tests' } else { 'Unicorn/tests/regress' }
    Push-Location (Join-Path $workspace $testDirectory)
    try {
        if ($LogPath) {
            & $python -m unittest -v @Selectors 2>&1 | Tee-Object -FilePath $LogPath
        } else {
            & $python -m unittest -v @Selectors
        }
        if ($LASTEXITCODE -ne 0) { throw "$Suite/$Configuration failed: $Selectors" }
    } finally {
        Pop-Location
        foreach ($name in $previous.Keys) {
            [Environment]::SetEnvironmentVariable($name, $previous[$name], 'Process')
        }
    }
}

function Build-PlanNativeTest {
    param([ValidateSet('Release', 'Debug')][string]$Configuration)
    & $cmake --build (Join-Path $workspace 'build') --config $Configuration --target test_mem --parallel 8
    if ($LASTEXITCODE -ne 0) { throw "test_mem/$Configuration build failed" }
}
```

Before accepting backend-specific results, record `qiling.__file__`, `unicorn.__file__`, and the loaded ctypes library's `_name` from `unicorn.unicorn_py3.unicorn.uclib`. Compare resolved paths with the selected checkout and `build/Release` or `build/Debug`; printing environment variables alone is insufficient. Use the existing setup verification as the model. Do not run pip with the source-binding `PYTHONPATH` set.

## Task 1: Prove Two-Engine Feasibility Before Windows Changes

**Files:**
- Modify/test: [test_mem.c](../../../Unicorn/tests/unit/test_mem.c), beside `test_mem_protect_map_ptr` and in `TEST_LIST`.
- Modify/test: [memmap.py](../../../Unicorn/tests/regress/memmap.py), extend `MemMap`.
- Reuse: [hook_raises_exception.py](../../../Unicorn/tests/regress/hook_raises_exception.py).

**Interfaces:**
- Consumes: `uc_mem_map_ptr`, `uc_mem_protect`, `uc_mem_unmap`, `uc_ctl_remove_cache`, `uc_emu_start`, Python `Uc.mem_map_ptr(address, size, perms, ptr)`, and `Uc.emu_start(begin, until, timeout=0, count=0)`.
- Produces: registered native selector `test_mixed_engine_shared_memory` and Python selectors `memmap.MemMap.test_mixed_engine_handoffs`, `test_mixed_page_decode_boundary`, and `test_mixed_engine_callback_error`. This task adds tests, not a Windows process or a new engine API.

**Owner/language:** Unicorn C for native shared-memory semantics; Unicorn Python for pointer ownership, routing through public binding calls, and callback propagation. **Oracle:** exact guest-written values, PCs, ordered engine visits, and specific errors on A72/x64.

- [x] **Step 1: Add the native shared-pointer probe and its registration.**

Add explicit ARM64/x86 headers if not supplied by the local test header. Use `TEST_ASSERT` for prerequisites which cannot safely continue, and release both engines before releasing host backing. Add this test beside the existing map-pointer case:

```c
static void test_mixed_engine_shared_memory(void)
{
    uc_engine *arm_engine = NULL;
    uc_engine *x64_engine = NULL;
    uint8_t *backing = calloc(1, 0x2000);
    uint64_t data_address = 0x2000;
    uint64_t value = 0x11223344;
    uint32_t actual = 0;
    const uint8_t arm_store[] = {0x01, 0x00, 0x00, 0xb9};
    const uint8_t x64_increment[] = {0xff, 0x01};
    uc_err status;

    TEST_ASSERT(backing != NULL);
    status = uc_open(UC_ARCH_ARM64, UC_MODE_ARM, &arm_engine);
    if (status != UC_ERR_OK) {
        TEST_CHECK(status == UC_ERR_OK);
        free(backing);
        return;
    }
    status = uc_open(UC_ARCH_X86, UC_MODE_64, &x64_engine);
    if (status != UC_ERR_OK) {
        TEST_CHECK(status == UC_ERR_OK);
        OK(uc_close(arm_engine));
        free(backing);
        return;
    }
    OK(uc_ctl_set_cpu_model(arm_engine, UC_CPU_ARM64_A72));
    OK(uc_mem_map_ptr(arm_engine, 0x1000, 0x2000, UC_PROT_ALL, backing));
    OK(uc_mem_map_ptr(x64_engine, 0x1000, 0x2000, UC_PROT_ALL, backing));
    OK(uc_mem_write(arm_engine, 0x1000, arm_store, sizeof(arm_store)));
    OK(uc_mem_write(x64_engine, 0x1100, x64_increment, sizeof(x64_increment)));
    OK(uc_reg_write(arm_engine, UC_ARM64_REG_X0, &data_address));
    OK(uc_reg_write(arm_engine, UC_ARM64_REG_X1, &value));
    OK(uc_reg_write(x64_engine, UC_X86_REG_RCX, &data_address));
    OK(uc_emu_start(arm_engine, 0x1000, 0x1004, 0, 1));
    OK(uc_mem_read(x64_engine, data_address, &actual, sizeof(actual)));
    TEST_CHECK(LEINT32(actual) == 0x11223344);
    OK(uc_emu_start(x64_engine, 0x1100, 0x1102, 0, 1));
    OK(uc_mem_read(arm_engine, data_address, &actual, sizeof(actual)));
    TEST_CHECK(LEINT32(actual) == 0x11223345);

    OK(uc_mem_protect(arm_engine, data_address, 0x1000, UC_PROT_READ));
    OK(uc_mem_protect(x64_engine, data_address, 0x1000, UC_PROT_READ));
    uc_assert_err(UC_ERR_WRITE_PROT, uc_emu_start(arm_engine, 0x1000, 0x1004, 0, 1));
    uc_assert_err(UC_ERR_WRITE_PROT, uc_emu_start(x64_engine, 0x1100, 0x1102, 0, 1));
    OK(uc_mem_unmap(arm_engine, data_address, 0x1000));
    OK(uc_mem_unmap(x64_engine, data_address, 0x1000));
    uc_assert_err(UC_ERR_READ_UNMAPPED, uc_mem_read(arm_engine, data_address, &actual, sizeof(actual)));
    uc_assert_err(UC_ERR_READ_UNMAPPED, uc_mem_read(x64_engine, data_address, &actual, sizeof(actual)));
    OK(uc_close(x64_engine));
    OK(uc_close(arm_engine));
    free(backing);
}
```

Insert this extension after the two unmapped-read assertions and before engine closure. Add `uint8_t *replacement = NULL;` to the declarations, and free it only after both engines are closed. This is a deliberate coordinator-managed invalidation contract, not a claim of automatic peer-engine invalidation.

```c
replacement = calloc(1, 0x1000);
if (replacement == NULL) {
    TEST_CHECK(replacement != NULL);
    OK(uc_close(x64_engine));
    OK(uc_close(arm_engine));
    free(backing);
    return;
}
OK(uc_mem_map_ptr(arm_engine, data_address, 0x1000, UC_PROT_ALL, replacement));
OK(uc_mem_map_ptr(x64_engine, data_address, 0x1000, UC_PROT_ALL, replacement));
value = 0x55667788;
OK(uc_mem_write(arm_engine, data_address, &value, 4));
OK(uc_mem_read(x64_engine, data_address, &actual, 4));
TEST_CHECK(LEINT32(actual) == 0x55667788);
memcpy(&actual, backing + 0x1000, 4);
TEST_CHECK(LEINT32(actual) == 0x11223345);
OK(uc_emu_start(arm_engine, 0x1000, 0x1004, 0, 1));
{
    uint64_t patch_address = 0x1000;
    uint64_t replacement_instruction = 0xb9000002;
    uint64_t replacement_value = 0x66778899;
    const uint8_t patch_code[] = {0x89, 0x11};
    OK(uc_mem_write(x64_engine, 0x1140, patch_code, sizeof(patch_code)));
    OK(uc_reg_write(x64_engine, UC_X86_REG_RCX, &patch_address));
    OK(uc_reg_write(x64_engine, UC_X86_REG_RDX, &replacement_instruction));
    OK(uc_reg_write(arm_engine, UC_ARM64_REG_X2, &replacement_value));
    OK(uc_emu_start(x64_engine, 0x1140, 0x1142, 0, 1));
    OK(uc_ctl_remove_cache(arm_engine, 0x1000, 0x1004));
    OK(uc_ctl_remove_cache(x64_engine, 0x1000, 0x1004));
    OK(uc_emu_start(arm_engine, 0x1000, 0x1004, 0, 1));
    OK(uc_mem_read(x64_engine, data_address, &actual, 4));
    TEST_CHECK(LEINT32(actual) == 0x66778899);
}
```

Register the exact selector:

```c
{"test_mixed_engine_shared_memory", test_mixed_engine_shared_memory},
```

- [x] **Step 2: Build and run the native gate on both configurations.**

```powershell
foreach ($configuration in @('Release', 'Debug')) {
    Build-PlanNativeTest -Configuration $configuration
    & (Join-Path $workspace "build/$configuration/test_mem.exe") test_mixed_engine_shared_memory
    if ($LASTEXITCODE -ne 0) { throw "Shared memory feasibility failed: $configuration" }
}
```

Expected: exact values and memory errors pass. A fault in setup or cleanup is a failed gate. If a public native interface is defective, retain this reduction, make the smallest owning-engine repair, rebuild, and rerun before adding loader changes. Do not report a red/green implementation cycle if the existing engine already passes.

- [x] **Step 3: Add a dependent ARM64-to-x64-to-ARM64 Python handoff probe.**

Add `ctypes`, explicit ARM64/x64 register constants, and this method to `MemMap`. This is a scheduling probe, not an ARM64EC ABI implementation; each engine's input registers are initialized explicitly.

```python
def test_mixed_engine_handoffs(self):
    backing = ctypes.create_string_buffer(0x1000)
    arm_engine = Uc(UC_ARCH_ARM64, UC_MODE_ARM)
    x64_engine = Uc(UC_ARCH_X86, UC_MODE_64)
    arm_engine.ctl_set_cpu_model(UC_CPU_ARM64_A72)
    engines = {'arm64ec': arm_engine, 'x64': x64_engine}
    for engine in engines.values():
        engine.mem_map_ptr(0x1000, 0x1000, UC_PROT_ALL, ctypes.addressof(backing))
    arm_engine.mem_write(0x1000, bytes.fromhex('010000b960011fd6'))
    arm_engine.mem_write(0x1020, bytes.fromhex('ff01ffe0'))
    arm_engine.mem_write(0x1040, bytes.fromhex('020040b9'))
    arm_engine.reg_write(UC_ARM64_REG_X0, 0x1800)
    arm_engine.reg_write(UC_ARM64_REG_X1, 0x11223344)
    arm_engine.reg_write(UC_ARM64_REG_X11, 0x1020)
    x64_engine.reg_write(UC_X86_REG_RCX, 0x1800)
    x64_engine.reg_write(UC_X86_REG_RAX, 0x1040)
    ranges = ((0x1000, 0x1008, 'arm64ec'),
              (0x1020, 0x1024, 'x64'),
              (0x1040, 0x1044, 'arm64ec'))
    visits = []
    address = 0x1000
    try:
        for step in range(5):
            selected = next(item for item in ranges if item[0] <= address < item[1])
            _, end, isa = selected
            engine = engines[isa]
            visits.append((isa, address))
            engine.emu_start(address, end, count=1)
            pc_register = UC_ARM64_REG_PC if isa == 'arm64ec' else UC_X86_REG_RIP
            address = engine.reg_read(pc_register)
        self.assertEqual(address, 0x1044)
        self.assertEqual(arm_engine.reg_read(UC_ARM64_REG_X2), 0x11223345)
        self.assertEqual(visits, [('arm64ec', 0x1000), ('arm64ec', 0x1004),
                                 ('x64', 0x1020), ('x64', 0x1022),
                                 ('arm64ec', 0x1040)])
    finally:
        for engine in engines.values():
            engine.mem_unmap(0x1000, 0x1000)
```

Add the adversarial adjacent-range method. The x64 NOP ends before the `int3` padding; the four bytes at `0x1004` are independently checked as invalid A64. Running directly at that location on ARM is the negative control, not the routing mechanism.

```python
def test_mixed_page_decode_boundary(self):
    backing = ctypes.create_string_buffer(0x1000)
    arm_engine = Uc(UC_ARCH_ARM64, UC_MODE_ARM)
    x64_engine = Uc(UC_ARCH_X86, UC_MODE_64)
    arm_engine.ctl_set_cpu_model(UC_CPU_ARM64_A72)
    for engine in (arm_engine, x64_engine):
        engine.mem_map_ptr(0x1000, 0x1000, UC_PROT_ALL, ctypes.addressof(backing))
    arm_engine.mem_write(0x1000, bytes.fromhex('e00080520f1f00cc'))
    try:
        arm_engine.emu_start(0x1000, 0x1004, count=1)
        self.assertEqual(arm_engine.reg_read(UC_ARM64_REG_PC), 0x1004)
        self.assertEqual(arm_engine.reg_read(UC_ARM64_REG_W0), 7)
        x64_engine.emu_start(0x1004, 0x1007, count=1)
        self.assertEqual(x64_engine.reg_read(UC_X86_REG_RIP), 0x1007)
        with self.assertRaises(UcError) as failure:
            arm_engine.emu_start(0x1004, 0x1008, count=1)
        self.assertEqual(failure.exception.errno, UC_ERR_EXCEPTION)
    finally:
        for engine in (arm_engine, x64_engine):
            engine.mem_unmap(0x1000, 0x1000)
```

Amendment note (2026-09-14): local Cortex-A72 measurements for bytes `0f1f00cc` at `0x1004` returned `UC_ERR_EXCEPTION` (errno 21), not the originally assumed `UC_ERR_INSN_INVALID`; the user explicitly approved this Task1 oracle correction only.

Check these exact bytes with the existing Capstone disassemblers before running. If the selected A72 backend decodes the negative-control word, replace only that adversarial fixture with a independently verified source-invalid/target-valid sequence; retain both the negative control and adjacent-range boundary. Do not use an instruction exception to select an ISA.

- [x] **Step 4: Add callback/stop assertions and run the complete binding gate.**

Add this complete binding callback test. The owner must not start the ARM leg after a callback failure; a separate explicit stop case checks that a pause is distinguishable from a completed instruction.

```python
def test_mixed_engine_callback_error(self):
    for raises in (True, False):
        with self.subTest(raises=raises):
            backing = ctypes.create_string_buffer(0x1000)
            arm_engine = Uc(UC_ARCH_ARM64, UC_MODE_ARM)
            x64_engine = Uc(UC_ARCH_X86, UC_MODE_64)
            arm_engine.ctl_set_cpu_model(UC_CPU_ARM64_A72)
            for engine in (arm_engine, x64_engine):
                engine.mem_map_ptr(0x1000, 0x1000, UC_PROT_ALL, ctypes.addressof(backing))
            x64_engine.mem_write(0x1020, bytes.fromhex('ff01'))
            arm_engine.mem_write(0x1040, bytes.fromhex('020040b9'))
            x64_engine.reg_write(UC_X86_REG_RCX, 0x1800)
            arm_engine.reg_write(UC_ARM64_REG_X0, 0x1800)
            arm_engine.reg_write(UC_ARM64_REG_X2, 0x99887766)
            visits = []

            def on_code(engine, address, size, data):
                visits.append(('x64', address))
                if raises:
                    raise ValueError('handoff callback')
                engine.emu_stop()

            handle = x64_engine.hook_add(UC_HOOK_CODE, on_code)
            try:
                if raises:
                    with self.assertRaisesRegex(ValueError, 'handoff callback'):
                        x64_engine.emu_start(0x1020, 0x1022, count=1)
                else:
                    x64_engine.emu_start(0x1020, 0x1022, count=1)
                self.assertEqual(visits, [('x64', 0x1020)])
                self.assertEqual(x64_engine.reg_read(UC_X86_REG_RIP), 0x1020)
                self.assertEqual(arm_engine.reg_read(UC_ARM64_REG_X2), 0x99887766)
                self.assertEqual(bytes(arm_engine.mem_read(0x1800, 4)), b'\0' * 4)
            finally:
                x64_engine.hook_del(handle)
                for engine in (arm_engine, x64_engine):
                    engine.mem_unmap(0x1000, 0x1000)
```

```powershell
foreach ($configuration in @('Release', 'Debug')) {
    Invoke-PlanTests -Configuration $configuration -Suite Unicorn -Selectors @(
        'memmap.MemMap', 'hook_raises_exception'
    )
}
```

Expected: shared writes, live buffer lifetime, exact routing, permissions, remap, patched execution, and whole-loop stop/error behavior are established on both backends. Establish sensitivity in a disposable test-only copy by giving x64 a different backing buffer, by suppressing peer invalidation after the guest code write, and by deliberately starting ARM at the negative-control target. Record which exact assertion/error each mutation triggers; delete only that disposable copy afterward.

- [x] **Step 5: Review the feasibility evidence and commit only its verified changes.**

```powershell
git -C Unicorn add tests/unit/test_mem.c tests/regress/memmap.py
git -C Unicorn commit -m "test: prove mixed-engine shared-memory and routing contracts"
```

The next task is authorized only when every feasibility clause has concrete Release and Debug evidence. If the conservative public-API strategy fails, stop here with the reduced reproduction and an amendment request. A passing pair of unrelated single-engine samples is not this gate.

## Task 2: Own Shared Memory and Executable-Write Coherence

**Files:**
- Modify: [memory.py](../../../Qiling/qiling/os/memory.py), add `SharedMemory` beside `QlMemoryManager`; leave existing calls single-engine until Task 8 connects the strategy.
- Create/test: `Qiling/tests/test_windows_arm64ec.py`, class `SharedMemoryTests`.

**Interfaces:**
- Consumes: Task 1's proven two-engine mapping and cache APIs.
- Produces: `SharedMemory(engines: Sequence[Uc], page_size: int = 0x1000)` with `map(address: int, size: int, perms: int) -> None`, `unmap(address: int, size: int) -> None`, `protect(address: int, size: int, perms: int) -> None`, `read(address: int, size: int) -> bytearray`, `write(address: int, data: bytes) -> None`, `before_resume() -> None`, `ensure_healthy() -> None`, and `close() -> None`.
- Produces: `failed: Optional[Exception]`. Any failed two-engine mutation latches this error; the coordinator must call `ensure_healthy()` before every resume. Public MMIO and persistent memory snapshots are outside this strategy's supported contract.

- [x] **Step 1: Add the shared-data, partial-unmap, and failed-protection tests.**

Use real engines, not a mocked memory manager. Add the following imports/helper and tests to the new test module. The private `_engines` helper is local to this module and is also used by the later context/coordinator classes.

```python
import ctypes
import unittest
from unittest.mock import patch

from unicorn import Uc, UcError, UC_ARCH_ARM64, UC_ARCH_X86, UC_MODE_ARM, UC_MODE_64
from unicorn import UC_PROT_ALL, UC_PROT_READ, UC_ERR_ARG, UC_ERR_READ_UNMAPPED
from unicorn.arm64_const import UC_CPU_ARM64_A72, UC_ARM64_REG_X0, UC_ARM64_REG_X1
from qiling.os.memory import SharedMemory


def _engines():
    arm_engine = Uc(UC_ARCH_ARM64, UC_MODE_ARM)
    arm_engine.ctl_set_cpu_model(UC_CPU_ARM64_A72)
    return {'arm64ec': arm_engine, 'x64': Uc(UC_ARCH_X86, UC_MODE_64)}


class SharedMemoryTests(unittest.TestCase):
    def setUp(self):
        self.engines = _engines()
        self.memory = SharedMemory(tuple(self.engines.values()))
        self.addCleanup(self.memory.close)

    def test_guest_write_visible_without_copy(self):
        self.memory.map(0x1000, 0x3000, UC_PROT_ALL)
        self.memory.write(0x1000, bytes.fromhex('010000b9'))
        arm_engine = self.engines['arm64ec']
        arm_engine.reg_write(UC_ARM64_REG_X0, 0x3000)
        arm_engine.reg_write(UC_ARM64_REG_X1, 0x11223344)
        self.memory.before_resume()
        arm_engine.emu_start(0x1000, 0x1004, count=1)
        self.assertEqual(self.engines['x64'].mem_read(0x3000, 4), b'\x44\x33\x22\x11')

    def test_middle_page_remap_has_a_new_lifetime(self):
        self.memory.map(0x1000, 0x3000, UC_PROT_ALL)
        self.memory.write(0x1000, b'left')
        self.memory.write(0x2000, b'old!')
        self.memory.write(0x3000, b'right')
        self.memory.unmap(0x2000, 0x1000)
        for engine in self.engines.values():
            with self.assertRaises(UcError) as failure:
                engine.mem_read(0x2000, 4)
            self.assertEqual(failure.exception.errno, UC_ERR_READ_UNMAPPED)
        self.memory.map(0x2000, 0x1000, UC_PROT_ALL)
        self.assertEqual(self.memory.read(0x2000, 4), b'\0' * 4)
        self.assertEqual(self.memory.read(0x1000, 4), b'left')
        self.assertEqual(self.memory.read(0x3000, 5), b'right')

    def test_failed_second_engine_protection_prevents_resume(self):
        self.memory.map(0x1000, 0x1000, UC_PROT_ALL)
        with patch.object(self.engines['x64'], 'mem_protect', side_effect=UcError(UC_ERR_ARG)):
            with self.assertRaises(UcError):
                self.memory.protect(0x1000, 0x1000, UC_PROT_READ)
        with self.assertRaisesRegex(RuntimeError, 'hybrid address space is failed'):
            self.memory.before_resume()
```

Run `Invoke-PlanTests -Configuration Release -Selectors @('test_windows_arm64ec.SharedMemoryTests')`. Expected first failure: `SharedMemory` is absent. After adding the class shell, ensure the guest-write or failure-state assertions fail before completing the implementation; an import-only failure is not the final behavioral red evidence.

- [x] **Step 2: Implement page-owned shared backing and the failure latch.**

Keep strong backing references on both the owner and each mapped engine, so a failed cleanup cannot leave a live engine pointing into a released Python buffer. Add `ctypes`, `Sequence`, `Uc`, and `UC_HOOK_MEM_WRITE` imports to the existing memory module. Implement the owner below; no new framework or dependency is needed.

```python
class SharedMemory:
    def __init__(self, engines, page_size=0x1000):
        self.engines = tuple(engines)
        if len(self.engines) != 2 or page_size != 0x1000:
            raise ValueError('hybrid memory requires two engines and 4 KiB pages')
        self.page_size = page_size
        self.failed = None
        self._pages = {}
        self._mapped = {}
        self._dirty = set()
        self._hooks = []
        for engine in self.engines:
            engine._ql_shared_backing = {}
            handle = engine.hook_add(UC_HOOK_MEM_WRITE, self._guest_write)
            self._hooks.append((engine, handle))

    def ensure_healthy(self):
        if self.failed is not None:
            raise RuntimeError('hybrid address space is failed') from self.failed

    def _page_addresses(self, address, size):
        if address < 0 or size <= 0 or address % self.page_size or size % self.page_size:
            raise ValueError('hybrid memory range must be nonempty and page aligned')
        if address + size > 1 << 64:
            raise ValueError('hybrid memory range exceeds 64-bit address space')
        return range(address, address + size, self.page_size)

    def _mutate(self, action):
        self.ensure_healthy()
        try:
            action()
        except Exception as error:
            self.failed = error
            raise

    def map(self, address, size, perms):
        pages = tuple(self._page_addresses(address, size))
        if perms & ~UC_PROT_ALL or any(page in self._pages for page in pages):
            raise ValueError('invalid or overlapping hybrid mapping')

        def apply():
            for page in pages:
                backing = ctypes.create_string_buffer(self.page_size)
                self._pages[page] = (backing, perms)
                self._mapped[page] = set()
                for engine in self.engines:
                    engine.mem_map_ptr(page, self.page_size, perms, ctypes.addressof(backing))
                    engine._ql_shared_backing[page] = backing
                    self._mapped[page].add(engine)
                self._dirty.add(page)
        self._mutate(apply)

    def protect(self, address, size, perms):
        pages = tuple(self._page_addresses(address, size))
        if perms & ~UC_PROT_ALL or any(page not in self._pages for page in pages):
            raise ValueError('invalid hybrid protection range')

        def apply():
            for page in pages:
                for engine in self.engines:
                    engine.mem_protect(page, self.page_size, perms)
                backing, _ = self._pages[page]
                self._pages[page] = (backing, perms)
                self._dirty.add(page)
        self._mutate(apply)

    def unmap(self, address, size):
        pages = tuple(self._page_addresses(address, size))
        if any(page not in self._pages for page in pages):
            raise ValueError('unmapped hybrid range')

        def apply():
            for page in pages:
                for engine in self.engines:
                    engine.ctl_remove_cache(page, page + self.page_size)
                    engine.mem_unmap(page, self.page_size)
                    self._mapped[page].remove(engine)
                    del engine._ql_shared_backing[page]
                del self._mapped[page]
                del self._pages[page]
                self._dirty.discard(page)
        self._mutate(apply)

    def read(self, address, size):
        self.ensure_healthy()
        return self.engines[0].mem_read(address, size)

    def _note_write(self, address, size):
        if size <= 0:
            return
        first_page = address & ~(self.page_size - 1)
        for page in range(first_page, address + size, self.page_size):
            if page in self._pages and self._pages[page][1] & UC_PROT_EXEC:
                self._dirty.add(page)

    def _guest_write(self, engine, access, address, size, value, user_data):
        self._note_write(address, size)

    def write(self, address, data):
        self.ensure_healthy()
        self._note_write(address, len(data))
        self._mutate(lambda: self.engines[0].mem_write(address, bytes(data)))

    def before_resume(self):
        def apply():
            for page in tuple(self._dirty):
                for engine in self.engines:
                    engine.ctl_remove_cache(page, page + self.page_size)
                self._dirty.remove(page)
        self._mutate(apply)

    def close(self):
        errors = []
        for page, engines in tuple(self._mapped.items()):
            for engine in tuple(engines):
                try:
                    engine.mem_unmap(page, self.page_size)
                    engines.remove(engine)
                    del engine._ql_shared_backing[page]
                except Exception as error:
                    errors.append(error)
            if not engines:
                del self._mapped[page]
                del self._pages[page]
        for engine, handle in self._hooks:
            engine.hook_del(handle)
        self._hooks.clear()
        if errors:
            self.failed = errors[0]
            raise RuntimeError('hybrid memory cleanup failed') from errors[0]
```

`QlMemoryManager` remains responsible for `map_info`, labels, alignment, and free-space selection. Its later hybrid branches update map metadata only after this owner succeeds. This class deliberately uses page-sized backing objects to make partial unmaps and ownership straightforward; it never copies the address space during a handoff.

- [x] **Step 3: Run the same tests, then add executable-write and fault-injection cases.**

```powershell
Invoke-PlanTests -Configuration Release -Selectors @('test_windows_arm64ec.SharedMemoryTests')
```

Expected: all three initial contracts pass. Add independent methods for loader/API writes, inactive-peer guest writes, same-engine executable writes, and unmap/remap of warm code. Use `str w1,[x0]` versus `str w2,[x0]` from Task 1, warm the old code first, write via the peer's real `89 11` instruction, then call only `before_resume()` and assert the new store value. Assert that `ctl_remove_cache` was called on both engines using wrapping spies, not by substituting fake execution. Add map/unmap failure injection on the second engine and assert both the failure latch and retained backing references. Add protection tests for R, RW, and RX, with real guest write/fetch errors.

Use this remap result check after executing the old and replacement code at the same guest address:

```python
self.assertEqual(first_result, 0x11223344)
self.assertEqual(replacement_result, 0x66778899)
self.assertIsNot(old_backing, self.engines['x64']._ql_shared_backing[0x1000])
self.assertIs(self.engines['arm64ec']._ql_shared_backing[0x1000],
              self.engines['x64']._ql_shared_backing[0x1000])
```

Run the same class after every local addition; then run it on Debug. Expected: all memory operations either remain coherent or make every subsequent resume fail. No test should recover a poisoned process by clearing `failed`.

- [x] **Step 4: Commit the independently tested shared-memory owner.**

```powershell
git -C Qiling add qiling/os/memory.py tests/test_windows_arm64ec.py
git -C Qiling commit -m "feat: add coherent shared backing for hybrid Windows execution"
```

## Task 3: Classify Final Images and Index Executable Ranges

**Files:**
- Create: `Qiling/qiling/loader/pe_arm64ec.py`.
- Modify/test: `Qiling/tests/test_windows_arm64ec.py`, classes `HybridImageTests` and `ExecutableRangeTests`.
- Reuse without changing native behavior: [pe.py](../../../Qiling/qiling/loader/pe.py), `read_arm64_chpe_metadata`, `_require_mapped_rva`, and `_require_executable_rva`.
- Reuse fixture functions from [test_windows_arm64.py](../../../Qiling/tests/test_windows_arm64.py): `rewrite_sample`, `write_rva_bytes`, `find_executable_section`, `find_non_executable_section`, and `pack_arm64ec_metadata_v2`.

**Interfaces:**
- Produces: `classify_image(image: pefile.PE, path: str) -> str`, returning only `x64`, `arm64ec`, or `arm64x`; classification is not permission to execute an untransformed image.
- Produces: immutable `CodeRange(start: int, end: int, isa: str, image: str)`; metadata stores RVAs, while the process index returns VAs.
- Produces: immutable `EntryRange(start: int, end: int, entry: int)` and `HybridMetadata(version: int, fields: tuple[int, ...], ranges: tuple[CodeRange, ...], entries: tuple[EntryRange, ...], redirections: tuple[tuple[int, int], ...], helper_slots: tuple[tuple[str, int], ...])`.
- Produces: `read_hybrid_metadata(image: pefile.PE, path: str) -> Optional[HybridMetadata]` and `ExecutableRanges.register(image: str, base: int, ranges: Sequence[CodeRange]) -> None`, `remove(image: str) -> None`, `lookup(address: int) -> CodeRange`, `snapshot() -> tuple[CodeRange, ...]`.
- `CodeRange.isa` accepts `arm64`, `arm64ec`, or `x64`; `lookup()` rejects native-only `arm64` targets. Missing ranges never default to A64 because an address is aligned.

- [x] **Step 1: Add range-index tests with a shared-page boundary and atomic rejection.**

```python
from qiling.exception import QlErrorArch
from qiling.loader.pe_arm64ec import CodeRange, ExecutableRanges


class ExecutableRangeTests(unittest.TestCase):
    def test_same_page_ranges_keep_distinct_owners(self):
        index = ExecutableRanges()
        index.register('mixed.exe', 0x180000000, (
            CodeRange(0x1000, 0x1020, 'arm64ec', 'mixed.exe'),
            CodeRange(0x1020, 0x1040, 'x64', 'mixed.exe'),
            CodeRange(0x1040, 0x1060, 'arm64', 'mixed.exe'),
        ))
        self.assertEqual(index.lookup(0x18000101f).isa, 'arm64ec')
        self.assertEqual(index.lookup(0x180001020).isa, 'x64')
        with self.assertRaisesRegex(QlErrorArch, 'native-only ARM64'):
            index.lookup(0x180001040)
        with self.assertRaisesRegex(QlErrorArch, 'unclassified execution target'):
            index.lookup(0x180001060)

    def test_overlap_does_not_publish_partial_registration(self):
        index = ExecutableRanges()
        index.register('first.dll', 0x10000, (CodeRange(0, 0x20, 'x64', 'first.dll'),))
        before = index.snapshot()
        with self.assertRaisesRegex(QlErrorArch, 'overlapping executable ranges'):
            index.register('second.dll', 0x10010, (CodeRange(0, 0x20, 'arm64ec', 'second.dll'),))
        self.assertEqual(index.snapshot(), before)
        index.remove('first.dll')
        self.assertEqual(index.snapshot(), ())
```

Run `Invoke-PlanTests -Configuration Release -Selectors @('test_windows_arm64ec.ExecutableRangeTests')`; observe the failure before implementing the index. Implement registration using a sorted candidate tuple, validate all bounds/overlaps before assigning it, and derive removal from module ownership:

```python
from dataclasses import dataclass, replace
from qiling.exception import QlErrorArch


@dataclass(frozen=True)
class CodeRange:
    start: int
    end: int
    isa: str
    image: str


class ExecutableRanges:
    def __init__(self):
        self._ranges = ()

    def snapshot(self):
        return self._ranges

    def register(self, image, base, ranges):
        if any(item.image == image for item in self._ranges):
            raise QlErrorArch(f'{image}: duplicate executable registration')
        additions = tuple(replace(item, start=base + item.start,
                                  end=base + item.end, image=image) for item in ranges)
        for item in additions:
            if not 0 <= item.start < item.end <= 1 << 64 or item.isa not in ('arm64', 'arm64ec', 'x64'):
                raise QlErrorArch(f'{image}: invalid executable range {item.start:#x}-{item.end:#x}')
        candidate = tuple(sorted(self._ranges + additions, key=lambda item: item.start))
        if any(left.end > right.start for left, right in zip(candidate, candidate[1:])):
            raise QlErrorArch(f'{image}: overlapping executable ranges')
        self._ranges = candidate

    def remove(self, image):
        self._ranges = tuple(item for item in self._ranges if item.image != image)

    def lookup(self, address):
        for item in self._ranges:
            if item.start <= address < item.end:
                if item.isa == 'arm64':
                    raise QlErrorArch(f'{item.image}: native-only ARM64 target {address:#x}')
                return item
        raise QlErrorArch(f'unclassified execution target {address:#x}')
```

Rerun the identical selector immediately. The linear lookup is intentional for the small first fixture set; no indexing optimization is a completion criterion.

- [x] **Step 2: Add an independently encoded hybrid PE fixture and classification cases.**

In the test module, add the helper below using the existing native sample as a PE container. It rewrites a temporary copy; it is not a runnable acceptance binary. Import `os`, `struct`, `Path`, `pefile`, and the five existing fixture helpers listed above.

```python
def _hybrid_fixture(temporary, *, machine=0x8664, version=2):
    source = Path(os.environ['QL_WINDOWS_ARM64_SAMPLE'])

    def mutate(image):
        executable = find_executable_section(image)
        metadata_section = find_non_executable_section(image)
        metadata_rva = int(metadata_section.VirtualAddress) + 0x100
        code_map_rva = metadata_rva + 0x100
        code_rva = int(executable.VirtualAddress) + 0x100
        metadata = pack_arm64ec_metadata_v2(
            Version=version, CodeMap=code_map_rva, CodeMapCount=2,
        )
        image.FILE_HEADER.Machine = machine
        image.OPTIONAL_HEADER.AddressOfEntryPoint = code_rva
        config = image.DIRECTORY_ENTRY_LOAD_CONFIG.struct
        config.CHPEMetadataPointer = image.OPTIONAL_HEADER.ImageBase + metadata_rva
        config.DynamicValueRelocTable = 0
        config.DynamicValueRelocTableOffset = 0
        config.DynamicValueRelocTableSection = 0
        write_rva_bytes(image, metadata_rva, metadata)
        write_rva_bytes(image, code_map_rva, struct.pack('<IIII', code_rva | 1, 0x20,
                                                       (code_rva + 0x20) | 2, 0x20))

    return rewrite_sample(source, temporary, mutate)
```

Assert the container has sufficient raw bytes before writing. Extend the fixture with caller-supplied metadata overrides when adding rejection tests; do not copy a second PE builder. Test final AMD64 plus valid metadata as `arm64ec`, ordinary AMD64 with zero CHPE pointer as `x64`, AA64 without a validated alternate-view table as rejected, and `0xA641`/`0xA64E` intermediate-machine markers as rejected final images. Test malformed nonempty load-config data instead of treating parser absence as ordinary x64.

```python
def test_final_ec_identity_requires_metadata(self):
    with tempfile.TemporaryDirectory() as temporary:
        path = _hybrid_fixture(temporary)
        image = pefile.PE(str(path))
        try:
            self.assertEqual(classify_image(image, str(path)), 'arm64ec')
            metadata = read_hybrid_metadata(image, str(path))
            self.assertEqual(metadata.version, 2)
            self.assertEqual(tuple(item.isa for item in metadata.ranges), ('arm64ec', 'x64'))
        finally:
            image.close()
```

Run `Invoke-PlanTests -Configuration Release -Selectors @('test_windows_arm64ec.HybridImageTests')`; confirm behavioral classification failures, then implement the following exact decisions:

| Header/metadata | Result |
| --- | --- |
| PE32+ AMD64, absent CHPE and absent hybrid relocation metadata | `x64`; executable sections become x64 ranges. |
| PE32+ AMD64, valid CHPE v1/v2 and checked code map | `arm64ec`; use checked ranges, not section-level ISA guesses. |
| PE32+ AA64, CHPE and a bounded Arm64X DVRT symbol-6 descriptor | `arm64x`; Task 4 must transform and revalidate before use. |
| Plain AA64, object-machine-only EC/X markers, PE32, CLR, or malformed metadata | `QlErrorArch` containing path and offending field/RVA. |

Keep the existing default architecture guesser unchanged. Explicit hybrid mode is selected before it, and native validation still runs its original branch when the flag is absent.

- [x] **Step 3: Decode the checked CHPE tables and pointer slots.**

Add the immutable metadata types and field-to-helper map below. Inside `read_hybrid_metadata`, lazily import the existing PE validation helpers to avoid a module import cycle when the PE loader starts consuming this module.

```python
@dataclass(frozen=True)
class EntryRange:
    start: int
    end: int
    entry: int


@dataclass(frozen=True)
class HybridMetadata:
    version: int
    fields: tuple[int, ...]
    ranges: tuple[CodeRange, ...]
    entries: tuple[EntryRange, ...]
    redirections: tuple[tuple[int, int], ...]
    helper_slots: tuple[tuple[str, int], ...]


HELPER_FIELDS = {
    5: 'dispatch_call_no_redirect', 6: 'dispatch_ret',
    7: 'check_call', 8: 'check_icall', 9: 'check_icall_cfg',
    14: 'get_x64_information', 15: 'set_x64_information', 18: 'x64_jump',
}
```

Use `read_arm64_chpe_metadata(image, pointer, path, validate_executable_ranges=False)` for the version-dependent header. Independently validate every used table byte and the full extent of every range; that native helper alone checks too little for a hybrid loader. Decode the records with this core:

```python
code_bytes = image.get_data(fields[1], fields[2] * 8)
code_ranges = tuple(CodeRange(encoded & ~3, (encoded & ~3) + length,
                             {0: 'arm64', 1: 'arm64ec', 2: 'x64'}[encoded & 3], path)
                    for encoded, length in struct.iter_unpack('<II', code_bytes))
entry_bytes = image.get_data(fields[3], fields[12] * 12)
entries = tuple(EntryRange(*record) for record in struct.iter_unpack('<III', entry_bytes))
redirect_bytes = image.get_data(fields[4], fields[13] * 8)
redirections = tuple(struct.iter_unpack('<II', redirect_bytes))
helper_slots = tuple((name, fields[index]) for index, name in HELPER_FIELDS.items() if fields[index])
```

Before this core, reject count/RVA mismatches, multiplication/out-of-image extents, short reads, type 3, zero-length ranges, overlaps, and misaligned A64 boundaries. Entry ranges are start-inclusive/end-exclusive; their thunks must be in admitted EC executable ranges. Validate redirection source/destination ranges and reject duplicate conflicting sources and cycles. Helper fields name RVAs of 8-byte pointer slots, not helper code addresses; check alignment and mapped extent before initialization. Preserve auxiliary IAT/copy RVAs, delayed-IAT fields, `ExtraRFETable` and size, and v2 image bits in `fields` for later tasks. Unsupported nonzero flags/forms must raise a contextual diagnostic, not be ignored.

Add independent byte mutations for each check and assert `QlErrorArch`, not a leaked `KeyError`, `struct.error`, or `StopIteration`. Do not reject all code-kind-0 metadata records at parse time: retain them for explicit target rejection, because Arm64X source files can contain native-only ranges.

Run both classes after the decoder change, then the existing `WindowsArm64FixtureTests` and `WindowsArm64MetadataTests`. Repeat new hybrid classes on Debug. Expected: native metadata behavior stays intact; no unvalidated range reaches the index.

- [x] **Step 4: Commit checked image identity and range ownership.**

```powershell
git -C Qiling add qiling/loader/pe_arm64ec.py tests/test_windows_arm64ec.py
git -C Qiling commit -m "feat: classify hybrid PE images and index checked executable ranges"
```

## Task 4: Apply Private Arm64X Views Before Base Relocation

**Files:**
- Modify: `Qiling/qiling/loader/pe_arm64ec.py`.
- Modify/test: `Qiling/tests/test_windows_arm64ec.py`, class `Arm64XViewTests`.
- Read: local pefile `parse_dynamic_relocations`; [LLVM's independent Arm64X parser](https://github.com/llvm/llvm-project/blob/main/llvm/lib/Object/COFFObjectFile.cpp) and [COFF structures](https://github.com/llvm/llvm-project/blob/main/llvm/include/llvm/Object/COFF.h). Use format behavior as an oracle, not copied implementation text or a new runtime dependency.

**Interfaces:**
- Consumes: Task 3's classification and metadata decoder.
- Produces: `Arm64XFixup(rva: int, size: int, kind: int, value: int)`, `parse_arm64x_fixups(blocks: bytes, path: str) -> tuple[Arm64XFixup, ...]`, and `apply_arm64x_fixups(image: pefile.PE, raw: bytes, fixups: Sequence[Arm64XFixup], path: str) -> bytes`.
- Produces: `FunctionOverrideCapabilities(default_selector: int = 0)` with `has(capability_id: int) -> bool`, returning only the approved modeled selector-0 default and suppressing unknown or nonmodeled capability ids to false while preserving raw metadata for diagnostics.
- Produces: `FunctionOverrideWrite(site_rva: int, original_word: int, patched_word: int, target_rva: int, ownership: str)` and private helpers that parse one bounded symbol-7 record, evaluate its per-record BDDOffset graph, and precompute all writes before any mutation.
- Produces: `SelectedImage(path: str, kind: str, pe: pefile.PE, base: int, data: bytearray, metadata: Optional[HybridMetadata], ranges: tuple[CodeRange, ...])`, with `close() -> None` closing its private PE object.
- Produces: `select_image_view(path: str, *, image_base: Optional[int] = None) -> SelectedImage`; `kind` is `x64`, `arm64ec`, or `arm64x-ec`. All consumers use this object's selected headers, imports, exports, and exception metadata, never a mixture with the source PE.

- [x] **Step 1: Add exact symbol-6 decoder tests, including signed/scaled delta fixups.**

DVRT has an 8-byte `(Version, Size)` header; `Size` is the payload byte count, excluding that header. Version 1 PE32+ records use `<QI>` (12 bytes); version 2 records use `<IIQII>` (24-byte minimum, explicit header/fixup sizes). Validate every descriptor extent against its own table, not only against the file. The current pefile parser treats symbol 6 as generic base relocations, which is not an Arm64X patch decoder.

```python
def test_arm64x_fixups_decode_width_and_delta_independently(self):
    payload = struct.pack('<H', 0x8008)
    payload += struct.pack('<H', 0xD010) + struct.pack('<Q', 0x1122334455667788)
    payload += struct.pack('<HH', 0xE018, 3)
    block = struct.pack('<II', 0x2000, 8 + len(payload)) + payload
    fixups = parse_arm64x_fixups(block, 'hybrid.dll')
    self.assertEqual([(item.rva, item.size, item.kind, item.value) for item in fixups], [
        (0x2008, 4, 0, 0),
        (0x2010, 8, 1, 0x1122334455667788),
        (0x2018, 4, 2, -24),
    ])
```

Run `Invoke-PlanTests -Configuration Release -Selectors @('test_windows_arm64ec.Arm64XViewTests')` before implementing the decoder. Use this decoder as the starting implementation:

```python
@dataclass(frozen=True)
class Arm64XFixup:
    rva: int
    size: int
    kind: int
    value: int


def parse_arm64x_fixups(blocks, path):
    result = []
    cursor = 0
    while cursor < len(blocks):
        if len(blocks) - cursor < 8:
            raise QlErrorArch(f'{path}: truncated Arm64X block at {cursor:#x}')
        page, block_size = struct.unpack_from('<II', blocks, cursor)
        end = cursor + block_size
        if page & 0xfff or block_size <= 8 or block_size % 4 or end > len(blocks):
            raise QlErrorArch(f'{path}: invalid Arm64X block at {cursor:#x}')
        cursor += 8
        while cursor < end:
            encoded = struct.unpack_from('<H', blocks, cursor)[0]
            cursor += 2
            if encoded == 0:
                if cursor != end:
                    raise QlErrorArch(f'{path}: interior Arm64X padding at {cursor - 2:#x}')
                break
            kind = (encoded >> 12) & 3
            argument = encoded >> 14
            size = 4 if kind == 2 else 1 << argument
            rva = page + (encoded & 0xfff)
            if kind == 3 or (kind == 1 and argument == 0) or rva % size:
                raise QlErrorArch(f'{path}: invalid Arm64X fixup at RVA {rva:#x}')
            value = 0
            payload_size = size if kind == 1 else 2 if kind == 2 else 0
            if cursor + payload_size > end:
                raise QlErrorArch(f'{path}: truncated Arm64X payload at RVA {rva:#x}')
            if kind == 1:
                value = int.from_bytes(blocks[cursor:cursor + size], 'little')
            elif kind == 2:
                magnitude = int.from_bytes(blocks[cursor:cursor + 2], 'little')
                value = magnitude * (8 if argument & 2 else 4) * (-1 if argument & 1 else 1)
            cursor += payload_size
            result.append(Arm64XFixup(rva, size, kind, value))
    return tuple(result)
```

The test's block has an 8-byte header and a 16-byte payload, so its independent total is 24 bytes. Add cases for 1/2/4/8-byte zero fill, 2/4/8-byte replacement, all four delta sign/scale combinations, malformed block size, truncated payload, interior padding, unknown type, unaligned target, header-page patches, and section-backed patches. Rerun the same selector after each local repair.

- [x] **Step 2: Apply the fixups to raw private bytes and reparse selected headers.**

Resolve patches against the source section mapping before mutation. Header-page targets address raw header bytes and must fit within `SizeOfHeaders`; section targets must fit in both virtual and raw extents. Reject overlapping patch targets unless a required format explicitly defines their ordering and a separate test proves it. Validate the complete patch set before changing the private copy.

```python
def apply_arm64x_fixups(image, raw, fixups, path):
    writes = []
    spans = []
    for fixup in fixups:
        if fixup.rva < int(image.OPTIONAL_HEADER.SizeOfHeaders):
            offset = fixup.rva
            limit = int(image.OPTIONAL_HEADER.SizeOfHeaders)
        else:
            section = next((section for section in image.sections
                            if int(section.VirtualAddress) <= fixup.rva
                            and fixup.rva + fixup.size <= int(section.VirtualAddress)
                            + min(int(section.Misc_VirtualSize), int(section.SizeOfRawData))), None)
            if section is None:
                raise QlErrorArch(f'{path}: Arm64X target outside raw image at {fixup.rva:#x}')
            offset = int(section.PointerToRawData) + fixup.rva - int(section.VirtualAddress)
            limit = int(section.PointerToRawData) + int(section.SizeOfRawData)
        if offset + fixup.size > min(limit, len(raw)):
            raise QlErrorArch(f'{path}: truncated Arm64X target at {fixup.rva:#x}')
        if any(offset < previous_end and previous_start < offset + fixup.size
               for previous_start, previous_end in spans):
            raise QlErrorArch(f'{path}: overlapping Arm64X patches at {fixup.rva:#x}')
        spans.append((offset, offset + fixup.size))
        original = int.from_bytes(raw[offset:offset + fixup.size], 'little')
        value = (original + fixup.value) & 0xffffffff if fixup.kind == 2 else fixup.value
        writes.append((offset, value.to_bytes(fixup.size, 'little')))
    selected = bytearray(raw)
    for offset, payload in writes:
        selected[offset:offset + len(payload)] = payload
    return bytes(selected)
```

`select_image_view` must perform this order: read immutable source bytes; parse/classify source; validate DVRT descriptors; apply only the selected Arm64X view to a private raw copy; construct a fresh `pefile.PE(data=selected_raw)`; validate the resulting AMD64/CHPE identity; parse symbol-7 metadata from the private selected view; evaluate selector `0` with the approved NULL-mask/NULL-opt-in/no-hypervisor/no-external-system-table default; validate every supported write against the selected ownership index and original bytes; atomically apply the supported symbol-7 writes to the same private selected bytes; choose the requested base; perform ordinary base relocation once on the selected PE; re-read the relocated metadata; materialize private mapped bytes. Reparse after header changes so directory objects cannot retain native-view RVAs. Close the source PE in `finally`; the returned `SelectedImage` owns only its fresh PE.

Preserve validated symbol-7 metadata separately from symbol-6 view changes, but do not classify records as inactive merely because their current ownership is native-only. For each real record, validate its full per-record BDDOffset region: version `1` only, nonzero node bytes divisible by `8`, root index `0` not `{0,0}`, nonroot `{0,0}` meaning `OriginalRva`, `{index,index}` candidate leaves with `Value < candidate_count`, and all other edges strictly forward and in bounds. Supported records are relocation type `2` only. Require the current source word to decode back to `OriginalRva`, then precompute `patched = (word & 0xfc000000) | (((target - site) >> 2) & 0x03ffffff)` with checked alignment, signed range, opcode, target bounds, patch-site bounds, and ownership-aware ISA admission. Types `1` and `3` remain rejected until separately tested.

For the current bounded oracle set, record 0 must validate as `OriginalRva=0x175090`, `CandidateRva=0x185e78`, `PatchSite=0x305010`, `old=0x17f9c020`, `new=0x17fa039a`; under the approved NULL policy record 0 remains unchanged and record 7 selects candidate 2. The current real gate expects 20 records, 20 validated type-2 patch sites, and 10 changed words on each backend-equivalent metadata pass. Native-only ranges remain classified and not admitted for ARM64EC execution later, even when the selected private image carries their validated patch bytes.

- [x] **Step 3: Prove alternate-view selection plus forced rebasing and immutable sources.**

Build a synthetic DVRT inside a temporary copy using `rewrite_sample` and `write_rva_bytes`. Patch the COFF machine, entry-point RVA, import/export directory RVAs, and an 8-byte absolute pointer covered by an ordinary DIR64 relocation. Assert exact selected values at preferred and nonpreferred bases (`preferred + 0x200000`), and assert that both the original file hash and the separately parsed native view remain unchanged. Use the original raw pointer value plus the known base delta as the oracle, not a second call to `select_image_view`.

```python
before = hashlib.sha256(source.read_bytes()).hexdigest()
view = select_image_view(str(source), image_base=preferred + 0x200000)
try:
    self.assertEqual(view.kind, 'arm64x-ec')
    self.assertEqual(view.pe.FILE_HEADER.Machine, 0x8664)
    self.assertEqual(view.base, preferred + 0x200000)
    self.assertEqual(view.pe.OPTIONAL_HEADER.AddressOfEntryPoint, alternate_entry_rva)
    self.assertEqual(int.from_bytes(view.data[pointer_rva:pointer_rva + 8], 'little'),
                     alternate_absolute_value + 0x200000)
    self.assertEqual(hashlib.sha256(source.read_bytes()).hexdigest(), before)
finally:
    view.close()
```

Check imports/exports and both exception-table RVAs from the selected PE with independently encoded expected RVAs. Add malformed-DVRT cleanup tests asserting no returned view, no disk changes, and no shared buffer reuse between two successful selections. Run the entire `Arm64XViewTests` class on both backends, then the existing native ARM64 fixture/metadata classes.

- [x] **Step 4: Inventory the real selected system views before further integration.**

Use the private existing ARM64 acquisition as a read-only candidate source for `ntdll.dll`, `kernelbase.dll`, and `kernel32.dll`. Through `select_image_view`, record source hash/version, source/final machine, CHPE/DVRT versions and symbols, admitted EC/x64 ranges, selected symbol-7 record count, selected type-2 patch count, entry/redirect/helper records, selected imports, and selected exception-table locations. Record only metadata, not binary contents or hive values. These identities become the collector inputs in Task 10.

```python
for name in ('ntdll.dll', 'kernelbase.dll', 'kernel32.dll'):
    path = Path(os.environ['QL_WINDOWS_ARM64_ROOTFS']) / 'Windows' / 'System32' / name
    view = select_image_view(str(path))
    try:
        assert view.kind == 'arm64x-ec', (name, view.kind)
        assert view.pe.FILE_HEADER.Machine == 0x8664
        assert view.metadata is not None
        assert any(item.isa == 'arm64ec' for item in view.ranges)
    finally:
        view.close()
```

Case-insensitive source path resolution must reuse the collector's existing source index, so this check also works for `KernelBase.dll`. Assert source-hash immutability, native-view immutability, forced-base view stability, individual selected import/exception oracles, and the current real metadata oracle of 20 records with 10 changed type-2 words under the approved default. A needed unsupported form gets a reduced parser test and a local decoder repair before proceeding. If no compatible selected dependency can meet the contract, stop with a blocker or approved amendment. This inspection is not A72 runtime acceptance; that remains Task 11.

- [x] **Step 5: Commit selected-view transformation after the gate passes.**

```powershell
git -C Qiling add qiling/loader/pe_arm64ec.py tests/test_windows_arm64ec.py
git -C Qiling commit -m "feat: validate and apply private Arm64X hybrid views"
```

## Task 5: Build the Three Real No-CRT Fixture Arrangements

**Files:**
- Modify: [build-windows-arm64.ps1](../../../.vscode/build-windows-arm64.ps1), its descriptor/toolset selection and manifest output.
- Create: `Qiling/examples/src/windows/arm64ec/fixture.h`, `fixture.c`, `entry.c`, and `adjustor.cpp`.
- Create/test: `Qiling/tests/test_windows_arm64ec_integration.py`, class `HybridBuildTests`; reuse the command-testing pattern in [CppBuildTests](../../../Qiling/tests/test_windows_arm64_cpp.py#L755).

**Interfaces:**
- Produces: builder `-SampleSet Arm64EC`; it rejects an explicitly supplied `-RuntimeLibrary`, which still applies only to the existing C sample.
- Produces: `build/guests/arm64ec_windows/samples.json`, schema 1, architecture `arm64ec`, runtime `none`, CPU `ARM64_A72`, with exactly `mixed-image`, `ec-exe-x64-dll`, and `x64-exe-ec-dll` identities. Each identity has `fixture.exe`, `build.json`, map/PDB/object files, and `x64peer.dll` or `ecpeer.dll` when required. Distinct peer basenames make the collector's union unambiguous.
- Produces: test helper `load_hybrid_builds(index_path: Path) -> dict[str, dict]`, validating identities, hashes, compiler/linker commands, final PE kinds, per-module paths, and role locations. It returns each complete parsed build record keyed by ID.
- Produces: C functions `ec_get_functions(QL_FUNCTIONS *)`, `x64_get_functions(QL_FUNCTIONS *)`, `ec_get_adjustor(QL_ADJUSTOR *)`, exported `ql_fixture_state`, `FixtureEntry(void)`, and `FixtureDllMain(HINSTANCE, DWORD, LPVOID)`.

Toolchain observation during planning: MSVC 14.44.35207 has the ARM64/x64 compilers and ARM64 linker; its EC `libcmt.lib` and `softintrin.lib` are absent. SDK 10.0.26100.0 has `um/x64` and `um/arm64`, not `um/arm64ec`. Do not encode a nonexistent SDK library directory. Foundation fixtures use explicit no-CRT entry points and minimal linker metadata below. Failure to emit valid EC metadata is a build gate, not permission to relabel an ARM64 executable as EC. Stages 2/3 must independently resolve their CRT/toolchain requirements.

- [x] **Step 1: Add build-selection tests before changing the builder.**

Use `subprocess.run` with a bounded timeout and assert no changes to existing C/C++ output hashes. The first selected-mode call should fail because the new sample-set value is not accepted; that is a build-interface red test. Then add a test that a supplied runtime linkage is rejected before any output is created:

```python
def test_hybrid_builder_rejects_linkage_override(self):
    workspace = Path(os.environ['ARM64EMU_WORKSPACE'])
    result = subprocess.run([
        'pwsh', '-NoProfile', '-File', str(workspace / '.vscode/build-windows-arm64.ps1'),
        '-SampleSet', 'Arm64EC', '-RuntimeLibrary', 'MD',
    ], cwd=workspace, capture_output=True, text=True, timeout=120)
    self.assertNotEqual(result.returncode, 0)
    self.assertIn('Arm64EC foundation uses no CRT', result.stdout + result.stderr)
```

Run `Invoke-PlanTests -Configuration Release -Selectors @('test_windows_arm64ec_integration.HybridBuildTests')`. Add `Arm64EC` to `SampleSet` and this early guard, then rerun the rejection selector:

```powershell
if ($SampleSet -eq 'Arm64EC' -and $PSBoundParameters.ContainsKey('RuntimeLibrary')) {
    throw 'Arm64EC foundation uses no CRT; RuntimeLibrary applies only to the C sample.'
}
```

- [x] **Step 2: Add the shared fixture ABI and per-ISA computation bodies.**

Use SDK integer types and explicit C linkage. The shared header must have an include guard, include Windows/stdarg declarations, and wrap exported declarations in `extern "C"` when compiled as C++. Add these exact types and declarations:

```c
#ifndef QL_ARM64EC_FIXTURE_H
#define QL_ARM64EC_FIXTURE_H
#include <Windows.h>
#include <stdarg.h>
#include <stddef.h>
#if defined(_M_ARM64EC)
#define QL_PATCHABLE __declspec(hybrid_patchable)
#else
#define QL_PATCHABLE
#endif
#ifdef __cplusplus
extern "C" {
#endif
typedef unsigned __int64 QL_WORD;
typedef struct { unsigned char first, second, third; } QL_TINY;
typedef struct { QL_WORD first, second; } QL_PAIR;
typedef struct QL_SHARED QL_SHARED;
typedef QL_WORD (*QL_BOUNCE)(QL_SHARED *, unsigned);
typedef struct {
    QL_WORD (*integer)(QL_WORD, QL_WORD, QL_WORD, QL_WORD, QL_WORD,
                       QL_WORD, QL_WORD, QL_WORD, QL_WORD);
    double (*floating)(int, double, int, double, double);
    QL_PAIR (*aggregate)(QL_TINY, QL_PAIR);
    QL_WORD (*variadic)(unsigned, ...);
    QL_BOUNCE bounce;
} QL_FUNCTIONS;
typedef struct {
    void *object;
    QL_WORD (*invoke)(void *, QL_WORD);
} QL_ADJUSTOR;
struct QL_SHARED {
    QL_FUNCTIONS ec;
    QL_FUNCTIONS x64;
    QL_ADJUSTOR adjustor;
    volatile unsigned count;
    unsigned events[16];
    unsigned errors[16];
    QL_WORD teb[2];
    QL_WORD shared_sum;
    QL_WORD adjustor_result;
    QL_WORD results[2][4];
    QL_PAIR pairs[2];
    double floating_results[2];
};
void ec_get_functions(QL_FUNCTIONS *functions);
void x64_get_functions(QL_FUNCTIONS *functions);
void ec_get_adjustor(QL_ADJUSTOR *adjustor);
void ec_exercise_peer(QL_SHARED *shared);
void x64_exercise_peer(QL_SHARED *shared);
__declspec(dllimport) SIZE_T NTAPI RtlCompareMemory(const void *left, const void *right, SIZE_T length);
#ifdef __cplusplus
}
#endif
#endif
```

In `fixture.c`, compile the same implementation twice with `QL_SIDE=1`/`QL_GET_FUNCTIONS=ec_get_functions` and `QL_SIDE=2`/`QL_GET_FUNCTIONS=x64_get_functions`. Export only the getter; static bodies remain distinct compiler-emitted functions. Add these bodies:

```c
static __declspec(noinline) QL_PATCHABLE QL_WORD integer_call(
    QL_WORD first, QL_WORD second, QL_WORD third, QL_WORD fourth,
    QL_WORD fifth, QL_WORD sixth, QL_WORD seventh, QL_WORD eighth, QL_WORD ninth)
{
    return first + 2 * second + 3 * third + 4 * fourth + 5 * fifth
        + 6 * sixth + 7 * seventh + 8 * eighth + 9 * ninth;
}

static __declspec(noinline) double floating_call(
    int first, double second, int third, double fourth, double fifth)
{
    return first + second + third + fourth + fifth;
}

static __declspec(noinline) QL_PAIR aggregate_call(QL_TINY tiny, QL_PAIR pair)
{
    QL_PAIR result;
    result.first = pair.first + tiny.first;
    result.second = pair.second + tiny.second + tiny.third;
    return result;
}

static __declspec(noinline) QL_WORD variadic_call(unsigned count, ...)
{
    va_list arguments;
    QL_WORD result;
    QL_TINY tiny;
    va_start(arguments, count);
    result = va_arg(arguments, QL_WORD);
    result += va_arg(arguments, QL_WORD);
    result += va_arg(arguments, QL_WORD);
    result += (QL_WORD)(va_arg(arguments, double) * 4.0);
    tiny = va_arg(arguments, QL_TINY);
    result += tiny.first + tiny.second + tiny.third;
    result += va_arg(arguments, QL_WORD);
    result += va_arg(arguments, QL_WORD);
    va_end(arguments);
    return count == 7 ? result : 0;
}

static __declspec(noinline) QL_WORD bounce(QL_SHARED *shared, unsigned depth)
{
    unsigned slot = shared->count++;
    QL_BOUNCE next = QL_SIDE == 1 ? shared->x64.bounce : shared->ec.bounce;
    if (slot >= 16) ExitProcess(91);
    shared->events[slot] = QL_SIDE * 100 + depth;
    shared->errors[slot] = GetLastError();
    SetLastError(shared->errors[slot] + 1);
    shared->teb[QL_SIDE - 1] = (QL_WORD)NtCurrentTeb();
    shared->shared_sum += QL_SIDE;
    if (QL_SIDE == 2) {
        shared->adjustor_result = shared->adjustor.invoke(shared->adjustor.object, 7);
    }
    return depth == 0 ? 7 : next(shared, depth - 1) + QL_SIDE;
}

__declspec(dllexport) void QL_GET_FUNCTIONS(QL_FUNCTIONS *functions)
{
    functions->integer = integer_call;
    functions->floating = floating_call;
    functions->aggregate = aggregate_call;
    functions->variadic = variadic_call;
    functions->bounce = bounce;
}
```

Add a per-side exported `exercise_peer(QL_SHARED *)` using a compile-time `QL_EXERCISE_PEER` name (`ec_exercise_peer` or `x64_exercise_peer`). It calls the opposite side's four function pointers with the literal inputs below and writes to `results[QL_SIDE - 1]`, `pairs[QL_SIDE - 1]`, and `floating_results[QL_SIDE - 1]`. Add both declarations to the header and use this exact body:

```c
__declspec(dllexport) void QL_EXERCISE_PEER(QL_SHARED *shared)
{
    QL_FUNCTIONS *peer = QL_SIDE == 1 ? &shared->x64 : &shared->ec;
    QL_TINY tiny = {1, 2, 3};
    QL_PAIR pair = {10, 20};
    shared->results[QL_SIDE - 1][0] = peer->integer(1, 2, 3, 4, 5, 6, 7, 8, 9);
    shared->floating_results[QL_SIDE - 1] = peer->floating(1, 2.5, 3, 4.25, 5.5);
    shared->pairs[QL_SIDE - 1] = peer->aggregate(tiny, pair);
    shared->results[QL_SIDE - 1][1] = peer->variadic(
        7, (QL_WORD)10, (QL_WORD)20, (QL_WORD)30, 2.5, tiny, (QL_WORD)40, (QL_WORD)50);
}
```

These functions exercise arguments/returns in both directions regardless of the executable's ISA. Keep ordinary FP arithmetic and POD structures; there is no CRT implementation hidden behind a Python override.

- [x] **Step 3: Add an explicit entry point and a real compiler-generated adjustor.**

`entry.c` includes the shared header and defines `int _fltused = 0`, which is a compiler marker, not a formatting/runtime implementation. For EC images only, define the documented helper pointer variables as null data and a load config referencing the linker-produced `__chpe_metadata`. Initialize them only through the emulator loader. Use designated C11 initializers against the installed SDK type:

```c
int _fltused = 0;
C_ASSERT(sizeof(QL_TINY) == 3);
C_ASSERT(sizeof(QL_PAIR) == 16);
C_ASSERT(sizeof(ARM64EC_NT_CONTEXT) == 0x4d0);
C_ASSERT(offsetof(ARM64EC_NT_CONTEXT, X8) == 0x78);
C_ASSERT(offsetof(ARM64EC_NT_CONTEXT, Sp) == 0x98);
C_ASSERT(offsetof(ARM64EC_NT_CONTEXT, Pc) == 0xf8);
C_ASSERT(offsetof(ARM64EC_NT_CONTEXT, Lr) == 0x120);
C_ASSERT(offsetof(ARM64EC_NT_CONTEXT, V) == 0x1a0);
#if defined(_M_ARM64EC)
extern const void *__chpe_metadata;
void *__os_arm64x_dispatch_call_no_redirect;
void *__os_arm64x_dispatch_ret;
void *__os_arm64x_check_call;
void *__os_arm64x_check_icall;
void *__os_arm64x_check_icall_cfg;
void *__os_arm64x_get_x64_information;
void *__os_arm64x_set_x64_information;
void *__os_arm64x_x64_jump;
const IMAGE_LOAD_CONFIG_DIRECTORY64 _load_config_used = {
    .Size = sizeof(IMAGE_LOAD_CONFIG_DIRECTORY64),
    .CHPEMetadataPointer = (ULONGLONG)&__chpe_metadata,
};
#endif

__declspec(dllexport) QL_SHARED *ql_fixture_state;
__declspec(dllexport) volatile unsigned ql_fixture_attaches;
__declspec(dllexport) const unsigned ql_fixture_layout[] = {
    sizeof(QL_SHARED), offsetof(QL_SHARED, count), offsetof(QL_SHARED, events),
    offsetof(QL_SHARED, errors), offsetof(QL_SHARED, teb), offsetof(QL_SHARED, shared_sum),
    offsetof(QL_SHARED, adjustor_result), offsetof(QL_SHARED, results),
    offsetof(QL_SHARED, pairs), offsetof(QL_SHARED, floating_results)
};

BOOL WINAPI FixtureDllMain(HINSTANCE module, DWORD reason, LPVOID reserved)
{
    if (reason == DLL_PROCESS_ATTACH) ++ql_fixture_attaches;
    return TRUE;
}

#if !defined(QL_BUILD_DLL)
__declspec(noinline) void FixtureEntry(void)
{
    QL_SHARED *shared = HeapAlloc(GetProcessHeap(), HEAP_ZERO_MEMORY, sizeof(QL_SHARED));
    if (!shared) ExitProcess(90);
    ql_fixture_state = shared;
    ec_get_functions(&shared->ec);
    x64_get_functions(&shared->x64);
    ec_get_adjustor(&shared->adjustor);
    ec_exercise_peer(shared);
    x64_exercise_peer(shared);
    shared->results[1][2] = shared->ec.integer(1, 2, 3, 4, 5, 6, 7, 8, 9);
    shared->results[1][3] = shared->ec.integer(1, 2, 3, 4, 5, 6, 7, 8, 9);
    shared->results[0][3] = RtlCompareMemory("\x10\x21\x32\x43", "\x10\x21\x32\x43", 4);
    SetLastError(0x1200);
#if defined(_M_ARM64EC)
    shared->results[0][2] = shared->ec.bounce(shared, 4);
#else
    shared->results[0][2] = shared->x64.bounce(shared, 4);
#endif
    if (shared->results[0][0] != 285 || shared->results[1][0] != 285) ExitProcess(92);
    if (shared->results[0][1] != 166 || shared->results[1][1] != 166) ExitProcess(93);
    if (shared->floating_results[0] != 16.25 || shared->floating_results[1] != 16.25) ExitProcess(94);
    if (shared->results[0][2] != 13 || shared->adjustor_result != 37) ExitProcess(95);
    if (shared->teb[0] != shared->teb[1] || GetLastError() != 0x1205) ExitProcess(96);
    if (shared->results[1][2] != 285 || shared->results[1][3] != 285 || shared->results[0][3] != 4) ExitProcess(97);
    ExitProcess(0);
}
#endif
```

In `adjustor.cpp`, use explicit placement construction in fixed storage so no static constructor or allocation runtime is required. This fixture deliberately obtains the secondary-base virtual function pointer; a direct call to an already adjusted function would not prove a signature-less entry thunk.

```cpp
#include "fixture.h"
#include <stddef.h>

void *operator new(size_t size, void *storage) { return storage; }
class Left {
public:
    QL_WORD left_bias;
    virtual QL_WORD left_value(QL_WORD input) { return input + left_bias; }
};
class Right {
public:
    QL_WORD right_bias;
    virtual QL_WORD value(QL_WORD input) { return input + right_bias; }
};
class Both : public Left, public Right {
public:
    Both() { left_bias = 10; right_bias = 20; }
    QL_WORD value(QL_WORD input) override { return input + left_bias + right_bias; }
};

extern "C" __declspec(dllexport) void ec_get_adjustor(QL_ADJUSTOR *adjustor)
{
    alignas(Both) static unsigned char storage[sizeof(Both)];
    Both *object = new (storage) Both;
    Right *right = object;
    adjustor->object = right;
    adjustor->invoke = reinterpret_cast<QL_WORD (*)(void *, QL_WORD)>(
        (*reinterpret_cast<void ***>(right))[0]);
}
```

Compile this file only as EC, with RTTI and exception generation disabled for this no-CRT probe. There must still be real compiler-generated adjustor/entry/exit thunks in the final image. Add compile-time `static_assert`/`C_ASSERT` checks for `sizeof(QL_TINY)==3`, `sizeof(QL_PAIR)==16`, `sizeof(ARM64EC_NT_CONTEXT)==0x4d0`, and SDK offsets `X8=0x78`, `Sp=0x98`, `Pc=0xf8`, `Lr=0x120`, `V=0x1a0` where the SDK exposes the EC structure. Emit the shared-structure offsets as exported constant data for independent Python decoding; the later reader checks these against a matching ctypes layout before reading guest results.

- [x] **Step 4: Compile objects separately, link each arrangement, and validate final images.**

Extend the existing toolset/SDK selectors with optional target-library requirements; do not require `libcmt.lib` for `Arm64EC`. Preserve the original C/Cpp selectors and defaults exactly. Use ARM64 `cl.exe /arm64EC /c` for EC objects and x64 `cl.exe /c` for x64 objects. Use the ARM64 toolset linker with `/MACHINE:ARM64EC` for EC images; use the x64 linker with `/MACHINE:X64` for x64 images. Import libraries for Windows APIs come from the checked `um/x64` SDK directory.

Common compile arguments are `/nologo /W4 /GS- /GL- /Od /Ob0 /Zi /c`, plus `/TC /std:c11` for C or `/TP /GR- /EHs-c-` for the adjustor. EC adds `/arm64EC /arch:armv8.0`. Use `/NODEFAULTLIB /INCREMENTAL:NO /OPT:NOICF /DEBUG:FULL /MAP /SUBSYSTEM:CONSOLE`, and `/ENTRY:FixtureEntry` or `/DLL /ENTRY:FixtureDllMain`. EC images additionally request `/INCLUDE:_load_config_used`. Supply `kernel32.lib` and `ntdll.lib` explicitly from SDK `um/x64`; do not add CRT startup objects or a silent fallback runtime. Reject accidental imports of `ucrtbase`, `vcruntime*`, `msvcp*`, `msvcrt`, or CRT API sets in these fixtures.

The exact object/link graph is:

| Identity/module | Target | Objects and additional inputs |
| --- | --- | --- |
| `mixed-image/fixture.exe` | EC | EC entry, EC fixture, x64 fixture, EC adjustor, SDK x64 kernel32 import library. |
| `ec-exe-x64-dll/x64peer.dll` | x64 | x64 DLL entry and x64 fixture; export `x64_get_functions` and `x64_exercise_peer`. |
| `ec-exe-x64-dll/fixture.exe` | EC | EC entry, EC fixture, EC adjustor, the preceding peer import library. |
| `x64-exe-ec-dll/ecpeer.dll` | EC | EC DLL entry, EC fixture, EC adjustor; export EC getters/exercise function. |
| `x64-exe-ec-dll/fixture.exe` | x64 | x64 entry, x64 fixture, the preceding peer import library. |

Keep all preprocessor names explicit in each object descriptor, including `QL_SIDE`, `QL_GET_FUNCTIONS`, `QL_EXERCISE_PEER`, and `QL_BUILD_DLL`. Build each DLL before its consumer. Verify that DLL-only entry objects do not import getters belonging to the other module. Linker diagnostics about the EC metadata/helper symbols require checking the installed MSVC symbol conventions and correcting the minimal support declarations, not accepting a PE with absent CHPE metadata.

For the EC branch only, reuse verified current outputs when source hashes, tool paths/versions, full compiler/linker arguments, and all recorded artifact hashes match. This prevents Release/Debug workflow selection from regenerating identical guests with new PE timestamps. Positive compiler-command tests operate in an isolated temporary builder workspace, following `CppBuildTests`; do not rebuild or mutate canonical guest outputs inside the acceptance test module. Scope and restore compiler-environment overrides (`CL`, `_CL_`, `LINK`, `INCLUDE`, `LIB`) so ambient flags cannot silently introduce a CRT or different target.

```powershell
& (Join-Path $workspace '.vscode/build-windows-arm64.ps1') -SampleSet Arm64EC
if ($LASTEXITCODE -ne 0) { throw 'ARM64EC fixture build failed' }
Invoke-PlanTests -Configuration Release -Selectors @('test_windows_arm64ec_integration.HybridBuildTests')
```

Expected: three final sample identities, five final PE modules, actual x64 and EC code, no CRT dependencies. Record separate compiler and linker argument arrays, tool versions, source/module hashes, link map hashes, and exact output paths in each build record. Use `select_image_view` to inspect final PEs and independent MSVC map/dump output to identify function bodies and compiler thunks. A641 object headers are useful build provenance but do not establish final-image identity.

- [x] **Step 5: Record role metadata and commit the verified builder/fixtures.**

`build.json` must include `id`, `entryArchitecture`, `runtime='none'`, `cpuModel='ARM64_A72'`, `modules`, `roles`, and `data_rvas`. A module record includes its relative file/map paths, SHA-256 values, raw machine, selected kind, compiler/linker commands, and CHPE version. Role records are `{module, symbol, rva, isa, role}` for the four computation bodies per ISA, both bounce bodies, getters, adjustor and its entry thunk, normal entry/exit thunks, and FFS exports. `data_rvas` maps `ql_fixture_state` and `ql_fixture_layout` to RVAs in `fixture.exe`; peer records also retain `ql_fixture_attaches`. Assert those ranges against selected metadata; do not infer ISA from the symbol name alone.

Implement `load_hybrid_builds` in the integration test module using JSON, pathlib and hashlib. Reject duplicate/missing IDs, output paths escaping an identity, mismatched module hashes, wrong command flags, missing body/thunk roles, and any extra CRT dependency. Define `HYBRID_IDS = frozenset({'mixed-image', 'ec-exe-x64-dll', 'x64-exe-ec-dll'})` there for later tests. Do not import TestCase classes into it.

Run the build class, then the existing Cpp builder/workflow contract selectors. Record unchanged C/Cpp artifact hashes. Commit Qiling sources/tests first, then parent builder changes with its intentional Qiling gitlink update:

```powershell
git -C Qiling add examples/src/windows/arm64ec tests/test_windows_arm64ec_integration.py
git -C Qiling commit -m "test: add compiler-built no-CRT mixed-ISA fixtures"
git add .vscode/build-windows-arm64.ps1 Qiling
git commit -m "build: add isolated ARM64EC foundation sample set"
```

## Task 6: Preserve Full Engine Contexts and the EC/x64 Overlay

**Files:**
- Create: `Qiling/qiling/os/windows/arm64ec_context.py`.
- Modify/test: `Qiling/tests/test_windows_arm64ec.py`, class `HybridContextTests`.
- Reuse: [Unicorn Intel register conversion](../../../Unicorn/bindings/python/unicorn/unicorn_py3/arch/intel.py); SDK `ARM64EC_NT_CONTEXT` declarations and Task 5's compiled layout assertions.

**Interfaces:**
- Produces: `HandoffFrame(kind: str, target: int, return_pc: int, caller_sp: int, entry_sp: int, helper_pc: int)`; kind is `entry` or `exit`. These are internal provenance records, not fabricated Windows unwind records.
- Produces: `HybridThread(active_isa: str, teb: int, stack_base: int, stack_limit: int, frames: list[HandoffFrame])`.
- Produces: `EnginePairSnapshot(contexts: dict[str, UcContext], thread: HybridThread)` and `HybridContext(engines: Mapping[str, Uc], thread: HybridThread)` with `capture() -> EnginePairSnapshot`, `restore(snapshot: EnginePairSnapshot) -> None`, `copy_overlay(source: str, target: str) -> None`.
- The two engine contexts are process-internal, same-engine snapshots. Do not pickle them, expose them as a hybrid VM snapshot, or use the native ARM64 NT-context layout as an EC context.

- [x] **Step 1: Add round-trip tests using nonzero, alias-sensitive values.**

Import the ARM64/x86 constant modules as `arm_regs` and `x64_regs`. Instantiate real engines using `_engines()` from Task 2. Seed x0/x8/x19/x25/x29, q6/q8/q15, x16/x17, and x87-overlay registers with distinguishable values. Test internal snapshots separately from inter-ISA transfer so one operation cannot hide defects in the other.

```python
def test_overlay_preserves_upper_vector_and_x87_bits(self):
    engines = _engines()
    thread = HybridThread('arm64ec', 0x700000, 0x900000, 0x8f0000, [])
    context = HybridContext(engines, thread)
    arm_engine, x64_engine = engines['arm64ec'], engines['x64']
    vector = 0xfedcba98765432100123456789abcdef
    arm_engine.reg_write(arm_regs.UC_ARM64_REG_X0, 0x1111222233334444)
    arm_engine.reg_write(arm_regs.UC_ARM64_REG_X8, 0x5555666677778888)
    arm_engine.reg_write(arm_regs.UC_ARM64_REG_X16, 0x1111222233334444)
    arm_engine.reg_write(arm_regs.UC_ARM64_REG_X17, 0x5555666677778888)
    arm_engine.reg_write(arm_regs.UC_ARM64_REG_X6, 0x0123456789abcdef)
    arm_engine.reg_write(arm_regs.UC_ARM64_REG_Q6, vector)
    context.copy_overlay('arm64ec', 'x64')
    self.assertEqual(x64_engine.reg_read(x64_regs.UC_X86_REG_RCX), 0x1111222233334444)
    self.assertEqual(x64_engine.reg_read(x64_regs.UC_X86_REG_RAX), 0x5555666677778888)
    self.assertEqual(x64_engine.reg_read(x64_regs.UC_X86_REG_FP1), (0x0123456789abcdef, 0x3333))
    self.assertEqual(x64_engine.reg_read(x64_regs.UC_X86_REG_XMM6), vector)
    x64_engine.reg_write(x64_regs.UC_X86_REG_XMM6, vector ^ (1 << 127))
    context.copy_overlay('x64', 'arm64ec')
    self.assertEqual(arm_engine.reg_read(arm_regs.UC_ARM64_REG_Q6), vector ^ (1 << 127))
    self.assertEqual(arm_engine.reg_read(arm_regs.UC_ARM64_REG_X16), 0x1111222233334444)
    self.assertEqual(arm_engine.reg_read(arm_regs.UC_ARM64_REG_X17), 0x5555666677778888)
    self.assertEqual(arm_engine.reg_read(arm_regs.UC_ARM64_REG_X18), 0x700000)
```

Run `Invoke-PlanTests -Configuration Release -Selectors @('test_windows_arm64ec.HybridContextTests')` before implementation. Expected: missing overlay behavior fails at concrete register assertions after the API exists. Do not use Qiling's alias-by-alias `regs.save()` to make the test pass.

- [x] **Step 2: Implement the documented register overlay and full snapshots.**

Use explicit register identifiers, not assumptions that all ARM64 enum values are contiguous. Unicorn's `FP0` through `FP7` return `(mantissa, exponent)` tuples; `MMn` alone would discard the high words which carry x16/x17. Add the following implementation core:

```python
from copy import deepcopy
from dataclasses import dataclass
from unicorn import arm64_const as arm_regs, x86_const as x64_regs
from unicorn.unicorn import UcContext


@dataclass(frozen=True)
class HandoffFrame:
    kind: str
    target: int
    return_pc: int
    caller_sp: int
    entry_sp: int
    helper_pc: int


@dataclass
class HybridThread:
    active_isa: str
    teb: int
    stack_base: int
    stack_limit: int
    frames: list[HandoffFrame]


@dataclass(frozen=True)
class EnginePairSnapshot:
    contexts: dict[str, UcContext]
    thread: HybridThread


INTEGER_OVERLAY = (
    ('X0', 'RCX'), ('X1', 'RDX'), ('X2', 'R8'), ('X3', 'R9'),
    ('X4', 'R10'), ('X5', 'R11'), ('X8', 'RAX'),
    ('X19', 'R12'), ('X20', 'R13'), ('X21', 'R14'), ('X22', 'R15'),
    ('X25', 'RSI'), ('X26', 'RDI'), ('X27', 'RBX'), ('X29', 'RBP'),
)
X87_LOW_OVERLAY = ('X30', 'X6', 'X7', 'X9', 'X10', 'X11', 'X12', 'X15')


class HybridContext:
    def __init__(self, engines, thread):
        self.engines = engines
        self.thread = thread

    def capture(self):
        return EnginePairSnapshot(
            {isa: engine.context_save() for isa, engine in self.engines.items()},
            deepcopy(self.thread),
        )

    def restore(self, snapshot):
        for isa, engine in self.engines.items():
            engine.context_restore(snapshot.contexts[isa])
        self.thread.active_isa = snapshot.thread.active_isa
        self.thread.teb = snapshot.thread.teb
        self.thread.stack_base = snapshot.thread.stack_base
        self.thread.stack_limit = snapshot.thread.stack_limit
        self.thread.frames[:] = deepcopy(snapshot.thread.frames)

    def copy_overlay(self, source, target):
        if (source, target) not in (('arm64ec', 'x64'), ('x64', 'arm64ec')):
            raise ValueError('overlay transfer requires different supported ISAs')
        arm_engine = self.engines['arm64ec']
        x64_engine = self.engines['x64']
        outgoing = source == 'arm64ec'
        for arm_name, x64_name in INTEGER_OVERLAY:
            arm_id = getattr(arm_regs, 'UC_ARM64_REG_' + arm_name)
            x64_id = getattr(x64_regs, 'UC_X86_REG_' + x64_name)
            if outgoing:
                x64_engine.reg_write(x64_id, arm_engine.reg_read(arm_id))
            else:
                arm_engine.reg_write(arm_id, x64_engine.reg_read(x64_id))
        high_words = [0, 0]
        for index, arm_name in enumerate(X87_LOW_OVERLAY):
            arm_id = getattr(arm_regs, 'UC_ARM64_REG_' + arm_name)
            fp_id = getattr(x64_regs, f'UC_X86_REG_FP{index}')
            group, part = divmod(index, 4)
            if outgoing:
                high_id = arm_regs.UC_ARM64_REG_X16 if group == 0 else arm_regs.UC_ARM64_REG_X17
                high = (arm_engine.reg_read(high_id) >> (part * 16)) & 0xffff
                x64_engine.reg_write(fp_id, (arm_engine.reg_read(arm_id), high))
            else:
                low, high = x64_engine.reg_read(fp_id)
                arm_engine.reg_write(arm_id, low)
                high_words[group] |= high << (part * 16)
        if not outgoing:
            arm_engine.reg_write(arm_regs.UC_ARM64_REG_X16, high_words[0])
            arm_engine.reg_write(arm_regs.UC_ARM64_REG_X17, high_words[1])
        for index in range(16):
            arm_id = getattr(arm_regs, f'UC_ARM64_REG_Q{index}')
            x64_id = getattr(x64_regs, f'UC_X86_REG_XMM{index}')
            if outgoing:
                x64_engine.reg_write(x64_id, arm_engine.reg_read(arm_id))
            else:
                arm_engine.reg_write(arm_id, x64_engine.reg_read(x64_id))
        arm_engine.reg_write(arm_regs.UC_ARM64_REG_X18, self.thread.teb)
        x64_engine.reg_write(x64_regs.UC_X86_REG_GS_BASE, self.thread.teb)
```

PC and SP are deliberately absent from the ordinary overlay loop: Task 7 owns their entry/exit/return adjustments. It also checks the logical TEB identity before transfer. Preserve each engine's complete opaque context for pauses/internal calls, including FP/control and alias-sensitive state. Do not invent arithmetic conversions between PSTATE/RFLAGS or FPCR/MXCSR; Microsoft's helper contracts treat volatile flags separately. Public get/set context groups or FP-environment helper operations not implemented for the foundation must reject explicitly rather than serialize an incomplete ARM64 context.

Rerun the identical context selector immediately. Confirm `X30` is the binding's LR alias and that the FP-register tuple values match the installed binding, not a different Unicorn release.

- [x] **Step 3: Add pause/restore and nested-frame ownership regressions.**

Seed all 32 Q registers and x64 YMM registers with upper-half patterns before an internal snapshot; mutate their low-width aliases and both engines' PC/SP, then restore. Assert original full widths, active ISA, frame order, and TEB/stack identity. Use a nonzero x87 TOP/tag state and verify it through `context_save/restore`; this is independent from the physical FP slot overlay.

```python
thread.frames.append(HandoffFrame('exit', 0x2000, 0x1010, 0x8fff00, 0x8ffef8, 0x3000))
snapshot = context.capture()
thread.active_isa = 'x64'
thread.frames.clear()
engines['arm64ec'].reg_write(arm_regs.UC_ARM64_REG_W19, 3)
engines['arm64ec'].reg_write(arm_regs.UC_ARM64_REG_D8, 0)
engines['x64'].reg_write(x64_regs.UC_X86_REG_EBX, 9)
context.restore(snapshot)
self.assertEqual(thread.active_isa, 'arm64ec')
self.assertEqual(thread.frames, [HandoffFrame('exit', 0x2000, 0x1010, 0x8fff00, 0x8ffef8, 0x3000)])
```

Add a transfer-failure injection test which makes the second engine's `reg_write` fail partway through an overlay. The coordinator must restore its pre-transfer pair snapshot or latch a fatal state before any further guest execution. Do not continue with a partially copied register file. Run the context class on Release and Debug, plus the binding callback regression from Task 1.

- [x] **Step 4: Commit the context contract.**

```powershell
git -C Qiling add qiling/os/windows/arm64ec_context.py tests/test_windows_arm64ec.py
git -C Qiling commit -m "feat: preserve full hybrid engine contexts and ABI register overlay"
```

## Task 7: Coordinate Boundaries, Helpers, and Whole-Run Limits

**Files:**
- Create: `Qiling/qiling/os/windows/arm64ec.py`.
- Modify/test: `Qiling/tests/test_windows_arm64ec.py`, classes `HybridCoordinatorTests` and `HybridHelperTests`.
- Consume: Task 5's real compiler thunks and selected metadata; Task 6's context/return records.

**Interfaces:**
- Produces: `HybridCoordinator(engines: Mapping[str, Uc], memory: SharedMemory, ranges: ExecutableRanges, thread: HybridThread, *, clock: Callable[[], int] = time.monotonic_ns)`.
- Produces: `RunResult(reason: str, address: int, instructions: int)` and `last_result: Optional[RunResult]`; reasons are `end`, `pause`, `count`, or `exit`. Timeout, callback/engine errors, malformed boundaries and poisoned state raise, not return a successful result. The run wrapper stores the returned result in `last_result` for Qiling and acceptance consumers.
- Produces: `run(begin: int, end: int, timeout: int = 0, count: int = 0) -> RunResult`, `request_stop() -> None`, `request_exit(status: int) -> None`, `set_helper_base(address: int) -> None`, `register_image(view: SelectedImage) -> None`, `unregister_image(path: str) -> None`.
- Internal contracts: `pc(isa: str) -> int`, `set_pc(isa: str, address: int) -> None`, `decode_one(address: int, owner: CodeRange) -> CsInsn`, `route_boundary(address: int) -> None`, `entry_thunk(address: int) -> int`, `resolve_ffs(address: int) -> int`, `service_helper(name: str) -> None`, `on_instruction(engine: Uc, address: int, size: int, data: object) -> None`, and `_result(reason: str, address: int) -> RunResult`.
- State: `engines`, `memory`, `ranges`, `thread`, `context: HybridContext`, `views: dict[str, SelectedImage]`, `helpers: dict[int, str]`, `last_flow: Optional[str]`, `running: bool`, `failed: Optional[Exception]`, `stop_reason: Optional[str]`, `exit_status: Optional[int]`, and `instructions: int`.

The coordinator's `views` are references to checked metadata, not a second Windows loader/module table. The Qiling loader remains the owner of module loading, imports, PEB entries, and view lifetime.

- [x] **Step 1: Add a coordinator test around the proven same-page fixture.**

Reuse `_engines`, `SharedMemory`, and `ExecutableRanges`. Add this reduced fixture to the same test module. It supplies checked metadata value objects directly to isolate transition mechanics; it does not claim PE parser or compiler-thunk coverage. Every instruction executes in a real engine. The hand-written scalar thunk is paired with the real compiler acceptance in Task 11, not substituted for it.

```python
from contextlib import ExitStack
from types import SimpleNamespace


def _coordinator_fixture(testcase):
    engines = _engines()
    memory = SharedMemory(tuple(engines.values()))
    testcase.addCleanup(memory.close)
    for address in (0x1000, 0x4000, 0x7000, 0x8000):
        memory.map(address, 0x1000, UC_PROT_ALL)
    memory.write(0x1000, bytes.fromhex('00023fd61f2003d5'))
    memory.write(0x1100, bytes.fromhex('4883ec28ffd14883c4284883c010c3'))
    memory.write(0x1200, bytes.fromhex('fd7bbfa920013fd6e80300aafd7bc1a8100288d200021fd6'))
    memory.write(0x121c, (-0x20).to_bytes(4, 'little', signed=True))
    memory.write(0x1220, bytes.fromhex('400580d2c0035fd6'))
    code_ranges = (
        CodeRange(0x1000, 0x1008, 'arm64ec', '<probe>'),
        CodeRange(0x1100, 0x110f, 'x64', '<probe>'),
        CodeRange(0x1200, 0x1218, 'arm64ec', '<probe>'),
        CodeRange(0x1220, 0x1228, 'arm64ec', '<probe>'),
    )
    ranges = ExecutableRanges()
    ranges.register('<probe>', 0, code_ranges)
    thread = HybridThread('arm64ec', 0x7000, 0x9000, 0x8000, [])
    coordinator = HybridCoordinator(engines, memory, ranges, thread)
    coordinator.set_helper_base(0x4000)
    metadata = HybridMetadata(2, (0,) * 23, code_ranges,
                              (EntryRange(0x1220, 0x1228, 0x1200),), (), ())
    coordinator.views['<probe>'] = SimpleNamespace(path='<probe>', base=0, metadata=metadata)
    arm_engine = engines['arm64ec']
    arm_engine.reg_write(arm_regs.UC_ARM64_REG_SP, 0x8f00)
    arm_engine.reg_write(arm_regs.UC_ARM64_REG_X0, 0x1220)
    arm_engine.reg_write(arm_regs.UC_ARM64_REG_X9, 0x1100)
    arm_engine.reg_write(arm_regs.UC_ARM64_REG_X16, 0x4000)
    return coordinator


def test_nested_call_restores_both_return_locations(self):
    coordinator = _coordinator_fixture(self)
    visits = []
    depth = {'current': 0, 'maximum': 0}
    with ExitStack() as patches:
        for isa, engine in coordinator.engines.items():
            original = engine.emu_start

            def invoke(begin, end, timeout=0, count=0, *, original=original, isa=isa):
                depth['current'] += 1
                depth['maximum'] = max(depth['maximum'], depth['current'])
                visits.append((isa, begin))
                try:
                    return original(begin, end, timeout=timeout, count=count)
                finally:
                    depth['current'] -= 1

            patches.enter_context(patch.object(engine, 'emu_start', side_effect=invoke))
        result = coordinator.run(0x1000, 0x1008, count=64)
    self.assertEqual(result.reason, 'end')
    self.assertEqual(result.address, 0x1008)
    self.assertEqual(coordinator.thread.frames, [])
    self.assertEqual(coordinator.engines['arm64ec'].reg_read(arm_regs.UC_ARM64_REG_X8), 58)
    self.assertEqual(coordinator.engines['arm64ec'].reg_read(arm_regs.UC_ARM64_REG_SP), 0x8f00)
    self.assertEqual(int.from_bytes(coordinator.memory.read(0x8ef8, 8), 'little'), 0x1004)
    self.assertEqual(int.from_bytes(coordinator.memory.read(0x8ec8, 8), 'little'), 0x1106)
    self.assertIn(('arm64ec', 0x1220), visits)
    self.assertIn(('x64', 0x1106), visits)
    self.assertEqual(visits[-1], ('arm64ec', 0x1004))
    self.assertEqual(depth['maximum'], 1)
```

Independently disassemble these literal bytes before running: ARM `blr x16`, x64 stack setup/call/add/ret, EC entry save/body call/result move/restore/dispatch, and a leaf returning 42. `set_helper_base` uses the declared helper order, placing `dispatch_call_no_redirect` at base and `dispatch_ret` at base+0x10. The nested return slot at `0x8ec8` is also saved LR storage in this reduced entry thunk; its expected value remains the independently computed x64 continuation `0x1106`. Run `Invoke-PlanTests -Configuration Release -Selectors @('test_windows_arm64ec.HybridCoordinatorTests')` and capture the initial failure.

- [x] **Step 2: Implement conservative pre-translation execution and limits.**

Initialize the state listed above in the constructor, register one private counting hook on each engine, and create Capstone decoders with instruction details enabled. `decode_one` reads only enough mapped bytes for one instruction, never beyond the code-range boundary; for x64, extend reads up to 15 bytes until a complete instruction decodes. Reject an A64 misalignment, an instruction crossing ownership, or a decode failure contextually. This is validation of already-classified code, not ISA detection.

Every emulator call uses `count=1` and `until=address + instruction.size`, with the Task 1 proof establishing that this prevents translation of the following wrong-ISA range. Record the last executed x64 call/jump/return category through Capstone groups, not mnemonic prefix guesses. Private counters and public hooks must see the same active engine; private routing itself emits no duplicate public instruction.

Use one deadline, computed once per `run`, and one count across all handoffs. Check both before helpers as well as before machine execution. The core loop is:

```python
@dataclass(frozen=True)
class RunResult:
    reason: str
    address: int
    instructions: int


def _result(self, reason, address):
    self.last_result = RunResult(reason, address, self.instructions)
    return self.last_result


def run(self, begin, end, timeout=0, count=0):
    if self.running:
        raise RuntimeError('recursive hybrid emulation is unsupported')
    if self.failed is not None:
        raise RuntimeError('hybrid execution is failed') from self.failed
    if timeout < 0 or count < 0:
        raise ValueError('hybrid limits must be nonnegative')
    deadline = self.clock() + timeout * 1000 if timeout else None
    self.instructions = 0
    self.last_result = None
    self.stop_reason = None
    self.running = True
    self.set_pc(self.thread.active_isa, begin)
    try:
        while True:
            address = self.pc(self.thread.active_isa)
            if self.stop_reason is not None:
                return self._result(self.stop_reason, address)
            if address == end:
                return self._result('end', address)
            if count and self.instructions >= count:
                return self._result('count', address)
            remaining = 0
            if deadline is not None:
                remaining_ns = deadline - self.clock()
                if remaining_ns <= 0:
                    raise TimeoutError(f'hybrid execution timed out at {address:#x}')
                remaining = max(1, (remaining_ns + 999) // 1000)
            self.memory.before_resume()
            if address in self.helpers:
                if self.thread.active_isa != 'arm64ec':
                    raise QlErrorArch(f'x64 call to ARM64EC helper at {address:#x}')
                self.service_helper(self.helpers[address])
                continue
            owner = self.ranges.lookup(address)
            if owner.isa != self.thread.active_isa:
                self.route_boundary(address)
                continue
            instruction = self.decode_one(address, owner)
            engine = self.engines[self.thread.active_isa]
            observed_before = self.instructions
            engine.emu_start(address, address + instruction.size, timeout=remaining, count=1)
            if self.instructions == observed_before and self.stop_reason is None:
                raise RuntimeError(f'unhandled hybrid engine stop at {address:#x}')
    except Exception as error:
        self.failed = error
        for engine in self.engines.values():
            engine.emu_stop()
        raise
    finally:
        self.running = False
```

`on_instruction` increments the whole-run count once at a real guest instruction boundary, validates the engine against `thread.active_isa`, and records the decoded control-transfer category. A code hook which requests a pause before the instruction executes must leave its PC resumable and must not be reported as an executed body observation. Test the count semantics explicitly against Unicorn's own boundary-count behavior; keep separate native-body evidence from attempted/HLE instruction boundaries.

`request_stop` sets `stop_reason='pause'` and stops the active engine. `request_exit` records a masked 32-bit status and sets `stop_reason='exit'`; no other path may set successful guest termination. After `run` returns, an unexpected binding timeout or a pending Qiling callback exception must still be detected and raised, including when it occurs during the final instruction slice. Query the binding's timeout state and check the absolute deadline after each emulator return; do not classify it as an ordinary count pause.

Add tests using an injected monotonic clock, not sleeps: an instruction budget spanning at least four handoffs, timeout spanning the same handoffs, pause inside a callback followed by supported resume, a Python callback error which prevents the peer from running, and an unexplained `emu_stop`. Rerun the same coordinator selector after implementation.

- [x] **Step 3: Implement function entry, exit, and continuation return separately.**

The exact EC/x64 boundary rules for the selected compiler thunks are:

| Boundary | Inputs and required actions |
| --- | --- |
| x64 call/tail transfer to EC function | Validate function entry metadata/prefix. Read x64 return address at RSP, use `argument_sp=RSP+8`, copy the documented overlay, set `x4=argument_sp`, align EC SP down to 16, set LR to the x64 return address, set x9 to the EC function body, and run its entry thunk. Push an `entry` record with the original argument/return state. |
| EC exit thunk calls `dispatch_call_no_redirect` | Read target from x9 and continuation from LR. Validate the thunk's preceding `blr x16` hint and x64 target. Copy the overlay after the guest thunk has converted arguments; create the x64 return slot at `EC_SP-8`, set x64 RSP there and RIP to target, and push an `exit` record. Fifth x64 argument must remain at `RSP+0x28`. |
| x64 returns to a recorded EC exit continuation | Match the top exit record and the current return-slot/stack state before changing ISA. Copy returned x64 state into EC, restore EC SP to the thunk's saved caller SP, set EC PC to the continuation, and pop the record. Never read a function-entry prefix for this continuation. |
| EC entry thunk invokes `dispatch_ret` | Match top entry record and restored LR; the guest thunk has already converted the return value into x8 and restored the full nonvolatile XMM image. Copy the overlay, restore x64 RSP to `argument_sp`, set RIP to the recorded x64 return PC, and pop the record. |
| Signature-less entry thunk invokes `x64_jump` | Parameters are still in x64 form. If x9 selects EC, reuse the existing entry frame and run the final signature-specific entry thunk with x9 set to its body. If x9 selects x64, restore the original x64 callee-entry stack slot, transfer the adjusted parameter overlay, remove only the provisional entry frame, and continue x64. Never apply a second argument shuffle. |

Use full pair snapshots around each multi-register handoff, restoring or poisoning on any exception. Validate the complete frame and target before the first register mutation. Return classification uses recorded provenance plus current validated code, not merely an address that happens to match a function. Reject an unrecorded cross-ISA A64 branch; ordinary EC calls to x64 must pass through a supported helper.

Implement the exit-helper core as follows; `caller_sp` is the EC thunk SP after its own home/stack-argument allocation:

```python
def _dispatch_call_no_redirect(self):
    arm_engine = self.engines['arm64ec']
    target = arm_engine.reg_read(arm_regs.UC_ARM64_REG_X9)
    continuation = arm_engine.reg_read(arm_regs.UC_ARM64_REG_X30)
    caller_sp = arm_engine.reg_read(arm_regs.UC_ARM64_REG_SP)
    if self.ranges.lookup(target).isa != 'x64':
        raise QlErrorArch(f'exit helper requires an x64 target: {target:#x}')
    if self.memory.read(continuation - 4, 4) != bytes.fromhex('00023fd6'):
        raise QlErrorArch(f'invalid exit-thunk continuation at {continuation:#x}')
    if caller_sp & 15 or not self.thread.stack_limit <= caller_sp - 8 < self.thread.stack_base:
        raise QlErrorArch(f'invalid EC exit stack at {caller_sp:#x}')
    saved = self.context.capture()
    try:
        self.memory.write(caller_sp - 8, continuation.to_bytes(8, 'little'))
        self.context.copy_overlay('arm64ec', 'x64')
        self.engines['x64'].reg_write(x64_regs.UC_X86_REG_RSP, caller_sp - 8)
        self.set_pc('x64', target)
        self.thread.frames.append(HandoffFrame('exit', target, continuation,
                                              caller_sp, caller_sp - 8, self.pc('arm64ec')))
        self.thread.active_isa = 'x64'
    except Exception:
        self.context.restore(saved)
        raise
```

The four bytes `00 02 3f d6` are `blr x16`; verify this independently with Capstone and the compiler's actual exit thunk. When supporting a selected tail/call return variant, validate its corresponding stack phase explicitly: a normal x64 `ret` has already removed the synthetic slot, a tail `jmp` has not, and a `call` has added its own slot. Unsupported stack phases fail with the original frame and PC in the diagnostic; never silently reset an arbitrary guest stack. Add separate tests for continuation versus entry, nested frames with different return locations, tail forwarding, and misaligned x64 entry requiring EC realignment.

`entry_thunk` reads the signed 32-bit function-prefix displacement, clears its low two bits, adds it to the function address, and validates the target against checked EC ranges and any `CodeRangesToEntryPoints` record. Special return hints are handled first. The selected image's metadata is the authority for valid entries; every aligned EC address is not a callable function.

- [x] **Step 4: Implement checker, forwarding, and process-local helper slots.**

Allocate a logical helper page through Qiling's memory manager in Task 8, then call `set_helper_base`. Assign aligned addresses to the eight names in `HELPER_FIELDS`, register those addresses as private helper targets, and patch each checked image's nonzero pointer slots at `view.base + slot_rva` through shared memory. Unsupported get/set-x64-information operation types point to explicit failing handlers, not zero or success stubs. No general CFG protection is claimed; `_cfg` helpers still perform full ISA/target checks.

`check_icall`/`check_icall_cfg` take x11=target and x10=exit thunk. They preserve x0-x8, x15, q0-q7, x10, and all standard nonvolatiles. For an EC destination, return it in x11. For an x64 destination, return target in x9 and the supplied exit thunk in x11. Return to LR without changing the logical call frame. Implement the core using only those outputs:

```python
def _check_icall(self):
    arm_engine = self.engines['arm64ec']
    target = arm_engine.reg_read(arm_regs.UC_ARM64_REG_X11)
    exit_thunk = arm_engine.reg_read(arm_regs.UC_ARM64_REG_X10)
    resolved = self.resolve_ffs(target)
    owner = self.ranges.lookup(resolved)
    if owner.isa == 'arm64ec':
        arm_engine.reg_write(arm_regs.UC_ARM64_REG_X11, resolved)
    else:
        if self.ranges.lookup(exit_thunk).isa != 'arm64ec':
            raise QlErrorArch(f'invalid EC exit thunk at {exit_thunk:#x}')
        arm_engine.reg_write(arm_regs.UC_ARM64_REG_X9, resolved)
        arm_engine.reg_write(arm_regs.UC_ARM64_REG_X11, exit_thunk)
    self.set_pc('arm64ec', arm_engine.reg_read(arm_regs.UC_ARM64_REG_X30))
```

`check_call` additionally consumes its recorded patchable target/FFS pair: an unchanged FFS returns the EC body; a changed FFS becomes the x64 target of the supplied exit thunk. `resolve_ffs` may redirect only when the entire currently read canonical sequence matches its validated source bytes and branch destination. For the common 14-byte FFS, validate `48 8b c4 48 89 58 20 55 5d e9` and the signed rel32 target. If any byte differs, execute the current x64 range. Never remember an unconditional shortcut after the guest patches the FFS.

Add tests seeded with distinct values in every preserved register, including the high halves of q0-q7 and x10. Change one FFS byte after the first call and verify that the second call runs the patched x64 sequence; compare current bytes on every check. Exercise the real adjustor's `x64_jump` path in both final-EC and final-x64 target cases. Validate registrations transactionally: a failed image/helper patch removes its ranges and helper ownership; existing modules' slots stay unchanged.

Run `HybridHelperTests` and `HybridCoordinatorTests` immediately after helper implementation, then on Debug. Add a binding-level reduction to Unicorn only if these tests expose a distinct public binding defect; do not move the whole coordinator into Unicorn.

- [x] **Step 5: Commit the coordinator and helper contracts.**

```powershell
git -C Qiling add qiling/os/windows/arm64ec.py tests/test_windows_arm64ec.py
git -C Qiling commit -m "feat: coordinate hybrid execution and documented ARM64EC helpers"
```

## Task 8: Wire Opt-In Construction, Logical Hooks, and Transactional Loading

**Files:**
- Modify: [core.py](../../../Qiling/qiling/core.py), [core_hooks.py](../../../Qiling/qiling/core_hooks.py), [memory.py](../../../Qiling/qiling/os/memory.py), [pe.py](../../../Qiling/qiling/loader/pe.py).
- Modify: `Qiling/qiling/os/windows/arm64ec.py`, add active-engine views beside the coordinator.
- Modify/test: `Qiling/tests/test_windows_arm64ec.py`, classes `HybridModeTests`, `HybridHookTests`, and `HybridLoaderTests`.

**Interfaces:**
- Adds keyword-only `Qiling(..., windows_arm64ec: bool = False)` and read-only properties `windows_arm64ec: bool` and `process_arch: QL_ARCH`. In hybrid mode, `process_arch` is permanently `QL_ARCH.X8664`, while `ql.arch.type`, registers, disassembly and `ql.uc` follow the active ISA.
- Produces `HybridArch(ql: Qiling, coordinator: HybridCoordinator, arches: Mapping[str, QlArch])`, `HybridRegisters(coordinator: HybridCoordinator, arches: Mapping[str, QlArch])`, and `HybridUc(ql: Qiling, coordinator: HybridCoordinator)`. These views delegate existing architecture behavior; they do not implement another CPU backend.
- Extends `QlCoreHooks.__init__(uc: Uc, *, engines: Optional[Sequence[Uc]] = None)`; single-engine registrations retain their behavior. Hybrid handles own the complete engine/handle set and delete all registrations together.
- `QlMemoryManager._shared` is `None` for native runs and the Task 2 owner for hybrid runs.
- Loader consumes `SelectedImage` for the main EXE and every DLL, and `HybridCoordinator.register_image`/`unregister_image` for checked ranges/helper pointers. Hybrid cache requests fail before loader/cache construction or disk access.

- [x] **Step 1: Add mode/cache rejection tests before touching architecture construction.**

Test the explicit flag before any engine, hook, loader, or cache work. Use spies to prove that incompatible requests never reach `select_arch`, `select_loader`, or a supplied cache object's `restore`/`save`. Reject non-Windows OS, explicit ARM64/x86 architecture, shellcode-only mode, multithreading, non-A72 CPU override, and non-boolean mode values. Hybrid final images permit `archtype=None` or `QL_ARCH.X8664` only; EC is a process ABI, not a new `QL_ARCH` value.

```python
def test_hybrid_cache_rejected_before_cache_access(self):
    class RecordingCache(QlPeCache):
        def restore(self, path):
            raise AssertionError('cache restore must not be reached')
        def save(self, path, entry):
            raise AssertionError('cache save must not be reached')

    sample = Path(os.environ['QL_WINDOWS_ARM64_SAMPLE'])
    rootfs = Path(os.environ['QL_WINDOWS_ARM64_ROOTFS'])
    with self.assertRaisesRegex(QlErrorNotImplemented, 'ARM64EC DLL cache'):
        Qiling([str(sample)], str(rootfs), windows_arm64ec=True, libcache=RecordingCache())
```

Run `Invoke-PlanTests -Configuration Release -Selectors @('test_windows_arm64ec.HybridModeTests')` before implementing the flag. Add the public flag and this early guard before `select_arch` or `select_loader`:

```python
if type(windows_arm64ec) is not bool:
    raise TypeError('windows_arm64ec must be a bool')
self._windows_arm64ec = windows_arm64ec
if windows_arm64ec:
    if libcache is not False and libcache is not None:
        raise QlErrorNotImplemented('ARM64EC DLL cache is unsupported in the foundation')
    if code is not None or multithread:
        raise QlErrorNotImplemented('ARM64EC requires a PE and one logical thread')
    if ostype not in (None, QL_OS.WINDOWS) or archtype not in (None, QL_ARCH.X8664):
        raise QlErrorArch('ARM64EC requires a Windows x64-layout process')
```

Validate CPU/endian/thumb/profile restrictions with explicit values before creating engines. `cputype=None` selects `ARM64_CPU_MODEL.ARM64_A72`; only that same explicit model is accepted. Retain false-valued cache-object rejection rather than using `if libcache`, which would miss an object with a custom false truth value. Rerun the same rejection selector.

- [x] **Step 2: Construct the two private architectures before hooks and memory.**

Preserve the native constructor branch. In the new branch, validate the input PE identity with Task 3, set Windows/x64 process layout, construct the existing `QlArchARM64` and `QlArchX8664` implementations, set A72 explicitly, and enable the ARM64 floating-point unit through that architecture's existing method. Create `SharedMemory`, a `HybridThread` with initially unset TEB/stack addresses, and `HybridCoordinator`; replace only the exposed architecture with `HybridArch`.

Initialize `QlCoreStructs` once with little-endian 64-bit layout. Register hooks against both private raw engines, not the exposed `HybridUc`. Attach `_shared` immediately when the normal memory component is constructed, before Windows OS/heap/thread initialization can map pages. Run one normal Windows OS initialization, not one per architecture. Once the loader allocates the shared TEB/stack, fill the `HybridThread` addresses and set both x18 and GS.base.

Wire `Qiling.emu_start` to the coordinator and keep `_internal_exception` clearing/propagation around the whole run, not around every slice. A caught public-hook exception must poison the hybrid run and be re-raised after stop; it must never become a resumable pause. On a supported second `ql.run(begin=ql.arch.regs.arch_pc, ...)`, resume existing thread/pending-call state without rerunning PE initialization or resetting SP to `loader.init_sp`. Add pause/resume tests at both sides of a nested handoff and during a scheduled initializer.

The exposed views must implement this guard/delegation policy:

| Public surface | Hybrid behavior |
| --- | --- |
| `ql.arch.type`, `.regs`, `.disassembler`, `.assembler`, `.cpu` | Resolve the currently active underlying architecture on each access. |
| `ql.arch.save/restore`, `ql.arch.regs.save/restore` | Raise `QlErrorNotImplemented` for a partial hybrid context. Internal code uses `coordinator.context`. |
| `ql.uc.reg_read/reg_write` and read-only engine queries | Act on the active engine; do not change stable process layout. |
| `ql.uc.mem_read/write/map/unmap/protect` | Delegate through the logical Qiling memory owner, including peer invalidation and map information. |
| `ql.uc.emu_start/emu_stop` | Delegate to Qiling's coordinated entry/stop, not one raw engine. |
| `ql.uc.context_save/context_restore`, raw hook operations, MMIO, external `mem_map_ptr`, mutable CPU-model/exit controls | Reject with an operation-specific unsupported diagnostic. |
| `Qiling.save/restore`, memory snapshots, hybrid debugger/coverage modes not integrated in this stage | Reject before file I/O or partial state. |

Implement active register delegation with a small view rather than modifying every existing register manager:

```python
class HybridRegisters:
    def __init__(self, coordinator, arches):
        object.__setattr__(self, '_coordinator', coordinator)
        object.__setattr__(self, '_arches', arches)

    def __getattr__(self, name):
        if name in ('save', 'restore'):
            raise QlErrorNotImplemented('partial ARM64EC register context is unsupported')
        return getattr(self._arches[self._coordinator.thread.active_isa].regs, name)

    def __setattr__(self, name, value):
        setattr(self._arches[self._coordinator.thread.active_isa].regs, name, value)
```

`HybridArch` explicitly supplies `.regs` and `.uc`, rejects `.save/.restore`, and delegates its remaining architecture operations to the active existing object. `HybridUc` uses the operation table above; do not broadly forward mutations through `__getattr__`. Keep raw engines private to the coordinator and architecture implementations. Add tests which alternate active ISA and assert that register names, disassembly, PC and `ql.uc` agree while `process_arch` remains x64.

For constructor failures, close shared mappings/hooks and every selected-view object already created; retain backing references if a raw unmap failed. Do not leave two unreachable but live mapped engines after a rejected PE.

- [x] **Step 3: Route Qiling memory operations and hooks through their logical owners.**

For `QlMemoryManager.map`, use `_shared.map` when present, then add `map_info`; otherwise execute the existing body unchanged. Apply the same branch to read/write/protect/unmap. Move hybrid `del_mapinfo` after successful unmapping. Keep `map_anywhere`, heap placement, module labels, and source buffers owned by existing components. Reject `map_mmio`, `save`, and `restore` for a hybrid memory owner before partial work.

Use this branch pattern without changing the native ordering:

```python
if self._shared is not None:
    self._shared.unmap(addr, size)
    self.del_mapinfo(addr, addr + size)
    return
```

For hooks, extend `_ql_hook_internal` and `_ql_hook_addr_internal` to register one wrapped callback on each private engine. If the second registration fails, delete the first before publishing a logical handle. Update deletion and clear paths to remove each `(engine, native_handle)` pair. The callback wrapper validates the active engine before dispatch and retains `hookcallback`'s whole-run exception propagation.

Add exact-order tests for address/code/memory callbacks, user data, `QL_HOOK_BLOCK`, deletion during callbacks, removing a hook after a handoff, and second-engine registration failure. The same guest instruction must not produce duplicate public events. Architecture-specific `hook_insn` requests unsupported by hybrid mode raise before registering on either engine; they must not silently bind only x64. Ordinary single-ISA hook behavior is unchanged.

```python
self.assertEqual(events, [('arm64ec', ec_address), ('x64', x64_address)])
self.assertEqual(observed_registers, [0x11223344, 0x55667788])
handle.remove()
self.assertEqual(tuple(native_handles_after_removal), ())
with self.assertRaisesRegex(QlErrorNotImplemented, 'architecture-specific hybrid hook'):
    ql.hook_insn(lambda current: None, x64_regs.UC_X86_INS_SYSCALL)
```

Run `HybridModeTests`, `SharedMemoryTests`, and `HybridHookTests` immediately after wiring these components. Use a loader spy only to isolate constructor/hook contracts; real image loading is the next step and real acceptance remains Task 11.

- [x] **Step 4: Consume selected views in main/DLL loading and roll back publication.**

In the existing main-image and `load_dll` paths, use Task 4's selected PE before reading entry points, imports, exports, exception data or sizes. Choose the final base against the one logical memory map, then select/rebase once at that base. Do not invoke ordinary native `validate_pe_architecture` with the currently active ISA on hybrid images. Ordinary x64 and ARM64 loading retain the original path.

Allocate the helper page with `ql.mem.find_free_space` and `ql.mem.map`, label it `[ARM64EC helpers]`, then call `set_helper_base`. Publish the selected range/metadata records before executing required initializers, but inside a load transaction. Keep selected primary x64 exception tables and `ExtraRFETable` ARM64-format bytes identified separately by image/base/format; do not let the active ISA choose a whole process's runtime-function entry size. Stage 1 retains this data without claiming mixed-stack unwinding.

At main-image handoff, choose the initial ISA from the selected entry point's checked range. An EC executable may expose a compiler-generated x64 FFS entry; its machine label alone must not override that range. Prepare the existing x64 return-slot/shadow-space frame when the actual entry ISA is x64, or the aligned EC SP/LR entry state when it is EC, after dependency initialization. Preserve that prepared frame on resume; do not apply the x64 eight-byte adjustment globally to DLL calls or on every handoff.

Implement a private loader transaction using `contextlib.ExitStack`: register cleanup immediately after each owned allocation/publication. Record originals for changed import/forwarder bindings and LDR list links. Cleanup removes the failed image's memory mapping, `images` entry, module-path lookup, function tables, API/helper/range registrations, and any LDR links published by that transaction. Restore older bindings rather than deleting shared preexisting ones. If guest initialization has begun and fails, mark the hybrid process failed after cleanup; do not promise a full VM rollback or resume after arbitrary initializer side effects.

Use exact cleanup assertions around failure injection at view selection, import resolution, helper-slot patching, and required initialization:

```python
before_images = tuple(ql.loader.images)
before_ranges = ql._hybrid.ranges.snapshot()
before_modules = dict(ql.loader.module_path_lookup)
before_helpers = dict(ql._hybrid.helpers)
with self.assertRaisesRegex(QlErrorArch, 'bad-peer.dll'):
    ql.loader.load_dll('bad-peer.dll')
self.assertEqual(tuple(ql.loader.images), before_images)
self.assertEqual(ql._hybrid.ranges.snapshot(), before_ranges)
self.assertEqual(ql.loader.module_path_lookup, before_modules)
self.assertEqual(ql._hybrid.helpers, before_helpers)
self.assertFalse(ql.mem.is_mapped(failed_image_base, failed_image_size))
```

Add a forced nonpreferred-base loader case asserting real IAT binding and selected-view entry/exports, not only a pure parser rebase. Add a plain-ARM64 dependency rejection before any cache or native admission. Recheck the hybrid cache guard in `QlLoaderPE.__init__` as defense in depth for direct loader construction.

- [x] **Step 5: Run focused and shared-behavior regression selections, then commit.**

```powershell
foreach ($configuration in @('Release', 'Debug')) {
    Invoke-PlanTests -Configuration $configuration -Selectors @(
        'test_windows_arm64ec.HybridModeTests',
        'test_windows_arm64ec.HybridHookTests',
        'test_windows_arm64ec.HybridLoaderTests',
        'test_windows_arm64ec.SharedMemoryTests',
        'test_windows_arm64.WindowsPeCacheRegressionTests',
        'test_windows_arm64.WindowsPeEntryFrameTests',
        'test_cpu_models',
        'test_elf.ELFTest.test_elf_linux_arm64',
        'test_elf.ELFTest.test_elf_linux_arm64_static'
    )
}
git -C Qiling add qiling/core.py qiling/core_hooks.py qiling/os/memory.py qiling/loader/pe.py qiling/os/windows/arm64ec.py tests/test_windows_arm64ec.py
git -C Qiling commit -m "feat: integrate opt-in hybrid process ownership and PE loading"
```

Expected: new hybrid contracts and existing cache/entry/Linux behavior pass without changed single-ISA policy. This is the first Qiling wiring milestone, not the final real Windows acceptance gate.

## Task 9: Share Windows State and Dispatch APIs by Entry ABI

**Files:**
- Modify: [windows.py](../../../Qiling/qiling/os/windows/windows.py), [thread.py](../../../Qiling/qiling/os/windows/thread.py), [fncc.py](../../../Qiling/qiling/os/windows/fncc.py), [pe.py](../../../Qiling/qiling/loader/pe.py).
- Modify: [processthreadsapi.py](../../../Qiling/qiling/os/windows/dlls/kernel32/processthreadsapi.py), only the required `ExitProcess` termination contract.
- Modify: `Qiling/qiling/os/windows/arm64ec.py` for initialization continuations and qualified API aliases.
- Modify/test: `Qiling/tests/test_windows_arm64ec.py`, classes `HybridWindowsStateTests`, `HybridApiTests`, and `HybridInitializationTests`.

**Interfaces:**
- Extends existing `QlOsWindows.fcall_select(cc)` to select a preconstructed ARM64 or x64 `QlFunctionCall` using the active API entry ISA in hybrid mode; stable process layout remains x64.
- Produces: `HybridCoordinator.call(entry: int, args: Sequence[tuple[object, int]], *, abi: str, return_address: int, timeout: int) -> Optional[int]` for outside-loop loader calls, and `schedule_call(entry: int, args: Sequence[tuple[object, int]], *, abi: str, return_address: int, on_return: Callable[[int], None]) -> None` for an API-triggered required initializer. `call` returns `int` only when the guest reaches the return sentinel and completes successfully; it returns `None` only for an explicitly recorded `pause`, `count`, or guest `exit`, and callers inspect `last_result`, `pending_calls`, and `exit_status`. Timeout, callback/engine errors, malformed boundaries, and poisoned state still raise. Both use the same engine loop and full context frames, never nested emulator calls from callbacks.
- Produces: `QlOsWindows.hybrid_initializations: list[dict]`, with `module`, `entry`, `policy`, `completed`, `result`, and contextual `error` only on failure. Modeled bootstrap records are distinguished from native-return records and never set `completed=True` to pretend DllMain ran.
- Produces internal `ScheduledCall(entry: int, args: tuple[tuple[object, int], ...], abi: str, return_address: int, on_return: Callable[[int], None], snapshot: EnginePairSnapshot, deadline_ns: Optional[int])`; `HybridCoordinator.pending_calls` is a list of these records, preserved with internal pause state. Initialization deadlines cannot extend the enclosing logical run deadline.
- One existing `QlWindowsThread` refers to the coordinator's `HybridThread`. Reject creation/append of a second runnable hybrid thread before allocating or publishing it.

- User-approved amendment (2026-09-15): keep the above `Optional[int]` contract as the only Task 9 interface change; `completed=True` remains reserved for a native `TRUE` return at the sentinel and must not be set for pauses, counts, or guest exits.

- [x] **Step 1: Add shared TEB/last-error/heap and API timing tests.**

Use the real hybrid memory owner and actual calling-convention classes. Test each API from EC and x64 entry with independent stack/register patterns. In particular, call `SetLastError` from one ISA, read it through the other, read x18 and GS.base, and check the same TEB's LastError field at SDK offset `0x68`. Allocate one block with the existing Windows heap, store from each engine, and free using its original pointer.

```python
self.assertEqual(arm_engine.reg_read(arm_regs.UC_ARM64_REG_X18),
                 x64_engine.reg_read(x64_regs.UC_X86_REG_GS_BASE))
self.assertEqual(ql.mem.read_ptr(teb_address + 0x68, 4), 0x2468)
self.assertEqual(ql.os.last_error, 0x2468)
self.assertEqual(ql.mem.read(allocation, 8), b'EC64X64!')
self.assertEqual(ql.process_arch, QL_ARCH.X8664)
self.assertEqual(api_events, [('enter', active_isa, 9), ('call', active_isa, 9),
                              ('exit', active_isa, 27)])
```

Run `Invoke-PlanTests -Configuration Release -Selectors @('test_windows_arm64ec.HybridWindowsStateTests', 'test_windows_arm64ec.HybridApiTests')` before fixing the dispatch/state paths. Add enabled/disabled-policy pairs so hybrid strictness cannot change ordinary x64 missing-API fallback.

- [x] **Step 2: Bind both calling conventions to one Windows environment.**

In the hybrid branch of `_make_fcall_selector`, instantiate `arm.ms64` using the private ARM64 architecture and `intel.ms64` using the private x64 architecture. Do not bind both to whichever architecture happened to be active during Windows construction. Select dynamically at each API entry:

```python
hybrid_fcalls = {
    'arm64ec': QlFunctionCall(ql, arm.ms64(ql._hybrid_arches['arm64ec'])),
    'x64': QlFunctionCall(ql, intel.ms64(ql._hybrid_arches['x64'])),
}
return lambda cc: hybrid_fcalls[ql._hybrid.thread.active_isa]
```

Make API wrappers preserve and restore the previous `ql.os.fcall` with `try/finally`, so an observer/nested callback cannot leave the wrong convention selected. Preserve effective `ENTER` address/parameter replacement and `EXIT` timing. Explicit `CALL` overrides win over native admission exactly as on existing paths. Specialized EC helpers bypass `winsdkapi` entirely.

Initialize one shared x64-layout TEB using the existing `make_teb(64)` fields and one PEB/module table. Set the thread identity on both architectures, and make `last_error` use the shared TEB for both active ISAs. Enable GS-base state only on x64 and x18 only on ARM64; do not rebuild Windows structures on a handoff. Keep module paths, handles and environment owned by the original Windows object. Add guards to existing native ARM64 CRT/exception policy so active EC instructions do not accidentally enable native-ARM64-only context handling.

For Windows API aliases, use the selected export/redirect metadata to associate a qualified API with its checked FFS and EC entry addresses. Dispatch scalar APIs using the ABI at the actual intercepted entry. Do not mistake an EC body reached by an unmodified FFS shortcut for an unknown arbitrary native address. Keep native admission bounded to the real selected target used for foundation evidence (`ntdll!RtlCompareMemory`), plus the guest fixture's bodies/thunks; no DLL-wide unknown-API bypass.

Update the owning `ExitProcess` handler, preserving its existing DWORD truncation, so only an actual guest termination API sets the coordinator's exit state:

```python
ql.os.exit_code = params['uExitCode'] & 0xffffffff
if ql.windows_arm64ec:
    ql._hybrid.request_exit(ql.os.exit_code)
else:
    ql.emu_stop()
```

Test nonzero/truncated statuses and an ordinary `ql.emu_stop()` which must remain a pause. A test observer may record termination but must never set `exit_status` or replace the API.

Rerun the state/API selectors immediately. Add return-value tests where x64 uses RAX and EC uses x0, plus a fifth-argument API test on x64 and a ninth-argument scalar test on EC, so a constant first-register-only implementation cannot pass.

- [x] **Step 3: Make required initialization coordinated, bounded, and observable.**

Use the selected PE entry point. Preserve the existing modeled `kernel32`/`kernelbase` bootstrap policy explicitly; record `policy='modeled-bootstrap'`, `completed=False`, and no native result, not a fabricated successful DllMain. For every other selected nonzero initializer needed by the fixture, including both peer DLL architectures, require actual entry, observed return to the assigned sentinel, and BOOL TRUE. A missing entry is recorded as absent, not as execution. GUI blacklists are not an admission path for hybrid dependencies.

Outside guest execution, `call` saves the full pair/thread state, uses the active-entry calling convention to prepare arguments, runs the coordinator to its private sentinel under one initializer timeout, captures the return value, and restores both contexts in `finally`. Inside a callback, `schedule_call` records the required initializer and a completion continuation, stops the current slice, and lets the outer loop execute it before completing the API's result/EXIT observer. Make the return sentinel a private coordinator target rather than arbitrary bytes at the end of a loaded DLL.

Use the following outcome predicate for a required native initializer:

```python
if result.reason != 'end' or result.address != return_address:
    raise QlErrorSyscallError(f'{module_name}: hybrid DllMain did not return')
if return_value == 0:
    raise QlErrorSyscallError(f'{module_name}: hybrid DllMain returned FALSE')
event.update(completed=True, result=return_value)
```

Track pending loader calls separately from cross-ISA `HandoffFrame` records using this internal type. Include pending call state in supported pauses/resumes; reject public snapshots regardless. Test one DLL initializer which performs a mixed callback, one false return, one timeout, one missing required import, and a late dynamic load that suspends an API callback without recursive emulation. Assert that `EXIT` is not emitted until the scheduled initializer actually completes.

```python
@dataclass
class ScheduledCall:
    entry: int
    args: tuple[tuple[object, int], ...]
    abi: str
    return_address: int
    on_return: Callable[[int], None]
    snapshot: EnginePairSnapshot
    deadline_ns: Optional[int]
```

Unknown required imports and unsupported called boundaries raise `QlErrorModuleFunctionNotFound` or `QlErrorNotImplemented` with module/symbol/address and active ISA. Ordinary x64 retains its current fallback, including the six bounded prototype-name exclusions from the native C++ milestone. Do not turn existing tolerated x64 initializer bailouts into a new foundation success policy.

- [x] **Step 4: Run focused policy tests and enclosing native Windows regressions.**

```powershell
foreach ($configuration in @('Release', 'Debug')) {
    Invoke-PlanTests -Configuration $configuration -Selectors @(
        'test_windows_arm64ec.HybridWindowsStateTests',
        'test_windows_arm64ec.HybridApiTests',
        'test_windows_arm64ec.HybridInitializationTests',
        'test_windows_arm64.WindowsArm64AbiTests',
        'test_windows_arm64.WindowsStateRegressionTests',
        'test_windows_arm64.WindowsArm64ModulePathTests',
        'test_windows_arm64_cpp.CppNativePolicyTests'
    )
}
```

Expected: shared state and ABI-specific API handling pass on both backends, required initializer errors propagate, and disabled/native policies retain their assertions. If an additional API is demonstrably required by a selected initializer, reduce it in its existing DLL owner and rerun this gate; do not preload a CRT or substitute an initializer result.

- [x] **Step 5: Commit Windows integration after the focused gate passes.**

```powershell
git -C Qiling add qiling/os/windows/windows.py qiling/os/windows/thread.py qiling/os/windows/fncc.py qiling/os/windows/dlls/kernel32/processthreadsapi.py qiling/loader/pe.py qiling/os/windows/arm64ec.py tests/test_windows_arm64ec.py
git -C Qiling commit -m "feat: share Windows state and coordinate hybrid API initialization"
```

## Task 10: Collect and Verify an Isolated Hybrid Fixture

**Files:**
- Modify: [dllscollector.py](../../../Qiling/examples/scripts/dllscollector.py) and [setup-windows-arm64-md.ps1](../../../.vscode/setup-windows-arm64-md.ps1).
- Modify/test: `Qiling/tests/test_windows_arm64ec_integration.py`, classes `HybridCollectorTests` and `HybridSetupTests`.
- Reuse: existing `WindowsCollectorTests.make_sources` through a module import, and the source-independent verification pattern in [CppCollectorTests](../../../Qiling/tests/test_windows_arm64_cpp.py#L847).
- Private local configuration only: the nested rootfs repository's `info/exclude`, if the new destination is not already ignored. Never stage this fixture or its hives in Git.

**Interfaces:**
- Adds collector architecture `arm64ec` and setup `-SampleSet Arm64EC -SampleManifest <index>`, with optional `-System32`, `-Registry`, `-Rootfs`, `-VerifyOnly`, and existing overwrite rules.
- Extends `collect_arm64_specs(system32: Path, sample: Path, dll_overrides: Optional[Mapping[str, Path]] = None, *, architecture: str = 'arm64')` and `collect_arm64_sample_set(system32: Path, samples: Mapping[str, Path], dll_overrides: Optional[Mapping[str, Path]] = None, *, architecture: str = 'arm64')`. Preserve positional callers and the old default.
- `inspect_pe_binary(path, 'arm64ec')` uses a checked selected view and returns raw `machine`, `selected_machine`, `pe_view`, `view_sha256`, CHPE version, and selected imports/exports. The collector is not a second view decoder.
- Installed manifest retains existing `required_dlls`, `required_hives`, and per-ID `samples[identity].required_dlls`, adding `foundation={runtime:'none', cache:'disabled', cpu:'ARM64_A72', view_schema:1}`. Required DLL records include source hash, selected-view identity/hash, and explicit `origin_kind` of `microsoft` or `guest-built`.

- [x] **Step 1: Add union and source-independent verification tests.**

Use the existing collector source/hive fixture helper for infrastructure tests. A mocked PE inspector is appropriate for testing closure/manifest logic only; real selected-view parsing was established in Task 4 and is checked again during real setup. Import the test module as `arm64_tests`, not its TestCase classes.

```python
def stage_sources(self, root):
    system32, registry, rootfs, sample = arm64_tests.WindowsCollectorTests.make_sources(self, root)
    samples = {}
    for identity in sorted(HYBRID_IDS):
        path = root / (identity + '.exe')
        path.write_bytes(identity.encode('ascii'))
        samples[identity] = path
    for name in ('ntdll.dll', 'kernelbase.dll', 'kernel32.dll', 'x64peer.dll', 'ecpeer.dll'):
        (system32 / name).write_bytes(name.encode('ascii'))

    def inspect(path, expected_architecture=None):
        imports = []
        if path.name == 'ec-exe-x64-dll.exe':
            imports = [{'dll': 'x64peer.dll', 'symbols': ['x64_get_functions']}]
        elif path.name == 'x64-exe-ec-dll.exe':
            imports = [{'dll': 'ecpeer.dll', 'symbols': ['ec_get_functions']}]
        view = 'x64' if path.name == 'x64peer.dll' else 'arm64ec'
        if path.name in ('ntdll.dll', 'kernelbase.dll', 'kernel32.dll'):
            view = 'arm64x-ec'
        return {'machine': 0xAA64 if view == 'arm64x-ec' else 0x8664,
                'selected_machine': 0x8664, 'pe_view': view,
                'view_sha256': hashlib.sha256(path.read_bytes()).hexdigest(),
                'chpe_metadata_version': None if view == 'x64' else 2,
                'version': 'fixture', 'has_clr': False, 'imports': imports,
                'exports': {'x64_get_functions': None, 'ec_get_functions': None},
                'forwarders': []}
    return system32, registry, rootfs, samples, inspect
```

```python
def test_hybrid_union_retains_each_sample_closure(self):
    with tempfile.TemporaryDirectory() as temporary:
        system32, registry, rootfs, samples, inspect = self.stage_sources(Path(temporary))
        with patch.object(collector, 'inspect_pe_binary', side_effect=inspect):
            manifest = collector.collect_windows_files('arm64ec', system32, registry, rootfs, samples=samples)
            core = {'ntdll.dll', 'kernelbase.dll', 'kernel32.dll'}
            self.assertEqual(set(manifest['samples']['mixed-image']['required_dlls']), core)
            self.assertEqual(set(manifest['samples']['ec-exe-x64-dll']['required_dlls']), core | {'x64peer.dll'})
            self.assertEqual(set(manifest['samples']['x64-exe-ec-dll']['required_dlls']), core | {'ecpeer.dll'})
            shutil.rmtree(system32)
            shutil.rmtree(registry)
            collector.verify_manifest(rootfs, 'arm64ec', samples=samples)
```

Run `Invoke-PlanTests -Configuration Release -Selectors @('test_windows_arm64ec_integration.HybridCollectorTests')` before implementation. Add negative tests for a plain ARM64 dependency, altered selected-view identity, wrong sample set, same-basename conflicting source, missing required forwarded export, new stale DLL record, and a changed installed hash. Rejection must occur without overwriting another fixture.

- [x] **Step 2: Extend the existing closure engine and installed-view validation.**

Keep the current queue/cycle detection and source indexing. Thread the keyword-only `architecture` argument through `inspect_cached`, API-set resolution, recursive forwarders, and the sample-set union. Route `arm64ec` sample sets to that same algorithm instead of the static x64 DLL list. Add this collector dispatch shape:

```python
if architecture in ('arm64', 'arm64ec'):
    return collect_arm64_specs(system32, sample, dll_overrides=dll_overrides,
                               architecture=architecture)
```

In the hybrid inspector branch, open a source PE only for raw identity/version, call `select_image_view`, and take imports/exports from `view.pe`. Hash the preferred-base selected mapped bytes before process-local helper/IAT initialization to obtain deterministic `view_sha256`. Close both objects. Verify source and selected identities again from installed files; no original acquisition path may be required for `--verify-only`.

Update `verify_manifest` to reconstruct the closure from installed System32 and current sample identities for either native ARM64 or hybrid mode, with no change to native checks. Compare exact per-ID closures and the union, source hashes, view hashes/kinds, required hives, and declared no-cache/no-CRT policy. An origin path is provenance only, not a verification dependency. Preserve existing sample-rebuild semantics: a current sample with the same validated identity/closure is allowed only after its current build manifest/hash verifies; do not pretend the acquisition-time sample hash is the current one.

Rerun the collector selector, then `test_windows_arm64.WindowsCollectorTests` and `test_windows_arm64_cpp.CppCollectorTests`.

- [x] **Step 3: Extend setup without running native UCRT policy on hybrid samples.**

Add `Arm64EC` to the setup sample-set selector. Reuse the existing path-overlap and junction checks, protecting the static C, dynamic C, C++, and x64 fixture roots. Keep the EC branch ahead of UCRT pinning and VC runtime selection; reject explicit `-Ucrt` or `-VcRuntimeDirectory` overrides for foundation setup. Default the EC root/sample index to the approved new directories.

Read the exact three build identities using the same manifest validation contract as `load_hybrid_builds`, implemented in PowerShell with `ConvertFrom-Json`, `Get-FileHash`, and structured field comparisons. Add guest DLL overrides from the verified `x64peer.dll` and `ecpeer.dll` build records; do not pass native ARM64 CRT overrides into the hybrid collector.

```powershell
$arguments = @($collector, '--arch', 'arm64ec', '--rootfs', $root)
foreach ($entry in $hybridSamples) {
    $arguments += @('--sample-set', $entry.Id, $entry.Path)
}
if ($VerifyOnly) {
    & $python @arguments '--verify-only'
} else {
    $arguments += @('--system32', $System32, '--registry', $Registry)
    foreach ($peer in $hybridPeers) {
        $arguments += @('--dll-override', $peer.Name, $peer.Path)
    }
    if ($Overwrite) { $arguments += '--overwrite' }
    & $python @arguments
}
if ($LASTEXITCODE -ne 0) { throw 'ARM64EC fixture operation failed' }
```

`$hybridSamples` contains `{Id, Path}` records and `$hybridPeers` contains `{Name, Path, Sha256}` records validated from the build index. The hybrid branch must finish before the existing MD/Cpp UCRT-runtime assertions. For Microsoft dependencies, reuse signature validation at collection/verification; guest-built DLLs use exact validated build hashes and are not required to have a Microsoft signature. A user-supplied arbitrary unsigned DLL cannot acquire `guest-built` status merely by its filename.

Before staging, verify that the destination is ignored using `git -C Qiling/examples/rootfs check-ignore arm64ec_windows/Windows/System32/ntdll.dll`. If necessary, use the execution editor to add only `/arm64ec_windows/` to the nested rootfs repository's local exclude file found with `git rev-parse --git-path info/exclude`. Do not track it or alter unrelated ignore rules.

Run setup tests covering overlaps, parent/child paths, junction ancestors, tampered build hashes, invalid IDs, incorrect PE kinds, unsigned non-build overrides, and verify-only without acquisition directories. Assert that failures create no destination manifest and preserve protected fixture hashes.

- [x] **Step 4: Stage and verify the real isolated fixture, then commit.**

Use the validated Task 4 candidate source and prepared private registry directory. The existing native ARM64 rootfs may be a read-only acquisition source; it must not be edited or treated as an EC runtime root. Use the paths already verified in the workspace, not a downloaded substitute or host-native execution.

```powershell
& (Join-Path $workspace '.vscode/setup-windows-arm64-md.ps1') -SampleSet Arm64EC `
    -System32 (Join-Path $workspace 'Qiling/examples/rootfs/arm64_windows/Windows/System32') `
    -Registry (Join-Path $workspace 'Qiling/examples/rootfs/arm64_windows/Windows/registry')
if ($LASTEXITCODE -ne 0) { throw 'Hybrid fixture setup failed' }
& (Join-Path $workspace '.vscode/setup-windows-arm64-md.ps1') -SampleSet Arm64EC -VerifyOnly
if ($LASTEXITCODE -ne 0) { throw 'Hybrid fixture verification failed' }
Invoke-PlanTests -Configuration Release -Selectors @(
    'test_windows_arm64ec_integration.HybridCollectorTests',
    'test_windows_arm64ec_integration.HybridSetupTests',
    'test_windows_arm64_cpp.CppCollectorTests',
    'test_windows_arm64_cpp.CppSetupTests'
)
git -C Qiling add examples/scripts/dllscollector.py tests/test_windows_arm64ec_integration.py
git -C Qiling commit -m "feat: collect and verify isolated ARM64EC process views"
git add .vscode/setup-windows-arm64-md.ps1 Qiling
git commit -m "setup: stage the private ARM64EC foundation fixture"
```

Expected: a source-independent verified fixture with all three closures, real Arm64X alternate views, no CRT dependencies, no cache files, and unchanged existing fixture hashes. No runtime success is claimed by collection alone.

## Task 11: Prove Real Mixed Execution and ABI State

**Files:**
- Modify/test: `Qiling/tests/test_windows_arm64ec_integration.py`, class `HybridAcceptanceTests`.
- Reuse: [test_pe.py](../../../Qiling/tests/test_pe.py), `QLWinSingleTest` and `_stage_windows_arm64_cache_rootfs`; [test_windows_arm64_cpp.py](../../../Qiling/tests/test_windows_arm64_cpp.py), `is_native_body_instruction` and `is_cpp_runtime_python_code`.
- Fixture source adjustments, only if a discriminating test requires them: the four files from Task 5. Do not change their linkage, CPU, or entry policy to mask a runtime defect.

**Interfaces:**
- Produces: `stage_hybrid_case(directory: Path, identity: str) -> tuple[Path, Path, list[Path], dict]`, `run_hybrid_case(sample: Path, rootfs: Path, build: dict, *, variant: str = 'baseline') -> dict`, `assert_hybrid_result(result: dict, identity: str, variant: str) -> None`, and `record_hybrid_result(result: dict) -> None`.
- Variants: `baseline`, `registers`, `patched-ffs`, and `rebased` only.
- Result fields: `identity`, `variant`, `cpu_model`, `exit_code`, `termination`, `stop_reason`, `events`, `errors`, `teb`, `shared_sum`, `integer_results`, `variadic_results`, `pair_results`, `floating_results`, `bounce_result`, `adjustor_result`, `native_compare_result`, `body_roles`, `thunk_roles`, `register_checks`, `initializations`, `python_crt`, `cache_paths`, `backend_path`, `qiling_path`, and `unicorn_path`.
- Variant evidence also includes `ffs={unchanged_call, patched_call, x64_addresses, results}`, `rebased_images=[{module, preferred, actual, kind}]`, and per-register check records `{direction, register, before, after, return_pc, expected_return_pc, return_sp, expected_return_sp, nested}`. Empty variant evidence is rejected when that variant requires it.

- [x] **Step 1: Stage only the selected closure and add strict result assertions.**

Reuse the existing staging helper despite its historical cache-related name; pass `libcache=False` to every hybrid process. Its `source_rootfs`, `source_sample`, and `required_dlls` parameters already express the required isolated fixture boundary. Read the closure for exactly one identity from the installed manifest, then stage a new root with fresh writable registry state:

```python
def stage_hybrid_case(directory, identity):
    index_path = Path(os.environ['QL_WINDOWS_ARM64EC_SAMPLES'])
    builds = load_hybrid_builds(index_path)
    if identity not in HYBRID_IDS:
        raise ValueError(f'unsupported hybrid sample identity: {identity}')
    source_rootfs = Path(os.environ['QL_WINDOWS_ARM64EC_ROOTFS'])
    manifest = json.loads((source_rootfs / 'windows-manifest.json').read_text(encoding='utf-8-sig'))
    required = manifest['samples'][identity]['required_dlls']
    sample, rootfs, dll_paths = _stage_windows_arm64_cache_rootfs(
        directory,
        source_sample=index_path.parent / identity / 'fixture.exe',
        source_rootfs=source_rootfs,
        required_dlls=required,
    )
    return sample, rootfs, dll_paths, builds[identity]
```

Define the independent acceptance predicate using literal expected values, not values recomputed through production helpers:

```python
def assert_hybrid_result(result, identity, variant):
    expected_events = [204, 103, 202, 101, 200] if identity == 'x64-exe-ec-dll' else [104, 203, 102, 201, 100]
    assert result['identity'] == identity and result['variant'] == variant
    assert result['cpu_model'] == 'ARM64_A72'
    assert result['termination'] == [0] and result['exit_code'] == 0
    assert result['stop_reason'] == 'exit'
    assert result['events'] == expected_events
    assert result['errors'] == [0x1200, 0x1201, 0x1202, 0x1203, 0x1204]
    assert result['teb'][0] != 0 and result['teb'][0] == result['teb'][1]
    assert result['shared_sum'] == (8 if identity == 'x64-exe-ec-dll' else 7)
    assert result['integer_results'] == [285, 285]
    assert result['variadic_results'] == [166, 166]
    assert result['pair_results'] == [[11, 25], [11, 25]]
    assert result['floating_results'] == [16.25, 16.25]
    assert result['bounce_result'] == 13 and result['adjustor_result'] == 37
    assert result['native_compare_result'] == 4
    assert result['python_crt'] == [] and result['cache_paths'] == []
    expected_roles = {(isa, role) for isa in ('arm64ec', 'x64')
                      for role in ('integer', 'floating', 'aggregate', 'variadic', 'bounce')}
    assert expected_roles <= {tuple(item) for item in result['body_roles']}
    assert {'entry', 'exit', 'adjustor-entry'} <= set(result['thunk_roles'])
    assert ('arm64ec', 'ntdll!RtlCompareMemory') in {tuple(item) for item in result['body_roles']}
    required = [event for event in result['initializations'] if event['policy'] == 'required-native']
    assert all(event['completed'] and event['result'] for event in required)
    if identity != 'mixed-image':
        peer = 'ecpeer.dll' if identity == 'x64-exe-ec-dll' else 'x64peer.dll'
        assert any(event['module'] == peer for event in required)
    if variant == 'registers':
        checks = result['register_checks']
        assert {check['direction'] for check in checks} == {'x64-to-ec', 'ec-to-x64'}
        assert any(check['nested'] for check in checks)
        for check in checks:
            assert check['before'] == check['after']
            assert check['return_pc'] == check['expected_return_pc']
            assert check['return_sp'] == check['expected_return_sp']
        x64_vectors = {check['register'] for check in checks if check['direction'] == 'x64-to-ec'}
        assert {f'xmm{index}' for index in range(6, 16)} <= x64_vectors
    if variant == 'patched-ffs':
        evidence = result['ffs']
        assert evidence['unchanged_call'] and evidence['patched_call']
        assert evidence['x64_addresses'] and evidence['results'] == [285, 285]
    if variant == 'rebased':
        changed = [image for image in result['rebased_images'] if image['actual'] != image['preferred']]
        assert any(image['module'] == 'fixture.exe' for image in changed)
        assert any(image['kind'] == 'arm64x-ec' for image in changed)
```

Add pure predicate sensitivity tests by removing termination, deleting each required role, truncating a vector result, changing an event, and replacing a required initializer result with FALSE. They must fail independently of emulator execution. Record separate register/FFS/rebase assertions for their variants rather than making optional evidence silently disappear.

- [x] **Step 2: Add early native observation and run the baseline matrix in bounded children.**

Implement `run_hybrid_case` with a temporary wrapper around `QlLoaderPE.run` which installs observation after Qiling components exist but before the loader runs any guest initializers. Restore that method with `unittest.mock.patch.object` on scope exit. Install the existing full Python CRT audit before `Qiling(...)` construction and restore the previous profiler in `finally`, including constructor failure.

Use public Qiling code/address/memory hooks for evidence. Match build roles using selected image base plus recorded RVA; use the active architecture's Capstone decoder and the existing non-control/native-body predicate. An export-entry visit alone is insufficient. Record entry/exit/adjustor thunk bodies, native computation bodies in both ISAs, and actual selected `ntdll!RtlCompareMemory` computation with guest-buffer reads. Observe `ExitProcess` with `QL_INTERCEPT.ENTER`; never use a `CALL` override or set exit state in the observer.

Read `ql_fixture_state` through its independently recorded data RVA. Define ctypes structures matching the Task 5 C header, using integer-valued 64-bit function pointers rather than host-callable CFUNCTYPE fields. Before reading state, compare `ctypes.sizeof` and each field offset with `ql_fixture_layout` emitted by MSVC. Read exactly `count` events/errors after checking `count==5` and the fixed array capacity. Read each peer's attach counter and require one actual process-attach execution.

Create Qiling with `windows_arm64ec=True`, `cputype=ARM64_CPU_MODEL.ARM64_A72`, `libcache=False`, and no native ARM64 CRT/exception profile opt-in. Verify the private ARM engine's actual CPU-model query, not just a string stored in the manifest. Bound machine execution at `120_000_000` microseconds and the containing `QLWinSingleTest` at 180 seconds; report either timeout as failure, not as a skipped case. This foundation timeout is separate from the existing native C/C++ acceptance limits, which remain unchanged.

```python
def test_baseline_mixed_arrangements(self):
    for identity in sorted(HYBRID_IDS):
        with self.subTest(identity=identity):
            def child_case():
                with tempfile.TemporaryDirectory() as temporary:
                    sample, rootfs, dll_paths, build = stage_hybrid_case(Path(temporary), identity)
                    result = run_hybrid_case(sample, rootfs, build, variant='baseline')
                    assert_hybrid_result(result, identity, 'baseline')
                    record_hybrid_result(result)
                    return result
            result = QLWinSingleTest(child_case).run(timeout=180)
            assert_hybrid_result(result, identity, 'baseline')
```

Run `Invoke-PlanTests -Configuration Release -Selectors @('test_windows_arm64ec_integration.HybridAcceptanceTests.test_baseline_mixed_arrangements')`. If it fails, persist the actual module/PC/opcode/metadata/ABI state, create the smallest owning regression, repair that path, and rerun this exact case before widening. Do not bypass a real thunk, lower assertions, enable MAX, or substitute Python native results. Repeat the baseline on Debug after the Release slice passes.

- [x] **Step 3: Prove preserved registers around real compiler thunks.**

Add `test_register_preservation_matrix`, looping the same three identities with `variant='registers'`. Wrap the actual coordinator boundary methods in the test process; call the original methods, never replace their result. At the x64-to-EC boundary, after the x64 call has already chosen its target but before entry-thunk execution, save original caller values and seed RBX/RBP/RSI/RDI/R12-R15 and full XMM6-XMM15 with distinct patterns. At the recorded return PC, check the seeded values before restoring originals so the rest of the compiled caller can continue. Obtain expected return PC/SP from the real caller stack, independently of the coordinator's frame list.

For EC-to-x64 exit-helper boundaries, seed x19-x22/x25-x27 and the required low halves of d8-d15. Check FP/SP/LR against the actual captured caller/thunk state without corrupting live frame pointers. Verify preservation at the matching continuation before restoring any test seed. This is controlled ABI input plus observation; it must not repair a failing value or implement guest conversion logic.

```python
vector_patterns = {index: ((0x8877665544332200 + index) << 64) | (0x1020304050607000 + index)
                   for index in range(6, 16)}
for index, expected in vector_patterns.items():
    actual = x64_engine.reg_read(getattr(x64_regs, f'UC_X86_REG_XMM{index}'))
    assert actual == expected, (index, hex(actual), hex(expected))
assert observed_return_pc == caller_return_pc
assert observed_return_sp == caller_argument_sp
```

Record each successful boundary/register assertion in `register_checks` with direction, register, full value, and return location. Require both directions and at least one nested callback check per arrangement; absence of checks is a failure. Run the register-preservation method on both backends. A mutation removing entry-thunk Q-register restoration must be detected by a high-half assertion, not only by a crash.

- [x] **Step 4: Prove live FFS patching and real selected-view rebasing.**

Add `test_patched_ffs_matrix` for `mixed-image` and `ec-exe-x64-dll`. The EC `integer_call` is `hybrid_patchable` in Task 5, and the extra EC-to-EC pointer call ensures the checker sees its FFS. During the test, validate the selected canonical FFS, then change its `push rbp; pop rbp` pair at offsets 7/8 to two x64 NOPs. This preserves the fixture's result but must disable the old shortcut and execute the modified x64 bytes before returning through the real EC entry thunk. Reuse shared `ql.mem.write`; do not flush the peer manually in this acceptance test.

```python
original = bytes(ql.mem.read(ffs_address, 14))
assert original[:10] == bytes.fromhex('488bc448895820555de9')
ql.mem.write(ffs_address + 7, b'\x90\x90')
assert bytes(ql.mem.read(ffs_address + 7, 2)) == b'\x90\x90'
```

Require an earlier unchanged call and a later patched call in the same process so cached redirection would fail. If the compiler emits another documented canonical form, add its literal bytes and checked branch decoding to the focused helper test before supporting that form; do not assume offsets 7/8 for an unmatched sequence. The original source file and installed fixture hashes must remain unchanged.

Trigger the patch from an observation of the completed write to `results[1][2]`, between the two explicit EC integer-pointer calls in `FixtureEntry`. Check both stored results equal 285 and require x64 instruction visits in the modified FFS on the second call. This gives the test a deterministic patch point without inserting a sleep or replacing a guest function.

Add `test_rebased_mixed_image` using `mixed-image` and `variant='rebased'`. In the pre-loader wrapper, reserve the preferred main image base through logical memory, force relocation, and run the same exact result/role assertions. Include a real Arm64X dependency at a nonpreferred base, comparing selected view directory/function/helper locations with the known load delta. Do not relocate the cached/native source buffer or change CPU selection.

Run these two methods on Release and Debug after their focused tests pass. The complete real matrix is nine child executions per backend: three baseline, three register-preservation, two patched-FFS, and one rebased case. These are guest executions, not a repository-wide test-count requirement.

- [x] **Step 5: Persist exclusive evidence records and commit acceptance coverage.**

`record_hybrid_result` writes only when `QL_WINDOWS_ARM64EC_RESULTS` is set. Use one exclusive-created JSON record per `(identity, variant)` beneath the backend-specific result directory, with no cache/hive bytes. Record source/backend import paths, actual A72 query, selected image hashes/views, observed limits and outcomes. A duplicate filename in a fresh run is a test failure, not an overwrite:

```python
def record_hybrid_result(result):
    target = os.environ.get('QL_WINDOWS_ARM64EC_RESULTS')
    if not target:
        return
    root = Path(target)
    root.mkdir(parents=True, exist_ok=True)
    name = result['identity'] + '--' + result['variant'] + '.json'
    with (root / name).open('x', encoding='utf-8') as stream:
        json.dump(result, stream, indent=2, sort_keys=True)
```

Run the entire hybrid integration module on each backend, inspect the exact 9-record identity/variant set, and assert no skips, timeouts, cache files, or Python CRT substitutions. Nonreturning `ExitProcess` may leave its current call frame; verify balanced nested-return records before termination, not by fabricating an empty stack after process exit. Commit only the test/fixture/source fixes actually required by the observed failures:

```powershell
git -C Qiling add tests/test_windows_arm64ec_integration.py examples/src/windows/arm64ec
git -C Qiling commit -m "test: verify real hybrid calls thunks and process state"
```

## Task 12: Expose the CLI and Additive Workspace Workflows

**Files:**
- Modify: [cli.py](../../../Qiling/qiling/cli.py); leave [qltool](../../../Qiling/qltool) as the unchanged launcher.
- Modify: [tasks.json](../../../.vscode/tasks.json) and [README.md](../../../README.md).
- Modify/test: `Qiling/tests/test_windows_arm64ec_integration.py`, class `HybridWorkflowTests`.

**Interfaces:**
- Adds `qltool run --windows-arm64ec` and exactly seven task labels listed below.
- Adds one picker `windowsArm64EcSample` with values `mixed-image`, `ec-exe-x64-dll`, and `x64-exe-ec-dll`, default `mixed-image`.
- Leaves all native/x64 default tasks, aliases, existing fixture paths, and C/C++ sample selections unchanged.

- [x] **Step 1: Add forwarding, early-rejection, and task-graph tests.**

Test that the CLI forwards `windows_arm64ec=True` into `Qiling` construction, not as a late runtime mutation. Test that an ordinary run forwards false/default behavior. Reject the flag on the `code` subcommand and reject cache/debugger/unintegrated coverage combinations before constructing engines. A hybrid CLI run that stops without observed guest termination must return a failure status rather than the default zero OS exit field.

For tasks, parse JSON and assert exact labels, arguments, sample IDs, environment and dependencies. Do not assert an unchanged repository-wide task count. Assert these existing default dependency lists literally:

```python
self.assertEqual(tasks['Build/All/Release']['dependsOn'], ['Build/Unicorn/Release', 'Build/Qiling/Release'])
self.assertEqual(tasks['Build/All/Debug']['dependsOn'], ['Build/Unicorn/Debug', 'Build/Qiling/Debug'])
self.assertEqual(tasks['Test/Release']['dependsOn'], ['Test/Unicorn/Release', 'Test/Qiling/Release'])
self.assertEqual(tasks['Test/Debug']['dependsOn'], ['Test/Unicorn/Debug', 'Test/Qiling/Debug'])
expected_new = {
    'Build/Windows ARM64EC samples', 'Setup/Windows ARM64EC rootfs',
    'Verify/Windows ARM64EC rootfs', 'Run/Windows ARM64EC/Release',
    'Run/Windows ARM64EC/Debug', 'Test/Windows ARM64EC/Release',
    'Test/Windows ARM64EC/Debug',
}
self.assertEqual({label for label in tasks if 'ARM64EC' in label}, expected_new)
```

Run `Invoke-PlanTests -Configuration Release -Selectors @('test_windows_arm64ec_integration.HybridWorkflowTests')` before editing the CLI/task definitions.

- [x] **Step 2: Add the CLI flag and explicit terminal outcome check.**

Add the flag to `run_parser`, not the generic `code` parser; add its constructor argument using `getattr` so existing TUI/code option objects retain their default behavior:

```python
run_parser.add_argument('--windows-arm64ec', action='store_true',
                        help='run a Windows ARM64EC/x64 hybrid process')
ql_args['windows_arm64ec'] = getattr(options, 'windows_arm64ec', False)
if ql_args['windows_arm64ec'] and (options.gdb or options.qdb or options.rr or options.coverage_file):
    parser.error('ARM64EC debugger and coverage modes are unsupported in the foundation')
```

Keep the existing `ql.run(timeout=options.timeout)` path. Before the CLI's final `exit(ql.os.exit_code)`, require actual hybrid termination:

```python
if ql.windows_arm64ec and ql._hybrid.exit_status is None:
    parser.error('ARM64EC run ended without observed guest termination')
```

The core remains responsible for early cache rejection. Run the same workflow selector immediately; test nonzero ExitProcess propagation as well as normal zero exit.

- [x] **Step 3: Add the seven tasks and sample picker as structured records.**

Use these exact labels and dependency contracts:

| Label | Command/arguments | Dependencies |
| --- | --- | --- |
| `Build/Windows ARM64EC samples` | `pwsh -NoProfile -File .vscode/build-windows-arm64.ps1 -SampleSet Arm64EC` | None beyond its own toolchain validation. |
| `Setup/Windows ARM64EC rootfs` | `pwsh -NoProfile -File .vscode/setup-windows-arm64-md.ps1 -SampleSet Arm64EC` | `Build/All/Release`, `Build/Windows ARM64EC samples`, sequential. |
| `Verify/Windows ARM64EC rootfs` | Same setup script with `-SampleSet Arm64EC -VerifyOnly` | `Build/All/Release`, `Build/Windows ARM64EC samples`, sequential. |
| `Run/Windows ARM64EC/Release` | Workspace Python, `Qiling/qltool run`, selected fixture, new rootfs, `--windows-arm64ec --timeout 120000000 --verbose off` | Release All build, EC samples, EC verify, sequential. |
| `Run/Windows ARM64EC/Debug` | Same guests/flags with Debug backend environment | Debug All build, EC samples, EC verify, sequential. |
| `Test/Windows ARM64EC/Release` | Workspace Python `-m unittest -v test_windows_arm64ec test_windows_arm64ec_integration` | Release All build, EC samples, EC verify, sequential. |
| `Test/Windows ARM64EC/Debug` | Same selectors/guests with Debug backend environment | Debug All build, EC samples, EC verify, sequential. |

Use `${workspaceFolder}` paths and the existing task style. Test tasks run from `${workspaceFolder}/Qiling/tests` and include all fixture/environment variables from the shared runbook, since reused metadata/harness helpers need the existing native fixture paths too. Explicitly set `LIBUNICORN_PATH` per backend; verify/setup may prepare Release just as existing workflows do, but a Debug execution must load Debug. Do not introduce `/MTd`, `/MDd`, or an engine-model switch through task selection.

The following object construction spells out the four execution records without hand-maintained differences between configurations. Use the editor to apply the corresponding JSON records; this snippet does not write the task file:

```powershell
$folder = '${workspaceFolder}'
$executionTasks = @()
foreach ($configuration in @('Release', 'Debug')) {
    $dependencies = @("Build/All/$configuration", 'Build/Windows ARM64EC samples', 'Verify/Windows ARM64EC rootfs')
    $environment = @{
        ARM64EMU_WORKSPACE = $folder
        PYTHONPATH = "$folder/Unicorn/bindings/python"
        LIBUNICORN_PATH = "$folder/build/$configuration"
        QL_WINDOWS_ARM64_SAMPLE = "$folder/build/guests/arm64_windows/hello.exe"
        QL_WINDOWS_ARM64_ROOTFS = "$folder/Qiling/examples/rootfs/arm64_windows"
        QL_WINDOWS_ARM64_MD_SAMPLE = "$folder/build/guests/arm64_windows_md/hello.exe"
        QL_WINDOWS_ARM64_MD_ROOTFS = "$folder/Qiling/examples/rootfs/arm64_windows_md"
        QL_WINDOWS_ARM64_MD_UCRT = "$folder/build/windows11-arm64-23h2-ucrt/ucrtbase.dll"
        QL_WINDOWS_ARM64_CPP_SAMPLES = "$folder/build/guests/arm64_windows_cpp/samples.json"
        QL_WINDOWS_ARM64_CPP_ROOTFS = "$folder/Qiling/examples/rootfs/arm64_windows_cpp"
        QL_WINDOWS_ARM64EC_SAMPLES = "$folder/build/guests/arm64ec_windows/samples.json"
        QL_WINDOWS_ARM64EC_ROOTFS = "$folder/Qiling/examples/rootfs/arm64ec_windows"
    }
    $executionTasks += @{
        label = "Run/Windows ARM64EC/$configuration"
        type = 'process'
        command = "$folder/.venv/Scripts/python.exe"
        args = @("$folder/Qiling/qltool", 'run', '-f',
                 ($folder + '/build/guests/arm64ec_windows/${input:windowsArm64EcSample}/fixture.exe'),
                 '--rootfs', "$folder/Qiling/examples/rootfs/arm64ec_windows",
                 '--windows-arm64ec', '--timeout', '120000000', '--verbose', 'off')
        options = @{ env = $environment.Clone() }
        dependsOn = $dependencies
        dependsOrder = 'sequence'
        problemMatcher = @()
    }
    $executionTasks += @{
        label = "Test/Windows ARM64EC/$configuration"
        type = 'process'
        command = "$folder/.venv/Scripts/python.exe"
        args = @('-m', 'unittest', '-v', 'test_windows_arm64ec', 'test_windows_arm64ec_integration')
        options = @{ cwd = "$folder/Qiling/tests"; env = $environment.Clone() }
        dependsOn = $dependencies
        dependsOrder = 'sequence'
        problemMatcher = @()
    }
}
```

```json
{
  "id": "windowsArm64EcSample",
  "type": "pickString",
  "description": "Windows ARM64EC foundation sample",
  "default": "mixed-image",
  "options": ["mixed-image", "ec-exe-x64-dll", "x64-exe-ec-dll"]
}
```

Add README instructions for the seven opt-in workflows, explicit Python construction, private acquisition prerequisites, no-CRT/uncached scope, A72, and unsupported operation diagnostics. State that ordinary x64 defaults are unchanged and final parity remains dependent on stages 2/3. Do not imply that the absent EC CRT archives were installed by foundation setup.

- [x] **Step 4: Run workflow tests and real CLI runs on both backends, then commit.**

Run `HybridWorkflowTests` and `CppWorkflowTests` on both backends. Run each of the three selected sample IDs through the actual CLI on Release and Debug using the new run task's arguments. Verify exit status, selected backend path, installed fixture hashes, and no cache files. Use the VS Code task runner to verify the new task dependency graph; inspect the actual final task outcome, not just a prerequisite build's success.

```powershell
foreach ($configuration in @('Release', 'Debug')) {
    Invoke-PlanTests -Configuration $configuration -Selectors @(
        'test_windows_arm64ec_integration.HybridWorkflowTests',
        'test_windows_arm64_cpp.CppWorkflowTests'
    )
}
git -C Qiling add qiling/cli.py tests/test_windows_arm64ec_integration.py
git -C Qiling commit -m "feat: expose explicit hybrid Windows CLI mode"
git add .vscode/tasks.json README.md Qiling
git commit -m "tasks: add opt-in ARM64EC foundation workflows"
```

## Task 13: Run the Final Compatibility Gate and Record Stage 1 Only

**Files:**
- Verify: all changed owners and tests above, plus existing Windows ARM64/x64 and shared-engine selections.
- Update after observed acceptance: [README.md](../../../README.md), [support assessment](../../windows-x64-arm64-support-matrix.md), this plan's execution checkboxes and an appended execution record, and the approved specification's stage status.
- Private evidence only: `build/windows-arm64ec-acceptance/<run-id>/{Release,Debug}` and source/fixture fingerprints beneath that run directory.

**Interfaces:**
- Final evidence contains the exact identity/variant sets, per-backend outcomes/commands/limits, actual Python/native-library import paths, CPU models, required initialization results, and unchanged source fixture hashes.
- Completion claim is **mixed-execution foundation verified**. C/C++ `/MT` and `/MD` runtime parity, hybrid cold/warm caching, and bidirectional mixed-stack exceptions remain unimplemented obligations requiring later approved specifications/plans.

- [x] **Step 1: Build the final revisions and establish immutable baselines.**

Run the existing `Build/All/Release` and `Build/All/Debug` workflows after the last source change, then the EC sample builder and verify-only fixture operation. Do not regenerate native C/Cpp guests with different flags. Verify actual Qiling/binding imports and loaded backend DLL paths in a fresh process for each configuration. Record root/submodule revisions and dirty paths; disclose any intentionally uncommitted source rather than attributing it to a clean SHA.

Create a fresh timestamped evidence directory under the ignored build tree. Hash the canonical native C, MD, C++, and hybrid guest outputs plus installed DLL/hive inputs for ARM64 and x64. Exclude only known mutable registry overlays and generated cache files; do not exclude source DLLs because they are large. Record the exact input file set, not just its count. A changed immutable input after acceptance is a gate failure.

```powershell
$runId = (Get-Date).ToUniversalTime().ToString('yyyyMMddTHHmmssfffffffZ')
$resultsRoot = Join-Path $workspace "build/windows-arm64ec-acceptance/$runId"
New-Item -ItemType Directory -Path $resultsRoot -ErrorAction Stop | Out-Null
& (Join-Path $workspace '.vscode/build-windows-arm64.ps1') -SampleSet Arm64EC
if ($LASTEXITCODE -ne 0) { throw 'Final EC guest build failed' }
& (Join-Path $workspace '.vscode/setup-windows-arm64-md.ps1') -SampleSet Arm64EC -VerifyOnly
if ($LASTEXITCODE -ne 0) { throw 'Final EC fixture verification failed' }
```

Use this exact fingerprint set after final builds and before tests. It includes generated native/hybrid guest artifacts, canonical installed executables/DLLs/drivers, and the six private hive inputs; it deliberately excludes mutable cache/registry-overlay files by selecting immutable file types/names. Save only hashes and paths, not hive values:

```powershell
$inputPaths = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
foreach ($guest in @('arm64_windows', 'arm64_windows_md', 'arm64_windows_cpp', 'arm64ec_windows')) {
    $guestRoot = Join-Path $workspace "build/guests/$guest"
    if (-not (Test-Path -LiteralPath $guestRoot -PathType Container)) { throw "Missing guest output: $guestRoot" }
    foreach ($file in Get-ChildItem -LiteralPath $guestRoot -Recurse -File) {
        [void]$inputPaths.Add($file.FullName)
    }
}
foreach ($fixture in @('arm64_windows', 'arm64_windows_md', 'arm64_windows_cpp', 'arm64ec_windows', 'x8664_windows')) {
    $fixtureRoot = Join-Path $workspace "Qiling/examples/rootfs/$fixture"
    foreach ($file in Get-ChildItem -LiteralPath $fixtureRoot -Recurse -File) {
        if ($file.Extension -in @('.dll', '.exe', '.sys')) { [void]$inputPaths.Add($file.FullName) }
    }
    foreach ($hive in @('SYSTEM', 'SECURITY', 'SOFTWARE', 'HARDWARE', 'SAM', 'NTUSER.DAT')) {
        $hivePath = Join-Path $fixtureRoot "Windows/registry/$hive"
        if (-not (Test-Path -LiteralPath $hivePath -PathType Leaf)) { throw "Missing required hive: $hivePath" }
        [void]$inputPaths.Add($hivePath)
    }
}
$fingerprints = @($inputPaths | Sort-Object | ForEach-Object {
    @{ path = $_; sha256 = (Get-FileHash -LiteralPath $_ -Algorithm SHA256).Hash }
})
$fingerprints | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $resultsRoot 'inputs.json') -Encoding utf8
```

- [x] **Step 2: Run the complete foundation suite and named existing gates sequentially per backend.**

For each backend, set `QL_WINDOWS_ARM64EC_RESULTS` to its fresh result directory and invoke the two new test modules. Then run the native ARM64 C `/MT`, C `/MD`, C++ dual-linkage/exception/cache selections, the exact established x64 selection below, the affected binding checks, and native/Linux tests. Keep heavy Windows selections sequential so failures are attributable and fixture state is isolated.

```powershell
$nativeStatic = @(
    'test_pe.QLWinSingleTestHelperTests', 'test_windows_arm64',
    'test_pe.PETest.test_pe_win_arm64_hello_static',
    'test_pe.PETest.test_pe_win_arm64_hello_static_cached'
)
$nativeCpp = @('test_windows_arm64_cpp', 'test_windows_arm64_cpp_exceptions')
$x64Selection = @(
    'test_pe.PETest.test_pe_win_x8664_hello',
    'test_pe.PETest.test_pe_win_x8664_file_upx',
    'test_pe.PETest.test_pe_win_x8664_clipboard',
    'test_pe.PETest.test_pe_win_x8664_tls',
    'test_pe.PETest.test_pe_win_x8664_fls',
    'test_pe.PETest.test_pe_win_x8664_return_from_main_stackpointer',
    'test_pe.PETest.test_pe_win_x8664_return_from_main_exit_trap',
    'test_pe.PETest.test_pe_win_x8664_customapi',
    'test_pe.PETest.test_pe_win_x8664_cmdln',
    'test_pe.PETest.test_pe_win_x8664_libcache',
    'test_windows_cpp_x8664.CppTests_x8664',
    'test_pe_sys.PETest.test_pe_win_x8664_driver',
    'test_peshellcode.PEShellcodeTest.test_windowssc_x64',
    'test_peshellcode.PEShellcodeTest.test_read_ptr64',
    'test_struct.StructTestWindows'
)
$previousResults = $env:QL_WINDOWS_ARM64EC_RESULTS
$previousCppResults = $env:QL_WINDOWS_ARM64_CPP_RESULTS
try {
    foreach ($configuration in @('Release', 'Debug')) {
        $backendRoot = Join-Path $resultsRoot $configuration
        $logs = Join-Path $backendRoot 'logs'
        New-Item -ItemType Directory -Path $logs -ErrorAction Stop | Out-Null
        $env:QL_WINDOWS_ARM64EC_RESULTS = Join-Path $backendRoot 'hybrid'
        $env:QL_WINDOWS_ARM64_CPP_RESULTS = Join-Path $backendRoot 'cpp'
        Invoke-PlanTests -Configuration $configuration -LogPath (Join-Path $logs 'hybrid.log') -Selectors @(
            'test_windows_arm64ec', 'test_windows_arm64ec_integration'
        )
        Invoke-PlanTests -Configuration $configuration -LogPath (Join-Path $logs 'arm64-static.log') -Selectors $nativeStatic
        Invoke-PlanTests -Configuration $configuration -LogPath (Join-Path $logs 'arm64-dynamic.log') -Selectors @('test_windows_arm64_dynamic_crt')
        Invoke-PlanTests -Configuration $configuration -LogPath (Join-Path $logs 'arm64-cpp.log') -Selectors $nativeCpp
        Invoke-PlanTests -Configuration $configuration -LogPath (Join-Path $logs 'x64.log') -Selectors $x64Selection
        Invoke-PlanTests -Configuration $configuration -Suite Unicorn -LogPath (Join-Path $logs 'binding.log') -Selectors @('memmap.MemMap', 'hook_raises_exception')
        Invoke-PlanTests -Configuration $configuration -LogPath (Join-Path $logs 'linux.log') -Selectors @(
            'test_cpu_models', 'test_elf.ELFTest.test_elf_linux_arm64',
            'test_elf.ELFTest.test_elf_linux_arm64_static'
        )
        & $ctest --test-dir (Join-Path $workspace 'build') -C $configuration --output-on-failure --parallel 4 --timeout 120 2>&1 | Tee-Object -FilePath (Join-Path $logs 'native.log')
        if ($LASTEXITCODE -ne 0) { throw "Native compatibility failed: $configuration" }
    }
} finally {
    $env:QL_WINDOWS_ARM64EC_RESULTS = $previousResults
    $env:QL_WINDOWS_ARM64_CPP_RESULTS = $previousCppResults
}
```

Preserve exactly the two existing `StructTestWindows.test_wchar` and `test_wchar_array` skips with their `broken wchar implementation` reason. No new skip, expected-failure replacement, weaker assertion, or CPU change is an acceptable way to pass. Existing x64 tolerated initialization bailouts remain a qualification of that existing suite, not proof of hybrid initialization. The C++ cache matrix must still contain the exact expected workload/linkage/cache identity set, not merely a passing test-method count.

Capture stdout/stderr and exit statuses for each named selection in the private results directory. The recorded baseline is 26 x64 passes plus the two documented skips per backend; verify actual IDs and outcomes rather than asserting that every future test suite must always have 28 methods. If a named gate fails, retain its evidence and return to the owning local regression before rerunning the affected gates.

- [x] **Step 3: Validate exclusive hybrid records, initialization, identities, and unchanged inputs.**

Use the exact matrix below as the result-file oracle. Do not accept stale records from another run or configuration:

```python
expected = {(identity, variant) for identity in HYBRID_IDS for variant in ('baseline', 'registers')}
expected |= {(identity, 'patched-ffs') for identity in ('mixed-image', 'ec-exe-x64-dll')}
expected.add(('mixed-image', 'rebased'))
assert len(expected) == 9
for backend in ('Release', 'Debug'):
    paths = sorted((results_root / backend / 'hybrid').glob('*.json'))
    records = [json.loads(path.read_text(encoding='utf-8')) for path in paths]
    actual = {(record['identity'], record['variant']) for record in records}
    assert len(records) == len(expected) and actual == expected
    for record in records:
        assert_hybrid_result(record, record['identity'], record['variant'])
        assert Path(record['backend_path']).resolve().parent == (workspace / 'build' / backend).resolve()
    cpp_paths = sorted((results_root / backend / 'cpp').rglob('*.json'))
    cpp_records = [json.loads(path.read_text(encoding='utf-8')) for path in cpp_paths]
    cpp_expected = {(f'{linkage}/{workload}', mode)
                    for linkage in ('MT', 'MD')
                    for workload in ('hello', 'types', 'exceptions-od', 'exceptions-o2')
                    for mode in ('uncached', 'cold', 'warm')}
    assert len(cpp_records) == len(cpp_expected)
    assert {(record['id'], record['mode']) for record in cpp_records} == cpp_expected
```

Validate register variant direction/full-width records, patched-FFS native visits before/after mutation, forced-base identities, selected Arm64X views, successful required native initialization, no Python CRT calls, no hybrid cache paths, and observed termination. Compare all source/installed fingerprints with Step 1. Record CLI/task runs separately from these nine harness executions; do not conflate test methods, subtests, guest runs and assertions.

```powershell
$baselineInputs = Get-Content -LiteralPath (Join-Path $resultsRoot 'inputs.json') -Raw | ConvertFrom-Json
foreach ($entry in $baselineInputs) {
    if (-not (Test-Path -LiteralPath $entry.path -PathType Leaf)) { throw "Immutable input was removed: $($entry.path)" }
    $actualHash = (Get-FileHash -LiteralPath $entry.path -Algorithm SHA256).Hash
    if ($actualHash -ine $entry.sha256) { throw "Immutable input changed: $($entry.path)" }
}
Write-Output "Verified $($baselineInputs.Count) unchanged immutable inputs."
```

Query editor diagnostics for touched files and run the relevant Python syntax/type checks. Use `git -c core.whitespace=cr-at-eol diff --check` in each changed repository to avoid misreporting Windows CRLF as trailing whitespace. Stop once these named gates and meaningful touched-slice checks pass; do not add a repository-wide test-count gate for reassurance.

- [x] **Step 4: Record measured foundation status and review the complete change.**

Update the current support assessment's ARM64X/ARM64EC row and bounded verification text. State exactly which mixed arrangements/signatures and limitations are verified, the A72/backend/uncached scope, and that stage 1 is not feature parity. Keep that assessment focused on current capabilities; put commands/provenance/result-file references in this plan's appended execution record or private build evidence rather than turning the assessment into a setup/history document.

Keep these later obligations explicit in the completion record:

| Stage | Still required after this plan |
| --- | --- |
| 2 | Native C/C++ runtime/type workloads, normal startup, required CRT initialization, both `/MT` and `/MD`, view-aware DLL caches, exact uncached/cold/warm evidence, and corresponding workflows. |
| 3 | Standard C++ throws/catches across both ISA directions, nested mixed callbacks, rethrow identity, RAII and incomplete-constructor cleanup, compatible CRT ownership, and the final combined parity matrix. |

At implementation time, use the selected execution workflow's review gates and request a whole-change review of the verified source/test/task changes. Address concrete findings with focused red/green checks; rerun affected final gates before making a completion claim. This plan's author performs only the inline planning self-review, not an implementation review or subagent dispatch.

- [x] **Step 5: Commit integration and completion documentation separately.**

Commit only intended submodule/source changes and parent gitlink/task integration, then the measured completion documentation in its own commit. Verify staged paths before each commit; no generated binaries, hives, caches, or private logs are staged. Do not push or merge without the user's execution-stage decision.

```powershell
git add Qiling Unicorn
git diff --cached --name-only
git diff --cached --check
git commit -m "integrate: verify the Windows ARM64EC foundation"
git add README.md docs/windows-x64-arm64-support-matrix.md docs/superpowers/plans/2026-09-14-windows-arm64ec-mixed-execution.md docs/superpowers/specs/2026-09-14-windows-arm64ec-mixed-execution-design.md
git diff --cached --name-only
git diff --cached --check
git commit -m "docs: record verified mixed-execution foundation and remaining parity gates"
```

If integration gitlinks are already current, do not manufacture an empty integration commit. The completion record must distinguish the observed stage-1 gate from later runtime/exception work. Hand off to the stage-2 specification, not to a claim that the original parity goal is complete.

## Measured Execution Record: 20260915T1948178515242Z

Task 13 is complete for the Stage 1 mixed-execution foundation. Step 5 is
checked by the completion documentation patch that records this operation; the
controller applies that patch as the separate completion-docs commit after the
already separate integration commit.

Final evidence is retained under the ignored durable build root
`build/windows-arm64ec-acceptance/20260915T1948178515242Z`, with final-fix
evidence in `build/windows-arm64ec-acceptance/20260915T1948178515242Z/final-fix`
and the Release sequential supplement in
`build/windows-arm64ec-acceptance/20260915T1948178515242Z/Release/sequential`.
The root `summary.json`, final-fix `summary.json`, and Release sequential
`summary.json` are the durable machine-readable records; transient SDD reports
are not required to interpret the public docs.

Tested source identity:

| Repository | Gate identity | Completion identity |
| --- | --- | --- |
| Parent | `1c4855e1ff3b4eac615de6ecc93bd2f944d71597` during final source gates | integration commit `a4a9da4c164409370c8d4cc32c2af77c22239f0f` records Qiling `cab5a06e` and Unicorn `8e9c1125` |
| Qiling | final-fix gates ran from dirty worktree at `316e22bd4645ab7c71e0273d79ce66c215c55b23` | committed as `cab5a06e2a0854ea0f1007a8682c240a71681338` with matching tested worktree hashes for the six modified source files |
| Unicorn | `8e9c1125296fa0631e48cbcc76be1a8b5f9fa745` | unchanged and clean |

The final source gates and both reviews were approved: the independent
whole-change review identified I1-I3 and M1-M5 plus the M6 documentation limit,
the consolidated final-fix wave addressed them, and the single scoped final
re-review approved the result without an additional fix wave. M2 and M6 are
recorded in this completion documentation: ordinary native AA64 views remain
separate from the explicit hybrid opt-in, and the tested variadic evidence is
limited to compiler-owned thunks for the eight-argument fixture rather than a
general variadic ABI proof.

Executed final gates:

| Gate | Release | Debug |
| --- | --- | --- |
| ARM64EC foundation tests | 334 tests, 0 skips, exit 0 | 334 tests, 0 skips, exit 0 |
| Native ARM64 static C selection | 115 tests, 0 skips, exit 0 | 115 tests, 0 skips, exit 0 |
| Native ARM64 dynamic C selection | 50 tests, 0 skips, exit 0 | 50 tests, 0 skips, exit 0 |
| Native ARM64 C++ selection | 77 tests, 0 skips, exit 0; 24 exclusive C++ records | 77 tests, 0 skips, exit 0; 24 exclusive C++ records |
| x64 selection | 28 tests, 26 passed and 2 known wchar skips, exit 0 | 28 tests, 26 passed and 2 known wchar skips, exit 0 |
| Unicorn binding regression selection | 7 tests, 0 skips, exit 0 | 7 tests, 0 skips, exit 0 |
| ARM64 Linux/CPU-model selection | 9 tests, 0 skips, exit 0 | 9 tests, 0 skips, exit 0 |
| Native CTest selection | 12 tests, 0 failed, exit 0 | 12 tests, 0 failed, exit 0 |

The two x64 skips were exactly
`test_struct.StructTestWindows.test_wchar` and
`test_struct.StructTestWindows.test_wchar_array`, both with the existing
`broken wchar implementation` reason. No new skip, expected-failure
replacement, assertion weakening, or CPU-model substitution was accepted.
Existing x64 DllMain bailout qualifications remain qualifications of the x64
compatibility suite; they are not hybrid initialization evidence.

Exclusive record verification distinguished test methods from guest records.
Each backend produced exactly nine ARM64EC foundation guest records:
`mixed-image`, `ec-exe-x64-dll`, and `x64-exe-ec-dll` across three baseline,
three register-preservation, two patched-FFS, and one rebased selected-view
variant. Each backend also produced exactly 24 native ARM64 C++ records:
`/MT` and `/MD` times `hello`, `types`, `exceptions-od`, and `exceptions-o2`
times uncached, cold, and warm modes. ARM64EC records were uncached Cortex-A72
foundation runs with matching backend DLL identity, no Python CRT calls, no
hybrid cache paths, handoff-audit provenance, required initializer outcomes,
selected Arm64X view evidence, native `RtlCompareMemory`, shared state checks,
and observed guest exits.

Source and input guards were explicit. The immutable input guard checked 3441
generated guest, installed DLL/EXE/SYS, and hive inputs unchanged. The original
`sourcehashes-before.json` and `sourcehashes-after.json` cover only four parent
`.vscode` task/script files and are not presented as all-source timestamps.
The Release supplement read the existing 1401-record submodule manifest and
found zero current-head blob mismatches; the current postgate submodule
manifest records Qiling and Unicorn source-like tracked files as a freshness
check. The final-fix summary also records the six modified Qiling worktree
hashes before validation, after validation, and after commit, tying the dirty
`316e22bd` gate worktree to committed Qiling `cab5a06e` for those source paths.

One reporting qualification is retained. The historical `failure.json` was a
CRLF parser/reporting failure, not a failed test run. The earlier Release C++
gate overlapped later Release gates, so the Release sequential supplement
reran Arm64Cpp, x64, binding, Linux, and native CTest in order and parsed their
durable logs and records. Debug final-fix gates were fresh on 2026-09-16; the
Release final-fix gates were reconstructed from retained 2026-09-15 logs with
the CRLF-safe parser and verified record files.

Stage boundary retained:

| Stage | Remaining mandatory work |
| --- | --- |
| 2 | Normal startup for ARM64EC native C and C++ runtime/type workloads, both `/MT` and `/MD`, required CRT initialization, view-aware DLL caches, exact uncached/cold/warm cache evidence, and matching setup/run/test workflows. |
| 3 | Standard C++ throws and catches across both ISA directions, cross-ISA rethrow identity, nested mixed callbacks, RAII cleanup, partial-constructor ownership, compatible CRT ownership, and the final combined parity matrix. |

The acceptance record does not claim CRT startup, hybrid cache support, general
debugger support, a scheduler, CFG enforcement, persistent snapshots, broad
ARM64EC C/C++ runtime compatibility, mixed-stack exception parity, or overall
ARM64/ARM64EC feature parity.

## Specification Coverage

| Approved requirement | Implementing task/gate |
| --- | --- |
| Public two-engine feasibility, same-page invalid-decode boundary, guest writes and errors | 1; must pass before tasks 2-13. |
| Shared backing lifetime, protect/unmap/remap, executable writes and peer translations | 2, 7, 8; real FFS patch in 11. |
| Explicit Python/CLI hybrid mode, ordinary x64 default unchanged | 8, 12; native gates in 13. |
| Final AMD64+CHPE identification; no A641-only admission | 3, 5, 8. |
| Arm64X alternate private view plus relocation, selected imports/exports/exception metadata | 4, 8, 10, 11. |
| Sub-page executable ownership and native-only ARM64 rejection | 1, 3, 7, 8. |
| Metadata/target bounds, failed-load cleanup, contextual unsupported diagnostics | 3, 4, 7, 8, 9, 10. |
| Compiler entry/exit/adjustor thunks and current-code FFS behavior | 5, 7, 11. |
| Full-width internal state, entry versus continuation, nested callback returns | 6, 7, 11. |
| Nonrecursive scheduling, public hooks, callback errors, whole-run budgets and resume | 7, 8, 9. |
| One Windows state, TEB/PEB/heap/handles, active-entry API ABI and override timing | 8, 9, 11. |
| Required import/initialization outcomes and observed guest termination | 9, 11, 12. |
| Three compiler-built no-CRT arrangements, concrete integer/FP/aggregate/variadic results | 5, 11. |
| Real GPR/full-vector preservation, stack/return state, both ISAs and real selected dependencies | 6, 7, 11. |
| Existing builder/collector/harness ownership, private isolated fixtures and source-independent verification | 5, 10, 11. |
| Additive workflows, actual A72 and Release/Debug selection, early cache rejection | 8, 10, 12, 13. |
| Existing C/Cpp/linkage/cache/x64 plus native/binding/Linux compatibility | 8, 9, 12, 13. |
| No weakened assertions/new skips, truthful evidence and amendment boundaries | Global constraints and task-local gates; 13. |
| Both CRT linkages, hybrid caching, and bidirectional cross-ISA C++ cleanup/rethrows remain required | Retained stage-2/stage-3 obligations; not claimed implemented by stage 1. |

## Planning Review and Handoff

Historical planning note from 2026-09-14: this document was originally a plan,
not execution evidence, and all implementation checkboxes were intentionally
unchecked. As of the measured execution record above, the Stage 1
mixed-execution foundation has been implemented, verified, reviewed, and
recorded; Stages 2 and 3 remain separate mandatory work.

Inline planning self-review completed on 2026-09-14: all foundation specification sections map to tasks/gates above; global constraints retain the approved wording; task interfaces, fixture identities, CPU names, and existing test selectors were cross-checked. The review corrected ambiguous peer DLL names, explicit exit reporting, full nested-transition test inputs, selected-entry ISA handling, and isolation of native C++ evidence. No review subagent was dispatched.

Documentation validation checks embedded Python/PowerShell/JSON syntax, local links, unchecked task structure, unfinished-instruction markers, and ASCII/whitespace. Static Capstone decoding and literal arithmetic checks validate the reduced byte/result oracles without constructing an emulator. These checks do not establish compiler/linker correctness, engine feasibility, or Windows runtime success. Implementation starts only after the user chooses subagent-driven development or inline execution with review checkpoints.
