# ARM64EC TSVC Throughput Design Gate

Date: 2026-11-25

Status: Draft; approval required before implementation.

Parent baseline: `83df6f6cad1e01f2b5025e222a69a625e5949d46`

Qiling baseline: `f4cc6cfca1a7e4c4d5ae3470114049fe9fa5db17`

## Decision boundary

Task 4 confirmed G3: the ARM64EC coordinator crosses the Python/Unicorn
boundary once per guest instruction. This addendum selects a guarded,
block-granular `_run_once` design for a later implementation plan. It does not
implement that design or authorize an edit to Qiling or Unicorn.

This gate does not:

- change a TSVC timeout, golden, tolerance, coverage exclusion, measurement
  manifest, CPU model, fixture, or throughput target;
- admit a TSVC variant;
- claim that a block executor exists or that any throughput improvement has
  been measured;
- alter the Task 5 loader-owned WinAPI dispatch or its lifecycle;
- weaken ARM64EC exception, context, helper, return, hook, or ISA-boundary
  semantics.

Approval authorizes preparation of an implementation plan only. The
implementation must earn its own Release and Debug evidence.

## Exact G3 evidence

The committed evidence is
[`tsvc-task-4-profile-summary.json`](../evidence/tsvc-task-4-profile-summary.json),
whose LF-normalized committed blob has SHA-256
`8cad46f1467f3022e51a235de15d506ba75433ba201d77f6d087d1b65af23ea8`.
The measurements are diagnostic, not acceptance evidence. Each row below is a
separate 30-guest-second `arm64ec-mt-precise` run.

### Corrected minimal controls

| Backend | Loop prefix | `_run_once` | Unicorn `emu_start` | Unicorn Python code-hook bridge | ARM64EC decode | `hook_winapi` |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Release | `S000` | 1 call, 30.000029 s | 593,034 calls, 14.973633 s | 1,186,068 calls, 10.151326 s | 12,794 calls, 0.063299 s | 593,034 calls, 0.767107 s |
| Debug | none | 1 call, 30.000013 s | 470,957 calls, 17.163417 s | not retained in the representative top-function list | 9,644 calls, 0.048424 s | 470,957 calls, 0.643685 s |

These are cumulative profiler times and overlap; they must not be added into a
wall-time partition. The exact call counts establish the design input:
`_run_once` remains active for the whole guest interval and issues one
`emu_start` per current scalar iteration. Release completes one parsed loop and
Debug completes none.

### Corrected full and no-audit controls

| Backend / control | Instructions/s | `_run_once` | TSVC hook callbacks | Capstone decode | Direct Python CRT audit |
| --- | ---: | ---: | ---: | ---: | ---: |
| Release full | 1,566.381397 | 30.000757 s | 22.721018 s | 20.570585 s | 45,306,954 calls, 8.526 s |
| Release no-audit | 2,249.106801 | 30.000236 s | 23.422964 s | 20.981378 s | disabled |
| Debug full | 1,495.698947 | 30.000452 s | 22.063701 s | 20.173738 s | 44,612,284 calls, 8.506 s |
| Debug no-audit | 2,098.832631 | 30.000347 s | 22.537354 s | 20.360535 s | disabled |

The direct audit time includes its timer instrumentation, and runs with
different controls make different guest progress. It is not a substitution
estimate. `cProfile` cannot attribute trace callback bodies, so its
`python_crt_audit` category is explicitly unavailable.

Task 4 did not separately instrument boundary routing, helper servicing,
return-sentinel checks, or exception/context continuations. Their individual
call counts and cumulative times are therefore **not available** and this
design does not invent a distribution for them. The minimal profiles show that
Python decode is small in the observed steady-state slice while Unicorn entry
and code-hook bridge time are material. Full profiles show that TSVC
instrumentation and decode dominate their own control. The selected design
must improve the coordinator boundary without treating diagnostic overlay
cost as emulator behavior.

Task 5 subsequently replaced process-wide native WinAPI dispatch with
loader-owned exact logical hooks, coalesced into 64 KiB Unicorn registrations.
Its Qiling commits do not modify `HybridCoordinator._run_once`; G3 therefore
remains the applicable ARM64EC design input. Task 5 callback ordering,
filtering, publication, unload, and rollback behavior is an invariant, not a
second optimization opportunity in this task.

## Current scalar `_run_once` contract

The current loop in `Qiling/qiling/os/windows/arm64ec.py` is deliberately
instruction-granular. A later block path must preserve these observable
invariants:

1. **One logical run.** `run()` owns one absolute deadline and one instruction
   budget across initializers, scheduled guest calls, continuations, and ISA
   handoffs. `_drive()` serializes those segments; only one engine slice is
   active.
2. **Ordered preflight.** At each boundary, the loop observes the active PC,
   returns a pending stop reason, recognizes `end`, enforces `count`, computes
   remaining time, and calls `SharedMemory.before_resume()` before routing or
   execution.
3. **Coordinator addresses are not guest code.** An ARM64EC helper is serviced
   in Python before range lookup. The private return sentinel is recognized as
   `end`; it is never executed as guest bytes.
4. **Exact ISA ownership.** A PC owned by the other ISA is routed before
   execution. x64-to-ARM64EC entry and ARM64EC-to-x64 exit require validated
   flow, stack phase, return slot, checked metadata, and a captured context.
5. **Decode before execute.** The current owner supplies exactly one decoded
   instruction. ARM64EC requires four-byte alignment and range containment;
   x64 requires a complete instruction within its range. ARM64EC cached decode
   is accepted only while the current four bytes still match.
6. **Validated callback boundary.** `_pending` names the decoded instruction
   about to run. The private `UC_HOOK_CODE` callback rejects a foreign engine or
   an address different from `_pending`, increments the instruction count, and
   records the instruction's ISA, address, size, stack, flow category, and
   target.
7. **One-instruction engine slice.** Unicorn receives
   `emu_start(address, address + size, count=1)`. Ordinary instructions do not
   arm the native timeout; validated repeated x64 string instructions retain
   the native watchdog and prove one body iteration from register deltas.
8. **Exact stop accounting.** After Unicorn returns, the coordinator
   distinguishes a self-targeting control transfer, a validated repeated-string
   iteration, a callback-requested stop, and an unhandled stall. It restores
   the previous flow record when the engine returns stalled without a validated
   iteration. The instruction counter records entry through the private code
   hook before the guest instruction body executes.
9. **Failure is fatal.** An unexpected exception latches `failed`, stops both
   engines, and is re-raised. The loop never retries an instruction after
   possible guest side effects.
10. **Continuation is out-of-slice.** A context request is valid only at the
    active pending instruction and current PC, queues one continuation, stops
    the engine, and is consumed only after `_pending` is clear and the engine
    slice is inactive.

These are semantic requirements. An implementation may replace the private
single-instruction bookkeeping only if tests prove the same boundary,
accounting, ordering, and failure behavior.

## Terminology

- **Instruction boundary** is the point immediately before an instruction
  body. The current private `UC_HOOK_CODE` callback observes this point.
- **Entered** means that the scalar private code hook would have accepted and
  counted that instruction. Entered does not imply that the body completed.
- **Completed** means that Unicorn reached the next planned instruction
  boundary after applying the instruction's architectural effects. Completed
  is new diagnostic bookkeeping; it does not replace the public
  `instructions` counter, which remains an entered count.
- **`ret` instruction** means an x64 or ARM64EC architectural return decoded by
  Capstone. **`dispatch_ret` helper** means the process-local ARM64EC helper
  that transfers a recorded entry frame back to x64. **Return sentinel** means
  the private non-guest address used as the `end` of a coordinator-owned guest
  call. None of these terms is interchangeable.
- **Fault boundary** is the entered instruction whose body raises `UcError` or
  another engine execution exception. A public interrupt, invalid-instruction,
  protection, or unmapped-memory callback is a **public exception hook** in
  this document even when Unicorn exposes it as an interrupt or memory hook.
- **Scalar compatibility guard** means that `_run_once` uses the existing
  one-instruction path before a callback-sensitive instruction. It is not a
  block that happens to have length one.

## Boundary and continuation handling

### Helpers, return sentinel, and ISA transitions

A block is eligible only inside one executable range owned by the current ISA.
Planning stops **before**:

- every coordinator helper address;
- the private return sentinel and the public `end`;
- the end of the current `CodeRange`;
- an instruction whose control-flow category is call, return, or jump;
- an unvalidated x64 repeated-string instruction;
- a page or hook condition that requires scalar fallback.

The scalar path executes the control-transfer terminator. The next outer-loop
boundary then performs existing helper service, `end` recognition, or
`route_boundary()` handling. This keeps all stack, entry-thunk, `HandoffFrame`,
modeled API return, `DispatchReturn`, fast-forward, overlay-copy, and rollback
checks in their current owners. No block spans an ISA transition.

Helper slots remain transactionally patched to the process-local helper page.
`service_helper()` remains atomic from the coordinator's perspective and
clears `_flow` exactly as today. Guest calls still require the explicit private
sentinel, and a successful call still returns a real value only after an `end`
result at that exact sentinel.

### Exceptions and context continuation

The first implementation does not execute a context-sensitive callback inside
a multi-instruction block. Every exact address that can schedule a call,
request pause/exit, or request continue/unwind is a plan terminator and runs
through the scalar compatibility guard. Any overlapping generic code,
memory/fault, invalid-instruction, interrupt, or public block hook disables
block execution for the affected run as specified below.

Consequently, `request_continue_context()` and `request_unwind_context()` see
the current `_pending` scalar instruction and retain their existing checks:

- the request occurs while the correct engine is running at a decoded,
  executable instruction boundary;
- `schedule_call()` and continuation requests reject an already-owned
  boundary: a scheduled call rejects an existing stop reason or queued
  continuation, and a continuation rejects an existing stop reason or queued
  continuation;
- `request_stop()` and `request_exit()` do not perform that ownership check:
  each overwrites the current stop reason, and `request_exit()` additionally
  clears any queued continuation before setting `exit`;
- TEB identity, stack bounds/alignment, context groups, target ISA and PC,
  retained `HandoffFrame` prefix, and executable target validation are
  unchanged;
- the engine stops before the requested target instruction executes;
- the scalar private hook has already counted the boundary and recorded flow;
- `_pending` is clear before `_consume_continuation()` restores the context and
  invokes `on_applied`;
- continuation rollback and callback failure poison the coordinator exactly as
  today.

Suspension is allowed only after an engine slice has stopped. A
`HybridSuspension` must never contain an active block plan or cursor. Scheduled
calls, initializers, pauses, count exhaustion, and exception unwinds resume
through the same `_drive()` state machine as the scalar path.

### Hook semantics

Public hook behavior is part of correctness:

- Qiling instruction, address, block, memory, exception, and exit hooks retain
  callback count, address, size, ordering, `user_data`, stop, and exception
  behavior.
- Task 5 exact-address filtering and address-before-generic ordering remain
  unchanged, including coalesced 64 KiB engine registrations.
- A hook that calls `emu_stop`, schedules a guest call, requests context
  continuation, requests exit, raises, or writes executable memory takes
  effect at the same guest boundary as the scalar path.
- The private coordinator validation hook is not a public event and may be
  replaced for an eligible block. Public events may not be dropped or
  coalesced to obtain speed.

The first implementation enforces those semantics by eligibility, not by
reconstructing public callbacks:

- an overlapping public generic code hook makes the span scalar;
- any public block hook makes the whole run scalar, because a different
  `emu_start` end/count can split Unicorn translation blocks and change public
  block-hook address, size, and count;
- any public benign-memory, fault/protection/unmapped-memory, interrupt, or
  invalid-instruction hook makes the whole run scalar;
- exact address hooks are allowed in the process, but planning stops before the
  nearest registered exact address; Task 5's empty coalesced-region callback is
  not itself a public event;
- hook registration, deletion, or clearing changes a monotonic hook generation
  and invalidates every plan built under an older generation.

Instrumented TSVC controls are therefore allowed to remain scalar. Supporting
public hooks inside a block is a later design amendment, not an implementation
detail.

Executable pages that are writable are also ineligible. This preserves
`SharedMemory.before_resume()` and translation-cache invalidation behavior for
self-modifying code. Host or guest writes that can affect a planned span force
the next slice through scalar revalidation; a block is never replayed after it
starts.

## Normative block contract

### Plan eligibility and shape

Planning occurs only after the current scalar preflight has checked
`stop_reason`, `end`, `count`, deadline, and `SharedMemory.before_resume()`.
An immutable plan contains two through 64 instructions and:

1. remains within one current-ISA `CodeRange` and one 4 KiB executable page;
2. uses pages that are executable and not writable;
3. stops before a helper, return sentinel, public `end`, exact address hook,
   range/page end, call, jump, `ret` instruction, any repeated x64 string
   instruction, or an instruction Capstone reports can write the active ISA's
   stack pointer;
4. records the source bytes, decoded address/size sequence, owner and ISA,
   entry stack pointer, range generation, hook generation, and executable-page
   generation;
5. is capped to the remaining public instruction budget; fewer than two
   eligible instructions use the scalar path.

The stack-pointer exclusion makes every planned instruction's entry stack
equal to the recorded plan stack, so a scalar-equivalent `FlowRecord` can be
constructed without guessing. The control-transfer exclusion keeps
`category`, `target`, and `self_target` equal to `None`, `None`, and `False`.

Immediately before `emu_start`, all generations, bytes, permissions, owner,
active ISA, PC, stack, stop/continuation state, and remaining count are checked
again. A mismatch discards the plan and falls back before any guest instruction
enters.

### Private block guard and public block-hook equivalence

The candidate replaces the private per-instruction code hook only while a plan
is active. A private `UC_HOOK_BLOCK` guard:

- accepts callbacks only from the active engine;
- requires every reported translation-block start and extent to be contained
  in the immutable plan;
- records the plan identifier and native translation-block callback count;
- never publishes a Qiling block event and never increments `instructions`;
- requests an immediate stop on an out-of-plan callback.

Unicorn may report more than one private translation block inside one plan;
that does not change reconciliation. Because any public block hook forces
scalar execution, public block callback count/address/size remain exactly the
current behavior. There is no claimed equivalence between a planned block and
a Unicorn translation block.

### Entered/completed reconciliation

For plan instructions `I[0..n-1]`, let `A[i]` be each instruction address and
`A[n]` the exclusive plan end. Save the pre-block `instructions`, `_flow`, and
`last_flow`. Invoke exactly:

```text
engine.emu_start(A[0], A[n], timeout=native_timeout_us, count=n)
```

After return or `Exception`, read the active engine PC once and require it to
equal one `A[k]`. Reconciliation uses the stop source, not a PC-only guess:

| Outcome | Entered prefix | Completed prefix | Scalar-equivalent flow |
| --- | ---: | ---: | --- |
| Clean return at `A[n]` | `n` | `n` | `I[n-1]` |
| Native timeout at `A[k]` | `k` | `k` | `I[k-1]`, or saved flow when `k=0` |
| Engine fault/`UcError` at `A[k]` | `k+1` | `k` | faulting `I[k]` |
| Mutation stop at `A[k+1]` | `k+1` | `k+1` | `I[k]` |
| Mutation stop at `A[k]` during `I[k]` | `k+1` | `k` | `I[k]`; fatal, never replayed |

`instructions` becomes the saved count plus the entered prefix. `_flow` and
`last_flow` become the row's last entered instruction record; a zero prefix
restores both saved values. The architectural PC is never written by
reconciliation. Completed count is telemetry only.

A clean return at an interior boundary, a PC outside the plan, an unexpected
stop reason, a private block callback outside the plan, or contradictory
timeout/fault/mutation provenance is a reconciliation failure. It records the
plan, PC, outcome, entered/completed prefixes, and original exception, poisons
the coordinator, and never retries or scalar-replays the block.

This table preserves the current pre-body instruction count. In particular, a
faulting instruction is counted and recorded even though it did not complete.

### Deadline and native timeout

An ordinary multi-instruction block never uses the scalar path's
`native_timeout=0` rule:

- with no public deadline, `native_timeout_us` is exactly `0`;
- with a deadline, `_remaining()` is called immediately before the final plan
  validation and its ceiling-microsecond result is passed unchanged as
  `native_timeout_us`;
- `count` is the exact plan length, already capped to the remaining public
  count budget;
- after return, reconciliation occurs before checking `UC_QUERY_TIMEOUT`;
- a true timeout query must use the timeout row above and then raise
  `TimeoutError` at `A[k-1]` when `k>0`, otherwise at `A[0]`, matching the
  scalar post-instruction deadline check's provenance;
- after a clean return with a false timeout query, the clock is checked at
  `A[n-1]` exactly as the scalar post-instruction check would be;
- a false timeout query with an already expired deadline is a
  `postcheck-timeout`: all `n` instructions remain entered/completed and
  `TimeoutError` is raised at `A[n-1]`; it is not rounded to an interior
  prefix.

The candidate therefore arms a native watchdog for every deadline-bounded
block and has no intentional block-level deadline overshoot. Unicorn may
finish the instruction active when its timer fires; the entered/completed
table is authoritative, no subsequent instruction may enter, and observed
host timer latency is recorded. A non-boundary timeout PC is fatal rather than
rounded to a prefix.

### Stop and hook ownership

Current scalar ownership is retained explicitly:

| Request source | Current scalar effect | Block rule |
| --- | --- | --- |
| `schedule_call()` from address/generic code policy | rejects an existing stop reason or continuation; otherwise sets `stop_reason='call'`; `count=1` permits the current body, then no next instruction enters | callback address is scalar |
| `request_continue_context()` / unwind | rejects an existing stop reason or continuation; otherwise validates `_pending`, queues continuation, sets `continue`, and calls `emu_stop` before the body | callback address is scalar |
| `request_stop()` | overwrites any current stop reason with `pause`, does not clear a queued continuation, and calls `emu_stop`; the private hook already counted the boundary | callback address is scalar |
| `request_exit()` | records status, clears a queued continuation, overwrites any current stop reason with `exit`, and calls `emu_stop`; the private hook already counted the boundary | callback address is scalar |
| public address then generic code hooks | address hooks retain Task 5 precedence; live-list removal/addition keeps current Qiling behavior | exact address and every overlapping generic range are scalar |
| public memory or exception hook | may handle, stop, raise, or change PC during the body/fault | entire run is scalar |

Thus a callback can never leave a multi-instruction block running: callbacks
that own stop/continuation are reached only in a one-instruction scalar slice.
Hook removal or registration inside such a callback retains the current
live-list semantics for the rest of that same boundary. The incremented hook
generation applies before the next plan lookup. No block implementation may
snapshot a hook list and thereby resurrect a removed hook or defer a newly
registered exact boundary.

The block design preserves this order-dependent scalar behavior exactly,
including stop/exit overwrites and exit cancellation of a continuation. It
does not normalize the requests to single-owner semantics. Any proposal to
reject those overwrites, remove a queued call after an overwrite, or otherwise
change compound-stop behavior requires separately approved semantic-change
tests and review outside this throughput design.

Hook add/delete/clear also has an active-block mutation barrier. It increments
the hook generation and requests `emu_stop` before changing engine
registrations. Because eligible blocks contain no public callback that can
mutate hooks, reaching this barrier is an external or coordinator mutation:
the current block is invalidated, a clean next-boundary stop falls back on the
next slice, and a current-boundary/ambiguous stop is fatal without replay.

### Executable-memory synchronization

The implementation adds monotonic memory generation, without changing guest
memory semantics:

- successful `map`, `protect`, and `unmap` increment a mapping generation and
  the generations of affected pages;
- every host `SharedMemory.write` and private guest-write notification that
  overlaps an executable page increments that page's generation before the
  mutation;
- a failed mutation still invalidates the old plan; existing
  `SharedMemory.failed` behavior remains authoritative;
- `before_resume()` continues to remove both engines' translation caches for
  every dirty executable page before scalar or block execution resumes.

If a host write, protection change, unmap, or executable guest write is
reported while a plan is active, the mutation barrier first marks the plan
aborted and calls `emu_stop` on the active engine, then allows the existing
memory operation to proceed. No next guest instruction may enter. A stop at a
clean next boundary uses the mutation-completed row and the next slice is
scalar after `before_resume()`; a stop at the current boundary uses the fatal
mutation-partial row and is never replayed. Unmapping the current PC or making
it non-executable cannot fall back; the resulting execution/memory failure is
propagated with the mutation provenance.

The first implementation's public-hook eligibility means a user callback that
can synchronously call `ql.mem.write/protect/unmap` already runs scalar. The
barrier covers coordinator/loader callbacks, private executable-write
notifications, and unexpected mutation; it is not permission to run arbitrary
public memory callbacks in a block.

### Faults and exception cleanup

With public exception hooks absent by eligibility, an engine fault uses the
fault row, preserves the original `Exception` as failure provenance, and
passes it to the existing `_run_once` exception path. The candidate must record
exception type/message, active ISA, fault PC, plan id, instruction index,
entered/completed prefixes, and cleanup outcome before clearing its private
cursor in `finally`.

Current `_run_once` catches `Exception`, assigns `failed`, and iterates the
engines, calling `emu_stop()` without guarding each cleanup call, before
re-raising. A cleanup exception can therefore mask the propagated exception
while `failed` still names the original. If the first `emu_stop()` raises,
iteration aborts and the second engine is not attempted. A `BaseException`
bypasses that handler and only executes the `running=False` `finally`. The
throughput implementation must not silently change any of these behaviors.
Its private plan/cursor is cleared in `finally`, while failure latching and
engine cleanup continue through the existing handler.

Changing the handler to catch `BaseException`, suppress cleanup failures, or
preserve a different primary exception would be a separate semantic fix with
focused scalar tests, separate review, and a separate commit. It is not part
of this design approval.

## Plan-cache lifecycle

Plans are process-local immutable entries in a distinct bounded LRU with a
maximum of 8,192 entries. The key is:

```text
(active ISA, start PC, CodeRange identity, range generation,
 hook generation, executable-page generation)
```

The value contains the exact source bytes, decoded instructions, entry stack,
permissions, owner, end, and scalar fallback boundary. Lookup rechecks all key
fields and bytes. Stale entries are removed, not repaired.

Image/range registration or removal, helper-base assignment/release, hook
add/delete/clear, executable map/protect/unmap/write, coordinator failure, and
`close()` invalidate affected entries or clear the cache. A suspension stores
neither plans nor cache entries. Resume and context continuation perform a
fresh lookup under current generations. Cache hits may change planning cost
only; they cannot change eligibility or reconciliation.

## Diagnostic telemetry contract

Candidate and scalar comparison receipts add `arm64ec_blocks` with schema 1:

```json
{
  "schema": 1,
  "mode": "scalar|candidate",
  "entered_instructions": 0,
  "completed_instructions": 0,
  "scalar_instructions_entered": 0,
  "scalar_instructions_completed": 0,
  "block_instructions_entered": 0,
  "block_instructions_completed": 0,
  "emu_start_calls": {"total": 0, "scalar": 0, "block": 0},
  "plans": {"built": 0, "cache_hits": 0, "invalidated": 0, "evicted": 0},
  "private_block_callbacks": 0,
  "partial_blocks": 0,
  "reconciliation_failures": 0,
  "fallback_reasons": {},
  "stop_outcomes": {},
  "maximum_block_length": 0,
  "host_timeout_latency_ns": 0,
  "last_partial": null
}
```

All counters are nonnegative integers. `fallback_reasons` contains every
defined reason (`short`, `count`, `helper`, `end`, `range`, `page`,
`control-flow`, `repeat`, `stack-write`, `writable-exec`, `exact-address`,
`generic-code-hook`, `public-block-hook`, `public-memory-hook`,
`public-exception-hook`, `generation`, `bytes`, `mutation`) with zero values
included. `stop_outcomes` likewise includes `clean`, `count`, `timeout`,
`postcheck-timeout`, `fault`, `mutation-complete`, `mutation-partial`, and
`unexpected`.

The following equalities are required:

```text
entered_instructions =
  scalar_instructions_entered + block_instructions_entered
completed_instructions =
  scalar_instructions_completed + block_instructions_completed
emu_start_calls.total = emu_start_calls.scalar + emu_start_calls.block
```

`last_partial` is `null` unless the run has a timeout, fault, mutation stop, or
reconciliation failure. Otherwise it is an exact object with `outcome`,
`exception_type`, `exception_message`, `cleanup_exception_type`,
`cleanup_exception_message`, `isa`, `pc`, `plan_id`, `instruction_index`,
`entered_prefix`, `completed_prefix`, `cleanup_stop_attempted_isas`,
`cleanup_stop_completed_isas`, and `propagated_exception_source`; nullable
exception fields remain present. The ordered attempted list appends an ISA
immediately before its `emu_stop()` call and the completed list appends it only
after a normal return. If the first cleanup `emu_stop()` raises, its exception
is recorded as the masking cleanup exception,
`propagated_exception_source` is `cleanup`, and neither list implies that the
second engine was attempted. If cleanup completes and the original exception
is re-raised, the source is `original`. This is diagnostic provenance and does
not replace the coordinator's existing `failed` object.

The enclosing profile receipt retains source revision/hashes, backend,
variant, control, instrumentation switches, guest seconds, wall seconds,
loop/output prefix, stop reason/PC, existing hook counters and cProfile
categories. It derives
`entered_instructions_per_guest_second` from the telemetry entered count even
when the public TSVC instruction hook is disabled. Raw run receipts are
retained; aggregation may not delete or rewrite an outlier.

## Strategies considered

### 1. Guarded straight-line block batches — selected

Decode a bounded same-ISA, non-writable, hook-safe straight-line prefix. Run
that prefix with one Unicorn entry, reconcile the entered and completed
prefixes, and leave the control-transfer terminator and every coordinator
boundary to the scalar path. Cache plans only with byte identity and
generation-checked executable-range ownership.

**Benefits**

- Directly reduces the confirmed per-instruction Python-to-Unicorn entry cost.
- Reuses current decode, range, helper, handoff, and continuation policies.
- Has a fail-closed eligibility rule and an immediate scalar fallback.
- Can be introduced behind a private switch and compared with scalar execution.

**Costs and risks**

- Short blocks and hook-heavy regions may gain little.
- Precise partial-stop accounting and executable-memory invalidation require
  focused tests.
- Conservative hook eligibility may leave full TSVC controls scalar even when
  the minimal control improves.

### 2. Translation-block execution with post-hoc flow reconstruction

Let Unicorn execute complete translated blocks, observe only block entry/exit,
and reconstruct the final control transfer and instruction count afterward.

**Benefits**

- Fewer Python callbacks and potentially larger batches than strategy 1.
- Better alignment with Unicorn's translation cache.

**Costs and risks**

- A translated block may cross a helper, sentinel, hook-sensitive address, or
  ISA-routing point.
- Exact instruction counts, partial stops, repeated strings, self-modifying
  code, and exception continuation become post-hoc inference.
- Preserving public instruction-hook and exception identity is substantially
  harder. This is too broad for the first certification-preserving change.

### 3. Native coordinator loop

Move the existing scalar decode/execute loop into a C/Cython extension so it
keeps one-instruction semantics while avoiding most Python dispatch.

**Benefits**

- The conceptual state machine changes less.
- Hook-heavy execution could benefit without broad block eligibility.

**Costs and risks**

- It adds a platform-specific binary component, duplicated Python/C state,
  packaging and Debug/Release ABI work, and difficult exception propagation.
- Python Qiling callbacks still require frequent crossings.
- It has the largest maintenance and rollback surface and does not exploit
  safe straight-line execution already available in Unicorn.

## Recommendation

Proceed, after approval, with strategy 1: a conservative straight-line block
path beside the unchanged scalar path. The first implementation should favor
provable equivalence over block length. Its key abstraction is a block plan
containing byte identity, owner/ISA, ordered decoded instructions, executable
page permissions and generations, hook generation and eligibility, entry
stack, and the exact scalar fallback reason. The private block guard,
entered/completed table, scalar callback guard, and mutation barrier above are
required parts of the strategy, not follow-up hardening.

The first cap is exactly 64 instructions and one page. It respects the
remaining instruction budget and always arms the remaining native timeout when
a deadline exists. Changing that cap or eligibility is a later measured design
decision, not a new throughput target. No expansion is accepted solely because
it makes a TSVC number larger.

## Conditional implementation phases

These phases are a design sequence, not a claim that work has begun.

1. **Contract tests and instrumentation.** Add synthetic Release/Debug tests
   for planning, partial stops, zero-prefix timeout, interior timeout stop,
   timer-during-instruction behavior, count/deadline accounting,
   helper/sentinel/ISA boundaries, hook ordering, executable writes, repeated
   strings, compound stop ownership, and continuation. Add the schema-1
   telemetry receipt and assert exact entered/completed, flow, PC, provenance,
   fallback, and scalar/block engine-entry counts.
2. **Pure planner.** Build bounded plans without changing execution. Require
   byte/range/page/hook generations and compare the predicted stop with scalar
   traces. Implement bounded cache invalidation but do not execute plans.
3. **Shadow validation.** Keep scalar execution authoritative while checking
   that plans match observed PCs, decoded bytes, flow categories, and stop
   reasons. Exercise hook and memory generation changes. Any mismatch fails the
   focused test and disables advancement.
4. **Guarded execution behind a private switch.** Execute only proven
   straight-line blocks. Keep scalar execution for terminators and every
   callback-sensitive or otherwise ineligible span. Reconcile
   entered/completed prefixes and mutation stops without retry.
5. **Correctness gate.** Pass the focused coordinator suite and the complete
   exception matrix below on both backends. A single identity or cache-mode
   failure blocks throughput evaluation.
6. **Controlled throughput comparison.** Re-run the exact Task 4 controls from
   committed source identities, with scalar and candidate receipts. Report
   calls, cumulative categories, loop progress, guest instructions when the
   instruction hook is enabled, and fallback distribution.
7. **Cutover review.** Default enablement requires a separate evidence review.
   The private switch and scalar path remain until the exception and TSVC
   evidence is accepted.

## Fallback and rollback

- The scalar path remains the semantic reference and can be selected for the
  whole process before guest execution.
- Eligibility failure falls back before a block starts. It is normal behavior,
  not an error and not permission to weaken a hook or boundary.
- After a block starts, an unexpected stop or error is reconciled and
  propagated. The coordinator never retries guest work that may have produced
  side effects.
- A mismatch in source bytes, range ownership, executable permissions, hook
  generation, count budget, or continuation state invalidates the plan.
- Any Release/Debug exception-matrix difference, hook-order change, stale
  initializer, altered exception identity, or unexplained TSVC output removes
  candidate enablement and returns all runs to scalar mode.
- A reconciliation failure, partial mutation, non-boundary timeout PC, or
  contradictory stop provenance is fatal for that process. “Fallback” means
  the next not-yet-entered boundary uses scalar execution; it never means
  replaying a partially executed instruction.
- The implementation must be isolated so its commit can be reverted without
  reverting Task 4 evidence, Task 5 dispatch, loader lifecycle, exception
  fixtures, or this design record.
- Rollback never changes a timeout, golden, tolerance, coverage exclusion,
  fixture, CPU model, accepted variant list, or throughput target.

## Validation matrix

### Coordinator and hook controls

Run focused tests on both `Release` and `Debug`:

| Area | Required equivalence |
| --- | --- |
| Straight-line blocks | Final PC/registers/memory, exact entered/completed prefixes, scalar instruction count/flow record, scalar fallback reason |
| Count and deadline | One public budget across segments; exact remaining native timeout; normal, zero-prefix, interior stop, timer-during-instruction, postcheck-timeout, and non-boundary-PC outcomes |
| Helper/sentinel | Helpers serviced once in ARM64EC only; sentinel is never executed; scheduled-call return value and state unchanged |
| ISA handoff | No block crosses an owner range; entry/exit frames, stack phase, overlay, modeled return, and rollback unchanged |
| Hooks/stops | Address-before-generic order, live-list add/remove, scheduled-call current-body behavior, pre-body stop/continue, stop+exit overwrite, continuation+exit cancellation, call ownership conflict, public block fallback, and no next instruction after any stop |
| Faults | Faulting instruction counted but not completed; PC/flow/provenance exact; public exception hooks remain scalar |
| x64 repeat | Validated move/store iteration behavior and unsupported repeated forms remain scalar/fail-closed |
| Context | Same-ISA continue, cross-ISA continue, unwind prefix, queued callback, suspension, rollback, and poison behavior |
| Memory/cache | Host and guest executable writes, protect/unmap, dirty translation-cache flush, generation invalidation, LRU close/failure, and no replay |
| Cleanup | Existing `Exception`/`BaseException` behavior, first-stop cleanup masking, exact attempted/completed engine-stop lists, and no implied second attempt after the first `emu_stop` raises; no bundled semantic fix |

### ARM64EC compound-exception certification

Run
`TestExceptionMatrixCertification::test_native_exception_matrix_certification`
on both workspace backends. The exact identity order is:

```text
MT/Od/mixed-image
MT/Od/ec-exe-x64-dll
MT/Od/x64-exe-ec-dll
MT/O2/mixed-image
MT/O2/ec-exe-x64-dll
MT/O2/x64-exe-ec-dll
MD/Od/mixed-image
MD/Od/ec-exe-x64-dll
MD/Od/x64-exe-ec-dll
MD/O2/mixed-image
MD/O2/ec-exe-x64-dll
MD/O2/x64-exe-ec-dll
```

For every identity and each of `Release` and `Debug`, require:

- one `uncached` certification group;
- one `cache-pair` group producing ordered `cold` and `warm` rows;
- the existing 184-event log, exception-object identity, writer/owner,
  register, initializer, audit, child-exit, normal-exit, cache provenance, and
  source/build/runtime predicates.

The gate is therefore exactly:

$$
12\ \text{identities} \times 3\ \text{cache modes} \times
2\ \text{backends} = 72\ \text{guest executions}.
$$

No identity, topology, linkage, optimization, cache mode, event, or backend may
be skipped, substituted, `xfail`ed, or accepted from a different revision.

### TSVC controls

Run from the same source and fixture identities on both `Release` and `Debug`:

1. The fast profiler contract and TSVC Smoke/Deep static/controller
   selections.
2. The exact five Task 4 controls for `arm64ec-mt-precise`: `full`,
   `no-instruction`, `no-audit`, `no-coverage`, and `minimal`, each for 30
   guest seconds, once with scalar execution and once with the candidate.
3. The same five controls for native `arm64-mt-precise` as a non-hybrid
   control, proving the Task 5 dispatch path and TSVC instrumentation have not
   changed.
4. A focused native `arm64-md-precise` full/minimal validation using explicit
   paired scalar/candidate receipts for each control. Both receipts remain
   non-hybrid; the pair verifies that selecting the candidate does not change
   native dynamically linked loader/initializer behavior.
5. A focused `arm64ec-md-precise` full/minimal scalar/candidate receipt pair to
   exercise dynamically linked hybrid loader/helper/initializer behavior.

Compare loop prefix, stdout prefix, exception/stage, last PC, guest
instructions where counted, `emu_start` calls, `_run_once` time, hook/decode
categories, direct audit fields, every schema-1 telemetry field, block lengths,
and fallback reasons.

All five Task 4 controls are correctness evidence. The four instrumented
controls, `full`, `no-instruction`, `no-audit`, and `no-coverage`, may select
the scalar compatibility guard because of public code/block hooks. They pass
only when
their instrumentation switches exactly match `PROFILE_CONTROLS`, their stop
class is the configured guest `TimeoutError`, and all fully parsed output
loops satisfy the existing expected-value parser. In each receipt, instruction
hook count must equal both public `guest_instructions` and telemetry
`entered_instructions` when enabled; coverage event counts and executed sets
must satisfy their existing C1/C2 receipt predicates when enabled; disabled
hooks must report zero; and audit calls/nanoseconds must be present exactly
when configured. Differences caused only by greater guest progress are
reported rather than compared as equal raw counts. These controls are not the
performance decision and are not variant acceptance.

The `minimal` control is the performance decision. For each backend run five
serial 30-guest-second scalar/candidate pairs with no concurrent controller
work, alternating order by pair and retaining all ten raw receipts. The
candidate passes a backend only when:

1. every receipt has `reconciliation_failures == 0`, no unexpected stop
   outcome, and internally consistent entered/completed/emu-start totals;
2. every candidate run has at least one block, block instructions entered
   strictly exceed block `emu_start` calls, and
   `block_instructions_entered - emu_start_calls.block` is positive;
3. all fully parsed loop outputs are byte-identical to their existing expected
   values and the candidate median completed-loop count is not below the scalar
   median;
4. the median
   `entered_instructions_per_guest_second` of the five candidate runs is
   strictly greater than the scalar median on both Release and Debug; the
   denominator is each receipt's measured guest wall seconds, not the
   configured 30-second bound.

There is no outlier removal and a tie fails the performance decision. This is
a deterministic controlled-improvement rule, not a new TSVC throughput target
or a relaxation of the existing timeout. The full acceptance contract remains
unchanged and unavailable for admission until a variant independently
completes its existing golden, C1, and C2 gates on both backends. These
diagnostics cannot admit a TSVC variant.

## Approval gate

**STOP. No ARM64EC block-execution implementation is approved yet.**

Review must explicitly approve the guarded straight-line strategy, scalar
fallback, hook and continuation contract, 72-execution exception matrix, and
TSVC controls. Only then may a separate implementation plan edit Qiling.
Unicorn changes, coordinator-behavior weakening, throughput-target changes,
and variant admission remain outside this approval.
