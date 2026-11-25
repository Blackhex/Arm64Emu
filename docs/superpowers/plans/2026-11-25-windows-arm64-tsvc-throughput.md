# Windows ARM64 TSVC Throughput Investigation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Repair the Phase 1 evidence-integrity gaps, isolate the native and ARM64EC TSVC throughput costs, and implement the first evidence-confirmed emulator fix without changing the benchmark oracle.

**Architecture:** This phase first makes every baseline receipt and reference immutable. It then runs controlled single-variant profiles with coverage, instruction counting, Python CRT audit, global WinAPI dispatch, and tracing independently disabled to attribute time. Native dispatch and ARM64EC coordinator fixes remain behind evidence gates; a confirmed native fix may land in this plan, while ARM64EC execution changes produce a separate design addendum and stop at that gate.

**Tech Stack:** Python 3.13, cProfile, pytest, Qiling, Unicorn, Capstone, PowerShell 7, MSVC ARM64/ARM64EC guests.

**Spec:** [Windows ARM64 TSVC End-to-End Emulation Tests](../specs/2026-11-19-windows-arm64-tsvc-e2e-design.md) and [TSVC Phase 1 baseline](../tsvc-phase-1-baseline.md)

## Global Constraints

- The CPU model stays `ARM64_A72`; Release and Debug backends are both required.
- No variant admission, timeout change, tolerance change, skip, xfail, golden rewrite, or coverage exclusion without the evidence and acceptance rules in the spec.
- No Python substitute for native guest code.
- Harness instrumentation may be disabled only for a named control run; the accepted result still requires the ordinary runner, exact parser, C1 and C2.
- Native and ARM64EC emulator changes are owned by Qiling unless an isolated Unicorn hook/translation behavior proves otherwise.
- ARM64EC coordinator changes require a separate design addendum before implementation because the exception matrix is certified around instruction boundaries.
- All Qiling/Unicorn changes commit in their owning submodule before parent gitlinks.
- Use the live controller with `-AllowUnisolated -FastWorkers logical`; run tests in the current checkout, not a worktree.

## Review Focus

- A failed or cleaned-up guest run must never replace an already-produced execution receipt with a secondary exception.
- Coverage must never compare against a linker map that changed after hash validation.
- Hardware receipt export must never overwrite or mutate a file it just validated.
- A throughput profile must separate guest/backend time from Python hooks and coverage; raw elapsed time alone is not a root-cause claim.
- Removing the global native WinAPI code hook must preserve CALL overrides, native-CRT eligibility, ARM64EC aliases, loads, unloads, and `GetProcAddress` dispatch precedence.

---

## File Structure

| File | Responsibility | Change |
| --- | --- | --- |
| `Qiling/tests/support/tsvc.py` | Runner, staging, C1/C2 references, failure receipts | Preserve all receipt fields and immutable full-map bytes |
| `Qiling/tests/tools/tsvc.py` | CLI serialization and profiling controls | Serialize failed-result receipts uniformly |
| `.vscode/collect-tsvc-hardware-goldens.ps1` | Relocatable hardware receipt export | Refuse in-place clobber |
| `Qiling/qiling/os/windows/windows.py` | Native WinAPI dispatch | Replace global per-instruction dispatch when evidence supports G1 |
| `Qiling/qiling/loader/pe.py` | Import publication/rollback | Publish/remove address-targeted WinAPI hooks with loader state |
| `Qiling/qiling/os/windows/arm64ec.py` | Hybrid runner/profile evidence | Add diagnostic-only timing/retirement accounting; no block execution in this plan |
| `Qiling/tests/test_windows_tsvc.py` | Runner integrity and TSVC profile regressions | Test receipts, immutable references, profiling controls, and throughput |
| `Qiling/tests/test_windows_arm64*.py` | Existing dispatch contract | Pin precedence and lifecycle behavior |
| `Qiling/tests/tools/profile_tsvc.py` | Controlled profile entry point | New TSVC-specific profiler and comparison report |
| `docs/superpowers/tsvc-phase-1-baseline.md` | Evidence record | Amend with controlled results and exact root-cause classification |

---

### Task 1: Preserve TSVC failure receipts

**Files:**
- Modify: `Qiling/tests/support/tsvc.py`
- Modify: `Qiling/tests/tools/tsvc.py`
- Test: `Qiling/tests/test_windows_tsvc.py`

**Interfaces:**
- Produces `GuestReceipt.to_result_fields()` with identical fields for success and failure.
- `_run_result` attaches the receipt from any `TsvcGuestExecutionError` before appending a separate `cleanup_error`.
- A cleanup failure cannot change `stage`, `stop_reason`, `loops`, `instruction_count`, `wall_time_seconds`, coverage, stop diagnostics, or `raw_stdout_base64`.

- [ ] **Step 1: Write failing receipt tests**

Add tests proving:

1. a completed run followed by checksum/coverage rejection retains
   `raw_stdout_base64`, stop fields, timing, instruction count and validated loop
   prefix;
2. a cleanup exception cannot replace an existing run-stage receipt;
3. a construction failure remains `stage=construction` with no fabricated
   run-time fields.

- [ ] **Step 2: Run the exact tests to verify red**

Run the three nodes through Release and Debug Smoke. Expected: the ordinary
comparison failure loses raw stdout and cleanup replacement hides the run
receipt.

- [ ] **Step 3: Extract one receipt serializer**

Implement `GuestReceipt.to_result_fields()` and route success, validation failure,
execution exception, and cleanup exception through it. Store secondary cleanup
errors under `cleanup_error`.

- [ ] **Step 4: Run the receipt tests**

Expected: all focused nodes pass on Release and Debug, with byte-for-byte raw
stdout round trips.

- [ ] **Step 5: Commit**

Commit in Qiling, update the parent gitlink, and include the required
Co-authored-by trailer.

---

### Task 2: Make full C2 inputs immutable

**Files:**
- Modify: `Qiling/tests/support/tsvc.py`
- Modify: `Qiling/examples/scripts/arm64ec_build_contract.py`
- Test: `Qiling/tests/test_windows_tsvc.py`

**Interfaces:**
- `load_tsvc_full_build` verifies the selected full map against one recorded
  digest.
- `disassemble_kernel_code_bytes(executable: bytes, map_text: str, *, executable_sha256: str) -> KernelInstructionSet`
  becomes the TOCTOU-free lower-level constructor.
- `_load_tsvc_full_coverage` reads and hashes both files once, then builds the
  C2 reference from those snapshots.

- [ ] **Step 1: Write the TOCTOU regression**

Create a full build in a private root, make the live map change between the
first digest read and a second read in the old implementation, and assert the
reference either matches the first verified snapshot or fails before guest
execution. The test must detect a full-only form changing after validation.

- [ ] **Step 2: Verify red**

Run the exact host-tool node in Deep. Expected: the old code consumes the
mutated live map after validation.

- [ ] **Step 3: Disassemble from verified snapshots**

Read executable and map bytes exactly once, verify both digests, and parse from
those immutable values. Never reopen either reference path during reference
construction.

- [ ] **Step 4: Run focused and real-build checks**

Run the synthetic node plus the real 17-output C1/C2 contract on Release and
Debug. Expected: both pass and the tamper mutation is rejected.

- [ ] **Step 5: Commit**

Commit in Qiling and update the parent gitlink.

---

### Task 3: Make hardware receipt export non-destructive

**Files:**
- Modify: `.vscode/collect-tsvc-hardware-goldens.ps1`
- Test: `Qiling/tests/test_windows_tsvc.py`

**Interfaces:**
- `Export-TsvcBuildReceipt -Root <root> -Destination <path>` requires the
  destination to be outside the validated build root and not equal to any
  validated input, index, manifest, executable, map, or PDB.
- Failure writes no bytes and leaves the validated bundle unchanged.

- [ ] **Step 1: Write failing collision tests**

Run export on private roots with destinations equal to `samples.json`,
`<variant>/build.json`, and a validated artifact. Assert byte-for-byte
preservation and a nonzero exit.

- [ ] **Step 2: Verify red**

Run the exact Deep collector node. Expected: the old function overwrites at
least `samples.json`.

- [ ] **Step 3: Add destination admission**

Resolve the destination and every validated bundle path. Reject equality or
containment inside the validated build tree before `Set-Content`.

- [ ] **Step 4: Run collector contracts**

Run all TSVC hardware collector nodes on Release and Debug. Expected: collision
tests pass, ordinary out-of-tree export remains valid, and import/relocation
tests remain green.

- [ ] **Step 5: Commit**

Commit only the collector and Qiling test/gitlink changes.

---

### Task 4: Isolate native and ARM64EC overhead

**Files:**
- Create: `Qiling/tests/tools/profile_tsvc.py`
- Modify: `Qiling/tests/support/tsvc.py`
- Modify: `Qiling/tests/test_windows_tsvc.py`
- Test: `Qiling/tests/test_windows_tsvc.py`

**Interfaces:**
- `TsvcRunInstrumentation(instruction_count, python_crt_audit, coverage, trace)`.
- `profile_tsvc_variant(variant, backend, seconds=30, *, baseline|no-instruction|no-audit|no-coverage) -> ProfileReport`.
- Reports wall time, guest instructions, instructions/second, cProfile cumulative
  time for `_run_tsvc`, `hook_winapi`, `HybridCoordinator._run_once`, hook
  callbacks, Capstone decode, and Python CRT audit, plus loop prefix.

- [ ] **Step 1: Write the profile-contract tests**

Use a synthetic runner to assert each named control changes exactly one
instrumentation switch, emits all counters, and refuses an unbounded run.

- [ ] **Step 2: Run the tests to verify red**

Expected: `profile_tsvc.py` and the instrumentation model are absent.

- [ ] **Step 3: Add named controls and profiler**

Move TSVC-only instrumentation switches behind explicit runner options. The
ordinary guest path retains current full instrumentation. The profiler runs
one native precise and one ARM64EC precise variant on each backend for 30
guest seconds with:

1. ordinary instrumentation;
2. no instruction-count hook;
3. no Python CRT audit;
4. no coverage hooks;
5. only parser/exit observer.

- [ ] **Step 4: Produce controlled measurements**

Run each control one at a time on the local host. Record command, backend,
variant, wall time, instructions, loop prefix, hook counts, and top 20 Python
profiles. Do not treat the instrumented matrix as acceptance evidence.

- [ ] **Step 5: Write the diagnosis into the baseline**

For native and ARM64EC independently, classify the largest time category and
state whether the result confirms G1 or G3. If neither is confirmed, stop this
plan before Task 5 and name the smallest next profiler change.

- [ ] **Step 6: Commit the profiler and receipts**

Commit code/docs; do not admit variants or change measurements.

---

### Task 5: Replace global native WinAPI dispatch

**Gate:** Execute only if Task 4 attributes native throughput to `QlOsWindows.load()`'s global `hook_code(hook_winapi)` or a downstream linear hook scan.

**Files:**
- Modify: `Qiling/qiling/os/windows/windows.py`
- Modify: `Qiling/qiling/loader/pe.py`
- Modify: `Qiling/tests/test_windows_arm64.py`
- Modify: `Qiling/tests/test_windows_arm64ec.py`
- Modify: `Qiling/tests/test_windows_tsvc.py`

**Interfaces:**
- Loader publication installs one address hook per current `import_symbols` or
  hybrid alias address through a Qiling-owned hook registry.
- `publish_winapi_dispatch(address, entry)` installs the hook; rollback,
  unload, rebinding, `LoadLibrary`, and `GetProcAddress` remove or republish it.
- CALL override, native-CRT, exception, observer, and ARM64EC alias precedence
  remain identical to the existing `hook_winapi`.

- [ ] **Step 1: Write dispatch lifecycle tests**

Add failing Qiling tests for initial imports, forwarded exports, delayed DLL
load, unload/reload, rebinding, ordinal API, CALL override, native-CRT bypass,
and ARM64EC aliases. Assert no global WinAPI code hook exists after load.

- [ ] **Step 2: Run the exact tests to verify red**

Expected: initial native load still has one global code hook and published
symbols have no owned address hooks.

- [ ] **Step 3: Add loader-owned publication journal**

Wire hook installation/removal into the same journal transactions as
`import_symbols` and aliases. Do not duplicate entry lookup or dispatch policy;
address callbacks call the existing `hook_winapi` logic.

- [ ] **Step 4: Measure the isolated native control**

Rerun `arm64-mt-precise` and `arm64-md-precise` 30-second profiles on Release
and Debug. Require instructions/second, Python cumulative hook time, and loop
progress to be reported for before/after receipts. Acceptance requires a
measurable improvement, not a fixed target.

- [ ] **Step 5: Run Windows regression domains**

Run focused ARM64 native, ARM64EC dispatch, and TSVC Smoke/Deep selections on
both backends. Expected: all existing dispatch precedence tests and TSVC
contracts pass.

- [ ] **Step 6: Commit**

Commit inside Qiling, update the parent gitlink, and record the G1 evidence in
the support matrix only if the controlled profile confirms it.

---

### Task 6: ARM64EC throughput design gate

**Files:**
- Create or modify: `docs/superpowers/specs/2026-11-25-arm64ec-tsvc-throughput-design.md`
- Modify: `docs/superpowers/tsvc-phase-1-baseline.md`

**Interfaces:**
- The addendum names the exact boundary, helper, return-sentinel, and exception
  invariants observed by the Task 4 profile.
- It defines a block-granular `_run_once` strategy and a certification-preserving
  rollback/validation plan.

- [ ] **Step 1: Confirm the evidence boundary**

Use the Task 4 ARM64EC profile to show time distribution between Python
decoding, `_run_once` iteration, boundary routing, helper servicing, exception
continuations, and Unicorn engine execution.

- [ ] **Step 2: Write the ARM64EC design addendum**

Propose at most three execution strategies, select one, and include a regression
matrix covering every existing ARM64EC compound-exception identity. Do not edit
`arm64ec.py` in this plan.

- [ ] **Step 3: Obtain approval before implementation**

Stop after the addendum and request review. The subsequent plan implements the
approved strategy in Qiling and requires the ARM64EC exception matrix on both
backends.

---

## Phase Boundary

This plan may implement the first confirmed native dispatch fix. It never
implements ARM64EC block execution. If controlled measurements do not confirm
G1, the plan ends after profiling and a narrowed implementation plan. If G1 is
confirmed but no variant completes, record the result and defer the next
confirmed bottleneck rather than changing timeouts or goldens.
