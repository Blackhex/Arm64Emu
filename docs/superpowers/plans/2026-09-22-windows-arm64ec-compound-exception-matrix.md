# Windows ARM64EC Compound Exception Matrix Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: use superpowers:subagent-driven-development. Source/test authors are FILE-READ-ONLY Explore / GPT-5.4; the controller applies patches, runs checks, reviews and commits. Steps use checkbox syntax.

**Goal:** Complete the remaining approved mixed-stack C++ exception cases and prove 12 identities x 3 cache modes x 2 backends = 72 real compound executions.

**Architecture:** Add a separate compound fixture and focused test module, preserving the completed lifetime slice. All ten cases exist in the initial `/MD /Od` pilot. Expand topology/linkage/optimization only after that pilot passes; add cache reuse after every uncached ownership combination passes. Genuine guest handlers and the existing nonrecursive coordinator remain authoritative.

**Tech Stack:** MSVC 14.44.35207, Windows SDK 10.0.26100.0, PowerShell 7, Python 3.13/unittest, pefile, local Qiling/Unicorn and existing Windows collector/cache helpers.

## Baseline And Constraints

- The [approved Stage 3 specification](../specs/2026-09-20-windows-arm64ec-mixed-exceptions-design.md) governs. The [completed lifetime plan](2026-09-21-windows-arm64ec-exception-lifetime-slice.md) is not reopened or counted toward the final72.
- Starting heads: parent `7c80153146bbd1b399a8db4614d907153fbbc6fe`, Qiling `63901171210548db0e748b8344699accd77697fb`, Unicorn `8e9c1125296fa0631e48cbcc76be1a8b5f9fa745`.
- Continue the approved existing master checkouts and reviewed per-task commits. No branch/worktree/push/merge, routine approval prompt, or cleanup of retained evidence.
- Preserve Cortex-A72, stable `process_arch=QL_ARCH.X8664`, shared same-address memory, one active guest thread and the existing handoff ledger. No second mixed-stack ledger.
- Public timeout `300000000us`, instruction count `10000000`, required initializer limit `30000000us`, child wall bound `600s`. No CPU/timeout/skip waiver.
- Full Python CRT audit starts before construction and remains active through close, with the positive constructor/instance-bound close witness. No guest CALL overrides, Python catch/destructor/CRT replay, host-native guest execution or vendor patches.
- Required initializers succeed; observed owner-qualified normal exit0 is mandatory. A default zero status or a pre-RET snapshot alone is not success.
- Only validation workers/children may use affinity `0xffff`; verify restoration. Do not change editor/parent/global policy or edit files/reports during guarded gates.
- Preserve canonical builds, DLLs, hives, manifests, caches, source fixtures and provenance with exact path/SHA256/size/mtime fences. No new DLL acquisition or rebuilding old fixtures.
- New build roots are exclusively `build/windows-arm64ec-exception-matrix/<RunId>`. New private run/result roots are separate; builder/run-root reuse is rejected before writes. The read-only build loader accepts existing immutable roots.
- Normal CRT only: `/EHsc /GR /GL- /Zi /std:c++17`, `/MD` or `/MT`, `/Od /Ob0` or `/O2`, `/INCREMENTAL:NO /DEBUG:FULL /OPT:NOICF /VERBOSE:LIB`. No `/ENTRY`, `/NODEFAULTLIB` or `/GS-`.
- Every throwing C boundary/function-pointer type explicitly uses `noexcept(false)`. No C++ class exports or guessed function-pointer casts.
- Prove storage/copy/destruction/deallocation owners per topology/linkage from actual compiler metadata and execution. Do not assume heap allocation. An incompatible required `/MT` combination stops for a reviewed design amendment, never an `/MD` substitution.

## File Ownership

Create four files beside the [lifetime fixture](../../../Qiling/examples/src/windows/arm64ec/exception_lifetime.h): `exception_matrix.h`, `exception_matrix_ec.cpp`, `exception_matrix_x64.cpp`, `exception_matrix_main.cpp`. Do not modify the lifetime or POD sources.

Create `.vscode/build-windows-arm64ec-exception-matrix.ps1` beside the [lifetime wrapper](../../../.vscode/build-windows-arm64ec-exception-lifetime.ps1). Import named AST helper definitions only from existing builders; never execute their bodies against canonical outputs.

Create one focused module `Qiling/tests/test_windows_arm64ec_exception_matrix.py`. Import the [existing exception owner](../../../Qiling/tests/test_windows_arm64ec_exceptions.py) and [runtime/cache owner](../../../Qiling/tests/test_windows_arm64ec_runtime.py) as module aliases, not TestCase classes. Do not split or duplicate the existing large modules wholesale.

Runtime edits are conditional on a real failure and belong to the nearest existing coordinator/context/Windows/loader/API owner, with regression coverage in that owner's existing class. No speculative new dispatcher or unwinder.

## Fixture Contract

The identity key and directory order is `linkage/optimization/topology`:

```python
MATRIX_IDS = tuple(
    f'{linkage}/{optimization}/{topology}'
    for linkage in ('MT', 'MD')
    for optimization in ('Od', 'O2')
    for topology in ('mixed-image', 'ec-exe-x64-dll', 'x64-exe-ec-dll')
)
PILOT_ID = 'MD/Od/x64-exe-ec-dll'
CACHE_MODES = ('uncached', 'cold', 'warm')
```

The wrapper has required safe-leaf `RunId`, optional toolchain/SDK parameters matching the lifetime wrapper, and closed scalar selectors `Topology`, `RuntimeLibrary`, `Optimization`. Their defaults are `x64-exe-ec-dll`, `MD`, `Od`; each also accepts `All`. Reject unknown parameters, reserved/traversing/rooted/overlong leaves and reparse-point ancestors before writes. All three `All` selectors produce exactly12 identities; defaults produce only the pilot. Backend is not a compiler option.

Root `index.json` has schema1, sample_set `arm64ec-exception-matrix`, selected selectors, source/helper/tool provenance and ordered identity descriptors. Each descriptor binds its relative `build.json` path/hash; each build binds all modules, captured commands and artifacts. The loader validates the exact selector cross-product, path containment, duplicate/missing/extra identities and all hashes independently. It does not infer runtime success from compilation.

Preserve the established field order, with a new magic and capacity:

```cpp
struct MatrixRecord {
    std::uint32_t event_id;
    std::uint32_t case_id;
    std::uint64_t object;
    std::uint64_t source;
    std::uint64_t cookie;
};
struct MatrixLog {
    std::uint32_t magic;
    std::uint32_t version;
    std::uint32_t record_size;
    std::uint32_t capacity;
    std::uint32_t count;
    std::uint32_t failures;
    MatrixRecord records[256];
};
static_assert(sizeof(MatrixRecord) == 32);
static_assert(offsetof(MatrixLog, records) == 24);
static_assert(sizeof(MatrixLog) == 8216);
```

The driver owns C-linkage `ql_exception_matrix_log`, initialized to magic `0x514c454d`, version1, record_size32, capacity256, count0, failures0 and zero records. Header-local noinline writers use volatile field stores followed by count publication. Preserve all64 cookie bits: `0x6f2d4d6c5a1b3c7e ^ case_id`, additionally XOR `0x100` for nested inner payloads. Guard source is zero; payload source is origin, except copies record the actual copy-source address. Boundary records have zero object/source. Failure phases990..993 increment failures and force nonzero return; overflow never writes outside capacity.

Use distinct `Payload<Origin::Ec>` and `Payload<Origin::X64>` types. Only their origin translation unit instantiates ordinary/copy constructors and destructor; opposite-ISA catches bind const references without copying. Use origin-tagged `Guard<Origin>` and incomplete aggregate/base/member helpers as well, so mixed-image COMDAT selection cannot silently change their writer ISA. Record writers are separately owned per translation unit/tag, not assumed one per image.

The common throwing callback signature and table are:

```cpp
enum class Origin : std::uint32_t { Ec = 1, X64 = 2 };
enum class CaseKind : std::uint32_t { Simple = 1, Rethrow = 2, Constructor = 3 };
struct CaseContext;
using MatrixCaseFn = void (__cdecl *)(CaseContext*) noexcept(false);
struct MatrixFunctions {
    std::uint32_t version;
    Origin origin;
    MatrixCaseFn throw_leaf;
    MatrixCaseFn catch_simple;
    MatrixCaseFn catch_rethrow;
    MatrixCaseFn outer_catch;
    MatrixCaseFn nested_callback;
    MatrixCaseFn construct_fail;
};
struct CaseContext {
    volatile MatrixLog* log;
    const MatrixFunctions* thrower;
    const MatrixFunctions* catcher;
    std::uint32_t case_id;
    std::uint32_t phase_base;
    CaseKind kind;
    std::uint32_t nested;
};
static_assert(sizeof(MatrixFunctions) == 56);
static_assert(sizeof(CaseContext) == 40);
extern "C" const MatrixFunctions* ql_matrix_ec_functions() noexcept;
extern "C" const MatrixFunctions* ql_matrix_x64_functions() noexcept;
extern "C" __declspec(noinline) int ql_matrix_x64_run_all(
    volatile MatrixLog*, const MatrixFunctions*, const MatrixFunctions*) noexcept(false);
```

Getters return immutable version1 tables of actual compiler function pointers. Table callbacks have explicit C-linkage shims where needed; typed private template helpers implement each origin's catch. The x64 checkpoint owns the ten-case loop, logs phases0/120, sets up context from literal case roles and calls `catch_simple` or `outer_catch`. It verifies getter/table versions and origins without casts.

For `mixed-image`, EC main links EC and x64 objects into one image. For `ec-exe-x64-dll`, EC EXE owns EC callbacks and x64peer exports its getter plus `ql_matrix_x64_run_all`. For `x64-exe-ec-dll`, x64 EXE owns the checkpoint/x64 callbacks and ecpeer exports its EC getter. Exports are exactly the required C APIs; no no-CRT substitute peer.

The noinline main calls the x64 checkpoint, writes C-linkage `volatile std::uint32_t ql_matrix_driver_returned` from zero to `0x514d5254` after the call, then returns the checkpoint status. The marker is outside the log and requires a qualified actual driver store. It prevents a tail-call-only driver from losing return proof.

## Literal Case Oracle

All ten cases are present in the first pilot, in numeric order. Event ID is `1000 * case_id + phase`. These literal phase lists, never build-manifest expectations, total184 records:

```python
SIMPLE = (0, 10, 20, 30, 40, 50, 60, 70, 80, 90, 100, 120)
NESTED = (0, 11, 10, 20, 30, 40, 50, 60, 70, 80, 90,
          200, 210, 220, 230, 240, 250, 260, 270, 280, 290, 300, 320,
          91, 92, 93, 94, 81, 95, 100, 120)
RETHROW = (0, 11, 10, 20, 30, 40, 50, 60, 70, 80, 90,
           92, 93, 94, 81, 95, 100, 120)
CONSTRUCTOR = (0, 10, 330, 340, 350, 390, 20, 30, 40, 50,
               60, 70, 360, 370, 380, 80, 90, 100, 120)
CASE_PHASES = {
    1: SIMPLE, 2: SIMPLE, 3: SIMPLE, 4: SIMPLE,
    5: NESTED, 6: NESTED, 7: RETHROW, 8: RETHROW,
    9: CONSTRUCTOR, 10: CONSTRUCTOR,
}
CASE_ISAS = {
    1: ('arm64ec', 'arm64ec'), 2: ('x64', 'x64'),
    3: ('arm64ec', 'x64'), 4: ('x64', 'arm64ec'),
    5: ('arm64ec', 'x64'), 6: ('x64', 'arm64ec'),
    7: ('arm64ec', 'x64'), 8: ('x64', 'arm64ec'),
    9: ('arm64ec', 'x64'), 10: ('x64', 'arm64ec'),
}
assert sum(map(len, CASE_PHASES.values())) == 184
```

`T` means thrower, `C` catcher, from each literal ISA pair. Module ownership follows actual topology and qualified build roles, not the record's own claims.

| Phases | Meaning And Required Writer |
| --- | --- |
| 0,120 | Begin/complete, x64 checkpoint |
| 10,80 | Catch-scope guard ctor/dtor, C |
| 20,40,70 | Source ctor, throw-from-reference, source dtor, T |
| 30,60 | Leaf guard ctor/dtor, T |
| 50,100 | Exception copy ctor/destructor, T |
| 90 | Typed intermediate or simple final catch, C |
| 11,81 | Outer final-catch scope guard ctor/dtor, T |
| 92,93,94 | Catch guard ctor, bare rethrow, catch guard dtor, C |
| 95 | Final catch after rethrow, T |
| 200,320 | Nested callback entry/completed, T |
| 210,280 | Inner catch-scope guard ctor/dtor, T |
| 220,240,270 | Inner source ctor/throw/source dtor, C |
| 230,260 | Inner leaf guard ctor/dtor, C |
| 250,300 | Inner exception copy/destructor, C |
| 290 | Inner typed catch, T |
| 91 | Original outer exception still alive after callback, C |
| 330,380 | Completed base ctor/dtor, T |
| 340,370 | Completed first member ctor/dtor, T |
| 350,360 | Completed second member ctor/dtor, T |
| 390 | Aggregate constructor body calls throw_leaf, T |
| 395 | Forbidden incomplete aggregate destructor |

Simple catch creates guard10 inside try and calls the thrower's leaf. Leaf creates source20 then guard30, records40 and throws from a const-reference helper, forcing one nontrivial copy50. Unwinding destroys60/70/80 before catch90; exception100 follows the catch.

For rethrow, T outer_catch creates guard11 and calls C catch_rethrow. Its typed catch90 creates guard92, records93 and executes bare `throw;`;94 then81 precede final catch95 of the same exception. No additional copy50 is permitted.

Nested cases use that same outer path. While catch90 is active, C calls T nested_callback. It copies context, swaps thrower/catcher, sets phase_base200 and kindSimple, logs200, calls its own catch_simple for the inner opposite-origin exception, logs320 and returns. C verifies the original live payload and logs91 before rethrowing. Older callback/handoff frames must survive inner handling, then be pruned only when actually abandoned by outer rethrow.

Constructor cases call T construct_fail under C guard10. A completed base and two members log330/340/350; constructor body390 calls throw_leaf. Member/base cleanup is360/370/380; aggregate destructor395 never executes. Do not instantiate an always-successful replacement object or replay cleanup in Python.

Relations: source ctor/throw/source dtor have identical object addresses; copy/catches/exception dtor share a distinct exception address; copy.source equals the source object. Each guard's ctor/dtor identity matches. Nested outer phases50/90/91/93/95/100 share identity; inner250/290/300 share a different simultaneously live identity. No global uniqueness requirement across dead objects or cases. Never dereference a dead source. Unexpected legal compiler copies require characterization and a reviewed contract decision, not learned expectations.

## APIs And Evidence

All new public APIs live in the new matrix test module:

```python
def load_exception_matrix_builds(root: Path) -> dict[str, dict]: ...
def decode_exception_matrix_log(raw: bytes) -> dict: ...
def assert_exception_matrix_result(testcase, result: dict, build: dict) -> None: ...
def run_exception_matrix_case(build: dict, private_root: Path,
                              *, cache_mode: str = 'uncached') -> dict: ...
def run_exception_matrix_cache_pair(build: dict, private_root: Path) -> dict[str, dict]: ...
def write_exception_matrix_result(result: dict, results_root: Path) -> Path: ...
def load_exception_matrix_results(results_root: Path) -> dict[tuple[str, str, str], dict]: ...
```

Build facts include identity, run_directory, modules, sample/peer, log/marker symbols, callback tables, roles and ownership candidates. Each role binds selected ISA, module, symbol, object/archive, RFE interval and actual bytes. Follow both payloads' ThrowInfo/catchable-type/copy/destructor references, real entry/exit thunk prefixes and x64/EC handler ownership; do not require an RFE for a fast-forward stub that has none.

Runtime results include identity/backend/cache_mode, actual package/native DLL paths, process UUID/PID and parent-observed child exit, limits/profile/CPU, raw log/decoded records, actual field/count stores and register prestates, case_results, native/body/ownership hits by case, checkpoint state, driver marker, required initializers, qualified termination, complete CRT audit/witness, cache events/fingerprints, input fences and restored affinity. Preserve failure snapshots before teardown and attach final audit/affinity after teardown/restoration. JSON creation is exclusive; no default=str or silently missing observations.

Phase0 count publication activates a case; phase120 closes it. Native throw/dispatch/language handler/unwind and payload lifetime roles must execute in each case, not only during startup or another case. Within-ISA controls require their actual handler; cross-ISA/nested/rethrow cases require both relevant frame-handler owners. Capture selected-code bytes, not just export labels/prologs without body qualification.

Storage evidence is `caller-stack` or `allocator-backed`, established by native throw/copy metadata and live addresses/stack bounds or actual allocation/deallocation observations. Stack storage requires correct scope/restored-stack evidence, not a fabricated free. Allocator-backed storage requires the native origin/cleanup helper and real allocation/free relation. Split `/MT` proves compatible independent runtime domains, never infers them from compiler version.

At actual x64 checkpoint entry, save original caller GPRs/XMM6-XMM15, write distinct seeds and read back actual values. Before its owned decoded RET after the epilogue, require SP==entrySP, unchanged return slot, full seeded values and the original handoff prefix; restore caller values before RET. Capture real post-call driver marker and final qualified exit to establish completed return. Do not label the pre-RET snapshot alone as a returned function or require zero terminal CRT shutdown frames.

Reuse `lifetime_tests._run_exception_lifetime_audited`, `_exception_lifetime_affinity`, exclusive JSON and low-level PE helpers. If duplicated scalar decoding is necessary, extract only `decode_exception_scalar_store(instruction, isa)` into the old owner with unchanged old strict defaults and focused existing tests. It returns width/base/source/displacement for supported scalar MOV/STR/STUR/STLR, never observed register values. New case-aware observers read actual engine registers and bound decode bytes by role/image ends (x64 max15).

`run_exception_matrix_case` stages a fresh root and permits uncached or cold. Reject standalone warm before writes; warm requires the pair API. Internal `_run_exception_matrix_staged(build, stage, *, cache_mode)` uses the already staged closure and one audited `QLWinSingleTest(...).run(timeout=600)` child. Pair stages once, calls it cold then warm in separate children, resets only process registry overlays, and returns both records. No second public call on an existing root.

No new UI tasks are needed: document these public selectors and explicit environments. Preserve all existing task/CLI defaults. Actual compatibility invocations reuse task command/args/env without build/setup dependencies.

## Shared Runbook

Use the workspace virtual environment, local bindings and the selected native DLL in a fresh process per backend. Merge `options.env` from `Test/Windows ARM64 C++/<Backend>` and `Test/Windows ARM64EC runtime/<Backend>` in the [actual task definitions](../../../.vscode/tasks.json), replacing `${workspaceFolder}`. Restore environment/CWD afterward. Do not run task prerequisites or set affinity on the shell/editor.

New environment names are `QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_BUILD_ROOT`, `QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_RUN_ROOT`, `QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_RESULTS_ROOT`. The first is immutable input; the other two are fresh persistent evidence roots. All Python file entrypoints are main-guarded for Windows spawn.

```powershell
$workspace = 'C:/Projekty/Arm64Emu'
$python = "$workspace/.venv/Scripts/python.exe"
$runId = 'matrix-' + [guid]::NewGuid().ToString('N')
$builder = "$workspace/.vscode/build-windows-arm64ec-exception-matrix.ps1"
$env:QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_BUILD_ROOT = "$workspace/build/windows-arm64ec-exception-matrix/$runId"
$env:QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_RUN_ROOT = "$workspace/build/windows-arm64ec-exception-matrix-runs/" + [guid]::NewGuid().ToString('N')
$env:QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_RESULTS_ROOT = "$workspace/build/windows-arm64ec-exception-matrix-results/" + [guid]::NewGuid().ToString('N')
```

Task tests use existing unittest conventions and [test-writing practices](../../test-writing-practices.md). Discover/count actual methods, require positive execution, no errors/failures/new skips, actual exit status/import/DLL identity and immutable fences. Synthetic controls, pilot runs and record mutations are not final matrix rows.

### Task 1: Build And Characterize The Complete Pilot Fixture

**Files:** Four new guest sources, new parent wrapper, new matrix test module. Old sources/builders unchanged.

**Interfaces:** `load_exception_matrix_builds`; `ExceptionMatrixBuildTests.build_fixture(selectors: dict) -> Path` stages the new sources and required existing helper scripts into a fresh private workspace and invokes the actual new wrapper. One class-owned build serves read-only cases; mutations use further private copies.

- [x] **Step 1: Add tests before the wrapper/reader.** Assert the missing public reader before I/O, then unsafe/reused-root/unknown-argument refusal and unchanged marker bytes/mtimes. Do not call a canonical builder for RED.

```python
def test_pilot_has_the_compiled_log_and_both_payload_owners(self):
    reader = globals().get('load_exception_matrix_builds')
    self.assertTrue(callable(reader), 'missing load_exception_matrix_builds')
    builds = reader(self.build_fixture({}))
    self.assertEqual(set(builds), {'MD/Od/x64-exe-ec-dll'})
    self.assertEqual(builds[PILOT_ID]['log']['size'], 8216)
    self.assertEqual(builds[PILOT_ID]['log']['records_offset'], 24)
    self.assertEqual(set(builds[PILOT_ID]['payloads']), {'arm64ec', 'x64'})
```

- [x] **Step 2: Run `ExceptionMatrixBuildTests` on Release; observe missing API/guard behavior, not missing module, SDK or environment.** The new module exists before this invocation: `& $python -m unittest -v test_windows_arm64ec_exception_matrix.ExceptionMatrixBuildTests` from Qiling/tests with the runbook environment.
- [x] **Step 3: Implement all ten case bodies and pilot-only build support.** Callback shims/typed catches follow the contracts above; nested/rethrow bodies execute actual bare `throw;`. Constructor failure is a real base/two-member constructor that throws from its body. Reuse captured tool discovery/calls and MD support archive ownership; create no rootfs and execute no guest here.

```cpp
matrix::Guard<current_origin> catch_guard(context, 92u, 94u);
record_payload(context, 93u, payload);
throw;
```

Each origin translation unit defines its compile-time `current_origin`. `record_payload` is a new header-local helper that records the live payload address/origin/cookie through the owning writer; `Guard<current_origin>` records the supplied ctor/dtor phases. It does not synthesize later events. All origin payload copy/destructor and boundary functions are noinline; `/O2` remains future expansion, not `/Od` relabeling.
- [x] **Step 4: Implement strict independent build validation.** Verify captured tool operation graph, actual exports/imports/map/archive provenance, selected views, log initial bytes, both payload metadata chains, callback pointers/thunks and x64 checkpoint/driver-marker roles. Corrupt each in private copies, including refreshed self-hashes, and require rejection.
- [x] **Step 5: Run new build tests and existing lifetime/characterization classes on both backends.** Preserve a fresh pilot build for Task2 with source/helper/tool hashes. Review and commit Qiling fixture/tests separately from the parent wrapper; no runtime-feasibility claim.

### Task 2: Prove All Ten Pilot Cases Through An Audited Runner

**Files:** New matrix module; minimal shared scalar helper only if used by both harnesses; nearest existing runtime owner/test class only after an actual failure.

**Interfaces:** `decode_exception_matrix_log`, `assert_exception_matrix_result`, uncached `run_exception_matrix_case`, `_run_exception_matrix_staged`. Pure private `_assert_exception_matrix_case(testcase, case_id, records, *, writers)` validates one literal case before composition. `ExceptionMatrixOracleTests.case_control(case_id)` returns independently literal records/writer facts, not a fake authenticated build.

- [x] **Step 1: Add pure decoder/relations and real-byte observer rejection tests.** Cases include omitted cleanup, extra rethrow copy, changed catch identity, source==exception, wrong cookie/ISA/module, forbidden395, publication before fields, stale selected bytes, missing per-case native roles, missing driver return, high SIMD corruption and missing audit witness.

```python
def test_rethrow_cannot_change_the_exception_identity(self):
    oracle = globals().get('_assert_exception_matrix_case')
    self.assertTrue(callable(oracle), 'missing _assert_exception_matrix_case')
    records, writers = self.case_control(7)
    oracle(self, 7, records, writers=writers)
    final_catch = next(record for record in records if record['event_id'] == 7095)
    final_catch['object'] ^= 0x40
    with self.assertRaises(AssertionError):
        oracle(self, 7, records, writers=writers)
```

- [x] **Step 2: Run `ExceptionMatrixOracleTests` and `ExceptionMatrixRunnerContractTests` for RED, then implement the literal oracle and lifecycle collector.** Decoder checks exact8216 bytes/header/count bounds; full acceptance requires184 records/all10 cases/failures0 and untouched unused records. Bind static and observed facts to independent sources, not each other.
- [x] **Step 3: Stage the pilot's actual closure and implement early observers.** Reuse existing collector/staging primitives and source provenance; install observation before loader work and register partial Qiling ownership. Profile explicitly enables runtime/exceptions, declares allowed CRT families without forced loads, and retains limits. Parent records actual validated child exit; failures retain snapshot, final audit and restored affinity without masking the primary exception.
- [x] **Step 4: Execute `ExceptionMatrixPilotTests.test_md_od_uncached` on Release, then Debug only after Release passes.** It loads PILOT_ID from BUILD_ROOT, uses a fresh RUN_ROOT, calls runner then public predicate and writes an exclusive pilot result. All10 cases are required from this first execution.

```powershell
Push-Location "$workspace/Qiling/tests"
try {
    & $python -m unittest -v test_windows_arm64ec_exception_matrix.ExceptionMatrixPilotTests.test_md_od_uncached
    if ($LASTEXITCODE -ne 0) { throw 'Compound pilot failed' }
} finally { Pop-Location }
```

- [x] **Step 5: Resolve only observed failures, then review/commit.** Preserve each failed run. Select the directly deciding owner and a cheap discriminating regression in its existing class; observe RED, apply the smallest authored fix, immediately rerun that check and the same Release pilot. Preserve old lifetime predicates/fixture. Run covering oracle/lifecycle/affected-owner checks both backends and the unchanged lifetime case if shared code changed. Commit only after both pilot runs and task review pass.

### Task 3: Expand And Qualify All Twelve Uncached Identities

**Files:** New wrapper/sources/module; runtime owner only under the same failure protocol.

**Interfaces:** Expand closed selector support; keep defaultpilot behavior. `ExceptionMatrixOwnershipTests` validates independent build/runtime owner relations; `ExceptionMatrixUncachedTests.test_all_identities` executes12 diagnostic uncached cases per backend.

- [x] **Step 1: Add selector/ownership tests for nonpilot requests before expansion.** `All/All/All` must produce the literal12, with no duplicate/trailing descriptor or wrong per-module machine/linkage/optimization. Default remains one. Build source copy/destructor owners must match actual metadata references, not a nonempty string.

```python
def test_all_selectors_cover_the_exact_cross_product(self):
    root = self.build_fixture({'Topology': 'All', 'RuntimeLibrary': 'All', 'Optimization': 'All'})
    builds = load_exception_matrix_builds(root)
    self.assertEqual(set(builds), set(MATRIX_IDS))
    for identity, build in builds.items():
        self.assertEqual(build['identity'], identity)
        self.assertEqual(tuple(identity.split('/')), (build['linkage'], build['optimization'], build['topology']))
```

- [x] **Step 2: Observe unsupported-selection/ownership RED, then implement genuine link graphs.** Mixed image links EC driver/EC+x64 bodies; split topologies use genuine opposite-ISA peers and typed getters. Static EC helper archive is selected from actual `/MT` toolchain libraries, not the MD archive by assumption. Capture optimizer-stable owner bodies and actual static CRT roles.
- [x] **Step 3: Characterize then execute in order: remaining MD/Od topologies, all MD/O2, all MT/Od, then MT/O2.** For each new topology/linkage prove storage/copy/destruction/deallocation and per-case native handler ownership before accepting. Diagnose first failures locally; no vendor patch, extra acquisition, CPU change, skip or partial-MD completion.
- [x] **Step 4: Run `ExceptionMatrixBuildTests`, `ExceptionMatrixOwnershipTests` and `ExceptionMatrixUncachedTests` on both backends.** Use a fresh full build with `& $builder -RunId $runId -Topology All -RuntimeLibrary All -Optimization All`, followed by fresh per-backend RUN_ROOTs. These24 diagnostic runs are not the final official72.
- [x] **Step 5: Review and commit the complete uncached identity/ownership scope.** Keep candidate-only compiler observations labeled as such until real execution passes. Retain old fixture/source/PDB/hive/cache fingerprints and all failed roots.

### Task 4: Reconstruct Compound Execution Across Cold And Warm Cache

**Files:** New matrix module; reuse the existing hybrid cache owner and runtime observer conventions.

**Interfaces:** `run_exception_matrix_cache_pair`; strict cache fields in the same public predicate; `ExceptionMatrixCacheContractTests` and `ExceptionMatrixCacheTests.test_all_identity_pairs`.

- [x] **Step 1: Add focused pair/result controls before caching.** Require fresh child UUIDs and actual exits, cold misses/saves for the exact expected DLL set, warm hits and zero saves, unchanged cache bytes/mtime, actual current image/IAT/exception registrations and freshly successful initializers. Negative controls relabel uncached records, change a current pointer/view/key, mutate a cache timestamp or skip overlay reset.

```python
def test_a_warm_record_cannot_hide_a_cache_rewrite(self):
    cold, warm, build = self.cache_control()
    assert_exception_matrix_result(self, warm, build)
    filename = next(iter(warm['cache_after']))
    warm['cache_after'][filename]['mtime_ns'] += 1
    with self.assertRaises(AssertionError):
        assert_exception_matrix_result(self, warm, build)
```

`cache_control` returns an explicitly synthetic valid cached observation over a real private staged build, reusing literal case records and independently measured cache facts. It is not guest acceptance.
- [x] **Step 2: Run contract RED; implement stage-once pair and delegating cache observation.** Use real `QlPeCache.restore_hybrid`/`save_hybrid`, existing runtime cache observers where suitable, no serialized live context or second cache format. Public warm-on-fresh-root rejection stays strict; the internal staged child is the only warm path.
- [x] **Step 3: Validate parent and child evidence independently.** Parent fingerprints exact staged immutable files and caches around each child; reset only that sample's registry overlay. Warm reconstructs selected/rebased views, helper slots, primary/supplementary RFE, exports/IAT and per-process exception state, and reruns required CRT/DLL startup. Use deliberately different command-line/private layout inputs in the reconstruction regression and check changed pointers only where the test arranged that change.
- [x] **Step 4: Run a real pilot pair, then12 pairs per backend with fresh roots.** Every cold/warm child meets the same184-event, native, register, audit and exit predicates under unchanged bounds. These48 diagnostic cached executions remain separate from the final72.
- [x] **Step 5: Run enclosing cache/oracle/lifecycle and affected existing cache tests, review and commit.** Preserve native `.cache2` and hybrid cache identities unless a separately reviewed change is genuinely needed; no silent format migration.

### Task 5: Freeze And Validate The Official72 Plus Compatibility

**Files:** New matrix module and a main-guarded private controller/record verifier in this plan's own SDD workspace. Existing task definitions unchanged.

**Interfaces:** Exclusive `write_exception_matrix_result`; `ExceptionMatrixAcceptanceTests.test_official_backend_matrix` produces exactly36 records for the currently loaded backend. `load_exception_matrix_results` aggregates independently validated receipts after both backends finish. `ExceptionMatrixResultTests` rejects missing/duplicate/foreign/stale rows.

- [x] **Step 1: Add writer/aggregation rejection tests and define exact result keys before the official run.** Records are under RESULTS_ROOT/backend/linkage/optimization/topology/cache_mode.json. A writer collision fails without overwrite. Each parent receipt binds source revision/fingerprints, actual child/outer exit, record SHA/size/mtime, UUID and public-predicate result.

```python
expected = {(backend, identity, mode)
            for backend in ('Release', 'Debug')
            for identity in MATRIX_IDS for mode in CACHE_MODES}
self.assertEqual(set(load_exception_matrix_results(results_root)), expected)
self.assertEqual(len(expected), 72)
```

- [x] **Step 2: Run focused writer/reader RED, then implement strict records and verifier.** Reject missing backend half, duplicate key/UUID, stale source or build, nonzero/missing actual exit, extra row, skipped identity, prepilot namespaces and mixed revisions. Each backend's fresh verification interpreter re-runs public predicates on its own36 records using its actual DLL identity. Final aggregation verifies those receipts/hashes; it does not pretend one interpreter loaded both DLLs.
- [ ] **Step 3: Freeze source/build/input/evidence hashes and run exactly the official method once per backend in separate processes.** Use a fresh official results root and unique private per-backend run roots. The method does one uncached child and one stage-once cold/warm pair for each identity. Abort on a failed row; no failed/diagnostic run is relabeled or patched into acceptance.
- [ ] **Step 4: Independently read all72 records and run cleanup/rethrow-identity/SIMD corruption controls against real-record copies.** Also retain actual owner regressions for wrong-ISA/out-of-range context, unsupported groups, stale metadata and transactional failure from the existing hybrid suite. Record-level mutations are not additional guest runs.
- [ ] **Step 5: Run the following retained compatibility selections sequentially on both backends without task prerequisites.** The runbook merges the real task environments and clears stale result-output variables, then sets fresh evidence roots for each published cache/CLI matrix. Require exact expected row sets through their current public predicates, not merely method totals.

| Gate | Exact Selection |
| --- | --- |
| Stage1/2 | `test_windows_arm64ec test_windows_arm64ec_integration test_windows_arm64ec_runtime` |
| Native C MT | `test_pe.QLWinSingleTestHelperTests test_windows_arm64 test_pe.PETest.test_pe_win_arm64_hello_static test_pe.PETest.test_pe_win_arm64_hello_static_cached` |
| Native C MD | `test_windows_arm64_dynamic_crt` |
| Native C++ | `test_windows_arm64_cpp test_windows_arm64_cpp_exceptions` |
| CPU/Linux | `test_cpu_models test_elf.ELFTest.test_elf_linux_arm64 test_elf.ELFTest.test_elf_linux_arm64_static` |
| Ordinary x64 | All `test_pe.PETest` methods starting `test_pe_win_x8664_`, plus `test_windows_cpp_x8664.CppTests_x8664`, `test_struct.StructTestWindows`, `test_pe_sys.PETest.test_pe_win_x8664_driver`, `test_peshellcode.PEShellcodeTest.test_windowssc_x64`, `test_peshellcode.PEShellcodeTest.test_read_ptr64` |
| Unicorn binding | Existing `memmap` and `hook_raises_exception` regression modules from Unicorn/tests/regress, using their own runner/main conventions |
| Native engine | Task `Test/Unicorn/<Backend>` command/args only: CTest build directory/config, output-on-failure, parallel4, timeout120 |

The x64 selection is the retained28-method surface; only its two existing wchar skips remain allowed. Do not run unrelated x86/malware/system suites by expanding PETest indiscriminately. Preserve startup-bailout qualifications. Run the existing exception characterization/lifetime contract classes as well; if shared harness/runtime changed, rerun the unchanged real lifetime pair in new roots with its own BUILD/RUN variables.
- [ ] **Step 6: Review task correctness and bind tested source fingerprints to the commit.** Final72, Stage1/2, native and engine evidence must all be attributable to the tested revision or a documented unchanged-source subset. No count-only, discovery-only or cached historical pass substitutes.

### Task 6: Final Review, Integration And Measured Completion

**Files:** Reviewed Qiling changes, parent gitlink, this plan, [support matrix](../../windows-x64-arm64-support-matrix.md) and README's existing support section. No old evidence rewrites or new unrelated refactor.

**Interfaces:** Final evidence manifest binds all72 keys, compatibility receipts, exact repository heads and exclusions. Public fixture/test APIs remain those declared above.

- [ ] **Step 1: Prepare one full baseline-to-final review package and evidence report.** Include the new fixture/builder/test module and only actual runtime changes, with failure history and any parked task findings. Independently review specification, quality and evidence; do not reopen completed unrelated plans.
- [ ] **Step 2: Handle findings through one scoped authored correction wave and re-review.** Run the changed owner checks immediately, then any affected official rows/compatibility gates on a fresh bound revision. If a fix invalidates the common72 source freeze, generate a new official72 set, never mix revisions by assertion.
- [ ] **Step 3: Integrate reviewed Qiling/parent sources in their proper repositories.** Use explicit staged paths, verify unchanged tested fingerprints before/after, then update only the reviewed parent gitlink. No push/merge/worktree cleanup.
- [ ] **Step 4: Write and review separate completion documentation.** State the exact12 identities/10 cases/3cache modes/2backends and72 real executions, native ownership/context/cache/audit evidence, retained compatibility results and exclusions. Keep old lifetime results distinct. General threading/GUI/drivers/managed/arbitrary-app/unhandled-SEH parity is not claimed.
- [ ] **Step 5: Commit documentation separately and close this plan's ledger only after all required evidence/reviews exist.** Preserve all originals and private provenance. An unresolved required MT/ownership/runtime failure is an explicit completion blocker, not a reduced feature claim.