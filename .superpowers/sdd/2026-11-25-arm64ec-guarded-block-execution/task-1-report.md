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

## Fix round 1

### Findings addressed

1. Planning had validated only each candidate's start address. The x64 decoder
   could therefore admit an instruction whose tail crossed a page, while an
   owner-limited range decode raised `QlErrorArch` instead of returning a
   scalar fallback.
2. Cache validation covered only admitted prefix fingerprints. It omitted the
   decoded instruction that caused control-flow, repeat, stack-write, range,
   or page fallback, and Python's `all(())` made an empty prefix appear valid.

The planner now decodes a candidate without treating its current owner end as
permission to admit it, then checks the full `[address, address + size)` extent
against owner identity, ISA, page, count cap, and one executable non-writable
engine region before adding it. Cross-range and cross-page x64 instructions
produce named `range` and `page` scalar fallbacks.

`HybridBlockPlan.stop_fingerprint` records the decoded stopping instruction or
a boundary sentinel. Cache validation checks it alongside every prefix byte.
A non-count plan without a stopping fingerprint fails closed, so a zero-prefix
plan cannot pass cache validation vacuously.

### RED

An initial Release attempt used pre-mapped fixture address `0x7000` and failed
three times in test setup with `invalid or overlapping hybrid mapping`; it was
discarded as invalid evidence:

- `build/test-runs/qiling/Release-a194b724dc314a219fb4016eb0e83d17`

After moving the synthetic inputs to unused pages, all three affected selectors
failed for the intended production defects on both backends:

- Release: page crossing returned `short`, range crossing raised
  `QlErrorArch`, and `stop_fingerprint` was absent; evidence
  `build/test-runs/qiling/Release-1d97da036c5542e7838328b77b47057e`
- Debug: the same three failures; evidence
  `build/test-runs/qiling/Debug-081e3fec2e2d4b46a3c58ad91c55cec4`

### GREEN

The same three selectors passed first:

- Release: 3/3; `build/test-runs/qiling/Release-f016cd4b818f45ab8347902f601f9226`
- Debug: 3/3; `build/test-runs/qiling/Debug-42152806d379448185d637a067b0fda5`

The required unchanged 18-node planner selection then passed:

- Release: 18/18; `build/test-runs/qiling/Release-5a17ab2f4335453e8581db1275093a16`
- Debug: 18/18; `build/test-runs/qiling/Debug-ef9ea1d5397c4f6f84ed0ca68b54fbf6`

The required 134-node coordinator, repeated-string, and exception selection
also passed:

- Release: 134/134; `build/test-runs/qiling/Release-248f94162ad04a2dbab47184ac320da3`
- Debug: 134/134; `build/test-runs/qiling/Debug-43a9efb26aeb487695da8e51ef958071`

Every run used `-Live -AllowUnisolated -FastWorkers logical`; all final receipts
report `outcome: passed`, Windows lane exit zero, and no skipped selected node.

### Tests and review

- Extended the existing range/ISA node with an x64 two-byte instruction whose
  extent crosses its `CodeRange`.
- Extended the existing page node with an x64 two-byte instruction beginning at
  the final byte of a page.
- Extended the cache-byte node with an eligible x64 prefix ending at `ret`,
  then rewrote `ret` to `nop` and required a `bytes` rejection before replan.
- Also pinned invalidation of the existing exact range-boundary sentinel.
- Confirmed the count-cap check remains ahead of candidate decode, and scalar
  `_run_once` was not modified.
- `git diff --check` and VS Code diagnostics were clean before commit.
- Preserved the pre-existing untracked `Qiling/examples/rootfs`.

Qiling fix commit:
`19ef942f5e3115896bab769cf3c449b59cc63659`
(`fix: harden ARM64EC block plan boundaries`).
