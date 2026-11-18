# Local Pytest/Xdist Testing Pyramid Implementation Plan

> **Scope superseded:** The user subsequently restricted this workspace to
> Windows hosts and Windows guests. References below to WSL, Linux, ELF and
> other non-Windows execution are historical, not current requirements.
> The user subsequently accepted partial descendant accounting and sampled
> resident-memory thresholds for local development; they are not hard
> containment guarantees. Running without test-data isolation still requires
> explicit opt-in.
> The user subsequently replaced the fixed heavy-worker cap: every test suite
> (Qiling Smoke, Deep and Certification fast/heavy phases, and native Unicorn
> CTest) uses min(available logical processors including SMT, measured,
> checked-in per-worker memory estimates that fit the measured available
> physical memory). The process-tree resident threshold equals that measured
> available memory; the 3.5 GiB per-process threshold is unchanged and remains
> the hard guard. References below to "two heavy
> workers" or a 10 GiB tree budget are historical.

> **Completion record:** Tasks 1-36.1 and the Task 23 checkpoints are complete.
> Their commits, RED/GREEN evidence and review outcomes are recorded in the
> private SDD ledger. WSL, Linux-host and ELF steps were completed before the
> Windows-only scope revision and are now historical. Task 37 records the
> final local acceptance evidence.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace Qiling's duplicated serial unittest workflow with a native pytest/xdist local testing pyramid that routes Linux-host tests through WSL, isolates mutable state, preserves all reviewed coverage, and keeps the prepared-fixture Smoke tier below five minutes.

**Architecture:** Keep builds and canonical fixture provisioning outside pytest. A Windows controller performs prerequisite validation and routes deterministic node sets to separate Windows and WSL pytest lanes; Smoke can overlap fast and conservatively capped host-tool/guest phases within the existing shared worker and memory budgets, while Deep and Certification run ordered phases. The runtime collector verification remains in Smoke as a host-tool node; the six former guest representatives run in Deep. Each lane writes worker-private evidence and structured receipts. Migrate all 1,564 unique Qiling unittest IDs behind the existing task interface, then perform one user-visible task cutover after equivalence, WSL, isolation, Smoke, Deep, and Certification gates pass.

**Tech Stack:** Python 3.10+, pytest 8, pytest-xdist 3, psutil, Poetry metadata, PowerShell 7, WSL 2 Ubuntu 24.04, CMake/Ninja, VS Code tasks, existing Qiling `QLWinSingleTest`, local Unicorn Release/Debug libraries.

**Current scope revision:** ELF-loaded workloads are outside the local tiers
and their acceptance gates. Keep their implementation and inventory entries,
exclude them via `requires_elf`, and retain raw-code Linux and all other
non-ELF coverage. Earlier ELF-specific steps below are historical and do not
require ELF execution for cutover.

## Global Constraints

- This feature optimizes local developer execution only; CI, remote workers, and CI sharding remain out of scope.
- Preserve explicit Release or Debug backend selection; no command automatically runs both.
- Keep Unicorn native C tests on CTest and Unicorn binding regressions in their existing package.
- Keep guest builds, downloads, and canonical rootfs setup outside pytest collection and execution.
- Treat source fixtures, guest builds, DLLs, hives, manifests, and retained certification inputs as immutable.
- Do not weaken CPU models, timeouts, assertions, native-execution evidence, full Python CRT audits, or completion checks.
- Keep all 72 ARM64EC compound exception rows as explicit Certification coverage on both backends.
- Keep the current unittest task graph authoritative until every cutover gate passes.
- Use native pytest at cutover: no Qiling correctness `unittest.TestCase`, `subTest`, `addCleanup`, `unittest.main`, or unittest skip decorator may remain.
- Use exactly one cost marker per node: `fast`, `host_tool`, or `guest`.
- Route by host/capability independently of tier; WSL tests remain in their natural Smoke, Deep, or Certification groups.
- Use `--max-worker-restart=0`; worker crashes are failures, never hidden retries.
- Size every test suite's workers as min(logical processors including SMT, measured per-worker estimates fitting the measured available physical memory after the coordinator reserve). The estimates are measured and checked in (`Qiling/tests/manifests/measurements.json`, with source receipts, percentile and backend provenance): a heavy-worker estimate, a fast-worker estimate, and a native CTest largest-process reserve plus per-slot estimate (CTest parallelism = min(logical processors, tests, 1 + slots fitting beside that reserve)). The 3.5 GiB per-process threshold and the available-memory process-tree threshold remain the hard sampled guards. Overlapped Smoke phases share one budget. Record the measured inputs, estimates and decision in each plan/receipt; an explicit smaller budget remains a valid override. (Historically started with a heavy-worker cap of two.)
- Require every one of three consecutive prepared-fixture Smoke runs per backend to finish in less than 300 seconds of controller wall-clock time.
- Preserve failed sandboxes and receipts; clean successful sandboxes only after durable receipt publication.
- Do not rewrite historical plans, completion reports, or evidence with new runner names or counts.
- Make Qiling submodule commits before parent commits that record its gitlink; do not push, merge, or create branches unless separately requested.

## File Structure

### Qiling Test Infrastructure

- Modify `Qiling/pyproject.toml`: optional local-test dependencies and strict pytest configuration.
- Modify `Qiling/poetry.lock`: resolved pytest, xdist, and psutil dependencies.
- Create `Qiling/tests/conftest.py`: pytest options, marker validation, prerequisite fixtures, sandbox fixtures, and receipt hooks.
- Create `Qiling/tests/support/__init__.py`: non-discovered support package marker.
- Create `Qiling/tests/support/inventory.py`: unittest discovery normalization and migration manifest model.
- Create `Qiling/tests/support/markers.py`: marker parsing, validation, host routing, and tier expressions.
- Create `Qiling/tests/support/sandbox.py`: fixture descriptors, worker seeds, node resets, and immutable-input checks.
- Create `Qiling/tests/support/receipts.py`: node/lane/combined receipt schemas and process-tree memory sampling.
- Create `Qiling/tests/support/windows_pe.py`: `QLWinSingleTest`, PE staging, cache observation, and Windows process validation.
- Create `Qiling/tests/support/windows_arm64.py`: ARM64 collector loading and map-symbol lookup.
- Create `Qiling/tests/support/windows_cpp.py`: C++ build loading, staging, output oracles, symbol maps, and native/Python ownership predicates.
- Create `Qiling/tests/support/windows_arm64ec.py`: shared ARM64EC build, staging, policy, and result helpers extracted from test modules.
- Create `Qiling/tests/support/windows_arm64ec_runtime.py`: ARM64EC runtime build, cache, CLI, and result helpers.
- Create `Qiling/tests/support/windows_arm64ec_exceptions.py`: lifetime/matrix file guards and shared exception oracles.
- Create `Qiling/tests/support/wsl.py`: WSL path conversion and versioned setup-receipt validation.
- Create `Qiling/tests/manifests/pytest-migration.json`: tracked 1,564-ID disposition ledger.
- Create `Qiling/tests/manifests/local-smoke.json`: exact post-migration Smoke node contract.
- Create `Qiling/tests/tools/__init__.py`: importable package marker for tracked test tooling.
- Create `Qiling/tests/tools/build_pytest_inventory.py`: generate and reconcile the unittest-to-pytest inventory.
- Create `Qiling/tests/tools/check_native_pytest.py`: AST cutover gate and cross-test import prohibition.
- Create `Qiling/tests/tools/run_pytest_lane.py`: one-host two-phase pytest/xdist runner.
- Create `Qiling/tests/tools/setup_wsl_tests.py`: idempotent Linux venv, Unicorn, and sparse-rootfs provisioning.
- Create `Qiling/tests/tools/verify_wsl_tests.py`: read-only WSL receipt and artifact verification.
- Create `Qiling/tests/tools/profile_qiling_tests.py`: explicit profiling entry point moved out of test discovery.

### Infrastructure Contract Tests

- Create `Qiling/tests/test_pytest_inventory.py`: inventory and disposition schema contracts.
- Create `Qiling/tests/test_pytest_markers.py`: marker, routing, and collection-policy contracts.
- Create `Qiling/tests/test_pytest_native_gate.py`: AST and cross-test import contracts.
- Create `Qiling/tests/test_pytest_support.py`: extracted helper ownership and behavior contracts.
- Create `Qiling/tests/test_pytest_sandbox.py`: worker-copy, reset, and immutable-input contracts.
- Create `Qiling/tests/test_pytest_receipts.py`: receipt schema, memory, and merge contracts.
- Create `Qiling/tests/test_pytest_lane.py`: lane command planning, phase gating, and last-failed contracts.
- Create `Qiling/tests/test_pytest_wsl.py`: WSL setup/verify planning and pilot contracts.
- Create `Qiling/tests/test_pytest_workspace.py`: PowerShell/task graph and aggregate-selection contracts.

### Parent Workspace Orchestration

- Modify `.vscode/setup.ps1`: install and verify Qiling's local-test extra and use current owner-first task names in diagnostics.
- Create `.vscode/setup-qiling-wsl-tests.ps1`: explicit Windows wrapper for WSL setup and verify-only modes.
- Create `.vscode/run-qiling-tests.ps1`: local controller, shared worker budget, host routing, and combined receipts.
- Modify `.vscode/tasks.json`: WSL setup/verify, focused pytest domains, Smoke/Deep/Certification, and workspace aggregates.
- Modify `README.md`: final local commands and prerequisite workflow.
- Modify `docs/test-writing-practices.md`: native pytest authoring, marker, isolation, xdist, WSL, and evidence rules.
- Modify `docs/testing-overview.md`: authoritative post-cutover node inventory, tiers, prerequisites, and measured timings.
- Modify `docs/windows-x64-arm64-support-matrix.md`: current task names only where affected.

### Existing Test Modules

Convert every `Qiling/tests/test_*.py` correctness module listed in Tasks 13-34.
Delete `test_posix.py` after replacing its aggregation with markers. Move
`test_perf.py`, `view_perf_results.py`, and `test_windows_stdio.py` to explicit
non-discovered tools/examples during the atomic Task 36 cutover.

## Standard Migration Protocol

Every conversion task below follows this protocol in addition to its explicit steps:

1. Record the old unittest IDs, backend, fixture identity, outcomes, skips, and elapsed time in `pytest-migration.json` evidence before changing the module.
2. Change that cohort's manifest entries to `target_state: "native"`; run the migration gate and observe the expected failure on remaining unittest constructs.
3. Preserve test bodies and oracles while replacing unittest assertions with plain `assert`, `setUp`/`tearDown` with fixtures, `addCleanup` with `ExitStack` or yield cleanup, and `subTest` matrices with semantic pytest parameters.
4. Assign exactly one cost marker and the narrowest domain, host, capability, Smoke, or Certification markers justified by behavior.
5. Run the AST gate, two `--collect-only` passes, and the cohort's focused pytest nodes; compare the new receipt with the recorded old outcomes.
6. Update replacement node IDs and review state in `pytest-migration.json`; do not mark a merge approved without its recorded sensitivity control.
7. Run the nearest already-converted enclosing domain on both backends when locally executable, then commit only that task's files.

---

### Task 1: Pin The Pytest Toolchain And Freeze The Unittest Inventory

**Files:**
- Modify: `Qiling/pyproject.toml`
- Modify: `Qiling/poetry.lock`
- Create: `Qiling/tests/support/__init__.py`
- Create: `Qiling/tests/support/inventory.py`
- Create: `Qiling/tests/tools/__init__.py`
- Create: `Qiling/tests/tools/build_pytest_inventory.py`
- Create: `Qiling/tests/test_pytest_inventory.py`
- Create: `Qiling/tests/manifests/pytest-migration.json`
- Create: `Qiling/tests/manifests/local-smoke.json`

**Interfaces:**
- Produces: `InventoryEntry`, `InventorySummary`, `discover_unittest_ids(tests_dir: Path) -> tuple[str, ...]`, `summarize_ids(ids: Iterable[str]) -> InventorySummary`, `load_migration_manifest(path: Path) -> MigrationManifest`, and `write_migration_manifest(path: Path, manifest: MigrationManifest) -> None`.
- Produces: optional Poetry extra `test` containing `pytest>=8.3,<9`, `pytest-xdist>=3.6,<4`, and `psutil>=6,<8`.
- Produces: schema-1 `local-smoke.json` with budget 300 seconds, the seven
    required guest families from the spec, and an empty `nodes` list until
    migration establishes stable semantic IDs.
- Consumes: current unittest discovery and committed revisions `397967c` parent, `9f8c9b3c` Qiling, and `8e9c1125` Unicorn.

- [x] **Step 1: Add the local-test dependency extra**

Add optional dependencies and the extra to `Qiling/pyproject.toml`:

```toml
pytest = { version = ">=8.3,<9", optional = true }
pytest-xdist = { version = ">=3.6,<4", optional = true }
psutil = { version = ">=6,<8", optional = true }

[tool.poetry.extras]
fuzz = ["unicornafl", "fuzzercorn"]
RE = ["r2libr"]
test = ["pytest", "pytest-xdist", "psutil"]
```

Run `poetry lock` from `Qiling`, then install the extra into the existing environment:

```powershell
& .\.venv\Scripts\python.exe -m pip install --editable '.\Qiling[test]'
```

Expected: pytest, xdist, and psutil install successfully; `pip check` exits 0.

- [x] **Step 2: Write the failing inventory contracts**

Create `test_pytest_inventory.py` with native pytest tests for duplicate normalization and strict schema loading:

```python
from pathlib import Path

import pytest

from tests.support.inventory import load_migration_manifest, summarize_ids


def test_inventory_distinguishes_raw_unique_and_duplicate_ids():
    summary = summarize_ids(("a.Case.test_one", "a.Case.test_one", "b.Case.test_two"))
    assert summary.raw_count == 3
    assert summary.unique_count == 2
    assert summary.duplicates == {"a.Case.test_one": 2}


def test_inventory_rejects_an_entry_without_one_disposition(tmp_path: Path):
    manifest = tmp_path / "pytest-migration.json"
    manifest.write_text('{"schema":1,"entries":[{"old_id":"a.Case.test_one"}]}', encoding="utf-8")
    with pytest.raises(ValueError, match="disposition"):
        load_migration_manifest(manifest)
```

- [x] **Step 3: Run the tests to verify RED**

Run:

```powershell
$env:PYTHONPATH = "$PWD/Unicorn/bindings/python"
$env:LIBUNICORN_PATH = "$PWD/build/Release"
Push-Location Qiling
try { & ..\.venv\Scripts\python.exe -m pytest -q tests/test_pytest_inventory.py } finally { Pop-Location }
```

Expected: collection fails because `tests.support.inventory` does not exist.

- [x] **Step 4: Implement the inventory model and generator**

Implement immutable dataclasses and explicit validation:

```python
@dataclass(frozen=True)
class InventorySummary:
    raw_ids: tuple[str, ...]
    unique_ids: tuple[str, ...]
    duplicates: dict[str, int]

    @property
    def raw_count(self) -> int:
        return len(self.raw_ids)

    @property
    def unique_count(self) -> int:
        return len(self.unique_ids)


def summarize_ids(ids: Iterable[str]) -> InventorySummary:
    raw_ids = tuple(ids)
    counts = Counter(raw_ids)
    return InventorySummary(
        raw_ids=raw_ids,
        unique_ids=tuple(dict.fromkeys(raw_ids)),
        duplicates={node_id: count for node_id, count in counts.items() if count > 1},
    )
```

The generator must flatten `unittest.defaultTestLoader.discover()`, preserve raw order, store all duplicate aliases, and initialize every unique entry with an explicit `pending` disposition review state rather than guessing coverage ownership.

Create the initial Smoke manifest with this exact structure:

```json
{
    "schema": 1,
    "budget_seconds": 300,
    "required_families": [
        "arm64_linux",
        "windows_arm64_c_mt",
        "windows_arm64_c_md",
        "windows_arm64_cpp",
        "arm64ec_foundation",
        "arm64ec_runtime",
        "arm64ec_exception_topology"
    ],
    "nodes": []
}
```

- [x] **Step 5: Generate and verify the baseline manifest**

Run from `Qiling/tests` with the Release environment:

```powershell
& ..\..\.venv\Scripts\python.exe tools/build_pytest_inventory.py --output manifests/pytest-migration.json
```

Expected summary: `raw=1690 unique=1564 duplicates=126`; the manifest records exact parent/Qiling/Unicorn revisions and no test execution result.

- [x] **Step 6: Run GREEN and lock-file checks**

Run the focused pytest file, repeat the inventory generation to a temporary path, byte-compare normalized entries, run `python -m pip check`, and run `git diff --check` in Qiling.

Expected: tests pass, both normalized inventories match, and no dependency or whitespace errors are reported.

- [x] **Step 7: Commit**

```powershell
git -C Qiling add pyproject.toml poetry.lock tests/support/__init__.py tests/support/inventory.py tests/tools/__init__.py tests/tools/build_pytest_inventory.py tests/test_pytest_inventory.py tests/manifests/pytest-migration.json tests/manifests/local-smoke.json
git -C Qiling commit -m "test: freeze Qiling pytest migration inventory"
```

### Task 2: Install And Verify The Local-Test Extra On Windows

**Files:**
- Modify: `.vscode/setup.ps1`
- Create: `Qiling/tests/test_pytest_workspace.py`

**Interfaces:**
- Consumes: Qiling `test` extra from Task 1.
- Produces: `Build/Qiling/Host/{Release,Debug}` environments with importable pytest, xdist, and psutil.
- Produces: setup diagnostics using `Build/Unicorn/Host/*`, `Build/Qiling/Host/*`, and `Build/All/*` task names.

- [x] **Step 1: Write the failing setup-script contract**

Add a native pytest contract that parses `.vscode/setup.ps1` and requires the editable extra plus import verification:

```python
from pathlib import Path


def test_windows_setup_installs_and_verifies_the_qiling_test_extra():
    workspace_root = Path(__file__).resolve().parents[2]
    source = (workspace_root / ".vscode/setup.ps1").read_text(encoding="utf-8-sig")
    assert '"$qilingRoot[test]"' in source
    assert "import pytest, xdist, psutil" in source
    assert "Build/Unicorn/Host/$Configuration" in source
```

- [x] **Step 2: Run the contract to verify RED**

Run `python -m pytest -q tests/test_pytest_workspace.py` from `Qiling`.

Expected: FAIL because setup currently installs plain Qiling and reports old build labels.

- [x] **Step 3: Update setup and verification**

Change the install command to:

```powershell
& $python -m pip install --editable "$qilingRoot[test]"
```

Extend the `-P -c` verification script with `import pytest, xdist, psutil` and print their versions. Update missing-library and missing-environment diagnostics to the current owner-first labels.

- [x] **Step 4: Run GREEN and both host setup verifications**

Run the focused pytest contract, then:

```powershell
& .\.vscode\setup.ps1 -Configuration Release -VerifyOnly
& .\.vscode\setup.ps1 -Configuration Debug -VerifyOnly
```

Expected: both verify the local source imports, selected DLL, ARM64 support, and test dependencies.

- [x] **Step 5: Commit**

Commit the Qiling test first, then the parent setup script and Qiling gitlink:

```powershell
git -C Qiling add tests/test_pytest_workspace.py
git -C Qiling commit -m "test: verify local pytest environment setup"
git add .vscode/setup.ps1 Qiling
git commit -m "build: install Qiling local test dependencies"
```

### Task 3: Add Strict Marker Policy With Migration Compatibility

**Files:**
- Modify: `Qiling/pyproject.toml`
- Create: `Qiling/tests/conftest.py`
- Create: `Qiling/tests/support/markers.py`
- Create: `Qiling/tests/test_pytest_markers.py`

**Interfaces:**
- Produces: `MarkerMetadata`, `validate_marker_set(names: Collection[str]) -> MarkerMetadata`, `route_host(metadata: MarkerMetadata, capabilities: HostCapabilities) -> Literal["windows", "linux", "skip"]`, and `tier_expression(tier: str) -> str`.
- Produces: internal `--migration-compat` option that permits only manifest-listed legacy unittest nodes during migration; it never assigns an implicit cost class.
- Produces: fixed domain markers `domain_core`, `domain_linux_arm64`,
  `domain_linux_host`, `domain_windows_pe`, `domain_windows_arm64_c_mt`,
  `domain_windows_arm64_c_md`, `domain_windows_arm64_cpp`,
  `domain_arm64ec_foundation`, `domain_arm64ec_runtime`, and
  `domain_arm64ec_exceptions`.

- [x] **Step 1: Write failing pure marker tests**

```python
import pytest

from tests.support.markers import validate_marker_set


@pytest.mark.parametrize("markers", [(), ("fast", "guest"), ("smoke", "certification"), ("host_windows", "host_linux")])
def test_invalid_marker_sets_are_rejected(markers):
    with pytest.raises(ValueError):
        validate_marker_set(markers)


def test_one_cost_and_one_host_route_are_accepted():
    metadata = validate_marker_set(("guest", "smoke", "host_linux", "domain_linux_host"))
    assert metadata.cost == "guest"
    assert metadata.host == "linux"


def test_tier_expressions_keep_certification_out_of_smoke_and_deep():
    assert tier_expression("smoke") == "(fast or smoke) and not certification"
    assert tier_expression("deep") == "not certification"
    assert tier_expression("certification") == ""
```

- [x] **Step 2: Verify RED**

Run `python -m pytest -q tests/test_pytest_markers.py`.

Expected: import failure for `tests.support.markers`.

- [x] **Step 3: Implement marker metadata and pytest hooks**

Register all markers in `[tool.pytest.ini_options]`, set `testpaths = ["tests"]`, `addopts = "--strict-config --strict-markers -ra"`, and `xfail_strict = true`. In `pytest_collection_modifyitems`, call the pure validator for native nodes; when `--migration-compat` is set, permit an unmarked legacy node only if its old ID exists in `pytest-migration.json` with `target_state: "legacy"`.

- [x] **Step 4: Add pytester collection controls**

Set `pytest_plugins = ("pytester",)` in `test_pytest_markers.py`. Use the
pytester fixture to prove missing cost, multiple cost, conflicting tier, and
conflicting host markers fail collection, while one valid native node and one
manifest-listed legacy node collect under compatibility mode.

- [x] **Step 5: Run GREEN and deterministic compatibility collection**

Run the marker tests, then run two clean collections:

```powershell
$collectA = Join-Path $env:TEMP 'arm64emu-pytest-collect-a.txt'
$collectB = Join-Path $env:TEMP 'arm64emu-pytest-collect-b.txt'
& ..\.venv\Scripts\python.exe -m pytest --migration-compat --collect-only -q > $collectA
& ..\.venv\Scripts\python.exe -m pytest --migration-compat --collect-only -q > $collectB
Compare-Object (Get-Content $collectA) (Get-Content $collectB)
```

Expected: marker tests pass and `Compare-Object` emits nothing.

- [x] **Step 6: Commit**

```powershell
git -C Qiling add pyproject.toml poetry.lock tests/conftest.py tests/support/markers.py tests/test_pytest_markers.py
git -C Qiling commit -m "test: enforce deterministic pytest marker policy"
```

### Task 4: Add The Native-Pytest And Cross-Test Import Gates

**Files:**
- Create: `Qiling/tests/tools/check_native_pytest.py`
- Create: `Qiling/tests/test_pytest_native_gate.py`
- Modify: `Qiling/tests/support/inventory.py`

**Interfaces:**
- Produces: `Violation(path: str, line: int, code: str, message: str)`, `scan_native_pytest(paths: Sequence[Path]) -> tuple[Violation, ...]`, and CLI options `--paths`, `--manifest`, and `--require-target-state`.
- Violation codes: `TST001` TestCase inheritance, `TST002` unittest lifecycle, `TST003` subTest, `TST004` addCleanup, `TST005` unittest skip/main, `TST006` import from another `test_*` module, and `TST007` direct pytest skip outside central fixtures.

- [x] **Step 1: Write failing AST scanner tests**

```python
from pathlib import Path

from tests.tools.check_native_pytest import scan_native_pytest


def test_native_gate_reports_unittest_and_cross_test_imports(tmp_path: Path):
    source = tmp_path / "test_bad.py"
    source.write_text(
        "import unittest\nfrom test_other import Helper\n"
        "class Bad(unittest.TestCase):\n"
        "    def test_one(self):\n"
        "        with self.subTest(case=1):\n"
        "            self.assertTrue(True)\n",
        encoding="utf-8",
    )
    assert [item.code for item in scan_native_pytest((source,))] == ["TST006", "TST001", "TST003"]
```

- [x] **Step 2: Verify RED**

Run `python -m pytest -q tests/test_pytest_native_gate.py`.

Expected: import failure for the missing tool module.

- [x] **Step 3: Implement the AST gate**

Use `ast.parse`, preserve source line numbers, distinguish `unittest.mock` from prohibited unittest execution APIs, and treat imports from `tests.support` as allowed. `--require-target-state native` reads manifest paths and fails only entries declared ready for conversion, enabling cohort-by-cohort RED/GREEN.

- [x] **Step 4: Prove sensitivity against current files**

Run the synthetic tests, then:

```powershell
& ..\.venv\Scripts\python.exe tests/tools/check_native_pytest.py --paths tests/test_windows_arm64ec.py
```

Expected: nonzero with concrete `TST001`, `TST003`, and `TST004` findings. Run against `tests/test_pytest_inventory.py`; expected exit 0.

- [x] **Step 5: Commit**

```powershell
git -C Qiling add tests/tools/check_native_pytest.py tests/test_pytest_native_gate.py tests/support/inventory.py
git -C Qiling commit -m "test: add native pytest migration gates"
```

### Task 5: Extract Shared PE And ARM64 Test Infrastructure

**Files:**
- Create: `Qiling/tests/support/windows_pe.py`
- Create: `Qiling/tests/support/windows_arm64.py`
- Create: `Qiling/tests/test_pytest_support.py`
- Modify: `Qiling/tests/test_pe.py`
- Modify: `Qiling/tests/test_windows_arm64.py`
- Modify: `Qiling/tests/test_windows_arm64_dynamic_crt.py`
- Modify: `Qiling/tests/test_windows_arm64_cpp.py`
- Modify: `Qiling/tests/test_windows_arm64_cpp_exceptions.py`
- Modify: `Qiling/tests/test_windows_arm64ec.py`
- Modify: `Qiling/tests/test_windows_arm64ec_integration.py`
- Modify: `Qiling/tests/test_windows_arm64ec_runtime.py`
- Modify: `Qiling/tests/test_windows_arm64ec_exceptions.py`
- Modify: `Qiling/tests/test_windows_arm64ec_exception_matrix.py`

**Interfaces:**
- Produces from `windows_pe.py`: `validate_windows_test_process`, `is_windows_arm64_hello_static_success`, `run_windows_arm64_hello_static_case`, `stage_windows_arm64_cache_rootfs`, `QLWinSingleTest`, and `ObservedPeCache`.
- Produces from `windows_arm64.py`: `load_collector_module()` and `map_symbol_rva(map_path: Path, symbol: str, image_base: int) -> int`.
- Preserves `QLWinSingleTest.run(timeout: float | None) -> object` exception and timeout semantics exactly.

- [x] **Step 1: Write failing support-import tests**

Add tests that import the new owners, exercise `_validate_windows_test_process` through the existing fake manager/process cases, and stage a minimal temporary manifest through `stage_windows_arm64_cache_rootfs`.

```python
def test_shared_pe_helpers_have_non_test_module_owners():
    from tests.support.windows_arm64 import map_symbol_rva
    from tests.support.windows_pe import QLWinSingleTest, stage_windows_arm64_cache_rootfs

    assert map_symbol_rva.__module__ == "tests.support.windows_arm64"
    assert QLWinSingleTest.__module__ == "tests.support.windows_pe"
    assert stage_windows_arm64_cache_rootfs.__module__ == "tests.support.windows_pe"
```

- [x] **Step 2: Run RED**

Run `python -m pytest -q tests/test_pytest_support.py` from `Qiling`.

Expected: missing support modules.

- [x] **Step 3: Move implementations without compatibility wrappers in test modules**

Move the exact existing bodies, constants, and imports. Update every consumer to import from `tests.support`; do not leave aliases in `test_pe.py` or `test_windows_arm64.py`, because aliases would keep cross-test ownership ambiguous.

- [x] **Step 4: Run focused GREEN checks**

Run the native support tests plus existing unittest selectors:

```powershell
Push-Location Qiling/tests
try {
  & ..\..\.venv\Scripts\python.exe -m unittest -v test_pe.QLWinSingleTestHelperTests test_windows_arm64.WindowsSelectorTests
} finally { Pop-Location }
```

Repeat with `LIBUNICORN_PATH=build/Debug`.

- [x] **Step 5: Run the cross-test import gate**

Run `check_native_pytest.py` in import-only audit mode over the modified consumers. Expected: no imports from `test_pe` or `test_windows_arm64`; other not-yet-extracted test-module imports remain recorded for Task 6 and Task 7.

- [x] **Step 6: Commit**

```powershell
git -C Qiling add tests/support/windows_pe.py tests/support/windows_arm64.py tests/test_pytest_support.py tests/test_pe.py tests/test_windows_arm64.py tests/test_windows_arm64_dynamic_crt.py tests/test_windows_arm64_cpp.py tests/test_windows_arm64_cpp_exceptions.py tests/test_windows_arm64ec.py tests/test_windows_arm64ec_integration.py tests/test_windows_arm64ec_runtime.py tests/test_windows_arm64ec_exceptions.py tests/test_windows_arm64ec_exception_matrix.py
git -C Qiling commit -m "test: extract shared PE and ARM64 fixtures"
```

### Task 6: Extract Shared C++ Test Infrastructure

**Files:**
- Create: `Qiling/tests/support/windows_cpp.py`
- Modify: `Qiling/tests/test_pytest_support.py`
- Modify: `Qiling/tests/test_windows_arm64_cpp.py`
- Modify: `Qiling/tests/test_windows_arm64_cpp_exceptions.py`
- Modify: `Qiling/tests/test_windows_arm64ec.py`
- Modify: `Qiling/tests/test_windows_arm64ec_integration.py`
- Modify: `Qiling/tests/test_windows_arm64ec_runtime.py`
- Modify: `Qiling/tests/test_windows_arm64ec_exceptions.py`
- Modify: `Qiling/tests/test_windows_arm64ec_exception_matrix.py`

**Interfaces:**
- Produces constants `CPP_WORKLOADS`, `CPP_LINKAGES`, `CPP_IDS`, `CORE_EVENTS`, `CPP_RUNTIME_AUDIT_PREFIXES`, `CPP_RUNTIME_MODULES`, and `VERIFIED_PRIVATE_SYMBOLS`.
- Produces `load_cpp_builds`, `stage_cpp_case`, `reset_cpp_overlay`, `assert_cpp_workload_output`, `record_cpp_result`, `map_functions`, `is_native_body_instruction`, `exception_role`, `read_codeview_identity`, `load_verified_private_symbol`, `cpp_runtime_python_code_key`, `is_cpp_runtime_python_code`, and `run_cpp_case` with their current signatures.

- [x] **Step 1: Write the failing owner and behavior tests**

Extend `test_pytest_support.py` to require the symbols from `tests.support.windows_cpp`, including focused pure checks for `assert_cpp_workload_output`, `is_native_body_instruction`, and `cpp_runtime_python_code_key`.

- [x] **Step 2: Run RED**

Run `python -m pytest -q tests/test_pytest_support.py -k cpp`.

Expected: missing `tests.support.windows_cpp`.

- [x] **Step 3: Move the C++ support surface**

Move every top-level non-test symbol consumed by another module. Replace `import test_windows_arm64_cpp as cpp_tests` and direct symbol imports with `tests.support.windows_cpp`. Keep test-only classes and assertions in `test_windows_arm64_cpp.py`.

- [x] **Step 4: Prove no C++ cross-test import remains**

Run the TST006 gate over all seven consumers. Expected: no import of `test_windows_arm64_cpp`; imports from ARM64EC test owners remain for Task 7.

- [x] **Step 5: Run focused old-runner compatibility**

Run `CppEvidenceTests`, `CppWorkflowTests`, and `NativeArm64UnwindTests` through unittest on Release and Debug. Do not run guest acceptance matrices in this extraction task.

- [x] **Step 6: Commit**

```powershell
git -C Qiling add tests/support/windows_cpp.py tests/test_pytest_support.py tests/test_windows_arm64_cpp.py tests/test_windows_arm64_cpp_exceptions.py tests/test_windows_arm64ec.py tests/test_windows_arm64ec_integration.py tests/test_windows_arm64ec_runtime.py tests/test_windows_arm64ec_exceptions.py tests/test_windows_arm64ec_exception_matrix.py
git -C Qiling commit -m "test: extract shared C++ workload helpers"
```

### Task 7: Extract Shared ARM64EC Runtime And Exception Infrastructure

**Files:**
- Create: `Qiling/tests/support/windows_arm64ec.py`
- Create: `Qiling/tests/support/windows_arm64ec_runtime.py`
- Create: `Qiling/tests/support/windows_arm64ec_exceptions.py`
- Modify: `Qiling/tests/test_pytest_support.py`
- Modify: `Qiling/tests/test_windows_arm64ec.py`
- Modify: `Qiling/tests/test_windows_arm64ec_integration.py`
- Modify: `Qiling/tests/test_windows_arm64ec_runtime.py`
- Modify: `Qiling/tests/test_windows_arm64ec_exceptions.py`
- Modify: `Qiling/tests/test_windows_arm64ec_exception_matrix.py`

**Interfaces:**
- `windows_arm64ec.py`: hybrid build constants, `load_hybrid_builds`, `stage_hybrid_case`, `assert_hybrid_execution`, `assert_hybrid_result`, `record_hybrid_result`, and `run_hybrid_case`.
- `windows_arm64ec_runtime.py`: `load_runtime_builds`, `stage_runtime_case`, `run_runtime_case`, `run_runtime_cli_case`, `run_runtime_cache_pair`, `assert_runtime_cli_result`, `assert_hybrid_cached_result`, `assert_runtime_result`, and result writers.
- `windows_arm64ec_exceptions.py`: `read_exception_probe`, `read_exception_lifetime_build`, `assert_exception_lifetime_result`, `run_exception_lifetime_case`, `load_exception_matrix_builds`, `run_exception_matrix_case`, `run_exception_matrix_cache_pair`, `assert_exception_matrix_result`, and immutable-file restoration helpers.

- [x] **Step 1: Generate the exact cross-test symbol report**

Extend the AST gate with `--report-imported-symbols` and record every attribute consumed through `focused_tests`, `foundation_tests`, `runtime_tests`, and `lifetime_tests`. Commit no guessed aliases: the report is the extraction checklist.

- [x] **Step 2: Write failing support-owner tests**

Require the interfaces above from support modules and use existing synthetic result dictionaries to exercise one foundation, one runtime, and one exception predicate.

- [x] **Step 3: Run RED**

Run `python -m pytest -q tests/test_pytest_support.py -k arm64ec`.

Expected: missing support modules.

- [x] **Step 4: Move helpers and update all consumers**

Move every reported non-test symbol to the appropriate support owner. Do not move any `TestCase` class or test method. Resolve circular imports by having support modules depend on lower-level support modules, never on `test_*.py`.

- [x] **Step 5: Run support, import, and focused oracle gates**

Run `test_pytest_support.py`, TST006 over all five ARM64EC modules, and the existing pure oracle classes `HybridRuntimeOracleTests`, `Arm64ECExceptionLifetimeOracleTests`, and `ExceptionMatrixOracleTests` on Release and Debug.

- [x] **Step 6: Commit**

```powershell
git -C Qiling add tests/support/windows_arm64ec.py tests/support/windows_arm64ec_runtime.py tests/support/windows_arm64ec_exceptions.py tests/test_pytest_support.py tests/test_windows_arm64ec.py tests/test_windows_arm64ec_integration.py tests/test_windows_arm64ec_runtime.py tests/test_windows_arm64ec_exceptions.py tests/test_windows_arm64ec_exception_matrix.py
git -C Qiling commit -m "test: extract shared ARM64EC test infrastructure"
```

### Task 8: Add Worker-Private Sandboxes And Deterministic Reset

**Files:**
- Create: `Qiling/tests/support/sandbox.py`
- Create: `Qiling/tests/test_pytest_sandbox.py`
- Modify: `Qiling/tests/conftest.py`
- Modify: `Qiling/tests/support/windows_pe.py`

**Interfaces:**
- Produces `FixtureDescriptor(name, canonical_root, immutable_paths, mutable_paths)`, `WorkerSeed`, `NodeSandbox`, `materialize_worker_seed`, `reset_node_sandbox`, and `assert_canonical_unchanged`.
- Produces fixtures `worker_sandbox_root`, `worker_fixture_seed`, and `node_sandbox` keyed by xdist `worker_id` and semantic node ID.

- [x] **Step 1: Write failing reset and immutability tests**

```python
def test_node_reset_deletes_mutations_and_recopies_declared_paths(tmp_path):
    canonical = tmp_path / "canonical"
    canonical.mkdir()
    (canonical / "registry.json").write_bytes(b"clean")
    descriptor = FixtureDescriptor("sample", canonical, (), (Path("registry.json"),))
    seed = materialize_worker_seed(descriptor, tmp_path / "worker")
    node = reset_node_sandbox(seed, tmp_path / "node")
    (node.root / "registry.json").write_bytes(b"dirty")
    node = reset_node_sandbox(seed, tmp_path / "node")
    assert (node.root / "registry.json").read_bytes() == b"clean"
    assert_canonical_unchanged(descriptor)
```

Also test undeclared writes, source hash changes, traversal paths, duplicate node slugs, and cleanup retention on failure.

- [x] **Step 2: Run RED**

Run `python -m pytest -q tests/test_pytest_sandbox.py`.

Expected: import failure for `tests.support.sandbox`.

- [x] **Step 3: Implement copy-once worker seeds and delete/recopy node reset**

Use real copies for mutable paths. Permit links only for declared immutable files and make their parent trees non-writable where the host supports it. Hash canonical inputs before materialization and after teardown. Never truncate or reverse-diff a dirty sandbox.

- [x] **Step 4: Connect fixtures without changing legacy tests**

Expose fixtures through `conftest.py`; converted tests opt in explicitly. Keep legacy unittest tests untouched until their migration tasks.

- [x] **Step 5: Run GREEN under xdist**

Run:

```powershell
python -m pytest -q -n 4 --dist worksteal tests/test_pytest_sandbox.py
```

Expected: all worker roots and node slugs are unique; canonical hashes remain unchanged.

- [x] **Step 6: Commit**

```powershell
git -C Qiling add tests/support/sandbox.py tests/test_pytest_sandbox.py tests/conftest.py tests/support/windows_pe.py
git -C Qiling commit -m "test: isolate pytest worker fixture state"
```

### Task 9: Add Structured Node And Lane Receipts

**Files:**
- Create: `Qiling/tests/support/receipts.py`
- Create: `Qiling/tests/test_pytest_receipts.py`
- Modify: `Qiling/tests/conftest.py`

**Interfaces:**
- Produces `NodeReceipt`, `LaneReceipt`, `ProcessTreeSampler`, `write_node_receipt`, `merge_node_receipts`, and `load_last_failed`.
- Node fields follow the design: schema, run ID, node ID, outcome, host lane, backend, cost, tier, worker, UTC times, wall seconds, peak resident bytes, child exits, sandbox, input-manifest hash, artifact paths, and optional explicitly declared expected nonzero child exit codes.

- [x] **Step 1: Write failing schema and merge tests**

Create tests for JSON round-trip, strict unknown/missing field rejection, duplicate node rejection, deterministic normalized ordering, failed-node extraction, and aggregate count separation.

```python
def test_lane_merge_rejects_duplicate_node_ids(tmp_path):
    first = make_node_receipt(node_id="tests/test_a.py::test_one", worker_id="gw0")
    second = make_node_receipt(node_id="tests/test_a.py::test_one", worker_id="gw1")
    with pytest.raises(ValueError, match="duplicate node receipt"):
        merge_node_receipts((first, second), tmp_path / "receipts.json")
```

- [x] **Step 2: Run RED**

Run `python -m pytest -q tests/test_pytest_receipts.py`.

Expected: missing receipt module.

- [x] **Step 3: Implement receipts and process-tree sampling**

Use psutil to sample the worker and recursive children at a bounded interval. Start before setup and stop after teardown. Write one atomic JSON file per node; workers never append to a shared file.

- [x] **Step 4: Register pytest hooks**

Use a hookwrapper around `pytest_runtest_protocol` and report hooks to capture setup/call/teardown outcome without hiding primary exceptions. Retain failed sandboxes and remove successful sandboxes only after `write_node_receipt` succeeds.

- [x] **Step 5: Run GREEN serially and with xdist**

Run `test_pytest_receipts.py` with `-n 0` and `-n 4`. Verify identical normalized receipts except worker ID, process ID, timestamps, duration, and peak memory.

- [x] **Step 6: Commit**

```powershell
git -C Qiling add tests/support/receipts.py tests/test_pytest_receipts.py tests/conftest.py
git -C Qiling commit -m "test: record isolated pytest execution receipts"
```

### Task 10: Implement The Two-Phase Host Lane Runner

**Files:**
- Create: `Qiling/tests/tools/run_pytest_lane.py`
- Create: `Qiling/tests/test_pytest_lane.py`
- Modify: `Qiling/tests/support/markers.py`
- Modify: `Qiling/tests/support/receipts.py`

**Interfaces:**
- Produces `LaneRequest(host, backend, tier, domain, nodes, last_failed, run_root, heavy_workers, fast_workers, migration_compat)`, `build_collection_command`, `partition_nodes`, `build_phase_command`, and `run_lane(request, run_process=subprocess.run) -> LaneReceipt`.
- CLI requires `--host`, `--backend`, `--tier`, `--run-root`, `--heavy-workers`, and `--fast-workers`; supports `--domain`, repeated `--node`, `--last-failed`, and internal `--migration-compat`.

- [x] **Step 1: Write failing command-planning tests**

Test exact command arrays rather than shell strings:

```python
def test_fast_failure_prevents_heavy_phase(tmp_path):
    calls = []
    def run_process(argv, **kwargs):
        calls.append(tuple(argv))
        return subprocess.CompletedProcess(argv, 1)
    receipt = run_lane(smoke_request(tmp_path), run_process=run_process)
    assert receipt.outcome == "failed"
    assert len(calls) == 2
    assert "--collect-only" in calls[0]
    assert "--dist" in calls[1]
```

Also cover Windows routing (`not host_linux`), Linux routing (`host_linux`), capability routing, exact nodes, last-failed stale IDs, `--max-worker-restart=0`, and disjoint phase sets.

- [x] **Step 2: Run RED**

Run `python -m pytest -q tests/test_pytest_lane.py`.

Expected: missing lane runner.

- [x] **Step 3: Implement collection and phase execution**

Always collect before execution. Use `--dist worksteal` for fast nodes and `--dist loadgroup` for `host_tool or guest`. Pass exact collected node IDs to each phase so marker changes between collection and execution cannot alter selection.

- [x] **Step 4: Implement last-failed and receipt finalization**

Read the previous combined receipt, validate every requested node still exists, and write a failed lane receipt even when collection or a worker crashes. Never retry or replace a worker.

- [x] **Step 5: Run GREEN against a synthetic mini-suite**

The test creates fast, host-tool, guest, failing, and grouped nodes under `pytester`, then invokes the real lane CLI with `-n 2`. Expected: fast runs first, heavy follows only on success, and receipts contain each node once.

- [x] **Step 6: Commit**

```powershell
git -C Qiling add tests/tools/run_pytest_lane.py tests/test_pytest_lane.py tests/support/markers.py tests/support/receipts.py
git -C Qiling commit -m "test: add two-phase pytest lane runner"
```

### Task 11: Implement WSL Setup, Verification, And Pilot Planning

**Files:**
- Create: `Qiling/tests/support/wsl.py`
- Create: `Qiling/tests/tools/setup_wsl_tests.py`
- Create: `Qiling/tests/tools/verify_wsl_tests.py`
- Create: `Qiling/tests/test_pytest_wsl.py`

**Interfaces:**
- Produces `WslSetupReceipt`, `RootfsTreeReceipt`, `normalize_package_lock`, `hash_rootfs_tree`, `validate_wsl_receipt`, and `build_wsl_pilot_nodes`.
- Setup CLI requires named `--workspace`, `--cache-root`, and
    `--rootfs-commit` values plus optional `--rebuild`; the workspace wrapper
    supplies `/mnt/c/Projekty/Arm64Emu`, `~/.cache/arm64emu`, and the live
    `git -C Qiling/examples/rootfs rev-parse HEAD` result.
- Verify CLI requires named `--workspace`, `--receipt`, and `--configuration`
    values; the workspace wrapper supplies the same workspace, the setup receipt
    at `~/.cache/arm64emu/setup-receipt.json`, and literal `Release` or `Debug`.

- [x] **Step 1: Write failing receipt and command-plan tests**

Use temporary directories and an injected command runner; do not install packages, clone rootfs, or modify the live WSL distro in these tests.

```python
def test_wsl_receipt_rejects_a_changed_rootfs_file(tmp_path):
    tree = tmp_path / "x8664_linux"
    tree.mkdir()
    binary = tree / "hello"
    binary.write_bytes(b"one")
    receipt = make_wsl_receipt(rootfs_trees=(hash_rootfs_tree("x8664_linux", tree),))
    binary.write_bytes(b"two")
    with pytest.raises(ValueError, match="x8664_linux"):
        validate_wsl_receipt(receipt, tmp_path)
```

Also cover wrong distro, architecture, source revisions, package-lock hash, library architecture/hash/import, missing tree, extra mutable file, and Release/Debug selection.

- [x] **Step 2: Run RED**

Run `python -m pytest -q tests/test_pytest_wsl.py`.

Expected: missing WSL support module.

- [x] **Step 3: Implement the versioned receipt and read-only verifier**

Use schema 1 from the spec. Hash each rootfs relative path, file type, size, and content. Verify the Linux Unicorn shared object through an isolated Python import probe using the requested configuration.

- [x] **Step 4: Implement idempotent setup planning and execution**

The setup driver must:

```text
1. Require Python 3.10+, cmake, ninja, git, pkg-config, and a C compiler.
2. Create ~/.cache/arm64emu/venv and install Qiling[test] dependencies.
3. Build Unicorn into ~/.cache/arm64emu/build/{Release,Debug}.
4. Clone/fetch qilingframework/rootfs into a WSL-local filtered sparse checkout.
5. Check out the exact commit recorded by Qiling/examples/rootfs.
6. Select arm64_android6.0 and x8664_linux without changing the Windows sparse checkout.
7. Atomically publish setup-receipt.json only after complete verification.
```

The setup tool reports missing system packages and exits nonzero; it does not elevate itself.

- [x] **Step 5: Define the pilot node contract**

`build_wsl_pilot_nodes()` returns semantic IDs for source/backend identity, socketpair/pass-fd, raw syscall/FD, one real proxy lifecycle node, Android ARM64, Android ARM, POSIX path conversion, child cleanup, and rootfs immutability. The exact pytest node IDs are bound after Task 16 conversion.

- [x] **Step 6: Run GREEN and negative controls**

Run `test_pytest_wsl.py` with `-n 4`; then invoke both CLIs against temporary fake receipts. Expected: all pure tests pass and all corruptions fail before external commands execute.

- [x] **Step 7: Commit**

```powershell
git -C Qiling add tests/support/wsl.py tests/tools/setup_wsl_tests.py tests/tools/verify_wsl_tests.py tests/test_pytest_wsl.py
git -C Qiling commit -m "test: define WSL test environment contracts"
```

### Task 12: Add The Windows Controller And WSL Workspace Tasks

**Files:**
- Create: `.vscode/setup-qiling-wsl-tests.ps1`
- Create: `.vscode/run-qiling-tests.ps1`
- Modify: `.vscode/tasks.json`
- Modify: `Qiling/tests/test_pytest_workspace.py`

**Interfaces:**
- Produces tasks `Setup/Qiling/Test/WSL`, `Verify/Qiling/Test/WSL`, and `Clean/Qiling/Test Evidence` without replacing current unittest tasks yet.
- Controller parameters: `-Backend Release|Debug`, `-Tier smoke|deep|certification`, optional `-Domain`, `-Node`, `-LastFailed`, `-WorkerBudget`, `-PlanOnly`, and `-MigrationCompat`.
- Setup wrapper parameters: `-VerifyOnly`, `-Rebuild`, and explicit `-InstallSystemPackages`.

- [x] **Step 1: Write failing task and plan-only controller contracts**

Extend `test_pytest_workspace.py` to require exact task labels, commands, and no dependency from existing Qiling test tasks. Invoke the controller with `-PlanOnly` and fake Windows/WSL collection manifests; assert each selected node is routed once and global heavy workers never exceed two.

- [x] **Step 2: Run RED**

Run `python -m pytest -q tests/test_pytest_workspace.py`.

Expected: missing scripts and task labels.

- [x] **Step 3: Implement explicit WSL setup wrapper**

When `-InstallSystemPackages` is supplied, invoke:

```powershell
wsl.exe -d Ubuntu-24.04 -u root -- apt-get update
wsl.exe -d Ubuntu-24.04 -u root -- apt-get install -y cmake ninja-build pkg-config python3-venv python3-dev build-essential git
```

Without that switch, fail with the exact command if a package is absent. Translate the workspace path with `wslpath`; invoke the tracked Python setup/verify tools from the mounted source.

- [x] **Step 4: Implement controller plan and receipt merge**

Route `host_linux` only to WSL, `host_windows` only to Windows, host-neutral nodes to Windows, and `requires_r2` to the first capable permitted host in Windows-then-WSL order. Partition the global worker budget before launching lanes. `-PlanOnly` writes the selected/routed plan without executing pytest.

- [x] **Step 5: Run GREEN without provisioning WSL**

Run the workspace contract and controller `-PlanOnly` tests. Run the setup wrapper with `-VerifyOnly` and assert its current expected failure names missing WSL prerequisites without changing the distro.

- [x] **Step 6: Commit**

```powershell
git -C Qiling add tests/test_pytest_workspace.py
git -C Qiling commit -m "test: verify local pytest workspace orchestration"
git add .vscode/setup-qiling-wsl-tests.ps1 .vscode/run-qiling-tests.ps1 .vscode/tasks.json Qiling
git commit -m "build: add local pytest and WSL controllers"
```

### Task 13: Convert Core Fast And Synthetic Modules

**Files:**
- Modify: `Qiling/tests/test_blob.py`
- Modify: `Qiling/tests/test_cpu_models.py`
- Modify: `Qiling/tests/test_history.py`
- Modify: `Qiling/tests/test_pathutils.py`
- Modify: `Qiling/tests/test_struct.py`
- Modify: `Qiling/tests/manifests/pytest-migration.json`

**Interfaces:**
- Produces native pytest nodes in `domain_core`.
- Splits path semantics into `host_windows` and `host_linux`; no module-level host skip remains.

- [x] **Step 1: Record baseline outcomes and set target state**

Run all five modules through unittest on Release and record IDs/outcomes. Change only their manifest entries to `target_state: "native"`.

- [x] **Step 2: Verify RED with the native gate**

Run `check_native_pytest.py --require-target-state native --manifest tests/manifests/pytest-migration.json`.

Expected: TST001/TST005 findings in these five modules.

- [x] **Step 3: Convert to native pytest**

Use plain test functions or plain pytest classes. Convert table loops to semantic parameters. Mark bounded object/codec/model checks `fast`; if a Blob or History node runs a real guest rather than a synthetic in-memory probe, mark that node `guest` instead of applying a module-wide marker.

For path tests, use:

```python
@pytest.mark.fast
@pytest.mark.host_linux
def test_convert_nt_to_posix():
    assert nt_to_native("../examples/rootfs/x86_windows", "C:\\", "C:\\test").endswith("/test")


@pytest.mark.fast
@pytest.mark.host_windows
def test_convert_posix_to_nt():
    assert posix_to_native("../examples/rootfs/x86_linux", "/", "/test").casefold().endswith("\\test")
```

- [x] **Step 4: Run GREEN, collection stability, and xdist**

Run the five modules with `--migration-compat -n 4 --dist worksteal`, collect twice, and compare new outcomes with the baseline receipt. Run the native gate for those paths; expected exit 0.

- [x] **Step 5: Commit**

Record replacement IDs and approved preserved/parametrized dispositions, then:

```powershell
git -C Qiling add tests/test_blob.py tests/test_cpu_models.py tests/test_history.py tests/test_pathutils.py tests/test_struct.py tests/manifests/pytest-migration.json
git -C Qiling commit -m "test: migrate core contracts to pytest"
```

### Task 14: Convert Portable Guest Modules

**Files:**
- Modify: `Qiling/tests/test_dos.py`
- Modify: `Qiling/tests/test_dos_exe.py`
- Modify: `Qiling/tests/test_edl.py`
- Modify: `Qiling/tests/test_macho.py`
- Modify: `Qiling/tests/test_macho_kext.py`
- Modify: `Qiling/tests/test_mcu.py`
- Modify: `Qiling/tests/test_qnx.py`
- Modify: `Qiling/tests/test_riscv.py`
- Modify: `Qiling/tests/test_shellcode.py`
- Modify: `Qiling/tests/test_tendaac15_httpd.py`
- Modify: `Qiling/tests/test_uefi.py`
- Modify: `Qiling/tests/manifests/pytest-migration.json`

**Interfaces:**
- Produces native `domain_core` or guest-OS domain nodes with `requires_rootfs` markers derived from actual paths.
- Preserves guest architecture, output, register, hook, and termination assertions exactly.

- [x] **Step 1: Record baseline and force cohort RED**

Run each module through unittest on Release. Record missing-rootfs skips separately from passes. Set the cohort to native in the manifest and verify the AST gate fails.

- [x] **Step 2: Convert assertions and resource lifetimes**

Use `pytest.mark.parametrize` for repeated architecture/input cases. Wrap each Qiling instance in a yield fixture or `try/finally` that calls its existing close path. Add `guest` to real guest nodes and `fast` only to bounded in-memory shellcode/metadata checks.

- [x] **Step 3: Replace imperative fixture skips**

Declare exact rootfs markers. A selected missing rootfs must fail in prerequisite validation; retain strict xfail only for a documented supported defect with its limitation ID.

- [x] **Step 4: Run focused GREEN and xdist isolation**

Run locally available nodes under `--migration-compat -n 4`. Run unavailable nodes through collection and source-equivalence review. Verify no writes under canonical rootfs trees.

- [x] **Step 5: Run native gate and update dispositions**

Expected: no unittest constructs in the eleven modules; each old ID maps to one new node or reviewed parameter set.

- [x] **Step 6: Commit**

```powershell
git -C Qiling add tests/test_dos.py tests/test_dos_exe.py tests/test_edl.py tests/test_macho.py tests/test_macho_kext.py tests/test_mcu.py tests/test_qnx.py tests/test_riscv.py tests/test_shellcode.py tests/test_tendaac15_httpd.py tests/test_uefi.py tests/manifests/pytest-migration.json
git -C Qiling commit -m "test: migrate portable guest suites to pytest"
```

### Task 15: Convert ELF, Debugger, And CLI Modules

**Files:**
- Modify: `Qiling/tests/test_debugger.py`
- Modify: `Qiling/tests/test_elf.py`
- Modify: `Qiling/tests/test_elf_ko.py`
- Modify: `Qiling/tests/test_elf_multithread.py`
- Modify: `Qiling/tests/test_qdb.py`
- Modify: `Qiling/tests/test_qltool.py`
- Modify: `Qiling/tests/manifests/pytest-migration.json`

**Interfaces:**
- Produces `domain_linux_arm64` and debugger/CLI nodes with explicit rootfs, port, and host-tool requirements.
- Any fixed debugger port uses matching `xdist_group` and `exclusive_resource(name, reason)` markers.

- [x] **Step 1: Record baseline and set native target state**

Run current ELF ARM64 dynamic/static selectors plus all pure CLI argument/parser tests. Record optional/missing fixture outcomes. Set the six modules to native and observe AST-gate RED.

- [x] **Step 2: Convert class setup, loops, and skips**

Parametrize ELF binaries and stop modes with semantic IDs. Convert `QL_FAST_TEST` skips into tier markers: expensive kernel/KEXT-style work is ordinary Deep unless its contract earns Smoke; no environment-driven skip remains.

- [x] **Step 3: Isolate debugger resources**

Allocate dynamic ports where supported. For any genuinely fixed endpoint, add both:

```python
@pytest.mark.xdist_group("debugger-port")
@pytest.mark.exclusive_resource("debugger-port", "guest debugger binds one fixed endpoint")
def test_fixed_debugger_endpoint(debugger_session):
    assert debugger_session.run_until_stop()
```

The converted module defines `debugger_session` as the fixture that owns the
endpoint and `run_until_stop() -> bool` as its bounded completion check.

- [x] **Step 4: Run GREEN on both backends**

Run all fast nodes with work stealing, then the locally available guest nodes with two workers. Verify subprocess and socket cleanup after failure injection.

- [x] **Step 5: Re-run the current Linux ARM64 workspace selection**

Use exact pytest nodes corresponding to `test_cpu_models`, dynamic ARM64 ELF, and static ARM64 ELF. Expected: same outcomes as the current unittest task on Release and Debug.

- [x] **Step 6: Commit**

```powershell
git -C Qiling add tests/test_debugger.py tests/test_elf.py tests/test_elf_ko.py tests/test_elf_multithread.py tests/test_qdb.py tests/test_qltool.py tests/manifests/pytest-migration.json
git -C Qiling commit -m "test: migrate ELF and debugger workflows to pytest"
```

### Task 16: Convert Linux-Host And Optional-Capability Modules And Pass The WSL Pilot

**Files:**
- Modify: `Qiling/tests/test_android.py`
- Modify: `Qiling/tests/test_kernel_proxy.py`
- Modify: `Qiling/tests/test_r2.py`
- Modify: `Qiling/tests/test_pathutils.py`
- Modify: `Qiling/tests/support/wsl.py`
- Modify: `Qiling/tests/test_pytest_wsl.py`
- Modify: `Qiling/tests/manifests/pytest-migration.json`
- Modify: `.vscode/setup-qiling-wsl-tests.ps1`

**Interfaces:**
- Finalizes `build_wsl_pilot_nodes()` with actual native pytest node IDs.
- Produces WSL-routed `host_linux + domain_linux_host` nodes and capability-routed `requires_r2` nodes in their natural cost/tier groups.

- [x] **Step 1: Record old Linux-host outcomes where currently executable**

Provision WSL explicitly:

```powershell
& .\.vscode\setup-qiling-wsl-tests.ps1 -InstallSystemPackages
& .\.vscode\setup-qiling-wsl-tests.ps1 -VerifyOnly
```

If system package installation cannot run noninteractively, stop and ask the user to execute the printed `wsl.exe -u root` command; do not route secrets through the agent. Run the old Android, kernel proxy, POSIX path, and available r2 selectors inside WSL on both Linux Unicorn configurations and record outcomes.

- [x] **Step 2: Set target state and verify RED**

Mark Android, kernel proxy, r2, and the remaining POSIX path entries native in the manifest. Run the AST gate; expected findings include class-level unittest skips and TestCase inheritance.

- [x] **Step 3: Split kernel-proxy classification at node level**

Convert `test_ipc_roundtrip` and `test_ptr_size_callable` to cross-platform `fast` nodes. Mark genuine proxy lifecycle, host syscall, FD, pointer-marshalling, and weak-reference tests `guest + host_linux + requires_rootfs("x8664_linux")`.

Run the no-proxy baseline and the owning x86-64 ELF hello node with one reversible output/termination fault. Merge only if both reject the same fault and assert the same contract; otherwise preserve the baseline as a WSL-routed guest node.

- [x] **Step 4: Convert Android, path, and r2 nodes**

Mark both Android identities `guest + host_linux + requires_rootfs("arm64_android6.0")`. Keep POSIX path conversion `fast + host_linux`. Mark r2 nodes by actual behavior (`guest` where Qiling executes) plus `requires_r2`; do not add a host marker.

- [x] **Step 5: Run the focused WSL pilot on Release**

Invoke `run_pytest_lane.py` with the exact pilot IDs, one heavy worker, and Release. Verify source/backend identity, socket inheritance, raw syscall/FD, proxy lifecycle, both Android identities, POSIX path, child cleanup, receipts, and rootfs hashes.

- [x] **Step 6: Run the identical pilot on Debug**

Use the Debug Linux `libunicorn.so`. Expected: same selected node IDs and outcomes; backend paths/hashes differ as recorded.

- [x] **Step 7: Run cross-platform fast controls on Windows**

Run the pure kernel-proxy IPC/size nodes and applicable r2-free contracts on Windows with `-n 4`; prove they no longer inherit a class-wide Linux skip.

- [x] **Step 8: Commit**

Commit Qiling conversion and pilot contracts first, then any parent wrapper adjustment and gitlink:

```powershell
git -C Qiling add tests/test_android.py tests/test_kernel_proxy.py tests/test_r2.py tests/test_pathutils.py tests/support/wsl.py tests/test_pytest_wsl.py tests/manifests/pytest-migration.json
git -C Qiling commit -m "test: route Linux host contracts through WSL"
git add .vscode/setup-qiling-wsl-tests.ps1 Qiling
git commit -m "build: verify WSL Qiling test prerequisites"
```

### Task 17: Convert Legacy PE And Windows x86/x64 Modules

**Files:**
- Modify: `Qiling/tests/test_pe.py`
- Modify: `Qiling/tests/test_pe_sys.py`
- Modify: `Qiling/tests/test_peshellcode.py`
- Modify: `Qiling/tests/test_windows_cpp_x86.py`
- Modify: `Qiling/tests/test_windows_cpp_x8664.py`
- Modify: `Qiling/tests/test_windows_debugger.py`
- Modify: `Qiling/tests/manifests/pytest-migration.json`

**Interfaces:**
- Produces `domain_windows_pe` native nodes using `tests.support.windows_pe`.
- Preserves the `QLWinSingleTest` subprocess boundary for crash/timeout-sensitive acceptance.

- [x] **Step 1: Record current x86/x64 and PE outcomes**

Run the six modules on Release and Debug. Preserve the exact two known wchar limitations and record all other outcomes, including tolerated DLL initialization qualifications.

- [x] **Step 2: Set native target state and verify RED**

Update only these manifest entries; run the AST gate and expect TestCase/lifecycle findings.

- [x] **Step 3: Convert helper and PE tests**

Convert `QLWinSingleTestHelperTests` to native pytest while importing the implementation from support. Parametrize PE architectures, cache modes, and stop modes with semantic IDs. Use node sandboxes for every cache or registry-writing case.

- [x] **Step 4: Convert x86/x64 C++ and debugger tests**

Preserve exact outputs, exception events, debugger commands, skips/xfails, and subprocess bounds. Use `exclusive_resource` only for a debugger endpoint that cannot be dynamically allocated.

- [x] **Step 5: Run GREEN on both backends with two heavy workers**

Run all six modules through the lane runner in `--migration-compat` mode. Verify 26 passing x64 cases plus the two unchanged strict limitations where that historical selection applies; do not infer that count for unrelated PE modules.

- [x] **Step 6: Verify native gate, canonical hashes, and dispositions**

Expected: no unittest execution constructs or cross-test imports in these modules; canonical x64 DLL and hive inputs remain unchanged.

- [x] **Step 7: Commit**

```powershell
git -C Qiling add tests/test_pe.py tests/test_pe_sys.py tests/test_peshellcode.py tests/test_windows_cpp_x86.py tests/test_windows_cpp_x8664.py tests/test_windows_debugger.py tests/manifests/pytest-migration.json
git -C Qiling commit -m "test: migrate Windows PE suites to pytest"
```

### Task 18: Convert Windows ARM64 Foundation Contracts

**Files:**
- Modify: `Qiling/tests/test_windows_arm64.py`
- Modify: `Qiling/tests/support/windows_arm64.py`
- Modify: `Qiling/tests/support/windows_pe.py`
- Modify: `Qiling/tests/manifests/pytest-migration.json`

**Interfaces:**
- Produces native `domain_windows_arm64_c_mt` fixture, loader, state, cache, ABI, collector, and selector nodes.
- Consumes `node_sandbox` so no test writes `Qiling/examples/rootfs/arm64_windows`.

- [x] **Step 1: Record the complete current module outcome on both backends**

Run `test_windows_arm64` through unittest with current task environment. Record all IDs, subtest identities, skips, and source/rootfs fingerprints.

- [x] **Step 2: Set target state and observe AST-gate RED**

Expected: TestCase, subTest, addCleanup, skip, and lifecycle findings.

- [x] **Step 3: Convert fixture/loader/state classes**

Convert `WindowsArm64FixtureTests`, `WindowsArm64StateTests`, `WindowsArm64ModulePathTests`, `WindowsArm64LoaderTests`, `WindowsStateRegressionTests`, `WindowsArm64MetadataTests`, `WindowsHeapAlignmentTests`, `WindowsArm64AbiTests`, `WindowsSelectorTests`, and `WindowsCollectorTests`. Assign cost per method: compiler/collector cases are `host_tool`, real guest execution is `guest`, and pure metadata/state contracts are `fast`.

- [x] **Step 4: Convert cache and entry-frame classes with isolated roots**

Convert `WindowsPeCacheRegressionTests` and `WindowsPeEntryFrameTests`; require `node_sandbox` for any registry overlay or cache output. Add a failure-injection test that runs two copies of the former shared-overlay scenario concurrently and proves distinct paths plus unchanged canonical inputs.

- [x] **Step 5: Run GREEN and xdist stress**

Run fast nodes with four workers and all host-tool/guest nodes with two on Release, then Debug. Repeat the prior collision pair ten times; no shared output path or flaky failure is permitted.

- [x] **Step 6: Commit**

```powershell
git -C Qiling add tests/test_windows_arm64.py tests/support/windows_arm64.py tests/support/windows_pe.py tests/manifests/pytest-migration.json
git -C Qiling commit -m "test: migrate Windows ARM64 foundation to pytest"
```

### Task 19: Convert Windows ARM64 Dynamic CRT Contracts

**Files:**
- Modify: `Qiling/tests/test_windows_arm64_dynamic_crt.py`
- Modify: `Qiling/tests/support/windows_pe.py`
- Modify: `Qiling/tests/manifests/pytest-migration.json`

**Interfaces:**
- Produces native `domain_windows_arm64_c_md` build, policy, initialization, API-set, fixture, setup, acceptance, relocation, and A72 nodes.
- Uses `ObservedPeCache` and worker-private rootfs/cache paths from support.

- [x] **Step 1: Record the full dynamic CRT baseline on Release and Debug**

Capture class/method and subtest identities, required runtime hashes, output, initializer evidence, cache events, and canonical fingerprints.

- [x] **Step 2: Set native target state and verify RED**

Run the AST gate; expected TestCase, subTest, cleanup, and lifecycle violations.

- [x] **Step 3: Convert host-tool and fast classes**

Convert `ChpeVersionTests`, `DynamicBuildTests`, `DynamicWorkflowTests`, `NativeCrtPolicyTests`, `DynamicFixtureTests`, `DynamicSetupTests`, and `A72FeatureTests`. Parameter IDs include CHPE version, linkage, sample identity, and rejected policy case.

- [x] **Step 4: Convert guest/cache classes**

Convert `NativeCrtInitializationTests`, `UcrtApiSetTests`, `DynamicAcceptanceTests`, and `WarmCrtRelocationTests`. Preserve native formatter evidence, required initializer success, full audit, normal exit, cold/warm path sets, and no-rewrite assertions.

- [x] **Step 5: Run GREEN and old/new equivalence**

Run fast nodes with four workers and heavy nodes with two on both backends. Compare new receipts to baseline and verify the current `/MD` task's selected contracts remain represented once.

- [x] **Step 6: Commit**

```powershell
git -C Qiling add tests/test_windows_arm64_dynamic_crt.py tests/support/windows_pe.py tests/manifests/pytest-migration.json
git -C Qiling commit -m "test: migrate ARM64 dynamic CRT coverage to pytest"
```

### Task 20: Convert Windows ARM64 C++ Core Contracts

**Files:**
- Modify: `Qiling/tests/test_windows_arm64_cpp.py`
- Modify: `Qiling/tests/support/windows_cpp.py`
- Modify: `Qiling/tests/manifests/pytest-migration.json`

**Interfaces:**
- Produces native `domain_windows_arm64_cpp` evidence, cache-isolation, core acceptance, workflow, build, collector, setup, and native-policy nodes.

- [x] **Step 1: Record complete C++ core baseline**

Run all classes on Release and Debug and retain exact workload/linkage IDs, events, cache modes, build identities, skips, and fixture hashes.

- [x] **Step 2: Set target state and verify RED**

Run the AST gate; expected TestCase/subTest findings.

- [x] **Step 3: Convert pure and host-tool classes**

Convert `CppEvidenceTests`, `CppWorkflowTests`, `CppBuildTests`, `CppCollectorTests`, `CppSetupTests`, and `CppNativePolicyTests`. Use semantic IDs from `CPP_LINKAGES` and `CPP_WORKLOADS`; do not encode Release/Debug as guest linkage.

- [x] **Step 4: Convert cache and core acceptance classes**

Convert `CppCacheIsolationTests` and `CppCoreAcceptanceTests`. Preserve one subprocess per crash-sensitive guest, full event/output/native-body predicates, and per-node staged rootfs/cache state.

- [x] **Step 5: Run GREEN with bounded parallelism**

Run all C++ core nodes on Release then Debug with two heavy workers. Verify no canonical write and no result-ID collision.

- [x] **Step 6: Commit**

```powershell
git -C Qiling add tests/test_windows_arm64_cpp.py tests/support/windows_cpp.py tests/manifests/pytest-migration.json
git -C Qiling commit -m "test: migrate ARM64 C++ core coverage to pytest"
```

### Task 21: Convert Windows ARM64 C++ Exception Contracts

**Files:**
- Modify: `Qiling/tests/test_windows_arm64_cpp_exceptions.py`
- Modify: `Qiling/tests/support/windows_cpp.py`
- Modify: `Qiling/tests/manifests/pytest-migration.json`

**Interfaces:**
- Produces native unwind, NtContinue boundary, exception acceptance, and cache-matrix nodes under `domain_windows_arm64_cpp`.

- [x] **Step 1: Record baseline and set native target state**

Run `NativeArm64UnwindTests`, `NtContinueBoundaryTests`, `CppExceptionAcceptanceTests`, and `CppCacheMatrixTests` on both backends. Record all workload/cache rows and native role evidence, then make the cohort fail the AST gate.

- [x] **Step 2: Convert context and boundary tests**

Replace TestCase assertions with plain assertions and parametrize packed/full unwind, context, API, and rejection cases with semantic IDs. Mark pure metadata/context nodes `fast` and real native execution `guest`.

- [x] **Step 3: Convert acceptance and cache matrices**

Parametrize linkage, optimization, workload, and cache mode into independently schedulable nodes. Preserve native throw/dispatch/handler/unwind evidence, exact lifetime events, full audit, normal exit, and cache immutability.

- [x] **Step 4: Run GREEN on both backends**

Use two heavy workers. Compare exact row sets and outcomes with baseline; ensure no duplicate IDs with C++ core nodes.

- [x] **Step 5: Run the whole converted C++ domain**

Run `--domain windows_arm64_cpp` through the lane runner on Release and Debug. Expected: every C++ node once, no unittest compatibility nodes from these two modules.

- [x] **Step 6: Commit**

```powershell
git -C Qiling add tests/test_windows_arm64_cpp_exceptions.py tests/support/windows_cpp.py tests/manifests/pytest-migration.json
git -C Qiling commit -m "test: migrate ARM64 C++ exceptions to pytest"
```

### Task 22: Convert ARM64EC Mode, Memory, Loader, And Initializer Contracts

**Files:**
- Modify: `Qiling/tests/test_windows_arm64ec.py`
- Modify: `Qiling/tests/support/windows_arm64ec.py`
- Modify: `Qiling/tests/manifests/pytest-migration.json`

**Interfaces:**
- Converts `HybridModeTests`, `HybridViewTests`, `HybridMemoryManagerTests`, `HybridHookTests`, `HybridLoaderTests`, `_HybridLoaderFixture`, `HybridLoadTransactionTests`, `HybridLoaderRebaseTests`, and `HybridInitializerTests`.
- Produces reusable pytest fixture `hybrid_loader_fixture` in support; the private TestCase base is removed.

- [x] **Step 1: Record the nine-class baseline on both backends**

Capture exact IDs, subtest labels, rollback state, hook order, selected-view facts, and source fingerprints without running later classes from the module.

- [x] **Step 2: Set only these class entries native and verify RED**

The AST gate must identify the selected classes while permitting untouched legacy classes under migration compatibility.

- [x] **Step 3: Convert mode, view, memory, and hook classes**

Use function-scoped fixtures with `ExitStack` for memory/coordinator/hook cleanup. Parametrize rejected modes, absent methods, engines, addresses, and hook kinds with explicit IDs. Mark synthetic coordinator/metadata checks `fast`.

- [x] **Step 4: Convert loader transactions, rebase, and initializer classes**

Replace `_HybridLoaderFixture` inheritance with `hybrid_loader_fixture`. Preserve exact publication/rollback snapshots, image/view ownership, entry ISA, initialization order, and failure poisoning. Mark real PE construction `guest`; pure transaction fixtures without guest execution remain `fast`.

- [x] **Step 5: Run focused GREEN serially and with xdist**

Run these classes' replacement node IDs on Release and Debug. Use four workers for fast nodes and two for guest nodes. Inject one loader failure per worker and verify independent rollback plus unchanged inputs.

- [x] **Step 6: Commit**

```powershell
git -C Qiling add tests/test_windows_arm64ec.py tests/support/windows_arm64ec.py tests/manifests/pytest-migration.json
git -C Qiling commit -m "test: migrate ARM64EC loader contracts to pytest"
```

### Task 23: Convert ARM64EC Windows State And API Contracts

**Files:**
- Modify: `Qiling/tests/test_windows_arm64ec.py`
- Modify: `Qiling/tests/support/windows_arm64ec.py`
- Modify: `Qiling/tests/manifests/pytest-migration.json`

**Interfaces:**
- Converts `_HybridSystemFixture`, `HybridWindowsStateTests`, and `HybridApiTests`.
- Produces fixture `hybrid_system_fixture` with atomic policy, heap, hook, context, and process cleanup.

- [x] **Step 1: Record the selected baseline and set target state**

Run only Windows-state and API classes on both backends. Record all policy/caller/target/API subtests and native-call evidence. Set those manifest entries native; verify AST-gate RED.

- [x] **Step 2: Replace `_HybridSystemFixture` with a yield fixture**

Build the same Qiling system fixture, register cleanup immediately after each acquired resource with `ExitStack`, yield a typed holder, and close in reverse order even when setup or assertion fails.

```python
@pytest.fixture
def hybrid_system_fixture():
    with ExitStack() as stack:
        fixture = create_hybrid_system_fixture(stack)
        yield fixture
```

- [x] **Step 3: Convert state tests and API matrices**

Parametrize API name, active ISA, caller, target, policy, override, and rejection reason into semantic IDs. Preserve explicit CALL precedence, native target admission, unsupported target errors, TEB/heap/last-error state, continuation rules, and full register/context assertions.

- [x] **Step 4: Run focused GREEN and failure cleanup controls**

Run fast and guest partitions on both backends. Inject constructor, hook, callback, and close failures; verify no retained hooks, mappings, heap allocations, subprocesses, or policy mutation.

- [x] **Step 5: Commit**

```powershell
git -C Qiling add tests/test_windows_arm64ec.py tests/support/windows_arm64ec.py tests/manifests/pytest-migration.json
git -C Qiling commit -m "test: migrate ARM64EC Windows API contracts to pytest"
```

## Approved Amendment: Iteration-Speed Checkpoint

Approved by the user on 2026-11-05. This is an additional gate between
Tasks 23 and 24, not a new milestone or a replacement for the original
migration, equivalence, Smoke, Deep, or Certification requirements. Retain
all earlier failures, baselines, receipts, and completion records unchanged.

**Scope:** First finish the Task 23 changes in its three planned files. Reuse
the existing worker-seed, sandbox, and receipt infrastructure. If a measured
preparation bottleneck requires a shared-infrastructure change, limit it to
`Qiling/tests/support/sandbox.py`, `Qiling/tests/conftest.py`, or
`Qiling/tests/support/receipts.py` and its corresponding existing
`test_pytest_sandbox.py`, `test_pytest_support.py`, or
`test_pytest_receipts.py` contract tests. Do not change production emulation,
canonical fixtures, backend selection, or host-wide settings.

- [x] **Checkpoint 1: Repair Task 23 with bounded reproductions**

Use the retained iterator-indexing failures and a weak-reference fixture
ownership probe as RED evidence. Verify that class-instance fixture aliases,
bound methods, hooks, and cleanup callbacks no longer retain closed Qiling
graphs after node teardown, including assertion failure. Do not substitute
unconditional garbage collection for releasing reachable owners. Run each
small reproducer immediately after its fix, before a larger cohort.

- [x] **Checkpoint 2: Separate preparation from mutable runtime state**

Use Task 8's `materialize_worker_seed` and `reset_node_sandbox` for repeated
immutable fixture preparation where measurements justify it. Prove one seed
materialization per descriptor per worker and independent node mutations.
Keep Qiling, Unicorn, coordinators, live PE views, heaps, hooks, journals,
policy, and registry/cache mutations node-private. Do not restore the old
class-shared live process or introduce initialized-process snapshots.

- [x] **Checkpoint 3: Measure the representative iteration path**

Select a fixed representative subset from the converted Task 23 state/API
nodes, including real hybrid construction and cross-ISA dispatch. Record its
exact node IDs and fixture/input identity before execution. Measure fixture
preparation, setup, test execution, teardown, controller wall time, per-worker
RSS, and actual worker/node overlap separately using existing receipt hooks
or a bounded private diagnostic. Keep native/Python ownership audits active.

Run the same subset serially and with two workers on each backend, using
`--max-worker-restart=0`, private writable state, and the same assertions and
inputs. Repeat each condition twice and retain both receipts. Require a lower
median parallel wall time, actual overlap of two worker PIDs, and no linear
per-node growth caused by retained fixture graphs. Report allocator high-water
behavior separately from live ownership. Set a measured per-worker memory
budget before attempting the larger cohort; do not increase concurrency to
hide a retention defect. A failed comparison keeps this checkpoint open.

- [x] **Checkpoint 4: Apply the bounded iteration rule**

After each edit, run the cheapest affected check first. During debugging,
use exact nodes and fail-fast selection rather than letting a known failing
full partition continue for hours. Only expand to affected cohorts after
local success. Reuse evidence only when its relevant source/input identity
matches; never relabel old failures as passing. Run every required Task 23
fast/guest, cleanup, legacy-caller, and both-backend acceptance gate before
task acceptance, without fail-fast exclusions hiding unexecuted coverage.

- [x] **Checkpoint 5: Review and resume the existing plan**

Record commands, phase timings, worker overlap, memory/ownership results,
immutable-input comparisons, and remaining limitations in this plan's private
Task 23 report and ledger. Require independent spec and quality approval for
Task 23 and any checkpoint changes before Task 24 starts. The heavy-worker
cap remains two unless measured receipts justify a separately reviewed change.
The final three Smoke runs per backend must still each finish below 300
seconds, and all 72 compound exception Certification rows remain mandatory.

### Task 24: Convert ARM64EC Initialization And Transaction Cleanup Contracts

**Files:**
- Modify: `Qiling/tests/test_windows_arm64ec.py`
- Modify: `Qiling/tests/support/windows_arm64ec.py`
- Modify: `Qiling/tests/manifests/pytest-migration.json`

**Interfaces:**
- Converts `HybridInitializationTests`, `HybridInitializationFailureTests`, `HybridMainEntryTests`, `HybridMainImageMetadataTests`, `HybridEcDllEntryTests`, `HybridConstructionCleanupTests`, `HybridAcquisitionCleanupTests`, and `HybridMainImageTransactionTests`.

- [x] **Step 1: Record baseline and make the slice RED**

Capture initializer order, pause/resume, main-entry ISA/frame, DLL entry, transaction publication, failure rollback, and cleanup evidence on both backends. Set the exact entries native and verify AST-gate failure.

- [x] **Step 2: Convert initialization and main-entry matrices**

Parametrize initializer outcome, ISA, paused state, entrypoint kind, and image metadata. Preserve one public run budget, pending-work rules, call-frame state, exact entry convention, and restored caller state.

- [x] **Step 3: Convert construction/acquisition/transaction cleanup**

Use `ExitStack` and worker-private images. Every rejection asserts no partial images, LDR records, function tables, helper pages, cache publications, hooks, or owned mappings survive.

- [x] **Step 4: Run GREEN with transactional mutations**

Run on both backends. Inject failure after each publication boundary and prove rollback state matches the pre-operation snapshot. Run two node sandboxes concurrently to detect shared journal/output state.

- [x] **Step 5: Commit**

```powershell
git -C Qiling add tests/test_windows_arm64ec.py tests/support/windows_arm64ec.py tests/manifests/pytest-migration.json
git -C Qiling commit -m "test: migrate ARM64EC initialization contracts to pytest"
```

### Task 25: Convert ARM64EC Metadata, Context, Coordinator, And Compiler Contracts

**Files:**
- Modify: `Qiling/tests/test_windows_arm64ec.py`
- Modify: `Qiling/tests/support/windows_arm64ec.py`
- Modify: `Qiling/tests/manifests/pytest-migration.json`

**Interfaces:**
- Converts `SharedMemoryTests`, `ExecutableRangeTests`, `HybridImageTests`, `FunctionOverrideCapabilityTests`, `Arm64XViewTests`, `RealHybridModuleViewTests`, `RealArm64XSystemModuleTests`, all `HybridContext*` classes, `HybridCoordinatorTests`, `HybridRepeatedStringTests`, `HybridQueuedContinuationTests`, `HybridRunBudgetTests`, `HybridScheduledCallTests`, `HybridHelperTests`, and `RealCompilerAdjustorTests`.
- Completes native pytest conversion of `test_windows_arm64ec.py`.

- [x] **Step 1: Record the remaining module baseline and set native state**

Record every remaining class on both backends, including controlled instruction counts, register widths, context groups, queue transitions, compiler-thunk routes, and expected failures. Verify AST-gate RED for the remaining classes.

- [x] **Step 2: Convert metadata and selected-view classes**

Parametrize machine, view, range, metadata version, function override, and rejection cases. Keep real PE checks distinct from synthetic decoder contracts. Preserve source/view hashes and close every PE owner.

- [x] **Step 3: Convert context and continuation classes**

Parametrize ISA and requested context groups with semantic IDs. Preserve full YMM high halves, x87 state, TEB, PC/SP ownership, rollback identity, frame-prefix validation, and continuation callback order.

- [x] **Step 4: Convert coordinator, budget, scheduled-call, helper, and compiler classes**

Use isolated engine pairs per node. Preserve count/deadline behavior, repeated-string handling, queued-call ordering, helper-slot writes, real compiler adjustor path, and fatal-latch semantics. Do not share coordinator or Unicorn objects across nodes.

- [x] **Step 5: Run whole-module GREEN and deterministic collection**

Run the complete converted module on Release and Debug with partitioned workers. Run two collections and the native AST/import gates. Expected: no migration compatibility node from this module and exact old/new outcome equivalence.

- [x] **Step 6: Commit**

```powershell
git -C Qiling add tests/test_windows_arm64ec.py tests/support/windows_arm64ec.py tests/manifests/pytest-migration.json
git -C Qiling commit -m "test: migrate ARM64EC coordinator coverage to pytest"
```

### Task 26: Convert ARM64EC Foundation Build And Acceptance Integration

**Files:**
- Modify: `Qiling/tests/test_windows_arm64ec_integration.py`
- Modify: `Qiling/tests/support/windows_arm64ec.py`
- Modify: `Qiling/tests/manifests/pytest-migration.json`

**Interfaces:**
- Converts `HybridAcceptanceTests`, `HybridBuildTests`, `HybridBuildRecordTests`, `HybridCollectorTests`, `HybridSetupTests`, and `HybridWorkflowTests`.
- Moves `ObservedHybridPeCache` to the support owner and completes `domain_arm64ec_foundation` selection.

- [x] **Step 1: Record the full foundation integration baseline**

Run all six classes on Release and Debug. Capture three identities, variants, tool/build records, closure, setup/verify, cache observations, cleanup, exit, audit, and task-contract outcomes.

- [x] **Step 2: Set native target state and verify RED**

Expected: TestCase, subTest, cleanup, and any remaining cross-test import findings.

- [x] **Step 3: Convert host-tool build/collector/setup classes**

Use temporary output roots per node and semantic identity/mutation IDs. Preserve exact compiler/linker arguments, object/library ownership, manifest hashes, source immutability, destination guards, and verify-only reuse.

- [x] **Step 4: Convert acceptance and workflow classes**

Parametrize identity and variant. Use `node_sandbox` and `QLWinSingleTest`. Preserve register, helper, selected-view, execution, cleanup, native-body, initializer, exit, audit, backend, and CPU oracles. Keep task-contract assertions focused on current labels until Task 36 cutover.

- [x] **Step 5: Run the whole foundation domain on both backends**

Use two heavy workers. Verify three acceptance identities remain unique, no Runtime module is selected, and canonical build/rootfs hashes remain unchanged.

- [x] **Step 6: Run native/import gates and update dispositions**

Expected: both ARM64EC foundation modules are fully native and no test imports from another test module.

- [x] **Step 7: Commit**

```powershell
git -C Qiling add tests/test_windows_arm64ec_integration.py tests/support/windows_arm64ec.py tests/manifests/pytest-migration.json
git -C Qiling commit -m "test: migrate ARM64EC foundation integration to pytest"
```

### Task 27: Convert ARM64EC Runtime Build, Setup, And Policy Contracts

**Files:**
- Modify: `Qiling/tests/test_windows_arm64ec_runtime.py`
- Modify: `Qiling/tests/support/windows_arm64ec_runtime.py`
- Modify: `Qiling/tests/manifests/pytest-migration.json`

**Interfaces:**
- Converts `HybridRuntimeBuildTests`, `HybridRuntimeCollectorTests`, `HybridRuntimeSetupTests`, `HybridRuntimeBuildRecordTests`, `HybridRuntimePolicyTests`, `HybridUcrtApiSetTests`, and `HybridSupplementaryFunctionTableTests`.
- Produces host-tool and fast nodes under `domain_arm64ec_runtime` without selecting foundation tests.

- [x] **Step 1: Record the seven-class baseline and set target state**

Run these classes on both backends; record identity/linkage/tool/manifest/policy/API-set/function-table cases and immutable input fingerprints. Mark only their entries native and verify AST-gate RED.

- [x] **Step 2: Convert build, collector, setup, and build-record classes**

Use node-private output roots and semantic sample IDs. Replace `setUp`/`addCleanup` file guards with yield fixtures that snapshot before execution and verify in `finally`. Preserve exact command graph, tool provenance, closure, signature, reuse, and destination-overlap rejection.

- [x] **Step 3: Convert policy, API-set, and supplementary table classes**

Parametrize enabled/disabled policy, module, alias, ISA, metadata format, and malformed record. Preserve cache-key semantics, selected-view ownership, native fallback, explicit overrides, and no-partial-publication assertions.

- [x] **Step 4: Run GREEN and parallel host-tool isolation**

Run fast nodes with four workers and host-tool nodes with two, first Release then Debug. Verify every output directory is node-private and all canonical builds/rootfs inputs remain unchanged.

- [x] **Step 5: Commit**

```powershell
git -C Qiling add tests/test_windows_arm64ec_runtime.py tests/support/windows_arm64ec_runtime.py tests/manifests/pytest-migration.json
git -C Qiling commit -m "test: migrate ARM64EC runtime contracts to pytest"
```

### Task 28: Convert ARM64EC Runtime Oracles, Codecs, And Process State

**Files:**
- Modify: `Qiling/tests/test_windows_arm64ec_runtime.py`
- Modify: `Qiling/tests/support/windows_arm64ec_runtime.py`
- Modify: `Qiling/tests/manifests/pytest-migration.json`

**Interfaces:**
- Converts `HybridRuntimeOracleTests`, `HybridCppRuntimeOracleTests`, `HybridRuntimeStagedCaseTests`, `HybridCacheCodecTests`, `HybridRuntimeCommandLineCellTests`, `HybridRuntimeCommandLineCellStateTests`, and `HybridRuntimeCacheObserverTests`.

- [x] **Step 1: Record baseline and make the slice RED**

Capture every C/C++ event, native body, cache schema, command-line cell, pointer, process-local state, and observer mutation case on both backends. Set target state and verify AST-gate failure.

- [x] **Step 2: Convert pure oracle and codec matrices**

Parametrize identity, linkage, cache mode, schema corruption, event mutation, and state mutation with semantic IDs. Mark synthetic result predicates and codecs `fast`; a test that actually launches Qiling remains `guest`.

- [x] **Step 3: Convert staged and process-state tests**

Use worker-private staged roots. Preserve source/view hashes, command-line bytes, heap pointer behavior, selected imports, per-process cache reconstruction, observer lifecycle, rollback, and cleanup.

- [x] **Step 4: Run GREEN and sensitivity controls**

Run fast nodes under work stealing and guest nodes with two workers on both backends. Re-run existing event, cache, pointer, and mutation negatives and compare outcome IDs with baseline.

- [x] **Step 5: Commit**

```powershell
git -C Qiling add tests/test_windows_arm64ec_runtime.py tests/support/windows_arm64ec_runtime.py tests/manifests/pytest-migration.json
git -C Qiling commit -m "test: migrate ARM64EC runtime oracles to pytest"
```

### Task 29: Convert ARM64EC Runtime Cache And Acceptance Matrices

**Files:**
- Modify: `Qiling/tests/test_windows_arm64ec_runtime.py`
- Modify: `Qiling/tests/support/windows_arm64ec_runtime.py`
- Modify: `Qiling/tests/manifests/pytest-migration.json`

**Interfaces:**
- Converts `HybridCacheReconstructionTests`, `HybridMixedCacheMatrixTests`, `HybridRuntimeAcceptanceTests`, `HybridRuntimeCacheMatrixTests`, and `HybridRuntimeWorkflowTests`.
- Completes `domain_arm64ec_runtime` without importing/selecting Foundation nodes.

- [x] **Step 1: Record baseline and set target state**

Capture exact uncached/cold/warm row sets, cache files and mtimes, process IDs/nonces, cleanup, runtime outputs, CLI workflow records, and task contracts for both backends.

- [x] **Step 2: Convert cache reconstruction and mixed-cache tests**

Parametrize identity and cache phase. Keep cold/warm pairs in one node where warm depends on the cold artifact; record two workload rows in that node receipt. Preserve independent process state, relocation, import/helper binding, no rewrite, rollback, and failed-evidence retention.

- [x] **Step 3: Convert acceptance, cache matrix, and workflow tests**

Use `QLWinSingleTest` and node sandboxes. Remove Foundation module selection from Runtime. Task contract tests continue to assert the old task graph until Task 36 changes it.

- [x] **Step 4: Run the runtime domain on both backends**

Use two heavy workers. Verify exact 18 runtime, nine mixed-cache, and six CLI records per backend where those remain the current contract; count workload rows separately from pytest nodes.

- [x] **Step 5: Run native/import gates and update dispositions**

Expected: `test_windows_arm64ec_runtime.py` is fully native, imports support only, and no foundation node appears in runtime collection.

- [x] **Step 6: Commit**

```powershell
git -C Qiling add tests/test_windows_arm64ec_runtime.py tests/support/windows_arm64ec_runtime.py tests/manifests/pytest-migration.json
git -C Qiling commit -m "test: migrate ARM64EC runtime acceptance to pytest"
```

### Task 30: Convert ARM64EC Exception Context, Export, And Build Contracts

**Files:**
- Modify: `Qiling/tests/test_windows_arm64ec_exceptions.py`
- Modify: `Qiling/tests/support/windows_arm64ec_exceptions.py`
- Modify: `Qiling/tests/manifests/pytest-migration.json`

**Interfaces:**
- Converts `Arm64ECExceptionContextFactsTests`, `Arm64ECExceptionExportTests`, `Arm64ECExceptionProbeBuildTests`, and `Arm64ECExceptionLifetimeBuildTests`.

- [x] **Step 1: Record baseline and set selected entries native**

Capture context layout, exports, compiler/linker commands, PE ownership, lifetime build records, immutable-source guards, and all mutation cases on both backends. Verify AST-gate RED.

- [x] **Step 2: Convert context and export contracts**

Parametrize payload types, values, macros, roles, and rejection cases. Preserve SDK offsets, flags, selected ISA, entry/body ownership, and exact raw metadata.

- [x] **Step 3: Convert probe and lifetime build contracts**

Replace cleanup chains with `ExitStack`; use node-private build roots. Preserve command graph, source/helper/tool hashes, output guards, replay refusal, and verify-only behavior.

- [x] **Step 4: Run GREEN and source mutation controls**

Run fast and host-tool partitions on both backends. Inject one changed source, one foreign output path, and one stale build identity; each must fail without altering canonical inputs.

- [x] **Step 5: Commit**

```powershell
git -C Qiling add tests/test_windows_arm64ec_exceptions.py tests/support/windows_arm64ec_exceptions.py tests/manifests/pytest-migration.json
git -C Qiling commit -m "test: migrate ARM64EC exception build contracts to pytest"
```

### Task 31: Convert ARM64EC Exception Lifetime Oracles And Acceptance

**Files:**
- Modify: `Qiling/tests/test_windows_arm64ec_exceptions.py`
- Modify: `Qiling/tests/support/windows_arm64ec_exceptions.py`
- Modify: `Qiling/tests/manifests/pytest-migration.json`

**Interfaces:**
- Converts `Arm64ECExceptionLifetimeOracleTests`, `Arm64ECExceptionLifetimeRuntimeBindingTests`, `Arm64ECExceptionLifetimeRunnerContractTests`, and `Arm64ECExceptionLifetimeAcceptanceTests`.
- Completes the lifetime portion of `domain_arm64ec_exceptions`.

- [x] **Step 1: Record baseline and set target state**

Capture event order, source/exception identity, cleanup, SIMD/nonvolatile state, native roles, initializer/exit/audit evidence, runner failures, and accepted result records on both backends.

- [x] **Step 2: Convert pure lifetime oracles**

Parametrize event, writer, role, register, and corruption cases. Keep exact literal ordering and high-half SIMD sensitivity; mark these nodes `fast`.

- [x] **Step 3: Convert runtime binding and runner contracts**

Use node-private run roots and `QLWinSingleTest`. Preserve process status, timeout, affinity restoration, constructor/close audit, source guards, result publication, and failure retention.

- [x] **Step 4: Convert real lifetime acceptance**

Mark real runs `guest`; preserve the accepted `/MD`, `/Od`, uncached `x64-exe-ec-dll` identity as lifetime coverage, not a row from the compound 72-row matrix.

- [x] **Step 5: Run GREEN on both backends**

Run fast nodes in parallel and lifetime guest acceptance with the global heavy cap. Re-run cleanup, identity, and SIMD corruption controls through the public predicate.

- [x] **Step 6: Commit**

```powershell
git -C Qiling add tests/test_windows_arm64ec_exceptions.py tests/support/windows_arm64ec_exceptions.py tests/manifests/pytest-migration.json
git -C Qiling commit -m "test: migrate ARM64EC exception lifetime to pytest"
```

### Task 32: Convert Compound Exception Build And Static Oracle Contracts

**Files:**
- Modify: `Qiling/tests/test_windows_arm64ec_exception_matrix.py`
- Modify: `Qiling/tests/support/windows_arm64ec_exceptions.py`
- Modify: `Qiling/tests/manifests/pytest-migration.json`

**Interfaces:**
- Converts `ExceptionMatrixBuildTests`, `ExceptionMatrixOracleTests`, `ExceptionMatrixDecodeTests`, `ExceptionMatrixCacheContractTests`, and `ExceptionMatrixRunnerContractTests`.

- [x] **Step 1: Record the five-class baseline and set target state**

Capture all 12 build identities, ten-case/184-event literals, raw decoder cases, cache contracts, runner process/failure contracts, and immutable-source checks on both backends. Verify AST-gate RED.

- [x] **Step 2: Convert build and oracle matrices**

Parametrize linkage, optimization, topology, case, role, and mutation with semantic IDs. Preserve compiler/linker graph, PE views, EH metadata, ownership, exact event counts, and failure sentinels.

- [x] **Step 3: Convert decoder, cache, and runner contracts**

Keep valid input controls separate from corruption parameters. Use node-private run/cache roots and preserve no-publication-on-failure, process exit, affinity, audit, and evidence path checks.

- [x] **Step 4: Run GREEN with fast/host-tool partitions**

Run both backends. Compare collected parameter IDs and outcomes to the baseline's subtest labels; no guest matrix row is executed in this task.

- [x] **Step 5: Commit**

```powershell
git -C Qiling add tests/test_windows_arm64ec_exception_matrix.py tests/support/windows_arm64ec_exceptions.py tests/manifests/pytest-migration.json
git -C Qiling commit -m "test: migrate compound exception contracts to pytest"
```

### Task 33: Convert Compound Exception Runtime Proof And Result Contracts

**Files:**
- Modify: `Qiling/tests/test_windows_arm64ec_exception_matrix.py`
- Modify: `Qiling/tests/support/windows_arm64ec_exceptions.py`
- Modify: `Qiling/tests/manifests/pytest-migration.json`

**Interfaces:**
- Converts `ExceptionMatrixWriteInstructionTests`, `ExceptionMatrixWriteLedgerTests`, `ExceptionMatrixRuntimeProofTests`, `ExceptionMatrixTopologyRuntimeProofTests`, `ExceptionMatrixOwnershipTests`, `ExceptionMatrixCacheTests`, `ExceptionMatrixUncachedTests`, `ExceptionMatrixResultTests`, and `ExceptionMatrixPilotTests`.

- [x] **Step 1: Record selected baseline and make the slice RED**

Capture scalar writer proof, ledger mutations, native runtime roles, topology, storage ownership, cache/uncached records, result mutations, and pilot runner behavior. Set the entries native and verify AST-gate failure.

- [x] **Step 2: Convert instruction, ledger, and runtime proof tests**

Parametrize ISA, role, case, width, address/value mutation, and selected PE source. Preserve actual instruction bytes, prestate registers, effective addresses, full-width values, and publication counts.

- [x] **Step 3: Convert topology, ownership, cache, result, and pilot tests**

Use worker-private run roots. Preserve source/exception identity, nested/rethrow/constructor cleanup, storage owner, cache immutability, result schema, audit, exit, and rejected-mutation behavior.

- [x] **Step 4: Run GREEN without the full 72-row acceptance**

Run converted proof/contract nodes on both backends. Execute only the designated bounded pilot identities, clearly labeled non-certification.

- [x] **Step 5: Commit**

```powershell
git -C Qiling add tests/test_windows_arm64ec_exception_matrix.py tests/support/windows_arm64ec_exceptions.py tests/manifests/pytest-migration.json
git -C Qiling commit -m "test: migrate compound exception proof contracts to pytest"
```

### Task 34: Convert And Run The 72-Row Compound Exception Certification

**Files:**
- Modify: `Qiling/tests/test_windows_arm64ec_exception_matrix.py`
- Modify: `Qiling/tests/manifests/pytest-migration.json`
- Modify: `Qiling/tests/manifests/local-smoke.json`

**Interfaces:**
- Converts `ExceptionMatrixAcceptanceTests`.
- Produces 12 identity parameters times two execution groups per backend: `uncached` emits one row and `cache-pair` emits ordered cold and warm rows, yielding 36 rows per backend and 72 total.
- Marks every acceptance node `guest + certification + domain_arm64ec_exceptions`.
- Adds one separate `guest + domain_arm64ec_exceptions` Deep node for the
    measured `/MD`, `/Od`, `x64-exe-ec-dll`, uncached vertical slice; it is not
    counted among the 72 certification rows.

- [x] **Step 1: Record the old acceptance selector and set target state**

Bind the existing official 72-row evidence to source/build identities as migration baseline. Set acceptance entries native and verify AST-gate RED without rerunning the old matrix merely to create the red check.

- [x] **Step 2: Parametrize identity and execution group**

Use semantic IDs such as `MT/Od/mixed-image/uncached` and `MD/O2/x64-exe-ec-dll/cache-pair`. Each cache-pair node creates cold state and consumes it warm in the same sandbox, while publishing two independently validated workload rows.

Add `test_compound_exception_smoke` as a separate node that invokes the same
public runner and predicate for `/MD`, `/Od`, `x64-exe-ec-dll`, uncached. It
must not publish into the certification result namespace.

- [x] **Step 3: Run focused synthetic GREEN**

Run collection, result-schema, mutation, and fake-runner controls. Expected per backend: 24 certification nodes and 36 unique workload rows; no guest execution yet.

- [x] **Step 4: Run Release certification**

Invoke only this matrix through `run_pytest_lane.py` with two heavy workers, no retries, and a fresh run root. Verify 12 uncached plus 12 cold/warm pairs produce 36 accepted rows, all mutation controls remain sensitive, and source/fixture hashes are unchanged.

- [x] **Step 5: Run Debug certification**

Repeat from a separate fresh run root with Debug. Verify another 36 accepted rows and distinct process/run identities.

- [x] **Step 6: Reconcile all 72 rows**

Read both lane receipts independently; require exact identity/cache/backend Cartesian coverage, no duplicate row UUID, all exits zero, all audits empty, all initializers complete, and all immutable-input fences clean.

- [x] **Step 7: Retain the separate Deep topology candidate**

Keep `test_compound_exception_smoke` as a non-certification Deep node despite
its historical name. It is not in `local-smoke.json`, and no certification node
receives the `smoke` marker.

- [x] **Step 8: Commit**

```powershell
git -C Qiling add tests/test_windows_arm64ec_exception_matrix.py tests/manifests/pytest-migration.json tests/manifests/local-smoke.json
git -C Qiling commit -m "test: migrate compound exception certification to pytest"
```

### Task 35: Close The Migration Inventory And Finalize Smoke Selection

**Files:**
- Modify: `Qiling/tests/manifests/pytest-migration.json`
- Modify: `Qiling/tests/manifests/local-smoke.json`
- Modify: `Qiling/tests/test_pytest_inventory.py`
- Modify: `Qiling/tests/test_pytest_markers.py`
- Modify: `Qiling/tests/test_pytest_lane.py`

**Interfaces:**
- Produces a reviewed disposition for all 1,564 baseline IDs.
- Produces an exact Smoke manifest whose current collected nodes equal all supported `fast` nodes. The six former guest representatives remain in Deep.

- [x] **Step 1: Write failing closure contracts**

Add tests requiring zero `pending` reviews, every preserved/parametrized old ID to have replacement IDs, every merge to have sensitivity evidence, every declassification to have a destination/rationale, and all replacement IDs to exist in current collection.

- [x] **Step 2: Run RED**

Run inventory and marker tests.

Expected: failures enumerate remaining pending entries and absent Smoke IDs rather than reporting only a count.

- [x] **Step 3: Review and close every disposition**

Reconcile the current pytest collection against the 1,564 unique old IDs. Execute one-time sensitivity controls for every nontrivial merge. Approve `test_posix.py`, `test_perf.py`, and `test_windows_stdio.py` declassification only after confirming zero unique correctness loss.

- [x] **Step 4: Build the candidate Smoke manifest**

Include every supported fast node, including naturally selected WSL nodes. Remove the six
previously selected guest representatives from the manifest and Smoke markers;
retain their exact node IDs, fixtures, and assertions in Deep. Record exact node
ID, host, cost, fixtures, family, rationale, and measured duration when applicable.

- [x] **Step 5: Run the candidate Smoke tier and tune only by contract**

Implement the approved Smoke fast/heavy overlap with a shared worker budget,
combined process-tree supervision, phase-private collection paths, peer
cancellation on failure, and exact receipt reconciliation. Verify these
contracts and preserve ordered execution for Deep and Certification.

Run through the real controller on Release and Debug. If a run exceeds 300
seconds, optimize the selected fast work or runner without raising the budget,
removing fast coverage, or weakening an oracle. The six moved guest tests remain
in Deep rather than being replaced in Smoke.

- [x] **Step 6: Verify exact selection and deterministic collection**

The Smoke coverage contract requires manifest IDs to equal collected Smoke IDs,
the six moved guest nodes to be absent from Smoke and selected in Deep, no
certification node, no duplicate, and no stale ID. Run twice on Windows and WSL lanes.

- [x] **Step 7: Run the native gate excluding only approved declassified files**

Expected: all supported correctness nodes pass; ELF-loaded nodes are reported as
outside the local tiers, and the three approved non-correctness files are
reported only as pending physical relocation for Task 36.

- [x] **Step 8: Commit**

```powershell
git -C Qiling add tests/manifests/pytest-migration.json tests/manifests/local-smoke.json tests/test_pytest_inventory.py tests/test_pytest_markers.py tests/test_pytest_lane.py
git -C Qiling commit -m "test: close pytest migration coverage inventory"
```

### Task 36: Perform The Atomic Pytest Task Cutover

**Files:**
- Delete: `Qiling/tests/test_posix.py`
- Move: `Qiling/tests/test_perf.py` to `Qiling/tests/tools/profile_qiling_tests.py`
- Move: `Qiling/tests/view_perf_results.py` to `Qiling/tests/tools/view_perf_results.py`
- Move: `Qiling/tests/test_windows_stdio.py` to `Qiling/examples/crackme_x86_windows_instruction_count.py`
- Modify: `Qiling/tests/test_onlinux.sh`
- Modify: `Qiling/tests/test_pe.bat`
- Modify: `Qiling/ARCHITECTURE/os-posix.md`
- Modify: `Qiling/pyproject.toml`
- Modify: `Qiling/tests/conftest.py`
- Modify: `Qiling/tests/test_pytest_workspace.py`
- Modify: `.vscode/run-qiling-tests.ps1`
- Modify: `.vscode/tasks.json`

**Interfaces:**
- Removes `--migration-compat` from supported workspace execution.
- Produces Qiling tier tasks `Test/Qiling/{Smoke,Deep,Certification}/{Release,Debug}`.
- Produces workspace tasks `Test/All/{Smoke,Deep,Certification}/{Release,Debug}` with `Test/All/Smoke/Release` as the default.
- Keeps focused domain tasks, adding `Test/Qiling/Windows ARM64EC Exceptions/{Release,Debug}`.

- [x] **Step 1: Write failing final task-graph and declassification contracts**

Require exact new labels, no old `Test/All/{Release,Debug}`, no unittest command under any Qiling task, one Qiling controller invocation per aggregate, all dependencies resolved, and the three declassified scripts absent from pytest collection.

- [x] **Step 2: Run RED**

Run `test_pytest_workspace.py`, the AST gate over all correctness modules, and full `pytest --collect-only`.

Expected: old task labels/commands and discovered/declassified files violate the final contract.

- [x] **Step 3: Move/delete non-correctness entry points**

Use `git mv` for profiling/viewer/stdio tools. Replace `test_posix.py` with domain marker selection rather than another aggregate module. Update `test_onlinux.sh`, `test_pe.bat`, and architecture docs to invoke pytest domain/tier commands and propagate nonzero exits.

- [x] **Step 4: Disable migration compatibility**

Remove the option from workspace commands and make unmarked legacy collection a hard error. Run `check_native_pytest.py` over every configured correctness path; expected zero violations.

- [x] **Step 5: Replace Qiling and workspace test tasks**

Focused tasks invoke `.vscode/run-qiling-tests.ps1 -Tier deep` with these exact
domain mappings and the selected literal `Release` or `Debug` backend:

| Focused task family | Domain |
| --- | --- |
| `Test/Qiling/Linux ARM64/*` | `linux_arm64` |
| `Test/Qiling/Windows ARM64 C MT/*` | `windows_arm64_c_mt` |
| `Test/Qiling/Windows ARM64 C MD/*` | `windows_arm64_c_md` |
| `Test/Qiling/Windows ARM64 C++/*` | `windows_arm64_cpp` |
| `Test/Qiling/Windows ARM64EC Foundation/*` | `arm64ec_foundation` |
| `Test/Qiling/Windows ARM64EC Runtime/*` | `arm64ec_runtime` |
| `Test/Qiling/Windows ARM64EC Exceptions/*` | `arm64ec_exceptions` |

Each retains only its required build/rootfs dependencies. Tier tasks invoke the
controller once. Workspace aggregates run the corresponding Unicorn native,
Unicorn Python, and Qiling tier without selecting any Qiling node twice.

- [x] **Step 6: Run GREEN task and discovery contracts**

Parse all task dependencies, query VS Code task discovery, run both host collections twice, and verify the manifest union equals the global selected set. Run a small exact-node task through the VS Code task API.

- [x] **Step 7: Commit Qiling cutover**

```powershell
git -C Qiling add pyproject.toml ARCHITECTURE/os-posix.md tests/conftest.py tests/test_onlinux.sh tests/test_pe.bat tests/test_pytest_workspace.py tests/tools/profile_qiling_tests.py tests/tools/view_perf_results.py tests/manifests/pytest-migration.json tests/manifests/local-smoke.json examples/crackme_x86_windows_instruction_count.py
git -C Qiling add -u tests/test_posix.py tests/test_perf.py tests/view_perf_results.py tests/test_windows_stdio.py
git -C Qiling commit -m "test: cut Qiling over to native pytest"
```

- [x] **Step 8: Commit**

```powershell
git add .vscode/run-qiling-tests.ps1 .vscode/tasks.json Qiling
git commit -m "build: expose local pytest testing tiers"
```

### Task 36.1: Reduce Smoke Fast-Wave Startup Overhead

The user authorized scheduling option 1 after the controller exceeded its
unchanged 300-second Smoke limit. This task is a prerequisite to Task 37 Step 3.

**Files:**
- Modify: `Qiling/tests/tools/run_pytest_lane.py`
- Modify: `Qiling/tests/test_pytest_lane.py`
- Modify: `docs/superpowers/specs/2026-09-27-local-pytest-xdist-testing-design.md`

**Requirements:**
- For a fast-wave selection with more than two domains, keep the two domains
  with the most selected nodes in separate waves and combine all remaining
  domains into one wave. Break size ties by first-seen domain order.
- Preserve selected-node order within each wave and order waves by the first
  selected node they contain. For zero, one, or two domains, retain the current
  per-domain behavior.
- Prove exact node coverage without duplicates and a maximum of three fast
  phase launches for the current eight-domain Smoke selection.
- Preserve worker counts, `--max-worker-restart=0`, selection, fixtures,
  failure-stop behavior, receipt validation, process/tree limits, and the
  strict 300-second controller deadline. Do not add retries or skips.
- Add focused grouping and lane-command regression tests. Run
  `pytest -q tests/test_pytest_lane.py` before attempting a real controller
  candidate; the candidate must meet the existing deadline and resource gates
  before Task 37's three-pass acceptance begins.

### Task 37: Run Final Local Acceptance And Publish Measured Documentation

**Files:**
- Modify: `README.md`
- Modify: `docs/test-writing-practices.md`
- Modify: `docs/testing-overview.md`
- Modify: `docs/windows-x64-arm64-support-matrix.md`
- Modify: `docs/superpowers/plans/2026-09-27-local-pytest-xdist-testing.md`

**Interfaces:**
- Consumes the final committed Qiling and parent task cutover.
- Produces authoritative collected-node counts, tier/domain ownership, prerequisite instructions, measured durations/memory, WSL identities, and completion checkboxes.

- [x] **Step 1: Freeze final source and immutable-input fingerprints**

Record parent/Qiling/Unicorn revisions, pytest/xdist/psutil versions, Windows and WSL Python/backend identities, rootfs setup receipts, task graph, and canonical fixture hashes before acceptance. Do not edit source during a long gate.

- [x] **Step 2: Prove deterministic full collection**

Run two clean full collections per host lane and backend. Require stable ordered IDs within each lane, Release/Debug ID equality, disjoint Windows/WSL sets, exact global union, zero duplicates, and all 1,564 old IDs reconciled by the disposition map.

- [x] **Step 3: Run three measured Smoke passes per backend**

Run Release three consecutive times, then Debug three consecutive times, through `Test/Qiling/Smoke/*`. Each controller receipt must report less than 300 seconds wall clock from verify-only preflight through combined summary. Require identical node sets and no source/input changes.

- [x] **Step 4: Run Deep on both backends**

Run `Test/Qiling/Deep/Release` and Debug. Require every supported non-certification node exactly once, allowed capability skips only, no retries, clean child teardown, and valid receipts.

Run Deep and Certification heavy phases with resource-fitted heavy workers
(see Global Constraints), in ordered fresh-worker waves of heavy workers × 50
nodes (at least 100) that stop at the first failing wave, longest measured
nodes first from the checked-in measurement manifest, with known large-memory
nodes (measured at 3 GiB or more) dealt round-robin into different waves. Their
whole-run wall bound is 21,600 seconds; Smoke keeps 300 seconds.

- [x] **Step 5: Run Certification on both backends**

Run `Test/Qiling/Certification/Release` and Debug from fresh run roots. Verify the 72 ARM64EC compound rows plus every other certification node, exact workload row sets, normal exits, native evidence, audits, and immutable inputs.

Evidence for Steps 1-5: final acceptance root
`build/test-runs/acceptance/20261118-main-27`, all gates passed against an
unchanged frozen source fence (10,140 files, 0 differences). Two collections
per backend matched at 4,773 unique nodes. Three Smoke runs per backend passed
3,119 nodes each in 158.33-162.72 s; Deep passed 4,743 nodes per backend
(Release 2,671.43 s, Debug 2,676.33 s); Certification passed 4,773 nodes and
all 36 compound rows per backend (Release 4,433.40 s, Debug 4,516.05 s). Each
run's only non-passing nodes were the two expected `test_struct.py` wchar
xfails. Runs invoked the live controller directly with explicit unisolated
opt-in and the automatic worker budget; WSL items are historical per the scope
note.

- [x] **Step 6: Run Unicorn and workspace aggregates**

Run Unicorn native CTest and Python regressions on both backends. Native CTest
uses the same resource-fitted parallelism and records it in its receipt. Run one `Test/All/Smoke/Release` through the VS Code task API and verify terminal exit/output attribution. Validate the Deep and Certification aggregate dependency graphs without redundantly rerunning already accepted Qiling evidence.

Under the approved local-supervision fallback, use the explicitly opted-in
`Test/All/Smoke/Release/AllowUnisolated` aggregate for the passing editor run.
The default aggregate retains its test-data-isolation guard.

Status: passed. The first two editor attempts ran under the Microsoft Store
`pwsh` app alias, which cannot be assigned to the test Job: 88
`tests/test_pytest_workspace.py` nodes that launch nested `pwsh` failed with
`PermissionError: [WinError 5]` from `AssignProcessToJobObject`, and the
controller rejected the lane receipts
(`build/test-runs/qiling/Release-ead6b839985a4c9ca9ba59bbdd2eb2ea`). With the
official non-packaged `win-x64.zip` PowerShell 7.7.0 first on VS Code's
`PATH`, `Test/All/Smoke/Release/AllowUnisolated` through the VS Code task API
passed:
- Unicorn native CTest passed 12 tests in 9.50 s with a resource-fitted
  allocation in `native.json`
  (`build/test-runs/unicorn/Release-9cc965cd185747429fd8571d1359d630`).
- The Unicorn Python task passed.
- Qiling Smoke passed 3,119 nodes (3,117 plus the two wchar xfails) in
  139.48 s, each node once
  (`build/test-runs/qiling/Release-178e1ff084be4c86a21b19a004b0ae42`).

The Deep and Certification aggregates each depend, in sequence, on Unicorn
Native, Unicorn Python and the matching Qiling tier and backend.

- [x] **Step 7: Update maintained documentation from receipts**

Replace unittest guidance with native pytest fixtures, semantic parametrization, marker rules, isolation, WSL routing, focused/tier commands, and evidence requirements. Record actual unique node, skip, workload-row, and certification counts and measured wall/memory values. Keep historical documents unchanged.

- [x] **Step 8: Run documentation and task consistency checks**

Verify every documented task exists, every count comes from a retained receipt,
every local link resolves, Markdown has no unfinished markers, and
`git diff --check` passes in parent and Qiling.

- [x] **Step 9: Request independent source and documentation reviews**

Review the complete Qiling migration against the design and disposition ledger, then review maintained docs against final receipts. Fix Critical/Important findings with focused RED/GREEN checks and one scoped re-review; do not rerun unaffected multi-hour evidence solely for wording changes.

- [x] **Step 10: Commit**

Mark every completed plan checkbox only after its evidence exists, then:

```powershell
git add README.md docs/test-writing-practices.md docs/testing-overview.md docs/windows-x64-arm64-support-matrix.md docs/superpowers/plans/2026-09-27-local-pytest-xdist-testing.md
git commit -m "docs: record local pytest testing workflow"
```

- [x] **Step 11: Verify final repository state**

Require clean parent, Qiling, and Unicorn worktrees; parent Qiling gitlink equals Qiling HEAD; final task graph has unique labels and resolved dependencies; and no process from acceptance remains active.

## Spec Coverage Self-Review

| Approved requirement | Implemented by tasks |
| --- | --- |
| Freeze 1,690 raw / 1,564 unique unittest baseline and reviewed dispositions | 1, 4, 35 |
| Native pytest dependencies, strict markers, deterministic collection | 1-4 |
| Remove cross-test imports and establish support ownership | 4-7 |
| Worker-private fixtures, immutable inputs, failed evidence | 8-9 |
| Two-phase xdist scheduling and adaptive shared budget (resource-fitted: min of logical CPUs and memory fit) | 9-10, 12, 37 |
| Windows/WSL host routing and Linux-native Unicorn/rootfs setup | 11-12, 16 |
| Convert all Qiling correctness modules | 13-34 |
| Remove duplicate aggregators and declassify profiling/demos | 35-36 |
| Preserve 72 compound exception rows as Certification | 32-34, 37 |
| Exact Smoke/Deep/Certification and focused commands | 10, 35-36 |
| No retries, strict failures, deterministic receipts, last-failed | 8-12 |
| Atomic user-visible cutover with no permanent mixed runner | 35-36 |
| Three sub-five-minute Smoke runs on each backend | 35, 37 |
| Deep, Certification, Unicorn, task graph, and documentation closure | 37 |
| CI and change-aware selection remain out of scope | Global Constraints, 36-37 |

Type/interface review: Tasks 1-12 define every shared dataclass, function, CLI,
marker, fixture, manifest, and receipt consumed by Tasks 13-37. Later tasks use
the exact names defined by their prerequisite tasks; no second runner, fixture
ledger, or backend-selection mechanism is introduced.