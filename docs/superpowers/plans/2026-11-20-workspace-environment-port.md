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
| `.vscode/setup.ps1` | Python environment | `py -3.15` (carried over). |
| `README.md` | Workspace guide | Python 3.15 and Visual Studio 2026 prerequisites. |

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

- [ ] **Step 1: Limit python-fx to Python below 3.15**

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

- [ ] **Step 2: Regenerate the lock file with Poetry 2.5.1**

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

- [ ] **Step 3: Name both skipped packages in the README**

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

- [ ] **Step 4: Install and verify the environment on both backends**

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

- [ ] **Step 5: Prove that the test harness runs on Python 3.15**

```powershell
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier smoke -Node @('tests/test_cpu_models.py::test_x86_cpu_models') -Live -AllowUnisolated -FastWorkers logical
```

Expected: `Combined Release/smoke outcome: passed`.

If the harness itself fails on Python 3.15, follow
superpowers:systematic-debugging. The failing run is the RED evidence. Fix the
cause in the package that owns it, rerun this step, and commit each fix
separately in that package with a `fix:` message that names Python 3.15.

- [ ] **Step 6: Commit**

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

- [ ] **Step 1: Write the failing test**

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

- [ ] **Step 2: Add the Smoke entry**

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

- [ ] **Step 3: Run the test to verify it fails**

```powershell
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Node @('tests/test_qltool.py::test_qltui_runs_without_python_fx_and_explains_the_missing_viewer') -Live -AllowUnisolated -FastWorkers logical
```

Expected: `outcome: failed`. The log shows
`ModuleNotFoundError: import of pyfx halted; None in sys.modules`, raised by
the module-level `from pyfx import PyfxApp` in `qltui.py`.
`ModuleNotFoundError` is a subclass of `ImportError`.

- [ ] **Step 4: Import the viewer lazily**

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

- [ ] **Step 5: Run the new test and every existing qltui import to verify they pass**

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

- [ ] **Step 6: Commit**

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

- [ ] **Step 1: Write the failing tests**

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

- [ ] **Step 2: Run the tests to verify they fail**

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

- [ ] **Step 3: Discover installations with vswhere**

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

- [ ] **Step 4: Run the tests to verify they pass**

Rerun the Step 2 command.

Expected: `Combined Release/deep outcome: passed`.

- [ ] **Step 5: Check that an exception builder inherits the discovery**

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

- [ ] **Step 6: Commit**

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

- [ ] **Step 1: Write the failing tests**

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

- [ ] **Step 2: Add the Smoke entry**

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

- [ ] **Step 3: Run the tests to verify they fail**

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

- [ ] **Step 4: Create the wrapper**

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

- [ ] **Step 5: Route the five CMake tasks through the wrapper**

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

- [ ] **Step 6: Replace the Visual Studio prerequisite in the README**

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

- [ ] **Step 7: Run the tests to verify they pass**

Rerun the Step 3 command, with this node added to `$nodes`:
`tests/test_pytest_markers.py::test_tracked_smoke_manifest_exactly_matches_native_fast_and_smoke_collection`.

Expected: `Combined Release/deep outcome: passed`.

- [ ] **Step 8: Migrate the build tree to the Visual Studio 2026 generator**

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

- [ ] **Step 9: Verify Qiling against the rebuilt backends**

```powershell
pwsh -NoProfile -File .vscode\setup.ps1 -Configuration Release
"setup release exit $LASTEXITCODE"
pwsh -NoProfile -File .vscode\setup.ps1 -Configuration Debug
"setup debug exit $LASTEXITCODE"
```

Expected: both runs print the `... test dependencies verified.` line and exit 0.

- [ ] **Step 10: Commit**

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

- [ ] **Step 1: Write the failing tests**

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

- [ ] **Step 2: Add the Smoke entry**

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

- [ ] **Step 3: Run the tests to verify they fail**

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

- [ ] **Step 4: Find CTest with vswhere**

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

- [ ] **Step 5: Run the new and the existing CTest runner tests to verify they pass**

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

- [ ] **Step 6: Run the Unicorn native and Python tests on both backends**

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

- [ ] **Step 7: Commit**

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

**Files:**
- Modify: whatever files the Python 3.15 fixes require, in their owning package.
- Modify: the parent `Qiling` gitlink, and the `Unicorn` gitlink if Unicorn
  changed.

**Interfaces:**
- Consumes: every commit from Tasks 1 to 5.
- Produces: a parent commit that records the new submodule heads. Sub-project 2
  starts from it.

- [ ] **Step 1: Rebuild both host configurations as the tasks do**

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

- [ ] **Step 2: Plan each domain and tier**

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

- [ ] **Step 3: Run Smoke for every non-empty domain on both backends**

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

- [ ] **Step 4: Run Deep for every non-empty domain on both backends**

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

- [ ] **Step 5: Commit the gitlinks**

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

## Scope Notes

- **Spec coverage:**

  | Spec section | Tasks |
  | --- | --- |
  | Toolchain discovery | 3 (builder), 4 (CMake wrapper), 5 (CTest runner) |
  | Unicorn build | 4, Steps 5 and 8, and 6, Step 1 |
  | Python 3.15 | 1 and 2. Fixes found by the domain runs go in 6 |
  | Documentation | 1, Step 3 and 4, Step 6 |
  | Testing | 2, 3, 4 and 5 |
  | Gate items 1 to 3 | 6, Steps 1, 3 and 4, plus 5, Step 6 |
  | Gate item 4 | 5's fast contract test, which runs in every `core` Smoke |
  | Carried-over work | 1 |

- **Out of scope:**
  - Sub-project 2 owns:
    - the guest fixtures and the rootfs closures;
    - the VC runtime default in `.vscode/setup-windows-arm64-md.ps1`;
    - the retained runtime facts in `README.md` and
      `docs/windows-x64-arm64-support-matrix.md`.
  - Sub-project 3 owns the exception builders' `14.44.35207` pin and the tests'
    pinned Visual Studio 2022 `vcruntime140_1.dll`.
  - Historical documents under `docs/superpowers/` stay as they are.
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
