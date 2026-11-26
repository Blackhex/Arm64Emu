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

## Fix round 1

### Findings addressed

Native timeout reconciliation previously replaced the private cursor with the
PC boundary and recorded `entered == completed == boundary`. If the private
code hook had already entered `I[k]` and the watchdog stopped during its body,
that lost the entered instruction, its scalar-equivalent flow, and its timeout
provenance.

Timeout reconciliation now takes `entered_prefix` from the private cursor and
`completed_prefix` from the architectural PC boundary. It accepts only the two
valid shapes: a clean completed boundary (`entered == boundary`) or an entered
current body (`entered == boundary + 1`). The timeout error and flow use the
last entered instruction. The stopped PC is retained and no instruction is
replayed.

The former mocked timeout after a raw `emu_stop()` was replaced with the real
native watchdog. Focused coverage now distinguishes:

- a clean completed interior boundary;
- a true zero-prefix timeout before the private code hook;
- private-hook entry before an unexecuted body;
- an interior timer interruption during a memory-reading instruction body,
  including Unicorn's applied load effect without reaching the next boundary.

### RED

The production watchdog cases observed cursor prefixes `(1, 0)` and `(2, 1)`,
but the old reconciler reported zero and `boundary` respectively:

- Release: `build/test-runs/qiling/Release-5e9d3a3ee8324ce8977a6499bb04bf2a`
- Debug: `build/test-runs/qiling/Debug-2f5075fe50a147158024ffcb3f8bc7ae`

### GREEN

The four exact timeout cases passed:

- Release:
  `build/test-runs/qiling/Release-b69c395f7e994a43a28597906b378e6e`
- Debug:
  `build/test-runs/qiling/Debug-22a54e412fa04fa29d1815e0c38b11c7`

The original 32 guarded nodes plus two new watchdog cases passed:

- Release: 34/34;
  `build/test-runs/qiling/Release-4b090e4a6e014644861790831e0b9d2f`
- Debug: 34/34;
  `build/test-runs/qiling/Debug-98f98efc8085451d8a229ddf7ab44886`

The requested 305-node focused cohort passed with the renamed production
zero-prefix case:

- Release: 305/305;
  `build/test-runs/qiling/Release-db855fd3588344d5adbe0561c5bd96ce`
- Debug: 305/305;
  `build/test-runs/qiling/Debug-efe431cfef5f4542aa3675f7e2dfbdff`

The expanded cohort including both new watchdog nodes also passed 307/307:

- Release:
  `build/test-runs/qiling/Release-59fbce65507f4e79824ee3334afb0297`
- Debug:
  `build/test-runs/qiling/Debug-8c2d3ed7fdf147798ee95758999e0f71`

All runs used
`-Tier deep -Live -AllowUnisolated -FastWorkers logical`.

Qiling fix commit:
`d5195944d1399846034be0dd83c287a7a476daff`
(`fix: reconcile ARM64EC block timeouts`).
