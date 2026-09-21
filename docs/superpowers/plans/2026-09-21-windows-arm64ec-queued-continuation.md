# Windows ARM64EC Queued Continuation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development with FILE-READ-ONLY Explore / GPT-5.4 source and test authors; the controller applies patches, tests, and commits.

**Goal:** Carry a validated continuation request from an engine callback to the existing nonrecursive outer driver.

**Architecture:** A single immutable request refers to an owned `HybridContextRecord` and the current handoff prefix. Extend `HybridSuspension` to preserve that pending request. The outer driver consumes it only after the requesting slice returns and applies it through the stopped `continue_context` transaction.

**Tech Stack:** Existing Python coordinator, local Unicorn A72/x64 engines, existing hybrid unittest fixtures.

## Status (2026-09-21)

Implemented in Qiling5573c6d9b0b4aac116cffd5d8668e257f4bd3e3b with the reviewed
exit-state correction ea819646f4ef01ff2826c1d05c90ad7b612240b9. Final21queued
methods and neighboring context/coordinator/call/budget checks passed117tests per
backend: Release0.351s and Debug0.497s, actual exits0, no skips. Task review and
the single final bounded review completed through scoped corrections, with no
remaining findings. Tested source SHA/size/exactmtime stayed unchanged through
both commits. Active call/initializer ownership remains fail-closed; no Windows
exception policy was enabled and no guest exception PE was executed. Full parity
and the72exception executions remain pending.

## Global Constraints

- The approved Stage 3 mixed-exception specification remains authoritative; full parity still requires 12 identities and 72 exception executions plus compatibility gates. This prerequisite is not real guest exception acceptance.
- Continue on the explicitly approved existing master checkouts. Reviewed per-task commits are authorized; no branch, worktree, push, or merge.
- Source/test authors are FILE-READ-ONLY delegates. They return exact patches and must not execute commands, tests, tasks, or edit files. The controller owns execution and patch application.
- Production/test edits are restricted to `Qiling/qiling/os/windows/arm64ec.py` and `Qiling/tests/test_windows_arm64ec.py`. Preserve fixtures, DLLs, hives, caches, provenance, profiles, and task selections.
- Preserve Cortex-A72 and public timeout 300000000us, instruction count 10000000, initializer limit 30000000us, and child wall limit 600s. No guest PE may run natively on the host.
- Reuse `continue_context`, `HybridSuspension`, and existing `HandoffFrame` ownership. No independent mixed-stack ledger, native catch/destructor simulation, or guest API admission.
- Active `_call_frames`, pending initializer, or suspended initializer-handoff states remain unsupported and fail closed. Unstarted pending calls must remain unchanged. Their later ownership extension is mandatory before claiming general nested unwinding.

## Contract

Expose this coordinator method:

```python
def request_continue_context(
    self, record: HybridContextRecord, *, target_isa: str,
    expected_teb: int, retained_frames: tuple[HandoffFrame, ...]
) -> None: ...
```

Use an immutable `ContextContinuation` value and one optional private
`_continuation` slot. Store the same optional value as a trailing, defaulted
`HybridSuspension.continuation` field to preserve existing positional callers.
The record owns its bytes; the retained tuple keeps original frame identities.

The request method is valid only during a validated instruction callback:
`running` is true, `_pending` is present, and the active PC matches its address.
Validate all existing context/target/thread/frame rules without changing
`running` or temporarily clearing `_pending`. Factor only the running-state
gate needed to share the existing validator; direct stopped `continue_context`
must still reject running/pending instruction states. Reject failed/exited
state, any existing continuation, an already requested pause/exit/call, and the
unsupported ownership states above before mutation.

On acceptance, publish the request, set `stop_reason='continue'`, and stop the
active engine. Do not restore registers, prune frames, switch ISA, or enter an
engine in the callback. Failure to stop must not leave a newly published request
or altered stop reason. A request and `schedule_call` cannot both own one slice,
including the case where `request_stop` subsequently changes the stop reason.

`_drive` consumes a pending request when the prior result is `continue`, or
before its first slice when resuming a paused request. It clears the slot before
calling `continue_context`, then starts the restored PC with the same end address,
absolute deadline, and aggregate instruction counter. Revalidate at consumption:
changed live mappings, TEB, frames, or registers cannot borrow old validation.
If application fails, retain the pending request when rollback succeeds so the
stopped state remains inspectable. Preserve the primitive's rollback-poisoning
behavior if rollback fails. Never execute the target after a failure.

An explicit `request_stop` after queueing takes priority for that run: return
`pause` without applying the context. The next public `run` consumes the saved
request before guest execution, regardless of the old caller PC passed as begin.
`request_exit` takes priority over a continuation and discards it; an exited
process must not resume the target. An isolated `call` temporarily clears the
caller's pending request and restores it with its existing suspension, so the
callee cannot consume it. Suspension/resumption retain the same request and
handoff object identities, not equal-valued copied ownership records.

Count/deadline behavior must match the existing logical run. A transfer does not
reset counters or manufacture another budget. The target may remain restored
when the enclosing count is already exhausted, but it must not execute. Deadline
expiration must fail without running the target.

## Task 1: Queue And Consume At The Outer Driver

**Files:** Modify the coordinator and existing hybrid test module only.

**Consumes:** `HybridContextRecord`, `continue_context`, `suspend/resume_state`,
`_drive/_run_once`, `_coordinator_fixture`, `_extended_fixture`, `_budget_fixture`.

**Produces:** `ContextContinuation`, the optional suspension field, and the exact
`request_continue_context` interface above. No Windows hook or profile changes.

- [x] **Step 1: Add the smallest executable RED check.** Add a
  `HybridQueuedContinuationTests` class to the existing module. Start with one
  real-instruction test whose callback requests a valid same-ISA continuation.
  Assert that registers and frame identities remain unchanged until callback
  return, the skipped instruction has no effect, the target executes exactly
  once, and `_run_once` nesting never exceeds one.

```python
request = getattr(coordinator, 'request_continue_context', None)
self.assertTrue(callable(request))
request(record, target_isa='arm64ec', expected_teb=teb,
        retained_frames=retained)
self.assertEqual(coordinator.pc('arm64ec'), callback_pc)
```

- [x] **Step 2: Observe RED, then implement the queue boundary.** Run only the
  new class on Release. The expected failure is the missing request API, not a
  fixture/import failure. Return a separate production patch after the controller
  confirms RED. Immediately rerun the same check after applying it.

  The driver handles `RunResult.reason == 'continue'` after `_run_once` returns;
  it also consumes a suspended request before the first resumed slice. Use the
  contract above for the exact state transitions, without engine recursion.

- [x] **Step 3: Add focused lifecycle and negative coverage.** Use literal
  instruction bytes and independently checked register/event expectations for:
  both cross-ISA directions with valid handoff pruning, pause/resume and
  suspend/resume request identity, isolated call preservation, duplicate request
  and call conflicts in both orders, explicit exit, wrong callback state,
  unsupported active call/initializer state, stale target at consumption,
  application rollback, count exhaustion, and a deterministic deadline. Reuse
  existing helpers without inheriting unrelated TestCase methods. Run the new
  tests before any corresponding follow-up source edits, and rerun immediately.

- [x] **Step 4: Run the covering checks on both backends.** Select the new
  class, stopped-continuation class, record transfer/status/codec classes,
  existing context/coordinator/scheduled-call/run-budget classes. Assert actual
  local imports/native DLL paths and record real exits, methods, skips, timings,
  and source SHA/size/exact mtime. No heavy guest acceptance is represented here.

```powershell
& 'C:/Projekty/Arm64Emu/.venv/Scripts/python.exe' -m unittest -v `
  test_windows_arm64ec.HybridQueuedContinuationTests `
  test_windows_arm64ec.HybridContextContinuationTests `
  test_windows_arm64ec.HybridContextRecordTransferTests `
  test_windows_arm64ec.HybridContextStatusTests `
  test_windows_arm64ec.HybridContextRecordTests `
  test_windows_arm64ec.HybridContextTests `
  test_windows_arm64ec.HybridCoordinatorTests `
  test_windows_arm64ec.HybridScheduledCallTests `
  test_windows_arm64ec.HybridRunBudgetTests
```

  Run from Qiling/tests with local bindings and each matching Release/Debug DLL;
  restore environment and cwd afterward. Retain all private evidence.

- [x] **Step 5: Review and integrate.** Obtain task spec/quality review and one
  final bounded review with diffs and measured evidence. Apply any necessary
  corrections through the same author/RED/GREEN workflow. Commit only the two
  tested Qiling files, then this measured plan and its parent gitlink. Preserve
  tested file identity through integration.

After this task, continue with native dispatch/continuation ownership and the
first MD/Od/x64-exe-ec-dll exception slice. No routine approval pause is needed
inside the already approved Stage 3 design.