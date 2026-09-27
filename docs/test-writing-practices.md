# Test-Writing Practices for Qiling and Unicorn

Use this guide when adding a feature, fixing a regression, or changing a test
in this workspace. It complements the [testing inventory](testing-overview.md):
the inventory describes what exists; this guide describes how to add useful,
maintainable evidence. Recommendations are grounded in the inspected test
harnesses, not a claim that every legacy test already meets this standard.

Source baseline: **2026-09-14**, using the packages and suites described in the
inventory. Test counts and recorded pass results belong in that inventory,
not in assertions that require an unchanged repository-wide count.

## 1. Choose the Owner and Test Location

A test belongs to the package whose test suite contains it. Using Unicorn
inside a Qiling test does not make it a Unicorn test. Choose the smallest
layer that can reproduce the behavior without unrelated dependencies.

| Behavior being changed | Owner and preferred location | What the test should establish |
| --- | --- | --- |
| Instructions, architectural registers, CPU execution limits | **Unicorn**, existing architecture C suite; [ARM64 example](../Unicorn/tests/unit/test_arm64.c#L20) | Exact architectural results or engine errors without a guest OS |
| Shared memory, snapshots, hooks, engine controls | **Unicorn**, appropriate shared C suite; [memory snapshot example](../Unicorn/tests/unit/test_mem.c#L278) | Public engine API semantics, including observable state after the operation |
| Python callback exceptions, buffer conversion, binding lifetime | **Unicorn**, binding or regression suite; [callback exception regression](../Unicorn/tests/regress/hook_raises_exception.py#L22) | The language boundary behaves correctly, not only the underlying C API |
| PE/ELF loading, imports, ABI, emulated OS state | **Qiling**, existing loader/platform test class; [loader relocation example](../Qiling/tests/test_windows_arm64.py#L946) | Correct guest environment, memory layout, calls and failure behavior |
| Fixture collection, build commands, task selection, child-process handling | **Qiling** for the existing Windows harness tests; [process helper example](../Qiling/tests/test_pe.py#L263) | Infrastructure cannot stage the wrong inputs or misreport failed execution as success |
| Real guest startup, runtime libraries, exceptions and normal exit | **Qiling**, relevant acceptance class; [C++ exception example](../Qiling/tests/test_windows_arm64_cpp_exceptions.py#L687) | The selected application works through the real loader, engine and runtime |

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
contract. Qiling's [process-helper tests](../Qiling/tests/test_pe.py#L263) likewise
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
Scope patches with context managers and restore changed environment variables,
working directories and streams. Keep test-only helpers out of production APIs.

## 3. Writing Unicorn Tests

### Native C Engine Tests

Follow the local Acutest conventions rather than adding a new framework.
The [ARM64 until test](../Unicorn/tests/unit/test_arm64.c#L20) shows the complete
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
   function is not a test case. The [ARM64 registration list](../Unicorn/tests/unit/test_arm64.c#L668)
   is the immediate model; only a genuinely new executable needs corresponding
   [CMake registration](../Unicorn/CMakeLists.txt#L1488).

For code-patching regressions, distinguish rewriting bytes from invalidating
their cached translations. The [count-limited patch test](../Unicorn/tests/unit/test_arm64.c#L90)
checks results before and after patching and explicitly removes the affected
translation. Do not flush unrelated caches in a test whose purpose is to check
automatic invalidation.

**CPU-model rule:** test the intended model, not whichever model passes. The
existing [test_arm64_v8_pac](../Unicorn/tests/unit/test_arm64.c#L121) actually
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
uses randomized memory writes, POSIX APIs and GSL: record or control the random
seed for comparisons and check platform dependencies before assuming it runs
in the Windows CTest environment.

## 4. Writing Qiling Tests

### Focused Contracts and Synthetic Inputs

Use `unittest.TestCase`, `test_*` methods and the existing class helpers. For
loader/ABI policy, prefer a small synthetic image, metadata record or emulator
probe when it can reproduce the defect without a complete Windows installation.
Pair it with real-binary acceptance when startup or native runtime behavior is
the actual requirement.

Reuse appropriate helpers in the owning module instead of copying a second
PE builder, fixture collector or ABI setup. Negative tests should exercise the
real parser/selector and assert a specific exception or message. Failure
injection should happen at the dependency boundary; follow the
[failed-load cleanup test](../Qiling/tests/test_windows_arm64_cpp_exceptions.py#L664)
when checking that a failed operation leaves no temporary native admission.

Use `self.subTest(...)` for the same contract over configurations and put the
identity in its arguments. Give different behaviors separate methods. Remember
that a parameter loop is one unittest method with several executions, not
several new discovered cases. Avoid importing `TestCase` classes into another
discovered module unless it is intentionally an aggregator: Qiling's POSIX
and profiling modules already demonstrate how discovery can duplicate IDs.

### Real Guest and Windows Runtime Acceptance

For resource-heavy Windows guest execution, use the existing
[QLWinSingleTest](../Qiling/tests/test_pe.py#L185) child-process wrapper and an
explicit timeout. It propagates child exceptions, rejects abnormal exit and
terminates timed-out children. Lightweight pure contract tests do not need
one process per assertion. Do not silently replace its `multiprocess` backend
with a different multiprocessing API; current callers rely on its callable
serialization behavior.

Build success from independent observations:

| Required behavior | Suitable evidence |
| --- | --- |
| Correct program and environment | Expected build identity, CPU model, selected DLL closure and configuration |
| Correct application result | Exact output or explicitly permitted line-ending alternatives, return values and guest events |
| Genuine native behavior | Relevant native computation and role evidence; observers must not substitute the implementation |
| Successful required initialization | Required DLL entry points return success; a logged bailout is not acceptance |
| Normal completion | Observed termination with the expected status, not just a default zero exit field or a timeout return |
| Exception/lifetime semantics | Ordered catch/destructor events, payload and rethrow identity, and cleanup of partially constructed objects |

The [static-C success predicate](../Qiling/tests/test_pe.py#L58) requires output,
visited native symbols, observed termination and the exit code. The
[C++ exception acceptance test](../Qiling/tests/test_windows_arm64_cpp_exceptions.py#L687)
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
such as [the Windows staging helper](../Qiling/tests/test_pe.py#L128) and the
C++ per-identity staging used by [the cache matrix](../Qiling/tests/test_windows_arm64_cpp_exceptions.py#L706).
Select only the required dependency closure; do not make a static workload
pass by preloading dynamic-runtime DLLs from another sample.

Treat source DLLs, hives and guest builds as immutable. Keep acquired runtime
binaries, personal registry data, generated caches and machine-local acceptance
logs out of source control. Collector/setup changes need tests for destination
overlap, aliases, hashes and source-independent verification; preserve the
existing guards against overwriting another fixture.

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
report new ones. Existing tolerated DLL-initialization bailouts are a coverage
qualification, not a pattern for weakening new acceptance tests.

### Profiling Existing Qiling Workloads

Reuse functional workloads for profiling, but run them through their assertion
runner separately. Qiling's [profiling helper](../Qiling/tests/test_perf.py#L34)
collects cProfile data; its surrounding batch loop suppresses exceptions, so
batch completion is not evidence that every profiled test passed. Record the
workload, backend and fixture/cache state with measurements, keep generated
profiles out of source control, and do not count reused methods as new tests.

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

This example runs the existing process-helper contract class. It assumes the
workspace virtual environment is prepared and the selected Unicorn DLL built.
Run from the workspace root in a test terminal:

```powershell
$workspace = (Get-Location).Path
$python = Join-Path $workspace '.venv/Scripts/python.exe'
$env:PYTHONPATH = Join-Path $workspace 'Unicorn/bindings/python'
$env:LIBUNICORN_PATH = Join-Path $workspace 'build/Release'
Push-Location (Join-Path $workspace 'Qiling/tests')
try {
    & $python -m unittest -v test_pe.QLWinSingleTestHelperTests
    if ($LASTEXITCODE -ne 0) { throw 'Qiling tests failed' }
}
finally {
    Pop-Location
}
```

Replace the class selector with a method's fully qualified name for a smaller
check. Windows acceptance additionally needs its fixture/profile environment;
use the matching tasks in [the task definitions](../.vscode/tasks.json) rather
than assuming the helper example configures those inputs. Verify the actual
Python imports and loaded native DLL when backend identity matters, not only
the environment-variable text. The example changes the test terminal's runtime
environment; restore it before unrelated installation or backend work.

Adding a test method to an explicitly selected class includes it; adding a
module does not automatically update all tasks or CI. Inspect the relevant
[Qiling Linux script](../Qiling/tests/test_onlinux.sh#L1),
[Windows script](../Qiling/tests/test_pe.bat#L1),
[Unicorn CMake registration](../Unicorn/CMakeLists.txt#L1488), or binding runner.
Update only the selections intended to own the new coverage. The default
workspace `Test/All/Release` and `Test/All/Debug` include every configured
suite; use the narrower owner-first tasks while developing a focused change.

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
