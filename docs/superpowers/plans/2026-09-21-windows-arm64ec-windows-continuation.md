# Windows ARM64EC Windows Continuation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development with FILE-READ-ONLY Explore / GPT-5.4 authors and controller relay.

**Goal:** Connect qualified NtContinue/ZwContinue calls to validated queued hybrid restoration without bypassing native exception dispatch or consolidation.

**Architecture:** The coordinator derives the target ISA and a unique retained prefix of its existing handoff frames, then reuses the tested continuation queue. Windows owns guest-pointer validation, API observers and policy admission. Native RtlRestoreContext and its consolidation callback keep executing; only the final continuation boundary is modeled.

**Tech Stack:** Existing immutable CONTEXT codec, queued/stopped transaction, Windows dispatcher and native observer records, real hybrid API fixtures.

## Status

- Windows continuation bridge implemented at the qualified NtContinue/ZwContinue boundary only.
- Task 1 reviewed commit: `fa8f226924aae9bb9f661fbf404616075daa94be`.
- Task 2 reviewed commit: `20685f6779e2b71d508639ce514ac39ffa5bd9fc`.
- Final bounded review completed with no findings.
- Verification: 228 test methods per backend; Release 28.521s, Debug 28.640s; actual exit 0; no skips.
- Immutable evidence unchanged: `189` canonical inputs and `7` participating source fingerprints. Read guards held during gating and were released afterward.
- Actual Nt/Zw API coverage now includes both caller/target ISAs, pointers, observers, error handling and legacy compatibility.
- There is still no real mixed C++ exception PE execution. The full `12` identities / `72` guest exception runs remain mandatory.
- Nonblocking carry-forward for eventual Stage3 review: M1 helper coupling and `4 mod 8` lookup coverage qualifications.

## Evidence

Read-only selected ntdll inspection established that NtContinue and ZwContinue
share one x64 export and one EC wrapper. The wrapper receives the0x4d0 EC context,
converts it to0x390 ARM64 and calls the lower service. RtlRestoreContext's native
helper processes special exception records, then calls this EC NtContinue wrapper
with TestAlert0. Intercept the qualified public wrapper, not the earlier native
restore/consolidation logic. NtContinueEx exists but is not part of this initial
two-name boundary unless a real selected workload demonstrates it is needed.

## Global Constraints

- Approved native-unwinding design and full12identity/72exception acceptance remain mandatory. No Python catches, destructor replay, handler substitution or second independent frame ledger.
- Current master checkouts and reviewed per-task commits only; no branches, worktrees, push or merge. Preserve all private evidence and failed runs.
- FILE-READ-ONLY Explore/GPT-5.4 authors return exact patches; controller alone edits, executes, tests and commits.
- Allowed files: `Qiling/qiling/os/windows/arm64ec.py`, `Qiling/qiling/os/windows/windows.py`, and existing `Qiling/tests/test_windows_arm64ec.py`. Existing Nt/ZwContinue prototypes already exist; do not rewrite their native ARM64 handlers.
- Preserve canonical guest/DLL/hive/manifest/cache/provenance inputs; no acquisition, rebuild, vendor patch or native host guest execution.
- Preserve Cortex-A72 and public300000000us/count10000000/initializer30000000us/child600s limits, full audits and required initializer/normal-exit oracles.
- Normal hybrid runtime profiles keep continuation hidden/unsupported; native ARM64 and ordinary x64 behavior remain unchanged. Explicit CALL overrides and Nt/Zw alias resolution retain precedence.
- Running engine callbacks never restore a context or recursively enter emulation. Existing scheduled-call/initializer/handoff restrictions stay fail-closed until their ownership is explicitly supported.
- An ambiguous or impossible retained frame prefix is rejected, never guessed. Context flags, metadata ownership, thread identity, stack geometry and atomic register/ISA/frame checks remain authoritative.

## Task 1: Coordinator Unwind Request

**Files:** coordinator and existing continuation tests.
**Consumes:** HybridContextRecord, existing `_validate_continue_context`,
`request_continue_context`, ContextContinuation, `_consume_continuation`.

Add this public request entry:

```python
def request_unwind_context(
    self, record: HybridContextRecord, *, expected_teb: int,
    on_applied: Optional[Callable[[], None]] = None
) -> None: ...
```

Append optional `on_applied` to ContextContinuation and the existing
`request_continue_context` keyword arguments, defaulting None. Reject a noncallable
non-None callback before publication. Existing callers remain unchanged.

The new entry requires a real running instruction callback. Decode the shared
PC slot through the x64-compatible record view and resolve its current range's
ISA. Require CONTROL before consuming PC. Test each current HandoffFrame prefix
by calling the existing full validator with `allow_running=True`; retain the
identical original objects. Exactly one candidate must validate. Zero candidates
or multiple candidates raise without publishing or mutating state. Reuse the
explicit queued method with that target ISA/prefix; no guessed PC subtraction.
Do not swallow unrelated exceptions while testing candidates. Invalid payload,
thread or execution-state errors should remain clear rather than being converted
into fabricated successful prefixes.

After `_consume_continuation` successfully applies its stopped transaction, invoke
`on_applied` once, while stopped and before any target instruction. Pause preserves
the request and callback; revalidation/application failure never invokes it.
Rollback poisoning never republishes it. If this post-commit notification itself
fails, latch failure, attempt to stop both engines and do not republish or execute
the target. It is a commit notification, not part of the context adapter's rollback
promise; callers must use it only for their own bounded cleanup.

- [x] **Step 1: Test request derivation and callback ordering.** Real bounded
  instruction callbacks, both target ISAs, retained/abandoned prefixes, unchanged
  queue/state on ambiguity or invalid inputs, exactly-once post-apply callback
  and no target execution after callback failure. Extend existing classes/helpers.

```python
coordinator.request_unwind_context(record, expected_teb=teb,
                                   on_applied=lambda: events.append('applied'))
```

- [x] **Step 2: Implement and immediately rerun focused tests.** Keep old
  explicit continuation behavior and run budgets unchanged. Add no new frame
  storage; candidate prefixes reference the current ledger only.
- [x] **Step 3: Cover both backends and task-review/commit.** Existing queued,
  stopped, context, scheduled-call and budget selections plus new tests, with
  actual backend identity and tested-source fingerprints.

## Task 2: Qualified Windows CONTEXT Boundary

**Files:** Windows owner and existing HybridApiTests/continuation tests.
**Consumes:** Task1 request API, existing Nt/Zw prototypes and override resolver,
native observer frames, exact selected-target policy predicate.

Add a separate two-name continuation target set and qualification method:

```python
def is_hybrid_continue_target(self, api_name, address: int) -> bool: ...
def _request_hybrid_continue_context(self, context_record: int, test_alert: int) -> None: ...
def _handle_hybrid_continue(self, address: int, api_name: str, prototype_hook) -> None: ...
```

Use the existing exact current ntdll export/body + live owner/active-ISA + enabled
runtime/exception predicate. Hybrid Nt/Zw prototypes become visible only under
that policy; do not hide native ARM64's existing prototypes or change default
ordinary x64 behavior. The dispatch special case routes a qualified hybrid call
to the new handler and retains the old native ARM64 handler otherwise.

The Windows pointer boundary requires a non-bool positive uint64,16byte alignment,
an entirely mapped/readable0x4d0 span without address wrap, and TestAlert0. Copy
the bytes into HybridContextRecord before queueing. Expected TEB comes from the
current Windows logical thread and is validated against both engine aliases by
the coordinator. Do not write guest arguments or context bytes as a side effect
of validation and do not perform restoration in this hook.

Resolve existing CALL/ENTER/EXIT overrides with Nt/Zw alias behavior. An explicit
CALL override executes as before. ENTER receives resolved raw pointer/boolean
parameters; redirection to another address is unsupported. An ENTER pause returns
without publishing a request. Parameter replacement may choose another validated
context; no successful continuation fabricates a normal API return or EXIT event.

Use Task1's post-apply notification to discard only native EXIT-observer records
for the current thread with stack positions abandoned by the restored SP, using
the existing `_discard_abandoned_native_frames` owner. Preserve older frames and
other threads' records. Do not prune before queue consumption or on rejected/
rolled-back requests. The nonreturning Nt/ZwContinue itself does not acquire a
normal-return observer frame.

- [x] **Step 1: Add Windows boundary RED coverage.** Pointer/type/alignment/
  span/TestAlert rejection, current TEB mismatch, policy/target/default behavior,
  explicit/alias overrides, ENTER pause/replacement, real nonrecursive queued
  restoration through both API names and caller/target ISAs. Genuine target
  instructions and normal end verify the effect, not a mocked request call.
- [x] **Step 2: Implement the bounded handler and rerun.** Preserve native
  restore/consolidation bodies. Atomic context/frame work stays coordinator-owned.
- [x] **Step 3: Cover observer cleanup and compatibility.** Older observer frames
  survive, abandoned frames prune only post-commit, other threads stay intact,
  no EXIT event for the nonreturning API, rollback does not prune, budgets persist.
  Both host backends and relevant native ARM64 continuation controls are required.
- [x] **Step 4: Task/final review and integration.** One final bounded review
  of the complete plan, scoped corrections if needed, tested-source/immutable-input
  evidence and reviewed commits. Carry known nonblocking M1/helper and4mod8lookup
  coverage qualifications to eventual Stage3 review.

Then run the first isolated MD/Od/x64-driver/EC-DLL exception workload. Keep actual
native throw/dispatch/handler/unwind/object-cleanup/normal-exit proof and all public
bounds. This continuation plan is not a replacement for that feasibility gate or
the final72guest exception executions.