# Windows ARM64EC Suspension Return State Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development with the approved FILE-READ-ONLY source/test author and controller relay workflow.

**Goal:** Preserve the coordinator's existing dispatch-return authorization across suspension and isolated guest calls before using those primitives for atomic exception continuation.

**Architecture:** Extend the existing `HybridSuspension` snapshot with its missing optional `DispatchReturn`. Capture/restore it in the same places as other caller-owned boundary state; do not add a ledger or change normal return validation.

**Tech Stack:** Existing Python/unittest, paired Unicorn engines, `HybridCoordinator`, synthetic coordinator/call fixtures.

## Status (2026-09-21)

Implemented and reviewed in Qiling `09edd243034c10bfe1cf2e763f0a265a655053cb`.
Three behavioral regressions reproduced four failures, then passed after the
minimal repair. The covering58methods passed on both verified local backends:
Release0.138s and Debug0.212s, actual exits0 and no skips. Task and final bounded
reviews found no issues; tested file hashes/sizes/exact mtimes were unchanged
through commit. This preserves existing return proof, not exception admission.

## Global Constraints

- Continue the approved Stage3 architecture on existing master checkouts with reviewed per-task commits. No branch/worktree/push/merge or unrelated cleanup.
- Source/test authors remain FILE-READ-ONLY Explore/GPT-5.4 delegates; controller applies exact patches and validates them.
- Only `Qiling/qiling/os/windows/arm64ec.py` and its existing `test_windows_arm64ec.py` change. Preserve all canonical fixtures, profiles, tasks and caches.
- Keep Cortex-A72 and all current budgets. This is a state-preservation repair, not exception admission or guest application acceptance.
- No new emulation recursion, independent frame ledger, fabricated return proof or relaxed stack/target validation. Existing proof is restored only to its original suspended caller.

## Local Evidence

`_dispatch_ret` creates a `DispatchReturn(target, stack)` when the just-returned
x64 continuation is ARM64EC code. `_return_to_continuation` consumes that proof.
`HybridSuspension` currently stores pair/flow/last_flow/api_return/calls but omits
dispatch_return. Thus clearing or replacing the proof during isolated execution
cannot be undone by `resume_state` or `_restore_caller`.

Hypothesis: including this existing proof in caller-owned suspension state lets
a valid boundary resume and prevents callee proof from leaking into its caller.
The discriminator is an actual validated dispatch-return boundary which fails
after suspend/clear/resume on old code, followed by the same check passing after
the state-preservation fix.

## Task 1: Preserve Dispatch Return State

**Files:** existing coordinator and hybrid test module only.
**Consumes:** `DispatchReturn`, `HybridSuspension`, `suspend`, `resume_state`,
`_prepare_call`, `_drive` caller-state construction and `_restore_caller`.
**Produces:** one optional trailing snapshot field, defaultNone for existing
constructor compatibility:

```python
dispatch_return: Optional[DispatchReturn] = None
```

- [x] **Step 1: Add behavioral tests first.** Extend existing coordinator and
  scheduled-call classes, reusing `_coordinator_fixture` and real helper/frame
  setup. Establish the proof with `_dispatch_ret` and validate the resulting
  return through `route_boundary`, not a test-only mock predicate.

```python
saved = coordinator.suspend()
coordinator._dispatch_return = None
coordinator.resume_state(saved)
coordinator.route_boundary(return_pc)
self.assertEqual(coordinator.thread.active_isa, 'arm64ec')
self.assertIsNone(coordinator._dispatch_return)
```

  Reuse an existing valid two-frame dispatch-return fixture for this snippet.
  Also exercise an isolated guest call: caller proof is absent while the callee
  runs, caller proof returns afterward, and a caller with no proof does not gain
  a callee-created proof. Cover both outside-loop and scheduled-call restoration
  paths and confirm pending-call order and old flow/API state are preserved.
- [x] **Step 2: Run the new focused tests RED.** Retain actual failures proving
  lost or leaked authorization, not import/setup errors. No source fix first.
- [x] **Step 3: Implement the minimal state transfer.** Add the trailing field;
  pass it from `suspend` and scheduled `caller_state` construction; restore it in
  `resume_state` and `_restore_caller`; clear it for `_prepare_call`'s isolated
  target after the original caller has been saved. Keep existing validation and
  ordinary instruction-based expiration rules unchanged.
- [x] **Step 4: Run focused then covering checks on both backends.** Select
  existing `HybridCoordinatorTests`, `HybridScheduledCallTests`,
  `HybridRunBudgetTests` and `HybridContextTests` with the new methods. Verify
  actual local imports/DLLs, process exits and no skips. Budgets and synthetic
  instruction fixtures remain unchanged.
- [x] **Step 5: Task and final bounded review, then commit/integrate.** Review
  exact changed paths and the proof's caller/callee ownership. Keep tested source
  hashes/sizes/exact mtimes stable through Qiling commit and parent gitlink update.

```powershell
& 'C:/Projekty/Arm64Emu/.venv/Scripts/python.exe' -m unittest -v `
  test_windows_arm64ec.HybridCoordinatorTests `
  test_windows_arm64ec.HybridScheduledCallTests `
  test_windows_arm64ec.HybridRunBudgetTests `
  test_windows_arm64ec.HybridContextTests
```

Run from `Qiling/tests` with local bindings and `LIBUNICORN_PATH=build/Release`
or `build/Debug`; restore environment/cwd after each check. This repair enables
neither NtContinue nor arbitrary cross-ISA jumps. Continue afterward with the
coordinator-owned context-continuation work; full native exception parity remains
the approved12identity/72execution obligation.