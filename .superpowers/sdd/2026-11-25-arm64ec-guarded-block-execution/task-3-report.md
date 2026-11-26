# Task 3 report: shadow planner validation

## Result

Added opt-in shadow validation before scalar ARM64EC slices. Eligible plans are
observed through the existing private instruction hook and post-slice state.
Immutable receipts record planned, entered, and completed instructions; initial
and final flow; final PC; fallback and stop categories; and hook, mapping,
range, and executable-page generation matches.

Scalar execution remains authoritative. Every native entry still uses
`emu_start(..., count=1)`. Shadow mode is disabled by default, and no block
execution path or block-execution switch was added.

## RED

The exact shadow class selection was collected through the Qiling controller on
both backends before implementation. Both failed for the intended missing
interface:

- Release: `ImportError: cannot import name 'HybridShadowBoundary'`; evidence
  `build/test-runs/qiling/Release-a964fc7e2f4945b9b87b4a9d17f37d79`
- Debug: the same missing interface; evidence
  `build/test-runs/qiling/Debug-8a10fdf756014f3bba40d722a21cbb66`

## GREEN

The 23 exact expanded shadow nodes cover:

- opt-in and scalar `count=1` authority;
- straight-line prefixes and helper, sentinel, ISA, call, jump, and return
  boundaries;
- count and deadline stops;
- stop/exit overwrite order and unexplained callback stops;
- scheduled calls and queued context continuation;
- repeated-string, unmapped, and hybrid-entry ineligibility;
- generation invalidation;
- address, size, flow, stack, generation, stop, entered-prefix, and
  completed-prefix mismatch failures.

The final exact focused cohort comprised 273 expanded nodes:

- `TestHybridContextContinuation`: 47
- `TestHybridCoordinator`: 82
- `TestHybridQueuedContinuation`: 45
- `TestHybridRepeatedString`: 14
- `TestHybridRunBudget`: 6
- `TestHybridScheduledCall`: 10
- `TestHybridShadowPlanner`: 23
- `TestArm64ECExceptionContextFacts`: 31
- `TestArm64ECExceptionExport`: 15

Results:

- Release: 273/273 passed, 0 skipped; evidence
  `build/test-runs/qiling/Release-12012e426e454979ac6c6f3f98b2242a`
- Debug: 273/273 passed, 0 skipped; evidence
  `build/test-runs/qiling/Debug-d622ee78286949a18f89c79140582928`

Both runs used `-Tier deep -Live -AllowUnisolated -FastWorkers logical`.
Their Windows lanes exited zero with complete logs, no cleanup errors, and no
retained members.

## Files and interfaces

- `Qiling/qiling/os/windows/arm64ec.py`
  - `HybridShadowBoundary`, `HybridShadowReceipt`, and
    `HybridShadowMismatch`
  - explicit `enable_shadow_validation()`
  - `shadow_plan()`, `shadow_receipts()`, and receipt comparison
  - private hook entry and post-slice completion observation
- `Qiling/tests/test_windows_arm64ec.py`
  - 23 expanded shadow validation nodes

## Commit

- Qiling: `ca21007079a0d19dad03cb286a099e566f1ef0ac`
  (`feat: add ARM64EC shadow planner validation`)
- Parent: the commit containing this report and the Qiling gitlink update.

## Self-review

- Confirmed default scalar runs never consult the planner.
- Confirmed enabled shadow runs retain one native entry per instruction with
  `count=1`.
- Confirmed receipts compare exact immutable bytes and decoded identity,
  address/size, flow category, stack, final PC/flow, stop category, prefix
  shape, and all captured generations.
- Confirmed scheduled calls and continuation consume a completed/partial
  receipt before replanning from restored state.
- Confirmed callback stops and generation mismatches fail without replay.
- Confirmed repeated strings and unmapped/hybrid transitions remain ineligible.
- `git diff --check` and VS Code diagnostics were clean.
- Preserved the pre-existing untracked `Qiling/examples/rootfs`.
