# ARM64EC Guarded Block Execution Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a fail-closed, scalar-compatible straight-line block execution path to the ARM64EC coordinator and prove it against all 72 exception-cache/backend executions plus paired TSVC throughput controls.

**Architecture:** A pure planner creates immutable same-ISA straight-line plans. A shadow phase proves cursor, hook, memory-generation, stop, and flow equivalence while scalar execution remains authoritative. Guarded execution then uses one Unicorn entry per eligible plan, reconciles entered/completed instructions exactly, and keeps the existing scalar path for every terminator, helper, sentinel, ISA boundary, ineligible hook, writable page, fault, or ambiguous mutation. A private switch and scalar rollback remain available until final review.

**Tech Stack:** Python 3.13, Qiling, Unicorn, pytest, Capstone, PowerShell 7.

**Spec:** [ARM64EC TSVC Throughput Design Gate](../specs/2026-11-25-arm64ec-tsvc-throughput-design.md)

## Global Constraints

- The CPU model stays `ARM64_A72`.
- Both Release and Debug Unicorn backends are required.
- No TSVC variant admission, golden, tolerance, timeout, coverage exclusion, measurement-manifest, or CPU-model change.
- Scalar execution is the semantic reference and remains available process-wide.
- A block never crosses a helper, return sentinel, public stop-sensitive hook, ISA owner change, writable executable page, or control-transfer terminator.
- After a block starts, unexpected partial state, PC/body ambiguity, or side effects cause failure; guest work is never replayed.
- Current stop/exit continuation-overwrite behavior, exception cleanup, and first-`emu_stop` masking remain unchanged.
- No `BaseException`, cleanup suppression, or loader/exception semantic change is folded into this throughput implementation.
- All Qiling changes commit in the Qiling submodule before the parent gitlink.
- Run controller verification with `-Live -AllowUnisolated -FastWorkers logical`.
- Default enablement requires separate review after scalar and candidate evidence; the plan begins with a private switch.

## Review Focus

- A callback boundary can stop after a private code hook and before the guest body; no next planned instruction may enter.
- A host executable write, protect, or unmap during an active plan must abort/fallback/fail under the exact generation table.
- Count and deadline accounting must distinguish entered, completed, and timed-out prefixes without retry.
- Block eligibility must make public block, memory, exception, and stop-sensitive hooks scalar-only.
- A same-version code/cache result is not sufficient: plan identity also includes range, hook, page, and mapping generations.

---

## Prerequisites

- The Task 5 address-targeted WinAPI dispatch remains in place and review-clean.
- The ARM64EC exception matrix build and retained fixture roots are available.
- The design is `Draft; approval required before implementation`, and the user has approved planning/implementation of the reviewed design.
- No ARM64EC coordinator changes exist between the spec baseline `3065580` and this plan's start.

## File Structure

| File | Responsibility | Change |
| --- | --- | --- |
| `Qiling/qiling/os/windows/arm64ec.py` | Planner, coordinator cursor, shadow/block execution | Add block-plan models, eligibility, generation barriers, reconciliation, switch |
| `Qiling/qiling/os/memory.py` | Executable mutation notifications | Publish mapping/page generations and active-block mutation barrier |
| `Qiling/qiling/core_hooks.py` | Hook generation and mutation boundary | Increment generation; invalidate active hybrid block before changing registrations |
| `Qiling/tests/test_windows_arm64ec.py` | Focused coordinator/block semantics | Add planner, partial stop, hook, memory, count/deadline, helper/boundary tests |
| `Qiling/tests/test_windows_arm64ec_exceptions.py` | Exception/continuation compatibility | Add same-boundary stop/continue/callback regressions |
| `Qiling/tests/test_windows_arm64ec_exception_matrix.py` | 72-execution certification gate | Run the unchanged 12 identities × cache modes × backends |
| `Qiling/tests/test_windows_tsvc.py` | TSVC private switch controls | Compare scalar/candidate profiles and exact C1/C2/oracle behavior |
| `Qiling/tests/tools/profile_tsvc.py` | Candidate profile mode | Emit planner/cache/reconciliation telemetry without changing existing controls |
| `docs/superpowers/evidence/arm64ec-block-execution-summary.json` | Reviewable summary | Store representative correctness/profile results and hashes; no binaries |

---

### Task 1: Plan model and coordinator telemetry

**Files:**
- Modify: `Qiling/qiling/os/windows/arm64ec.py`
- Test: `Qiling/tests/test_windows_arm64ec.py`

**Interfaces:**
- `HybridBlockPlan` is immutable and records `plan_id`, ISA, start/end, range identity, ordered instruction fingerprints, `hook_generation`, `mapping_generation`, page generations, eligibility reason, and fallback reason.
- `HybridBlockCursor` records active plan/index, `entered_prefix`, `completed_prefix`, `private_pc`, stop provenance, and mutation provenance.
- `HybridCoordinator.plan_block(address, limit) -> Optional[HybridBlockPlan]`.
- `HybridCoordinator.block_telemetry() -> Mapping[str, int]`.

- [x] **Step 1: Write planner contract tests**

Add synthetic tests for a same-ISA straight-line prefix, call/jump/ret terminators,
helper/sentinel stop, range end, count cap, byte mismatch, and unsupported
repeat. Assert each ineligible case returns a named scalar fallback reason.

- [x] **Step 2: Run the planner tests to verify red**

Run the exact focused Release and Debug node list. Expected: the plan model and
planner APIs do not exist.

- [x] **Step 3: Implement pure planning and bounded cache**

Decode through `self.decode_one()` without executing. Stop before every
terminator and coordinator boundary. Build immutable instruction fingerprints.
Add a process-local LRU capped at 8,192 entries keyed exactly by the design.

- [x] **Step 4: Add diagnostics without changing execution**

Expose counters for cache hits/misses, planning length, fallback reasons,
entered/completed prefixes, and scalar engine entries. `_run_once` still always
executes the scalar path.

- [x] **Step 5: Run planner and exception-focused tests**

Run the new planner tests and the current ARM64EC focused coordinator tests on
both backends. Expected: no execution behavior changes.

- [x] **Step 6: Commit**

Commit inside Qiling and update the parent gitlink.

---

### Task 2: Hook and memory generation barriers

**Files:**
- Modify: `Qiling/qiling/core_hooks.py`
- Modify: `Qiling/qiling/os/memory.py`
- Modify: `Qiling/qiling/os/windows/arm64ec.py`
- Test: `Qiling/tests/test_windows_arm64ec.py`

**Interfaces:**
- `QlCoreHooks.generation` increments on hook add/delete/clear.
- `QlMemory.mutation_generation(page)` and
  `QlMemory.execute_page_generation(page)` identify executable plan validity.
- `HybridCoordinator.before_hook_mutation(generation)` and
  `before_executable_mutation(...)` either stop at a clean next boundary or
  mark the active plan `mutation-partial`.

- [x] **Step 1: Write barrier tests**

Use synthetic active plans and mutate hook registration, map/protect/unmap,
host write, and executable guest-write paths. Assert:

1. clean-next-boundary falls back scalar on the next slice;
2. current-boundary partial is fatal without replay;
3. failed writes still invalidate plans;
4. `before_resume()` retains current dirty-page invalidation.

- [x] **Step 2: Verify red**

Run the exact barrier node list on both backends. Expected: no generation
counter or active-plan barrier exists.

- [x] **Step 3: Add monotonic generations**

Publish hook and executable-page generations at the mutation sites. Hook
eligibility is based on the generation captured in each plan.

- [x] **Step 4: Wire active-plan barriers**

Before an overlapping mutation, abort the active plan and call the active
engine's `emu_stop()` according to the design. Store stop and mutation
provenance. Never perform rollback replay.

- [x] **Step 5: Run barrier and memory regressions**

Run focused ARM64EC, hook, memory, and loader mutation nodes on Release and
Debug. Expected: all existing scalar behavior remains unchanged.

- [x] **Step 6: Commit**

Commit in Qiling and update the parent gitlink.

---

### Task 3: Shadow planner validation

**Files:**
- Modify: `Qiling/qiling/os/windows/arm64ec.py`
- Test: `Qiling/tests/test_windows_arm64ec.py`

**Interfaces:**
- `HybridCoordinator.shadow_plan(address)` builds a plan before scalar
  execution but never authorizes a batched engine slice.
- Shadow receipt records planned instructions, actual entered/completed
  instructions, final PC/flow, fallback/stop category, and generation matches.
- Any shadow mismatch raises the exact focused test failure and does not change
  guest execution authority.

- [x] **Step 1: Write shadow-equivalence tests**

Add scalar tests that compare each eligible plan with actual entered/completed
boundaries for straight-line, helper, sentinel, call, ret, jump, count
exhaustion, deadline timeout, stop/exit overwrite, scheduled call, continuation,
and callback-stop cases.

- [x] **Step 2: Verify red**

Run the focused shadow node list. Expected: the coordinator has no shadow
record or comparison API.

- [x] **Step 3: Implement shadow observation**

Plan before scalar execution, then observe the existing private code hook and
post-slice state. Do not alter engine `count` or stop behavior.

- [x] **Step 4: Assert scalar compatibility**

Treat address/size, flow, stack category, generation, stop reason, entered
prefix and completed prefix mismatches as failures. Verify repeated strings and
unmapped/hybrid transition cases stay ineligible.

- [x] **Step 5: Run shadow suites**

Run the coordinator, context continuation, and ARM64EC focused tests on both
backends. Expected: scalar execution remains authoritative and all tests pass.

- [x] **Step 6: Commit**

Commit in Qiling and update the parent gitlink.

---

### Task 4: Guarded block execution

**Files:**
- Modify: `Qiling/qiling/os/windows/arm64ec.py`
- Test: `Qiling/tests/test_windows_arm64ec.py`
- Test: `Qiling/tests/test_windows_arm64ec_exceptions.py`

**Interfaces:**
- `HybridCoordinator._run_block(plan, end, deadline, count) -> RunResult`.
- `_run_once` selects `_run_block` only when the private per-process switch is
  enabled and the plan remains fully eligible at execution.
- `_run_block` executes with one `emu_start(plan.start, plan.end, count=...)`
  and reconciles every entered/completed boundary from the private hook cursor.
- Any ambiguous prefix, fault, mutation, count/deadline stop, helper/sentinel or
  owner transition uses the exact reconciliation row in the design.

- [x] **Step 1: Write execution tests**

Add private-switch tests for:

- ordinary straight-line completion;
- private code hook entered/completed accounting;
- count stop at zero, first, interior and final instruction;
- native deadline zero-prefix, interior, and timer-during-instruction;
- `request_stop`, `request_exit`, stop+exit and continuation+exit ordering;
- memory/hook mutation at clean next boundary versus partial current boundary;
- helper/sentinel/ISA terminator exclusion;
- exception/fault provenance and no replay.

- [x] **Step 2: Verify red**

Run exact nodes on both backends. Expected: the private block path is absent
and switch cannot enable it.

- [x] **Step 3: Implement one guarded engine entry**

Add the block cursor and run the eligible prefix with one Unicorn engine entry.
Keep the callback-sensitive terminator and every ineligible case on `_run_once`.

- [x] **Step 4: Reconcile partial results**

Update `instructions`, flow, pending instruction, stop reason and PCs from the
entered/completed cursor. Propagate the original exception through the existing
handler. Never retry an ambiguous block.

- [x] **Step 5: Run focused scalar/candidate suites**

For every focused node, run scalar and candidate switches. Expected:
identical registers/memory/PC/flow/stop semantics, receipts, cache states, and
exception outcomes.

- [x] **Step 6: Commit**

Commit in Qiling and update the parent gitlink.

---

### Task 5: Full exception certification

**Files:**
- Modify only if required: `Qiling/tests/test_windows_arm64ec_exception_matrix.py`
- Test: the existing 12-identity matrix

**Interfaces:**
- Existing certification matrix runs unmodified semantics on both scalar and
  candidate engine switches.
- The candidate gate is exactly 72 guest executions:
  12 identities × (`uncached`, `cold`, `warm`) × 2 backends.

- [x] **Step 1: Run the scalar baseline**

Run the 36 Release and 36 Debug certification executions with block execution
disabled. Record all hashes and the scalar receipt set.

- [ ] **Step 2: Run the candidate matrix** — blocked: candidate rows forced scalar fallback, and the guarded observer path hit the 300-second guest bound (see the plan's SDD ledger, task-5-report.md)

Run the same 72 executions with guarded block execution enabled. Expected:
identical existing identities, 184-event logs, exception objects, registers,
initializers, audits, child/normal exits, cache provenance, source/build/runtime
facts.

- [ ] **Step 3: Compare receipt sets** — blocked: the 72 pairs compared exactly only as scalar-fallback evidence, not as guarded-block certification (see task-5-report.md)

Fail on any missing, extra, reordered, stale, or different semantic event,
cache fact, exit, or identity. Throughput counters are diagnostic and not part
of semantic equality.

- [ ] **Step 4: Stop on any mismatch** — blocked: Task 5 stopped here; superseded by 2026-11-27-arm64ec-native-hook-suspension.md

A mismatch blocks throughput evaluation and returns this plan to Task 4 for a
focused fix. Do not weaken a predicate, skip an identity, or change a cache
mode.

- [x] **Step 5: Commit evidence support**

Commit only test plumbing or receipts that make the matrix reproducible; no
binaries are committed.

---

### Task 6: TSVC paired throughput gate and cutover review

**Files:**
- Modify: `Qiling/tests/tools/profile_tsvc.py`
- Modify: `Qiling/tests/test_windows_tsvc.py`
- Create: `docs/superpowers/evidence/arm64ec-block-execution-summary.json`
- Modify: `docs/superpowers/tsvc-phase-1-baseline.md`

**Interfaces:**
- `profile_tsvc.py` adds private `--arm64ec-blocks scalar|candidate`.
- Five serial alternating scalar/candidate pairs per backend retain full and
  minimal controls for `arm64ec-mt-precise`; paired `arm64ec-md-precise`
  full/minimal receipts are also produced.
- Candidate acceptance requires zero reconciliation failures, structurally
  reduced Unicorn entry count, valid output on every completed loop, no median
  loop regression, and strictly greater median entered instructions/second on
  both backends.

- [ ] **Step 1: Write profile receipt tests** — not done: Task 6 never ran under this plan; superseded by 2026-11-27-arm64ec-native-hook-suspension.md

Add strict schema tests for scalar/candidate pairing, no discarded runs,
identical source/executable/hardware provenance, fallback distributions,
engine entries, reconciliation counters, and output equality fields.

- [ ] **Step 2: Verify red** — not done: Task 6 never ran under this plan; superseded by 2026-11-27-arm64ec-native-hook-suspension.md

Run the focused profile-contract nodes. Expected: no block-mode switch or
candidate receipt schema exists.

- [ ] **Step 3: Run paired controls** — not done: Task 6 never ran under this plan; superseded by 2026-11-27-arm64ec-native-hook-suspension.md

For each backend, alternate scalar and candidate modes for five 30-second
pairs. Run `arm64ec-mt-precise` full/minimal and
`arm64ec-md-precise` full/minimal. Preserve all raw records.

- [ ] **Step 4: Evaluate the exact gate** — not done: Task 6 never ran under this plan; superseded by 2026-11-27-arm64ec-native-hook-suspension.md

Reject on one reconciliation failure, invalid/truncated output, missing pair,
median loop regression, or no median entered-instruction throughput gain on
either backend. Do not use a fixed absolute speed target.

- [ ] **Step 5: Record cutover recommendation** — not done: Task 6 never ran under this plan; superseded by 2026-11-27-arm64ec-native-hook-suspension.md

Commit a compact JSON summary and amend the baseline. Recommend default
enablement only if Task 5 is green and every throughput condition passes;
otherwise leave the switch off and document the exact blocker.

- [ ] **Step 6: Commit** — not done: Task 6 never ran under this plan; superseded by 2026-11-27-arm64ec-native-hook-suspension.md

Commit in Qiling, parent gitlink, evidence and docs.

---

## Completion

The ARM64EC implementation phase is complete only when:

- scalar and candidate focused suites pass;
- all 72 exception/cache/backend executions are identical to scalar evidence;
- paired TSVC controls satisfy every gate on both backends;
- no golden, timeout, tolerance, exclusion, CPU, fixture or accepted-variant
  state changed;
- the scalar rollback switch and receipts remain available;
- a fresh whole-branch review is clean.

If the 72-execution gate fails, do not proceed to throughput evaluation. If the
throughput gate fails, keep block execution disabled and plan the next measured
change without changing acceptance criteria.
