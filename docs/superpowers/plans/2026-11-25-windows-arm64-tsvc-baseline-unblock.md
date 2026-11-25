# Windows ARM64 TSVC Baseline Unblock Plan (Stub)

**Status:** Phase 1 handoff stub; implementation is not part of Task 10.

**Input:** [TSVC Phase 1 baseline](../tsvc-phase-1-baseline.md)

## Goal

Remove the two evidence-collection blockers without changing emulator behavior,
then rerun all sixteen backend/variant attempts so later work can be based on
runtime evidence.

## Constraints

- Keep `ARM64_A72`, fixtures, goldens, tolerances, timeout, and all eight build
  variants unchanged.
- Add no accepted variant until golden plus C1/C2 pass on both backends.
- Do not edit `measurements.json` manually.
- Do not implement or name an emulator gap from candidate `G1`–`G4` before a
  runtime receipt supports it.

## Planned slices

1. Add a Qiling regression using the real public block-hook callback contract,
   observe the callback-arity failure, and correct the TSVC coverage callbacks.
2. Add a Qiling staging regression that loads the ARM64EC `/MD` private copy,
   observe the missing-manifest failure, and preserve the exact verified loader
   metadata required by that copy.
3. Rerun Smoke and Deep on Release and Debug, then rerun the exact sixteen
   baseline attempts. Retain per-attempt raw evidence and classify results.
4. From runtime evidence only, write either the Phase 2 native-fix plan or the
   required ARM64EC design addendum. If runtime remains blocked, update this
   harness plan instead.

## Exit criteria

- Both blockers have focused RED-to-GREEN regressions.
- Every baseline attempt reaches guest execution or records a new explicit
  pre-execution prerequisite.
- The accepted tuple and measurements remain controller-derived.
- The next emulator plan cites concrete stop, loop, mismatch, instruction,
  timing, coverage, and raw-evidence fields.
