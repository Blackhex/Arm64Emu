# Task 1 report: plan model and coordinator telemetry

## Result

Implemented diagnostic-only ARM64EC block planning. `_run_once` remains scalar:
every guest instruction still uses `emu_start(..., count=1)`, and a focused test
forces failure if scalar execution consults `plan_block`.

## RED

The exact planner selection was run through:

```powershell
& .\.vscode\run-qiling-tests.ps1 -Backend <Release|Debug> -Tier deep `
  -Live -AllowUnisolated -FastWorkers logical -Node $plannerNodes
```

Both backends failed during collection for the intended missing interface:

- Release: `ImportError: cannot import name 'HybridBlockCursor'`; evidence
  `build/test-runs/qiling/Release-34c514dfc6dc436480c2d380f5d899dc`
- Debug: `ImportError: cannot import name 'HybridBlockCursor'`; evidence
  `build/test-runs/qiling/Debug-faffd26608fb4d54a5118425c2ba93a3`

## GREEN

The same controller flags and exact 18 expanded planner node IDs passed:

- Release: 18/18, 0 failed, 0 skipped; evidence
  `build/test-runs/qiling/Release-5fb3cf931484464daf49561253269ab0`
- Debug: 18/18, 0 failed, 0 skipped; evidence
  `build/test-runs/qiling/Debug-cb4839e506dd4eaaad5524112dc2881a`

The focused scalar compatibility cohort comprised every expanded node from
`TestHybridCoordinator`, `TestHybridRepeatedString`,
`TestArm64ECExceptionContextFacts`, and `TestArm64ECExceptionExport`:

- Release: 134/134, 0 failed, 0 skipped; evidence
  `build/test-runs/qiling/Release-670a1f78e70647d3863abc1f67ef2de2`
- Debug: 134/134, 0 failed, 0 skipped; evidence
  `build/test-runs/qiling/Debug-460c87d5241b4fa6aac75c2c936993c9`

All runs used `-Live -AllowUnisolated -FastWorkers logical`. The receipts record
disabled test-data isolation, partial descendant accounting, and sampled
resident limits as expected for the explicit opt-out.

## Files

- `Qiling/qiling/os/windows/arm64ec.py`
  - immutable instruction, plan, and cursor records
  - pure two-to-64-instruction same-page/same-range planner
  - stable scalar fallback reasons
  - generation placeholders that consume future APIs when present
  - exact-key, byte-revalidating 8,192-entry LRU
  - planning, fallback, prefix, cache, and scalar-entry counters
- `Qiling/tests/test_windows_arm64ec.py`
  - planner shape, immutability, boundaries, count cap, byte mismatch, LRU,
    repeat, stack-write, writable-page, hook fallback, telemetry, and scalar
    authority coverage
- `.superpowers/sdd/2026-11-25-arm64ec-guarded-block-execution/progress.md`
- `.superpowers/sdd/2026-11-25-arm64ec-guarded-block-execution/task-1-report.md`

## Commits

- Qiling: `8754bbe0a97b916935dfb3bcdb8434ed2e3c2a64`
  (`feat: add ARM64EC block planning telemetry`)
- Parent: the commit containing this report and the Qiling gitlink update.

## Self-review

- Confirmed the cache key is `(ISA, PC, range identity, range generation, hook
  generation, executable-page generation)`; mapping generation and permissions
  remain value-side validation.
- Confirmed planning stops before helper/sentinel, owner/page boundary,
  call/jump/ret, repeat, stack write, count cap, hook-ineligible, and writable
  executable conditions.
- Confirmed fingerprints and plans contain only immutable values; cache hits
  re-read every source byte and stale bytes produce the stable `bytes` fallback.
- Confirmed cache invalidation on close, helper lifecycle, image lifecycle, and
  coordinator failure; LRU eviction is bounded independently of decode caching.
- Confirmed real hook/mapping/page generations are intentionally not added to
  memory or hook code. Placeholder zero generations are isolated for Task 2.
- Confirmed no `_run_block`, private switch, planner call from `_run_once`, or
  changed `emu_start` count was introduced.
- `git diff --check` and VS Code diagnostics were clean before the Qiling
  commit. No unresolved self-review findings remain.
- Preserved the pre-existing untracked `Qiling/examples/rootfs` state.
