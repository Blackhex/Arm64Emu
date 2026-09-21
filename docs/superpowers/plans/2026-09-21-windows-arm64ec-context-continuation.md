# Windows ARM64EC Context Continuation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development with the approved FILE-READ-ONLY source/test delegates and controller relay workflow.

**Goal:** Add a fail-closed stopped-coordinator primitive that validates an explicit context continuation and applies engine/ISA/frame changes atomically.

**Architecture:** Reuse `HybridContextRecord`, `HybridContext.restore_record`, the current `HandoffFrame` list and `HybridSuspension`. The caller explicitly identifies the current frame prefix to retain. This primitive validates that choice against stack/ISA facts; it does not invent a second unwind ledger or expose a Windows API.

**Tech Stack:** Existing Qiling hybrid coordinator, immutable record codec, transactional engine adapter and bounded synthetic unittest fixtures.

## Status (2026-09-21)

Implemented and reviewed in Qiling `d957da854092e0d7bf3303b8c3fafcc4f31e3855`.
The11continuation methods and adjacent context/coordinator/call/budget selection
passed96tests per local backend: Release0.273s and Debug0.398s, actual exits0,
no skips. Task and final bounded reviews found no issues, and tested source
hashes/sizes/exact mtimes stayed unchanged through commit. This stopped-only
primitive remains unwired to guest APIs and rejects active call/initializer states.
It is not native mixed-stack exception acceptance or full parity.

## Global Constraints

- The approved Stage3 native-unwind specification and full12identity/72execution matrix remain mandatory. This primitive is not native exception execution or a reduced parity claim.
- Work on current master checkouts with reviewed per-task commits; no branches, worktrees, push or merge. Source/test authors remain FILE-READ-ONLY delegates, controller applies and validates.
- Modify only `Qiling/qiling/os/windows/arm64ec.py` and existing `Qiling/tests/test_windows_arm64ec.py`. No fixture, DLL, hive, profile, task or cache changes.
- Preserve Cortex-A72, public300000000us/count10000000/initializer30000000us/child600s limits and full audits. No native host execution of guest PEs.
- No emulation is started by the new method. Do not wire NtContinue, exception dispatch or policy admission in this plan.
- Fail closed while running or while an engine instruction, scheduled call frame, initializer or initializer-handoff state is active. Supporting continuation through those active execution states belongs to the later native path, not implicit permission here.

## Interface

```python
def continue_context(
    self, record: HybridContextRecord, *, target_isa: str,
    expected_teb: int, retained_frames: tuple[HandoffFrame, ...]
) -> None: ...
```

The record is a value copy, not a guest pointer. Input-pointer range/alignment
checks will belong to the eventual OS boundary. This method checks engine state,
the decoded target and caller-owned frame choice.

## Validation Before Mutation

- Require a `HybridContextRecord`, ISA exactlyx64/arm64ec, non-bool positive
  expected_teb equal to the logical thread and both engine TEB aliases (X18/GS_BASE).
- Require CONTROL. For an ISA change require allcorebits0xb; same-ISA restores
  preserve every unrequested group via the existing adapter. Do not infer
  unrequested logical state across an ISA change in this initial primitive.
- Reject a failed or exited coordinator, `running`, non-null `_pending`, any
  `_call_frames`, `pending_initializer` or `_handoff_state`. Unstarted
  `pending_calls` must remain untouched, including identity and ordering.
- Decode the target PC/SP through the record's requested ISA view. Require target
  PC in the currently registered executable range with the same ISA; reject
  helper/sentinel targets, absent ranges and plain ARM64. ARM64EC PC is4aligned.
  Decode one instruction using the existing checked `decode_one` path, so the
  target is readable and contained in its owner range, not merely an integer.
  Require that whole instruction in a live target-engine memory region carrying
  UC_PROT_EXEC; a stale range registration cannot authorize non-executable memory.
- Current and target stack pointers must lie in `[stack_limit, stack_base)`, with
  target alignment16 for EC and8 for x64. TargetSP cannot be below current activeSP
  in this unwind-only primitive. No PC subtraction for UNWOUND_TO_CALL occurs;
  this marker is preserved record metadata, not a guessed branch adjustment.
- `retained_frames` must be a tuple of the identical current frame objects forming
  a prefix of `thread.frames`. Equal-valued replacements or non-prefix frames
  are not accepted as current ownership proof.
- Validate frame kinds entry/exit and alternation: entrycallee=arm64ec,
  exitcallee=x64. Derive the root ISA from the first frame's caller, or current
  activeISA when there are no frames. The last current frame's callee must match
  activeISA; the last retained frame's callee (or root ISA) must match targetISA.
- For each removed suffix frame, targetSP must reach its return-stack boundary:
  entryusesentry_sp, exitusescaller_sp. For each retained frame, targetSP cannot
  exceed that boundary. Equal-boundary ambiguity is resolved by the explicit
  retained prefix and targetISA checks, never by silently dropping older frames.
  Boundaries must be aligned within the same logical stack and nonincreasing
  from oldest to newest. Do not inspect a fresh function prefix for a continuation.
  Boundary alignment is8bytes for both frame kinds; targetECSP still requires16.

## Atomic Application

After validation, call `saved = self.suspend()` and keep the existing dispatch
proof snapshot intact. Apply `self.context.restore_record(target_isa, record)`,
then replace only the frame-list suffix and set activeISA. Clear `_flow`,
`last_flow`, `_api_return`, `_dispatch_return`: old branch proof cannot authorize
the new context. Do not change pending calls, last_result, deadlines, counters,
stop reason, exit status or the logical thread identity.

Any application failure invokes `resume_state(saved)` before re-raising the
original exception. If rollback itself fails, latch the rollback exception in
`failed`, stop both engines without masking that failure, and raise it with the
original exception as cause. A poisoned coordinator must reject subsequent run.
This does not promise recovery from a backend that cannot restore its snapshot.

## Task 1: Validated Stopped Continuation

**Files:** existing coordinator and hybrid test module.
**Consumes:** current snapshot/record/adapter, ranges.lookup/decode_one and
existing synthetic fixtures. **Produces:** the exact `continue_context` method.

- [x] **Step 1: Write focused tests and observe RED.** Add methods in a new
  `HybridContextContinuationTests` in the same test module, reusing existing
  `_coordinator_fixture`/`_extended_fixture` and literal CONTEXT bytes.

```python
coordinator.continue_context(
    record, target_isa='x64', expected_teb=coordinator.thread.teb,
    retained_frames=tuple(coordinator.thread.frames[:keep_count]),
)
self.assertEqual(coordinator.thread.active_isa, 'x64')
self.assertEqual(coordinator.pc('x64'), target_pc)
self.assertEqual(coordinator.thread.frames, expected_prefix)
```

  Positive tests cover sameISA partial groups and both crossISA directions with
  fullgroups, markerpreservation/noPCadjustment, nestedprefixretention, queuedcall
  identity/order and cleared old flowproofs. Read selected registers independently
  rather than only calling capture_record after restore.
  Negatives cover wrong/missing/removed code owner, targetISA mismatch, alignment,
  out-of-bounds/backwardSP, wrongTEB or divergent enginealias, stale/nonprefixframe,
  prematureframeabandonment, retainedalreadyabandonedframe, missingCONTROL and
  partialcrossISA. Snapshotbothengines/thread/coordinatorstate before each and
  require exact preservation on rejection.
- [x] **Step 2: Implement validation and transactional application.** Use only
  existing owners, no new frame ledger and no branch-helper shortcut. Add one
  preparation helper only if it keeps the public method understandable.
- [x] **Step 3: Add application-failure tests and rerun.** Inject adapter failure
  after a real register write and verify full suspension rollback; inject rollback
  failure to verify poisoning, causal exception and subsequent-run rejection.
  Backend readback loss from A72 FLOAT is another real rejection path.
- [x] **Step 4: Run focused and covering classes on both backends.** Include
  context continuation/transfer/status/record, existing context/coordinator,
  scheduled-call and run-budget classes. Actual import/DLL identity and no skipped
  checks are required. No heavy guest acceptance gate is substituted by these.
- [x] **Step 5: Task/final bounded review and reviewed commits.** Preserve exact
  tested source fingerprints through Qiling and parent integration; update plan
  status with measured counts and explicit initial-state restrictions.

```powershell
& 'C:/Projekty/Arm64Emu/.venv/Scripts/python.exe' -m unittest -v `
  test_windows_arm64ec.HybridContextContinuationTests `
  test_windows_arm64ec.HybridContextRecordTransferTests `
  test_windows_arm64ec.HybridContextStatusTests `
  test_windows_arm64ec.HybridContextRecordTests `
  test_windows_arm64ec.HybridContextTests `
  test_windows_arm64ec.HybridCoordinatorTests `
  test_windows_arm64ec.HybridScheduledCallTests `
  test_windows_arm64ec.HybridRunBudgetTests
```

Run from Qiling/tests with localbindings and matching Release/Debug native DLL,
restoring environment/cwd. Continue afterward into queued native exception
boundaries and the first real MD/Od mixed-stack slice; do not treat this stopped
primitive as sufficient for nested callback unwinding or full parity.