# Workspace Environment Port Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make the workspace build and test on x64 Python 3.15 and Visual Studio
2026 (Build Tools 2026 with MSVC 14.52), and remove Visual Studio 2022 support
from the environment tooling.

**Architecture:** Every consumer of Visual Studio finds it with vswhere,
restricted to Visual Studio 2026 or newer. There are three consumers, and each
runs its own short query:

- the guest builder's `Get-ValidatedToolsetDirectory`;
- a new `.vscode/run-cmake.ps1` wrapper, which the CMake tasks call;
- the native CTest runner.

The Unicorn build tree is migrated once to the `Visual Studio 18 2026`
generator. On Python 3.15, Qiling skips `windows-curses` and `python-fx` and
imports python-fx's viewer lazily.

**Tech Stack:**
- PowerShell 7.7, vswhere 3.1.7, and CMake 4.3.1 bundled with Build Tools
  2026, with MSVC 14.52.37025.
- Python 3.15.2. Poetry 2.5.1 is used only to regenerate the lock file.
- pytest, run through [run-qiling-tests.ps1](../../../.vscode/run-qiling-tests.ps1).

**Spec:** [Workspace environment port design](../specs/2026-11-20-workspace-environment-port-design.md).

## Global Constraints

- **Compiler baseline:** MSVC 14.52 from Visual Studio 2026. Visual Studio 2022
  is not supported.
- **Locating Visual Studio:** every consumer uses vswhere from
  `%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe` with the
  selection `-products '*' -version '[18.0,)'`.
- **Self-contained consumers:**
  - Each consumer runs its own short vswhere query. There is no shared helper
    script.
  - The builder and the CTest runner gain no dependency on sibling files.
  - The set of helpers that the exception builders load from
    `build-windows-arm64.ps1` stays the same.
- **Tests:** a test in this sub-project's domains that depends on Visual Studio
  2022 is ported or removed. No skips, `xfail` markers or tolerated failures.
- **Gate:** the domains are `core`, `linux_arm64`, `linux_host` and
  `windows_pe`, on both the Release and Debug backends.
- **Fixtures:**
  - Canonical fixtures are not rebuilt or modified. These are `build/guests/*`
    and `Qiling/examples/rootfs/*`.
  - Only the one-time `cmake --fresh` removes anything under `build/`, and it
    removes only `build/CMakeCache.txt` and `build/CMakeFiles/`.
- **Python 3.15 incompatibilities:** fix them in the package that owns them,
  with a RED test first.
- **Git:**
  - No executables in git.
  - Commits are local; do not push.
  - Update the parent gitlinks after the submodule commits.
  - Do not create Git worktrees. Work in the current checkout.
- **Running tests:**
  - Run Qiling tests only through `.vscode/run-qiling-tests.ps1` with
    `-Live -AllowUnisolated -FastWorkers logical`.
  - Run from a PowerShell 7 session whose working directory is
    `C:\Projekty\Arm64Emu`. First run
    `$env:PATH = 'C:\Users\Blackhex\AppData\Local\Programs\PowerShell\7;' + $env:PATH`,
    so that a non-packaged `pwsh` comes first.
  - Pass node lists with the call operator, `& .\.vscode\run-qiling-tests.ps1 ... -Node $nodes`.
    Do not use `pwsh -File`, which cannot bind arrays.
- **Smoke manifest:**
  - Every new `fast` node gets an entry in `Qiling/tests/manifests/local-smoke.json`.
  - Write that file only as `json.dumps(data, indent=4) + "\n"`, encoded as
    UTF-8 bytes with LF line endings.
  - Do not edit `Qiling/tests/manifests/measurements.json`.
- **Stop conditions.** Stop and report NEEDS_CONTEXT when any of these happens:
  - A third-party dependency cannot work on Python 3.15.
  - vswhere no longer reports a complete Visual Studio 2026 instance with the
    required components.
  - A gate failure in this sub-project's domains comes from 14.44-built fixtures
    rather than from the environment.

---

## Prerequisites

- Python 3.15 is installed with the `py` launcher.
  - `C:\Projekty\Arm64Emu\.venv` exists, created by Python 3.15.2.
  - It contains only `pip` and `PyYAML`.
- Visual Studio Build Tools 2026 is installed and complete.
  - `vswhere -products * -version [18.0,)` returns
    `C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools`.
  - It has these six components:
    - `Microsoft.VisualStudio.Workload.VCTools`
    - `Microsoft.VisualStudio.Component.VC.Tools.x86.x64`
    - `Microsoft.VisualStudio.Component.VC.Tools.ARM64`
    - `Microsoft.VisualStudio.Component.VC.Tools.ARM64EC`
    - `Microsoft.VisualStudio.Component.VC.CMake.Project`
    - `Microsoft.VisualStudio.Component.Windows11SDK.26100`
- `build/Release/unicorn.dll` and `build/Debug/unicorn.dll` exist. Visual
  Studio 2022 built them; Task 4 rebuilds them.
- The starting state is:
  - The parent repository is at `8ae0c09` or later.
  - `git status --short` in the parent shows exactly ` M .vscode/setup.ps1`,
    ` M Qiling` and ` M README.md`.
  - Qiling is at `ffdc7cf0`, and `git -C Qiling status --short` shows exactly
    ` M poetry.lock` and ` M pyproject.toml`.

  These uncommitted changes are carried over from the paused plan
  `2026-11-19-arm64ec-runtime-sample-sets`:
  - the `windows-curses` marker and the lock file regenerated for it;
  - `py -3.15` in `setup.ps1`;
  - the README Python 3.15 line.

  Task 1 reviews them and commits them.
- A stale, untracked `Qiling/.venv` points at the removed Python 3.13. Leave it
  alone. Poetry would pick it up, so Task 1 sets `VIRTUAL_ENV` for the Poetry
  command.
- Line numbers in this plan refer to parent `8ae0c09` and Qiling `ffdc7cf0`.
  Find each insertion point by its quoted anchor text.

## Reading Test Results

- The controller prints `Combined <Backend>/<tier> outcome: passed` or `failed`,
  followed by the evidence directory. It exits 0 or 1. Confirm the outcome in
  `<evidence>\combined.json`.
- **Where pytest output is:**
  - Most output is in `<evidence>\windows.stdout.log`.
  - Output of fast nodes is in
    `<evidence>\windows\attempts\<id>\process-logs\*.stdout.log`.
- A RED step expects `failed`, with the named failure in those logs. A GREEN
  step expects `passed`.
- Plain PowerShell steps print an explicit `... exit <code>` line. Expect
  `exit 0` unless the step says otherwise.

## File Structure

| File | Responsibility | Change |
| --- | --- | --- |
| `Qiling/pyproject.toml` | Qiling dependencies | Install `python-fx` only below Python 3.15. The `windows-curses` marker is carried over. |
| `Qiling/poetry.lock` | Lock file | Regenerate it with Poetry 2.5.1. |
| `Qiling/qltui.py` | Interactive TUI | Import `PyfxApp` lazily. Add `INTERACTIVE_REPORT_UNAVAILABLE`. |
| `Qiling/tests/test_qltool.py` | qltool and qltui tests | One test for running without python-fx. |
| `Qiling/tests/test_pytest_workspace.py` | Workspace tooling tests | vswhere helpers. Tests for builder discovery, `run-cmake.ps1`, the CTest runner and the shared query contract. |
| `Qiling/tests/manifests/local-smoke.json` | Exact Smoke contract | Three fast entries. |
| `.vscode/build-windows-arm64.ps1` | Guest builder | vswhere discovery inside `Get-ValidatedToolsetDirectory`. |
| `.vscode/run-cmake.ps1` (new) | CMake wrapper | Find CMake with vswhere, forward the arguments, return CMake's exit code. |
| `.vscode/tasks.json` | VS Code tasks | Five CMake tasks call the wrapper. Configure uses `Visual Studio 18 2026`. |
| `.vscode/run-unicorn-ctest.ps1` | Native CTest runner | Find CTest with vswhere. |
| `.vscode/setup.ps1` | Python environment | `py -3.15` (carried over). Installs `[test,RE]`, and psutil into the base interpreter (Task 7). |
| `README.md` | Workspace guide | Python 3.15 and Visual Studio 2026 prerequisites. The setup dependencies (Task 7). |
| `Qiling/tests/support/windows_pe.py` | Shared PE test support | `QLWinSingleTest(test, /, *args, **kwargs)` on stdlib `multiprocessing` (Task 8). |
| `Qiling/tests/test_pe.py` | Windows PE tests | Module-level guest workloads (Task 8). |
| `Qiling/tests/test_pytest_lane.py` | Lane tests | The spawn-launcher test uses stdlib `multiprocessing` (Task 8). |
| `docs/test-writing-practices.md` | Test guidance | The `QLWinSingleTest` workload contract (Tasks 8 and 9). |
| `Qiling/tests/test_pytest_support.py` | Support contracts | The workload guard test (Task 9). |
| Later-domain tests and support modules | ARM64, C++ and ARM64EC tests | `QLWinSingleTest` callers and fakes converted (Task 9). |

---

### Task 1: Python 3.15 dependencies and environment

**Files:**
- Modify: `Qiling/pyproject.toml:71`
- Modify: `Qiling/poetry.lock`, regenerated and never edited by hand.
- Modify: `.vscode/setup.ps1:26-27`, carried over; verify only.
- Modify: `README.md:15-17`

**Interfaces:**
- Consumes: nothing.
- Produces: a working `.venv` on Python 3.15, with editable Qiling and its
  `test` extra. Every later task runs tests in it.

- [x] **Step 1: Limit python-fx to Python below 3.15**

In `Qiling/pyproject.toml`, replace the line

```toml
python-fx = "*"
```

with

```toml
python-fx = { version = "*", markers = "python_version < '3.15'" }
```

Keep the carried-over `windows-curses` line exactly as it is:

```toml
windows-curses = { version = "^2.1.0", markers = "platform_system == 'Windows' and python_version < '3.15'" }
```

- [x] **Step 2: Regenerate the lock file with Poetry 2.5.1**

```powershell
$poetryVenv = Join-Path $env:TEMP 'poetry-251-venv'
if (Test-Path -LiteralPath $poetryVenv) { Remove-Item -LiteralPath $poetryVenv -Recurse -Force }
py -3.15 -m venv $poetryVenv
& "$poetryVenv\Scripts\python.exe" -m pip install --disable-pip-version-check poetry==2.5.1
$savedVirtualEnv = $env:VIRTUAL_ENV
Push-Location Qiling
try {
    $env:VIRTUAL_ENV = $poetryVenv
    & "$poetryVenv\Scripts\poetry.exe" lock
    "poetry exit $LASTEXITCODE"
} finally {
    Pop-Location
    $env:VIRTUAL_ENV = $savedVirtualEnv
}
Remove-Item -LiteralPath $poetryVenv -Recurse -Force
"changed name or version lines:"
git -C Qiling diff -U0 -- poetry.lock | Select-String -Pattern '^[+-](name|version) = '
git -C Qiling diff --stat -- poetry.lock
```

Expected:
- `poetry exit 0`.
- No line is printed under `changed name or version lines:`. The lock diff
  changes only `markers` lines and the `content-hash`.
- The changed `markers` lines belong to `windows-curses`, `python-fx`, and the
  packages that only python-fx requires.

Poetry 2 keeps the locked versions, so do not pass `--regenerate`. If Poetry
2.5.1 cannot run, stop and report NEEDS_CONTEXT.

- [x] **Step 3: Name both skipped packages in the README**

In `README.md`, replace the carried-over bullet

```markdown
- Git, PowerShell 7 (`pwsh`), and x64 Python 3.15 with the `py` launcher. On
  Python 3.15 `windows-curses` is not installed, because no 3.15 build exists;
  Windows PE emulation does not use it.
```

with

```markdown
- Git, PowerShell 7 (`pwsh`), and x64 Python 3.15 with the `py` launcher. On
  Python 3.15, `windows-curses` is not installed because it has no 3.15 build,
  and `python-fx` is not installed because its pinned Pillow 10 dependency has
  no 3.15 build. Windows PE emulation uses neither. Only the interactive report
  viewer of `qltool qltui` is unavailable.
```

Confirm that `.vscode/setup.ps1` contains `& py -3.15 -m venv` and
`'Could not create the Python 3.15 environment.'`, and nowhere names 3.13:

```powershell
Select-String -Path .vscode\setup.ps1 -Pattern '3\.1[35]' | ForEach-Object { $_.Line.Trim() }
```

Expected: two lines, both naming 3.15.

- [x] **Step 4: Install and verify the environment on both backends**

```powershell
pwsh -NoProfile -File .vscode\setup.ps1 -Configuration Release
"setup release exit $LASTEXITCODE"
pwsh -NoProfile -File .vscode\setup.ps1 -Configuration Debug
"setup debug exit $LASTEXITCODE"
.\.venv\Scripts\python.exe -c "import importlib.util as u; print({n: u.find_spec(n) is not None for n in ('pyfx', '_curses', 'PIL')})"
```

Expected:
- Both runs print
  `Local Qiling, Unicorn source bindings, ARM64 backend, and test dependencies verified.`,
  followed by `setup release exit 0` and `setup debug exit 0`.
- The last line is `{'pyfx': False, '_curses': False, 'PIL': False}`.
  `_curses` is the module that windows-curses provides; the standard-library
  `curses` package always exists.

PyYAML builds from its sdist as pure Python, with no developer shell. If pip
fails on any other package, follow superpowers:systematic-debugging. A package
that cannot work on Python 3.15 is a stop condition.

- [x] **Step 5: Prove that the test harness runs on Python 3.15**

```powershell
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier smoke -Node @('tests/test_cpu_models.py::test_x86_cpu_models') -Live -AllowUnisolated -FastWorkers logical
```

Expected: `Combined Release/smoke outcome: passed`.

If the harness itself fails on Python 3.15, follow
superpowers:systematic-debugging. The failing run is the RED evidence. Fix the
cause in the package that owns it, rerun this step, and commit each fix
separately in that package with a `fix:` message that names Python 3.15.

- [x] **Step 6: Commit**

```powershell
git -C Qiling add pyproject.toml poetry.lock
git -C Qiling commit -m "build: skip python-fx and windows-curses on Python 3.15"
git add .vscode/setup.ps1 README.md
git commit -m "build: set up the workspace on Python 3.15"
git -C Qiling status --short
git status --short
```

Expected:
- The Qiling status is clean.
- The parent status shows only ` M Qiling`.

---

### Task 2: Lazy python-fx viewer in qltui

**Files:**
- Modify: `Qiling/qltui.py:8`, the module-level import.
- Modify: `Qiling/qltui.py:37-41`, the color constants.
- Modify: `Qiling/qltui.py:474-475`, the report branch.
- Test: `Qiling/tests/test_qltool.py`
- Modify: `Qiling/tests/manifests/local-smoke.json`

**Interfaces:**
- Consumes: the Python 3.15 environment from Task 1, without python-fx.
- Produces: `qltui.INTERACTIVE_REPORT_UNAVAILABLE` (`str`). `import qltui`
  succeeds without python-fx.

- [x] **Step 1: Write the failing test**

In `Qiling/tests/test_qltool.py`, add this import after `from pathlib import Path`:

```python
from types import SimpleNamespace
```

Insert this test directly after the function `test_qltui_code_choices_are_windows_only`.
Its last line is `    assert options["thumb"] is False`.

```python
@pytest.mark.fast
@pytest.mark.host_windows
@pytest.mark.domain_core
def test_qltui_runs_without_python_fx_and_explains_the_missing_viewer(monkeypatch, capsys):
    # None in sys.modules makes every import of pyfx raise ImportError, as on Python 3.15.
    monkeypatch.setitem(sys.modules, "pyfx", None)
    # Re-import qltui under that condition; monkeypatch restores the original entry afterwards.
    monkeypatch.setitem(sys.modules, "qltui", None)
    del sys.modules["qltui"]
    import qltui

    answers = iter(("interactive report", "report", "quit"))
    monkeypatch.setattr(qltui, "ask_report", lambda: next(answers))
    ql = SimpleNamespace(
        os=SimpleNamespace(type=QL_OS.WINDOWS),
        arch=SimpleNamespace(type=QL_ARCH.ARM64),
        targetname="hello.exe",
    )

    qltui.show_report(ql, {"summary": "ok"}, {})

    output = capsys.readouterr().out
    assert ("The interactive report needs python-fx, which is not installed. "
            "python-fx is unavailable on Python 3.15 and later.") in output
    assert "{'summary': 'ok'}" in output
```

- [x] **Step 2: Add the Smoke entry**

Run this with the workspace Python, from `C:\Projekty\Arm64Emu`:

```powershell
@'
import json
from pathlib import Path

path = Path("Qiling/tests/manifests/local-smoke.json")
manifest = json.loads(path.read_text(encoding="utf-8"))
nodes = manifest["nodes"]
anchor = "tests/test_qltool.py::test_qltui_code_choices_are_windows_only"
index = next(i for i, node in enumerate(nodes) if node["node_id"] == anchor)
nodes.insert(index + 1, {
    "node_id": "tests/test_qltool.py::test_qltui_runs_without_python_fx_and_explains_the_missing_viewer",
    "host": "windows",
    "cost": "fast",
    "domain": "domain_core",
    "family": None,
    "fixtures": [],
    "rationale": "Exact fast-cost contract with test-local inputs; no guest fixture acquisition during collection.",
    "measured_seconds": {},
    "admission": "included-by-fast-cost-contract",
})
path.write_bytes((json.dumps(manifest, indent=4) + "\n").encode("utf-8"))
'@ | .\.venv\Scripts\python.exe -
"manifest exit $LASTEXITCODE"
```

Expected: `manifest exit 0`. `git -C Qiling diff --stat -- tests/manifests/local-smoke.json`
shows 11 insertions and no deletions.

- [x] **Step 3: Run the test to verify it fails**

```powershell
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Node @('tests/test_qltool.py::test_qltui_runs_without_python_fx_and_explains_the_missing_viewer') -Live -AllowUnisolated -FastWorkers logical
```

Expected: `outcome: failed`. The log shows
`ModuleNotFoundError: import of pyfx halted; None in sys.modules`, raised by
the module-level `from pyfx import PyfxApp` in `qltui.py`.
`ModuleNotFoundError` is a subclass of `ImportError`.

- [x] **Step 4: Import the viewer lazily**

In `Qiling/qltui.py`, delete line 8:

```python
from pyfx import PyfxApp
```

After the line `TITLE_COLOR = "blue"`, add a blank line and this constant:

```python
INTERACTIVE_REPORT_UNAVAILABLE = (
    "The interactive report needs python-fx, which is not installed. "
    "python-fx is unavailable on Python 3.15 and later."
)
```

In `show_report`, replace

```python
        elif command == 'interactive report':
            PyfxApp(data=report).run()
```

with

```python
        elif command == 'interactive report':
            try:
                from pyfx import PyfxApp
            except ImportError:
                log(INTERACTIVE_REPORT_UNAVAILABLE, ERROR_COLOR)
            else:
                PyfxApp(data=report).run()
```

- [x] **Step 5: Run the new test and every existing qltui import to verify they pass**

```powershell
$nodes = @(
    'tests/test_qltool.py::test_qltui_runs_without_python_fx_and_explains_the_missing_viewer',
    'tests/test_qltool.py::test_qltui_code_choices_are_windows_only',
    'tests/test_qltool.py::TestInstalledQltool::test_qltui_import',
    'tests/test_pytest_lane.py::test_python_supervision_preserves_requested_venv_identity[ordinary]',
    'tests/test_pytest_lane.py::test_python_supervision_preserves_requested_venv_identity[isolated]',
    'tests/test_pytest_lane.py::test_windows_job_intercepted_spawn_child_keeps_the_callers_venv_launcher',
    'tests/test_pytest_markers.py::test_tracked_smoke_manifest_exactly_matches_native_fast_and_smoke_collection'
)
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Node $nodes -Live -AllowUnisolated -FastWorkers logical
```

Expected: `Combined Release/deep outcome: passed`. Before this task, the existing
`qltui` imports failed on Python 3.15, because python-fx is not installed.

- [x] **Step 6: Commit**

```powershell
git -C Qiling add qltui.py tests/test_qltool.py tests/manifests/local-smoke.json
git -C Qiling commit -m "fix: load the qltui interactive report viewer lazily"
git -C Qiling status --short
```

Expected: no status output.

---

### Task 3: vswhere toolset discovery in the guest builder

**Files:**
- Modify: `.vscode/build-windows-arm64.ps1:36-66`, inside
  `Get-ValidatedToolsetDirectory`.
- Test: `Qiling/tests/test_pytest_workspace.py`

**Interfaces:**
- Consumes: nothing from earlier tasks.
- Produces these module-level names in `Qiling/tests/test_pytest_workspace.py`,
  which Tasks 4 and 5 reuse:
  - `_VSWHERE_QUERY: str = "-products '*' -version '[18.0,)'"`
  - `_VSWHERE_SELECTION: tuple[str, ...] = ("-products", "*", "-version", "[18.0,)")`
  - `_TOOLSET_COMPONENTS: tuple[str, str, str]`
  - `_CMAKE_COMPONENT: str = "Microsoft.VisualStudio.Component.VC.CMake.Project"`
  - `_powershell_literal(value: object) -> str`
  - `_vswhere() -> Path`
  - `_visual_studio_2026_installations() -> list[Path]`
  - `_environment_without_visual_studio(tmp_path: Path) -> dict[str, str]`
  - `_discover_builder_toolset(tmp_path: Path, environment: dict[str, str] | None = None) -> dict[str, object]`
- `Get-ValidatedToolsetDirectory` keeps its parameters and return object
  (`Version`, `Directory`, `VisualStudioDirectory`).

- [x] **Step 1: Write the failing tests**

In `Qiling/tests/test_pytest_workspace.py`, find the end of
`test_native_ctest_reports_limit_after_test_finishes`. Its last line is
`    assert receipt["sample"]["limit_exceeded"] == "per-process-resident-limit"`.
After it, and before the decorators of
`test_controller_renews_linux_lease_with_an_open_reader`, insert:

```python
_VSWHERE_QUERY = "-products '*' -version '[18.0,)'"
_VSWHERE_SELECTION = ("-products", "*", "-version", "[18.0,)")
_TOOLSET_COMPONENTS = (
    "Microsoft.VisualStudio.Component.VC.Tools.x86.x64",
    "Microsoft.VisualStudio.Component.VC.Tools.ARM64",
    "Microsoft.VisualStudio.Component.VC.Tools.ARM64EC",
)
_CMAKE_COMPONENT = "Microsoft.VisualStudio.Component.VC.CMake.Project"


def _powershell_literal(value: object) -> str:
    return str(value).replace("'", "''")


def _vswhere() -> Path:
    return Path(os.environ["ProgramFiles(x86)"]) / "Microsoft Visual Studio" / "Installer" / "vswhere.exe"


def _visual_studio_2026_installations() -> list[Path]:
    completed = subprocess.run(
        [str(_vswhere()), *_VSWHERE_SELECTION, "-property", "installationPath"],
        capture_output=True, text=True, timeout=60, check=True,
    )
    return [Path(line.strip()) for line in completed.stdout.splitlines() if line.strip()]


def _environment_without_visual_studio(tmp_path: Path) -> dict[str, str]:
    # Windows environment names are case-insensitive, so drop every spelling before redirecting it.
    empty = tmp_path / "program-files-x86"
    empty.mkdir()
    environment = {key: value for key, value in os.environ.items() if key.upper() != "PROGRAMFILES(X86)"}
    environment["ProgramFiles(x86)"] = str(empty)
    return environment


def _discover_builder_toolset(tmp_path: Path, environment: dict[str, str] | None = None) -> dict[str, object]:
    builder = _workspace_root() / ".vscode" / "build-windows-arm64.ps1"
    result_path = tmp_path / "toolset.json"
    command = f"""
$ErrorActionPreference = 'Stop'
$tokens = $null; $errors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile('{_powershell_literal(builder)}', [ref]$tokens, [ref]$errors)
if ($errors.Count) {{ throw $errors[0] }}
foreach ($name in @('Test-VersionDirectory', 'Get-ValidatedToolsetDirectory')) {{
    $function = $ast.FindAll({{ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }}, $true) |
        Where-Object Name -eq $name
    if (-not $function) {{ throw "Missing builder helper $name" }}
    Invoke-Expression $function.Extent.Text
}}
try {{
    $toolset = Get-ValidatedToolsetDirectory
    $result = [ordered]@{{ version = $toolset.Version.ToString(); directory = $toolset.Directory
        installation = $toolset.VisualStudioDirectory; error = $null }}
}} catch {{
    $result = [ordered]@{{ version = $null; directory = $null; installation = $null; error = $_.Exception.Message }}
}}
$result | ConvertTo-Json | Set-Content -LiteralPath '{_powershell_literal(result_path)}' -Encoding utf8
"""
    completed = subprocess.run(
        ["pwsh", "-NoProfile", "-Command", command],
        capture_output=True, text=True, timeout=120, env=environment, check=False,
    )
    assert completed.returncode == 0, completed.stderr or completed.stdout
    return json.loads(result_path.read_text(encoding="utf-8-sig"))


@pytest.mark.host_tool
def test_builder_discovers_toolsets_only_in_visual_studio_2026_installations(tmp_path: Path):
    installations = _visual_studio_2026_installations()
    assert installations, "vswhere reports no Visual Studio 2026 installation"

    toolset = _discover_builder_toolset(tmp_path)

    assert toolset["error"] is None, toolset["error"]
    installation = Path(toolset["installation"])
    assert installation in installations
    assert Path(toolset["directory"]) == installation / "VC" / "Tools" / "MSVC" / toolset["version"]


@pytest.mark.host_tool
def test_builder_discovery_names_vswhere_and_the_toolset_components_without_vswhere(tmp_path: Path):
    toolset = _discover_builder_toolset(tmp_path, _environment_without_visual_studio(tmp_path))

    assert toolset["installation"] is None
    assert "vswhere.exe was not found" in toolset["error"]
    for component in _TOOLSET_COMPONENTS:
        assert component in toolset["error"]
```

Both tests are `host_tool`, because they start `pwsh`. They are not in Smoke and
need no manifest entry.

- [x] **Step 2: Run the tests to verify they fail**

```powershell
$nodes = @(
    'tests/test_pytest_workspace.py::test_builder_discovers_toolsets_only_in_visual_studio_2026_installations',
    'tests/test_pytest_workspace.py::test_builder_discovery_names_vswhere_and_the_toolset_components_without_vswhere'
)
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Node $nodes -Live -AllowUnisolated -FastWorkers logical
```

Expected: `outcome: failed`, with both tests failing. Current discovery scans
only `%ProgramFiles%\Microsoft Visual Studio`, so:
- The first test reports `No Visual Studio installation with VC/Tools/MSVC was found.`
- The second test's message does not contain `vswhere.exe was not found`.

- [x] **Step 3: Discover installations with vswhere**

In `.vscode/build-windows-arm64.ps1`, inside `Get-ValidatedToolsetDirectory`,
replace this block:

```powershell
    if ($RequestedRoot) {
        if (-not (Test-Path -LiteralPath $RequestedRoot -PathType Container)) {
            throw "Visual Studio root not found: $RequestedRoot"
        }
        $visualStudioDirectories = @((Resolve-Path -LiteralPath $RequestedRoot).Path)
    } else {
        $baseRoot = Join-Path ${env:ProgramFiles} 'Microsoft Visual Studio'
        if (-not (Test-Path -LiteralPath $baseRoot -PathType Container)) {
            throw "Visual Studio installation root not found: $baseRoot"
        }

        $visualStudioDirectories = Get-ChildItem -LiteralPath $baseRoot -Directory -ErrorAction Stop |
            ForEach-Object {
                Get-ChildItem -LiteralPath $_.FullName -Directory -ErrorAction SilentlyContinue
            } |
            Where-Object {
                Test-Path -LiteralPath (Join-Path $_.FullName 'VC/Tools/MSVC') -PathType Container
            } |
            Select-Object -ExpandProperty FullName
    }

    if (-not $visualStudioDirectories) {
        throw 'No Visual Studio installation with VC/Tools/MSVC was found.'
    }
```

with:

```powershell
    $requiredComponents = 'Microsoft.VisualStudio.Component.VC.Tools.x86.x64, ' +
        'Microsoft.VisualStudio.Component.VC.Tools.ARM64 and Microsoft.VisualStudio.Component.VC.Tools.ARM64EC'
    if ($RequestedRoot) {
        if (-not (Test-Path -LiteralPath $RequestedRoot -PathType Container)) {
            throw "Visual Studio root not found: $RequestedRoot"
        }
        $visualStudioDirectories = @((Resolve-Path -LiteralPath $RequestedRoot).Path)
    } else {
        # Visual Studio 2026 or newer only. vswhere lists complete, non-prerelease instances, so it never
        # selects an earlier Visual Studio installation. The query stays inside this function because the
        # exception builders load it by name, and tests copy this script alone.
        $vswhere = if (${env:ProgramFiles(x86)}) {
            Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
        } else {
            '%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe'
        }
        if (-not (Test-Path -LiteralPath $vswhere -PathType Leaf)) {
            throw "vswhere.exe was not found at $vswhere. Install Visual Studio Build Tools 2026 with $requiredComponents."
        }
        $installations = @(& $vswhere -products '*' -version '[18.0,)' -property installationPath)
        if ($LASTEXITCODE -ne 0) {
            throw "vswhere.exe failed with exit code $LASTEXITCODE."
        }
        $visualStudioDirectories = @($installations | Where-Object {
            $_ -and (Test-Path -LiteralPath (Join-Path $_ 'VC/Tools/MSVC') -PathType Container)
        })
    }

    if (-not $visualStudioDirectories) {
        throw "No Visual Studio 2026 installation with VC/Tools/MSVC was found. Install Visual Studio Build Tools 2026 with $requiredComponents."
    }
```

Leave the rest of the function unchanged.

- [x] **Step 4: Run the tests to verify they pass**

Rerun the Step 2 command.

Expected: `Combined Release/deep outcome: passed`.

- [x] **Step 5: Check that an exception builder inherits the discovery**

```powershell
pwsh -NoProfile -File .vscode\build-windows-arm64ec-exception-probe.ps1 -RunId sp1-discovery-check
"probe exit $LASTEXITCODE"
Test-Path build\windows-arm64ec-exception-characterization\sp1-discovery-check
```

Expected:
- The error is `Unsupported Visual Studio toolset version: 14.52.37025`, then
  `probe exit 1`, then `False`.
- Discovery now reaches sub-project 3's 14.44 pin instead of failing.
- The probe creates nothing before that check.

Do not change the exception builders.

- [x] **Step 6: Commit**

```powershell
git add .vscode/build-windows-arm64.ps1
git commit -m "build: locate Visual Studio 2026 toolsets with vswhere"
git -C Qiling add tests/test_pytest_workspace.py
git -C Qiling commit -m "test: cover vswhere toolset discovery"
git -C Qiling status --short
```

Expected: no Qiling status output.

---

### Task 4: vswhere CMake wrapper, tasks and Unicorn migration

**Files:**
- Create: `.vscode/run-cmake.ps1`
- Modify: `.vscode/tasks.json:16-82`, three tasks.
- Modify: `.vscode/tasks.json:775-812`, two tasks.
- Modify: `README.md:24-26`
- Test: `Qiling/tests/test_pytest_workspace.py`
- Modify: `Qiling/tests/manifests/local-smoke.json`

**Interfaces:**
- Consumes these names from Task 3:
  - `_VSWHERE_SELECTION`
  - `_CMAKE_COMPONENT`
  - `_vswhere()`
  - `_environment_without_visual_studio()`
- Produces:
  - `.vscode/run-cmake.ps1 <cmake arguments...>`. It runs CMake with those
    arguments unchanged and exits with CMake's exit code. When vswhere or CMake
    is missing, it writes one line to stderr and exits 1.
  - `_visual_studio_2026_tool(relative: str) -> Path` in
    `test_pytest_workspace.py`, which Task 5 does not need but may reuse.
  - Release and Debug Unicorn rebuilt with MSVC 14.52.

- [x] **Step 1: Write the failing tests**

In `Qiling/tests/test_pytest_workspace.py`, insert directly after
`test_builder_discovery_names_vswhere_and_the_toolset_components_without_vswhere`:

```python
def _visual_studio_2026_tool(relative: str) -> Path:
    completed = subprocess.run(
        [str(_vswhere()), "-latest", *_VSWHERE_SELECTION, "-requires", _CMAKE_COMPONENT, "-find", relative],
        capture_output=True, text=True, timeout=60, check=True,
    )
    found = [Path(line.strip()) for line in completed.stdout.splitlines() if line.strip()]
    assert found, f"vswhere found no {relative}"
    return found[0]


@pytest.mark.fast
def test_unicorn_cmake_tasks_run_the_vswhere_wrapper_with_the_visual_studio_2026_generator():
    tasks = _workspace_tasks()
    for label in ("Configure/Unicorn/Host/x64", "Build/Unicorn/Host/Release", "Build/Unicorn/Host/Debug",
                  "Clean/Release", "Clean/Debug"):
        assert tasks[label]["command"] == "pwsh", label
        assert tasks[label]["args"][:3] == ["-NoProfile", "-File", "${workspaceFolder}/.vscode/run-cmake.ps1"], label
    configure = tasks["Configure/Unicorn/Host/x64"]["args"]
    assert configure[configure.index("-G") + 1] == "Visual Studio 18 2026"
    assert configure[configure.index("-A") + 1] == "x64"


@pytest.mark.host_tool
@pytest.mark.expected_child_exit_codes(1)
def test_run_cmake_forwards_arguments_and_exit_codes_to_the_visual_studio_2026_cmake(tmp_path: Path):
    wrapper = _workspace_root() / ".vscode" / "run-cmake.ps1"
    cmake = _visual_studio_2026_tool(r"Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe")
    missing = tmp_path / "missing-build-tree"
    for arguments in (["-E", "echo", "a b", "--", "/verbosity:minimal", "/nologo"], ["--build", str(missing)]):
        wrapped = subprocess.run(
            ["pwsh", "-NoProfile", "-File", str(wrapper), *arguments],
            capture_output=True, text=True, timeout=60, check=False,
        )
        direct = subprocess.run([str(cmake), *arguments], capture_output=True, text=True, timeout=60, check=False)
        assert (wrapped.returncode, wrapped.stdout, wrapped.stderr) == (
            direct.returncode, direct.stdout, direct.stderr), arguments
    assert direct.returncode == 1


@pytest.mark.host_tool
@pytest.mark.expected_child_exit_codes(1)
def test_run_cmake_names_vswhere_and_the_cmake_component_without_vswhere(tmp_path: Path):
    completed = subprocess.run(
        ["pwsh", "-NoProfile", "-File", str(_workspace_root() / ".vscode" / "run-cmake.ps1"), "--version"],
        capture_output=True, text=True, timeout=60, env=_environment_without_visual_studio(tmp_path), check=False,
    )

    assert completed.returncode == 1
    assert "vswhere.exe was not found" in completed.stderr
    assert _CMAKE_COMPONENT in completed.stderr
    assert completed.stdout == ""
```

- [x] **Step 2: Add the Smoke entry**

```powershell
@'
import json
from pathlib import Path

path = Path("Qiling/tests/manifests/local-smoke.json")
manifest = json.loads(path.read_text(encoding="utf-8"))
nodes = manifest["nodes"]
anchor = "tests/test_pytest_workspace.py::test_windows_setup_installs_and_verifies_the_qiling_test_extra"
index = next(i for i, node in enumerate(nodes) if node["node_id"] == anchor)
nodes.insert(index + 1, {
    "node_id": "tests/test_pytest_workspace.py::test_unicorn_cmake_tasks_run_the_vswhere_wrapper_with_the_visual_studio_2026_generator",
    "host": "windows",
    "cost": "fast",
    "domain": "domain_core",
    "family": None,
    "fixtures": [],
    "rationale": "Exact fast-cost contract with test-local inputs; no guest fixture acquisition during collection.",
    "measured_seconds": {},
    "admission": "included-by-fast-cost-contract",
})
path.write_bytes((json.dumps(manifest, indent=4) + "\n").encode("utf-8"))
'@ | .\.venv\Scripts\python.exe -
"manifest exit $LASTEXITCODE"
```

Expected: `manifest exit 0`.

- [x] **Step 3: Run the tests to verify they fail**

```powershell
$nodes = @(
    'tests/test_pytest_workspace.py::test_unicorn_cmake_tasks_run_the_vswhere_wrapper_with_the_visual_studio_2026_generator',
    'tests/test_pytest_workspace.py::test_run_cmake_forwards_arguments_and_exit_codes_to_the_visual_studio_2026_cmake',
    'tests/test_pytest_workspace.py::test_run_cmake_names_vswhere_and_the_cmake_component_without_vswhere'
)
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Node $nodes -Live -AllowUnisolated -FastWorkers logical
```

Expected: `outcome: failed`.
- The task test fails because the CMake tasks still name the Visual Studio 2022
  `cmake.exe`.
- Both wrapper tests fail because `.vscode/run-cmake.ps1` does not exist.

- [x] **Step 4: Create the wrapper**

Create `.vscode/run-cmake.ps1` with exactly this content:

```powershell
# Runs the CMake bundled with Visual Studio 2026 or newer, located with vswhere, with this script's
# arguments unchanged, and exits with CMake's exit code. There is deliberately no param block: one
# would make PowerShell bind CMake options such as --build, so every argument stays in $args.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$component = 'Microsoft.VisualStudio.Component.VC.CMake.Project'
$vswhere = if (${env:ProgramFiles(x86)}) {
    Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
} else {
    '%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe'
}
if (-not (Test-Path -LiteralPath $vswhere -PathType Leaf)) {
    [Console]::Error.WriteLine("vswhere.exe was not found at $vswhere. Install Visual Studio Build Tools 2026 with $component.")
    exit 1
}
$found = @(& $vswhere -latest -products '*' -version '[18.0,)' -requires $component `
    -find 'Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe' | Where-Object { $_ })
if ($LASTEXITCODE -ne 0 -or $found.Count -eq 0) {
    [Console]::Error.WriteLine("No Visual Studio 2026 installation provides cmake.exe. Install Visual Studio Build Tools 2026 with $component.")
    exit 1
}
& $found[0] @args
exit $LASTEXITCODE
```

- [x] **Step 5: Route the five CMake tasks through the wrapper**

In `.vscode/tasks.json`, edit the five tasks below. Keep each task's `label`,
`detail`, `isBackground`, `dependsOn`, `group` and `problemMatcher` unchanged.

For each task:
- Replace its `command` value, which is
  `"${env:ProgramFiles}/Microsoft Visual Studio/2022/Community/Common7/IDE/CommonExtensions/Microsoft/CMake/CMake/bin/cmake.exe"`,
  with `"pwsh"`.
- Prefix its `args` array with `"-NoProfile"`, `"-File"` and
  `"${workspaceFolder}/.vscode/run-cmake.ps1"`.

The resulting `args` arrays are:

- `Configure/Unicorn/Host/x64`:

  ```json
      "args": [
        "-NoProfile",
        "-File",
        "${workspaceFolder}/.vscode/run-cmake.ps1",
        "-S",
        "${workspaceFolder}/Unicorn",
        "-B",
        "${workspaceFolder}/build",
        "-G",
        "Visual Studio 18 2026",
        "-A",
        "x64",
        "-DUNICORN_BUILD_TESTS=ON",
        "-DBUILD_SHARED_LIBS=ON"
      ],
  ```

- `Build/Unicorn/Host/Release`, `Build/Unicorn/Host/Debug`: `"-NoProfile"`,
  `"-File"`, `"${workspaceFolder}/.vscode/run-cmake.ps1"`, `"--build"`,
  `"${workspaceFolder}/build"`, `"--config"`, `"Release"` or `"Debug"`,
  `"--parallel"`, `"8"`, `"--"`, `"/verbosity:minimal"`, `"/nologo"`.
- `Clean/Release`, `Clean/Debug`: `"-NoProfile"`, `"-File"`,
  `"${workspaceFolder}/.vscode/run-cmake.ps1"`, `"--build"`,
  `"${workspaceFolder}/build"`, `"--config"`, `"Release"` or `"Debug"`,
  `"--target"`, `"clean"`, `"--"`, `"/verbosity:minimal"`, `"/nologo"`.

- [x] **Step 6: Replace the Visual Studio prerequisite in the README**

In `README.md`, replace

```markdown
- Visual Studio 2022 Community with C++ build tools, a Windows SDK, and its
  bundled CMake. Adjust the executable paths in [.vscode/tasks.json](.vscode/tasks.json)
  for other Visual Studio installations.
```

with

```markdown
- Visual Studio Build Tools 2026, or another Visual Studio 2026 edition, with
  these components: `Microsoft.VisualStudio.Workload.VCTools`,
  `Microsoft.VisualStudio.Component.VC.Tools.x86.x64`,
  `Microsoft.VisualStudio.Component.VC.Tools.ARM64`,
  `Microsoft.VisualStudio.Component.VC.Tools.ARM64EC`,
  `Microsoft.VisualStudio.Component.VC.CMake.Project` and
  `Microsoft.VisualStudio.Component.Windows11SDK.26100`. The tasks and build
  scripts find it with `vswhere`; earlier Visual Studio versions are not
  supported.
```

- [x] **Step 7: Run the tests to verify they pass**

Rerun the Step 3 command, with this node added to `$nodes`:
`tests/test_pytest_markers.py::test_tracked_smoke_manifest_exactly_matches_native_fast_and_smoke_collection`.

Expected: `Combined Release/deep outcome: passed`.

- [x] **Step 8: Migrate the build tree to the Visual Studio 2026 generator**

```powershell
pwsh -NoProfile -File .vscode\run-cmake.ps1 --fresh -S Unicorn -B build -G "Visual Studio 18 2026" -A x64 -DUNICORN_BUILD_TESTS=ON -DBUILD_SHARED_LIBS=ON
"configure exit $LASTEXITCODE"
Select-String -Path build\CMakeCache.txt -Pattern '^CMAKE_GENERATOR:INTERNAL|^CMAKE_GENERATOR_INSTANCE:INTERNAL' | ForEach-Object { $_.Line }
pwsh -NoProfile -File .vscode\run-cmake.ps1 --build build --config Release --parallel 8 -- /verbosity:minimal /nologo
"release build exit $LASTEXITCODE"
pwsh -NoProfile -File .vscode\run-cmake.ps1 --build build --config Debug --parallel 8 -- /verbosity:minimal /nologo
"debug build exit $LASTEXITCODE"
foreach ($configuration in 'Release', 'Debug') {
    $bytes = [IO.File]::ReadAllBytes("build\$configuration\unicorn.dll")
    $pe = [BitConverter]::ToInt32($bytes, 0x3c)
    '{0} unicorn.dll linker {1}.{2}' -f $configuration, $bytes[$pe + 26], $bytes[$pe + 27]
}
```

Expected:
- `configure exit 0`.
- `CMAKE_GENERATOR:INTERNAL=Visual Studio 18 2026`, and a generator instance
  under `C:/Program Files (x86)/Microsoft Visual Studio/18/BuildTools`.
- `release build exit 0` and `debug build exit 0`.
- `Release unicorn.dll linker 14.52` and `Debug unicorn.dll linker 14.52`.

`--fresh` removes only `build/CMakeCache.txt` and `build/CMakeFiles/`.

If Unicorn does not compile with MSVC 14.52, follow
superpowers:systematic-debugging, with the failing build as the RED evidence.
Fix the cause in Unicorn with a local commit (`git -C Unicorn commit`) that
says which MSVC 14.52 diagnostic it fixes, rebuild, and report the commit.

- [x] **Step 9: Verify Qiling against the rebuilt backends**

```powershell
pwsh -NoProfile -File .vscode\setup.ps1 -Configuration Release
"setup release exit $LASTEXITCODE"
pwsh -NoProfile -File .vscode\setup.ps1 -Configuration Debug
"setup debug exit $LASTEXITCODE"
```

Expected: both runs print the `... test dependencies verified.` line and exit 0.

- [x] **Step 10: Commit**

```powershell
git add .vscode/run-cmake.ps1 .vscode/tasks.json README.md
git commit -m "build: run the Visual Studio 2026 CMake through vswhere"
git -C Qiling add tests/test_pytest_workspace.py tests/manifests/local-smoke.json
git -C Qiling commit -m "test: cover the vswhere CMake wrapper and tasks"
git -C Qiling status --short
```

Expected: no Qiling status output.

---

### Task 5: vswhere CTest runner, shared-query contract and Unicorn tests

**Files:**
- Modify: `.vscode/run-unicorn-ctest.ps1:169-170`
- Test: `Qiling/tests/test_pytest_workspace.py`
- Modify: `Qiling/tests/manifests/local-smoke.json`

**Interfaces:**
- Consumes:
  - From Task 3: `_VSWHERE_QUERY`, `_CMAKE_COMPONENT`, `_powershell_literal()`
    and `_environment_without_visual_studio()`.
  - From Task 4: `run-cmake.ps1` and the rebuilt backends.
- Produces: the CTest runner finds `ctest.exe` through vswhere. The fast
  contract test pins the shared query and the absence of Visual Studio 2022 in
  the environment files.

- [x] **Step 1: Write the failing tests**

In `Qiling/tests/test_pytest_workspace.py`, insert directly after
`test_run_cmake_names_vswhere_and_the_cmake_component_without_vswhere`:

```python
@pytest.mark.host_tool
@pytest.mark.expected_child_exit_codes(1)
def test_native_ctest_runner_names_vswhere_and_the_cmake_component_without_vswhere(tmp_path: Path):
    workspace = tmp_path / "workspace"
    script = workspace / ".vscode" / "run-unicorn-ctest.ps1"
    script.parent.mkdir(parents=True)
    shutil.copyfile(_workspace_root() / ".vscode" / script.name, script)
    # Catch the error so its message reaches stderr unwrapped by the console width.
    command = (f"try {{ & '{_powershell_literal(script)}' -Backend Release }} "
               "catch { [Console]::Error.WriteLine($_.Exception.Message); exit 1 }")

    completed = subprocess.run(
        ["pwsh", "-NoProfile", "-Command", command],
        capture_output=True, text=True, timeout=60, env=_environment_without_visual_studio(tmp_path), check=False,
    )

    assert completed.returncode == 1
    assert "vswhere.exe was not found" in completed.stderr
    assert _CMAKE_COMPONENT in completed.stderr
    assert not (workspace / "build").exists()


@pytest.mark.fast
def test_visual_studio_consumers_share_one_vswhere_query_and_name_no_older_visual_studio():
    root = _workspace_root()
    builder = (root / ".vscode" / "build-windows-arm64.ps1").read_text(encoding="utf-8-sig")
    start = builder.index("function Get-ValidatedToolsetDirectory {")
    consumers = {
        "Get-ValidatedToolsetDirectory": builder[start:builder.index("\nfunction ", start)],
        "run-cmake.ps1": (root / ".vscode" / "run-cmake.ps1").read_text(encoding="utf-8-sig"),
        "run-unicorn-ctest.ps1": (root / ".vscode" / "run-unicorn-ctest.ps1").read_text(encoding="utf-8-sig"),
    }
    for name, text in consumers.items():
        assert text.count(_VSWHERE_QUERY) == 1, name
        assert "ProgramFiles} 'Microsoft Visual Studio" not in text, name
        assert "$env:ProgramFiles 'Microsoft Visual Studio" not in text, name
    readme = (root / "README.md").read_text(encoding="utf-8")
    environment = {
        **consumers,
        "tasks.json": (root / ".vscode" / "tasks.json").read_text(encoding="utf-8"),
        "setup.ps1": (root / ".vscode" / "setup.ps1").read_text(encoding="utf-8-sig"),
        "README prerequisites": readme[readme.index("## Prerequisites"):readme.index("## Tasks")],
    }
    for name, text in environment.items():
        for retired in ("2022", "14.44", "Community", "Visual Studio 17"):
            assert retired not in text, f"{name} still names {retired}"
```

- [x] **Step 2: Add the Smoke entry**

```powershell
@'
import json
from pathlib import Path

path = Path("Qiling/tests/manifests/local-smoke.json")
manifest = json.loads(path.read_text(encoding="utf-8"))
nodes = manifest["nodes"]
anchor = "tests/test_pytest_workspace.py::test_unicorn_cmake_tasks_run_the_vswhere_wrapper_with_the_visual_studio_2026_generator"
index = next(i for i, node in enumerate(nodes) if node["node_id"] == anchor)
nodes.insert(index + 1, {
    "node_id": "tests/test_pytest_workspace.py::test_visual_studio_consumers_share_one_vswhere_query_and_name_no_older_visual_studio",
    "host": "windows",
    "cost": "fast",
    "domain": "domain_core",
    "family": None,
    "fixtures": [],
    "rationale": "Exact fast-cost contract with test-local inputs; no guest fixture acquisition during collection.",
    "measured_seconds": {},
    "admission": "included-by-fast-cost-contract",
})
path.write_bytes((json.dumps(manifest, indent=4) + "\n").encode("utf-8"))
'@ | .\.venv\Scripts\python.exe -
"manifest exit $LASTEXITCODE"
```

Expected: `manifest exit 0`.

- [x] **Step 3: Run the tests to verify they fail**

```powershell
$nodes = @(
    'tests/test_pytest_workspace.py::test_native_ctest_runner_names_vswhere_and_the_cmake_component_without_vswhere',
    'tests/test_pytest_workspace.py::test_visual_studio_consumers_share_one_vswhere_query_and_name_no_older_visual_studio'
)
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Node $nodes -Live -AllowUnisolated -FastWorkers logical
```

Expected: `outcome: failed`.
- The runner test fails on `Missing measurement manifest`, not on vswhere.
- The contract test fails on `run-unicorn-ctest.ps1`, which lacks the query and
  still names `2022`.

- [x] **Step 4: Find CTest with vswhere**

In `.vscode/run-unicorn-ctest.ps1`, replace

```powershell
$workspace = Split-Path -Parent $PSScriptRoot
$ctest = Join-Path $env:ProgramFiles 'Microsoft Visual Studio\2022\Community\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\ctest.exe'
```

with

```powershell
$workspace = Split-Path -Parent $PSScriptRoot
# CTest comes from Visual Studio 2026 or newer, located with vswhere. Tests copy this script alone.
$ctestComponent = 'Microsoft.VisualStudio.Component.VC.CMake.Project'
$vswhere = if (${env:ProgramFiles(x86)}) {
    Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
} else {
    '%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe'
}
if (-not (Test-Path -LiteralPath $vswhere -PathType Leaf)) {
    throw "vswhere.exe was not found at $vswhere. Install Visual Studio Build Tools 2026 with $ctestComponent."
}
$foundCTest = @(& $vswhere -latest -products '*' -version '[18.0,)' -requires $ctestComponent `
    -find 'Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\ctest.exe' | Where-Object { $_ })
if ($LASTEXITCODE -ne 0 -or $foundCTest.Count -eq 0) {
    throw "No Visual Studio 2026 installation provides ctest.exe. Install Visual Studio Build Tools 2026 with $ctestComponent."
}
$ctest = $foundCTest[0]
```

- [x] **Step 5: Run the new and the existing CTest runner tests to verify they pass**

```powershell
$nodes = @(
    'tests/test_pytest_workspace.py::test_native_ctest_runner_names_vswhere_and_the_cmake_component_without_vswhere',
    'tests/test_pytest_workspace.py::test_visual_studio_consumers_share_one_vswhere_query_and_name_no_older_visual_studio',
    'tests/test_pytest_workspace.py::test_native_ctest_task_runs_and_reports_sampled_results[passing-Release]',
    'tests/test_pytest_workspace.py::test_native_ctest_task_runs_and_reports_sampled_results[failing-Debug]',
    'tests/test_pytest_workspace.py::test_native_ctest_runs_with_injected_host_resources_and_records_them',
    'tests/test_pytest_workspace.py::test_native_ctest_reports_limit_after_test_finishes',
    'tests/test_pytest_markers.py::test_tracked_smoke_manifest_exactly_matches_native_fast_and_smoke_collection'
)
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Node $nodes -Live -AllowUnisolated -FastWorkers logical
```

Expected: `Combined Release/deep outcome: passed`. The existing CTest runner
tests now run the real CTest located by vswhere.

If a parametrized ID differs, list the collected IDs with:

```powershell
.\.venv\Scripts\python.exe -m pytest --collect-only -q Qiling/tests/test_pytest_workspace.py -k native_ctest_task
```

Use the IDs it prints.

- [x] **Step 6: Run the Unicorn native and Python tests on both backends**

```powershell
pwsh -NoProfile -File .vscode\run-unicorn-ctest.ps1 -Backend Release
"native release exit $LASTEXITCODE"
pwsh -NoProfile -File .vscode\run-unicorn-ctest.ps1 -Backend Debug
"native debug exit $LASTEXITCODE"
$saved = @{ PYTHONPATH = $env:PYTHONPATH; LIBUNICORN_PATH = $env:LIBUNICORN_PATH }
Push-Location Unicorn\tests\regress
try {
    $env:PYTHONPATH = 'C:\Projekty\Arm64Emu\Unicorn\bindings\python'
    foreach ($configuration in 'Release', 'Debug') {
        $env:LIBUNICORN_PATH = "C:\Projekty\Arm64Emu\build\$configuration"
        & C:\Projekty\Arm64Emu\.venv\Scripts\python.exe -m unittest -v memmap.MemMap hook_raises_exception
        "python $configuration exit $LASTEXITCODE"
    }
} finally {
    Pop-Location
    $env:PYTHONPATH = $saved.PYTHONPATH
    $env:LIBUNICORN_PATH = $saved.LIBUNICORN_PATH
}
```

These are the commands and environments of the `Test/Unicorn/Native/*` and
`Test/Unicorn/Python/*` tasks.

Expected:
- `native release exit 0` and `native debug exit 0`, each with
  `100% tests passed` and a receipt path.
- `python Release exit 0` and `python Debug exit 0`, each ending with `OK`.

If a Unicorn test fails, follow superpowers:systematic-debugging. A Python 3.15
binding incompatibility is fixed in Unicorn with a local commit, with the
failing test as the RED evidence. An MSVC 14.52 behavior change is fixed the
same way.

- [x] **Step 7: Commit**

```powershell
git add .vscode/run-unicorn-ctest.ps1
git commit -m "build: locate the Visual Studio 2026 CTest through vswhere"
git -C Qiling add tests/test_pytest_workspace.py tests/manifests/local-smoke.json
git -C Qiling commit -m "test: pin one vswhere query and no Visual Studio 2022 in the environment"
git -C Qiling status --short
```

Expected: no Qiling status output.

---

### Task 6: Domain gate and parent integration

> **Superseded after Step 4 (2026-11-20).** Steps 1 to 4 ran; Step 5 did not.
> They found the three problems recorded in the spec's Amendments section, and
> Step 2's `-PlanOnly` loop selected nothing, because only a live run collects
> a manifest. Tasks 7 to 10 replace the rest of this task. Task 10 repeats the
> gate runs and commits the gitlinks.

**Files:**
- Modify: whatever files the Python 3.15 fixes require, in their owning package.
- Modify: the parent `Qiling` gitlink, and the `Unicorn` gitlink if Unicorn
  changed.

**Interfaces:**
- Consumes: every commit from Tasks 1 to 5.
- Produces: a parent commit that records the new submodule heads. Sub-project 2
  starts from it.

- [x] **Step 1: Rebuild both host configurations as the tasks do**

```powershell
foreach ($configuration in 'Release', 'Debug') {
    pwsh -NoProfile -File .vscode\run-cmake.ps1 -S Unicorn -B build -G "Visual Studio 18 2026" -A x64 -DUNICORN_BUILD_TESTS=ON -DBUILD_SHARED_LIBS=ON
    "configure $configuration exit $LASTEXITCODE"
    pwsh -NoProfile -File .vscode\run-cmake.ps1 --build build --config $configuration --parallel 8 -- /verbosity:minimal /nologo
    "build $configuration exit $LASTEXITCODE"
    pwsh -NoProfile -File .vscode\setup.ps1 -Configuration $configuration
    "setup $configuration exit $LASTEXITCODE"
}
```

This is `Build/Host/Release` and `Build/Host/Debug`: Configure, then the Unicorn
build, then `setup.ps1`.

Expected: every line ends with `exit 0`, and both setups print the
`... test dependencies verified.` line.

- [x] **Step 2: Plan each domain and tier**

```powershell
$planRoot = Join-Path $env:TEMP 'sp1-domain-plans'
foreach ($tier in 'smoke', 'deep') {
    foreach ($domain in 'core', 'linux_arm64', 'linux_host', 'windows_pe') {
        $planPath = Join-Path $planRoot "$tier-$domain.json"
        & .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier $tier -Domain $domain -PlanOnly -PlanPath $planPath
        '{0} {1}: plan exit {2}, {3} selected' -f $tier, $domain, $LASTEXITCODE,
            @((Get-Content -LiteralPath $planPath -Raw | ConvertFrom-Json).selected).Count
    }
}
Remove-Item -LiteralPath $planRoot -Recurse -Force
```

`-PlanOnly` cannot be combined with `-Live`, and it needs `-PlanPath`. It writes
the plan JSON and runs no tests.

Expected: eight lines, each with `plan exit 0` and a selected count. Record the
counts in the task report.

Some domains may select nothing, because the Windows-only cutover retired
Linux-host and Linux ARM64 coverage. A live run of an empty selection throws
`No supported nodes selected for <tier> / <domain>`. A domain with no selected
nodes for a tier cannot fail: record it as empty and leave it out of Steps 3
and 4. If planning fails for any other reason, follow
superpowers:systematic-debugging.

- [x] **Step 3: Run Smoke for every non-empty domain on both backends**

```powershell
foreach ($backend in 'Release', 'Debug') {
    foreach ($domain in @('core', 'windows_pe')) {
        & .\.vscode\run-qiling-tests.ps1 -Backend $backend -Tier smoke -Domain $domain -Live -AllowUnisolated -FastWorkers logical
    }
}
```

Add `linux_arm64` or `linux_host` to the list only if Step 2 showed that domain
non-empty for Smoke.

Expected: every run prints `outcome: passed`.

- [x] **Step 4: Run Deep for every non-empty domain on both backends**

```powershell
foreach ($backend in 'Release', 'Debug') {
    foreach ($domain in @('core', 'windows_pe')) {
        & .\.vscode\run-qiling-tests.ps1 -Backend $backend -Tier deep -Domain $domain -Live -AllowUnisolated -FastWorkers logical
    }
}
```

Add `linux_arm64` or `linux_host` only if Step 2 showed that domain non-empty
for Deep.

Expected: every run prints `outcome: passed`.

**When a run in Step 3 or Step 4 fails**, follow superpowers:systematic-debugging.

1. Classify the cause:
   - **Python 3.15:** a changed default or a removed API. Write a RED test in
     the owning package that reproduces it, fix the cause, and commit the test
     and the fix together with a `fix:` message that names Python 3.15.
   - **Visual Studio 2022 dependency:** a test in these domains that encodes a
     Visual Studio 2022 path or the 14.44 toolset. Port it to the vswhere
     contract, or remove it if it only checked Visual Studio 2022. Commit with a
     `test:` message that names the reason.
   - **14.44-built fixtures:** this is a stop condition.
2. Rerun the failed node with `-Node`, then rerun the whole failed step.
3. Do not weaken an existing assertion.

To learn whether a failure predates this plan, rerun only that node at the
base:
- `git -C Qiling switch --detach ffdc7cf0`
- run the node
- `git -C Qiling switch master`

A failure there that also happens on the base is still in scope when Python
3.15 or the toolchain causes it.

- [ ] **Step 5: Commit the gitlinks** — not done: superseded by Task 10 Step 5 (see the note at the top of Task 6)

```powershell
git -C Qiling status --short
git -C Unicorn status --short
git status --short
git add Qiling
git -C Unicorn log --oneline -1
git add Unicorn
git commit -m "build: adopt the Python 3.15 and Visual Studio 2026 environment"
git status --short
```

Expected:
- Both submodules are clean before the commit.
- The commit records the `Qiling` gitlink, and the `Unicorn` gitlink only if
  Unicorn has new local commits. `git add Unicorn` is a no-op otherwise.
- The final status is clean.

---

> **Tasks 7 to 10** implement the spec's Amendments section. Their line numbers
> refer to parent `21392b0` and Qiling `95e20cf3`. Find each insertion point by
> its quoted anchor text.

### Task 7: Setup installs the RE extra and base-interpreter psutil

**Files:**
- Modify: `.vscode/setup.ps1`
- Modify: `README.md`, the Prerequisites list
- Modify: `Qiling/tests/test_pytest_workspace.py:4891-4899`, the setup test
- Modify: `Qiling/tests/manifests/local-smoke.json`, that test's node ID

**Interfaces:**
- Consumes: Tasks 1 to 5.
- Produces:
  - `setup.ps1` installs `"$qilingRoot[test,RE]"` into `.venv`.
  - It installs psutil into the venv's base interpreter, `sys._base_executable`,
    and verifies the import there.
  - Its verification prints `r2libr: <version>` and
    `Base interpreter psutil: <version>`.

- [x] **Step 1: Write the failing test**

In `Qiling/tests/test_pytest_workspace.py`, replace the whole function
`test_windows_setup_installs_and_verifies_the_qiling_test_extra`, with its
`@pytest.mark.fast` decorator, by:

```python
@pytest.mark.fast
def test_windows_setup_installs_the_qiling_extras_and_base_interpreter_psutil():
    source = (_workspace_root() / ".vscode/setup.ps1").read_text(encoding="utf-8-sig")

    assert '"$qilingRoot[test,RE]"' in source
    assert "import pytest, xdist, psutil" in source
    assert "importlib.metadata.version('r2libr')" in source
    # Test supervision starts the base interpreter outside the venv; its startup hook imports psutil.
    assert "$basePython = & $python -c 'import sys; print(sys._base_executable)'" in source
    assert "& $basePython -m pip install psutil" in source
    assert "& $basePython -c 'import psutil" in source
    assert "Build/Unicorn/Host/$Configuration" in source
    assert "Build/Qiling/Host/$Configuration" in source
    assert "Build/All/$Configuration" in source
```

- [x] **Step 2: Rename the node in the Smoke manifest**

```powershell
@'
import json
from pathlib import Path

path = Path("Qiling/tests/manifests/local-smoke.json")
manifest = json.loads(path.read_text(encoding="utf-8"))
old = "tests/test_pytest_workspace.py::test_windows_setup_installs_and_verifies_the_qiling_test_extra"
new = "tests/test_pytest_workspace.py::test_windows_setup_installs_the_qiling_extras_and_base_interpreter_psutil"
entries = [node for node in manifest["nodes"] if node["node_id"] == old]
assert len(entries) == 1, entries
entries[0]["node_id"] = new
path.write_bytes((json.dumps(manifest, indent=4) + "\n").encode("utf-8"))
'@ | .\.venv\Scripts\python.exe -
"manifest exit $LASTEXITCODE"
```

Expected: `manifest exit 0`. `git -C Qiling diff --stat -- tests/manifests/local-smoke.json`
shows 1 insertion and 1 deletion.

- [x] **Step 3: Run the tests to verify they fail**

Do not install psutil into the base interpreter by hand before this step. The
controller stops after a failure in the fast phase, so the fast setup test and
the controller tests run separately.

```powershell
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Node @('tests/test_pytest_workspace.py::test_windows_setup_installs_the_qiling_extras_and_base_interpreter_psutil') -Live -AllowUnisolated -FastWorkers logical
```

Expected: `outcome: failed`, with an `AssertionError` on
`'"$qilingRoot[test,RE]"' in source`.

```powershell
$controllerNodes = @(
    'tests/test_pytest_workspace.py::test_controller_does_not_stop_a_reused_process_id',
    'tests/test_pytest_workspace.py::test_controller_fails_closed_when_an_authorized_member_cannot_be_opened',
    'tests/test_pytest_workspace.py::test_controller_keeps_an_exited_descendant_exit_code_across_later_polls',
    'tests/test_pytest_workspace.py::test_controller_never_kills_observation_only_native_member[normal-exit]',
    'tests/test_pytest_workspace.py::test_controller_never_kills_observation_only_native_member[wall-bound]',
    'tests/test_pytest_workspace.py::test_controller_orders_descendant_exits_only_against_a_signaled_root',
    'tests/test_pytest_workspace.py::test_controller_retains_a_live_unopenable_observation_only_member_untouched',
    'tests/test_pytest_workspace.py::test_controller_settles_an_observation_only_member_that_exits_while_unopenable',
    'tests/test_pytest_workspace.py::test_controller_supervises_a_previously_observed_orphan[deadline]',
    'tests/test_pytest_workspace.py::test_controller_supervises_a_previously_observed_orphan[tree-memory]',
    'tests/test_pytest_workspace.py::test_controller_supervises_a_previously_observed_orphan[parent-exit]',
    'tests/test_pytest_workspace.py::test_controller_supervises_a_previously_observed_orphan[parent-exit-late-image]',
    'tests/test_pytest_workspace.py::test_controller_treats_an_unopenable_reused_pid_as_a_replaced_identity[observation-only]',
    'tests/test_pytest_workspace.py::test_controller_treats_an_unopenable_reused_pid_as_a_replaced_identity[captured-before-resume]'
)
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Node $controllerNodes -Live -AllowUnisolated -FastWorkers logical
```

Expected: `outcome: failed`, with 14 failures. The controlled children's
`*.stderr.log` files under the node logs show
`Windows lane startup hook failed: ModuleNotFoundError: No module named 'psutil'`.

- [x] **Step 4: Install the RE extra and base-interpreter psutil**

In `.vscode/setup.ps1`, replace

```powershell
        & $python -m pip install --editable "$qilingRoot[test]"
```

with

```powershell
        & $python -m pip install --editable "$qilingRoot[test,RE]"
```

Replace

```powershell
    & $python -m pip check
    if ($LASTEXITCODE -ne 0) { throw 'Python dependency validation failed.' }
```

with

```powershell
    & $python -m pip check
    if ($LASTEXITCODE -ne 0) { throw 'Python dependency validation failed.' }

    # Test supervision starts the base interpreter outside the venv, and its startup hook imports psutil.
    $basePython = & $python -c 'import sys; print(sys._base_executable)'
    if ($LASTEXITCODE -ne 0) { throw 'Could not locate the base Python interpreter of the environment.' }
    if (-not $VerifyOnly) {
        & $basePython -m pip install psutil
        if ($LASTEXITCODE -ne 0) { throw "Installing psutil into the base Python interpreter $basePython failed." }
    }
    & $basePython -c 'import psutil; print("Base interpreter psutil: " + psutil.__version__)'
    if ($LASTEXITCODE -ne 0) { throw "psutil is missing from the base Python interpreter $basePython." }
```

`$env:PYTHONPATH` is still empty at this point, so the base interpreter sees
only its own packages.

In the `$verification` here-string, after the line
`print(f"psutil: {importlib.metadata.version('psutil')}")`, add:

```python
print(f"r2libr: {importlib.metadata.version('r2libr')}")
```

- [x] **Step 5: Document the setup dependencies**

In `README.md`, insert this bullet after the Python 3.15 bullet, whose last
line is ``  viewer of `qltool qltui` is unavailable.``:

```markdown
- `.vscode/setup.ps1` installs Qiling with its `test` and `RE` extras into
  `.venv`. It also installs `psutil` into the base Python 3.15 interpreter,
  because test supervision starts that interpreter outside the virtual
  environment.
```

- [x] **Step 6: Run setup for both configurations**

```powershell
foreach ($configuration in 'Release', 'Debug') {
    pwsh -NoProfile -File .vscode\setup.ps1 -Configuration $configuration
    "setup $configuration exit $LASTEXITCODE"
}
```

Expected: both lines end with `exit 0`. Each run prints
`Base interpreter psutil: <version>`, `r2libr: 5.7.4` and the
`... test dependencies verified.` line.

- [x] **Step 7: Run the tests to verify they pass**

`$controllerNodes` is the list from Step 3; define it again in a new session.

```powershell
$nodes = @(
    'tests/test_pytest_workspace.py::test_windows_setup_installs_the_qiling_extras_and_base_interpreter_psutil',
    'tests/test_pytest_markers.py::test_tracked_smoke_manifest_exactly_matches_native_fast_and_smoke_collection'
) + $controllerNodes
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Node $nodes -Live -AllowUnisolated -FastWorkers logical
```

Expected: `Combined Release/deep outcome: passed`, with 16 selected nodes.

- [x] **Step 8: Commit**

```powershell
git -C Qiling add tests/test_pytest_workspace.py tests/manifests/local-smoke.json
git -C Qiling commit -m "test: require the RE extra and base-interpreter psutil from setup"
git add .vscode/setup.ps1 README.md
git commit -m "build: install the RE extra and base-interpreter psutil in setup"
git -C Qiling status --short
git status --short
```

Expected: no Qiling status output. The parent status shows only ` M Qiling`.

---

### Task 8: QLWinSingleTest on stdlib multiprocessing, with the windows_pe callers

**Files:**
- Modify: `Qiling/tests/support/windows_pe.py`, line 11 and class `QLWinSingleTest` at `:197-218`
- Modify: `Qiling/tests/test_pe.py`:
  - the imports at `:6-30`;
  - `TestQLWinSingleTestHelper.test_run_without_timeout_preserves_existing_success_path`;
  - new module-level workloads before `class TestPe`;
  - the 19 `QLWinSingleTest` calls in `TestPe`.
- Modify: `Qiling/tests/test_pytest_lane.py:2522-2530`, the spawn-launcher test
- Modify: `docs/test-writing-practices.md:211-218`

**Interfaces:**
- Consumes: Task 7's environment.
- Produces: `QLWinSingleTest(test, /, *args, **kwargs)`.
  - `run(timeout=None)` starts a stdlib `multiprocessing.Process`.
  - The child calls `test(*args, **kwargs)`. `run` returns its result or raises
    `RuntimeError` with the child's traceback, as before.
  - `test` must be a module-level callable. The arguments and the result must
    be picklable.
  - Task 9 converts the remaining callers to this form.

- [x] **Step 1: Write the failing test**

In `Qiling/tests/test_pe.py`, delete these three lines:

```python
# This is intended.
# See https://stackoverflow.com/questions/8804830/python-multiprocessing-picklingerror-cant-pickle-type-function
import multiprocess as mb
```

and after `import json` add:

```python
import multiprocessing
```

In `TestQLWinSingleTestHelper.test_run_without_timeout_preserves_existing_success_path`,
replace

```python
        with patch.object(mb, 'Manager', return_value=self._FakeManager(results)), \
             patch.object(mb, 'Process', side_effect=make_process):
            assert QLWinSingleTest(lambda: 'ok').run() == 'ok'
```

with

```python
        with patch.object(multiprocessing, 'Manager', return_value=self._FakeManager(results)), \
             patch.object(multiprocessing, 'Process', side_effect=make_process):
            assert QLWinSingleTest(int, '17', base=8).run() == 15
```

The new call passes a picklable callable with a positional and a keyword
argument.

- [x] **Step 2: Run the test to verify it fails**

```powershell
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Node @('tests/test_pe.py::TestQLWinSingleTestHelper::test_run_without_timeout_preserves_existing_success_path') -Live -AllowUnisolated -FastWorkers logical
```

Expected: `outcome: failed`, with a `TypeError` raised by
`QLWinSingleTest.__init__()`, which still accepts only the workload.

The guest callers' RED is already recorded. Task 6's receipts
`build\test-runs\qiling\Release-b69e35e26f0b48248c6fd524ceb66220` and
`build\test-runs\qiling\Debug-dc8a282e3f274388b9b72cc7ef9942bf` show the 23
`TestPe` failures from dill.

- [x] **Step 3: Run the workloads in stdlib multiprocessing children**

In `Qiling/tests/support/windows_pe.py`, delete line 11,
`import multiprocess as mb`, and add `import multiprocessing` after
`import json` on line 1. The line count stays the same, so the docs' links to
`windows_pe.py#L197` still point at the class.

Replace

```python
class QLWinSingleTest:

    def __init__(self, test):
        self._test = test

    def _run_test(self, results):
        try:
            results['result'] = self._test()
```

with

```python
class QLWinSingleTest:
    """Runs test(*args, **kwargs) in a spawned stdlib multiprocessing child.

    The child unpickles the workload, so test must be a module-level callable, and its
    arguments and result must be picklable. Lambdas and nested functions cannot be pickled."""

    def __init__(self, test, /, *args, **kwargs):
        self._test = test
        self._args = args
        self._kwargs = kwargs

    def _run_test(self, results):
        try:
            results['result'] = self._test(*self._args, **self._kwargs)
```

In `run`, replace `mb.Manager()` with `multiprocessing.Manager()` and
`mb.Process(` with `multiprocessing.Process(`. The rest of the class is
unchanged.

- [x] **Step 4: Run the helper test to verify it passes**

Run the Step 2 command again.

Expected: `outcome: passed`.

- [x] **Step 5: Move the TestPe workloads to module level**

In `Qiling/tests/test_pe.py`, insert these functions directly before the lines

```python
@pytest.mark.guest
@pytest.mark.host_windows
@pytest.mark.domain_windows_pe
class TestPe:
```

Their bodies are the former nested `_t` functions. `self._guest(...)` becomes
the `argv` and `rootfs` parameters. `TestPe._RefreshCache` and
`TestPe._TestCache` are looked up when the child runs, after the class exists.

```python
def _run_pe_to_completion(argv, rootfs, **options):
    ql = Qiling(argv, rootfs, **options)
    ql.run()
    del ql
    return True


def _run_arm64_hello_uncached_case():
    sample = Path(os.environ['QL_WINDOWS_ARM64_SAMPLE'])
    rootfs = Path(os.environ['QL_WINDOWS_ARM64_ROOTFS'])
    observations = run_windows_arm64_hello_static_case(sample, rootfs, libcache=False)

    assert observations['output'] in WINDOWS_ARM64_HELLO_OUTPUTS, repr(observations['output'])
    assert set(observations['visited']) == WINDOWS_ARM64_HELLO_VISITS, observations['visited']
    assert observations['termination'] == [0], observations['termination']
    assert observations['exit_code'] == 0, observations['exit_code']
    return observations['success']


def _run_x86_multithread(argv, rootfs):
    thread_id = -1

    def ThreadId_onEnter(ql: Qiling, address: int, params):
        nonlocal thread_id

        thread_id = ql.os.thread_manager.cur_thread.id

    ql = Qiling(argv, rootfs)
    ql.os.set_api("GetCurrentThreadId", ThreadId_onEnter, QL_INTERCEPT.ENTER)
    ql.run()

    del ql

    return (1 <= thread_id < 255)


def _run_x8664_customapi(argv, rootfs):
    set_api = None
    set_api_onenter = None
    set_api_onexit = None

    @winsdkapi(cc=CDECL, params={
        "str" : STRING
    })
    def my_puts64(ql: Qiling, address: int, params):
        nonlocal set_api
        print(f'[oncall] my_puts64: params = {params}')

        params["str"] = "Hello Hello Hello"
        ret = len(params["str"])
        set_api = ret

        return ret

    def my_onenter(ql: Qiling, address: int, params):
        nonlocal set_api_onenter
        print(f'[onenter] my_onenter: params = {params}')

        set_api_onenter = len(params["str"])

    def my_onexit(ql: Qiling, address: int, params, retval: int):
        nonlocal set_api_onexit
        print(f'[onexit] my_onexit: params = {params}')

        set_api_onexit = len(params["str"])

    def my_sandbox(path, rootfs):
        nonlocal set_api, set_api_onenter, set_api_onexit
        ql = Qiling(path, rootfs, verbose=QL_VERBOSE.DEBUG)
        ql.os.set_api("puts", my_onenter, QL_INTERCEPT.ENTER)
        ql.os.set_api("puts", my_puts64, QL_INTERCEPT.CALL)
        ql.os.set_api("puts", my_onexit, QL_INTERCEPT.EXIT)
        ql.run()

        if 12 != set_api_onenter:
            return False
        if 17 != set_api:
            return False
        if 17 != set_api_onexit:
            return False

        del ql
        return True

    return my_sandbox(argv, rootfs)


def _run_x86_argv(argv, rootfs):
    target_txt = None

    def check_print(ql: Qiling, address: int, params):
        nonlocal target_txt
        ql.os.fcall = ql.os.fcall_select(CDECL)

        params = ql.os.resolve_fcall_params({
            '_Options' : PARAM_INT64,
            '_Stream'  : POINTER,
            '_Format'  : STRING,
            '_Locale'  : DWORD,
            '_ArgList' : POINTER
        })

        format = params['_Format']
        arglist = params['_ArgList']

        count = format.count("%")
        fargs = [ql.mem.read_ptr(arglist + i * ql.arch.pointersize) for i in range(count)]

        try:
            target_txt = ql.mem.string(fargs[1])
        except:
            target_txt = ""

        return address, params

    ql = Qiling(argv, rootfs)
    ql.os.set_api('__stdio_common_vfprintf', check_print, QL_INTERCEPT.ENTER)
    ql.run()

    if target_txt.find("argv.exe"):
        target_txt = "argv.exe"

    if "argv.exe" != target_txt:
        return False

    del ql
    return True


def _run_x86_crackme(argv, rootfs):
    def force_call_dialog_func(ql):
        # get DialogFunc address
        lpDialogFunc = ql.unpack32(ql.mem.read(ql.arch.regs.esp - 0x8, 4))
        # setup stack for DialogFunc
        ql.stack_push(0)
        ql.stack_push(1001)
        ql.stack_push(273)
        ql.stack_push(0)
        ql.stack_push(0x0401018)
        # force EIP to DialogFunc
        ql.arch.regs.eip = lpDialogFunc

    def our_sandbox(path, rootfs):
        ql = Qiling(path, rootfs)
        ql.patch(0x004010B5, b'\x90\x90')
        ql.patch(0x004010CD, b'\x90\x90')
        ql.patch(0x0040110B, b'\x90\x90')
        ql.patch(0x00401112, b'\x90\x90')

        ql.os.stdin = pipe.SimpleStringBuffer()
        ql.os.stdin.write(b"Ea5yR3versing\n")

        ql.hook_address(force_call_dialog_func, 0x00401016)
        ql.run()
        del ql

    our_sandbox(argv, rootfs)
    return True


def _run_x86_cmdln(argv, rootfs):
    ql = Qiling(argv + ['arg1', 'arg2 with spaces'], rootfs)
    ql.os.stdout = TestOut()
    ql.run()
    expected_string = b'<C:\\Users\\Qiling\\Desktop\\cmdln32.exe arg1 "arg2 with spaces">\n'
    expected_keys = [b'_acmdln', b'_wcmdln', b'__p__acmdln', b'__p__wcmdln', b'GetCommandLineA', b'GetCommandLineW']
    for key in expected_keys:
        if not (key in ql.os.stdout.output):
            return False
        if expected_string != ql.os.stdout.output[key]:
            return False
    del ql
    return True


def _run_x8664_cmdln(argv, rootfs):
    ql = Qiling(argv + ['arg1', 'arg2 with spaces'], rootfs)
    ql.os.stdout = TestOut()
    ql.run()
    expected_string = b'<C:\\Users\\Qiling\\Desktop\\cmdln64.exe arg1 "arg2 with spaces">\n'
    expected_keys = [b'_acmdln', b'_wcmdln', b'GetCommandLineA', b'GetCommandLineW']
    for key in expected_keys:
        if not (key in ql.os.stdout.output):
            return False
        if expected_string != ql.os.stdout.output[key]:
            return False
    del ql
    return True


def _run_x8664_libcache(argv, rootfs):
    executable = argv[0]
    output_keys = (b'_acmdln', b'_wcmdln', b'GetCommandLineA', b'GetCommandLineW')
    cold_expected = b'<C:\\Users\\Qiling\\Desktop\\cmdln64.exe arg1 "arg2 with spaces">\n'
    warm_expected = b'<C:\\Users\\Qiling\\Desktop\\cmdln64.exe fresh "different text">\n'

    cold = Qiling(
        [executable, 'arg1', 'arg2 with spaces'], rootfs,
        libcache=TestPe._RefreshCache(), verbose=QL_VERBOSE.DEFAULT,
    )
    cold.os.stdout = TestOut()
    cold.run()
    for key in output_keys:
        assert cold.os.stdout.output[key] == cold_expected
    del cold

    cache = TestPe._TestCache()
    with patch.object(cache, 'restore', wraps=cache.restore) as restore:
        warm = Qiling(
            [executable, 'fresh', 'different text'], rootfs,
            libcache=cache, verbose=QL_VERBOSE.DEFAULT,
        )
        assert warm.loader.libcache is cache
        warm.os.stdout = TestOut()
        warm.run()
        for key in output_keys:
            assert warm.os.stdout.output[key] == warm_expected
        restored_names = {Path(call.args[0]).name.casefold() for call in restore.call_args_list}
        assert 'msvcrt.dll' in restored_names
        del warm
    return True
```

Then, in each of these `TestPe` methods, replace the nested `def _t():` and its
`assert QLWinSingleTest(_t).run()` line with the single line shown. Decorators,
signatures and parametrizations are unchanged.

| Method | New body |
| --- | --- |
| `test_pe_win_hello` | `assert QLWinSingleTest(_run_pe_to_completion, *self._guest(rootfs_name, f"bin/{executable}")).run()` |
| `test_pe_win_file_upx` | `assert QLWinSingleTest(_run_pe_to_completion, *self._guest(rootfs_name, f"bin/{executable}")).run()` |
| `test_pe_win_x86_multithread` | `assert QLWinSingleTest(_run_x86_multithread, *self._guest("x86_windows", "bin/MultiThread.exe")).run()` |
| `test_pe_win_x8664_clipboard` | `assert QLWinSingleTest(_run_pe_to_completion, *self._guest("x8664_windows", "bin/x8664_clipboard_test.exe")).run()` |
| `test_pe_win_x8664_tls` | `assert QLWinSingleTest(_run_pe_to_completion, *self._guest("x8664_windows", "bin/x8664_tls.exe")).run()` |
| `test_pe_win_x86_getlasterror` | `assert QLWinSingleTest(_run_pe_to_completion, *self._guest("x86_windows", "bin/GetLastError.exe")).run()` |
| `test_pe_win_x86_regdemo` | `assert QLWinSingleTest(_run_pe_to_completion, *self._guest("x86_windows", "bin/RegDemo.exe")).run()` |
| `test_pe_win_x8664_fls` | `assert QLWinSingleTest(_run_pe_to_completion, *self._guest("x8664_windows", "bin/Fls.exe"), verbose=QL_VERBOSE.DEFAULT).run()` |
| `test_pe_win_return_from_main` | `assert QLWinSingleTest(_run_pe_to_completion, *self._guest(rootfs_name, f"bin/{executable}"), stop=stop_mode, libcache=True).run()` |
| `test_pe_win_x86_NtQueryInformationSystem` | `assert QLWinSingleTest(_run_pe_to_completion, *self._guest("x86_windows", "bin/NtQuerySystemInformation.exe")).run()` |
| `test_pe_win_x8664_customapi` | `assert QLWinSingleTest(_run_x8664_customapi, *self._guest("x8664_windows", "bin/x8664_hello.exe")).run()` |
| `test_pe_win_x86_argv` | `assert QLWinSingleTest(_run_x86_argv, *self._guest("x86_windows", "bin/argv.exe")).run()` |
| `test_pe_win_x86_crackme` | `assert QLWinSingleTest(_run_x86_crackme, *self._guest("x86_windows", "bin/Easy_CrackMe.exe")).run()` |
| `test_pe_win_x86_cmdln` | `assert QLWinSingleTest(_run_x86_cmdln, *self._guest("x86_windows", "bin/cmdln32.exe")).run()` |
| `test_pe_win_x8664_cmdln` | `assert QLWinSingleTest(_run_x8664_cmdln, *self._guest("x8664_windows", "bin/cmdln64.exe")).run()` |
| `test_pe_win_x8664_libcache` | `assert QLWinSingleTest(_run_x8664_libcache, *self._guest("x8664_windows", "bin/cmdln64.exe")).run()` |

In the static method `_run_arm64_hello_uncached`, replace its whole body with:

```python
        assert QLWinSingleTest(_run_arm64_hello_uncached_case).run(timeout=60)
```

`TestQLWinSingleTestHelper.test_uncached_arm64_helper_binds_literal_output_and_visit_oracles`
still works unchanged. Its `InlineContractWorker` calls the workload without
arguments, and `_run_arm64_hello_uncached_case` reads the patched
`run_windows_arm64_hello_static_case` from the module globals.

In the static method `_run_arm64_hello_cached`, replace both

```python
            cold = QLWinSingleTest(
                lambda: run_windows_arm64_hello_static_case(staged_sample, staged_rootfs, libcache=True)
            ).run(timeout=60)
```

and the identical `warm = QLWinSingleTest(...)` call with the same form, one
assigning `cold` and the other `warm`:

```python
            cold = QLWinSingleTest(
                run_windows_arm64_hello_static_case, staged_sample, staged_rootfs, libcache=True
            ).run(timeout=60)
```

After this step, `test_pe.py` passes no lambda or nested function to
`QLWinSingleTest`.
`Select-String -Path Qiling\tests\test_pe.py -Pattern 'QLWinSingleTest\(_t\)|lambda: run_windows_arm64|\bmb\.'`
prints nothing. Task 9's guard checks the same thing structurally.

- [x] **Step 6: Move the spawn-launcher test to stdlib multiprocessing**

In `Qiling/tests/test_pytest_lane.py`, in
`test_windows_job_intercepted_spawn_child_keeps_the_callers_venv_launcher`,
replace

```python
    # multiprocess launches sys._base_executable with __PYVENV_LAUNCHER__ naming the venv;
    # losing that launcher leaves the child unable to import venv-only packages.
    parent = """
import importlib, json, multiprocess, sys
from tests.tools import windows_job
windows_job.pytest_configure(None)
if __name__ == "__main__":
    child = multiprocess.get_context("spawn").Process(target=importlib.import_module, args=("qltui",))
```

with

```python
    # multiprocessing launches sys._base_executable with __PYVENV_LAUNCHER__ naming the venv;
    # losing that launcher leaves the child unable to import venv-only packages.
    parent = """
import importlib, json, multiprocessing, sys
from tests.tools import windows_job
windows_job.pytest_configure(None)
if __name__ == "__main__":
    child = multiprocessing.get_context("spawn").Process(target=importlib.import_module, args=("qltui",))
```

`QLWinSingleTest` now starts its children through stdlib `multiprocessing`, so
this test covers that spawner. The Job intercept patches
`_winapi.CreateProcess`, which both packages use.

- [x] **Step 7: Describe the workload contract**

In `docs/test-writing-practices.md`, replace

```markdown
one process per assertion. Do not silently replace its `multiprocess` backend
with a different multiprocessing API; current callers rely on its callable
serialization behavior.
```

with

```markdown
one process per assertion. The wrapper starts a stdlib `multiprocessing` spawn
child, which unpickles its workload. Pass a module-level function and its
arguments, as in `QLWinSingleTest(run_case, sample, rootfs, libcache=True)`,
never a lambda or a nested function. The arguments and the result must be
picklable.
```

- [x] **Step 8: Run the domain and the touched core nodes to verify they pass**

```powershell
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Domain windows_pe -Live -AllowUnisolated -FastWorkers logical
$nodes = @(
    'tests/test_pytest_lane.py::test_windows_job_intercepted_spawn_child_keeps_the_callers_venv_launcher',
    'tests/test_pytest_support.py::test_shared_pe_helpers_have_non_test_module_owners',
    'tests/test_pytest_markers.py::test_tracked_smoke_manifest_exactly_matches_native_fast_and_smoke_collection'
)
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Node $nodes -Live -AllowUnisolated -FastWorkers logical
```

Expected: both runs print `outcome: passed`. The first selects 183 nodes,
including the 23 `TestPe` nodes that failed in Task 6.

- [x] **Step 9: Commit**

```powershell
git -C Qiling add tests/support/windows_pe.py tests/test_pe.py tests/test_pytest_lane.py
git -C Qiling commit -m "fix: run QLWinSingleTest workloads in stdlib multiprocessing children" -m "dill 0.4.1 reads code.co_lnotab, which Python 3.15 removed, so multiprocess could not pickle the closures that QLWinSingleTest ran. The wrapper now takes a module-level workload and its arguments."
git add docs/test-writing-practices.md
git commit -m "docs: describe the QLWinSingleTest workload contract"
git -C Qiling status --short
git status --short
```

Expected: no Qiling status output. The parent status shows only ` M Qiling`.

---

### Task 9: Later-domain QLWinSingleTest callers and the workload guard

**Files:**
- Test: `Qiling/tests/test_pytest_support.py`, a guard test after
  `test_shared_pe_helpers_have_non_test_module_owners`
- Modify: `Qiling/tests/manifests/local-smoke.json`, one new entry
- Modify: `Qiling/tests/support/windows_arm64ec_exceptions.py:5131-5138` and `:10106-10120`
- Modify: `Qiling/tests/support/windows_arm64ec_runtime.py:3301-3318`, `:4064-4067` and `:4197-4201`
- Modify: `Qiling/tests/test_windows_arm64_cpp.py:288-289` and `:301-302`
- Modify: `Qiling/tests/test_windows_arm64_cpp_exceptions.py:733-811`, `:824-825`, `:848-849` and `:860-861`
- Modify: `Qiling/tests/test_windows_arm64_dynamic_crt.py:461-501`, `:677-688`, `:1038`, `:1053` and `:1058`
- Modify: `Qiling/tests/test_windows_arm64ec_exception_matrix.py:4076-4091`, and the fakes at `:8608-8615`, `:8933-8942`, `:8988-8993` and `:9260-9267`
- Modify: `Qiling/tests/test_windows_arm64ec_exceptions.py:2555`, the fake at `:2649-2656`, and `:2683`
- Modify: `Qiling/tests/test_windows_arm64ec_integration.py:1175-1176`
- Modify: `Qiling/tests/test_windows_arm64ec_runtime.py:12400-12416`, and the fakes at `:11876-11883` and `:12511-12520`
- Modify: `docs/test-writing-practices.md`, one sentence

**Interfaces:**
- Consumes: Task 8's `QLWinSingleTest(test, /, *args, **kwargs)`.
- Produces:
  - `runtime_child_call(out_path, error_path, workload, /, *args, **kwargs)`.
    The child runs it directly; it no longer returns a closure.
  - Module-level workloads `_check_runner_teardown`,
    `_run_real_initialize_onexit_table` and `_run_initializer_timeout_case`.
  - The guard `test_qlwinsingletest_children_receive_module_level_workloads`.

The guest nodes that start real children in these files need fixtures that
sub-projects 2 and 3 rebuild, so they do not run here. The guard proves that no
lambda or nested-function workload remains. The fixture-free fast nodes of
these files prove the fakes and the argument forwarding. One of them,
`TestNativeCrtInitialization::test_timeout_cannot_count_as_success`, starts a
real child.

- [x] **Step 1: Write the guard test**

In `Qiling/tests/test_pytest_support.py`, insert after the function
`test_shared_pe_helpers_have_non_test_module_owners`, whose last line is
`            assert not reimplemented, (consumer, sorted(reimplemented))`:

```python
def _qlwinsingletest_workload_offenders(path: Path) -> list[str]:
    """QLWinSingleTest calls whose workload a spawned child cannot unpickle: lambdas,
    calls that build a workload, and names bound to a nested function or a lambda."""
    tree = ast.parse(path.read_text(encoding="utf-8"), filename=str(path))
    parents = {child: node for node in ast.walk(tree) for child in ast.iter_child_nodes(node)}
    offenders = set()
    for call in ast.walk(tree):
        if not isinstance(call, ast.Call) or not call.args:
            continue
        name = call.func.id if isinstance(call.func, ast.Name) else getattr(call.func, "attr", None)
        if name != "QLWinSingleTest":
            continue
        workload = call.args[0]
        if isinstance(workload, (ast.Lambda, ast.Call)):
            offenders.add((call.lineno, type(workload).__name__.lower()))
            continue
        if not isinstance(workload, ast.Name):
            continue
        scope = parents.get(call)
        while scope is not None:
            if isinstance(scope, (ast.FunctionDef, ast.AsyncFunctionDef)):
                for inner in ast.walk(scope):
                    if (inner is not scope and isinstance(inner, (ast.FunctionDef, ast.AsyncFunctionDef))
                            and inner.name == workload.id):
                        offenders.add((call.lineno, f"nested function {workload.id}"))
                    elif (isinstance(inner, ast.Assign) and isinstance(inner.value, ast.Lambda)
                            and any(isinstance(target, ast.Name) and target.id == workload.id
                                    for target in inner.targets)):
                        offenders.add((call.lineno, f"lambda {workload.id}"))
            scope = parents.get(scope)
    return [f"{line}: {kind}" for line, kind in sorted(offenders)]


def test_qlwinsingletest_children_receive_module_level_workloads():
    tests_root = _tests_root()
    offenders = {}
    for path in sorted(tests_root.rglob("*.py")):
        if "QLWinSingleTest" not in path.read_text(encoding="utf-8"):
            continue
        found = _qlwinsingletest_workload_offenders(path)
        if found:
            offenders[path.relative_to(tests_root).as_posix()] = found
    assert offenders == {}
```

A starred first argument, as in the two `_QLWinSingleTestProxy` forwarders, is
accepted.

Add its Smoke manifest entry after the entry of
`test_shared_pe_helpers_have_non_test_module_owners`:

```powershell
@'
import json
from pathlib import Path

path = Path("Qiling/tests/manifests/local-smoke.json")
manifest = json.loads(path.read_text(encoding="utf-8"))
nodes = manifest["nodes"]
anchor = "tests/test_pytest_support.py::test_shared_pe_helpers_have_non_test_module_owners"
index = next(i for i, node in enumerate(nodes) if node["node_id"] == anchor)
nodes.insert(index + 1, {
    "node_id": "tests/test_pytest_support.py::test_qlwinsingletest_children_receive_module_level_workloads",
    "host": "windows",
    "cost": "fast",
    "domain": "domain_core",
    "family": None,
    "fixtures": [],
    "rationale": "Exact fast-cost contract with test-local inputs; no guest fixture acquisition during collection.",
    "measured_seconds": {},
    "admission": "included-by-fast-cost-contract",
})
path.write_bytes((json.dumps(manifest, indent=4) + "\n").encode("utf-8"))
'@ | .\.venv\Scripts\python.exe -
"manifest exit $LASTEXITCODE"
```

Expected: `manifest exit 0`. `git -C Qiling diff --stat -- tests/manifests/local-smoke.json`
shows 11 insertions and no deletions.

- [x] **Step 2: Run the guard to verify it fails**

```powershell
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Node @('tests/test_pytest_support.py::test_qlwinsingletest_children_receive_module_level_workloads') -Live -AllowUnisolated -FastWorkers logical
```

Expected: `outcome: failed`. The assertion lists 22 offenders in 9 files, and
none in `test_pe.py`:

| File | Offenders |
| --- | ---: |
| `support/windows_arm64ec_exceptions.py` | 2 |
| `support/windows_arm64ec_runtime.py` | 2 |
| `test_windows_arm64_cpp.py` | 2 |
| `test_windows_arm64_cpp_exceptions.py` | 4 |
| `test_windows_arm64_dynamic_crt.py` | 5 |
| `test_windows_arm64ec_exception_matrix.py` | 1 |
| `test_windows_arm64ec_exceptions.py` | 2 |
| `test_windows_arm64ec_integration.py` | 1 |
| `test_windows_arm64ec_runtime.py` | 3 |

- [x] **Step 3: Record the fixture-free baseline**

```powershell
$affected = @(
    'tests/test_windows_arm64_cpp.py',
    'tests/test_windows_arm64_cpp_exceptions.py',
    'tests/test_windows_arm64_dynamic_crt.py',
    'tests/test_windows_arm64ec_exception_matrix.py',
    'tests/test_windows_arm64ec_exceptions.py',
    'tests/test_windows_arm64ec_integration.py',
    'tests/test_windows_arm64ec_runtime.py'
)
$smoke = Get-Content -LiteralPath Qiling\tests\manifests\local-smoke.json -Raw | ConvertFrom-Json
$contractNodes = @($smoke.nodes | Where-Object {
    $affected -contains ($_.node_id -split '::')[0] -and @($_.fixtures).Count -eq 0
} | ForEach-Object node_id)
"$($contractNodes.Count) fixture-free fast nodes"
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Node $contractNodes -Live -AllowUnisolated -FastWorkers logical
```

Then list every node that did not pass, from the evidence directory the
controller printed:

```powershell
$evidence = '<evidence directory>'
$lane = Get-Content -LiteralPath (Join-Path $evidence 'windows\lane.json') -Raw | ConvertFrom-Json
@($lane.nodes | Where-Object outcome -ne 'passed' | ForEach-Object { '{0} {1}' -f $_.outcome, $_.node_id })
```

Expected: `1184 fixture-free fast nodes`, and `outcome: failed`.
`tests/test_windows_arm64_dynamic_crt.py::TestNativeCrtInitialization::test_timeout_cannot_count_as_success`
fails with a pickling error that names the local function `timeout_case`.
Record every node that did not pass in the task report, with the cause from its
log.

- [x] **Step 4: Convert the ARM64EC support modules**

In `Qiling/tests/support/windows_arm64ec_exceptions.py`, in
`run_exception_lifetime_case`, replace

```python
    root = Path(private_run_root).resolve()

    def execute():
        return _execute_exception_lifetime_case(build, staged, root)

    try:
        return QLWinSingleTest(execute).run(timeout=600)
```

with

```python
    root = Path(private_run_root).resolve()

    try:
        return QLWinSingleTest(_execute_exception_lifetime_case, build, staged, root).run(timeout=600)
```

In `_run_exception_matrix_staged` of the same file, replace

```python
    root = Path(private_run_root).resolve()

    def closure():
        if cache_mode == 'uncached':
            return _execute_exception_matrix_case(build, staged, root)
        layout = {}
        if argv:
            layout['argv'] = argv
        if heap_padding:
            layout['heap_padding'] = heap_padding
        if occupied_bases:
            layout['occupied_bases'] = occupied_bases
        return _execute_exception_matrix_case(build, staged, root, cache_mode=cache_mode, **layout)

    try:
        return QLWinSingleTest(closure).run(timeout=600)
```

with

```python
    root = Path(private_run_root).resolve()
    options = {}
    if cache_mode != 'uncached':
        options['cache_mode'] = cache_mode
        if argv:
            options['argv'] = argv
        if heap_padding:
            options['heap_padding'] = heap_padding
        if occupied_bases:
            options['occupied_bases'] = occupied_bases

    try:
        return QLWinSingleTest(_execute_exception_matrix_case, build, staged, root, **options).run(timeout=600)
```

The child receives the same calls as before: no keywords when uncached, and
otherwise `cache_mode` with the layout keywords that are set.

In `Qiling/tests/support/windows_arm64ec_runtime.py`, replace the whole
function `runtime_child_call` with:

```python
def runtime_child_call(out_path, error_path, workload, /, *args, **kwargs):
    """One child's own work, with its own standard output and error.

    A failing child's Python and emulator output is written to files named for that child
    instead of interleaving in the parent's console, and its traceback is written there
    too. Both handles are closed inside the child, before the parent removes anything.
    The child runs this function itself with the workload and its arguments, because a
    spawned child cannot unpickle a closure."""

    with open(out_path, 'w', encoding='utf-8', errors='backslashreplace') as out, \
         open(error_path, 'w', encoding='utf-8', errors='backslashreplace') as error:
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(error):
            try:
                return workload(*args, **kwargs)
            except BaseException:
                traceback.print_exc(file=error)
                raise
```

In `run_runtime_cache_pair`, replace

```python
                    record = test_pe.QLWinSingleTest(runtime_child_call(
                        lambda mode=mode: run_runtime_case(sample, rootfs, dll_paths, build,
                                                           libcache=True, **options[mode]),
                        logs / f'{mode}.out.log',
                        logs / f'{mode}.err.log')).run(timeout=RUNTIME_CHILD_TIMEOUT)
```

with

```python
                    record = test_pe.QLWinSingleTest(
                        runtime_child_call, logs / f'{mode}.out.log', logs / f'{mode}.err.log',
                        run_runtime_case, sample, rootfs, dll_paths, build,
                        libcache=True, **options[mode]).run(timeout=RUNTIME_CHILD_TIMEOUT)
```

In `run_mixed_cache_matrix`, replace

```python
                    record = test_pe.QLWinSingleTest(runtime_child_call(
                        lambda mode=mode: foundation_tests.run_hybrid_case(
                            sample, rootfs, build, variant='baseline',
                            libcache=(mode != 'uncached')),
                        logs / f'{mode}.out.log',
                        logs / f'{mode}.err.log')).run(timeout=180)
```

with

```python
                    record = test_pe.QLWinSingleTest(
                        runtime_child_call, logs / f'{mode}.out.log', logs / f'{mode}.err.log',
                        foundation_tests.run_hybrid_case, sample, rootfs, build,
                        variant='baseline', libcache=(mode != 'uncached')).run(timeout=180)
```

`run_runtime_case` and `foundation_tests.run_hybrid_case` are read when the
parent builds the call, after any test has patched them. That is the same
moment the closures were built before.

- [x] **Step 5: Convert the ARM64 C and C++ tests**

In `Qiling/tests/test_windows_arm64_cpp.py`, replace

```python
            result = QLWinSingleTest(lambda: run_cpp_case(
                sample, rootfs, paths, build, CORE_EVENTS[workload], libcache=False)).run(timeout=180)
```

with

```python
            result = QLWinSingleTest(
                run_cpp_case, sample, rootfs, paths, build, CORE_EVENTS[workload], libcache=False).run(timeout=180)
```

and replace

```python
            result = QLWinSingleTest(lambda: run_cpp_case(
                sample, rootfs, paths, build, CORE_EVENTS['hello'], libcache=False)).run(timeout=180)
```

with

```python
            result = QLWinSingleTest(
                run_cpp_case, sample, rootfs, paths, build, CORE_EVENTS['hello'], libcache=False).run(timeout=180)
```

In `Qiling/tests/test_windows_arm64_cpp_exceptions.py`, make three changes.

1. In `TestCppExceptions.test_standard_exceptions`, replace

   ```python
               result = QLWinSingleTest(lambda: cpp_tests.run_cpp_case(
                   sample, rootfs, paths, build, EXCEPTION_EVENTS, libcache=False)).run(timeout=180)
   ```

   with

   ```python
               result = QLWinSingleTest(
                   cpp_tests.run_cpp_case, sample, rootfs, paths, build, EXCEPTION_EVENTS, libcache=False).run(timeout=180)
   ```

2. In `TestCppCache.test_cache_matrix`, replace

   ```python
               cold = QLWinSingleTest(lambda: cpp_tests.run_cpp_case(
                   sample, rootfs, paths, build, expected_events, libcache=True)).run(timeout=180)
   ```

   with

   ```python
               cold = QLWinSingleTest(
                   cpp_tests.run_cpp_case, sample, rootfs, paths, build, expected_events, libcache=True).run(timeout=180)
   ```

   and make the same change to the `warm = QLWinSingleTest(lambda: ...)` call,
   keeping the name `warm`.

3. Move the nested function `check_teardown` of
   `TestCppExceptions.test_runner_teardown_audit` to module level, as
   `_check_runner_teardown(teardown, sandbox_root, sample, rootfs, paths, build)`.
   - Insert it directly before the lines
     `@pytest.mark.guest`, `@pytest.mark.requires_rootfs('arm64_windows_cpp')`,
     `class TestCppExceptions:`.
   - Its body is the former body, from
     `held, closed, profiles, crt_calls = [], [], [], []` through
     `assert crt_calls == ([] if teardown == 'valid' else ['crt'])`, dedented by
     eight spaces.
   - The only text change is `str(node_sandbox.root / 'dlls/msvcrt.py')`, which
     becomes `str(sandbox_root / 'dlls/msvcrt.py')`.
   - The test method's body becomes:

   ```python
           sample, rootfs, paths, build = cpp_tests.stage_cpp_case(node_sandbox.root / 'case', 'MT/hello')
           QLWinSingleTest(
               _check_runner_teardown, teardown, node_sandbox.root, sample, rootfs, paths, build).run(timeout=180)
   ```

In `Qiling/tests/test_windows_arm64_dynamic_crt.py`, make three changes.

1. Move the nested function `run_case` of
   `TestNativeCrtPolicy.test_real_initialize_onexit_table_runs_natively_on_a72`
   to module level, as `_run_real_initialize_onexit_table()`.
   - Insert it directly before the line `class TestNativeCrtPolicy:`.
   - Its body is the former body, from `with tempfile.TemporaryDirectory() as temporary:`
     through the returned dictionary, dedented by eight spaces and otherwise
     unchanged.
   - The method keeps its decorators. Its first line becomes
     `result = QLWinSingleTest(_run_real_initialize_onexit_table).run(timeout=10)`,
     followed by its two existing assertions.
2. Move the nested function `timeout_case` of
   `TestNativeCrtInitialization.test_timeout_cannot_count_as_success` to module
   level, as `_run_initializer_timeout_case()`.
   - Insert it directly before the lines `@pytest.mark.fast` and
     `class TestNativeCrtInitialization:`.
   - Its body is the former body, from `case = TestNativeCrtInitialization()`
     through `return True`, dedented by eight spaces and otherwise unchanged.
   - The method's body becomes
     `assert QLWinSingleTest(_run_initializer_timeout_case).run(timeout=5)`.
3. In `TestDynamicAcceptance`, replace the three calls:

   ```python
               result = QLWinSingleTest(lambda: run_dynamic_case(sample, rootfs, paths, libcache=False)).run(timeout=180)
   ```

   ```python
               cold = QLWinSingleTest(lambda: run_dynamic_case(sample, rootfs, paths, libcache=True)).run(timeout=180)
   ```

   ```python
               warm = QLWinSingleTest(lambda: run_dynamic_case(sample, rootfs, paths, libcache=True)).run(timeout=180)
   ```

   with, respectively:

   ```python
               result = QLWinSingleTest(run_dynamic_case, sample, rootfs, paths, libcache=False).run(timeout=180)
   ```

   ```python
               cold = QLWinSingleTest(run_dynamic_case, sample, rootfs, paths, libcache=True).run(timeout=180)
   ```

   ```python
               warm = QLWinSingleTest(run_dynamic_case, sample, rootfs, paths, libcache=True).run(timeout=180)
   ```

- [x] **Step 6: Convert the ARM64EC tests and their fakes**

In `Qiling/tests/test_windows_arm64ec_exception_matrix.py`, make five changes.

1. In its own `_run_exception_matrix_staged`, make the same replacement as in
   Step 4, from `root = Path(private_run_root).resolve()` through
   `return QLWinSingleTest(closure).run(timeout=600)`.
2. In `TestExceptionMatrixCacheContract.test_staged_cache_children_use_bounded_separate_process_wrappers`,
   replace the fake

   ```python
           class FakeChild:
               def __init__(self, closure):
                   self.closure = closure
                   observed.append('new-child')

               def run(self, timeout=None):
                   assert timeout == 600
                   return self.closure()
   ```

   with

   ```python
           class FakeChild:
               def __init__(self, workload, *args, **kwargs):
                   self.workload = workload
                   self.args = args
                   self.kwargs = kwargs
                   observed.append('new-child')

               def run(self, timeout=None):
                   assert timeout == 600
                   return self.workload(*self.args, **self.kwargs)
   ```

3. In `TestExceptionMatrixPublicRunner.test_public_run_exception_matrix_case_stages_then_invokes_bounded_child`,
   change the fake's constructor and the call in its `run`:
   - `def __init__(self, thunk):` becomes `def __init__(self, workload, *args, **kwargs):`.
   - `observed['thunk'] = thunk` becomes `observed['thunk'] = (workload, args, kwargs)`.
   - In `run`, `return observed['thunk']()` becomes the two lines
     `workload, args, kwargs = observed['thunk']` and
     `return workload(*args, **kwargs)`.
4. In `TestExceptionMatrixPublicRunner.test_public_run_exception_matrix_case_preserves_original_child_failure_and_writes_parent_receipt`,
   make the same two constructor changes. Its `run` never calls the workload and
   stays unchanged.
5. In `test_public_runner_inline_child_reaches_actual_worker_constructor`,
   replace

   ```python
           class InlineChild:
               def __init__(self, closure):
                   self.closure = closure

               def run(self, timeout=None):
                   observed['child_runs'] += 1
                   observed['timeouts'].append(timeout)
                   return self.closure()
   ```

   with

   ```python
           class InlineChild:
               def __init__(self, workload, *args, **kwargs):
                   self.workload = workload
                   self.args = args
                   self.kwargs = kwargs

               def run(self, timeout=None):
                   observed['child_runs'] += 1
                   observed['timeouts'].append(timeout)
                   return self.workload(*self.args, **self.kwargs)
   ```

In `Qiling/tests/test_windows_arm64ec_exceptions.py`, make three changes.

1. In `test_exception_lifetime_spawn_probe_real_child_writes_handshake_identity_and_affinity`,
   `result = QLWinSingleTest(lambda: helper(root)).run(timeout=30)` becomes
   `result = QLWinSingleTest(helper, root).run(timeout=30)`. `helper` is the
   module-level `_exception_lifetime_spawn_probe`.
2. In `test_exception_lifetime_failure_probe_preserves_real_child_handshake_and_affinity`,
   `QLWinSingleTest(lambda: _exception_lifetime_failure_probe(root)).run(timeout=30)`
   becomes `QLWinSingleTest(_exception_lifetime_failure_probe, root).run(timeout=30)`.
3. In `test_public_run_exception_lifetime_case_stages_then_invokes_future_child_api`,
   replace the fake

   ```python
           class FakeChild:

               def __init__(self, test):
                   observed['test'] = test

               def run(self, timeout=None):
                   observed['timeout'] = timeout
                   return observed['test']()
   ```

   with

   ```python
           class FakeChild:

               def __init__(self, test, *args, **kwargs):
                   observed['test'] = (test, args, kwargs)

               def run(self, timeout=None):
                   observed['timeout'] = timeout
                   test, args, kwargs = observed['test']
                   return test(*args, **kwargs)
   ```

In `Qiling/tests/test_windows_arm64ec_integration.py`, in `_run_acceptance_node`,
replace

```python
    result = QLWinSingleTest(
        lambda: _run_staged_hybrid_case(identity, variant, staging_parent=staging_parent)).run(timeout=180)
```

with

```python
    result = QLWinSingleTest(
        _run_staged_hybrid_case, identity, variant, staging_parent=staging_parent).run(timeout=180)
```

In `Qiling/tests/test_windows_arm64ec_runtime.py`, make two changes.

1. In `TestHybridRuntimeAcceptance`, the three calls

   ```python
           result = test_pe.QLWinSingleTest(
               lambda: run_staged_runtime_case(identity)).run(timeout=RUNTIME_CHILD_TIMEOUT)
   ```

   each become

   ```python
           result = test_pe.QLWinSingleTest(
               run_staged_runtime_case, identity).run(timeout=RUNTIME_CHILD_TIMEOUT)
   ```

2. In both `fake_children` methods, of `TestHybridMixedCacheMatrix` and of
   `TestHybridRuntimeCacheMatrix`, the `FakeChild` takes and forwards the
   arguments.
   - `def __init__(self, test):` becomes `def __init__(self, test, *args, **kwargs):`.
   - After `self._test = test`, add `self._args = args` and `self._kwargs = kwargs`.
   - In `run`, `return self._test()` becomes `return self._test(*self._args, **self._kwargs)`.
   - The timeout assertions and the docstring stay as they are.

The `_QLWinSingleTestProxy` forwarders in `test_windows_arm64ec_exception_matrix.py`
and `test_windows_arm64ec_exceptions.py`, and `_no_real_child` in
`test_windows_arm64ec_runtime.py`, already forward any arguments. They stay
unchanged.

- [x] **Step 7: Name the guard in the docs**

In `docs/test-writing-practices.md`, after the sentence
`The arguments and the result must be picklable.` from Task 8 Step 7, add:

```markdown
A fast `domain_core` test in
[test_pytest_support.py](../Qiling/tests/test_pytest_support.py) rejects lambda
and nested-function workloads.
```

- [x] **Step 8: Run the guard and the contract nodes to verify they pass**

`$contractNodes` is the list from Step 3; define it again in a new session.

```powershell
$nodes = @(
    'tests/test_pytest_support.py::test_qlwinsingletest_children_receive_module_level_workloads',
    'tests/test_pytest_support.py::test_shared_pe_helpers_have_non_test_module_owners',
    'tests/test_pytest_markers.py::test_tracked_smoke_manifest_exactly_matches_native_fast_and_smoke_collection'
) + $contractNodes
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Node $nodes -Live -AllowUnisolated -FastWorkers logical
```

Expected: `Combined Release/deep outcome: passed`, with 1187 selected nodes,
including `test_timeout_cannot_count_as_success`.

If a node that failed in Step 3 for a reason other than this conversion still
fails, stop and report NEEDS_CONTEXT with its log. Such a reason is anything
other than a pickling error or a fake's signature. Do not change that test in
this task.

- [x] **Step 9: Commit**

```powershell
$qilingFiles = @(
    'tests/support/windows_arm64ec_exceptions.py',
    'tests/support/windows_arm64ec_runtime.py',
    'tests/test_windows_arm64_cpp.py',
    'tests/test_windows_arm64_cpp_exceptions.py',
    'tests/test_windows_arm64_dynamic_crt.py',
    'tests/test_windows_arm64ec_exception_matrix.py',
    'tests/test_windows_arm64ec_exceptions.py',
    'tests/test_windows_arm64ec_integration.py',
    'tests/test_windows_arm64ec_runtime.py',
    'tests/test_pytest_support.py',
    'tests/manifests/local-smoke.json'
)
git -C Qiling status --short
git -C Qiling add -- $qilingFiles
git -C Qiling commit -m "test: pass module-level workloads to every QLWinSingleTest child"
git add docs/test-writing-practices.md
git commit -m "docs: name the QLWinSingleTest workload guard"
git -C Qiling status --short
git status --short
```

Expected:
- Before the Qiling commit, the status lists exactly the 11 files in
  `$qilingFiles`.
- After both commits, there is no Qiling status output, and the parent status
  shows only ` M Qiling`.

---

### Task 10: Domain gate rerun and parent integration

**Files:**
- Modify: whatever files the Python 3.15 fixes require, in their owning package.
- Modify: the parent `Qiling` gitlink, and the `Unicorn` gitlink if Unicorn
  changed.

**Interfaces:**
- Consumes: every commit from Tasks 1 to 9.
- Produces: a parent commit that records the new submodule heads. Sub-project 2
  starts from it.

- [x] **Step 1: Rebuild both host configurations as the tasks do**

Run Task 6 Step 1 unchanged.

Expected: every line ends with `exit 0`. Both setups print
`Base interpreter psutil: <version>`, `r2libr: 5.7.4` and the
`... test dependencies verified.` line.

- [x] **Step 2: Run Smoke for `core` and `windows_pe` on both backends**

Run Task 6 Step 3 unchanged.

Expected: four runs, each printing `outcome: passed`. Smoke `core` selects 600
nodes: Task 6's 599 and the Task 9 guard. Smoke `windows_pe` selects 147.

- [x] **Step 3: Run Deep for `core` and `windows_pe` on both backends**

Run Task 6 Step 4 unchanged.

Expected: four runs, each printing `outcome: passed`. Deep `core` selects 792
nodes: Task 6's 791 and the Task 9 guard. Deep `windows_pe` selects 183.

- [x] **Step 4: Prove that `linux_arm64` and `linux_host` are empty**

A live run collects for real. pytest exits with 5 on the empty collection, so
the controller stops with `windows collection failed` before it selects
anything.

```powershell
foreach ($backend in 'Release', 'Debug') {
    foreach ($tier in 'smoke', 'deep') {
        foreach ($domain in 'linux_arm64', 'linux_host') {
            try {
                & .\.vscode\run-qiling-tests.ps1 -Backend $backend -Tier $tier -Domain $domain -Live -AllowUnisolated -FastWorkers logical
                "$backend $tier ${domain}: UNEXPECTED completion, exit $LASTEXITCODE"
            } catch {
                "$backend $tier ${domain}: $($_.Exception.Message)"
            }
        }
    }
}
```

Expected: eight runs that stop with `windows collection failed`. In each run's
evidence directory, `discovery\windows-collection.json` has `items: []` and
`discovery\windows-collection.status.json` has `exit: 5`. A domain with no
collected nodes cannot fail. Record the eight evidence directories in the task
report.

**When a run in Step 2 or Step 3 fails**, follow the failure handling of Task 6
Steps 3 and 4 unchanged: classify, fix with a RED test, rerun the node, then
rerun the step.

- [x] **Step 5: Commit the gitlinks**

Run Task 6 Step 5 unchanged.

Expected: as in Task 6 Step 5. The commit records the `Qiling` gitlink, and the
final status is clean.

---

## Scope Notes

- **Spec coverage:**

  | Spec section | Tasks |
  | --- | --- |
  | Toolchain discovery | 3 (builder), 4 (CMake wrapper), 5 (CTest runner) |
  | Unicorn build | 4, Steps 5 and 8, and 6, Step 1 |
  | Python 3.15 | 1 and 2. Fixes found by the domain runs go in 10 |
  | Documentation | 1, Step 3 and 4, Step 6 |
  | Testing | 2, 3, 4 and 5 |
  | Gate items 1 to 3 | 10, Steps 1 to 4, plus 5, Step 6 |
  | Gate item 4 | 5's fast contract test, which runs in every `core` Smoke |
  | Carried-over work | 1 |
  | Amendment 1, dill and `QLWinSingleTest` | 8 and 9 |
  | Amendments 2 and 3, psutil and r2libr | 7 |

- **Out of scope:**
  - Sub-project 2 owns:
    - the guest fixtures and the rootfs closures;
    - the VC runtime default in `.vscode/setup-windows-arm64-md.ps1`;
    - the retained runtime facts in `README.md` and
      `docs/windows-x64-arm64-support-matrix.md`.
  - Sub-project 3 owns the exception builders' `14.44.35207` pin and the tests'
    pinned Visual Studio 2022 `vcruntime140_1.dll`.
  - Historical documents under `docs/superpowers/` stay as they are.
  - Qiling's `multiprocess` dependency stays in its `pyproject.toml`. Upstream
    Qiling declares it, although no test imports it after Task 8.
  - Synthetic toolset directory names in harness tests, such as a temporary
    `VC/Tools/MSVC/14.44.35207`, describe no installation and stay as they are.
- **Self-containment:**
  - `Get-ValidatedToolsetDirectory` keeps its vswhere call inside its own body,
    so the exception builders' helper lists stay unchanged.
  - `run-unicorn-ctest.ps1` and `run-cmake.ps1` each carry their own query.
  - The fast contract test keeps the three queries identical.
- **Paused plan:** the final gitlink also records Qiling `ffdc7cf0`, the
  urwid-filter commit from the paused plan `2026-11-19-arm64ec-runtime-sample-sets`.
  That plan's pending parent gitlink step is therefore already satisfied. Its
  Smoke verification still runs when it resumes after sub-project 3.
- **Names used across tasks:**
  - `INTERACTIVE_REPORT_UNAVAILABLE`
  - `_VSWHERE_QUERY`
  - `_VSWHERE_SELECTION`
  - `_TOOLSET_COMPONENTS`
  - `_CMAKE_COMPONENT`
  - `_powershell_literal`
  - `_vswhere`
  - `_visual_studio_2026_installations`
  - `_environment_without_visual_studio`
  - `_discover_builder_toolset`
  - `_visual_studio_2026_tool`
  - `.vscode/run-cmake.ps1`
  - `QLWinSingleTest(test, /, *args, **kwargs)`
  - `runtime_child_call(out_path, error_path, workload, /, *args, **kwargs)`
  - `_qlwinsingletest_workload_offenders`
  - `test_qlwinsingletest_children_receive_module_level_workloads`
  - `$controllerNodes` (Task 7) and `$contractNodes` (Task 9)
