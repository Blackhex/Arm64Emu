# Test-Writing Practices for Qiling and Unicorn

Use this guide when adding a feature, fixing a regression, or changing a test
in this workspace. It complements the [testing inventory](testing-overview.md):
the inventory describes what exists; this guide describes how to add useful,
maintainable evidence. Recommendations are grounded in the inspected test
harnesses, not a claim that every legacy test already meets this standard.

The inventory contains a historical source snapshot; use the current code and
task definitions for selection. Test counts and recorded pass results do not
belong in assertions that require an unchanged repository-wide count.

Qiling's supported scope is Windows PE and Windows shellcode on x86, x64 and
ARM64, with a bounded explicit ARM64EC hybrid PE path. Windows ARM32 is not
supported. Real ARM64X evidence uses an ARM64-header hybrid image; it does not
prove execution of marker-machine ARM64EC or ARM64X images.

## 1. Choose the Owner and Test Location

A test belongs to the package whose test suite contains it. Using Unicorn
inside a Qiling test does not make it a Unicorn test. Choose the smallest
layer that can reproduce the behavior without unrelated dependencies.

| Behavior being changed | Owner and preferred location | What the test should establish |
| --- | --- | --- |
| Instructions, architectural registers, CPU execution limits | **Unicorn**, existing architecture C suite; [ARM64 example](../Unicorn/tests/unit/test_arm64.c#L19) | Exact architectural results or engine errors without a guest OS |
| Shared memory, snapshots, hooks, engine controls | **Unicorn**, appropriate shared C suite; [memory snapshot example](../Unicorn/tests/unit/test_mem.c#L376) | Public engine API semantics, including observable state after the operation |
| Python callback exceptions, buffer conversion, binding lifetime | **Unicorn**, binding or regression suite; [callback exception regression](../Unicorn/tests/regress/hook_raises_exception.py#L22) | The language boundary behaves correctly, not only the underlying C API |
| Windows PE loading, imports, ABI, emulated OS state | **Qiling**, existing loader/platform test class; [loader relocation example](../Qiling/tests/test_windows_arm64.py#L856) | Correct guest environment, memory layout, calls and failure behavior |
| Fixture collection, build commands, task selection, child-process handling | **Qiling** for the existing Windows harness tests; [process helper example](../Qiling/tests/test_pe.py#L555) | Infrastructure cannot stage the wrong inputs or misreport failed execution as success |
| Real guest startup, runtime libraries, exceptions and normal exit | **Qiling**, relevant acceptance class; [C++ exception example](../Qiling/tests/test_windows_arm64_cpp_exceptions.py#L820) | The selected application works through the real loader, engine and runtime |

Extend a nearby test file/class before creating another one. Add a new module
only when it represents a distinct responsibility or fixture boundary. Do not
put a loader regression in a CPU test merely because its first symptom is a
CPU fault. If an issue crosses packages, pair a reduced engine/binding test
with a Qiling integration test only when they establish different contracts.

## 2. Use a Test-First, Behavior-Based Workflow

1. State the contract: input, operation, expected observable result, and the
   production mistake that would make the test fail.
2. Reduce the reproduction to the necessary instructions, metadata, API calls
   or guest fixture. Keep the architecture, model and configuration explicit.
3. Add the test beside related cases and ensure the runner selects it.
4. Run it before the implementation change. Confirm that failure demonstrates
   the intended defect, not an unrelated import error, absent DLL, malformed
   test fixture or timeout. For a hang regression, bounded failure is intentional.
5. Make the smallest production change and rerun the same test. Do not weaken
   the assertion, switch CPU models or add a skip to manufacture a pass.
6. Run the enclosing class/suite, then the affected integration and compatibility
   selections. Broaden verification according to the change's impact.
7. Record the commands, actual selected cases, backend and outcomes. Distinguish
   what ran from what was only inspected or discovered.

When adding coverage for behavior that is already correct, check sensitivity
with a controlled mutation or isolated pre-fix version where practical. Do not
revert unrelated work to obtain a failing baseline, and do not claim a red run
that was never observed.

### Assertions and Oracles

- Name tests after the observable behavior, including the important condition:
  `test_rejects_wrong_machine` is more useful than `test_loader_2`.
- Use concrete values, bytes, ordered events, exception types and error codes.
  A process returning, printing a banner or not crashing is insufficient unless
  that is the specific contract under test.
- Establish expected results independently of the function being tested. A
  structure-layout test should use the ABI/SDK contract; a decoder test should
  not obtain its expected fields by calling the same decoder twice.
- Assert relevant preserved state as well as the changed state. Rejection and
  failed-load tests should check that partial registrations, pointers or files
  did not survive when rollback is part of the contract.
- Give one test one coherent behavior. Several assertions are appropriate when
  the contract includes registers, memory and PC, or output and termination.
- For a meaningful boundary, include valid and invalid inputs or enabled and
  disabled policy states. Use distinguishable register/byte patterns so a
  no-op, zero fill or partial-width copy cannot accidentally satisfy the test.

The [Unicorn callback regression](../Unicorn/tests/regress/hook_raises_exception.py#L24)
is a compact example: it expects `ValueError` and exactly two hook calls. A
test that merely caught and printed the exception would miss the callback-order
contract. Qiling's [process-helper tests](../Qiling/tests/test_pe.py#L555) likewise
check the error and the required terminate/join behavior.

### Fixtures, Mocks and Determinism

Use fixed inputs and explicitly initialized state. Avoid reliance on test
ordering, a previous run's cache, host paths, wall-clock delays or an
uncontrolled network service. Prefer bounded completion or a synchronization
event over sleeps; include useful configuration details in failure messages.

Use mocks to control a dependency or inject a specific failure, not to replace
the behavior the test claims to prove. Qiling's fake-process tests legitimately
test timeout policy without launching a hung process. Native CRT acceptance
cannot replace a CRT function with Python and still claim native execution.
Synthetic runtime-oracle and fake-child orchestration controls use the explicit
`synthetic_runtime_builds` fixture for private build metadata, not installed
compiler/archive receipts. Their real-file staging and immutability checks remain
active. Never apply this fixture to guest acceptance or relax real provenance
validation when a host toolchain no longer matches an immutable build receipt.
The fixture must be declared on the concrete control class or method; inherited
test methods and indirect fixture requests are rejected as well as guest tests.
Scope patches with context managers and restore changed environment variables,
working directories and streams. Keep test-only helpers out of production APIs.

## 3. Writing Unicorn Tests

### Native C Engine Tests

Follow the local Acutest conventions rather than adding a new framework.
The [ARM64 until test](../Unicorn/tests/unit/test_arm64.c#L19) shows the complete
pattern: setup, initialized registers, bounded emulation, state assertions,
then engine closure.

1. Reuse the suite's setup helper when it matches the scenario. For example,
   `uc_common_setup` in the ARM64 file selects the CPU and maps/writes code;
   it is a file-local helper, not a public cross-suite utility.
2. Specify architecture, mode, CPU model, byte order and instruction bytes.
   Check the disassembly and semantics rather than inferring coverage from a
   function name. Use `sizeof(code) - 1` for instruction string literals so
   their terminating NUL is not treated as guest code.
3. Use `OK(expression)` for expected `UC_ERR_OK`, and
   `uc_assert_err(expected_error, expression)` for deliberate failure paths.
   Use `TEST_CHECK` for register/memory/PC results and `TEST_MSG` when extra
   diagnostics are needed. These helpers come from
   [unicorn_test.h](../Unicorn/tests/unit/unicorn_test.h#L1).
4. Remember that `OK` uses a nonfatal `TEST_CHECK`. Do not continue with an
   invalid engine/pointer after a failed prerequisite; arrange early exit and
   cleanup according to the surrounding harness pattern.
5. Bound execution with a suitable stop address or instruction count. Where
   stopping behavior matters, assert the resulting PC, not only a return code.
6. Check guest memory with the correct endianness and width. Use the existing
   `LEINT32`, `LEINT64`, `BEINT32` and `BEINT64` helpers where appropriate.
7. Close engines and free contexts/other owned resources. Leave each case
   independent of the next one.
8. Register the function in the file's `TEST_LIST`. A compiled but unregistered
   function is not a test case. The [ARM64 registration list](../Unicorn/tests/unit/test_arm64.c#L667)
   is the immediate model; only a genuinely new executable needs corresponding
   [CMake registration](../Unicorn/CMakeLists.txt#L1503).

For code-patching regressions, distinguish rewriting bytes from invalidating
their cached translations. The [count-limited patch test](../Unicorn/tests/unit/test_arm64.c#L89)
checks results before and after patching and explicitly removes the affected
translation. Do not flush unrelated caches in a test whose purpose is to check
automatic invalidation.

**CPU-model rule:** test the intended model, not whichever model passes. The
existing [test_arm64_v8_pac](../Unicorn/tests/unit/test_arm64.c#L120) actually
executes CASAL on MAX. Its name is not evidence of pointer-authentication
coverage, and a MAX pass does not establish A72 compatibility.

### Binding and Legacy Regression Tests

Use the existing framework for the binding being changed. For Python regressions,
follow `regress.RegressTest` and `regress.main()` where those are the local
conventions. Test exceptions, callback counts/arguments, converted values,
resource lifetime and post-error behavior through the binding's public API.

Do not copy the weaker print-and-catch style of demonstration scripts into a
new correctness test. Samples illustrate usage; a regression needs assertions
and a failing exit status. Binding tests do not automatically join the native
CTest selection. Legacy Python filenames are not uniformly `test_*.py`, so
prefer an explicit module selection for a focused reproduction.

### Fuzz Drivers and Engine Benchmarks

For **Unicorn fuzzing**, keep each input independent, validate input sizes
against mapped buffers, bound execution and release per-input engine state.
The [ARM64 driver](../Unicorn/tests/fuzz/fuzz_emu_arm64_arm.c#L12) opens a fresh
engine and caps execution at 4096 instructions. Distinguish an expected engine
error from a crash in the engine or harness: random bytes need not be valid
instructions. Minimize a useful finding into a deterministic regression with
an assertion whenever possible; a successful fuzz campaign is not ISA proof.

For **Unicorn benchmarks**, state the measured operation, timing boundary,
configuration and workload. Repeat measurements and report variation rather
than turning one elapsed-time sample into a correctness assertion. Keep
correctness checks outside the measured region unless their overhead is part
of the measurement. The [copy-on-write benchmark](../Unicorn/tests/benchmarks/cow/benchmark.c#L137)
uses randomized memory writes and platform-specific dependencies; it is not
part of the Windows CTest selection.

## 4. Writing Qiling Tests

### Focused Contracts and Synthetic Inputs

Use native pytest functions or plain classes and the existing helpers. For
loader/ABI policy, prefer a small synthetic image, metadata record or emulator
probe when it can reproduce the defect without a complete Windows installation.
Pair it with real-binary acceptance when startup or native runtime behavior is
the actual requirement.

Reuse appropriate helpers in the owning module instead of copying a second
PE builder, fixture collector or ABI setup. Negative tests should exercise the
real parser/selector and assert a specific exception or message. Failure
injection should happen at the dependency boundary; follow the
[failed-load cleanup test](../Qiling/tests/test_windows_arm64_cpp_exceptions.py#L709)
when checking that a failed operation leaves no temporary native admission.

Parameterize distinct cases with stable IDs so each has its own receipt. Give
different behaviors separate tests and avoid importing test classes into
another discovered module. Assign exactly one cost (`fast`, `host_tool`, or
`guest`) and domain marker; add host, Smoke, certification and fixture
requirements as needed. At most one tier marker applies: `smoke`,
`certification` or `explicit_only`. `explicit_only` excludes a node from
Smoke, Deep and Certification; it runs only when its exact node ID is
selected, for example by a dedicated task. Follow the nearest existing test and
[marker support](../Qiling/tests/support/markers.py). Legacy `unittest.TestCase`
collection is rejected.

### Real Guest and Windows Runtime Acceptance

For resource-heavy Windows guest execution, use the existing
[QLWinSingleTest](../Qiling/tests/support/windows_pe.py#L197) child-process wrapper and an
explicit timeout. It propagates child exceptions, rejects abnormal exit and
terminates timed-out direct children, but does not establish ownership of all
descendants. Lightweight pure contract tests do not need
one process per assertion. The wrapper starts a stdlib `multiprocessing` spawn
child, which unpickles its workload. Pass a module-level function and its
arguments, as in `QLWinSingleTest(run_case, sample, rootfs, libcache=True)`,
never a lambda or a nested function. The arguments and the result must be
picklable.
A fast `domain_core` test in
[test_pytest_support.py](../Qiling/tests/test_pytest_support.py) rejects lambdas
and nested functions in any argument.

Build success from independent observations:

| Required behavior | Suitable evidence |
| --- | --- |
| Correct program and environment | Expected build identity, CPU model, selected DLL closure and configuration |
| Correct application result | Exact output or explicitly permitted line-ending alternatives, return values and guest events |
| Genuine native behavior | Relevant native computation and role evidence; observers must not substitute the implementation |
| Successful required initialization | Required DLL entry points return success; a logged bailout is not acceptance |
| Normal completion | Observed termination with the expected status, not just a default zero exit field or a timeout return |
| Exception/lifetime semantics | Ordered catch/destructor events, payload and rethrow identity, and cleanup of partially constructed objects |

For TSVC baseline discovery, record every backend/variant tuple even when it
fails before execution. A pre-execution result names the prerequisite and raw
evidence path; fields the receipt did not measure stay explicitly unavailable.
Do not infer a candidate throughput, API, hybrid-coordinator, or exact-answer
emulator gap from an empty stdout, fixture error, callback error, or other
harness failure. The TSVC guest tests cover all eight variants and are
`explicit_only`: they run only when selected by exact node ID through the TSVC
test tasks, and a failing variant fails its test.

The [static-C success predicate](../Qiling/tests/support/windows_pe.py#L57) requires output,
visited native symbols, observed termination and the exit code. The
[C++ exception acceptance test](../Qiling/tests/test_windows_arm64_cpp_exceptions.py#L820)
adds exact events and native throw/handler/dispatch/unwind evidence.

For the native Windows ARM64 suites, retain the existing full Python CRT-hook
audit and required-initializer checks. Install observation early enough to
cover constructor/loading work and keep it through guest teardown. Do not use
a `CALL` override to fabricate the result under test. Use the existing
symbol/map/metadata helpers instead of guessed DLL-relative addresses, which
can move between runtime builds.

Keep the three configuration axes separate: host Unicorn **Release/Debug**,
guest CRT linkage **`/MT`/`/MD`**, and guest optimization **`/Od`/`/O2`**. Debug
host tests do not imply `/MTd` or `/MDd`. A72 workload acceptance must stay on
A72; raising the CPU model changes the requirement rather than proving it.

### Private Fixtures and Qiling's DLL Cache

Stage writable guest state in a temporary directory using existing helpers,
such as [the Windows staging helper](../Qiling/tests/support/windows_pe.py#L145) and the
C++ per-identity staging used by [the cache matrix](../Qiling/tests/test_windows_arm64_cpp_exceptions.py#L838).
Select only the required dependency closure; do not make a static workload
pass by preloading dynamic-runtime DLLs from another sample.

Treat source DLLs, hives and guest builds as immutable. Keep acquired runtime
binaries, personal registry data, generated caches and machine-local acceptance
logs out of source control. Collector/setup changes need tests for destination
overlap, aliases, hashes and source-independent verification; preserve the
existing guards against overwriting another fixture.
Declare writable private output roots explicitly. Successful teardown validates
declared paths and immutable copies before publishing success or deleting the
sandbox; integrity failures retain the private evidence.
Each single-owner worker seed is copied in place and sealed by writing complete
metadata last, not by renaming a populated directory under readers. Canonical
and completed-seed verification precede final read-only hardening and directory
guards. Interrupted publication retains unsealed evidence and cannot return a
usable seed; only its owning worker may rebuild that verified partial/stale copy.

When changing **Qiling's PE/DLL loading cache**, test three distinct states:

1. **Uncached:** no DLL cache participation; establish the baseline behavior.
2. **Cold:** start without cache files, verify the expected misses and exact
   save paths, then fingerprint the produced files.
3. **Warm:** start a new process against those files, verify hits and restored
   behavior, and assert no save/rewrite or unexpected mutable-state reuse.

Follow the cache matrix's hash plus modification-time comparisons, per-process
registry-overlay reset, private byte buffers and exact expected path sets.
The current entry is a five-field record; if its format is intentionally
changed, test compatibility/versioning rather than merely replacing a count
assertion. Include relocation and per-process-pointer reconstruction when
changing those contracts. Two successful runs in the same initialized process
are not proof of a valid cold/warm transition.

These are Qiling loader tests, not Unicorn translation-block or TLB tests.
Use engine cache tests for instruction translation and mapping behavior.

### Build, Workflow and Compatibility Checks

Test build/setup contracts separately from runtime acceptance: output identity,
compiler flags, imports, manifest contents, dependency closure and protection
of existing fixtures. A mocked command-line assertion establishes requested
arguments; a real build/guest run is needed to establish usable output.

Changes to shared Windows loader, ABI, heap, cache or dispatch policy need the
affected x86/x64 regressions as well as ARM64 checks. Test both allowed and
rejected native targets, explicit user overrides, disabled policy and preserved
legacy fallback when touching dispatch rules. Do not broaden every small
utility test into the full C++ acceptance matrix, but do not omit that matrix
when changing its runtime, fixtures or cache contract.

Use explicit, justified skips for unavailable platform capabilities, not for
unexpected failures in supported scenarios. Preserve known skip reasons and
report new ones. Optional directory-symlink/junction skips must use their
declared central capability fixtures and record stable receipt reasons. Missing
selected r2 or required runtime prerequisites remain errors, not permitted skips.
Existing tolerated DLL-initialization bailouts are a coverage
qualification, not a pattern for weakening new acceptance tests.

### Profiling Existing Qiling Workloads

Reuse functional workloads for profiling, but run them through their controlled
assertion runner separately. Qiling's
[profiling helper](../Qiling/tests/tools/profile_qiling_tests.py) collects
cProfile data for one explicit pytest node and propagates its exit status.
Record the workload, backend and fixture/cache state with measurements, keep
generated profiles out of source control, and do not count reused nodes as
new tests.

## 5. Register, Run and Report the Tests

### Unicorn: List and Run a Focused Suite

From the workspace root, after the matching native build has completed:

```powershell
& .\build\Release\test_arm64.exe --list
& .\build\Release\test_arm64.exe test_arm64_until
& .\build\Release\test_arm64.exe
```

The commands list registered cases, run one case, then run the ARM64 suite.
`--list` proves selection, not execution. Rebuild after changing C tests; an
old executable can otherwise appear green while omitting the new case. Use
`Test/Unicorn/Native/Release` and `Test/Unicorn/Native/Debug` for the configured
native suite. Use `Test/Unicorn/Python/Release` and `Debug` for the strict
`memmap.MemMap` and `hook_raises_exception` binding regressions. These tasks do
not run every legacy reproducer.

### Qiling: Select a Method or Class Explicitly

The [live controller](../.vscode/run-qiling-tests.ps1) fails closed by default
because test-data isolation is not yet available. Explicit `-AllowUnisolated`
permits opted-in development runs; Windows Job supervision remains required
for Python lanes. Named-Job invocations add a repository-owned startup hook
directory to `PYTHONPATH`; ordinary Python startup installs the same idempotent
native child hook as pytest configuration, and startup failures terminate before
user code. Standard `-I`/`-S` startup semantics are not overridden. Known current
Python-family launches use the actual runtime with CPython's native venv
initialization, preserving requested argv and interpreter identity without the
venv redirector's extra Job. Use a prepared non-packaged PowerShell 7 first on
`PATH`, including the `PATH` VS Code uses: a Microsoft Store PowerShell process
cannot be assigned to the test Job, so tests that launch nested `pwsh` fail
with `AssignProcessToJobObject` access denied.
Handles for children created through Python's
`_winapi.CreateProcess` hook are captured before resume, but native process
creation, including direct `ctypes` calls, is not exhaustively audited.
Partial-native supervisors use verified non-killing Jobs: membership and CIM
ancestry are observations, not native termination authority. Only captured task
roots/children and matching captured Python creators may be explicitly stopped.
Before cleanup, retain PID/creation, image/argv, state, available resources,
authority and disposition; an unobserved/live exit is null.
A still-present member that cannot be opened or identified (Windows denies this
during a process's final exit) gets a bounded 2-second settle within the
whole-run deadline: absence records an unobserved exit; a WMI creation time
that differs from the member's records a replaced identity; a still-unopenable
observation-only member is retained untouched as `unknown` for retained-member
classification, while a captured member still fails closed. Members already in
a terminal state (exited, unobserved exit, replaced identity) are never reopened.
Inventory publication uses immutable, hash-bound generation snapshots under a
declared run/Job stream. Readers validate the contiguous chain and use only the
latest snapshot per stream; final process status names the actual final file.
An open old reader must not block publication or cause an overwrite/retry.
Resident sampling continues in memory between lifecycle publications, with
current resources and peaks durably captured before cleanup.
Known-task error cleanup must not repeat failed inventory reads or depend on a
failed publication succeeding: stop the known root first, then only captured
children whose identity still matches. Record primary and cleanup errors separately.
Bound redirected log draining by the remaining whole-run deadline; cancellation
closes only controller-owned IO, records truncation and settles its copy tasks
without killing an uncertain inherited-pipe holder. Continue visible-member
resource accounting while draining.
Finalize matching held process handles even when another PID cannot be opened;
that PID still fails the observation closed after the held exits are recorded.
A terminating member can briefly refuse identity reads or handle opens. Settle it
for a bounded two seconds by its held handle signal or departure from the Job
list; an identity still unreadable while live after that bound fails closed.
Record signaled exit codes after authorized stops and before closing handles.
An unobserved PID that vanishes or leaves the Job list becomes a null-exit absence
with its original error. Pre-resume declarations read after Job enumeration are
history, not termination authority until the identity is opened and matched.
Future creation-epoch floats use UTC; FILETIME ticks remain the authority guard.
An unreadable live image remains unknown/incomplete; only a matching held
creation identity, real signaled exit and captured metadata can reconcile exit.
A late installed
MSVC compiler helper may qualify partial cleanup only through its actual
run-local identity and a matching private compiler build/receipt, while left
untouched. Every repository cl.exe builder manifest schema counts; a
fixture-owned build tree deleted before phase end counts only through the
snapshot its creating worker verified and recorded before node teardown; the
controller re-verifies such a proof by the retained snapshot's digest, its
location in this scope's authority root and its manifest/tool binding.
A basename or apparent ancestry alone cannot qualify it. Unclassified
survivors, known child failures, startup errors and bounds remain failures.
Keep node/phase/temp evidence while observed members may use it, and include
visible retained members in subsequent phase and controller resource samples.
Phase basetemps and per-phase `TEMP`/`TMP` live under the git-ignored
`build/qlp/qlp-*`, not `%TEMP%`; write test scratch data through `tmp_path` or
existing helpers rather than a hard-coded temp location. See
[phase temp directories](testing-overview.md#phase-temp-directories) for
retention and cleanup.
Generic explicitly-owned Jobs retain their kill-on-close behavior.
Last-failed replay validates the saved node/lane capability declarations; a
failed/nonzero supervision result with no attributable failed node requires
whole-lane replay, including legitimately skipped optional nodes.
Resident thresholds of 3.5 GiB per process and the measured available physical
memory per process tree are sampled, not hard caps. Native Unicorn CTest tasks do not independently
account for all descendant exits; instrumented test cases request a 3-GiB
hard working-set cap, while sampled resident thresholds are reported after
CTest exits. Their build dependencies run outside the sampler. Never use this
opt-in to run untrusted workloads.
Every suite's worker or parallel-test count is the lower of the logical
processors (including SMT) and the measured per-worker memory estimates that
fit in the available physical memory measured at plan/launch time, after the
512-MiB coordinator reserve. The heavy, fast and native CTest estimates live
with their provenance in `Qiling/tests/manifests/measurements.json`; regenerate
it with `python -m tests.tools.measurements` from passing Deep receipts on both
backends and passing CTest receipts rather than hand-editing values. Unmeasured
fixture preflight checks still reserve 3.5 GiB. The estimates size workers only:
keep the 3.5-GiB per-process and available-memory tree thresholds as the
fail-closed guards. Do not add a fixed worker cap or hard-code a tree limit in a
runner or task; pass narrower explicit counts only for focused runs and tests,
and inject the measured inputs and estimates through the runners' test seams
rather than depending on the host. Deep/Certification heavy waves hold 50 nodes
per heavy worker (at least 100), run measured heavy nodes longest first and deal
known large-memory nodes into different waves; renaming or removing a measured
heavy node requires regenerating the manifest, whose stale-ID check runs in Deep.
Preserve the 300-second whole-Smoke bound, sampled
thresholds and no automatic retries. Keep Windows
fixture inputs immutable.
When validating after the blocker is resolved, verify actual Python imports
and the loaded native DLL, not only environment-variable text.

Adding a test does not automatically place it in every domain or tier.
Inspect [marker support](../Qiling/tests/support/markers.py), the
[task definitions](../.vscode/tasks.json),
[Unicorn CMake registration](../Unicorn/CMakeLists.txt#L1503), or binding runner.
Update only the selections intended to own the new coverage. The default test
task is `Test/All/Smoke/Release`; its Qiling tier does not opt out of isolation.

Report executable/case counts, subtests, guest executions and assertions using
their actual units. List skips and failures separately. For expensive acceptance,
retain the revision, backend, fixture identity, selected workload/cache modes,
exit status and logs. Do not report discovery, a benchmark measurement or a
fuzz-driver build as a passing correctness suite.

## Review Checklist

- Is the test in the correct package and nearest suitable suite/class?
- Can a specific production defect make its assertion fail?
- Was the failing behavior observed, and did the same check pass after the fix?
- Are expected values independent, precise and sensitive to partial/no-op behavior?
- Are fixtures, patches, resources and child processes isolated and cleaned up?
- Does a native-execution claim have native evidence and explicit completion checks?
- Are applicable rejection, rollback, cache and other-architecture paths covered?
- Is the test actually registered and selected by the intended runner?
- Are skips, configuration axes and executed versus unexecuted coverage reported honestly?
