# Windows ARM64EC Exception Lifetime Slice Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development. Source/test authors are FILE-READ-ONLY Explore / GPT-5.4; the controller applies patches, runs checks and makes reviewed commits. Steps use checkbox (`- [ ]`) syntax.

**Goal:** Prove the first uncached `/MD`, `/Od`, `x64-exe-ec-dll` exception slice with a nontrivial payload, distinct source/exception identities, native copy/destruction owners and ordered RAII cleanup.

**Architecture:** Preserve the completed POD fixture and runtime checkpoint. Add a separate compiler-built lifetime fixture and extend the existing exception test module with independently validated build facts, a literal runtime oracle and an audited child runner. Fix runtime code only when the first actual execution exposes a reduced, tested defect.

**Tech Stack:** MSVC 14.44.35207, Windows SDK 10.0.26100.0, PowerShell 7, Python 3.13/unittest, pefile, local Qiling/Unicorn and existing Windows staging/audit helpers.

## Baseline And Boundary

Approved contract: [mixed exceptions](../specs/2026-09-20-windows-arm64ec-mixed-exceptions-design.md).
Completed prerequisite: [POD feasibility](2026-09-21-windows-arm64ec-exception-feasibility.md).
Parent `41992656191180b886902a69dc6c8b391c6350f0`, Qiling
`88f1dc70034c16a90987c4528c99f29719c909e9`, Unicorn
`8e9c1125296fa0631e48cbcc76be1a8b5f9fa745` are the starting revisions.

This plan covers one lifetime scenario on two backends. It is not a completed
compound identity or any replacement for the final 12 identities x 3 cache modes
x 2 backends = 72 exception executions. Reverse direction, nested callbacks,
rethrow identity, constructor failure, other topologies, `/O2`, `/MT` and caches
remain mandatory follow-on work.

## Global Constraints

- Existing approved master checkouts and reviewed per-task commits; no new
  branch/worktree/push/merge or routine execution-choice question.
- Source/test authors return patches only. They must not execute commands,
  tests or tasks, write files, mutate git or commit.
- Preserve Cortex-A72, public timeout `300000000us`, instruction count
  `10000000`, initializer limit `30000000us` and child wall bound `600s`.
- Full Python CRT audit starts before Qiling construction and remains active
  through teardown. Required initializers must succeed and normal termination
  must be observed at a qualified `ExitProcess` or `RtlExitUserProcess` target.
- Real guest throw, dispatch, handler, unwind, copy and destructor code remain
  authoritative. No CALL overrides, Python CRT/catch/destructor replay,
  host-native guest execution or second mixed-stack ledger.
- Preserve original source fixtures, builds, DLLs, hives, manifests, caches and
  provenance with path-set, SHA256, size and exact-mtime fences. No canonical
  rebuild/overwrite, vendor patch or additional acquisition.
- New builds use only `build/windows-arm64ec-exception-lifetime/<RunId>` with
  safe-leaf validation and rejection before writes on reuse. Private execution
  roots are separate from immutable builds and canonical runtime rootfs trees.
- Preserve validation-child-only `0xffff` affinity and actual restoration proof.
  Do not edit source or reports while a heavy guarded gate runs.
- Do not depend on a completed plan's private runner. Promote necessary verified
  behavior into the existing public test owners with focused tests.

## Files And Interfaces

Create exactly three guest files beside the existing ARM64EC fixture sources:
`exception_lifetime.h`, `exception_lifetime_ec.cpp`, `exception_lifetime_x64.cpp`.
Do not modify the original `exception_probe` sources or their build outputs.

Create `.vscode/build-windows-arm64ec-exception-lifetime.ps1`, a compile-only
wrapper reusing captured functions from [.vscode/build-windows-arm64.ps1](../../../.vscode/build-windows-arm64.ps1).
It accepts `RunId`, optional `VisualStudioRoot`, and `WindowsSdkVersion` only.
Host backend selection is not a compiler option. It stages no rootfs and runs
no guest code.

Extend [test_windows_arm64ec_exceptions.py](../../../Qiling/tests/test_windows_arm64ec_exceptions.py)
with these three public interfaces, all owned by that module:

- `read_exception_lifetime_build(run_directory: Path) -> dict`: independent
  source/tool/artifact hashes, command graph, selected images, imports, log
  layout, EH metadata and module-local function owners. No runtime success flag.
- `assert_exception_lifetime_result(testcase, result: dict, build: dict) -> None`:
  literal expected events and identity/cleanup/native/audit/exit assertions.
- `run_exception_lifetime_case(build: dict, private_run_root: Path) -> dict`:
  stage once, run one `QLWinSingleTest` child and return JSON-compatible facts
  only. Reject an existing private root before writes; cache is always disabled.

The build-reader result has `identity`, `run_directory`, `sample`, `peer`,
`modules`, `log` and `ownership` fields. Identity is `MD/Od/x64-exe-ec-dll`;
sample/peer are validated absolute paths inside the immutable run directory.
Each required function role records module, symbol, object/archive owner,
begin/end RVA and selected ISA. `log` records the data symbol RVA, raw initial
header bytes, size and offsets. Ownership records link-map and actual EH
references to the payload copy and destructor bodies, not just symbol presence.

The runtime result has `backend`, `native_dll`, `process_id`, `process_uuid`,
`cpu_model`, `process_arch`, `profile`, `limits`, `records`, `record_writes`,
`native_hits`, `returns`, `initializers`, `termination`, `python_crt_calls`,
`pending_work`, `input_fences`, `affinity`, `failure_count` and `libcache`.
Addresses are integers, bytes have explicit hexadecimal encodings, and paths
are strings. Never serialize Qiling, Unicorn, callbacks or engine contexts.

## Guest And Oracle Contract

Use magic `0x514c454c`, version `1`, case ID `1`, capacity `32`, and cookie
`0x6f2d4d6c5a1b3c7e`. The log is driver-owned C-linkage storage. The EC DLL
exports only `ql_exception_lifetime_throw_from_ec(log, case_id, cookie)`;
the header uses one-way dllimport/dllexport for this C function, not the class.

```cpp
struct QlLifetimeRecord {
    std::uint32_t event_id;
    std::uint32_t case_id;
    std::uint64_t object;
    std::uint64_t source;
    std::uint64_t cookie;
};

struct QlLifetimeLog {
    std::uint32_t magic;
    std::uint32_t version;
    std::uint32_t record_size;
    std::uint32_t capacity;
    std::uint32_t count;
    std::uint32_t failures;
    QlLifetimeRecord records[32];
};

static_assert(sizeof(QlLifetimeRecord) == 32);
static_assert(offsetof(QlLifetimeLog, records) == 24);
static_assert(sizeof(QlLifetimeLog) == 1048);
static_assert(sizeof(std::uintptr_t) == 8);
```

The header includes cstddef/cstdint and defines a header-local noinline
`ql_lifetime_record` writer. Keep a volatile reference to each record, write
all five fields, then publish `count = index + 1`. Never cast away volatile or
increment count before the record is complete. Capacity must equal 32 and the
index must be below 32; overflow increments failures without writing out of bounds.

Define `lifetime::Payload` in the header with `log`, `case_id`, `cookie` and
`origin` fields, an ordinary constructor, a nontrivial copy constructor and a
noexcept destructor. Member definitions are inline/noinline so runtime metadata
can refer to a real module-local body without exported C++ method imports.
The ordinary constructor sets origin to its own address. The copy retains
origin and logs its own address plus the copy source. Destruction logs source
event 108 when `this == origin`, otherwise exception event 113.

Define `lifetime::Guard(log, case_id, cookie, construct_id, destroy_id)` with
deleted copy operations and a noexcept destructor. Both guard events include
its actual address; their source field is zero. Case boundary events have zero
object/source fields. All records carry the same nonzero cookie and case ID.

The driver initializes `ql_exception_lifetime_log` in its data image, records
100, enters try, constructs its guard and calls the EC export. The EC export
constructs Payload source, then its guard, and calls noinline
`throw_from_reference(const lifetime::Payload&)`. That function logs 104 and
executes `throw payload`. A reference parameter is not a local throw object
eligible for the automatic-local copy-elision rule.

| Event | Meaning | Required Writer |
| --- | --- | --- |
| 100 | Case begins | sample.exe / x64 |
| 101 | x64 try-scope guard constructed | sample.exe / x64 |
| 102 | Source payload constructed | ecpeer.dll / arm64ec |
| 103 | EC guard constructed | ecpeer.dll / arm64ec |
| 104 | Throw from source reference | ecpeer.dll / arm64ec |
| 105 | Exception object copy constructed | ecpeer.dll / arm64ec |
| 107 | EC guard destroyed | ecpeer.dll / arm64ec |
| 108 | Source payload destroyed | ecpeer.dll / arm64ec |
| 111 | x64 try-scope guard destroyed | sample.exe / x64 |
| 112 | Typed catch by reference | sample.exe / x64 |
| 113 | Runtime-owned exception object destroyed | ecpeer.dll / arm64ec |
| 114 | Case completes after catch ends | sample.exe / x64 |

The x64 guard must be inside try, not outside it. Catch compares payload.log,
case ID, cookie and origin against the expected values; it never dereferences
the dead source. Event 114 must be after the catch block. Failure events are
190 (wrong catch), 191 (unexpected return), 192 (wrong payload/identity),
193 (overflow when reportable). Every failure increments failures and causes
nonzero main return. Overflow need not append a record to an already-full log.

The host oracle independently requires exactly the table's 12 events. Source
constructor/throw/source destructor addresses agree. Copy destination, catch
address and exception destructor address agree and differ from the source.
Guard constructor/destructor addresses agree independently for each ISA.
The compile and first-run gates must establish the intended copy/destruction
owners. Do not assume exception storage is heap allocated. An unexpected legal
compiler copy requires characterization and an explicit justified contract
correction, not learning expectations from the observed run.

### Task 1: Build And Characterize The Lifetime Fixture

**Files:** The three new guest sources, new parent builder, and existing
exception test module. Runtime implementation files are unchanged.

**Interfaces:** Produces `read_exception_lifetime_build` and immutable
`build.json`. Private test helper `_build_lifetime_fixture(run_id: str) -> Path`
invokes the real wrapper with the workspace virtual environment and captured
PowerShell output, then returns its exclusive build directory.

- [x] **Step 1: Add failing build/reader tests in `Arm64ECExceptionLifetimeBuildTests`.**
  The helper obtains WORKSPACE from `ARM64EMU_WORKSPACE`, invokes `pwsh -NoProfile
  -NonInteractive -File <wrapper> -RunId <fresh UUID leaf>`, checks its actual
  exit and retains output. One class-owned fresh build serves reader tests.
  Tests cover real log header/layout, declared roles and EH owners, unsafe/reused
  output rejection before writes, and private mutations of source/artifact hash,
  ABI, imports, role owner and log bytes. Existing inputs are fenced throughout.

```python
def test_build_log_matches_the_compiled_layout(self):
    build = read_exception_lifetime_build(self.build_root)
    self.assertEqual(build['identity'], 'MD/Od/x64-exe-ec-dll')
    self.assertEqual(build['log']['size'], 1048)
    self.assertEqual(build['log']['records_offset'], 24)
    self.assertEqual(bytes.fromhex(build['log']['initial_header']),
                     struct.pack('<6I', 0x514c454c, 1, 32, 32, 0, 0))
```

- [x] **Step 2: Run the exact class before implementation.** From Qiling/tests,
  select `test_windows_arm64ec_exceptions.Arm64ECExceptionLifetimeBuildTests`
  using the existing runtime task environment. Verify a missing wrapper/reader
  failure, not a fixture-path or SDK installation failure.
- [x] **Step 3: Implement the fixture and captured wrapper.** Reuse the validated
  shared-builder tool/SDK discovery, bounded `Invoke-Arm64ECCapturedTool`, map,
  header/import and library-provenance helpers through AST extraction. Compile
  EC with `/arm64EC /MD /Od /Ob0 /EHsc /GR /GL- /Zi` and x64 without `/arm64EC`.
  Use normal CRT entry points, `/INCREMENTAL:NO /DEBUG:FULL /OPT:NOICF /VERBOSE:LIB`.
  Link ecpeer first, generate its x64 C import library via `/MACHINE:X64 /DEF`,
  then link sample.exe. Never use `/ENTRY`, `/NODEFAULTLIB` or `/GS-` shortcuts.
- [x] **Step 4: Validate independent build facts.** `build.json` records schema1,
  sample_set `arm64ec-exception-lifetime`, identity, mode `compile-only`, versions,
  sources/tools/libraries/supportAbi/modules/artifacts/toolInvocations. Include
  captured imports, exports, load configuration, map and unwind output. The reader
  checks actual bytes/selected views, complete operation graph, provenance,
  compiled log symbol/layout, entry/catch/throw/copy/destructor roles and actual
  ThrowInfo/catchable-type references. Reuse existing low-level readers; do not
  weaken the strict old POD schema or pretend symbol presence proves EH ownership.
- [x] **Step 5: Rerun the new class, then existing characterization classes.**
  Use real captured compiler/linker facts to disconfirm layout or ownership
  assumptions before any guest run. Preserve a fresh immutable build for Task 2.
  Review the task, then commit Qiling guest/tests and parent builder separately.

### Task 2: Add The Literal Oracle And Audited Runtime Harness

**Files:** Existing exception test module; existing C++ test module only for
the additive verified EC dispatcher symbol and its validation tests.

**Interfaces:** Consumes Task 1 build facts. Produces
`assert_exception_lifetime_result` and `run_exception_lifetime_case` plus
`Arm64ECExceptionLifetimeOracleTests` and `Arm64ECExceptionLifetimeHarnessTests`.

- [x] **Step 1: Write oracle rejection tests before its implementation.** Start
  from an explicitly synthetic valid result with independently literal events.
  Mutate one field at a time: dropped/reordered cleanup, source==exception,
  changed copy/catch/destructor identity, wrong cookie, overflow/failure marker,
  wrong writer module/ISA, missing native copy/destructor evidence, missing or
  duplicate qualified exit, failed initializer, nonempty audit or pending work.
  Record actual RED outcomes; do not count synthetic results as guest executions.
- [x] **Step 2: Implement the literal oracle and primitive result schema.**
  Compare against the fixed event table, not an expected list read from build.json.
  Require body instructions for throw/dispatch/handler/unwind and payload copy/
  destructor, owner-qualified guest writes for each record field, count publication
  after complete records, correct main/catch returns and normal qualified exit0.
  Preserve full SIMD/nonvolatile checks at the established mixed call boundary.
- [x] **Step 3: Add verified EC dispatcher lookup.** Add
  `'#RtlDispatchException': (0x1d0658, 0x4a8)` to the existing raw-ntdll identity
  record in `VERIFIED_PRIVATE_SYMBOLS`, grounded in the retained DIA archive.
  Preserve the old native ARM64 pin. Test current hash/RSDS identity and selected
  EC ownership; wrong-view and private mutated-image controls must reject.
- [x] **Step 4: Implement private staging and one audited child.** Reuse
  `test_pe._stage_windows_arm64_cache_rootfs` for the five base runtime DLLs,
  add the newly built peer and pinned installed vcruntime140_1.dll privately,
  and verify the actual seven-module closure with the existing collector.
  Write a private runtime manifest with actual source/selected hashes and views.
  The explicit profile declares ucrtbase, vcruntime140 and vcruntime140_1,
  runtime and cpp_exceptions true, initializer timeout30000000.

The following is the required child lifecycle, not the complete acceptance
collector. Add role/write/return/initializer/exit observation before loading and
collect primitive observations before close; attach the complete audit only
after `_run_with_hybrid_audit` returns. Its actual body contract is `(result, owned)`.

```python
def _execute_lifetime_guest(sample, rootfs, profile):
    from qiling import Qiling
    from qiling.arch.models import ARM64_CPU_MODEL
    from qiling.const import QL_VERBOSE
    import test_windows_arm64_cpp as cpp_tests
    import test_windows_arm64ec_integration as foundation_tests

    audit_calls = []
    audit_cache = {}

    def audit(frame, event, argument):
        if event == 'call' and cpp_tests.is_cpp_runtime_python_code(frame.f_code, audit_cache):
            audit_calls.append(frame.f_code.co_name)

    def body(register_resource):
        ql = register_resource(Qiling(
            [str(sample)], str(rootfs), windows_arm64ec=True,
            cputype=ARM64_CPU_MODEL.ARM64_A72, profile=profile,
            libcache=False, verbose=QL_VERBOSE.OFF))
        ql.run(timeout=300000000, count=10000000)
        return {'exit_code': int(ql.os.exit_code)}, ql

    detail = foundation_tests._run_with_hybrid_audit(audit, body)
    detail['python_crt_calls'] = list(audit_calls)
    return detail
```

- [x] **Step 5: Test lifecycle, ownership and failure evidence.** The parent calls
  `QLWinSingleTest(lambda: _execute_lifetime_guest(sample, rootfs, profile)).run(timeout=600)`.
  Register partially constructed resources before loader work through the existing
  loader-observation boundary, retain failures before teardown, and keep the audit
  collecting rather than raising inside the profiler. Test a teardown-only audit
  hit, wrong backend/CPU, child failure, missing exit and mutated private stage.
  Write JSON exclusively with mode `x`; no default-zero exit or success fallback.
- [x] **Step 6: Run oracle/harness tests and touched symbol compatibility tests.**
  Review the task and commit only tested Qiling files. Do not enable broad
  workflows, cached execution or other topology/linkage combinations here.

### Task 3: Execute And Verify The First Lifetime Slice

**Files:** Existing exception test module; only a proven runtime owner if a
real failure requires a reduced regression and implementation change.

**Interfaces:** New `QL_WINDOWS_ARM64EC_EXCEPTION_LIFETIME_BUILD` identifies the
immutable Task 1 build directory. `Arm64ECExceptionLifetimeAcceptanceTests`
contains one backend-independent `test_md_od_ec_throw_lifetime_uncached` method.

```python
def test_md_od_ec_throw_lifetime_uncached(self):
    build = read_exception_lifetime_build(
        Path(os.environ['QL_WINDOWS_ARM64EC_EXCEPTION_LIFETIME_BUILD']))
    with tempfile.TemporaryDirectory(prefix='ql-ec-lifetime-') as temporary:
        result = run_exception_lifetime_case(build, Path(temporary) / 'trial')
        assert_exception_lifetime_result(self, result, build)
```

- [x] **Step 1: Run the actual Release slice.** Use the existing runtime task
  environment, local bindings and `LIBUNICORN_PATH=build/Release`; from Qiling/tests:

```powershell
& ../../.venv/Scripts/python.exe -m unittest -v `
  test_windows_arm64ec_exceptions.Arm64ECExceptionLifetimeAcceptanceTests.test_md_od_ec_throw_lifetime_uncached
```

- [x] **Step 2: Classify any failure and fix only the first observed owner.**
  Keep original failure records. Add a reduced regression, observe RED, implement
  the smallest owner-local change, and immediately rerun that regression and
  the same real Release selector. Do not alter the fixture's expected outcome,
  API audit, processor or bounds to manufacture success.
- [x] **Step 3: Run the identical method on Debug after Release passes.**
  Set `LIBUNICORN_PATH=build/Debug` in the new validation process. Do not loop
  backend strings inside an already loaded process or create backend-named tests.
  Verify actual DLL paths, independent process UUIDs and restored affinity.
- [x] **Step 4: Complete covering checks and review.** Run the new build/oracle/
  harness classes, existing characterization, affected hybrid/native symbol and
  state tests on both backends, scaled to actual runtime changes. Read back
  the two accepted records, every native/lifetime predicate and all original
  input fences. Run owned-private negative controls that skip cleanup, corrupt
  identity or SIMD high halves; they must fail the same acceptance predicate.
- [x] **Step 5: Integrate reviewed changes and document measured scope.**
  Commit Qiling guest/tests/runtime paths only in Qiling; commit parent builder
  separately and update the reviewed Qiling gitlink afterward. Completion docs
  are a separate parent commit. Keep evidence and original failures; no cleanup
  of another plan's directory or provenance archive.

## Carryforward

Successful completion proves only this nontrivial first slice, including native
source/copy/destructor ownership and RAII order. Automatically continue to reverse
direction, nested/rethrow and constructor-failure scenarios, the remaining
topologies/linkages/optimization modes, then all uncached/cold/warm identities
and final retained compatibility gates. Do not declare full parity before all
72 compound executions and their required negative controls pass.

## Completion

Completed on 2026-09-22 for the stated first lifetime slice. The parent builder
is committed in `c7272fc`, the guest fixture/build reader in Qiling `789ac007`,
and the reviewed runtime evidence harness in Qiling `63901171`. Parent integration
`6edb709` records the reviewed Qiling pointer. Unicorn remains at `8e9c1125`;
no runtime implementation change was needed for this slice.

The actual uncached `/MD /Od` x64 EXE to ARM64EC DLL case passed on both host
backends. It proves distinct source/exception objects, native exception copying,
EC and x64 guard cleanup before typed catch, and runtime-owned exception
destruction after the catch. All 12 literal events, 72 field/count writes,
14 guest body roles and five native exception roles were validated against
compiled/selected image bytes and independently verified ownership.

Both runs preserved the seeded nonvolatile GPRs and full 128-bit SIMD values at
the exact main return, then reached a qualified normal exit with status zero.
Required native initializers succeeded. The complete Python CRT audit remained
empty, with positive constructor/instance-bound close call/return witnesses.
A72, the original execution limits and restored child-only affinity were retained.

| Verification | Release | Debug |
| --- | --- | --- |
| Real lifetime acceptance | 1 method, 99.102s, exit 0 | 1 method, 102.952s, exit 0 |
| Final enclosing contracts | 126 methods, no skips/failures/errors | 126 methods, no skips/failures/errors |
| Independent saved-result readback | Passed | Passed |
| Record-level cleanup/identity/SIMD corruption | 3 rejected | 3 rejected |

The 126-method counts are not guest-execution counts. The three negative
controls mutate owned in-memory copies of real records, not native binaries.
This pair is not a completed compound identity and counts as none of the final
72 exception executions.

The authoritative fresh build is under
`build/windows-arm64ec-exception-lifetime/recovered-lifetime-293e2a1fe1c548c8a08264066cbca6ab`.
Accepted run roots use
`build/windows-arm64ec-exception-lifetime-runs/review-fix1-b98134f908614266a6c48d6c692b6c3d-Release`
and the corresponding `-Debug` directory. Each retains its original handshake,
result and accepted-result JSON. Original failures, earlier accepted records and
the older immutable build remain unchanged. Final gates protected 4,154 source,
input and evidence files with exact path/SHA256/size/mtime checks, unchanged
through the source and parent integration commits.

Two harness-only defects were resolved from actual failures: compiled volatile
stores use `STLR`, and handoff balance must be checked at main return rather than
after the nonreturning CRT shutdown call. Task and scoped repair reviews passed;
the single final plan review reported no specification, quality or evidence
findings. No canonical fixture, vendor binary or historical record was rewritten.

Public owners are the [build reader](../../../Qiling/tests/test_windows_arm64ec_exceptions.py#L3776),
[result predicate](../../../Qiling/tests/test_windows_arm64ec_exceptions.py#L7266),
[audited runner](../../../Qiling/tests/test_windows_arm64ec_exceptions.py#L8581)
and [acceptance class](../../../Qiling/tests/test_windows_arm64ec_exceptions.py#L8804).
Use the existing runtime task environment for the chosen backend, then set both
`QL_WINDOWS_ARM64EC_EXCEPTION_LIFETIME_BUILD` to the immutable build directory and
`QL_WINDOWS_ARM64EC_EXCEPTION_LIFETIME_RUN_ROOT` to a fresh, nonexistent private
directory before running the Task 3 selector. The runner refuses reused roots;
never point it at canonical fixtures or an immutable build.

Full parity remains incomplete. Reverse direction, nested callbacks, rethrow
identity, incomplete-constructor cleanup, `/MT`, `/O2`, the remaining topologies
and uncached/cold/warm compound coverage are the next mandatory work, followed
by the complete 12 identities x 3 cache modes x 2 backends acceptance matrix.