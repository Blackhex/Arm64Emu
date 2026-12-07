# Canonical Fixtures on MSVC 14.52 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Rebuild the canonical Windows ARM64 and ARM64EC guest fixtures and
their rootfs closures with MSVC 14.52 and its VC runtime, and make their five
test domains pass on that baseline with no Visual Studio 2022 dependency.

**Architecture:**
- The closure setup script finds the ARM64 VC runtime redistributable through
  vswhere instead of a Visual Studio 2022 default.
- The existing builders and setup script then rebuild every fixture in place.
  The static ARM64 rootfs is only verified.
- Tests that model old toolchains move to the Build Tools 2026 layout. The
  sub-project 1 contract test also scans the fixture tooling and tests for
  retired toolchain names.

**Tech Stack:**
- PowerShell 7 and vswhere 3.1.7.
- Visual Studio Build Tools 2026 18.12: MSVC 14.52.37025, Windows SDK
  10.0.28000.0 and `Microsoft.VC145.CRT` 14.52.37029.0.
- Python 3.15.2, and pytest run through
  [run-qiling-tests.ps1](../../../.vscode/run-qiling-tests.ps1).

**Spec:** [Canonical fixtures on MSVC 14.52](../specs/2026-11-20-canonical-fixtures-msvc-14-52-design.md).

## Global Constraints

- **Compiler baseline:** MSVC 14.52.37025 from Visual Studio Build Tools 2026,
  with the newest installed Windows SDK (10.0.28000.0). No SDK version is
  pinned. Visual Studio 2022 is not supported.
- **Locating Visual Studio:**
  - Every consumer uses vswhere from
    `%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe` with the
    selection `-products '*' -version '[18.0,)'`.
  - Each consumer runs its own query. There is no shared helper script.
- **VC runtime source:**
  - The default ARM64 redistributable of the Build Tools 2026 installation
    that vswhere reports. An explicit `-VcRuntimeDirectory` wins.
  - The ARM64EC runtime sample set takes a VC runtime only from explicit input.
- **Tests:**
  - A test that depends on Visual Studio 2022 is ported or removed.
  - This work adds no skips, `xfail` markers or tolerated failures. The two
    existing QL-WCHAR-HOST-WIDTH markers on `tests/test_struct.py::test_wchar[windows]`
    and `test_wchar_array[windows]` stay; `core` runs report them as skipped.
  - Removing, skipping or weakening a test is a stop condition.
- **Fixtures:**
  - The canonical fixtures are `build/guests/*` and
    `Qiling/examples/rootfs/{arm64_windows,arm64_windows_md,arm64_windows_cpp,arm64ec_windows,arm64ec_windows_runtime}`.
    They change only in Task 4, and only through the commands listed there.
  - Never run `Setup/Windows ARM64 rootfs` or its collector command. Its
    Windows media inputs no longer exist.
  - Do not run VS Code tasks that build, set up or verify guests, because they
    chain extra builds. Call the scripts directly.
  - `build/fixture-archive-msvc14.44/` is read-only.
  - The Windows DLL and registry hive identities in the closures must not
    change.
- **Python 3.15 incompatibilities:** fix them in the package that owns them,
  with a RED test first.
- **Git:**
  - Commits are local; do not push. Do not create Git worktrees.
  - Update the parent `Qiling` gitlink after the Qiling commits.
  - No executables or Microsoft DLLs in git. The fixtures are ignored by git.
- **Running tests:**
  - Run Qiling tests only through `.vscode/run-qiling-tests.ps1` with
    `-Live -AllowUnisolated -FastWorkers logical`.
  - Run from a PowerShell 7 session whose working directory is
    `C:\Projekty\Arm64Emu`. First run
    `$env:PATH = 'C:\Users\Blackhex\AppData\Local\Programs\PowerShell\7;' + $env:PATH`.
  - Pass node lists with the call operator,
    `& .\.vscode\run-qiling-tests.ps1 ... -Node $nodes`. Do not use
    `pwsh -File`, which cannot bind arrays.
  - The controller takes one `-Domain` per run.
- **Manifests:**
  - Only new `fast` nodes get entries in
    `Qiling/tests/manifests/local-smoke.json`. This plan adds none: the new
    tests start PowerShell, so they are `host_tool` tests.
  - Do not edit `Qiling/tests/manifests/measurements.json`.
- **Stop conditions.** Stop and report NEEDS_CONTEXT when any of these happens:
  - The rebuild would change a Windows DLL or registry hive identity in a
    closure.
  - vswhere reports no Build Tools 2026 instance with the ARM64 VC runtime
    redistributable.
  - A test can pass only by being removed, skipped or weakened.
  - An emulator gap needs a design decision beyond a focused fix.
  - The archive no longer matches its `SHA256SUMS.txt`.
  - A failure is neither a Python 3.15 problem nor caused by the 14.44 fixtures
    or the missing Visual Studio 2022 redistributable.
  - A pre-check node fails with a pickling error.

---

## Prerequisites

- **Repositories:**
  - The parent repository is at the commit that adds this plan.
  - Qiling is at `fa8ea4f2` and Unicorn is at `4c3596a6`.
  - All three working trees are clean.
- **Built backends:** `build/Release/unicorn.dll` and `build/Debug/unicorn.dll`
  exist. Sub-project 1 built them.
- **Python:** `.venv` runs Python 3.15.2, with Qiling installed editable with
  `[test,RE]`.
- **Build Tools 2026:** installed. It has
  `C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools\VC\Redist\MSVC\14.52.37025\arm64\Microsoft.VC145.CRT`.
- **Fixtures:**
  - The canonical fixtures are the MSVC 14.44 builds that
    `build/fixture-archive-msvc14.44/` archives. Task 1 Step 1 proves this.
  - `build/windows11-arm64-23h2-ucrt/ucrtbase.dll`, the pinned UCRT, exists.
- **Line numbers:** they refer to parent `87108d0` and Qiling `fa8ea4f2`. Find
  each insertion point by its quoted anchor text.

## Reading Test Results

- **Controller output:** the controller prints
  `Combined <Backend>/<tier> outcome: passed` or `failed`, followed by
  `; evidence: <directory>`. It exits 0 or 1.
- **Receipts:**
  - Confirm the outcome in `<evidence>\combined.json`.
  - Per-node outcomes are in `<evidence>\windows\lane.json`, in `nodes[]`,
    each with `node_id` and `outcome`. The same file has the collected,
    executed, failed and skipped counts.
- **Where pytest output is:**
  - Most output is in `<evidence>\windows.stdout.log`.
  - Output of fast nodes is in
    `<evidence>\windows\attempts\<id>\process-logs\*.stdout.log`.
- **Fail-fast:** the controller stops after a failing fast wave. In that case
  the heavy phase of that run did not execute.
- **Expected results:**
  - A RED step expects `failed`, with the named failure in those logs. A GREEN
    step expects `passed`.
  - Plain PowerShell steps print an explicit `... exit <code>` line. Expect
    `exit 0` unless the step says otherwise.

## File Structure

| File | Responsibility | Change |
| --- | --- | --- |
| `.vscode/setup-windows-arm64-md.ps1` | Closure setup | Remove the Visual Studio 2022 default. Add `Get-VisualStudioInstallationPath` and `Get-DefaultVcRuntimeDirectory`. Look up the VC runtime before any fixture read. Protect the VC runtime directory as a source (Task 2). |
| `Qiling/tests/test_pytest_workspace.py` | Workspace tooling tests | Lookup tests, the contract's new consumer and retired-name scan (Tasks 2 and 3), and a fake toolset moved to 14.52 (Task 3). |
| `Qiling/tests/test_pytest_lane.py` | Lane tests | Fake Build Tools 2026 trees (Task 3). |
| `Qiling/tests/test_windows_arm64ec_integration.py` | ARM64EC foundation tests | A fake 14.52 toolset in the reuse fingerprint (Task 3). |
| `Qiling/examples/src/windows/except/README` | C++ sample notes | Build with Build Tools 2026 (Task 3). |
| `README.md` | Workspace guide | Fixture warning and retained runtime facts (Task 6). |
| `docs/windows-x64-arm64-support-matrix.md` | Support matrix | Retained runtime facts and the exception-row note (Task 6). |
| Canonical fixtures (ignored by git) | `build/guests/*` and four rootfs closures | Rebuilt in Task 4. |

---

### Task 1: Pre-check and baseline on the MSVC 14.44 fixtures

**Files:**
- Modify: none, unless Step 5 fixes a Python 3.15 problem in its owning module
  and test.

**Interfaces:**
- Consumes: the sub-project 1 state.
- Produces a report that Tasks 4 and 5 rely on. It contains:
  - the archive comparison result;
  - the pre-check outcome of every node on both backends, with evidence
    directories;
  - the pre-check nodes deferred to Task 4, each with its reason;
  - the Release baseline of each domain: outcome, evidence directory, counts,
    failing node IDs and the classification of each failure.

- [ ] **Step 1: Confirm the starting state** — status unverified

```powershell
$env:PATH = 'C:\Users\Blackhex\AppData\Local\Programs\PowerShell\7;' + $env:PATH
Set-Location C:\Projekty\Arm64Emu
git log --oneline -1; git status --short
git -C Qiling log --oneline -1; git -C Qiling status --short
git -C Unicorn log --oneline -1; git -C Unicorn status --short
$archive = 'build/fixture-archive-msvc14.44'
$entries = 0
$different = [System.Collections.Generic.List[string]]::new()
foreach ($line in Get-Content -LiteralPath "$archive/SHA256SUMS.txt") {
    $hash, $relative = $line -split '  ', 2
    $entries++
    $canonical = if ($relative.StartsWith('guests/')) { Join-Path 'build' $relative } else { Join-Path 'Qiling/examples' $relative }
    if (-not (Test-Path -LiteralPath $canonical -PathType Leaf) -or
        (Get-FileHash -LiteralPath $canonical -Algorithm SHA256).Hash -ine $hash) { $different.Add($relative) }
}
"archive entries $entries; canonical files that differ: $($different.Count)"
$different | Select-Object -First 20
```

Expected:
- Qiling is at `fa8ea4f2` and Unicorn at `4c3596a6`, and all three statuses are
  empty.
- The last line is `archive entries 3442; canonical files that differ: 0`.

Any differing file is a stop condition, because then the 14.44 fixtures are not
intact.

- [x] **Step 2: Run the pre-check nodes on both backends**

Each node starts a real `QLWinSingleTest` child for one converted workload:

| Node | Workload |
| --- | --- |
| `TestNativeCrtPolicy::test_real_initialize_onexit_table_runs_natively_on_a72` | `_run_real_initialize_onexit_table` |
| `TestNativeCrtInitialization::test_timeout_cannot_count_as_success` | `_run_initializer_timeout_case` |
| `TestDynamicAcceptance::test_cold_and_warm_native_crt[md-c-hello]` | `run_dynamic_case` |
| `TestCppCoreAcceptance::test_core_matrix[md-hello]` | `run_cpp_case` |
| `TestCppExceptions::test_runner_teardown_audit[valid]` | `_check_runner_teardown` |
| `TestCppCache::test_cache_matrix[MD-exceptions-o2-warm]` | `run_cpp_case`, cold then warm |
| `TestHybridAcceptance::test_baseline_mixed_arrangements[mixed-image]` | `_run_staged_hybrid_case` |
| `TestHybridRuntimeAcceptance::test_c_hello_uncached[MD/c-hello]` | `run_staged_runtime_case` |
| `TestHybridRuntimeCacheMatrix::test_all_runtime_identities_cold_and_warm[MD/c-hello]` | `runtime_child_call`, through `run_runtime_cache_pair` |
| `TestHybridMixedCacheMatrix::test_mixed_arrangements_all_cache_modes[mixed-image]` | `runtime_child_call`, through `run_mixed_cache_matrix` |

```powershell
$precheck = @(
    'tests/test_windows_arm64_dynamic_crt.py::TestNativeCrtPolicy::test_real_initialize_onexit_table_runs_natively_on_a72',
    'tests/test_windows_arm64_dynamic_crt.py::TestNativeCrtInitialization::test_timeout_cannot_count_as_success',
    'tests/test_windows_arm64_dynamic_crt.py::TestDynamicAcceptance::test_cold_and_warm_native_crt[md-c-hello]',
    'tests/test_windows_arm64_cpp.py::TestCppCoreAcceptance::test_core_matrix[md-hello]',
    'tests/test_windows_arm64_cpp_exceptions.py::TestCppExceptions::test_runner_teardown_audit[valid]',
    'tests/test_windows_arm64_cpp_exceptions.py::TestCppCache::test_cache_matrix[MD-exceptions-o2-warm]',
    'tests/test_windows_arm64ec_integration.py::TestHybridAcceptance::test_baseline_mixed_arrangements[mixed-image]',
    'tests/test_windows_arm64ec_runtime.py::TestHybridRuntimeAcceptance::test_c_hello_uncached[MD/c-hello]',
    'tests/test_windows_arm64ec_runtime.py::TestHybridRuntimeCacheMatrix::test_all_runtime_identities_cold_and_warm[MD/c-hello]',
    'tests/test_windows_arm64ec_runtime.py::TestHybridMixedCacheMatrix::test_mixed_arrangements_all_cache_modes[mixed-image]'
)
foreach ($backend in 'Release', 'Debug') {
    & .\.vscode\run-qiling-tests.ps1 -Backend $backend -Tier deep -Node $precheck -Live -AllowUnisolated -FastWorkers logical
}
```

Expected: both runs print `outcome: passed`.

If a run fails, read each failed node's outcome in `lane.json` and its log:
- **Pickling error** (`PicklingError`, `Can't pickle` or `Can't get local
  object`): this is a stop condition.
- **Caused by the 14.44 fixtures or the missing Visual Studio 2022
  redistributable**, for example an ARM64EC build fingerprint that names the
  14.44 toolset: record the node as deferred to Task 4 Step 6.
- **Anything else:** stop and report NEEDS_CONTEXT.

Then rerun the nodes that are not deferred, on both backends, until each passes.
The report needs a passing receipt for every node that is not deferred.

- [ ] **Step 3: Run the Release baseline** — status unverified

```powershell
foreach ($domain in 'windows_arm64_c_mt', 'windows_arm64_c_md', 'arm64ec_foundation', 'arm64ec_runtime') {
    & .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Domain $domain -Live -AllowUnisolated -FastWorkers logical
}
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier certification -Domain windows_arm64_cpp -Live -AllowUnisolated -FastWorkers logical
```

Certification includes all of Deep, so `windows_arm64_cpp` runs only
Certification.

Expected: any outcome. Record for each domain:
- the outcome and the evidence directory;
- the collected, executed, failed and skipped counts from `lane.json`;
- the failing node IDs;
- whether the heavy phase ran.

- [ ] **Step 4: Classify each baseline failure** — status unverified

Read each failing node's traceback, then put the failure in one of three
classes:

1. **Expected RED.** The 14.44 fixtures or the missing Visual Studio 2022
   redistributable cause it. Typical cases:
   - an ARM64EC build fingerprint or reuse key names the 14.44 toolset;
   - a controller fixture preparation step, such as `build:arm64ec_windows`,
     fails for that reason before any test runs;
   - a C/MD or C++ setup test cannot install `vcruntime140.dll`, because the
     setup default points at the Visual Studio 2022 redistributable.

   Record it. Tasks 2 to 4 must turn these green.
2. **Python 3.15.** A removed API or a changed default causes it. Fix it in
   Step 5.
3. **Anything else**, or a failure you cannot place: stop and report
   NEEDS_CONTEXT.

- [x] **Step 5: Fix the Python 3.15 failures**

Skip this step when Step 4 found none. For each failure, follow
superpowers:test-driven-development and superpowers:systematic-debugging:

1. Write a focused RED test in the package that owns the code. A failing node
   that already reproduces only this failure can serve as the RED test.
2. Fix the cause.
3. Rerun the node with `-Node` on both backends.
4. Commit the test and the fix together. Use a `fix:` message that names
   Python 3.15.

Stop with NEEDS_CONTEXT if a fix needs a new dependency or a policy decision.

- [ ] **Step 6: Write the report** — status unverified

Include:
- the Step 1 output;
- the pre-check receipts;
- the deferred nodes and the reason for each;
- a baseline table with one row per domain;
- the classification of each failure;
- any fix commits.

---

### Task 2: VC runtime lookup in the fixture setup script

**Files:**
- Modify `.vscode/setup-windows-arm64-md.ps1`:
  - the `param` block, line 5;
  - two new functions after `Assert-MicrosoftSignature`, which ends at line 29;
  - the lookup call after the ARM64EC foundation override check, line 182;
  - the protected roots, line 229.
- Modify `Qiling/tests/test_pytest_workspace.py`:
  - a constant after `_CMAKE_COMPONENT`, line 1470;
  - the contract test, lines 1627 to 1651;
  - new helpers and tests after the contract test.

**Interfaces:**
- Consumes: nothing from earlier tasks.
- Produces two new functions in the setup script, which tests load by name.
  - `Get-VisualStudioInstallationPath`:
    - Takes no parameters.
    - Returns the installation paths of Visual Studio 2026 or newer that
      vswhere reports, as `[string[]]`.
    - If vswhere is missing, it throws:
      `vswhere.exe was not found at <path>. Install Visual Studio Build Tools 2026 or pass -VcRuntimeDirectory.`
    - If vswhere fails, it throws `vswhere.exe failed with exit code <n>.`
  - `Get-DefaultVcRuntimeDirectory`:
    - Takes no parameters.
    - Returns a `[string]`: the full path of the single
      `VC\Redist\MSVC\<default version>\arm64\Microsoft.VC*.CRT` directory that
      contains `vcruntime140.dll`. If several installations qualify, it takes
      the highest redistributable version.
    - If none qualifies, it throws
      `No ARM64 VC runtime redistributable was found in a Visual Studio 2026 installation. Install Visual Studio Build Tools 2026 with Microsoft.VisualStudio.Component.VC.Tools.ARM64 or pass -VcRuntimeDirectory.`
- Setup behaviour after this task:
  - A non-verify C/MD or C++ run without `-VcRuntimeDirectory` calls
    `Get-DefaultVcRuntimeDirectory` before it reads any fixture file.
  - C/MD and C++ runs protect `$VcRuntimeDirectory`, whether it was looked up
    or passed in, as a source the destination must not overlap.
- What Task 4 relies on: the regenerated `arm64_windows_md` manifest records the
  source of `vcruntime140.dll` inside the looked-up directory.

- [x] **Step 1: Write the failing tests**

In `Qiling/tests/test_pytest_workspace.py`, find this anchor:

```python
_CMAKE_COMPONENT = "Microsoft.VisualStudio.Component.VC.CMake.Project"
```

Add these lines after it:

```python
_SETUP_SCRIPT = Path(".vscode") / "setup-windows-arm64-md.ps1"
_LOOKUP_ERROR_PARTS = ("Visual Studio Build Tools 2026", "-VcRuntimeDirectory")
```

Next, find the end of
`test_visual_studio_consumers_share_one_vswhere_query_and_name_no_older_visual_studio`:

```python
    for name, text in environment.items():
        for retired in ("2022", "14.44", "Community", "Visual Studio 17"):
            assert retired not in text, f"{name} still names {retired}"
```

Add these helpers and tests after it, separated by two blank lines:

```python
def _fake_build_tools(root: Path, redist_version: str | None = "14.52.37025", *,
                      runtime: str | None = "Microsoft.VC145.CRT") -> Path:
    """A synthetic Build Tools 2026 installation; nothing in it is executed or loaded."""
    installation = root / "Microsoft Visual Studio" / "18" / "BuildTools"
    build = installation / "VC" / "Auxiliary" / "Build"
    build.mkdir(parents=True)
    if redist_version is not None:
        (build / "Microsoft.VCRedistVersion.default.txt").write_text(redist_version + "\r\n", encoding="utf-8")
        if runtime is not None:
            directory = installation / "VC" / "Redist" / "MSVC" / redist_version / "arm64" / runtime
            directory.mkdir(parents=True)
            (directory / "vcruntime140.dll").write_bytes(b"synthetic runtime; never loaded")
    return installation


def _vc_runtime_lookup(tmp_path: Path, installations: list[Path] | None = None,
                       environment: dict[str, str] | None = None) -> dict[str, object]:
    """Run the setup script's VC runtime lookup; given installations replace the vswhere query."""
    setup = _workspace_root() / _SETUP_SCRIPT
    result_path = tmp_path / "vc-runtime.json"
    replacement = ""
    if installations is not None:
        listed = ", ".join(f"'{_powershell_literal(path)}'" for path in installations)
        replacement = f"function Get-VisualStudioInstallationPath {{ return @({listed}) }}"
    command = f"""
$ErrorActionPreference = 'Stop'
$tokens = $null; $errors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile('{_powershell_literal(setup)}', [ref]$tokens, [ref]$errors)
if ($errors.Count) {{ throw $errors[0] }}
foreach ($name in @('Get-VisualStudioInstallationPath', 'Get-DefaultVcRuntimeDirectory')) {{
    $function = $ast.FindAll({{ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }}, $true) |
        Where-Object Name -eq $name
    if (-not $function) {{ throw "Missing setup helper $name" }}
    Invoke-Expression $function.Extent.Text
}}
{replacement}
try {{
    $directory = Get-DefaultVcRuntimeDirectory
    $result = [ordered]@{{ directory = $directory; error = $null }}
}} catch {{
    $result = [ordered]@{{ directory = $null; error = $_.Exception.Message }}
}}
$result | ConvertTo-Json | Set-Content -LiteralPath '{_powershell_literal(result_path)}' -Encoding utf8
"""
    completed = subprocess.run(
        ["pwsh", "-NoProfile", "-Command", command],
        capture_output=True, text=True, timeout=120, env=environment, check=False,
    )
    assert completed.returncode == 0, completed.stderr or completed.stdout
    return json.loads(result_path.read_text(encoding="utf-8-sig"))


def _staged_setup_script(tmp_path: Path) -> Path:
    script = tmp_path / "workspace" / ".vscode" / "setup-windows-arm64-md.ps1"
    script.parent.mkdir(parents=True)
    shutil.copyfile(_workspace_root() / _SETUP_SCRIPT, script)
    return script


def _run_staged_setup(script: Path, parameters: str, environment: dict[str, str]) -> subprocess.CompletedProcess:
    # Catch the error so its message reaches stderr unwrapped by the console width.
    command = (f"try {{ & '{_powershell_literal(script)}' {parameters} }} "
               "catch { [Console]::Error.WriteLine($_.Exception.Message); exit 1 }")
    return subprocess.run(
        ["pwsh", "-NoProfile", "-Command", command],
        capture_output=True, text=True, timeout=120, env=environment, check=False,
    )


def _file_bytes(root: Path) -> dict[str, bytes]:
    return {str(path.relative_to(root)): path.read_bytes() for path in sorted(root.rglob("*")) if path.is_file()}


@pytest.mark.host_tool
def test_setup_vc_runtime_lookup_finds_the_visual_studio_2026_arm64_redistributable(tmp_path: Path):
    installations = _visual_studio_2026_installations()
    assert installations, "vswhere reports no Visual Studio 2026 installation"

    lookup = _vc_runtime_lookup(tmp_path)

    assert lookup["error"] is None, lookup["error"]
    directory = Path(lookup["directory"])
    assert directory.parent.name == "arm64" and directory.name.startswith("Microsoft.VC")
    assert (directory / "vcruntime140.dll").is_file()
    assert any(directory.is_relative_to(installation / "VC" / "Redist" / "MSVC") for installation in installations)


@pytest.mark.host_tool
def test_setup_vc_runtime_lookup_selects_the_default_arm64_redistributable(tmp_path: Path):
    installation = _fake_build_tools(tmp_path / "tools")

    lookup = _vc_runtime_lookup(tmp_path, [installation])

    assert lookup["error"] is None, lookup["error"]
    expected = installation / "VC" / "Redist" / "MSVC" / "14.52.37025" / "arm64" / "Microsoft.VC145.CRT"
    assert Path(lookup["directory"]).samefile(expected)


@pytest.mark.host_tool
def test_setup_vc_runtime_lookup_prefers_the_highest_redistributable_version(tmp_path: Path):
    newer = _fake_build_tools(tmp_path / "newer", "14.52.37025")
    older = _fake_build_tools(tmp_path / "older", "14.50.35717")
    expected = newer / "VC" / "Redist" / "MSVC" / "14.52.37025" / "arm64" / "Microsoft.VC145.CRT"

    for order in ([older, newer], [newer, older]):
        lookup = _vc_runtime_lookup(tmp_path, order)

        assert lookup["error"] is None, lookup["error"]
        assert Path(lookup["directory"]).samefile(expected)


@pytest.mark.host_tool
@pytest.mark.parametrize("missing", ("vswhere", "version-file", "crt-directory"))
def test_setup_vc_runtime_lookup_names_build_tools_and_the_override_when_a_piece_is_missing(
        tmp_path: Path, missing: str):
    if missing == "vswhere":
        lookup = _vc_runtime_lookup(tmp_path, environment=_environment_without_visual_studio(tmp_path))
    elif missing == "version-file":
        lookup = _vc_runtime_lookup(tmp_path, [_fake_build_tools(tmp_path / "tools", None)])
    else:
        lookup = _vc_runtime_lookup(tmp_path, [_fake_build_tools(tmp_path / "tools", runtime=None)])

    assert lookup["directory"] is None
    for part in _LOOKUP_ERROR_PARTS:
        assert part in lookup["error"], lookup["error"]
    if missing == "vswhere":
        assert "vswhere.exe was not found" in lookup["error"]


@pytest.mark.host_tool
@pytest.mark.expected_child_exit_codes(1)
def test_setup_uses_an_explicit_vc_runtime_directory_without_running_vswhere(tmp_path: Path):
    script = _staged_setup_script(tmp_path)
    runtime = tmp_path / "explicit runtime"
    runtime.mkdir()
    destination = tmp_path / "destination"

    completed = _run_staged_setup(
        script,
        f"-VcRuntimeDirectory '{_powershell_literal(runtime)}' -Rootfs '{_powershell_literal(destination)}'",
        _environment_without_visual_studio(tmp_path))

    output = completed.stdout + completed.stderr
    assert completed.returncode == 1, output
    assert "vswhere" not in output
    assert not destination.exists()


@pytest.mark.host_tool
@pytest.mark.expected_child_exit_codes(1)
@pytest.mark.parametrize("sample_set", ("C", "Cpp"))
def test_setup_vc_runtime_lookup_failure_leaves_the_destination_untouched(tmp_path: Path, sample_set: str):
    script = _staged_setup_script(tmp_path)
    destination = tmp_path / "destination"
    (destination / "Windows" / "System32").mkdir(parents=True)
    (destination / "Windows" / "System32" / "keep.dll").write_bytes(b"existing destination content")
    (destination / "windows-manifest.json").write_text("{}", encoding="utf-8")
    before = _file_bytes(destination)

    completed = _run_staged_setup(
        script, f"-SampleSet {sample_set} -Rootfs '{_powershell_literal(destination)}' -Overwrite",
        _environment_without_visual_studio(tmp_path))

    output = completed.stdout + completed.stderr
    assert completed.returncode == 1, output
    assert "vswhere.exe was not found" in output
    for part in _LOOKUP_ERROR_PARTS:
        assert part in output
    assert _file_bytes(destination) == before


@pytest.mark.host_tool
@pytest.mark.expected_child_exit_codes(1)
def test_setup_refuses_a_destination_inside_the_vc_runtime_directory(tmp_path: Path):
    script = _staged_setup_script(tmp_path)
    runtime = tmp_path / "runtime"
    runtime.mkdir()
    destination = runtime / "destination"

    completed = _run_staged_setup(
        script,
        f"-VcRuntimeDirectory '{_powershell_literal(runtime)}' -Rootfs '{_powershell_literal(destination)}'",
        _environment_without_visual_studio(tmp_path))

    output = completed.stdout + completed.stderr
    assert completed.returncode == 1, output
    assert "Dynamic output must not overlap the static fixture." in output
    assert not destination.exists()
```

The protected-source test passes the directory explicitly, because the
looked-up directory is a real Program Files path. The script protects the same
`$VcRuntimeDirectory` variable either way. The C sample set reports every
overlap with its existing message.

- [x] **Step 2: Add the setup script to the contract test**

In the same contract test, find this text:

```python
    builder = (root / ".vscode" / "build-windows-arm64.ps1").read_text(encoding="utf-8-sig")
    start = builder.index("function Get-ValidatedToolsetDirectory {")
    consumers = {
        "Get-ValidatedToolsetDirectory": builder[start:builder.index("\nfunction ", start)],
```

Replace it with:

```python
    builder = (root / ".vscode" / "build-windows-arm64.ps1").read_text(encoding="utf-8-sig")
    start = builder.index("function Get-ValidatedToolsetDirectory {")
    setup = (root / _SETUP_SCRIPT).read_text(encoding="utf-8-sig")
    setup_start = setup.index("function Get-VisualStudioInstallationPath {")
    consumers = {
        "Get-ValidatedToolsetDirectory": builder[start:builder.index("\nfunction ", start)],
        "Get-VisualStudioInstallationPath": setup[setup_start:setup.index("\nfunction ", setup_start)],
```

Then find this text:

```python
        "setup.ps1": (root / ".vscode" / "setup.ps1").read_text(encoding="utf-8-sig"),
        "README prerequisites": readme[readme.index("## Prerequisites"):readme.index("## Tasks")],
    }
    for name, text in environment.items():
        for retired in ("2022", "14.44", "Community", "Visual Studio 17"):
```

Replace it with:

```python
        "setup.ps1": (root / ".vscode" / "setup.ps1").read_text(encoding="utf-8-sig"),
        "setup-windows-arm64-md.ps1": setup,
        "README prerequisites": readme[readme.index("## Prerequisites"):readme.index("## Tasks")],
    }
    for name, text in environment.items():
        for retired in ("2022", "14.44", "VC143", "Community", "Visual Studio 17"):
```

- [x] **Step 3: Run the new tests to verify they fail**

```powershell
$env:PATH = 'C:\Users\Blackhex\AppData\Local\Programs\PowerShell\7;' + $env:PATH
Set-Location C:\Projekty\Arm64Emu
$lookupNodes = @(
    'tests/test_pytest_workspace.py::test_visual_studio_consumers_share_one_vswhere_query_and_name_no_older_visual_studio',
    'tests/test_pytest_workspace.py::test_setup_vc_runtime_lookup_finds_the_visual_studio_2026_arm64_redistributable',
    'tests/test_pytest_workspace.py::test_setup_vc_runtime_lookup_selects_the_default_arm64_redistributable',
    'tests/test_pytest_workspace.py::test_setup_vc_runtime_lookup_prefers_the_highest_redistributable_version',
    'tests/test_pytest_workspace.py::test_setup_vc_runtime_lookup_names_build_tools_and_the_override_when_a_piece_is_missing[vswhere]',
    'tests/test_pytest_workspace.py::test_setup_vc_runtime_lookup_names_build_tools_and_the_override_when_a_piece_is_missing[version-file]',
    'tests/test_pytest_workspace.py::test_setup_vc_runtime_lookup_names_build_tools_and_the_override_when_a_piece_is_missing[crt-directory]',
    'tests/test_pytest_workspace.py::test_setup_uses_an_explicit_vc_runtime_directory_without_running_vswhere',
    'tests/test_pytest_workspace.py::test_setup_vc_runtime_lookup_failure_leaves_the_destination_untouched[C]',
    'tests/test_pytest_workspace.py::test_setup_vc_runtime_lookup_failure_leaves_the_destination_untouched[Cpp]',
    'tests/test_pytest_workspace.py::test_setup_refuses_a_destination_inside_the_vc_runtime_directory'
)
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Node $lookupNodes -Live -AllowUnisolated -FastWorkers logical
```

Expected: `outcome: failed`. In `lane.json`, the outcomes are these:

| Node | Outcome | Reason |
| --- | --- | --- |
| The contract test | Fails | `ValueError: substring not found`, from `setup.index`. |
| The four lookup tests (6 nodes) | Fail | `Missing setup helper Get-VisualStudioInstallationPath` in the assertion message. |
| The two `failure_leaves_the_destination_untouched` nodes | Fail | The output lacks `vswhere.exe was not found`. |
| `test_setup_refuses_a_destination_inside_the_vc_runtime_directory` | Fails | The output lacks the overlap message. |
| `test_setup_uses_an_explicit_vc_runtime_directory_without_running_vswhere` | Passes | It guards behaviour that is already correct. |

The contract test is fast. If the controller stops after the fast wave, rerun
the list without the contract test to get the other outcomes.

- [x] **Step 4: Implement the lookup**

In `.vscode/setup-windows-arm64-md.ps1`, find this line:

```powershell
    [string]$VcRuntimeDirectory = 'C:/Program Files/Microsoft Visual Studio/2022/Community/VC/Redist/MSVC/14.44.35112/arm64/Microsoft.VC143.CRT',
```

Replace it with:

```powershell
    [string]$VcRuntimeDirectory,
```

Then find this anchor:

```powershell
        throw "Invalid Microsoft signature: $Path"
    }
}

function Read-CppSampleSet {
```

Replace it with:

```powershell
        throw "Invalid Microsoft signature: $Path"
    }
}

function Get-VisualStudioInstallationPath {
    # Visual Studio 2026 or newer only; vswhere lists complete, non-prerelease instances.
    $vswhere = if (${env:ProgramFiles(x86)}) {
        Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    } else {
        '%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe'
    }
    if (-not (Test-Path -LiteralPath $vswhere -PathType Leaf)) {
        throw "vswhere.exe was not found at $vswhere. Install Visual Studio Build Tools 2026 or pass -VcRuntimeDirectory."
    }
    $installations = @(& $vswhere -products '*' -version '[18.0,)' -property installationPath)
    if ($LASTEXITCODE -ne 0) {
        throw "vswhere.exe failed with exit code $LASTEXITCODE."
    }
    return @($installations | Where-Object { $_ })
}

function Get-DefaultVcRuntimeDirectory {
    $candidates = foreach ($installation in @(Get-VisualStudioInstallationPath)) {
        $versionFile = Join-Path $installation 'VC/Auxiliary/Build/Microsoft.VCRedistVersion.default.txt'
        if (-not (Test-Path -LiteralPath $versionFile -PathType Leaf)) { continue }
        $versionText = (Get-Content -LiteralPath $versionFile -Raw).Trim()
        $version = $null
        if (-not [version]::TryParse($versionText, [ref]$version)) { continue }
        $architecture = Join-Path $installation "VC/Redist/MSVC/$versionText/arm64"
        if (-not (Test-Path -LiteralPath $architecture -PathType Container)) { continue }
        $runtimes = @(Get-ChildItem -LiteralPath $architecture -Directory -Filter 'Microsoft.VC*.CRT' |
            Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'vcruntime140.dll') -PathType Leaf })
        if ($runtimes.Count -eq 1) {
            [pscustomobject]@{ Version = $version; Directory = $runtimes[0].FullName }
        }
    }
    $selected = @($candidates | Sort-Object -Property Version -Descending)
    if (-not $selected) {
        throw 'No ARM64 VC runtime redistributable was found in a Visual Studio 2026 installation. Install Visual Studio Build Tools 2026 with Microsoft.VisualStudio.Component.VC.Tools.ARM64 or pass -VcRuntimeDirectory.'
    }
    return $selected[0].Directory
}

function Read-CppSampleSet {
```

Then find this anchor:

```powershell
if ($SampleSet -eq 'Arm64EC' -and ($PSBoundParameters.ContainsKey('Ucrt') -or $PSBoundParameters.ContainsKey('VcRuntimeDirectory'))) {
    throw 'ARM64EC foundation setup does not accept UCRT or VC runtime overrides.'
}
```

Add this after it:

```powershell
if (-not $VerifyOnly -and $SampleSet -in @('C', 'Cpp') -and -not $PSBoundParameters.ContainsKey('VcRuntimeDirectory')) {
    $VcRuntimeDirectory = Get-DefaultVcRuntimeDirectory
}
```

Then find this anchor:

```powershell
} else {
    $protectedRoots += $runtimeRoot
}
```

Replace it with:

```powershell
} else {
    $protectedRoots += $runtimeRoot
    if ($SampleSet -in @('C', 'Cpp') -and $VcRuntimeDirectory) { $protectedRoots += $VcRuntimeDirectory }
}
```

Do not add or remove any `Join-Path $workspace '.venv/Scripts/python.exe'`
expression. The runtime setup tests count exactly two of them.

- [x] **Step 5: Run the new tests and the existing setup tests to verify they pass**

```powershell
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Node $lookupNodes -Live -AllowUnisolated -FastWorkers logical
$setupNodes = @(
    'tests/test_windows_arm64_dynamic_crt.py::TestSetup::test_setup_verify',
    'tests/test_windows_arm64_dynamic_crt.py::TestSetup::test_rejections',
    'tests/test_windows_arm64_dynamic_crt.py::TestSetup::test_changed_manifest',
    'tests/test_windows_arm64_dynamic_crt.py::TestSetup::test_static_alias',
    'tests/test_windows_arm64_cpp.py::TestCppSetup::test_cpp_fixture_verifies_all_identities_without_source_directories',
    'tests/test_windows_arm64_cpp.py::TestCppSetup::test_cpp_setup_rejects_both_existing_c_roots_before_writes[c-mt-rootfs]',
    'tests/test_windows_arm64_cpp.py::TestCppSetup::test_cpp_setup_rejects_both_existing_c_roots_before_writes[c-md-rootfs]',
    'tests/test_windows_arm64_cpp.py::TestCppSetup::test_missing_sample_identity_fails_before_collection'
)
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier certification -Node $setupNodes -Live -AllowUnisolated -FastWorkers logical
```

`TestCppSetup` is certification-tier, so the second run uses Certification.

Expected: both runs print `outcome: passed`.
- `test_setup_verify` now installs the 14.52 `vcruntime140.dll` into its private
  closure.
- If Task 1 recorded any of these setup nodes as expected RED, note that it is
  now green.

- [x] **Step 6: Commit**

```powershell
git -C Qiling add tests/test_pytest_workspace.py
git -C Qiling commit -m "test: cover the fixture setup's vswhere VC runtime lookup"
git add .vscode/setup-windows-arm64-md.ps1
git commit -m "build: find the ARM64 VC runtime with vswhere in fixture setup"
git status --short
git -C Qiling status --short
```

Expected:
- Both commits succeed.
- The parent status shows only ` M Qiling`, the gitlink, which Task 6 commits.
- The Qiling status is empty.

---

### Task 3: Fake toolset trees, retired-name scan and the sample README

**Files:**
- Modify `Qiling/tests/test_pytest_workspace.py`: the contract test, and
  `_controller_helper_qualification` at lines 2844, 2852, 2865 and 2879.
- Modify `Qiling/tests/test_pytest_lane.py`, lines 2014, 2047, 2050 and 2187.
- Modify `Qiling/tests/test_windows_arm64ec_integration.py`, lines 2422 and 2423.
- Modify `Qiling/examples/src/windows/except/README`, line 3.

**Interfaces:**
- Consumes: Task 2's contract test, which has the `setup` text and `VC143` in
  its retired list.
- Produces: a contract that fails if a retired toolchain name returns to these
  files:
  - the builder;
  - the setup script;
  - the seven fixture test files and their three support modules;
  - `test_pytest_lane.py`.

- [x] **Step 1: Extend the retired-name scan**

In `Qiling/tests/test_pytest_workspace.py`, find this anchor:

```python
_SETUP_SCRIPT = Path(".vscode") / "setup-windows-arm64-md.ps1"
```

Add this constant after it:

```python
# The arm64ec_exceptions tests join this list once they stop pinning the old toolset.
_FIXTURE_TEST_FILES = (
    "test_windows_arm64.py", "test_windows_arm64_dynamic_crt.py", "test_windows_arm64_cpp.py",
    "test_windows_arm64_cpp_exceptions.py", "test_windows_arm64ec.py", "test_windows_arm64ec_integration.py",
    "test_windows_arm64ec_runtime.py", "support/windows_arm64ec.py", "support/windows_arm64ec_runtime.py",
    "support/windows_cpp.py", "test_pytest_lane.py",
)
```

In the contract test, find this text:

```python
        "README prerequisites": readme[readme.index("## Prerequisites"):readme.index("## Tasks")],
    }
    for name, text in environment.items():
```

Replace it with:

```python
        "README prerequisites": readme[readme.index("## Prerequisites"):readme.index("## Tasks")],
        "build-windows-arm64.ps1": builder,
    }
    for relative in _FIXTURE_TEST_FILES:
        environment[relative] = (root / "Qiling" / "tests" / relative).read_text(encoding="utf-8")
    for name, text in environment.items():
```

- [x] **Step 2: Run the contract test to verify it fails**

```powershell
$env:PATH = 'C:\Users\Blackhex\AppData\Local\Programs\PowerShell\7;' + $env:PATH
Set-Location C:\Projekty\Arm64Emu
$contract = @('tests/test_pytest_workspace.py::test_visual_studio_consumers_share_one_vswhere_query_and_name_no_older_visual_studio')
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Node $contract -Live -AllowUnisolated -FastWorkers logical
```

Expected: `outcome: failed`, with
`test_windows_arm64ec_integration.py still names 14.44` in the log.

- [x] **Step 3: Port the fake toolset trees**

These are exact replacements. Each old line occurs once.

In `Qiling/tests/test_pytest_lane.py`:

| Old line | New line |
| --- | --- |
| `        root / "Microsoft Visual Studio" / "2022" / "Community" / "VC" / "Tools" / "MSVC" /` | `        root / "Microsoft Visual Studio" / "18" / "BuildTools" / "VC" / "Tools" / "MSVC" /` |
| `    installation = installed / "Microsoft Visual Studio" / "2022" / "Community"` | `    installation = installed / "Microsoft Visual Studio" / "18" / "BuildTools"` |
| `    toolset = installation / "VC" / "Tools" / "MSVC" / "14.44.35207"` | `    toolset = installation / "VC" / "Tools" / "MSVC" / "14.52.37025"` |
| `        control.installation, control.toolset, "14.44.35207")` | `        control.installation, control.toolset, "14.52.37025")` |

In `Qiling/tests/test_pytest_workspace.py`, replace every `"14.44.35207"`
with `"14.52.37025"`. There are four, all in `_controller_helper_qualification`:
- the `toolset = tmp_path / "VC" / "Tools" / "MSVC" / ...` line;
- the `manifest.write_text(json.dumps({"toolsetVersion": ...}))` line;
- the snapshot's `"toolset_version"`;
- the proof's `"toolset_version"`.

Leave the retired-name literals in the contract test unchanged.

In `Qiling/tests/test_windows_arm64ec_integration.py`:

| Old line | New line |
| --- | --- |
| `            'toolsetDirectory': 'C:/fake/toolset/14.44.00000',` | `            'toolsetDirectory': 'C:/fake/toolset/14.52.00000',` |
| `            'toolsetVersion': '14.44.00000',` | `            'toolsetVersion': '14.52.00000',` |

- [x] **Step 4: Update the sample README**

In `Qiling/examples/src/windows/except/README`, replace
`Compile with MSVC (Visual Studio 2022)` with
`Compile with MSVC (Visual Studio Build Tools 2026)`.

- [x] **Step 5: Run the contract and the ported tests to verify they pass**

```powershell
$ported = @(
    'tests/test_pytest_workspace.py::test_visual_studio_consumers_share_one_vswhere_query_and_name_no_older_visual_studio',
    'tests/test_pytest_lane.py::test_installed_helper_classification_requires_current_build_provenance[private-copy]',
    'tests/test_pytest_lane.py::test_installed_helper_classification_requires_current_build_provenance[installed-layout-without-current-build]',
    'tests/test_pytest_lane.py::test_installed_helper_qualification_ignores_a_registered_phase_whose_basetemp_is_not_created_yet',
    'tests/test_pytest_lane.py::test_installed_helper_qualifies_by_run_local_runtime_builder_manifest',
    'tests/test_pytest_lane.py::test_installed_helper_runtime_builder_provenance_fails_closed[stale-manifest]',
    'tests/test_pytest_lane.py::test_installed_helper_runtime_builder_provenance_fails_closed[foreign-toolset-directory]',
    'tests/test_pytest_lane.py::test_installed_helper_runtime_builder_provenance_fails_closed[source-hash-mismatch]',
    'tests/test_pytest_lane.py::test_installed_helper_runtime_builder_provenance_fails_closed[failed-receipt]',
    'tests/test_pytest_lane.py::test_installed_helper_runtime_builder_provenance_fails_closed[nonzero-capture-exit]',
    'tests/test_pytest_lane.py::test_installed_helper_runtime_builder_provenance_fails_closed[reused-pid-receipt]',
    'tests/test_pytest_lane.py::test_installed_helper_qualifies_by_node_snapshot_of_a_deleted_matrix_build',
    'tests/test_pytest_lane.py::test_installed_helper_qualifies_by_node_snapshot_of_a_removed_cpp_build',
    'tests/test_pytest_lane.py::test_installed_helper_qualified_in_one_phase_stays_qualified_in_a_later_phase_with_its_own_temp',
    'tests/test_pytest_lane.py::test_installed_helper_deleted_matrix_build_fails_closed[no-snapshot]',
    'tests/test_pytest_lane.py::test_installed_helper_deleted_matrix_build_fails_closed[foreign-creator]',
    'tests/test_pytest_lane.py::test_installed_helper_deleted_matrix_build_fails_closed[source-changed-before-snapshot]',
    'tests/test_pytest_lane.py::test_installed_helper_deleted_matrix_build_fails_closed[stale-snapshot]',
    'tests/test_pytest_lane.py::test_installed_helper_deleted_matrix_build_fails_closed[outside-phase-temp]',
    'tests/test_pytest_workspace.py::test_controller_qualifies_a_retained_compiler_helper_by_live_or_snapshot_provenance[live-manifest]',
    'tests/test_pytest_workspace.py::test_controller_qualifies_a_retained_compiler_helper_by_live_or_snapshot_provenance[snapshot]',
    'tests/test_pytest_workspace.py::test_controller_rejects_unverifiable_snapshot_helper_provenance[tampered-snapshot]',
    'tests/test_pytest_workspace.py::test_controller_rejects_unverifiable_snapshot_helper_provenance[outside-authority]',
    'tests/test_pytest_workspace.py::test_controller_rejects_unverifiable_snapshot_helper_provenance[manifest-hash-mismatch]',
    'tests/test_pytest_workspace.py::test_controller_rejects_unverifiable_snapshot_helper_provenance[tool-binding-mismatch]',
    'tests/test_pytest_workspace.py::test_controller_rejects_unverifiable_snapshot_helper_provenance[legacy-proof]',
    'tests/test_windows_arm64ec_integration.py::TestHybridBuild::test_foundation_reuse_rejects_changed_recipe_or_artifact[compiler-flag]',
    'tests/test_windows_arm64ec_integration.py::TestHybridBuild::test_foundation_reuse_rejects_changed_recipe_or_artifact[source-digest]',
    'tests/test_windows_arm64ec_integration.py::TestHybridBuild::test_foundation_reuse_rejects_changed_recipe_or_artifact[tool-digest]',
    'tests/test_windows_arm64ec_integration.py::TestHybridBuild::test_foundation_reuse_rejects_changed_recipe_or_artifact[abi-archive-digest]',
    'tests/test_windows_arm64ec_integration.py::TestHybridBuild::test_foundation_reuse_rejects_changed_recipe_or_artifact[recipe-version]',
    'tests/test_windows_arm64ec_integration.py::TestHybridBuild::test_foundation_reuse_rejects_changed_recipe_or_artifact[missing-artifact]',
    'tests/test_windows_arm64ec_integration.py::TestHybridBuild::test_foundation_reuse_rejects_changed_recipe_or_artifact[extra-artifact]',
    'tests/test_windows_arm64ec_integration.py::TestHybridBuild::test_foundation_reuse_rejects_changed_recipe_or_artifact[duplicate-artifact]',
    'tests/test_windows_arm64ec_integration.py::TestHybridBuild::test_foundation_reuse_rejects_changed_recipe_or_artifact[traversal-path]',
    'tests/test_windows_arm64ec_integration.py::TestHybridBuild::test_foundation_reuse_rejects_changed_recipe_or_artifact[changed-bytes]',
    'tests/test_windows_arm64ec_integration.py::TestHybridBuild::test_foundation_reuse_rejects_changed_recipe_or_artifact[unknown-top-level-field]',
    'tests/test_windows_arm64ec_integration.py::TestHybridBuild::test_foundation_reuse_rejects_changed_recipe_or_artifact[unknown-tool-field]',
    'tests/test_windows_arm64ec_integration.py::TestHybridBuild::test_foundation_reuse_rejects_changed_recipe_or_artifact[unknown-object-field]',
    'tests/test_windows_arm64ec_integration.py::TestHybridBuild::test_foundation_reuse_rejects_changed_recipe_or_artifact[unknown-module-field]',
    'tests/test_windows_arm64ec_integration.py::TestHybridBuild::test_foundation_reuse_preserves_legacy_manifest_provenance'
)
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Node $ported -Live -AllowUnisolated -FastWorkers logical
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier smoke -Domain core -Live -AllowUnisolated -FastWorkers logical
```

`TestHybridBuild` stages a private builder and synthetic fingerprints. It reads
no canonical fixture.

Expected: both runs print `outcome: passed`.

- [x] **Step 6: Commit**

```powershell
git -C Qiling add tests/test_pytest_workspace.py tests/test_pytest_lane.py tests/test_windows_arm64ec_integration.py examples/src/windows/except/README
git -C Qiling commit -m "test: model Build Tools 2026 toolsets and scan the fixture tests for retired toolchains"
git -C Qiling status --short
```

Expected: the commit succeeds and the Qiling status is empty.

---

### Task 4: Rebuild the canonical fixtures

**Files:**
- Rebuild: `build/guests/*` and the closures `arm64_windows_md`,
  `arm64_windows_cpp`, `arm64ec_windows` and `arm64ec_windows_runtime` under
  `Qiling/examples/rootfs/`.
- Verify only: `Qiling/examples/rootfs/arm64_windows`.
- No commits, because git ignores the fixtures.

**Interfaces:**
- Consumes:
  - the Task 2 lookup;
  - the Task 3 sample README, which is changed before the rebuild;
  - the list of pre-check nodes that Task 1 deferred.
- Produces:
  - MSVC 14.52 fixtures and closures that every Verify command accepts;
  - a report with the new toolset, SDK and VC runtime identities, the
    unchanged Windows identities, the archive check and the deferred
    pre-check receipts.

- [x] **Step 1: Set the environment**

```powershell
$env:PATH = 'C:\Users\Blackhex\AppData\Local\Programs\PowerShell\7;' + $env:PATH
Set-Location C:\Projekty\Arm64Emu
$env:PYTHONPATH = (Resolve-Path 'Unicorn/bindings/python').Path
$env:LIBUNICORN_PATH = (Resolve-Path 'build/Release').Path
```

- [x] **Step 2: Rebuild the guests**

```powershell
foreach ($arguments in @(@(), @('-RuntimeLibrary', 'MD'), @('-SampleSet', 'Cpp'), @('-SampleSet', 'Arm64EC'), @('-SampleSet', 'Arm64ECRuntime'))) {
    pwsh -NoProfile -File .vscode\build-windows-arm64.ps1 @arguments
    "build [$($arguments -join ' ')] exit $LASTEXITCODE"
}
$records = @(Get-ChildItem build/guests -Recurse -File -Include build.json, samples.json, fingerprint.json)
'records {0}; naming 14.44: {1}; naming 14.52.37025: {2}; naming SDK 10.0.28000.0: {3}' -f $records.Count,
    @($records | Select-String -Pattern '14\.44\.' -List).Count,
    @($records | Select-String -Pattern '14\.52\.37025' -List).Count,
    @($records | Select-String -Pattern '10\.0\.28000\.0' -List).Count
```

Expected:
- Five `build [...] exit 0` lines.
- In the last line, `naming 14.44: 0`, and the two other counts are above 0.

- [x] **Step 3: Regenerate the closures**

```powershell
pwsh -NoProfile -File .vscode\setup-windows-arm64-md.ps1 -Overwrite
"setup C exit $LASTEXITCODE"
pwsh -NoProfile -File .vscode\setup-windows-arm64-md.ps1 -SampleSet Cpp -Overwrite
"setup Cpp exit $LASTEXITCODE"
pwsh -NoProfile -File .vscode\setup-windows-arm64-md.ps1 -SampleSet Arm64EC -Overwrite
"setup Arm64EC exit $LASTEXITCODE"
$md = Get-Content -LiteralPath Qiling/examples/rootfs/arm64_windows_md/windows-manifest.json -Raw | ConvertFrom-Json
$vcRuntime = Split-Path -Parent ($md.required_dlls | Where-Object path -ieq 'vcruntime140.dll').source
"VC runtime directory: $vcRuntime"
$ucrt = (Resolve-Path 'build/windows11-arm64-23h2-ucrt/ucrtbase.dll').Path
$ecSystem32 = '.superpowers/sdd/2026-11-20-canonical-fixtures-msvc-14-52/ecrt-system32'
New-Item -ItemType Directory -Force -Path $ecSystem32 | Out-Null
foreach ($name in 'kernel32.dll', 'KernelBase.dll', 'ntdll.dll') {
    Copy-Item -LiteralPath "Qiling/examples/rootfs/arm64_windows/Windows/System32/$name" -Destination $ecSystem32
}
$ecSystem32 = (Resolve-Path $ecSystem32).Path
pwsh -NoProfile -File .vscode\setup-windows-arm64-md.ps1 -SampleSet Arm64ECRuntime -System32 $ecSystem32 -Ucrt $ucrt -VcRuntimeDirectory $vcRuntime -Overwrite
"setup Arm64ECRuntime exit $LASTEXITCODE"
```

In ARM64EC mode the collector refuses an override for a DLL that the
`-System32` source also holds (`Conflicting sources for dependency`), and the
static rootfs `System32` holds a `ucrtbase.dll`. So the runtime closure is
collected from a `System32` that holds only `kernel32.dll`, `KernelBase.dll` and
`ntdll.dll`, copied from the static rootfs. The original closure was collected
the same way, from byte-identical copies of these three DLLs.

Expected:
- Four `setup ... exit 0` lines.
- Each setup prints `Verified Windows ARM64 <set> fixture: <rootfs>`.
- The directory line reads
  `VC runtime directory: C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools\VC\Redist\MSVC\14.52.37025\arm64\Microsoft.VC145.CRT`.

- [x] **Step 4: Verify every fixture**

```powershell
.\.venv\Scripts\python.exe Qiling\examples\scripts\dllscollector.py --arch arm64 --rootfs Qiling\examples\rootfs\arm64_windows --sample build\guests\arm64_windows\hello.exe --verify-only
"verify static rootfs exit $LASTEXITCODE"
foreach ($set in 'C', 'Cpp', 'Arm64EC', 'Arm64ECRuntime') {
    pwsh -NoProfile -File .vscode\setup-windows-arm64-md.ps1 -SampleSet $set -VerifyOnly
    "verify $set exit $LASTEXITCODE"
}
pwsh -NoProfile -File .vscode\build-windows-arm64.ps1 -SampleSet Arm64EC -VerifyOnly
"verify Arm64EC build exit $LASTEXITCODE"
```

Expected: six `exit 0` lines.

A static rootfs that does not verify against the new `hello.exe` is a stop
condition. Never rerun its acquisition.

- [x] **Step 5: Record the identities and check the unchanged files**

```powershell
$build = Get-Content -LiteralPath build/guests/arm64_windows/build.json -Raw | ConvertFrom-Json
"toolset $($build.compiler.toolsetVersion); SDK $($build.windowsSdk.version)"
foreach ($file in 'arm64_windows_md/Windows/System32/vcruntime140.dll', 'arm64_windows_cpp/Windows/System32/msvcp140.dll',
                  'arm64ec_windows_runtime/Windows/System32/vcruntime140.dll') {
    "$file $((Get-Item -LiteralPath "Qiling/examples/rootfs/$file").VersionInfo.FileVersion)"
}
$archive = 'build/fixture-archive-msvc14.44'
$closures = '^rootfs/(arm64_windows_md|arm64_windows_cpp|arm64ec_windows|arm64ec_windows_runtime)/'
$rebuilt = '^(vcruntime140|msvcp140|ecpeer|x64peer)\.dll$|^windows-manifest\.json$'
$archived = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
$entries = 0; $badArchive = 0; $checked = 0
$changed = [System.Collections.Generic.List[string]]::new()
foreach ($line in Get-Content -LiteralPath "$archive/SHA256SUMS.txt") {
    $hash, $relative = $line -split '  ', 2
    $entries++
    [void]$archived.Add($relative)
    if ((Get-FileHash -LiteralPath (Join-Path $archive $relative) -Algorithm SHA256).Hash -ine $hash) { $badArchive++ }
    if (-not $relative.StartsWith('rootfs/')) { continue }
    if ($relative -match $closures -and (Split-Path -Leaf $relative) -match $rebuilt) { continue }
    $checked++
    $current = Join-Path 'Qiling/examples' $relative
    if (-not (Test-Path -LiteralPath $current -PathType Leaf) -or
        (Get-FileHash -LiteralPath $current -Algorithm SHA256).Hash -ine $hash) { $changed.Add($relative) }
}
$added = @(foreach ($closure in 'arm64_windows_md', 'arm64_windows_cpp', 'arm64ec_windows', 'arm64ec_windows_runtime') {
    $base = (Resolve-Path "Qiling/examples/rootfs/$closure").Path
    Get-ChildItem -LiteralPath $base -Recurse -File |
        ForEach-Object { "rootfs/$closure/" + $_.FullName.Substring($base.Length + 1).Replace('\', '/') } |
        Where-Object { -not $archived.Contains($_) }
})
"archive entries $entries; archive mismatches $badArchive"
"unchanged-set files checked $checked; changed $($changed.Count); added to closures $($added.Count)"
$changed | Select-Object -First 20
$added | Select-Object -First 20
```

Expected:
- `toolset 14.52.37025; SDK 10.0.28000.0`.
- The three runtime DLL lines end with `14.52.37029.0`.
- `archive entries 3442; archive mismatches 0`.
- The last summary line ends with `changed 0; added to closures 0`.

A changed or added file is a stop condition. It means the closure's Windows DLL
set or registry hives differ.

- [ ] **Step 6: Run the deferred pre-check nodes** — status unverified

Skip this step when Task 1 deferred no node. Otherwise, set `$deferred` to the
node IDs that Task 1 recorded as deferred, and run:

```powershell
foreach ($backend in 'Release', 'Debug') {
    & .\.vscode\run-qiling-tests.ps1 -Backend $backend -Tier deep -Node $deferred -Live -AllowUnisolated -FastWorkers logical
}
```

Expected: both runs print `outcome: passed`.

A pickling error is a stop condition. Any other failure goes to Task 5's
failure handling, together with its evidence.

- [ ] **Step 7: Write the report** — status unverified

Include:
- the output of Steps 2 to 5;
- the VC runtime directory;
- the deferred pre-check receipts.

---

### Task 5: Gate

**Files:**
- Modify only what a classified gate failure requires. The failure handling
  below lists those changes.

**Interfaces:**
- Consumes: the Task 4 fixtures, and the Task 1 baseline classification.
- Produces: passing receipts for every gate run on both backends. Task 6 and
  the final review use them.

- [x] **Step 1: Run the Release gate**

```powershell
$env:PATH = 'C:\Users\Blackhex\AppData\Local\Programs\PowerShell\7;' + $env:PATH
Set-Location C:\Projekty\Arm64Emu
foreach ($domain in 'windows_arm64_c_mt', 'windows_arm64_c_md', 'arm64ec_foundation', 'arm64ec_runtime', 'core', 'windows_pe') {
    foreach ($tier in 'smoke', 'deep') {
        & .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier $tier -Domain $domain -Live -AllowUnisolated -FastWorkers logical
    }
}
foreach ($tier in 'smoke', 'certification') {
    & .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier $tier -Domain windows_arm64_cpp -Live -AllowUnisolated -FastWorkers logical
}
```

Expected: fourteen runs, each printing `outcome: passed`.

- [x] **Step 2: Run the Debug gate**

```powershell
foreach ($domain in 'windows_arm64_c_mt', 'windows_arm64_c_md', 'arm64ec_foundation', 'arm64ec_runtime', 'core', 'windows_pe') {
    foreach ($tier in 'smoke', 'deep') {
        & .\.vscode\run-qiling-tests.ps1 -Backend Debug -Tier $tier -Domain $domain -Live -AllowUnisolated -FastWorkers logical
    }
}
foreach ($tier in 'smoke', 'certification') {
    & .\.vscode\run-qiling-tests.ps1 -Backend Debug -Tier $tier -Domain windows_arm64_cpp -Live -AllowUnisolated -FastWorkers logical
}
```

Expected: fourteen runs, each printing `outcome: passed`.

**When a gate run fails**, follow superpowers:systematic-debugging.

1. **Classify the cause.**
   - **The test pins a 14.44 fact**, such as a compiler-output value, an import
     list or a toolchain version:
     - Port the test. Derive the expected value from the fixture's own manifest
       or bytes where possible.
     - Keep a literal only where the test deliberately pins a measured fact.
       Record the measurement command and its output in the task report.
     - Commit with a `test:` message that names the ported fact.
   - **An emulator gap**, meaning the 14.52 guest needs behaviour that Qiling or
     Unicorn lacks:
     - Write a focused failing test in the owning package and confirm it fails.
     - Fix the gap.
     - Commit the test and the fix together with a `fix:` message.
     - If Unicorn changes, the gate also needs `Test/Unicorn/Native/*` and
       `Test/Unicorn/Python/*`. Run their scripts directly, as sub-project 1 did.
   - **Python 3.15:** fix it as in Task 1 Step 5.
   - **Anything else, or a fix that would remove, skip or weaken a test:** stop
     and report NEEDS_CONTEXT.
2. **Rerun** the failed node with `-Node`, then the whole failed run, then every
   gate run that the fix could affect.
3. **Keep assertions.** Do not weaken an existing assertion.
4. **`windows_pe` regressions.** If `windows_pe` stays red and no fix above
   applies, stop and report NEEDS_CONTEXT. Do not restore the archive yourself:
   the coordinator applies the spec's Rollback section.

- [ ] **Step 3: Write the report** — status unverified

Include:
- a table of all 28 runs, with backend, tier, domain, outcome, evidence
  directory and executed count;
- every fix commit, with its RED and GREEN receipts.

---

### Task 6: Documentation and parent integration

**Files:**
- Modify `README.md`: the fixture warning under `## Tasks` at lines 59 to 70,
  and the retained runtime facts at lines 551 to 555.
- Modify `docs/windows-x64-arm64-support-matrix.md`, lines 214 to 218.
- Modify the parent `Qiling` gitlink, and the `Unicorn` gitlink if Task 5 changed
  Unicorn.

**Interfaces:**
- Consumes:
  - the identities that Task 4 recorded;
  - the Qiling commits from Tasks 1 to 5;
  - the passing gate from Task 5.
- Produces: the final parent commits of sub-project 2.

Use the identities that Task 4 Step 5 recorded. The text below assumes the
expected values: toolset `14.52.37025`, SDK `10.0.28000.0` and VC runtime
`14.52.37029.0`.

- [x] **Step 1: Rewrite the README fixture warning**

In `README.md`, replace the paragraph at lines 59 to 70. It begins with
"The canonical guest fixtures in" and ends with
"is in `build/fixture-archive-msvc14.44/`." Replace it with:

```markdown
The canonical guest fixtures in `build/guests/` and the Windows ARM64 rootfs
closures under `Qiling/examples/rootfs/` are MSVC 14.52 builds with the
`Microsoft.VC145.CRT` runtime from Visual Studio Build Tools 2026. The guest
`Build/Qiling/Test/Windows ...` and `Setup/Windows ...` tasks rebuild them in
place. `Setup/Windows ARM64 rootfs` needs the original Windows ARM64 `System32`
and registry inputs, so check the static rootfs against a rebuilt `hello.exe`
with `Verify/Windows ARM64 rootfs` instead. The ARM64EC runtime closure takes
the pinned UCRT and the VC runtime as explicit inputs:
`pwsh -NoProfile -File .vscode/setup-windows-arm64-md.ps1 -SampleSet Arm64ECRuntime -System32 <system32> -Ucrt build/windows11-arm64-23h2-ucrt/ucrtbase.dll -VcRuntimeDirectory <dir> -Overwrite`,
where `<dir>` is the `Microsoft.VC145.CRT` directory of the Build Tools 2026
installation and `<system32>` holds only `kernel32.dll`, `KernelBase.dll` and
`ntdll.dll` copied from the static rootfs, because the ARM64EC collector refuses
an override for a DLL that its `System32` source also holds. The ARM64EC exception builders still require MSVC 14.44 and stop
before writing anything, so the `arm64ec_exceptions` tests and the
`Test/Qiling/Windows ARM64EC Exceptions/*` tasks fail until the exception
fixtures are characterized on MSVC 14.52. A copy of the MSVC 14.44 fixtures,
with a `SHA256SUMS.txt` manifest, is in `build/fixture-archive-msvc14.44/`.
```

- [x] **Step 2: Update the README retained runtime facts**

In `README.md`, replace:

```markdown
- The retained runtime build uses MSVC toolset `14.44.35207` and Windows SDK
  `10.0.26100.0`. Its UCRT file is version `10.0.22621.7582`, SHA-256
  `5e693cedd61141542b3ba319cf24d91d2915ee27ed6b1a0b8e11b5d289359cf9`;
  `msvcp140.dll` and `vcruntime140.dll` have file version `14.44.35211.0`.
```

with:

```markdown
- The retained runtime build uses MSVC toolset `14.52.37025` and Windows SDK
  `10.0.28000.0`. Its UCRT file is version `10.0.22621.7582`, SHA-256
  `5e693cedd61141542b3ba319cf24d91d2915ee27ed6b1a0b8e11b5d289359cf9`;
  `msvcp140.dll` and `vcruntime140.dll` have file version `14.52.37029.0`.
```

- [x] **Step 3: Update the support matrix**

In `docs/windows-x64-arm64-support-matrix.md`, replace:

```markdown
The retained runtime build uses MSVC toolset `14.44.35207`, Windows SDK
`10.0.26100.0`, UCRT file version `10.0.22621.7582` with SHA-256
`5e693cedd61141542b3ba319cf24d91d2915ee27ed6b1a0b8e11b5d289359cf9`, and
VC runtime DLL file version `14.44.35211.0`. These are private fixture pins,
not an arbitrary runtime-version compatibility claim.
```

with:

```markdown
The retained runtime build uses MSVC toolset `14.52.37025`, Windows SDK
`10.0.28000.0`, UCRT file version `10.0.22621.7582` with SHA-256
`5e693cedd61141542b3ba319cf24d91d2915ee27ed6b1a0b8e11b5d289359cf9`, and
VC runtime DLL file version `14.52.37029.0`. These are private fixture pins,
not an arbitrary runtime-version compatibility claim. The mixed-stack C++
exception row was characterized on the earlier MSVC 14.44 builds and has not
been re-verified on MSVC 14.52.
```

- [x] **Step 4: Rerun Smoke core on both backends**

```powershell
$env:PATH = 'C:\Users\Blackhex\AppData\Local\Programs\PowerShell\7;' + $env:PATH
Set-Location C:\Projekty\Arm64Emu
foreach ($backend in 'Release', 'Debug') {
    & .\.vscode\run-qiling-tests.ps1 -Backend $backend -Tier smoke -Domain core -Live -AllowUnisolated -FastWorkers logical
}
```

Expected: both runs print `outcome: passed`.

- [x] **Step 5: Commit the documents and the gitlinks**

```powershell
git add README.md docs/windows-x64-arm64-support-matrix.md
git commit -m "docs: describe the MSVC 14.52 canonical fixtures"
git -C Qiling status --short
git -C Unicorn status --short
git add Qiling
git add Unicorn
git commit -m "build: rebuild the canonical fixtures on MSVC 14.52 (gitlink)"
git status --short
```

`git add Unicorn` is a no-op unless Task 5 committed to Unicorn.

Expected:
- Both submodule statuses are empty.
- Both commits succeed.
- The final parent status is empty.

---

## Scope Notes

- **Test cost.** The spec called the lookup tests fast. They start PowerShell,
  so they carry the `host_tool` cost marker, like sub-project 1's vswhere tests.
  They run in Deep `core` and need no Smoke manifest entry. The spec was
  corrected in the commit that adds this plan.
- **Protected source.** The setup script protects the VC runtime directory for
  C/MD and C++ whether it was looked up or passed in, because both arrive in the
  same variable.
- **README recipe.** The README now gives the explicit ARM64EC runtime setup
  command, because that closure is made from explicit UCRT and VC runtime
  inputs.
- **Left as they are:**
  - the ARM64EC exception builders, their tests and their pins;
  - `rootfs/arm64_windows/bin/hello.exe`;
  - the archive;
  - historical documents.
