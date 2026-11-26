# Task 4 report: guarded block execution

## Result

Added a private, default-off block-execution switch. Eligible immutable plans
now execute through one `emu_start(plan.start, plan.end, timeout=..., count=n)`
and reconcile exact entered/completed prefixes from private code/block cursors.
Every helper, sentinel, ISA boundary, control-transfer terminator, repeated
string, public-hook case, writable executable page, stale plan, mutation, fault,
or ambiguity remains scalar or fails closed without replay.

The candidate preserves scalar instruction counts, PC/flow state, count and
deadline precedence, stop/exit/continuation overwrite behavior, and existing
exception-cleanup masking. Final admission revalidates owner, ISA, PC, entry
stack, permissions, bytes, generations, end, continuation, and count after
computing the native deadline.

## RED

The initial 25 guarded execution and cleanup nodes failed on both backends for
the intended missing private switch:

- Release: `build/test-runs/qiling/Release-283ce30c59df422da1be3de82bb5d7d2`
- Debug: `build/test-runs/qiling/Debug-4efc46f4d10c4802a77aecd79fabd933`

Self-review added two final-admission regressions:

- changed entry stack before native entry:
  `build/test-runs/qiling/Release-84b27744bc6f4372bddadd5de31f09b4`
- timeout computation mutating the entry stack before final validation:
  `build/test-runs/qiling/Release-e0c727ecbc0840f69126304cc466af50`

Both failed against the pre-fix ordering and stack admission behavior.

## GREEN

The final 32 exact expanded guarded nodes cover:

- default-off opt-in and one native entry for straight-line plans;
- private code/block cursor accounting;
- zero, first, interior, and final count boundaries;
- zero-prefix, interior native, during-instruction, and postcheck deadlines;
- pause, exit, compound stop/exit, and continuation/exit ordering;
- ARM64EC and x64 return terminators, helpers, sentinel, and ISA boundaries;
- writable pages and public-hook fallback;
- clean and partial mutation;
- fault provenance, cleanup masking, ambiguity, and no replay;
- entry-stack and final-validation ordering.

Final exact guarded results:

- Release: 32/32 passed;
  `build/test-runs/qiling/Release-a567cbdf52d24c3787a33b87b144e375`
- Debug: 32/32 passed;
  `build/test-runs/qiling/Debug-ebaed248f57e47d5b5dbb7c3751a31bf`

The final coordinator, context, continuation, repeated-string, budget,
scheduled-call, planner, guarded, cleanup, and exception cohort comprised 305
expanded nodes:

- Release: 305/305 passed;
  `build/test-runs/qiling/Release-f946eff0a818493c925ee09f2182d4a9`
- Debug: 305/305 passed;
  `build/test-runs/qiling/Debug-6e84e057562a4602a42e051b55e0d593`

All controller runs used
`-Tier deep -Live -AllowUnisolated -FastWorkers logical`.

## Files and interfaces

- `Qiling/qiling/os/windows/arm64ec.py`
  - private `_set_block_execution()` switch
  - guarded `_run_block()` and final plan admission
  - private code/block cursors and exact reconciliation
  - block telemetry and partial/cleanup provenance
- `Qiling/tests/test_windows_arm64ec.py`
  - guarded execution, boundaries, mutation, deadline, and fault coverage
- `Qiling/tests/test_windows_arm64ec_exceptions.py`
  - scalar/candidate cleanup masking and stop-attempt provenance

## Commit

- Qiling: `77c70cd2de3b34db7f6a946991b85b69229f5d1b`
  (`feat: add guarded ARM64EC block execution`)
- Parent: the commit containing this report and the Qiling gitlink update.

## Self-review

- Confirmed block execution and shadow validation are mutually exclusive and
  block execution remains disabled by default.
- Confirmed eligible plans use exactly one native entry and terminators remain
  one-instruction scalar slices.
- Confirmed native timeout is computed before final admission, then every
  captured identity including entry stack is revalidated.
- Confirmed faults count the entered instruction, mutations distinguish clean
  and partial boundaries, and no partial entry is replayed.
- Confirmed existing cleanup order and cleanup-exception masking are unchanged.
- `git diff --check`, Python compilation, and VS Code diagnostics were clean.
- Preserved the pre-existing untracked `Qiling/examples/rootfs`.
