# TSVC Run and Test Tasks Design

Date: 2026-12-06

Status: Approved design.

## Goal

Make TSVC emulation simple to run and test from VS Code:

- one task per TSVC variant and Unicorn backend, with no variant prompts;
- no isolation workaround tasks such as `/AllowUnisolated`;
- plain emulation kept separate from test orchestration;
- runs that go to completion, with no time bound;
- no test running twice in different task sets.

The TSVC benchmark validates emulation; it is not a performance benchmark.

## Decisions

| Topic | Decision |
| --- | --- |
| Scope | TSVC tasks only. Restructuring the general Qiling tier and domain tasks is a separate, later project. |
| Benchmark size | Unchanged: `Qiling/examples/src/windows/tsvc/tsvc_size_min.h`. It already runs each kernel once (`ntimes 1`, every `TSVC_REPS_* 1`). `LEN 16640` and `LEN2 192` are the cheapest sizes that keep coverage gate C2. |
| Granularity | One task per TSVC variant per backend. The 8 variants are `arm64-{mt,md}-{precise,fast}` and `arm64ec-{mt,md}-{precise,fast}`. The backends are `Release` and `Debug`, the Unicorn library build. |
| Run tasks | Plain emulation through `qltool run`, with no test harness, golden comparison or coverage. |
| Test tasks | Guest tests through the test controller, with and without coverage, without isolation and without a time bound. |
| Meta tasks | `All/<backend>` tasks first run their build and verify dependencies in sequence. They then run the 8 variants of one kind in a single controller call, in parallel, to use all CPUs. |
| Time bounds | None for Run tasks, guest tests or the TSVC controller runs. |
| Duplication | TSVC guest tests run only in the TSVC test tasks, never in the tiers. Golden comparison exists only in the tests. |
| ARM64EC mode | Qiling's default scalar mode. Candidate block suspension stays a private switch used by `profile_tsvc.py`. |

## Tasks

`<variant>` is one of the 8 variants and `<backend>` is `Release` or `Debug`.
The rootfs family is `arm64_windows_tsvc` for `arm64-*` variants and
`arm64ec_windows_tsvc` for `arm64ec-*` variants.

### Run tasks (16): `Run/TSVC/<variant>/<backend>`

Each task runs:

```text
${workspaceFolder}/.venv/Scripts/python.exe ${workspaceFolder}/Qiling/qltool run
  -f ${workspaceFolder}/build/guests/tsvc/<variant>/tsvc.exe
  --rootfs ${workspaceFolder}/Qiling/examples/rootfs/<family>
  [profile and hybrid arguments]
  --verbose off
```

- `arm64-mt-*` adds nothing.
- `arm64-md-*` adds `--profile ${workspaceFolder}/Qiling/examples/profiles/windows_arm64_md.ql`.
- `arm64ec-*` adds `--windows-arm64ec --profile ${workspaceFolder}/Qiling/examples/profiles/windows_arm64ec_runtime.ql`.
- No `--timeout`.
- `PYTHONPATH` is `${workspaceFolder}/Qiling` plus `${workspaceFolder}/Unicorn/bindings/python`. `LIBUNICORN_PATH` is `${workspaceFolder}/build/<backend>`.
- The CPU model is Unicorn's ARM64 default, `UC_CPU_ARM64_A72` (`Unicorn/qemu/target/arm/cpu64.c`). The tests use the same model.
- Dependencies, in sequence: `Build/Host/<backend>`, `Build/Qiling/Test/Windows TSVC`, and `Verify/Windows ARM64 TSVC rootfs` or `Verify/Windows ARM64EC TSVC rootfs` for the variant's family only.

### Test tasks (32)

- `Test/Qiling/Windows TSVC/<variant>/<backend>` selects
  `tests/test_windows_tsvc.py::test_tsvc_matches_golden[<variant>]`.
- `Test/Qiling/Windows TSVC with Coverage/<variant>/<backend>` selects
  `tests/test_windows_tsvc.py::test_tsvc_coverage[<variant>]`.

Each runs:

```text
pwsh -NoProfile -File ${workspaceFolder}/.vscode/run-qiling-tests.ps1
  -Backend <backend> -Tier deep -Live -AllowUnisolated -FastWorkers logical
  -WallBoundSeconds 0 -Node <node>
```

The dependencies are the same as the Run task of the same variant and backend.

### Meta tasks (4)

- `Test/Qiling/Windows TSVC/All/<backend>`: one controller call with the 8 `test_tsvc_matches_golden[...]` nodes.
- `Test/Qiling/Windows TSVC with Coverage/All/<backend>`: one controller call with the 8 `test_tsvc_coverage[...]` nodes.

The arguments are those of the per-variant test tasks, with all 8 nodes
passed to `-Node`. A `pwsh -File` call binds only one value to the
controller's `[string[]]$Node` parameter. Meta tasks therefore use
`pwsh -NoProfile -Command "& '<controller>' ... -Node @('<id1>',...,'<id8>')"`
(verified with `-PlanOnly` on 2026-12-06). Because the controller path is
embedded in a single-quoted PowerShell string, meta tasks break if the
workspace path contains an apostrophe; this limitation is accepted for this
repository. The dependencies run first, in sequence
(`dependsOrder: sequence`):
- `Build/Host/<backend>`;
- `Build/Qiling/Test/Windows TSVC`;
- both `Verify/... TSVC rootfs` tasks.

The controller then runs the 8 guest tests as heavy nodes in parallel
workers, one emulated TSVC process per variant, and writes one receipt. A
meta task does not invoke the per-variant tasks, so the dependencies run only
once.

### Removed

- `Run/Windows TSVC/Release` and `Run/Windows TSVC/Debug`.
- The `windowsTsvcVariant` input.
- `Test/Qiling/Windows TSVC/{Release,Debug}` and
  `Test/Qiling/Windows TSVC/{Release,Debug}/AllowUnisolated`.

The `Setup/...`, `Verify/...`, `Build/Qiling/Test/Windows TSVC` and
`Collect/TSVC hardware goldens` tasks are unchanged.

## Harness and Controller Changes

### Guest tests cover all variants

- `test_tsvc_matches_golden` and `test_tsvc_coverage` in
  `Qiling/tests/test_windows_tsvc.py` are parametrised over `TSVC_VARIANT_IDS`,
  unconditionally.
- `accepted_tsvc_variants()` and the test that pins it to `()` are removed.
- A variant that does not finish, or does not match, fails its test.

### Explicit-only selection

- A new marker, `explicit_only`, is registered in
  `Qiling/tests/support/markers.py`. It means "run only when selected by exact
  node ID".
- `tier_expression` excludes `explicit_only` for Smoke, Deep and
  Certification.
- `partition_nodes` in `Qiling/tests/tools/run_pytest_lane.py` skips
  `explicit_only` nodes in tier and domain selection, and accepts them in
  exact node selection.
- The controller's `-LastFailed` resolves the previous failures before
  discovery and collects them by exact node ID, so a failed `explicit_only`
  node is re-selected.
- `TSVC_GUEST_NODE_POLICY` gives both guest tests the `explicit_only` marker
  instead of tier `deep`. The guest tests keep their `guest` cost and their
  domain. Each parametrised node requires only its own family's rootfs
  fixture through `requires_rootfs`: `arm64_windows_tsvc` for `arm64-*` and
  `arm64ec_windows_tsvc` for `arm64ec-*`.

### No time bound

- `run_tsvc_guest(timeout_microseconds=None)` runs without a deadline: it
  calls `ql.run()` with no timeout. A positive integer behaves as today; zero,
  negative or a non-integer value is rejected.
- The guest tests pass `timeout_microseconds=None`.
- The default stays `TSVC_GUEST_TIMEOUT_US`, so `profile_tsvc.py` and every
  other caller keep their bounds.
- `run-qiling-tests.ps1 -WallBoundSeconds 0` means no wall bound:
  - the wall-bound checks are skipped;
  - the run plan (`plan.json` in the run root, also written by `-PlanOnly`)
    records `wall_bound_seconds: 0` with `wall_bound: "disabled"`.
- Smoke keeps its 300-second cap: `-Tier smoke` with `-WallBoundSeconds 0`
  still uses 300. Other tasks keep the 21,600-second default.
- The 3.5 GB per-process resident limit and Windows Job supervision are
  unchanged.

### CLI cleanup

- The `run` and `baseline` subcommands of `python -m tests.tools.tsvc` are
  removed, with their helpers and tests:
  - The Run tasks use `qltool` directly.
  - The guest tests own the golden comparison.
- `derive-size` and `golden` remain.

## Reporting and Failures

**Run tasks**
- TSVC's stdout streams to the terminal.
- The exit code is the guest's.
- Emulator errors surface as Qiling's normal error output and fail the task.
- The guest uses the canonical TSVC rootfs, like the other `Run/Windows*`
  tasks. TSVC writes no files; its sources contain no file, process,
  environment or registry calls.
- A hang runs until the user stops the task.

**Test tasks**
- The guest runs from the harness's private staged rootfs copy, whose hashes
  are checked. This is unchanged.
- The golden test reports every mismatched loop. On a crash it also reports
  the stage, PC and the stdout received so far.
- The coverage test reports the C1 and C2 gaps.
- Each run writes one controller receipt under `build/test-runs/qiling/`.
  The receipt records `test_data_isolation: disabled`, and the controller
  prints its usual warning.

## Testing This Change

Fast tests are written first and must fail before the implementation.

- **Tasks** (`Qiling/tests/test_pytest_workspace.py`):
  - The 16 Run tasks have the exact executable, rootfs, profile and hybrid
    arguments, and no `--timeout`.
  - The 32 test tasks each pass exactly one node, `-AllowUnisolated` and
    `-WallBoundSeconds 0`.
  - The 4 meta tasks each pass exactly the 8 nodes of their kind.
  - Each task depends only on the `Verify` task of its own family. Meta tasks
    depend on both.
  - The removed labels and the `windowsTsvcVariant` input are absent.
- **Markers** (`Qiling/tests/test_pytest_markers.py`, `Qiling/tests/test_pytest_lane.py`):
  - `explicit_only` is excluded from every tier expression and from tier and
    domain partitioning.
  - Exact node selection accepts it.
  - The TSVC routing test shows the guest nodes in no tier.
- **Collection:** each guest test collects exactly the 8 variants.
- **Timeout:**
  - `None` reaches `ql.run` without a timeout, tested with a fake Qiling.
  - A positive value passes through unchanged.
  - Zero and negative values are rejected.
- **Controller:**
  - `-WallBoundSeconds 0` yields an unbounded run plan.
  - Smoke still caps at 300 seconds.
- **CLI:** `run` and `baseline` are rejected; `derive-size` and `golden`
  still parse.

Verification after implementation:

1. The fast `windows_tsvc`, workspace, marker and lane tests, on Release and
   Debug.
2. Plan-only Smoke and Deep runs that select no TSVC guest node.
3. One real `Run/TSVC/arm64-mt-precise/Release` and one real
   `Test/Qiling/Windows TSVC/arm64-mt-precise/Release`. Reaching an emulator
   gap is expected and recorded; it is not a failure of this change.

Running all 8 variants on both backends validates the emulator, not these
tasks, and is not part of accepting this change.

## Documentation

- `docs/testing-overview.md`: replace the TSVC task row and the
  "TSVC Phase 1 boundary" text that refers to accepted variants.
- `docs/superpowers/specs/2026-11-19-windows-arm64-tsvc-e2e-design.md`:
  update the task table and add a note that this design supersedes the run
  and test task sections.
- The `explicit_only` marker is documented next to the other markers.
