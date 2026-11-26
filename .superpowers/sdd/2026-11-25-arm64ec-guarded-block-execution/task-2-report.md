# Task 2 report: hook and memory generation barriers

## Result

Added monotonic hook, mapping, and executable-page generations plus active-plan
mutation barriers. Clean-boundary mutations stop the active engine and force one
scalar `mutation` slice; partial-boundary mutations stop with
`mutation-partial` and fail without replay. `_run_once` remains scalar and no
block execution path was added.

## RED

The initial exact six barrier nodes were run through the controller on both
backends and failed for the intended missing generation/barrier interfaces:

- Release: `build/test-runs/qiling/Release-4deb92f12ca24f8db2948b185e1c73e4`
- Debug: `build/test-runs/qiling/Debug-fbbd46a0fdd74b54be0521cfb171b670`

Self-review then identified that a multi-page host write notified the same
active plan once per executable page. A focused test reproduced two
`emu_stop()` calls:

- Release RED: `build/test-runs/qiling/Release-d602bdd3752040fe954a3757f979330f`
- Release GREEN: `build/test-runs/qiling/Release-18f87757a7684811bbc03d8edf4f10e9`

The implementation now advances each affected page generation while issuing
one barrier notification for the write span.

## GREEN

The final exact 12 expanded barrier nodes covered hook add, map, protect,
unmap, host write, guest write, failed write invalidation, clean fallback,
partial fatality, and no replay:

- Release: 12/12; `build/test-runs/qiling/Release-ad82c484409344e4ba989f2edf88eb3b`
- Debug: 12/12; `build/test-runs/qiling/Debug-3cb035ff56434624b729cb8a974a9d78`

The final focused cohort selected all 113 expanded nodes from
`TestHybridMemoryManager`, `TestHybridHook`, `TestHybridLoader`,
`TestHybridCoordinator`, and `TestHybridRepeatedString`:

- Release: 113/113; `build/test-runs/qiling/Release-602086de8c404b578e525875d09a0951`
- Debug: 113/113; `build/test-runs/qiling/Debug-728b9caf5b174d89bf87c0c48447b273`

All controller runs used `-Tier deep -Live -AllowUnisolated -FastWorkers
logical`. The receipts record the explicit test-data-isolation opt-out.

## Files

- `Qiling/qiling/core_hooks.py`
  - generation increments before hook add, delete, and clear mutations
  - coordinator notification before native registration changes
- `Qiling/qiling/os/memory.py`
  - mapping and retained per-page generations
  - pre-mutation executable host/guest-write notifications
  - failed-write invalidation and existing dirty-page resume invalidation
- `Qiling/qiling/os/windows/arm64ec.py`
  - real generation capture, cache invalidation, active-plan stop barriers
  - one-shot clean-boundary fallback and fatal partial-boundary state
- `Qiling/tests/test_windows_arm64ec.py`
  - generation, mutation-path, failed-write, dirty-cache, and no-replay coverage

## Commit

- Qiling: `144c1f17a18f564665d9d8aee0103b1bfc6b3ae7`
  (`feat: add ARM64EC mutation barriers`)
- Parent: the commit containing this report and the Qiling gitlink update.

## Self-review

- Confirmed generations advance at the actual mutation sites and old plans
  cannot survive failed executable writes or unmap/remap page reuse.
- Confirmed hook live-list behavior and map/protect/unmap/write behavior are
  preserved; mutation callbacks run before native changes.
- Confirmed an overlapping active plan is stopped once, clean boundaries get
  one scalar fallback, and partial boundaries cannot replay.
- Confirmed `before_resume()` still consumes guest dirty pages and invalidates
  cached plans.
- Confirmed coordinator close detaches the memory observer.
- Confirmed `_run_once` still calls `emu_start(..., count=1)` and neither an
  `_run_block` path nor a private execution switch was added.
- `git diff --check` and VS Code diagnostics were clean before commit.
- Preserved the pre-existing untracked `Qiling/examples/rootfs` state.

## Fix round 1

### Findings addressed

1. Consecutive overlapping mutations re-entered `_abort_active_plan`, called
   `emu_stop()` again, and replaced the first mutation provenance.
2. `mapping_generation` advanced only after successful map, protect, and unmap
   operations, so a native failure left plans carrying the old mapping identity.

`_abort_active_plan` now treats any recorded stop provenance as authoritative.
Later overlapping mutations still advance affected page or mapping generations
and invalidate cached plans, but cannot replace the active stop source or issue
a second stop. Map, protect, and unmap now advance `mapping_generation` after
validation and mutation notification but before the first native operation.
The existing partial native state, dirty flags, stored permissions, and failed
address-space latch remain unchanged.

### RED

Four focused selectors covered failed native map/protect/unmap and consecutive
overlapping mutations. All four failed for the intended defects on both
backends:

- Release: `build/test-runs/qiling/Release-e0f6a077fdc742539899b34f80bd88c3`
- Debug: `build/test-runs/qiling/Debug-5e50b3830c434d4685b0ad3a4b50e7fb`

The mapping cases observed stale generations. The consecutive-mutation case
observed two `emu_stop()` calls.

### GREEN

The same four selectors passed:

- Release: `build/test-runs/qiling/Release-351415b293a6471b8bf8ee6802e34fc0`
- Debug: `build/test-runs/qiling/Debug-0acfe9d0ccc049d2804dd5e3078bc18f`

The exact 12 expanded barrier nodes passed:

- Release: `build/test-runs/qiling/Release-53250f3a412e4f22b72324290949ae74`
- Debug: `build/test-runs/qiling/Debug-93c20345418c45708970c5795740e521`

The unchanged 113-node hook, memory, loader, coordinator, and repeated-string
cohort passed:

- Release: `build/test-runs/qiling/Release-64ec7658395b438281c3a0b4d15cb1bd`
- Debug: `build/test-runs/qiling/Debug-48c9825894df4e11b0a8cc571ded704b`

All runs used `-Tier deep -Live -AllowUnisolated -FastWorkers logical`.
`git diff --check` and VS Code diagnostics were clean before commit.

Qiling fix commit:
`308d703c9800989030c350da5c9507e634bdd5db`
(`fix: preserve ARM64EC mutation stop provenance`).
