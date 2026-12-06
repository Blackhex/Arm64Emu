# TSVC Run and Test Tasks Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the prompting TSVC tasks with one plain-emulation Run task and two test tasks (with and without coverage) per TSVC variant and backend. Add `All/<backend>` meta tasks. Nothing is isolated and nothing has a time bound.

**Architecture:**
- **Selection.** A new `explicit_only` selection tier keeps the TSVC guest tests out of every Smoke/Deep/Certification run. Exact `-Node` selection still runs them.
- **Time bounds.** The controller treats `-WallBoundSeconds 0` as "no wall bound". The TSVC guest runner accepts `timeout_microseconds=None` as "no guest deadline".
- **Tasks.** Run tasks call `qltool run` directly. Test tasks call the controller with exact node IDs.
- **Removed.** The CLI `run` and `baseline` subcommands go away. Golden evaluation moves into `tests/support/tsvc.py`, where the guest test uses it.

**Tech Stack:**
- Python 3.13, pytest, pytest-xdist;
- PowerShell 7 (`.vscode/run-qiling-tests.ps1`);
- VS Code `tasks.json`;
- Qiling `qltool`.

**Spec:** [TSVC Run and Test Tasks Design](../specs/2026-12-06-tsvc-run-tasks-design.md)

## Global Constraints

- Tasks exist only per variant and backend; there are no variant prompts and no `/AllowUnisolated` task names.
  - Variants: `arm64-mt-precise`, `arm64-mt-fast`, `arm64-md-precise`, `arm64-md-fast`, `arm64ec-mt-precise`, `arm64ec-mt-fast`, `arm64ec-md-precise`, `arm64ec-md-fast`.
  - Backends: `Release`, `Debug`.
- Run tasks: `qltool run`, no `--timeout`, no coverage, no golden comparison.
- Test tasks:
  - pass `-AllowUnisolated -WallBoundSeconds 0` inside the task;
  - per-variant tasks pass exactly one `-Node`; meta tasks pass the 8 nodes of one kind.
- TSVC guest tests:
  - cover all 8 variants;
  - run only by exact node selection, never in a tier;
  - have no guest time bound.
- The benchmark size (`Qiling/examples/src/windows/tsvc/tsvc_size_min.h`) does not change.
- No TSVC timeout, golden, tolerance, fixture or CPU-model changes, except the guest-test timeout removal specified here.
- ARM64EC uses Qiling's default scalar mode; candidate mode stays private to `profile_tsvc.py`.
- Run Qiling tests only through `.vscode/run-qiling-tests.ps1` with `-Live -AllowUnisolated -FastWorkers logical`.
- Every fast node added, removed or renamed must be reflected in `Qiling/tests/manifests/local-smoke.json`. The test `tests/test_pytest_markers.py::test_tracked_smoke_manifest_exactly_matches_native_fast_and_smoke_collection` enforces this.
- Commit in the Qiling submodule first, then in the parent repository with the updated `Qiling` gitlink. Every commit ends with the trailer `Co-authored-by: Copilot <223556219+Copilot@users.noreply.github.com>`.
- Never run `git add -f` and never stage `.superpowers/`.

---

## File Structure

| File | Responsibility | Tasks |
| --- | --- | --- |
| `Qiling/tests/support/markers.py` | Marker registry, tier markers and expressions | 1 |
| `Qiling/pyproject.toml` | Static pytest marker registration | 1 |
| `Qiling/tests/tools/run_pytest_lane.py` | Lane partitioning by tier and exact nodes | 1 |
| `.vscode/run-qiling-tests.ps1` | Controller tier selection and wall bound | 1, 2 |
| `Qiling/tests/test_pytest_markers.py`, `Qiling/tests/test_pytest_lane.py`, `Qiling/tests/test_pytest_workspace.py` | Selection, controller and task contracts | 1, 2, 4 |
| `Qiling/tests/support/tsvc.py` | Guest runner, guest-node policy, golden evaluation | 3 |
| `Qiling/tests/tools/tsvc.py` | TSVC CLI (`derive-size`, `golden` only) | 3 |
| `Qiling/tests/test_windows_tsvc.py` | TSVC harness tests and guest tests | 3 |
| `Qiling/tests/manifests/local-smoke.json` | Exact Smoke node inventory | 1–4 |
| `.vscode/tasks.json` | The 52 TSVC tasks | 4 |
| `docs/testing-overview.md`, `docs/test-writing-practices.md`, `docs/superpowers/specs/2026-11-19-windows-arm64-tsvc-e2e-design.md` | Documentation | 1, 4 |

### Smoke manifest entry template

Each new fast node ID gets one entry like this in the `nodes` array of `Qiling/tests/manifests/local-smoke.json`. Use the node's `domain` (`domain_core` or `domain_windows_tsvc`) and a one-line rationale. Keep the array order the file uses (grouped by test file, in collection order):

```json
{
  "node_id": "tests/test_pytest_lane.py::test_example",
  "host": "windows",
  "cost": "fast",
  "domain": "domain_core",
  "family": null,
  "fixtures": [],
  "rationale": "Exact fast-cost contract with test-local inputs; no guest fixture acquisition during collection.",
  "measured_seconds": {},
  "admission": "included-by-fast-cost-contract"
}
```

The manifest test prints `Missing Smoke IDs:` and `Stale Smoke IDs:`. Add an entry for every missing ID and delete every stale ID.

### Test command

```powershell
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Live -AllowUnisolated -FastWorkers logical -Node @(<node ids>)
```

Node IDs are relative to `Qiling/`, for example `tests/test_pytest_markers.py::test_tier_expressions_keep_certification_out_of_smoke_and_deep`. The run prints `Combined Release/deep outcome: passed|failed; evidence: <run root>`. Failure details are in the lane logs under that run root.

---

### Task 1: `explicit_only` selection tier

**Files:**
- Modify: `Qiling/tests/support/markers.py` (`TIER_MARKERS`, `REGISTERED_MARKERS`, `MarkerMetadata.tier`, `tier_expression`)
- Modify: `Qiling/pyproject.toml` (`[tool.pytest.ini_options] markers`)
- Modify: `Qiling/tests/tools/run_pytest_lane.py` (`CollectionItem.tier` literal at line ~67; `partition_nodes` at line ~245)
- Modify: `.vscode/run-qiling-tests.ps1` (`Test-TierSelection` at line ~363)
- Test: `Qiling/tests/test_pytest_markers.py`, `Qiling/tests/test_pytest_lane.py`, `Qiling/tests/test_pytest_workspace.py`
- Modify: `Qiling/tests/manifests/local-smoke.json`
- Modify: `docs/test-writing-practices.md`, `docs/testing-overview.md` (marker description)

**Interfaces:**
- Produces:
  - the pytest marker `explicit_only`, which is a tier marker (mutually exclusive with `smoke` and `certification`);
  - the collection-manifest `tier` value `"explicit_only"`;
  - `tier_expression(tier)` now always ends with `and not explicit_only`.
- Consumed by Task 3, which marks the TSVC guest tests.

- [ ] **Step 1: Write the failing marker tests.** In `Qiling/tests/test_pytest_markers.py`, replace the body of `test_tier_expressions_keep_certification_out_of_smoke_and_deep` and `test_lane_expression_combines_tier_host_and_domain_filters`, and add one test after them:

```python
def test_tier_expressions_keep_certification_out_of_smoke_and_deep():
    assert tier_expression("smoke") == (
        "(fast or smoke) and not certification and not requires_elf and not retired_non_windows"
        " and not explicit_only"
    )
    assert tier_expression("deep") == (
        "not certification and not requires_elf and not retired_non_windows and not explicit_only"
    )
    assert tier_expression("certification") == (
        "not requires_elf and not retired_non_windows and not explicit_only"
    )


def test_lane_expression_combines_tier_host_and_domain_filters():
    assert lane_expression(host="windows", tier="smoke", domain="domain_core") == (
        "(fast or smoke) and not certification and not requires_elf and not retired_non_windows"
        " and not explicit_only and (not host_linux) and domain_core"
    )
    with pytest.raises(ValueError, match="unknown host lane"):
        lane_expression(host="linux", tier="deep", domain=None)


def test_explicit_only_is_an_exclusive_tier_marker():
    metadata = validate_marker_set(("guest", "explicit_only", "domain_windows_tsvc"))
    assert metadata.tier == "explicit_only"
    for conflicting in ("smoke", "certification"):
        with pytest.raises(ValueError, match="at most one tier marker"):
            validate_marker_set(("guest", "explicit_only", conflicting, "domain_core"))
```

- [ ] **Step 2: Write the failing lane test.** In `Qiling/tests/test_pytest_lane.py`, add this after `test_partition_nodes_rejects_an_explicit_elf_node`:

```python
@pytest.mark.parametrize("tier", ("smoke", "deep", "certification"))
def test_partition_nodes_selects_explicit_only_nodes_only_by_exact_id(tmp_path: Path, tier: str):
    explicit = _entry("tests/test_lane.py::test_explicit", cost="guest", tier="explicit_only")
    ordinary = _entry("tests/test_lane.py::test_ordinary", cost="guest", tier="deep")

    by_tier = partition_nodes(_lane_request(tmp_path, tier=tier), (explicit, ordinary))
    by_node = partition_nodes(
        _lane_request(tmp_path, tier=tier, nodes=(explicit["node_id"],)), (explicit, ordinary)
    )

    assert explicit["node_id"] not in by_tier[0] + by_tier[1]
    assert by_node == ((), (explicit["node_id"],))
```

- [ ] **Step 3: Write the failing controller test.** In `Qiling/tests/test_pytest_workspace.py`, add this after `test_controller_plan_reports_the_effective_whole_run_wall_bound`:

```python
@pytest.mark.fast
@pytest.mark.parametrize("tier", ("smoke", "deep", "certification"))
def test_controller_selects_explicit_only_nodes_only_by_exact_id(tmp_path: Path, tier: str):
    explicit = {"node_id": "tests/test_example.py::test_explicit", "cost": "guest",
                "host": "windows", "domain": "domain_core", "tier": "explicit_only"}
    ordinary = {"node_id": "tests/test_example.py::test_ordinary", "cost": "fast",
                "host": "windows", "domain": "domain_core", "tier": "deep"}

    completed, plan_path = _controller_plan_only(
        tmp_path / "tier", windows_items=[explicit, ordinary], wsl_items=[], tier=tier)
    assert completed.returncode == 0, completed.stderr
    selected = [entry["node_id"] for entry in json.loads(plan_path.read_text(encoding="utf-8-sig"))["selected"]]
    assert explicit["node_id"] not in selected

    completed, plan_path = _controller_plan_only(
        tmp_path / "node", windows_items=[explicit, ordinary], wsl_items=[], tier=tier,
        extra_args=["-Node", explicit["node_id"]])
    assert completed.returncode == 0, completed.stderr
    selected = [entry["node_id"] for entry in json.loads(plan_path.read_text(encoding="utf-8-sig"))["selected"]]
    assert selected == [explicit["node_id"]]
```

The two `_controller_plan_only` calls need separate directories; the test creates `tier/` and `node/` under `tmp_path` for them. Add these two lines at the top of the test body:

```python
    (tmp_path / "tier").mkdir()
    (tmp_path / "node").mkdir()
```

- [ ] **Step 4: Run the new and changed tests and confirm RED.**

```powershell
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Live -AllowUnisolated -FastWorkers logical -Node @(
  'tests/test_pytest_markers.py::test_tier_expressions_keep_certification_out_of_smoke_and_deep',
  'tests/test_pytest_markers.py::test_lane_expression_combines_tier_host_and_domain_filters',
  'tests/test_pytest_markers.py::test_explicit_only_is_an_exclusive_tier_marker',
  'tests/test_pytest_lane.py::test_partition_nodes_selects_explicit_only_nodes_only_by_exact_id[smoke]',
  'tests/test_pytest_lane.py::test_partition_nodes_selects_explicit_only_nodes_only_by_exact_id[deep]',
  'tests/test_pytest_lane.py::test_partition_nodes_selects_explicit_only_nodes_only_by_exact_id[certification]',
  'tests/test_pytest_workspace.py::test_controller_selects_explicit_only_nodes_only_by_exact_id[smoke]',
  'tests/test_pytest_workspace.py::test_controller_selects_explicit_only_nodes_only_by_exact_id[deep]',
  'tests/test_pytest_workspace.py::test_controller_selects_explicit_only_nodes_only_by_exact_id[certification]')
```

Expected: FAIL.
- The expression strings lack `not explicit_only`.
- `validate_marker_set` raises `unknown marker` or treats `explicit_only` as non-policy.
- The lane and controller select the explicit node by tier.

- [ ] **Step 5: Implement the marker.** In `Qiling/tests/support/markers.py`:

```python
TIER_MARKERS = frozenset({"smoke", "certification", "explicit_only"})
```

Add this entry to `REGISTERED_MARKERS`, right after `"certification"`:

```python
    "explicit_only": "runs only when selected by exact node ID; excluded from every tier",
```

Change `MarkerMetadata`:

```python
    tier: Literal["deep", "smoke", "certification", "explicit_only"]
```

Replace `tier_expression`:

```python
def tier_expression(tier: str) -> str:
    excluded = "not requires_elf and not retired_non_windows and not explicit_only"
    if tier == "smoke":
        return f"(fast or smoke) and not certification and {excluded}"
    if tier == "deep":
        return f"not certification and {excluded}"
    if tier == "certification":
        return excluded
    raise ValueError(f"unknown tier: {tier}")
```

In `Qiling/pyproject.toml`, add this line after `"certification: ..."` in `markers`:

```toml
	"explicit_only: runs only when selected by exact node ID; excluded from every tier",
```

- [ ] **Step 6: Implement lane partitioning.** In `Qiling/tests/tools/run_pytest_lane.py`, change the `CollectionItem` tier annotation at line ~67:

```python
	tier: Literal["deep", "smoke", "certification", "explicit_only"]
```

In `partition_nodes`, in the `else:` branch, insert this as its first statement, before the host check:

```python
			if metadata.tier == "explicit_only":
				continue
```

- [ ] **Step 7: Implement controller selection.** In `.vscode/run-qiling-tests.ps1`, insert this as the first statement inside `function Test-TierSelection`, after its `param(...)`:

```powershell
    if ($Item.tier -eq 'explicit_only') {
        return $Node.Count -gt 0
    }
```

- [ ] **Step 8: Update the Smoke manifest.** Add an entry from the template for each new fast node ID:
  - the three `test_partition_nodes_selects_explicit_only_nodes_only_by_exact_id[...]` IDs;
  - the three `test_controller_selects_explicit_only_nodes_only_by_exact_id[...]` IDs;
  - `tests/test_pytest_markers.py::test_explicit_only_is_an_exclusive_tier_marker`.

All use `domain_core`.

- [ ] **Step 9: Document the marker.**
  - In `docs/test-writing-practices.md`, add this to the tier marker list: "`explicit_only` excludes a node from Smoke, Deep and Certification; it runs only when its exact node ID is selected, for example by a dedicated task."
  - In `docs/testing-overview.md`, add the same sentence to the tier table text that follows the Smoke/Deep/Certification rows.

- [ ] **Step 10: Run the tests and confirm GREEN.** Rerun the Step 4 command and the manifest and registration tests:

```powershell
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Live -AllowUnisolated -FastWorkers logical -Node @(
  'tests/test_pytest_markers.py::test_tracked_smoke_manifest_exactly_matches_native_fast_and_smoke_collection',
  'tests/test_pytest_markers.py::test_pyproject_marker_descriptions_match_runtime_registration')
```

Expected: all PASS. Repeat both commands with `-Backend Debug`.

- [ ] **Step 11: Commit.**

```powershell
git -C Qiling add tests/support/markers.py pyproject.toml tests/tools/run_pytest_lane.py tests/test_pytest_markers.py tests/test_pytest_lane.py tests/test_pytest_workspace.py tests/manifests/local-smoke.json
git -C Qiling commit -m "test: add an explicit-only selection tier" -m "Co-authored-by: Copilot <223556219+Copilot@users.noreply.github.com>"
git add Qiling .vscode/run-qiling-tests.ps1 docs/test-writing-practices.md docs/testing-overview.md
git commit -m "test: select explicit-only nodes only by exact node id" -m "Co-authored-by: Copilot <223556219+Copilot@users.noreply.github.com>"
```

---

### Task 2: Unbounded controller wall time

**Files:**
- Modify: `.vscode/run-qiling-tests.ps1` (the `WallBoundSeconds` parameter at line ~23; the Smoke cap at line ~103; the plan document at line ~617)
- Test: `Qiling/tests/test_pytest_workspace.py` (`test_controller_plan_reports_the_effective_whole_run_wall_bound` at line ~4966)
- Modify: `Qiling/tests/manifests/local-smoke.json`

**Interfaces:**
- Produces:
  - `run-qiling-tests.ps1 -WallBoundSeconds 0`, meaning no wall bound for Deep and Certification, while Smoke stays capped at 300 seconds;
  - run-plan fields `wall_bound_seconds` (0 when disabled) and `wall_bound` (`"disabled"` or `"enforced"`).
- Consumed by Task 4, whose test tasks pass `-WallBoundSeconds 0`.

- [ ] **Step 1: Write the failing test.** Replace the parametrisation and body of `test_controller_plan_reports_the_effective_whole_run_wall_bound`:

```python
@pytest.mark.fast
@pytest.mark.parametrize(
    "tier,requested,expected,mode",
    (("smoke", 900, 300, "enforced"), ("smoke", 25, 25, "enforced"), ("deep", 900, 900, "enforced"),
     ("smoke", None, 300, "enforced"), ("deep", None, 21600, "enforced"),
     ("smoke", 0, 300, "enforced"), ("deep", 0, 0, "disabled"), ("certification", 0, 0, "disabled")),
)
def test_controller_plan_reports_the_effective_whole_run_wall_bound(
    tmp_path: Path, tier: str, requested: int | None, expected: int, mode: str,
):
    item = {"node_id": "tests/test_example.py::test_case", "cost": "fast",
            "host": "windows", "domain": "domain_core", "tier": "deep"}
    completed, plan_path = _controller_plan_only(
        tmp_path, windows_items=[item], wsl_items=[], tier=tier,
        extra_args=[] if requested is None else ["-WallBoundSeconds", str(requested)])

    assert completed.returncode == 0, completed.stderr
    plan = json.loads(plan_path.read_text(encoding="utf-8-sig"))
    assert plan["wall_bound_seconds"] == expected
    assert plan["wall_bound"] == mode
```

- [ ] **Step 2: Run it and confirm RED.**

```powershell
$ids = @('smoke-900-300-enforced','smoke-25-25-enforced','deep-900-900-enforced','smoke-None-300-enforced','deep-None-21600-enforced','smoke-0-300-enforced','deep-0-0-disabled','certification-0-0-disabled') |
  ForEach-Object { "tests/test_pytest_workspace.py::test_controller_plan_reports_the_effective_whole_run_wall_bound[$_]" }
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Live -AllowUnisolated -FastWorkers logical -Node $ids
```

Expected: FAIL.
- The 0 cases fail at the `ValidateRange(1, ...)` parameter check.
- Every case fails `plan["wall_bound"]` with `KeyError`.

- [ ] **Step 3: Implement.** In `.vscode/run-qiling-tests.ps1`, change the parameter:

```powershell
    # 0 disables the whole-run wall bound (Smoke still caps at 300 seconds).
    [ValidateRange(0, 2147483647)]
    [int]$WallBoundSeconds = 21600,
```

Replace the Smoke cap block (`if ($Tier -eq 'smoke' -and $WallBoundSeconds -gt 300) { ... }`) with:

```powershell
if ($Tier -eq 'smoke' -and ($WallBoundSeconds -eq 0 -or $WallBoundSeconds -gt 300)) {
    $WallBoundSeconds = 300
}
$script:WallBoundDisabled = $WallBoundSeconds -eq 0
if ($script:WallBoundDisabled) {
    # Every deadline computation multiplies by 1000 into an Int32; about 23 days keeps that in range.
    $WallBoundSeconds = 2000000
}
```

In the plan document (the ordered hash containing `wall_bound_seconds = $WallBoundSeconds`, line ~617), replace that line with:

```powershell
        wall_bound_seconds = $(if ($script:WallBoundDisabled) { 0 } else { $WallBoundSeconds })
        wall_bound = $(if ($script:WallBoundDisabled) { 'disabled' } else { 'enforced' })
```

- [ ] **Step 4: Update the Smoke manifest.**
  - Delete the five old IDs `...wall_bound[smoke-900-300]`, `[smoke-25-25]`, `[deep-900-900]`, `[smoke-None-300]` and `[deep-None-21600]`.
  - Add the eight new IDs listed in Step 2 using the template, with `domain_core`.

- [ ] **Step 5: Run the tests and confirm GREEN.** Rerun the Step 2 command, plus `tests/test_pytest_markers.py::test_tracked_smoke_manifest_exactly_matches_native_fast_and_smoke_collection`, on Release and Debug. Expected: PASS.

- [ ] **Step 6: Commit.**

```powershell
git -C Qiling add tests/test_pytest_workspace.py tests/manifests/local-smoke.json
git -C Qiling commit -m "test: pin the unbounded controller wall time" -m "Co-authored-by: Copilot <223556219+Copilot@users.noreply.github.com>"
git add Qiling .vscode/run-qiling-tests.ps1
git commit -m "test: let -WallBoundSeconds 0 disable the controller wall bound" -m "Co-authored-by: Copilot <223556219+Copilot@users.noreply.github.com>"
```

---

### Task 3: TSVC guest tests and CLI cleanup

**Files:**
- Modify: `Qiling/tests/support/tsvc.py`:
  - `TSVC_GUEST_NODE_POLICY` (line ~76);
  - `accepted_tsvc_variants` (line ~424);
  - `run_tsvc_guest` (line ~977);
  - `_run_tsvc` (line ~1022) and the `ql.run` call (line ~1118);
  - new `TsvcGoldenEvaluation` / `evaluate_tsvc_golden`.
- Modify: `Qiling/tests/tools/tsvc.py`:
  - remove `_evaluate_receipt`, `_execution_error`, `_run_result`, `_run_command` and `_baseline_command`;
  - remove the `run` and `baseline` parsers and their branches in `main`;
  - remove `guest_runner` and `hardware_golden_path` from `TsvcCliServices` only if nothing else uses them.
- Modify: `Qiling/tests/test_windows_tsvc.py`:
  - guest tests (line ~5220);
  - `_tsvc_guest_policy`;
  - the CLI tests at lines ~4754–5130;
  - the `accepted_tsvc_variants` assertion at line ~3555.
- Modify: `Qiling/tests/test_pytest_markers.py` (`test_tsvc_collection_routes_synthetic_and_guest_nodes_to_exact_tiers_and_fixtures`)
- Modify: `Qiling/tests/manifests/local-smoke.json`

**Interfaces:**
- Consumes: the `explicit_only` marker (Task 1).
- Produces:
  - `run_tsvc_guest(variant, backend, *, coverage=..., trace=False, instrumentation=None, timeout_microseconds: int | None = TSVC_GUEST_TIMEOUT_US, arm64ec_blocks=None) -> GuestReceipt`. `None` means no guest deadline.
  - `evaluate_tsvc_golden(receipt: GuestReceipt, *, golden_path: Path, hardware_golden_path: Path) -> TsvcGoldenEvaluation`.
  - `TsvcGoldenEvaluation(success: bool, comparison: dict)`.
  - The nodes `tests/test_windows_tsvc.py::test_tsvc_matches_golden[<variant>]` and `tests/test_windows_tsvc.py::test_tsvc_coverage[<variant>]` for all 8 variants. Their tier is `explicit_only`, their cost is `guest`, and their fixtures are `["arm64_windows_tsvc", "arm64ec_windows_tsvc"]`.
- Consumed by Task 4: those node IDs.

- [ ] **Step 1: Write the failing routing test.** In `Qiling/tests/test_pytest_markers.py`, change `test_tsvc_collection_routes_synthetic_and_guest_nodes_to_exact_tiers_and_fixtures`:
  - **Policy:** set both entries of `expected_guest_policy` to `"tier": "explicit_only"`.
  - **Per-item check:** replace `assert item["tier"] == "deep"` with `assert item["tier"] == "explicit_only"`.
  - **Node set:** append this after the `for item in items:` loop:

```python
    guest_ids = {item["node_id"] for item in items if item["cost"] == "guest"}
    assert guest_ids == {
        f"tests/test_windows_tsvc.py::{name}[{variant}]"
        for name in expected_guest_policy
        for variant in tsvc_support.TSVC_VARIANT_IDS
    }
```

- [ ] **Step 2: Write the failing harness tests.** In `Qiling/tests/test_windows_tsvc.py`:
  - Delete the line `assert tsvc_support.accepted_tsvc_variants() == ()` (line ~3555).
  - Add these fast tests after `test_tsvc_guest_runner_enforces_execution_and_diagnostic_contracts`:

```python
@pytest.mark.fast
@pytest.mark.parametrize(("requested", "passed"), ((None, 0), (7_000_000, 7_000_000)))
def test_tsvc_guest_runner_passes_the_requested_guest_deadline(requested, passed):
    calls = []

    def fake_run(variant, backend, **kwargs):
        calls.append(kwargs["timeout_microseconds"])
        return "receipt"

    with mock.patch.object(tsvc_support, "_run_tsvc", side_effect=fake_run):
        assert tsvc_support.run_tsvc_guest(
            TSVC_VARIANT_IDS[0], "Release", coverage=False, timeout_microseconds=requested,
        ) == "receipt"
    assert calls == [passed]


@pytest.mark.fast
@pytest.mark.parametrize("requested", (0, -1, 1.5, True))
def test_tsvc_guest_runner_rejects_invalid_guest_deadlines(requested):
    with pytest.raises(ValueError, match="timeout_microseconds"):
        tsvc_support.run_tsvc_guest(
            TSVC_VARIANT_IDS[0], "Release", coverage=False, timeout_microseconds=requested,
        )


@pytest.mark.fast
def test_tsvc_cli_has_no_guest_run_commands():
    from tests.tools import tsvc as tsvc_cli

    for arguments in (
        ("run", "--variant", TSVC_VARIANT_IDS[0], "--backend", "Release"),
        ("baseline", "--backend", "Release"),
    ):
        with pytest.raises(SystemExit):
            tsvc_cli.main(arguments)
```

The fake replaces `_run_tsvc`, so it records the value that `run_tsvc_guest` forwards. `run_tsvc_guest` translates `None` into Qiling's "no deadline" value, `0`, before forwarding (Step 5c). `_run_tsvc` keeps taking an `int` and passes it straight to `ql.run(timeout=...)`.

- [ ] **Step 3: Write the failing golden-evaluation tests.** These replace the CLI-level `run` tests.
  - Delete:
    - `test_tsvc_cli_validation_failure_preserves_guest_receipt`;
    - `test_tsvc_cli_cleanup_failure_does_not_replace_execution_receipt`;
    - `test_tsvc_cli_construction_failure_has_no_run_receipt`.
  - In `test_tsvc_cli_validates_modes_and_reports_all_guest_results`:
    - remove the `("run", ...)` and `("baseline", ...)` tuples from the rejected-argument loop;
    - remove everything from `run_stdout = io.StringIO()` up to, but not including, `default_services = tsvc_cli.default_services()`;
    - delete that `default_services` assertion;
    - rename the test to `test_tsvc_cli_validates_modes_and_reports_derive_size_and_golden`.
  - Convert `test_tsvc_cli_guest_comparison_uses_fresh_hardware_and_ucrt_policy` into `test_tsvc_golden_evaluation_uses_fresh_hardware_and_ucrt_policy`. Replace each block of the form

```python
    matched_stdout = io.StringIO()
    assert tsvc_cli.main(("run", "--variant", VARIANT, "--backend", "Release"), services=services, stdout=matched_stdout) == 0
    assert json.loads(matched_stdout.getvalue())["comparison"]["oracle"] == EXPECTED
```

    with

```python
    evaluation = tsvc_support.evaluate_tsvc_golden(
        services.guest_runner(VARIANT, "Release", coverage=False, trace=False),
        golden_path=services.golden_path,
        hardware_golden_path=services.hardware_golden_path,
    )
    assert evaluation.success
    assert evaluation.comparison["oracle"] == EXPECTED
```

    `VARIANT` and `EXPECTED` keep the values each block uses today. Where a block asserts exit code `1`, assert `not evaluation.success` instead of `evaluation.success`. The test keeps calling `tsvc_cli.main(("golden", "--write"), ...)` to produce the golden.
  - Add one test for a failed comparison:

```python
@pytest.mark.fast
def test_tsvc_golden_evaluation_reports_every_mismatched_loop(private_lane_temp_base: Path):
    from tests.tools import tsvc as tsvc_cli

    services, observed = _tsvc_cli_services(tsvc_cli, private_lane_temp_base)
    assert tsvc_cli.main(("golden", "--write"), services=services) == 0
    variant = TSVC_VARIANT_IDS[0]
    checksums = tuple(
        "999.000000" if index == len(EXPECTED_TSVC_LOOP_NAMES) - 1 else f"{index}.000000"
        for index in range(len(EXPECTED_TSVC_LOOP_NAMES))
    )
    observed["guest_outputs"][variant] = _tsvc_output(EXPECTED_TSVC_LOOP_NAMES, checksums=checksums)

    evaluation = tsvc_support.evaluate_tsvc_golden(
        services.guest_runner(variant, "Release", coverage=False, trace=False),
        golden_path=services.golden_path,
        hardware_golden_path=services.hardware_golden_path,
    )

    assert not evaluation.success
    assert evaluation.comparison["matched"] == len(EXPECTED_TSVC_LOOP_NAMES) - 1
    assert [item["name"] for item in evaluation.comparison["mismatches"]] == [EXPECTED_TSVC_LOOP_NAMES[-1]]
```

- [ ] **Step 4: Run the tests and confirm RED.**

```powershell
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Live -AllowUnisolated -FastWorkers logical -Node @(
  'tests/test_pytest_markers.py::test_tsvc_collection_routes_synthetic_and_guest_nodes_to_exact_tiers_and_fixtures',
  'tests/test_windows_tsvc.py::test_tsvc_guest_runner_passes_the_requested_guest_deadline[None-0]',
  'tests/test_windows_tsvc.py::test_tsvc_guest_runner_passes_the_requested_guest_deadline[7000000-7000000]',
  'tests/test_windows_tsvc.py::test_tsvc_guest_runner_rejects_invalid_guest_deadlines[0]',
  'tests/test_windows_tsvc.py::test_tsvc_guest_runner_rejects_invalid_guest_deadlines[-1]',
  'tests/test_windows_tsvc.py::test_tsvc_guest_runner_rejects_invalid_guest_deadlines[1.5]',
  'tests/test_windows_tsvc.py::test_tsvc_guest_runner_rejects_invalid_guest_deadlines[True]',
  'tests/test_windows_tsvc.py::test_tsvc_cli_has_no_guest_run_commands',
  'tests/test_windows_tsvc.py::test_tsvc_golden_evaluation_reports_every_mismatched_loop',
  'tests/test_windows_tsvc.py::test_tsvc_golden_evaluation_uses_fresh_hardware_and_ucrt_policy')
```

Expected: FAIL.
- The routing test sees zero guest nodes.
- `None` is rejected.
- `run` is still accepted.
- `evaluate_tsvc_golden` does not exist.

If collection reports a node ID as missing (parametrised IDs are generated by pytest), run `python -m pytest --collect-only -q tests/test_windows_tsvc.py -k "deadline"` from `Qiling/`, with `PYTHONPATH` set as in the workspace tasks, and use the printed IDs.

- [ ] **Step 5: Implement the support changes.** In `Qiling/tests/support/tsvc.py`:

  **5a. Policy.** Give both entries of `TSVC_GUEST_NODE_POLICY` the tier `"explicit_only"`:

```python
TSVC_GUEST_NODE_POLICY: Mapping[str, Mapping[str, object]] = MappingProxyType({
    "test_tsvc_matches_golden": MappingProxyType({
        "tier": "explicit_only",
        "fixtures": ("arm64_windows_tsvc", "arm64ec_windows_tsvc"),
    }),
    "test_tsvc_coverage": MappingProxyType({
        "tier": "explicit_only",
        "fixtures": ("arm64_windows_tsvc", "arm64ec_windows_tsvc"),
    }),
})
```

  **5b. Remove `accepted_tsvc_variants`.** Delete the function.

  **5c. Guest deadline.** In `run_tsvc_guest`, change the parameter to `timeout_microseconds: int | None = TSVC_GUEST_TIMEOUT_US`, and replace the validation and forwarding with:

```python
    if timeout_microseconds is None:
        guest_timeout = 0  # Qiling's ql.run(timeout=0) runs without a deadline.
    elif type(timeout_microseconds) is not int or timeout_microseconds <= 0:
        raise ValueError("timeout_microseconds must be a positive integer or None")
    else:
        guest_timeout = timeout_microseconds
    return _run_tsvc(
        variant,
        backend,
        instrumentation=instrumentation,
        timeout_microseconds=guest_timeout,
        profile_audit_compatible=profile_audit_compatible,
        arm64ec_blocks=arm64ec_blocks,
    )
```

  `GuestReceipt.timeout_microseconds` then records `0` for an unbounded run.

  **5d. Golden evaluation.** Add this below `select_tsvc_oracle`:

```python
@dataclass(frozen=True)
class TsvcGoldenEvaluation:
    success: bool
    comparison: dict


def evaluate_tsvc_golden(
    receipt: GuestReceipt,
    *,
    golden_path: Path,
    hardware_golden_path: Path,
) -> TsvcGoldenEvaluation:
    loops = parse_tsvc_output(receipt.raw_stdout, TSVC_LOOP_NAMES)
    if loops != receipt.loops:
        raise ValueError("TSVC guest receipt parsed loops do not match raw stdout")
    golden = load_tsvc_golden(golden_path, executable_sha256=None)
    oracle = select_tsvc_oracle(receipt, golden, hardware_golden_path)
    mismatches = compare_tsvc_loops(
        loops,
        oracle.loops,
        fast_tolerance=oracle.fast_tolerance,
        tolerance_names=oracle.tolerance_names,
    )
    return TsvcGoldenEvaluation(
        success=receipt.exit_observed and receipt.exit_code == 0 and not mismatches,
        comparison={
            "matched": len(loops) - len(mismatches),
            "mismatches": [
                {"name": item.name, "expected": item.expected,
                 "actual": item.actual, "reason": item.reason}
                for item in mismatches
            ],
            "oracle": {
                "source": oracle.source,
                "reason": oracle.reason,
                "fallback_loops": list(oracle.fallback_loops),
            },
        },
    )
```

  Add `dataclass` to the `dataclasses` import if it is not imported yet.

- [ ] **Step 6: Implement the CLI cleanup.** In `Qiling/tests/tools/tsvc.py`:
  - Delete `_evaluate_receipt`, `_execution_error`, `_run_result`, `_run_command` and `_baseline_command`.
  - In `_parser`, delete the `run` and `baseline` sub-parsers.
  - In `main`, delete the `if options.command == "run":` branch and the final `return _baseline_command(...)`, so `main` ends with the `golden` branch. Then add:

```python
    raise AssertionError(f"unhandled TSVC command: {options.command}")
```

  - Remove imports that are no longer used: `math`, `TsvcGuestConstructionError`, `TsvcGuestExecutionError`, `compare_tsvc_loops`, `parse_tsvc_output`, `select_tsvc_oracle`, `run_tsvc_guest`, `TSVC_BACKENDS`. Check each with `grep` in the file before removing it.
  - Keep `guest_runner` and `hardware_golden_path` in `TsvcCliServices`, because `_tsvc_cli_services` and the converted tests still use them. In `default_services`, keep `guest_runner=run_tsvc_guest` by importing `run_tsvc_guest` again if it was removed.

- [ ] **Step 7: Implement the guest tests.** In `Qiling/tests/test_windows_tsvc.py`, replace everything from `_ACCEPTED_TSVC_VARIANTS = ...` to the end of `test_tsvc_coverage` with:

```python
def _tsvc_guest_policy(node_name: str):
    policy = tsvc_support.TSVC_GUEST_NODE_POLICY[node_name]
    if policy["tier"] != "explicit_only":
        raise ValueError(f"unsupported TSVC guest tier: {policy['tier']}")

    def apply(function):
        marked = pytest.mark.explicit_only(pytest.mark.guest(function))
        for fixture in policy["fixtures"]:
            marked = pytest.mark.requires_rootfs(fixture)(marked)
        return marked

    return apply


def _run_tsvc_guest_unbounded(variant: str, *, coverage: bool):
    backend = os.environ.get("ARM64EMU_BACKEND", "Release")
    try:
        return tsvc_support.run_tsvc_guest(
            variant, backend, coverage=coverage, timeout_microseconds=None,
        )
    except tsvc_support.TsvcGuestExecutionError as error:
        pytest.fail(
            f"TSVC {variant} on {backend} stopped: {error}\n"
            + json.dumps(error.receipt.to_result_fields(include_raw_stdout=True), indent=2, sort_keys=True),
            pytrace=False,
        )


@_tsvc_guest_policy("test_tsvc_matches_golden")
@pytest.mark.parametrize("variant", TSVC_VARIANT_IDS)
def test_tsvc_matches_golden(variant: str, workspace_root: Path):
    receipt = _run_tsvc_guest_unbounded(variant, coverage=False)
    evaluation = tsvc_support.evaluate_tsvc_golden(
        receipt,
        golden_path=workspace_root / "Qiling/tests/manifests/tsvc-golden.json",
        hardware_golden_path=workspace_root / "Qiling/tests/manifests/tsvc-hardware-golden.json",
    )
    assert evaluation.success, json.dumps(
        {**receipt.to_result_fields(include_raw_stdout=True), "comparison": evaluation.comparison},
        indent=2, sort_keys=True,
    )


@_tsvc_guest_policy("test_tsvc_coverage")
@pytest.mark.parametrize("variant", TSVC_VARIANT_IDS)
def test_tsvc_coverage(variant: str):
    receipt = _run_tsvc_guest_unbounded(variant, coverage=True)
    assert receipt.coverage_report is not None
    assert receipt.coverage_report.passed, json.dumps(
        receipt.to_result_fields(include_raw_stdout=False), indent=2, sort_keys=True,
    )
```

`TSVC_VARIANT_IDS` is already imported from `tests.support.tsvc` in this module. Add it to the import list if `grep` shows it missing.

- [ ] **Step 8: Update the Smoke manifest.** Run the manifest test, then add each missing fast ID and delete each stale ID as it reports:

```powershell
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Live -AllowUnisolated -FastWorkers logical -Node @('tests/test_pytest_markers.py::test_tracked_smoke_manifest_exactly_matches_native_fast_and_smoke_collection')
```

  - Expected stale IDs: the three deleted `test_tsvc_cli_*_receipt` tests.
  - Expected missing IDs:
    - the deadline tests;
    - `test_tsvc_cli_has_no_guest_run_commands`;
    - `test_tsvc_golden_evaluation_reports_every_mismatched_loop`;
    - `test_tsvc_golden_evaluation_uses_fresh_hardware_and_ucrt_policy`, but only if it is marked `fast`. Keep its existing `host_tool` mark; it is then not in Smoke.

  Use the domain `domain_windows_tsvc` for these entries.

- [ ] **Step 9: Run the tests and confirm GREEN.** Rerun the Step 4 command, the Step 8 command, and these commands, on Release and Debug:

```powershell
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Live -AllowUnisolated -FastWorkers logical -Domain windows_tsvc
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -PlanOnly -Domain windows_tsvc -PlanPath build\qlp\tsvc-deep-plan.json
python -c "import json;p=json.load(open(r'build\qlp\tsvc-deep-plan.json',encoding='utf-8-sig'));print([e['node_id'] for e in p['selected'] if 'test_tsvc_matches_golden' in e['node_id'] or 'test_tsvc_coverage' in e['node_id']])"
```

Expected:
- The domain run passes, with only the known `test_tsvc_arm64ec_registry_validates_the_exact_task2_identity_contract` failure from base.
- The plan check prints `[]`, so no guest node is selected by the Deep tier.

Record the domain run's executed count in the commit message body.

- [ ] **Step 10: Commit.**

```powershell
git -C Qiling add tests/support/tsvc.py tests/tools/tsvc.py tests/test_windows_tsvc.py tests/test_pytest_markers.py tests/manifests/local-smoke.json
git -C Qiling commit -m "test: run TSVC guest tests for every variant only on request" -m "Co-authored-by: Copilot <223556219+Copilot@users.noreply.github.com>"
git add Qiling
git commit -m "chore: update Qiling TSVC guest tests" -m "Co-authored-by: Copilot <223556219+Copilot@users.noreply.github.com>"
```

---

### Task 4: Per-variant TSVC tasks

**Files:**
- Modify: `.vscode/tasks.json`:
  - remove `Run/Windows TSVC/{Release,Debug}`;
  - remove `Test/Qiling/Windows TSVC/{Release,Debug}` and `Test/Qiling/Windows TSVC/{Release,Debug}/AllowUnisolated`;
  - remove the `windowsTsvcVariant` input;
  - add 52 tasks.
- Test: `Qiling/tests/test_pytest_workspace.py`:
  - `test_workspace_pytest_tasks_route_each_tier_and_domain_once` (line ~5971);
  - new `test_workspace_tsvc_tasks_cover_each_variant_and_backend_once`.
- Modify: `Qiling/tests/manifests/local-smoke.json`
- Modify: `docs/testing-overview.md` (TSVC task row and "TSVC Phase 1 boundary");
  `docs/superpowers/specs/2026-11-19-windows-arm64-tsvc-e2e-design.md` (task table)

**Interfaces:**
- Consumes:
  - `-WallBoundSeconds 0` (Task 2);
  - the node IDs `tests/test_windows_tsvc.py::test_tsvc_matches_golden[<variant>]` and `::test_tsvc_coverage[<variant>]` (Task 3).
- Produces the task labels listed in the spec.

- [ ] **Step 1: Write the failing task test.** In `Qiling/tests/test_pytest_workspace.py`, edit `test_workspace_pytest_tasks_route_each_tier_and_domain_once`:
  - Remove `"Windows TSVC": "windows_tsvc",` from `domains`.
  - In `expected_qiling`, delete the line `*(f"Test/Qiling/Windows TSVC/{configuration}/AllowUnisolated" ...)` and add `*_expected_tsvc_test_labels()`.
  - Delete:
    - the `opted_in` / `ordinary_tsvc` block;
    - the `tasks[f"Test/Qiling/Windows TSVC/{configuration}"]` assertions inside the `for configuration` loop;
    - the whole `for configuration in ("Release", "Debug"): task = tasks[f"Run/Windows TSVC/{configuration}"] ...` loop.

  Then add, at module level after `_workspace_tasks`:

```python
_TSVC_VARIANTS = (
    "arm64-mt-precise", "arm64-mt-fast", "arm64-md-precise", "arm64-md-fast",
    "arm64ec-mt-precise", "arm64ec-mt-fast", "arm64ec-md-precise", "arm64ec-md-fast",
)
_TSVC_TEST_KINDS = {
    "Windows TSVC": "test_tsvc_matches_golden",
    "Windows TSVC with Coverage": "test_tsvc_coverage",
}


def _expected_tsvc_test_labels() -> set[str]:
    return {
        f"Test/Qiling/{kind}/{scope}/{backend}"
        for kind in _TSVC_TEST_KINDS
        for scope in (*_TSVC_VARIANTS, "All")
        for backend in ("Release", "Debug")
    }


def _tsvc_verify_task(variant: str) -> str:
    family = "ARM64EC" if variant.startswith("arm64ec-") else "ARM64"
    return f"Verify/Windows {family} TSVC rootfs"
```

and this test after `test_workspace_pytest_tasks_route_each_tier_and_domain_once`:

```python
@pytest.mark.fast
@pytest.mark.parametrize("backend", ("Release", "Debug"))
def test_workspace_tsvc_tasks_cover_each_variant_and_backend_once(backend: str):
    document = json.loads((_workspace_root() / ".vscode/tasks.json").read_text(encoding="utf-8"))
    tasks = _workspace_tasks()
    assert not any(label.startswith("Run/Windows TSVC/") for label in tasks)
    assert not any(label.startswith("Test/Qiling/Windows TSVC/") and label.endswith("/AllowUnisolated")
                   for label in tasks)
    assert "windowsTsvcVariant" not in {item["id"] for item in document.get("inputs", [])}
    assert {label for label in tasks if label.startswith("Run/TSVC/")} == {
        f"Run/TSVC/{variant}/{configuration}"
        for variant in _TSVC_VARIANTS for configuration in ("Release", "Debug")
    }

    workspace = "${workspaceFolder}"
    for variant in _TSVC_VARIANTS:
        family = "arm64ec_windows_tsvc" if variant.startswith("arm64ec-") else "arm64_windows_tsvc"
        if variant.startswith("arm64ec-"):
            extra = ["--windows-arm64ec", "--profile",
                     f"{workspace}/Qiling/examples/profiles/windows_arm64ec_runtime.ql"]
        elif "-md-" in variant:
            extra = ["--profile", f"{workspace}/Qiling/examples/profiles/windows_arm64_md.ql"]
        else:
            extra = []
        run = tasks[f"Run/TSVC/{variant}/{backend}"]
        assert run["command"] == f"{workspace}/.venv/Scripts/python.exe"
        assert run["args"] == [
            f"{workspace}/Qiling/qltool", "run",
            "-f", f"{workspace}/build/guests/tsvc/{variant}/tsvc.exe",
            "--rootfs", f"{workspace}/Qiling/examples/rootfs/{family}",
            *extra, "--verbose", "off",
        ]
        assert run["options"]["env"] == {
            "PYTHONPATH": f"{workspace}/Qiling${{pathSeparator}}{workspace}/Unicorn/bindings/python",
            "LIBUNICORN_PATH": f"{workspace}/build/{backend}",
        }
        assert run["dependsOn"] == [
            f"Build/Host/{backend}", "Build/Qiling/Test/Windows TSVC", _tsvc_verify_task(variant),
        ]
        assert run["dependsOrder"] == "sequence"

    def controller(nodes: list[str]) -> list[str]:
        return [
            "-NoProfile", "-File", f"{workspace}/.vscode/run-qiling-tests.ps1",
            "-Backend", backend, "-Tier", "deep", "-Live", "-AllowUnisolated",
            "-FastWorkers", "logical", "-WallBoundSeconds", "0", "-Node", *nodes,
        ]

    def meta_controller(nodes: list[str]) -> list[str]:
        node_array = ",".join(f"'{node}'" for node in nodes)
        return [
            "-NoProfile", "-Command",
            f"& '{workspace}/.vscode/run-qiling-tests.ps1' -Backend {backend} -Tier deep -Live"
            f" -AllowUnisolated -FastWorkers logical -WallBoundSeconds 0 -Node @({node_array})",
        ]

    for kind, test_name in _TSVC_TEST_KINDS.items():
        nodes = [f"tests/test_windows_tsvc.py::{test_name}[{variant}]" for variant in _TSVC_VARIANTS]
        for variant, node in zip(_TSVC_VARIANTS, nodes):
            task = tasks[f"Test/Qiling/{kind}/{variant}/{backend}"]
            assert task["command"] == "pwsh"
            assert task["args"] == controller([node])
            assert task["dependsOn"] == [
                f"Build/Host/{backend}", "Build/Qiling/Test/Windows TSVC", _tsvc_verify_task(variant),
            ]
            assert task["dependsOrder"] == "sequence"
        meta = tasks[f"Test/Qiling/{kind}/All/{backend}"]
        assert meta["command"] == "pwsh"
        assert meta["args"] == meta_controller(nodes)
        assert meta["dependsOn"] == [
            f"Build/Host/{backend}", "Build/Qiling/Test/Windows TSVC",
            "Verify/Windows ARM64 TSVC rootfs", "Verify/Windows ARM64EC TSVC rootfs",
        ]
        assert meta["dependsOrder"] == "sequence"
```

Argument shapes, verified on 2026-12-06 against the controller's
`-PlanOnly` mode:
- **Per-variant tasks** use `pwsh -File`. One `-Node` value binds correctly
  that way.
- **Meta tasks** use `pwsh -Command "& '<script>' ... -Node @('id1','id2',...)"`.
  Through `-File`, a second space-separated value binds to another positional
  parameter, and a comma-joined value stays one literal string. Both cases fail
  with "Exact node IDs missing".

- [ ] **Step 2: Run the tests and confirm RED.**

```powershell
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Live -AllowUnisolated -FastWorkers logical -Node @(
  'tests/test_pytest_workspace.py::test_workspace_pytest_tasks_route_each_tier_and_domain_once[Release]',
  'tests/test_pytest_workspace.py::test_workspace_pytest_tasks_route_each_tier_and_domain_once[Debug]',
  'tests/test_pytest_workspace.py::test_workspace_tsvc_tasks_cover_each_variant_and_backend_once[Release]',
  'tests/test_pytest_workspace.py::test_workspace_tsvc_tasks_cover_each_variant_and_backend_once[Debug]')
```

Expected: FAIL, because the old labels are present and the new labels are missing.

- [ ] **Step 3: Edit `tasks.json`.**
  - Delete the 6 old TSVC run/test tasks and the `windowsTsvcVariant` input.
  - Add the 52 tasks where the deleted ones were, in this order:
    1. Run tasks: for each variant in the `_TSVC_VARIANTS` order, the `Release` task then the `Debug` task.
    2. `Test/Qiling/Windows TSVC/...`: for each variant, `Release` then `Debug`; then `All/Release` and `All/Debug`.
    3. `Test/Qiling/Windows TSVC with Coverage/...`, in the same order as item 2.

  The Run task for `arm64ec-md-precise` on `Release`:

```json
{
  "label": "Run/TSVC/arm64ec-md-precise/Release",
  "detail": "Run TSVC arm64ec-md-precise under plain Qiling emulation with the Release backend, without a time bound.",
  "type": "process",
  "command": "${workspaceFolder}/.venv/Scripts/python.exe",
  "args": [
    "${workspaceFolder}/Qiling/qltool", "run",
    "-f", "${workspaceFolder}/build/guests/tsvc/arm64ec-md-precise/tsvc.exe",
    "--rootfs", "${workspaceFolder}/Qiling/examples/rootfs/arm64ec_windows_tsvc",
    "--windows-arm64ec",
    "--profile", "${workspaceFolder}/Qiling/examples/profiles/windows_arm64ec_runtime.ql",
    "--verbose", "off"
  ],
  "options": {
    "env": {
      "PYTHONPATH": "${workspaceFolder}/Qiling${pathSeparator}${workspaceFolder}/Unicorn/bindings/python",
      "LIBUNICORN_PATH": "${workspaceFolder}/build/Release"
    }
  },
  "dependsOn": ["Build/Host/Release", "Build/Qiling/Test/Windows TSVC", "Verify/Windows ARM64EC TSVC rootfs"],
  "dependsOrder": "sequence",
  "problemMatcher": []
}
```

  For the other variants and backends, apply these substitutions:
  - **Variant** in `label`, `detail` and `-f`.
  - **Backend** in `label`, `detail`, `LIBUNICORN_PATH` and `Build/Host/<backend>`.
  - **`arm64-*` variants:**
    - rootfs `arm64_windows_tsvc`;
    - verify task `Verify/Windows ARM64 TSVC rootfs`;
    - no `--windows-arm64ec`;
    - `arm64-md-*` adds `"--profile", "${workspaceFolder}/Qiling/examples/profiles/windows_arm64_md.ql"`;
    - `arm64-mt-*` has no profile.

  The per-variant test task for `arm64-mt-precise` on `Release`:

```json
{
  "label": "Test/Qiling/Windows TSVC/arm64-mt-precise/Release",
  "detail": "Run the TSVC arm64-mt-precise golden guest test on Release, unisolated and without a time bound.",
  "type": "process",
  "command": "pwsh",
  "args": [
    "-NoProfile", "-File", "${workspaceFolder}/.vscode/run-qiling-tests.ps1",
    "-Backend", "Release", "-Tier", "deep", "-Live", "-AllowUnisolated",
    "-FastWorkers", "logical", "-WallBoundSeconds", "0",
    "-Node", "tests/test_windows_tsvc.py::test_tsvc_matches_golden[arm64-mt-precise]"
  ],
  "dependsOn": ["Build/Host/Release", "Build/Qiling/Test/Windows TSVC", "Verify/Windows ARM64 TSVC rootfs"],
  "dependsOrder": "sequence",
  "problemMatcher": []
}
```

  For the coverage kind:
  - the label prefix is `Test/Qiling/Windows TSVC with Coverage/`;
  - the node is `test_tsvc_coverage[<variant>]`;
  - the detail says "coverage guest test" instead of "golden guest test".

  The meta task `Test/Qiling/Windows TSVC/All/Release`:

```json
{
  "label": "Test/Qiling/Windows TSVC/All/Release",
  "detail": "Run all eight TSVC golden guest tests on Release in parallel, unisolated and without a time bound.",
  "type": "process",
  "command": "pwsh",
  "args": [
    "-NoProfile", "-Command",
    "& '${workspaceFolder}/.vscode/run-qiling-tests.ps1' -Backend Release -Tier deep -Live -AllowUnisolated -FastWorkers logical -WallBoundSeconds 0 -Node @('tests/test_windows_tsvc.py::test_tsvc_matches_golden[arm64-mt-precise]','tests/test_windows_tsvc.py::test_tsvc_matches_golden[arm64-mt-fast]','tests/test_windows_tsvc.py::test_tsvc_matches_golden[arm64-md-precise]','tests/test_windows_tsvc.py::test_tsvc_matches_golden[arm64-md-fast]','tests/test_windows_tsvc.py::test_tsvc_matches_golden[arm64ec-mt-precise]','tests/test_windows_tsvc.py::test_tsvc_matches_golden[arm64ec-mt-fast]','tests/test_windows_tsvc.py::test_tsvc_matches_golden[arm64ec-md-precise]','tests/test_windows_tsvc.py::test_tsvc_matches_golden[arm64ec-md-fast]')"
  ],
  "dependsOn": ["Build/Host/Release", "Build/Qiling/Test/Windows TSVC",
                "Verify/Windows ARM64 TSVC rootfs", "Verify/Windows ARM64EC TSVC rootfs"],
  "dependsOrder": "sequence",
  "problemMatcher": []
}
```

  The other three meta tasks follow the same pattern: substitute the backend,
  and for the coverage kind use `test_tsvc_coverage[...]` nodes. The test in
  Step 1 builds the exact expected `-Command` string, so check every edit
  against it.

- [ ] **Step 4: Update the Smoke manifest.** Add the two `test_workspace_tsvc_tasks_cover_each_variant_and_backend_once[...]` IDs using the template, with `domain_core`. Check the result with the manifest test command from Task 3 Step 8.

- [ ] **Step 5: Update the docs.**
  - **`docs/testing-overview.md`, task table:** replace the `Test/Qiling/Windows TSVC/{Release,Debug}` row with these rows:
    - `Run/TSVC/<variant>/{Release,Debug}`: plain `qltool` emulation, no time bound.
    - `Test/Qiling/Windows TSVC/<variant|All>/{Release,Debug}`: golden guest tests, unisolated, no time bound.
    - `Test/Qiling/Windows TSVC with Coverage/<variant|All>/{Release,Debug}`: C1/C2 coverage guest tests.
  - **`docs/testing-overview.md`, "TSVC Phase 1 boundary" section:** replace the sentence about `accepted_tsvc_variants()` with: "The TSVC guest tests cover all eight variants and are `explicit_only`: only the TSVC test tasks run them."
  - **`docs/superpowers/specs/2026-11-19-windows-arm64-tsvc-e2e-design.md`, task table:** replace the `Run/Windows TSVC/...` and `Test/Qiling/Windows TSVC/...` rows with the line "Superseded by [TSVC Run and Test Tasks Design](2026-12-06-tsvc-run-tasks-design.md)."

- [ ] **Step 6: Run the tests and confirm GREEN.** Rerun the Step 2 command and the manifest test on Release and Debug, and run this JSON validity check:

```powershell
python -c "import json;json.load(open(r'.vscode\tasks.json',encoding='utf-8'));print('ok')"
```

Expected: all pass, and the check prints `ok`.

- [ ] **Step 7: Commit.**

```powershell
git -C Qiling add tests/test_pytest_workspace.py tests/manifests/local-smoke.json
git -C Qiling commit -m "test: pin per-variant TSVC tasks" -m "Co-authored-by: Copilot <223556219+Copilot@users.noreply.github.com>"
git add Qiling .vscode/tasks.json docs/testing-overview.md docs/superpowers/specs/2026-11-19-windows-arm64-tsvc-e2e-design.md
git commit -m "build: add per-variant TSVC run and test tasks" -m "Co-authored-by: Copilot <223556219+Copilot@users.noreply.github.com>"
```

---

### Task 5: End-to-end verification

No code changes. This task confirms that the delivered tasks work. It does not validate the emulator.

- [ ] **Step 1: Run the fast suites on both backends.** For each of `Release` and `Debug`:

```powershell
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Live -AllowUnisolated -FastWorkers logical -Domain windows_tsvc
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier smoke -Live -AllowUnisolated -FastWorkers logical
```

Expected:
- The domain run passes, apart from the known registry-test failure at base.
- The Smoke run passes within its 300-second cap.

- [ ] **Step 2: Check that no tier selects a guest node.** For each of `smoke`, `deep` and `certification`:

```powershell
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier certification -PlanOnly -PlanPath build\qlp\cert-plan.json
python -c "import json;p=json.load(open(r'build\qlp\cert-plan.json',encoding='utf-8-sig'));print(sum(('test_tsvc_matches_golden' in e['node_id']) or ('test_tsvc_coverage' in e['node_id']) for e in p['selected']))"
```

Expected: `0` for every tier.

- [ ] **Step 3: Run one Run task.** In VS Code, run `Run/TSVC/arm64-mt-precise/Release`, or run the same command from a terminal:

```powershell
$env:PYTHONPATH="$PWD\Qiling;$PWD\Unicorn\bindings\python"; $env:LIBUNICORN_PATH="$PWD\build\Release"
.\.venv\Scripts\python.exe Qiling\qltool run -f build\guests\tsvc\arm64-mt-precise\tsvc.exe --rootfs Qiling\examples\rootfs\arm64_windows_tsvc --verbose off
```

Expected:
- TSVC loop lines stream to the terminal.
- The run ends when TSVC exits or when it reaches an emulator gap.
- Record the last loop printed, the exit code and the wall time.

- [ ] **Step 4: Run one test task.** Run `Test/Qiling/Windows TSVC/arm64-mt-precise/Release`, or the same controller command from its `args`.

Expected:
- One controller receipt under `build/test-runs/qiling/`, with `wall_bound: "disabled"` in its plan.
- The node passes, or fails with a mismatch list or stop details.
- Record the outcome and the receipt path. An emulator gap is an expected, recorded result, not a failure of this plan.

- [ ] **Step 5: Report.** Summarise the results of Steps 1–4. Include:
  - the receipt paths;
  - the Run task's last loop and exit code;
  - the test task's outcome.

  Do not run the remaining 15 variant/backend combinations as part of this plan.
