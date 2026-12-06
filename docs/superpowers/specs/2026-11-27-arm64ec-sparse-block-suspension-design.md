# ARM64EC Sparse Block Suspension Design

Date: 2026-11-27

Status: Approved architecture; implementation-ready design. Implementation is
not part of this document.

Measured status (Task 6 third run, 2026-12-06; rows, TSVC receipts and gate
evaluator all on Qiling `212a6c33`, Unicorn `9a7bab5c`): the 144-row exception
certification passed (72 scalar and 72 candidate rows, one controller session
per backend and mode, 72/72 exact pairs, every candidate row with a committed
witness of plan length 15 and zero private code callbacks while suspended). The
unprofiled paired TSVC gate passes every group on Release and Debug, graded
once as produced. Minimal controls (strict gain): `arm64ec-mt-precise` median
entered instructions per guest second 58,141 vs 40,471 (Release) and 38,611 vs
28,277 (Debug), candidate vs scalar, with 0.155 and 0.189 `emu_start` calls per
entered instruction against 1.0; `arm64ec-md-precise` 57,303 vs 40,344 and
38,355 vs 28,190. Full controls (no regression, at least 0.97 × scalar):
candidate/scalar 0.993 and 0.985 (Release mt/md), 1.004 and 0.988 (Debug mt/md).
Default enablement is recommended subject to a separate cutover review; scalar
remains the default in code. Evidence:
`docs/superpowers/evidence/arm64ec-native-suspension-summary.json`.

Previous measured status (Task 6 rerun, 2026-12-04; rows and TSVC receipts on Qiling
`12427396`, gate evaluator Qiling `6b8fbd6a`, Unicorn `92639223`): the 144-row
exception certification passed (72 scalar and 72 candidate rows, 72/72 exact
pairs, every candidate row with a committed witness of plan length 15 and zero
private code callbacks while suspended). The unprofiled paired TSVC gate passes
on Release and Debug after regrading the preserved receipts with the fixed
evaluator, which accepts one terminal `postcheck_timeout` at the configured
30 s deadline. The first grading had rejected four such receipts. The decision
group's median entered instructions per guest second were 58,209 vs 40,172
(Release) and 38,711 vs 28,048 (Debug), candidate vs scalar, with 0.155 and
0.190 `emu_start` calls per entered instruction against 1.0. Full-instrumentation
controls are 4–11% slower in candidate mode because every instruction falls
back. Default enablement is recommended subject to a separate cutover review;
scalar remains the default in code. That run was superseded after the Task 6E
review: the amended evaluator failed its full controls on
`throughput_no_regression` (0.889–0.955 × scalar). Evidence:
`docs/superpowers/evidence/arm64ec-native-suspension-summary.json`.

Previous measured status (Task 6, 2026-12-02): the 144-row exception certification
passed (72 scalar and 72 candidate rows, 72/72 exact pairs, every candidate
row with a committed witness of plan length 12–41 and zero private code
callbacks while suspended). The paired TSVC gate failed on Release and Debug:
every candidate plan in the TSVC guests fell back with `writable-exec`, so no
block was suspended and the candidate's median entered instructions per guest
second was lower than scalar (profiled measurement). Its summary is kept in
the `history` field of the evidence JSON.

Supersedes for implementation: the sparse-batch execution portions of
[2026-11-25-arm64ec-tsvc-throughput-design.md](./2026-11-25-arm64ec-tsvc-throughput-design.md).

## Intent

Remove ARM64EC's per-instruction Python crossing for eligible straight-line
blocks without duplicating Qiling policy or weakening exception, hook, memory,
context, timeout, admission, or certification semantics.

The approved architecture has five fixed parts:

1. Unicorn adds narrow per-hook suspend, resume, and query APIs. Suspension
   preserves the hook registration and native order.
2. Qiling owns a transactional, exact public-hook inventory. Private hook
   suspension is not a public-hook transaction.
3. Certification observation is split between stateful checkpoints at exact
   scalar callback addresses and a coordinator-private passive block witness.
4. A candidate publishes counters, flow, and success telemetry only after a
   clean `emu_start(A[0], A[n], count=n)` result and successful restoration.
5. Scalar remains the default. Candidate enablement requires 72 witnessed
   candidate rows, each bound to an exact scalar counterpart.

## Goals and non-goals

### Goals

- Remove the coordinator-private `UC_HOOK_CODE` Python callback only while an
  admitted block executes.
- Keep every public Qiling hook registration, callback, and ordering semantic
  exact.
- Make pre-entry fallback distinguishable from fatal post-entry failure.
- Make restoration mandatory and observable on every path.
- Produce evidence that cannot pass by silently executing the scalar path.

### Non-goals

- Moving `_run_once`, exception handling, scheduled calls, continuations,
  helpers, handoffs, or context ownership into Unicorn.
- Changing TSVC inputs, goldens, tolerances, sizes, timeouts, coverage
  exclusions, CPU models, fixtures, or admitted variants.
- Reconstructing public callbacks after a block or claiming block/public-hook
  equivalence.
- Accepting any successful prefix other than the entire clean plan.
- Replaying guest work after `emu_start` has been called.
- Enabling candidate mode by default in this change.

## Terms and invariants

- `I[0..n-1]` are the planned instructions, `A[i]` is the address of `I[i]`,
  and `A[n]` is the exclusive end.
- **Guest entry** occurs when the coordinator calls candidate `emu_start`.
  Everything before that call is pre-entry even if the private hook was
  temporarily suspended.
- **Clean engine result** means `emu_start(A[0], A[n], timeout=t, count=n)`
  returned normally, `UC_QUERY_TIMEOUT` is false, and the active PC is exactly
  `A[n]`.
- **Clean commit** additionally requires every postcondition and successful
  private-hook restoration. Until then, the engine result is provisional.
- **Public hook** means every hook registered through Qiling's public hook
  surface, including generic code, exact-address code, block, instruction,
  memory, invalid-memory, invalid-instruction, exception, interrupt, and fault
  hooks.
- **Private code hook** is the coordinator's per-instruction
  `UC_HOOK_CODE`. **Private block witness** is its passive `UC_HOOK_BLOCK`.
  Neither appears in the public inventory.
- A failed candidate never publishes a successful instruction prefix, flow
  update, clean-block counter, or candidate certification receipt. Diagnostic
  records may contain the plan length and observed PC, but must not label an
  entered or completed prefix.
- The public instruction counter continues to mean scalar instruction-entry
  count. Candidate mode advances it by exactly `n` only at clean commit.

## Architecture

The active raw Unicorn engine owns two coordinator-private hook handles for
its lifetime:

```text
private UC_HOOK_CODE   -- scalar boundary validation and accounting
private UC_HOOK_BLOCK  -- passive candidate witness
```

Candidate execution suspends only the active engine's private code handle.
The private block handle remains registered and active. Public handles are
never suspended, deleted, or reordered by candidate execution.

The first implementation admits a candidate only when the committed public
inventory proves that no public callback can occur in the block. It does not
attempt to emulate, defer, or replay public callbacks.

## Independent state machines

Hook lifecycle and run outcome are separate state. Combining them is
forbidden because a clean engine result can still fail restoration, and a
faulted run must still restore the hook.

### Hook lifecycle

Each engine has one lifecycle:

```text
ACTIVE
SUSPEND_REQUESTED
SUSPENDED
RESTORE_REQUESTED
FAILED
CLOSING
CLOSED
```

Normative transitions:

| From | Event | To | Required action |
| --- | --- | --- | --- |
| `ACTIVE` | candidate owns engine gate | `SUSPEND_REQUESTED` | Allocate a new per-engine suspension epoch and token. |
| `SUSPEND_REQUESTED` | `uc_hook_suspend` and query succeed | `SUSPENDED` | Record native acknowledgement before guest entry. |
| `SUSPEND_REQUESTED` | suspend fails and query proves active | `FAILED` | Do not enter guest code; poison candidate execution. The API contract guarantees the failed call made no state change. |
| `SUSPEND_REQUESTED` | suspend succeeded but query fails/disagrees | `RESTORE_REQUESTED` | Do not enter guest code; run best-effort verified restoration in the unconditional cleanup phase, and fail the run even if restoration succeeds. |
| `SUSPENDED` | pre-entry validation rejects plan | `RESTORE_REQUESTED` | Run unconditional restoration; scalar fallback is permitted only after verified `ACTIVE`. |
| `SUSPENDED` | return, timeout, postcheck timeout, fault, mutation, or postcheck failure | `RESTORE_REQUESTED` | Preserve the run outcome and run unconditional restoration. |
| `RESTORE_REQUESTED` | resume and query-active succeed | `ACTIVE` | Consume the token; a clean run may now commit. |
| `RESTORE_REQUESTED` | resume/query fails or disagrees | `FAILED` | Record restoration failure; no run result may commit. |
| `ACTIVE` | handoff | `ACTIVE` | Verify no live token before changing `active_isa`. |
| `ACTIVE` | close | `CLOSING` | Delete private hooks and close engines in existing ownership order. |
| `SUSPENDED` | handoff or close requested | `RESTORE_REQUESTED` | Stop, quiesce, restore, then continue the request. |
| `FAILED` | close | `CLOSING` | Best-effort cleanup; failure status remains authoritative. |
| `CLOSING` | resources released | `CLOSED` | Reject further hook lifecycle operations. |

There is no `SUSPENDED -> ACTIVE` shortcut. Resume verification always passes
through `RESTORE_REQUESTED`. Engine close reclaiming a suspended hook is not a
successful restoration and cannot make a candidate successful.

### Candidate run outcome

One attempt has an independent outcome:

```text
PLANNED
PREENTRY_FALLBACK
RUNNING
ENGINE_RETURNED
NATIVE_TIMEOUT
POSTCHECK_TIMEOUT
FAULT
MUTATION
POSTCHECK_FAILURE
CLEAN_READY
RESTORATION_FAILURE
COMMITTED
FATAL
```

Normative transitions:

```text
PLANNED -> PREENTRY_FALLBACK
  final validation rejects before candidate emu_start

PLANNED -> FATAL
  suspend/query fails or disagrees before candidate emu_start

PLANNED -> RUNNING
  immediately before candidate emu_start is called

RUNNING -> ENGINE_RETURNED
  emu_start returns without raising
RUNNING -> FAULT
  emu_start raises
RUNNING -> MUTATION
  a post-entry mutation is latched; emu_stop is requested

ENGINE_RETURNED -> NATIVE_TIMEOUT
  UC_QUERY_TIMEOUT is true
ENGINE_RETURNED -> POSTCHECK_FAILURE
  PC, witness, generation, count-budget, stop, or invariant check fails
ENGINE_RETURNED -> POSTCHECK_TIMEOUT
  engine result is otherwise clean but the scalar-equivalent deadline
  postcheck has expired
ENGINE_RETURNED -> MUTATION
  mutation provenance was latched after entry
ENGINE_RETURNED -> CLEAN_READY
  every postcheck succeeds

any suspended outcome -> RESTORATION_FAILURE
  the unconditional restoration phase fails; preserve the earlier outcome as
  primary detail

CLEAN_READY -> COMMITTED
  and only if lifecycle is verified ACTIVE

NATIVE_TIMEOUT | POSTCHECK_TIMEOUT | FAULT | MUTATION |
POSTCHECK_FAILURE -> FATAL
  after successful unconditional restoration
```

`PREENTRY_FALLBACK` is the only non-clean outcome allowed to continue scalar
in the same run. It requires proof that no guest instruction entered and that
the hook lifecycle is back at `ACTIVE`. Every outcome after `RUNNING` is fatal
for that process run. The guest work is neither replayed nor used to create a
success-shaped result.

### Required attempt ownership and finalization shape

The implementation uses one attempt record with independent error slots for
pre-entry/suspension, execution, postcheck, restoration, witness cleanup, and
finalization. No slot overwrites another. The following pseudocode is an
ownership shape, not permission to omit a phase:

```python
attempt = CandidateAttempt(plan)
token = None

try:
    try:
        prepare_disarmed_witness(attempt)
        token = suspend_private_code_hook(active_isa, active_engine)
        attempt.token = token

        if not final_preentry_validation(token, plan):
            attempt.outcome = PREENTRY_FALLBACK
        else:
            mark_running_and_arm_witness(attempt, token, plan)
            try:
                engine.emu_start(
                    A[0], A[n], timeout=native_timeout_us, count=n
                )
            except BaseException as error:
                attempt.errors.execution = error
                attempt.outcome = FAULT
            else:
                attempt.outcome = ENGINE_RETURNED
            finally:
                try:
                    attempt.observations = capture_postexecution_observations(
                        attempt, token, plan
                    )
                except BaseException as error:
                    attempt.errors.postcheck = error
                    if attempt.errors.execution is None:
                        attempt.outcome = POSTCHECK_FAILURE
                try:
                    attempt.witness_snapshot = snapshot_and_disarm_witness(
                        attempt, token
                    )
                except BaseException as error:
                    attempt.errors.cleanup.append(error)
                if (
                    attempt.errors.postcheck is None
                    and not attempt.errors.cleanup
                ):
                    try:
                        attempt.outcome = classify_postchecks(attempt)
                    except BaseException as error:
                        attempt.errors.postcheck = error
                        if attempt.errors.execution is None:
                            attempt.outcome = POSTCHECK_FAILURE
    except BaseException as error:
        attempt.errors.preentry = error
        attempt.outcome = FATAL
    finally:
        if attempt.witness_snapshot is None:
            try:
                attempt.witness_snapshot = snapshot_and_disarm_witness(
                    attempt, token
                )
            except BaseException as error:
                attempt.errors.cleanup.append(error)
        if token is not None:
            try:
                restore_and_verify(token)
            except BaseException as error:
                attempt.errors.restoration = error
        try:
            disarm_and_reset_witness(attempt)
        except BaseException as error:
            attempt.errors.cleanup.append(error)
finally:
    try:
        finalize_attempt_once(attempt)
    except BaseException as error:
        attempt.errors.finalize = error
        mark_uncommitted_fatal(attempt)

raise_required_attempt_error(attempt)
```

`capture_postexecution_observations` is attempted after every candidate
`emu_start` call, including an engine exception. Classification preserves an
execution error as `FAULT`; a concurrent observation or postcheck error is
recorded separately and cannot replace it. A postcheck/classification
exception cannot bypass restoration because restoration is in the independent
outer cleanup phase.

`finalize_attempt_once` is called from exactly one syntactic site and has an
attempt-local once guard. It either atomically commits a `CLEAN_READY` attempt
or selects its non-success disposition; it is never retried, including after
an exception. A finalization exception leaves all saved counters, flow, and
success telemetry unpublished, marks the attempt fatal through a no-throw
emergency path, and is recorded in the finalization slot.

Error reporting uses the precedence in **Error precedence** below. It retains
all occupied slots in the diagnostic envelope: the required primary error is
raised, while postcheck, restoration, witness-cleanup, and finalization errors
that did not win precedence are attached as secondary failures.

`suspend_private_code_hook` returns only an acknowledged token. If suspension
fails or acknowledgement is ambiguous, it performs the lifecycle transition
and any required best-effort restoration internally before raising a fatal
pre-entry error; candidate `emu_start` is never called.

The independent restoration phase runs whenever suspension was acknowledged,
including a pre-entry rejection, native timeout, postcheck timeout, engine
exception, mutation, postcheck exception, coordinator cancellation, handoff
request, and close request. Finalization commits only `CLEAN_READY` with no
restoration, witness-cleanup, or finalization error.

## Per-engine private hook ownership

### Token

A `BlockSuspensionToken` is immutable except for its lifecycle marker and
contains:

```text
isa
raw engine identity
private code hook handle
private block witness hook handle
suspension epoch
public hook generation snapshot
checkpoint generation snapshot
run-boundary generation snapshot
owning coordinator thread id
lifecycle: requested | suspended | restore-requested | consumed | failed
```

The identity key is exactly `(isa, raw engine identity, private code hook
handle)`. A token is valid for one engine and one suspension epoch. It cannot
be resumed through another engine, reused for another attempt, transferred
across an ISA handoff, or retained in `HybridSuspension`.

Each engine maintains an independent monotonically increasing suspension
epoch. This epoch is private lifecycle state; it is not the public hook
generation and never invalidates plans by itself. At most one unconsumed token
may exist for an engine. The inactive engine's private code hook remains
active.

### Private code and block hooks

- The code and block handles are installed once per engine during coordinator
  initialization and deleted only during close.
- Scalar dispatch requires code-hook lifecycle `ACTIVE`.
- Candidate dispatch requires code-hook lifecycle `SUSPENDED` and the same
  engine/ISA/token epoch as the attempt.
- The block witness first performs one atomic lookup for a matching candidate
  whose outcome is `RUNNING` and whose armed binding has the same engine, ISA,
  block handle, and suspension token. If there is no such binding, it returns
  immediately without appending, stopping, latching an error, or touching any
  attempt. Once matched, a wrong plan identity or out-of-plan block latches
  `POSTCHECK_FAILURE` on that attempt and calls `emu_stop`; it does not throw
  through Unicorn.
- No helper, scalar slice, callback, continuation, scheduled call, suspension
  snapshot, return to `_run_once`, or ISA handoff may occur with a live token.
- Close first prevents new attempts, requests `emu_stop` if needed, crosses
  the quiescence barrier, restores and verifies any live token, deletes both
  private handles, and then closes engines. A restoration failure remains
  fatal even though close continues best-effort.

## Unicorn per-hook API

### C API

```c
uc_err uc_hook_suspend(uc_engine *uc, uc_hook hook);
uc_err uc_hook_resume(uc_engine *uc, uc_hook hook);
uc_err uc_hook_is_suspended(uc_engine *uc, uc_hook hook, bool *suspended);
```

Semantics:

- A valid handle belongs to exactly one open `uc_engine`.
- `suspend` is idempotent for an already-suspended valid handle. `resume` is
  idempotent for an already-active valid handle.
- A null or closed engine, zero handle, deleted handle, or handle owned by a
  different engine returns `UC_ERR_HANDLE`. A null query output returns
  `UC_ERR_ARG`. No failure mutates hook state.
- Operations serialize with hook add/delete, callback claim/release,
  `uc_emu_start`, and `uc_close` under engine-owned synchronization. Concurrent
  close has one linearized winner: an operation completed before close is
  valid; an operation linearized after close begins returns `UC_ERR_HANDLE`.
- External-thread `suspend` first prevents new callback claims and then waits
  for already-claimed callbacks for that handle to leave. Successful return is
  therefore a quiescence point for that handle.
- Calling `suspend` from the currently executing callback of that same handle
  cannot wait for itself. It returns `UC_ERR_RESOURCE` without changing state.
  Resume/query from a callback remain nonblocking. Existing delayed
  self-deletion behavior is not changed by this API.
- A dispatcher that claimed a callback before external suspension may finish;
  `suspend` does not return until it does. A dispatcher that observes the
  suspended flag before claiming skips the callback, including its Python
  bridge and `user_data`.
- Suspension survives `uc_emu_start` calls until resume, delete, or close.
  Deleting a suspended handle is allowed under the normal deletion contract
  and invalidates it for later suspend/resume/query.
- Suspension changes no callback list position, callback pointer, range,
  `user_data`, or other hook.
- Suspension and resume do not flush, invalidate, split, regenerate, or reorder
  translation blocks. The suspended flag is checked at callback dispatch
  time, not compiled as a translation-time constant. Existing translated code
  therefore observes the current flag without cache mutation.

### Python binding

`Uc` exposes:

```python
uc.hook_suspend(handle: int) -> None
uc.hook_resume(handle: int) -> None
uc.hook_is_suspended(handle: int) -> bool
```

The binding retains the `Uc` owner while calling C, converts every non-OK
status to the existing typed `UcError`, and does not silently coerce foreign,
deleted, or closed handles. The methods are available from the supported
Python 3 surface and follow the package's existing compatibility export rules.

## Transactional Qiling public-hook inventory

### Committed model

`QlCoreHooks` owns a single monotonically increasing
`public_hook_generation`. It starts at zero and increments exactly once after
each successful public add, delete, or clear transaction. It never decreases,
wraps during process lifetime, or changes for:

- a failed or rolled-back public transaction;
- private code-hook suspend/resume/query;
- a private block witness event;
- checkpoint registration; or
- plan creation, rejection, or cache eviction.

The committed inventory has two exact views:

1. **Logical records**, in Qiling callback order: stable logical id, public
   hook kind and Unicorn mask, callback identity, `user_data` identity,
   canonical begin/end, exact address or exact address set, instruction subtype
   if any, logical insertion sequence, and deletion state.
2. **Native records**, in native registration order for every engine: ISA,
   raw engine identity, native handle, dispatcher kind, canonical begin/end,
   logical ids served by that dispatcher, native ordinal, and
   active/staged-nonclaimable/retire-pending state.

Logical exact-address records and their coalesced 64 KiB native dispatcher
regions are both represented. Inventory equality compares every field above;
a count or generation alone is insufficient.

### Mutation gate and transaction

Qiling does not assume or add a Unicorn "insert at position" API. Public
ordering is produced by rebuilding a canonical dispatcher set behind the
mutation gate; external transactions are quiescent throughout, while
same-thread transactions use the boundary overlay defined below:

1. Acquire the public-mutation gate. Snapshot the committed logical/native
   inventory and generation without publishing changes.
2. Apply the requested logical change to an unpublished desired inventory.
   Derive its complete canonical native dispatcher sequence. The permanent
   private hooks form fixed anchors installed before this public sequence;
   exact-address dispatchers precede the generic code dispatcher as required
   by current Qiling semantics.
3. Select the activation path. An external-thread transaction establishes
   quiescence on both engines: no public or private callback is in flight and
   no `emu_start` may begin until the transaction releases the gate. A
   same-emulation-thread transaction instead installs a boundary-local overlay,
   keeps the other engine quiescent, and prevents every next guest boundary;
   it does not wait for its own callback.
4. Register a complete **staged-nonclaimable** canonical native sequence on
   every engine in desired order. Native dispatch claim gates must skip these
   handles regardless of hook kind. Existing committed registrations remain
   the sole claimable sequence, so any staging failure deletes staged handles
   in reverse order and leaves the old logical/native inventory, dispatch
   order, and generation unchanged.
5. Validate the staged handles and their exact per-engine order against the
   desired inventory. The external path remains fully quiescent. On the
   same-thread path, the current guest boundary continues to claim and dispatch
   only the old sequence in its old order; neither the desired logical overlay
   nor staged native sequence is a dispatch view for that boundary.
6. Activate at the path's boundary:
   - Externally, do this while both engines remain quiescent.
   - On the emulation thread, defer it to the boundary epilogue, after the
     complete old-order callback chain has unwound.
   Under the claim gate, atomically move all old records from `active` to
   `retire-pending` and every staged record from `staged-nonclaimable` to
   `active`. No next guest boundary is admitted during retirement validation,
   so old and staged records cannot both be claimed. Delete and verify all
   retired native handles. On failure, make staged records non-claimable,
   retire them, rebuild and verify one complete snapshotted old canonical
   sequence, and keep the old logical inventory and generation. An external
   caller receives the mutation error; a same-thread deferred error is raised
   from the boundary epilogue before execution can continue. If exact rollback
   cannot be verified, poison the hook owner and coordinator.
7. After retirement succeeds, atomically publish the desired logical/native
   inventory and increment `public_hook_generation` exactly once. Only then
   may the gate admit the next guest boundary or return an external-thread
   public result. A callback-thread call may return its boundary-local result
   earlier, but the overlay remains pending and non-dispatchable until the
   epilogue completes activation, retirement verification, and publication.

Delete/clear uses the same full staged sequence, including an empty sequence.
Logical publication never precedes native success. Cached plans consume only
the committed snapshot. No algorithm claims to restore a native insert
position; canonical stage-and-swap establishes the new complete order.

### Candidate eligibility from public hooks

The first implementation has only one positive proof: the committed inventory
contains no callback-capable public record for candidate execution, except
exact-address code records that are kept outside the plan.

- Any public generic/ranged code hook, block hook, instruction hook, memory
  hook (valid or invalid), exception hook, interrupt hook, invalid-instruction
  hook, protection hook, unmapped hook, or other fault hook disables candidate
  execution for the entire run.
- A public exact-address code hook is permitted in the process, but every such
  address is an exact scalar boundary. A plan ends before the nearest exact
  address; that address executes through the normal scalar path.
- Coalesced exact-address native regions are not themselves public events.
  Eligibility uses their exact logical address sets, not their broad native
  begin/end ranges.
- No range-overlap heuristic, callback annotation, "read-only" claim, or benign
  hook name is a safety proof in version one. Supporting another public-hook
  class requires a separately reviewed exact algorithm and equivalence tests.

## Mutation synchronization and quiescence

The mutation gate protects public hooks, executable mappings/permissions/code
bytes, helper/sentinel/end boundaries, checkpoint inventory, and engine close.
It tracks `candidate_prepared`, `candidate_entered`, emulation thread id,
active token, in-flight callback counts, and mutation provenance.

### External-thread mutation

1. Latch provenance before changing any protected state.
2. Prevent a new candidate from entering and call `emu_stop` if an engine is
   running.
3. Wait until `emu_start` has returned, all callbacks are out, and any token
   has passed through verified restoration.
4. Perform the relevant public-hook or memory/boundary transaction. For a
   public-hook transaction, stage all replacement dispatchers as
   non-claimable, validate them, atomically retire the old sequence and
   activate the staged sequence, verify old-handle retirement, and only then
   publish the desired inventory while both engines remain quiescent. No
   old-order boundary is in progress.

If the mutation was latched before candidate guest entry, the attempt becomes
`PREENTRY_FALLBACK`; the mutation commits, generations advance, and the next
slice replans scalar. If latched after entry, the attempt becomes `MUTATION`
and is fatal after restoration. The mutation may complete after quiescence,
but it cannot turn that process run into a success.

### Engine-callback mutation

A callback already runs on the emulation thread and must never wait for its
own callback or `emu_start` to quiesce.

- In scalar mode, the old live-list order remains authoritative for the
  complete current guest boundary. A callback-thread transaction gates every
  next guest boundary and the other engine, then
  stages its canonical native sequence as non-claimable. Its boundary-local
  logical overlay is control metadata used to compose and validate mutations;
  the remainder of the current live-list dispatch does not observe it and
  completes solely on the old logical/native sequence in the old order. The
  mutation call returns without waiting for its own callback.
- After the entire current callback chain unwinds, the boundary epilogue
  atomically marks the old sequence `retire-pending` and the staged sequence
  `active`, then verifies old-handle retirement before publishing the desired
  inventory and advancing the generation. All of this completes before the
  gate admits the next guest boundary. Thus old and staged dispatchers are
  never simultaneously claimable, and no boundary mixes their orders.
  Staging or retirement failure discards the overlay/staged sequence, rebuilds
  and verifies the old canonical sequence, and raises the deferred mutation
  error before execution continues. Unverifiable rollback poisons execution.
  The gate prevents another thread from dispatching or observing an
  intermediate view.
- In candidate mode, public callbacks are excluded by admission and the
  private block witness is passive. If any callback nevertheless requests a
  protected mutation, Qiling latches `MUTATION`, calls `emu_stop`, rejects or
  defers the requested transaction until after callback return and
  restoration, and never waits on the same thread.
- Detecting such a candidate callback is itself a certification and process
  failure, even if the deferred mutation later succeeds.

Lock order is coordinator run gate, public-mutation gate, engine gate, then
hook-record lock. No code waits for quiescence while holding a lock needed by
callback exit or restoration.

## Sparse certification observers

Certification uses two APIs with different timing and powers. Neither is a
general replacement for public Qiling hooks.

### Stateful scalar checkpoints

```python
checkpoint_id = coordinator.add_certification_checkpoint(
    address: int,
    callback: Callable[[CertificationCheckpoint], None],
)
coordinator.remove_certification_checkpoint(checkpoint_id)
```

- Registration/removal is transactional under the mutation gate and advances
  a monotonic `checkpoint_generation` only on commit.
- Addresses are exact instruction-entry addresses. Every registered address is
  an exact scalar boundary and cannot be inside a plan.
- Timing is after normal scalar preflight/private boundary validation and
  before the instruction body. Ordering among checkpoints at the same address
  is registration order.
- A checkpoint may update harness-owned certification state and record
  architectural/coordinator state. It may not write guest memory/registers,
  change PC, stop/resume execution, register/delete hooks, schedule calls, or
  alter coordinator policy. A violation or callback exception fails the
  certification row through the scalar error path.
- Checkpoints run only in certification mode. Their event payload contains
  row id, checkpoint id, ISA, address, instruction size, scalar instruction
  count, flow snapshot, selected state digest, and sequence number.

### Passive native block witness

The coordinator-private `UC_HOOK_BLOCK` registration is the only observer
active inside a candidate plan. It is not a public `hook_block` and does not
invoke user or certification callbacks.

- Every engine has a fixed-capacity, preallocated 64-entry witness buffer and one
  atomic armed binding. The binding is either `DISARMED` or contains the exact
  attempt id, plan id, engine/ISA identities, block handle, and unconsumed
  suspension token for one `RUNNING` candidate. A valid straight-line plan has
  at most one block entry per instruction, so 64 entries cover the maximum
  plan. Writes never allocate, wrap, overwrite, or evict. The first excess
  event sets overflow and requests `emu_stop`.
- Attempt setup verifies `DISARMED`, clears the buffer and all
  overflow/mismatch bits, and installs no claimable binding. After suspension
  acknowledgement and final pre-entry validation, the coordinator atomically
  changes the attempt to `RUNNING` and arms its exact binding immediately
  before `emu_start`. Pre-entry rejection and suspension failure never arm.
- After every called `emu_start`, whether it returns or raises, the coordinator
  atomically disarms and takes one immutable snapshot before postcheck
  classification. The unconditional cleanup phase then verifies `DISARMED`
  and resets live storage. On a path that never entered, cleanup still takes a
  tagged immutable empty snapshot, disarms, and resets; that empty snapshot is
  diagnostic only and can never satisfy candidate evidence. Arm is explicitly
  skipped on every no-entry path. Snapshot, disarm, and reset are therefore
  defined on successful return, engine fault, native/postcheck timeout,
  mutation, cancellation, postcheck exception, restoration failure, close,
  and pre-entry fallback; cleanup failure is fatal and independently recorded.
- The callback begins with the atomic matching lookup described above. With no
  exact armed `RUNNING` binding it immediately no-ops. Consequently scalar
  blocks, the inactive engine, stale callbacks, completed attempts, and the
  interval between attempts cannot contaminate a witness. A matched callback
  may write only its bound buffer, and immutable snapshots carry the attempt
  id so they cannot be consumed by a later attempt.
- Timing is Unicorn's native block-entry dispatch, before that translation
  block's first instruction.
- The callback only appends to a bounded coordinator-owned witness buffer and
  may latch an out-of-plan bit plus `emu_stop`. It cannot mutate guest
  registers/memory, public hooks, PC, flow, counters, context, continuations,
  or plans.
- The payload is `(row_id, plan_id, suspension_epoch, isa, engine_identity,
  code_hook_handle, block_hook_handle, block_address, block_size,
  native_sequence)`.
- Postchecks derive `block_callback_count`, first/last native sequence, and
  containment from this buffer. Overflow, wrong engine/epoch, an empty witness
  for a committed block, or any block extent outside `[A[0], A[n])` is
  `POSTCHECK_FAILURE`.
- Only the immutable snapshot is read by postchecks. Live storage is reset
  after snapshot/disarm and before the next attempt. The witness never
  increments public instructions or emits a public block event.

Certification receipt fields include both checkpoint evidence and:

```text
row_id, pair_id, plan_id, plan_length, A[0], A[n], ISA,
engine identity, code handle, block handle, suspension epoch,
public/checkpoint/run-boundary generations,
native timeout argument, count argument,
observed PC, UC_QUERY_TIMEOUT,
block callback count and native sequence bounds,
all-blocks-contained,
private Python code callbacks while suspended,
restoration attempted/succeeded,
postcheck outcome, final disposition
```

A candidate witness is valid only when `plan_length >= 8`, `count_argument`
equals plan length, at least one contained native block event exists, private
Python code callbacks while suspended are zero, final PC is `A[n]`, timeout is
false, restoration succeeded before any later scalar callback, and final
disposition is `COMMITTED`.

## Plan admission, identity, and invalidation

### Admission

Planning occurs after the existing scalar preflight checks stop reason,
public `end`, remaining count, deadline, and `SharedMemory.before_resume()`.
An admitted immutable plan:

1. Contains 2 through 64 instructions and is capped to the remaining public
   count budget.
2. Starts at the active PC, remains in one current-ISA `CodeRange`, stays on
   one 4 KiB page, and ends at an instruction boundary.
3. Uses an executable, non-writable page with one owner and unchanged current
   permissions.
4. Stops before the current public `end`, every helper address, private return
   sentinel, range/page end, exact public hook, certification checkpoint,
   call, jump, architectural return, repeated x64 string instruction, or
   instruction that may write the active stack pointer.
5. Requires no pending stop, continuation, scheduled call, callback, helper
   service, handoff, close, dirty executable-page flush, or mutation.
6. Satisfies the conservative public-hook rule above on both engines.
7. Captures the exact instruction addresses, sizes, decoded identities,
   current source bytes, and current page permissions.

The control-transfer terminator, helper, sentinel, public `end`, exact hook,
and checkpoint are not included. They execute through scalar coordination.

### Identity

The plan/cache identity contains:

```text
ISA and raw engine identity
start PC and entry SP
range identity and range generation
mapping generation and per-page generation
page base, owner, current permissions, and current source-byte digest
decoded (address, size, identity, exact bytes) sequence
public hook generation and exact committed inventory digest
checkpoint generation and exact checkpoint-address digest
run-boundary generation and exact public-end/helper/sentinel digest
remaining count cap and plan end A[n]
```

`run_boundary_generation` increments transactionally whenever public `end`,
helper slots/addresses, or the private return sentinel changes. The generation
is separate from public hooks, checkpoints, and suspension epochs.

### Final pre-entry validation and invalidators

Immediately before suspension and again after suspension acknowledgement but
before guest entry, Qiling verifies every identity field plus active ISA,
engine, PC, SP, deadline, stop/continuation/call/close state, and mutation
provenance. The second check closes the suspension race. Any mismatch is a
pre-entry rejection; after verified restoration it may execute scalar.

The cache entry is invalidated by any committed public-hook or checkpoint
change; end/helper/sentinel change; range/owner change; map/protect/unmap;
host or guest write affecting the captured executable bytes; page dirtiness;
permission change; ISA/engine/handoff change; or decode/byte disagreement.
Lookup always rereads current bytes and permissions even if generations match.
Suspension epoch changes do not invalidate a plan, but a plan attempt records
the epoch that executed it.

## Candidate execution and commit

For a plan of length `n`, save the public instruction count, `_flow`,
`last_flow`, success telemetry, and all semantic coordinator state. Invoke
exactly:

```text
engine.emu_start(A[0], A[n], timeout=native_timeout_us, count=n)
```

No other candidate call shape is accepted. After return or exception, read PC
once, query timeout when possible, atomically snapshot/disarm the witness, and
snapshot protected generations. Capture and classification failures are
recorded independently. The separate restoration phase always follows, even
when observation, witness snapshot, or classification fails.

A clean commit requires all of the following:

1. `emu_start` returned without exception.
2. `UC_QUERY_TIMEOUT` is false.
3. Observed PC is exactly `A[n]`.
4. The call's count argument was exactly `n`; `n` did not exceed the saved
   remaining public budget.
5. The passive witness is present, contained, and tied to the token.
6. No private code callback occurred while suspended.
7. Public hook, checkpoint, run-boundary, range, mapping, page, bytes,
   permissions, owner, ISA, engine, and plan identities still match.
8. No stop, continuation, scheduled call, mutation, close, handoff, helper,
   reconciliation, or witness error is pending.
9. Public instructions, `_flow`, `last_flow`, and success telemetry still equal
   their saved pre-entry values.
10. The scalar-equivalent deadline postcheck succeeds.
11. Unconditional resume succeeds and query proves the private code hook
    active on the original engine/handle/epoch.

Only then, atomically:

```text
instructions = saved_instructions + n
_flow = FlowRecord for I[n-1]
last_flow = scalar-equivalent final flow description
clean-block success telemetry += one committed plan
candidate receipt disposition = COMMITTED
```

The architectural PC is never rewritten by reconciliation.

### Deadline behavior

- With no public deadline, `native_timeout_us` is `0`.
- With a deadline, compute the remaining ceiling microseconds immediately
  before final validation and pass it unchanged.
- A pre-entry expired deadline follows the existing scalar timeout path; no
  candidate enters.
- A true `UC_QUERY_TIMEOUT` after entry is `NATIVE_TIMEOUT`, fatal at the
  observed PC.
- If the native query is false and all other engine checks are clean but the
  scalar-equivalent post-instruction deadline check is expired, the outcome is
  `POSTCHECK_TIMEOUT`, fatal at `I[n-1]`.
- Neither timeout case advances counters or flow, emits success telemetry, or
  permits replay.

### Commit matrix

Failure telemetry is an immutable diagnostic envelope emitted after
restoration handling. It records plan length and observed state, never an
entered/completed prefix. Success telemetry is changed only by clean commit.

| Outcome before restoration | Restoration | Public instructions | `_flow` / `last_flow` | Success telemetry/receipt | Failure telemetry | Disposition |
| --- | --- | ---: | --- | --- | --- | --- |
| clean `A[n]`, count `n`, all postchecks | succeeds | saved + `n` | synthesize `I[n-1]` | commit once | none | `COMMITTED` |
| native timeout | succeeds | saved | saved | unchanged / none | timeout, observed PC, plan `n` | `FATAL` |
| postcheck timeout | succeeds | saved | saved | unchanged / none | postcheck timeout, `A[n]`, plan `n` | `FATAL` |
| engine fault | succeeds | saved | saved | unchanged / none | original exception and PC | `FATAL` |
| post-entry mutation | succeeds | saved | saved | unchanged / none | mutation provenance and PC | `FATAL` |
| any postcheck/witness mismatch | succeeds | saved | saved | unchanged / none | failed invariant and PC | `FATAL` |
| any of the above, including clean-ready | fails | saved | saved | unchanged / none | primary outcome plus restoration error | `RESTORATION_FAILURE` |
| pre-entry rejection | succeeds | saved | saved | unchanged / none | optional fallback reason only | `PREENTRY_FALLBACK` |

Guest architectural changes from a failed post-entry run are not rolled back.
The process is poisoned and terminates through the existing error path, so
saved coordinator counters/flow cannot be observed as a successful run.

### Error precedence

The attempt record preserves errors in independent slots and selects one
primary without deleting the others:

1. A pre-entry/suspension error is primary when guest entry never occurred.
2. After entry, an execution exception or already-latched mutation is primary.
   A native timeout or semantic postcheck outcome is primary when there is no
   execution/mutation error.
3. A postcheck capture/classification exception is primary only when no
   earlier required run error exists; otherwise it is secondary.
4. Restoration failure is primary only when no earlier required error exists.
   Otherwise the earlier error remains primary and restoration is attached as
   a secondary cleanup failure. In both cases the disposition is
   `RESTORATION_FAILURE`.
5. Witness disarm/reset cleanup and finalization failures are primary only
   when no earlier error exists. Otherwise each is retained as a secondary
   cleanup failure. Either makes the attempt fatal and prevents publication.

Finalize is attempted exactly once after execution/postcheck, witness cleanup,
and restoration have each had their independent opportunity to run. No
postcheck or finalization exception can skip restoration, and no cleanup
exception can replace the required primary engine, mutation, timeout, or
postcheck error. The diagnostic envelope records every occupied slot in phase
order. No error path returns
`RunResult(reason="end" | "count" | "pause")` or any other successful result.

## Certification evidence

### Exact 144-row binding

The gate contains 72 candidate executions and 72 scalar counterparts: exactly
144 evidence rows grouped into 72 immutable `pair_id` values. The approved
Release/Debug matrix contributes 36 candidate/scalar pairs per configuration.

Both rows in a pair bind exactly:

```text
pair_id and test row identity
repository revision and Qiling/Unicorn submodule revisions
build configuration and backend
binary and fixture hashes
CPU model and emulator configuration
input/case identity and timeout/count settings
expected event/checkpoint schema version
```

The scalar receipt hash is embedded in the candidate receipt, and the
candidate receipt hash is embedded in the pair manifest. Comparison requires
the exact 184-event exception log plus every existing exception, cache,
initializer, provenance, exit, context, and receipt predicate from the same
reviewed revision/build.

Every candidate row must contain at least one valid committed witness with
plan length at least eight. A scalar fallback, pre-entry-only attempt, missing
witness, zero committed candidate block, restoration failure, reconciliation
failure, or private code callback while suspended fails that pair. It cannot
be accepted as candidate evidence, replaced by a scalar result, or averaged
with passing rows. After a code/evidence fix, the affected reviewed evidence
set is regenerated with new pair identities; stale counterparts are not
reused.

### Test layers

**Unicorn C and Python**

- valid, idempotent, foreign, deleted, zero, and closed handle behavior;
- null output and exact error codes;
- external-thread callback quiescence and same-callback `UC_ERR_RESOURCE`;
- callback suppression across cached translation blocks and repeated starts;
- no hook reordering and no translation-cache flush/invalidation;
- add/delete/close races without use-after-free;
- Python typed error and lifetime parity.

**Qiling core hooks**

- exact logical/native inventory for every public hook kind on both engines;
- staged add/delete/clear commit, staging rollback, deletion rollback, and
  poison-on-unverifiable-rollback;
- monotonic generation only on commit;
- address-before-generic ordering, staged non-claimability, old-order completion
  of the current boundary, and epilogue activation before the next boundary;
- external-thread quiescent swap and same-thread overlay behavior without
  deadlock.

**ARM64EC coordinator**

- per-engine token identity, epoch, one-token rule, handoff and close;
- every lifecycle/outcome transition and unconditional restoration;
- pre-entry fallback versus fatal post-entry timeout, postcheck timeout, fault,
  mutation, witness error, and restoration failure;
- independent execution/postcheck/restoration/witness-cleanup/finalization
  failure injection, primary-error precedence, and exactly-once finalize;
- exact counter/flow/telemetry matrix;
- complete admission and invalidation inputs, including current bytes and
  permissions;
- exact scalar checkpoints; passive witness payload/timing/passivity; and
  bounded no-op/no-contamination behavior before, between, and after attempts;
- immediate scalar execution only after verified restoration.

**Certification and TSVC**

- exact 144-row pair binding and 72 witnessed candidate gate;
- rejection of fallback candidate rows and stale/mismatched counterparts;
- exact existing semantic receipts;
- only after certification, paired scalar/candidate full/minimal TSVC controls
  proving fewer Unicorn/Python entries, no completed-loop regression, and
  strict median entered-instruction throughput gain on both backends.

## Implementation decomposition

### Unicorn native core

- `Unicorn/include/unicorn/unicorn.h`: declare and document the three APIs and
  exact errors.
- `Unicorn/include/uc_priv.h`: add per-hook suspended/in-flight state and
  engine synchronization ownership without changing public `uc_hook`.
- `Unicorn/uc.c`: implement handle validation, suspend/resume/query,
  add/delete/close serialization, and quiescence.
- Native dispatch sites under `Unicorn/qemu/` and hook helpers: claim/release
  callbacks and skip suspended hooks at dispatch time without translating the
  flag into TBs.
- `Unicorn/tests/unit/`: add focused C lifecycle, dispatch, cache, and
  concurrency coverage.

### Unicorn Python binding

- `Unicorn/bindings/python/unicorn/unicorn_py3/unicorn.py`: bind signatures and
  add `Uc.hook_suspend`, `hook_resume`, and `hook_is_suspended`.
- Python compatibility exports under `Unicorn/bindings/python/unicorn/`: expose
  the methods through the package's supported surface.
- `Unicorn/bindings/python/tests/`: add parity, typed-error, cached-TB, and
  closed/foreign-handle tests.

### Qiling public hooks

- `Qiling/qiling/core_hooks.py`: replace eager generation/mutation with the
  mutation gate, committed logical/native inventory, canonical staged
  transactions, exact rollback, and committed generation.
- `Qiling/qiling/core_hooks_types.py`: add stable logical record/transaction
  types while retaining public `HookRet` behavior.
- Qiling core-hook tests: cover both-engine native records, all hook classes,
  stage/swap failure injection, canonical order, and callback-thread mutation.

### ARM64EC coordinator and certification

- `Qiling/qiling/os/windows/arm64ec.py`: add independent lifecycle/outcome
  types, per-engine private hook records/tokens, independent attempt phases
  with unconditional restoration and exactly-once finalization, quiescence
  integration, strict admission/postchecks, clean commit matrix, checkpoint
  inventory, and witness receipts.
- `Qiling/qiling/os/memory.py` and existing hybrid shared-memory ownership:
  connect map/protect/unmap/write barriers and generations without changing
  memory semantics.
- ARM64EC tests and matrix harness: add exact checkpoint registrations,
  passive-witness validation, failure injection, pair manifests, and the
  144-row evidence gate.

The implementation sequence is Unicorn native API and tests, Python binding,
Qiling transactional inventory, ARM64EC lifecycle/commit path, then
certification. Candidate mode cannot be enabled before all layers pass.

## Rollout and rollback

Scalar is the default in every build and remains the automatic choice when no
explicit private candidate switch is enabled. The switch is test-only through
the 72-row gate. A separate cutover review is required for any default change.

A pre-entry admission rejection may use scalar in the same run after verified
restoration. A post-entry failure never falls back in that run; it is fatal.
Rollback means disabling candidate mode for subsequent fresh runs, not
continuing or replaying a failed run. Disabling candidate mode does not require
removing Unicorn's generic suspend/resume API, which remains independently
tested.

No rollback changes timeouts, goldens, fixtures, accepted variants, CPU
models, source inputs, or coverage oracles.
