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

A planned block is an ordered set of decoded instruction boundaries, not one
indivisible guest action. The implementation must expose the current planned
instruction to coordinator callbacks so that `request_continue_context()` and
`request_unwind_context()` retain their existing checks:

- the request occurs while the correct engine is running at a decoded,
  executable instruction boundary;
- only one of call, stop, exit, or continuation owns that boundary;
- TEB identity, stack bounds/alignment, context groups, target ISA and PC,
  retained `HandoffFrame` prefix, and executable target validation are
  unchanged;
- the engine stops before the requested target instruction executes;
- the instruction counter and flow record match the scalar private-hook
  boundary exactly, including an instruction counted before a later public
  callback stops its body;
- the block plan is cleared before `_consume_continuation()` restores the
  context and invokes `on_applied`;
- continuation rollback and callback failure poison the coordinator exactly as
  today.

If Unicorn raises a synchronous execution error inside a block, the
coordinator reconciles only instruction boundaries it can prove the engine
entered, with the same pre-body count and flow semantics as the scalar private
hook. It latches the original failure, stops both engines, and re-raises it. It
must not replay the block, route a speculative boundary, consume a
continuation, or infer entry or completion from an unvalidated PC.

Suspension is allowed only after an engine slice has stopped. A
`HybridSuspension` must never capture an in-flight block cursor. Scheduled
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

The first implementation must conservatively mark a span ineligible when the
hook registry cannot prove those semantics. Instrumented TSVC controls are
allowed to fall back to scalar execution. A later optimization may expand
eligibility only with a focused callback-order and stop-boundary test.

Executable pages that are writable are also ineligible. This preserves
`SharedMemory.before_resume()` and translation-cache invalidation behavior for
self-modifying code. Host or guest writes that can affect a planned span force
the next slice through scalar revalidation; a block is never replayed after it
starts.

## Strategies considered

### 1. Guarded straight-line block batches — selected

Decode a bounded same-ISA, non-writable, hook-safe straight-line prefix. Run
that prefix with one Unicorn entry, reconcile the entered and completed
prefixes, and leave
the control-transfer terminator and every coordinator boundary to the scalar
path. Cache plans only with byte identity and executable-range ownership.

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
page permissions, hook eligibility, and the exact scalar fallback reason.

Block size is an implementation tuning input, not a new throughput target.
The cap must respect the remaining instruction budget and bound deadline
overshoot. No cap or eligibility expansion is accepted solely because it makes
a TSVC number larger.

## Conditional implementation phases

These phases are a design sequence, not a claim that work has begun.

1. **Contract tests and instrumentation.** Add synthetic Release/Debug tests
   for planning, partial stops, count/deadline accounting, helper/sentinel/ISA
   boundaries, hook ordering, executable writes, repeated strings, and
   continuation. Record block eligibility, fallback reason, executed length,
   entered length, and scalar/block engine-entry counts in diagnostic-only
   profiles.
2. **Pure planner.** Build bounded plans without changing execution. Require
   byte/range/page/hook identity and compare the predicted stop with scalar
   traces.
3. **Shadow validation.** Keep scalar execution authoritative while checking
   that plans match observed PCs, decoded bytes, flow categories, and stop
   reasons. Any mismatch fails the focused test and disables advancement.
4. **Guarded execution behind a private switch.** Execute only proven
   straight-line blocks. Keep scalar execution for terminators and every
   ineligible span. Reconcile entered/completed prefixes without retry.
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
| Straight-line blocks | Final PC/registers/memory, exact scalar instruction count/flow record, scalar fallback reason |
| Count and deadline | One public budget across segments; no over-count; timeout remains a failure at a validated boundary |
| Helper/sentinel | Helpers serviced once in ARM64EC only; sentinel is never executed; scheduled-call return value and state unchanged |
| ISA handoff | No block crosses an owner range; entry/exit frames, stack phase, overlay, modeled return, and rollback unchanged |
| Hooks | Exact instruction/address/block callback addresses, sizes, order, `user_data`, stop, exception, and executable-write behavior |
| x64 repeat | Validated move/store iteration behavior and unsupported repeated forms remain scalar/fail-closed |
| Context | Same-ISA continue, cross-ISA continue, unwind prefix, queued callback, suspension, rollback, and poison behavior |
| Cache invalidation | Byte identity and writable executable pages force invalidation/fallback without replay |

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
4. A focused `arm64ec-md-precise` full/minimal pair to exercise dynamically
   linked loader/helper/initializer behavior.

Compare loop prefix, stdout prefix, exception/stage, last PC, guest
instructions where counted, `emu_start` calls, `_run_once` time, hook/decode
categories, direct audit fields, block lengths, and fallback reasons. A
candidate must show a controlled improvement attributable to fewer coordinator
engine entries without output or semantic drift. This design defines no new
numeric throughput threshold and does not alter any existing acceptance bound.
These diagnostics cannot admit a TSVC variant.

## Approval gate

**STOP. No ARM64EC block-execution implementation is approved yet.**

Review must explicitly approve the guarded straight-line strategy, scalar
fallback, hook and continuation contract, 72-execution exception matrix, and
TSVC controls. Only then may a separate implementation plan edit Qiling.
Unicorn changes, coordinator-behavior weakening, throughput-target changes,
and variant admission remain outside this approval.
