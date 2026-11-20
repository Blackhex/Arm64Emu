# Workspace Environment Port: Python 3.15 and Visual Studio 2026

Date: 2026-11-20

Status: Approved design for sub-project 1 of 3. Nothing is implemented yet
except the uncommitted changes listed under Carried-over work. Amended during
execution on 2026-11-20; see Amendments.

## Goal

Make the workspace build and test on x64 Python 3.15 and Visual Studio 2026
(Build Tools 2026 with MSVC 14.52), and remove Visual Studio 2022 support from
the environment tooling.

## Context

Store Python 3.13 and Visual Studio 2022 Community were uninstalled. The
machine now has Python 3.15.2 and Visual Studio Build Tools 2026 18.12 with
MSVC 14.52.37025. The user chose to re-baseline the whole workspace on MSVC
14.52 and to drop Visual Studio 2022 support. A test that depends on Visual
Studio 2022 is ported or removed. No test is marked `xfail` or kept on a list
of tolerated failures for this reason.

The port has three sub-projects, each with its own spec, plan and
implementation:

| Sub-project | Scope | Test domains added to the gate |
| --- | --- | --- |
| 1. Environment port (this spec) | Python 3.15, Visual Studio 2026 discovery, Unicorn build | `core`, `linux_arm64`, `linux_host`, `windows_pe` |
| 2. Canonical fixtures on 14.52 | Rebuild the guest fixtures and rootfs closures with MSVC 14.52 and the VC145 runtime, port the fixture tests, fix the emulator gaps this exposes | `windows_arm64_c_mt`, `windows_arm64_c_md`, `windows_arm64_cpp`, `arm64ec_foundation`, `arm64ec_runtime` |
| 3. Exception characterization on 14.52 | Re-pin the probe, lifetime and matrix builders and re-derive their compiler-specific facts | `arm64ec_exceptions` |

The paused plan `2026-11-19-arm64ec-runtime-sample-sets` resumes after
sub-project 3. The TSVC plan follows it.

## Decisions

| Topic | Decision |
| --- | --- |
| Compiler baseline | MSVC 14.52 from Visual Studio 2026. Visual Studio 2022 is not supported. |
| Locating Visual Studio | vswhere, in every consumer, restricted to Visual Studio 2026 or newer. |
| Consumer coupling | Each consumer runs its own short vswhere query. There is no shared helper script. |
| CMake | The bundled CMake, through a new `.vscode/run-cmake.ps1` wrapper, with generator `Visual Studio 18 2026`. |
| python-fx | Not installed on Python 3.15. `qltui` imports it lazily. |
| windows-curses | Not installed on Python 3.15. |
| Later test domains | Outside this gate. Their own sub-project ports or removes their Visual Studio 2022 dependencies. |

## Verified facts

These were checked on the workspace machine while designing:

- **vswhere:** version 3.1.7 is at
  `%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe`.
  - `-products * -version [18.0,)` returns
    `C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools`.
  - `-version [17.0,18.0)` returns nothing.
  - `-latest -products * -version [18.0,) -find Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe`
    returns the bundled CMake.
- **Install location:** Build Tools 2026 is installed under `Program Files (x86)`,
  which the builders' current scan of `%ProgramFiles%\Microsoft Visual Studio`
  misses.
- **Build Tools 2026 instance:** it is complete. vswhere reports these installed
  components:
  - `Microsoft.VisualStudio.Workload.VCTools`
  - `Microsoft.VisualStudio.Component.VC.Tools.x86.x64`
  - `Microsoft.VisualStudio.Component.VC.Tools.ARM64`
  - `Microsoft.VisualStudio.Component.VC.Tools.ARM64EC`
  - `Microsoft.VisualStudio.Component.VC.CMake.Project`
  - `Microsoft.VisualStudio.Component.Windows11SDK.26100`
- **MSVC 14.52.37025 contents:**
  - Hostx64 compilers and linkers for x64 and arm64.
  - x64 and arm64 `libcmt.lib`, and arm64 `msvcrt.lib`.
  - Its `lib/arm64/libcmt.lib` carries `__chpe_metadata`, `__icall_helper_arm64ec`
    and `arm64ec\chpev2_support.obj`, so the ARM64EC builders' ABI support
    archive is present.
- **Windows SDK:** `softintrin.lib` comes from Windows SDK 10.0.26100.0, which
  has arm64, x64 and x86 libraries.
- **CMake:**
  - The bundled CMake is 4.3.1-msvc1 and offers the `Visual Studio 18 2026`
    generator.
  - Unicorn requires CMake `3.5...3.20`, which CMake 4.3 accepts.
  - The existing `build/` tree was configured by CMake 3.31.6 with
    `Visual Studio 17 2022`. CMake refuses to switch the generator of an
    existing tree.
  - `cmake --fresh` removes only `CMakeCache.txt` and `CMakeFiles/`.
- **How the builder and CTest runner are reused:**
  - The exception builders load `Get-ValidatedToolsetDirectory` and other named
    helpers from `.vscode/build-windows-arm64.ps1`.
  - Tests copy `build-windows-arm64.ps1` alone into temporary roots, in
    `tests/support/windows_arm64ec.py`, `tests/test_windows_arm64_cpp.py` and
    `tests/test_windows_arm64_dynamic_crt.py`.
  - `tests/test_pytest_workspace.py` copies `run-unicorn-ctest.ps1` alone into
    temporary workspaces and runs it against real CTest.
- **Python 3.15 packages:**
  - windows-curses has no distribution.
  - Every python-fx release caps `pillow<11`, and Pillow 10 has no 3.15 wheel.
  - PyYAML 6.0.3 builds from its sdist as pure Python, with Build Tools 2026
    installed and no developer shell.
  - `unicorn==2.1.3` builds from its sdist.
  - gevent, capstone, keystone, psutil, pytest, pytest-xdist and multiprocess
    install from wheels.
- **`qltui.py` and python-fx:** `qltui.py` imports `pyfx.PyfxApp` at module level
  and uses it only for the TUI's "interactive report" option.
  `tests/test_pytest_lane.py` imports `qltui` in child interpreters, so without
  python-fx the module-level import fails those tests.
- **Test harness:** `tests/tools/windows_job.py` already accepts installed
  compiler helpers under both `Program Files` roots and requires
  `Common7\Tools\VsDevCmd.bat`. Build Tools 2026 provides that file.

## Design

### Toolchain discovery

Every consumer finds Visual Studio by running vswhere from its fixed path with
the query `-products * -version [18.0,)`. vswhere returns only complete,
non-prerelease instances, so it never selects a Visual Studio 2022
installation, even when one is present.

- **`Get-ValidatedToolsetDirectory`** in `.vscode/build-windows-arm64.ps1`:
  - It enumerates installation paths from vswhere instead of scanning
    `%ProgramFiles%\Microsoft Visual Studio`.
  - The vswhere call stays inside this function. The exception builders load the
    function by name, so they need no change.
  - File-based toolset validation, newest-toolset selection and the
    `-VisualStudioRoot` override are unchanged.
- **New `.vscode/run-cmake.ps1`:** it finds `cmake.exe` with `vswhere -latest -find`,
  passes all of its arguments to CMake unchanged, and exits with CMake's exit
  code.
- **`.vscode/run-unicorn-ctest.ps1`:** it finds `ctest.exe` the same way.
- **Self-contained scripts:** the builder and the CTest runner keep working
  without sibling files, because tests copy each of them alone.
- **Errors:** when vswhere is missing, or no Visual Studio 2026 installation
  provides the required tool, the consumer fails. The error names the missing
  piece and the required components.

### Unicorn build

- These five tasks run `pwsh -NoProfile -File .vscode/run-cmake.ps1` with their
  current arguments:
  - `Configure/Unicorn/Host/x64`
  - `Build/Unicorn/Host/Release`
  - `Build/Unicorn/Host/Debug`
  - `Clean/Release`
  - `Clean/Debug`
- Configure uses `-G "Visual Studio 18 2026" -A x64`.
- The existing `build/` tree is migrated once by running `cmake --fresh` through
  the wrapper. Guests, evidence and fixtures under `build/` stay untouched.
  Both backends are then rebuilt with MSVC 14.52.

### Python 3.15

- `Qiling/pyproject.toml` installs `windows-curses` and `python-fx` only when
  `python_version < '3.15'`. `Qiling/poetry.lock` is regenerated with Poetry.
- `Qiling/qltui.py` imports `PyfxApp` inside the "interactive report" branch.
  Without python-fx, that option prints that the interactive viewer needs
  python-fx, which is unavailable on Python 3.15, and the TUI continues.
  Printing and saving the report keep working.
- `.vscode/setup.ps1` creates the venv with `py -3.15`.
- Python 3.15 incompatibilities found in sub-project 1's domains are fixed in
  this sub-project, in the package that owns them.

### Documentation

The README prerequisites name Python 3.15 and Visual Studio Build Tools 2026,
or another Visual Studio 2026 edition, with the six components listed under
Verified facts. The note asking users to adjust executable paths in
`.vscode/tasks.json` is removed.

## Testing

New `domain_core` tests cover:

- **Default builder discovery:** it selects a toolset under the Visual Studio
  2026 installation that vswhere reports.
- **Missing vswhere:** discovery fails with a clear error. The test simulates
  this by pointing `ProgramFiles(x86)` at an empty directory.
- **`run-cmake.ps1`:** it forwards arguments and exit codes, for both a
  successful and a failing CMake invocation.
- **CTest runner:** it fails with a clear error when no Visual Studio 2026 is
  found.
- **`qltui` without python-fx:** it imports, and the interactive report option
  reports that the viewer is missing.

New fast nodes are added to `tests/manifests/local-smoke.json`.

Existing tests in sub-project 1's domains that encode Visual Studio 2022
locations are ported to the vswhere contract or removed. Some harness tests use
synthetic toolset directory names, such as a temporary
`VC/Tools/MSVC/14.44.35207`. These describe no installation and stay as they
are.

## Gate

Sub-project 1 is complete when all of these hold:

1. `Build/Host/Release` and `Build/Host/Debug` succeed.
2. `Test/Unicorn/Native/Release`, `Test/Unicorn/Native/Debug`,
   `Test/Unicorn/Python/Release` and `Test/Unicorn/Python/Debug` pass.
3. Qiling Smoke and Deep pass on both backends for the `core`, `linux_arm64`,
   `linux_host` and `windows_pe` domains. They run through
   `.vscode/run-qiling-tests.ps1` with `-Domain`.
4. No Visual Studio 2022 path or MSVC 14.44 version remains in any of these:
   - `.vscode/tasks.json`
   - `.vscode/run-cmake.ps1`
   - `.vscode/run-unicorn-ctest.ps1`
   - `.vscode/setup.ps1`
   - the builder's discovery code
   - the README prerequisites
   - the tests of those four domains

Later domains are outside this gate. Sub-project 1 must not change their
behavior, except through the compiler switch itself:

- The builder and the CTest runner gain no dependency on sibling files.
- The set of helpers that the exception builders load stays the same.

## Carried-over work

These uncommitted changes from the paused plan become part of this sub-project
and are reviewed with it:

- `Qiling/pyproject.toml`: the windows-curses marker
  `platform_system == 'Windows' and python_version < '3.15'`.
- `Qiling/poetry.lock`: regenerated with Poetry 2.5.1 for that marker.
- `.vscode/setup.ps1`: `py -3.15`, and its error message.
- `README.md`: the Python 3.15 prerequisite and the windows-curses note.

## Out of scope

- **Sub-project 2:**
  - rebuilding the guest fixtures and rootfs closures;
  - the VC runtime default in `.vscode/setup-windows-arm64-md.ps1`;
  - the retained runtime facts in `README.md` and in
    `docs/windows-x64-arm64-support-matrix.md`.
- **Sub-project 3:** the exception builders' MSVC 14.44.35207 pin, and the
  tests' pinned Visual Studio 2022 `vcruntime140_1.dll`.
- **Historical documents:** plans and specs under `docs/superpowers/`.

## Stop conditions

Stop and ask the user when any of these happens:

- A third-party dependency cannot work on Python 3.15.
- vswhere no longer reports a complete Visual Studio 2026 instance with the
  required components.
- A gate failure in sub-project 1's domains comes from 14.44-built fixtures
  rather than from the environment.

## Amendments

### 2026-11-20, during execution

The first domain run found three problems that this design did not foresee.
The user ruled on each of them.

1. **dill cannot pickle code objects on Python 3.15.**
   - `multiprocess` pickles with dill. dill 0.4.1, the newest release, reads
     `code.co_lnotab`, which Python 3.15 removed.
   - `QLWinSingleTest` hands lambdas and nested functions to `multiprocess`, so
     every real child fails. In the gate this is 23 Deep `windows_pe` nodes.
   - Decision: `QLWinSingleTest` uses stdlib `multiprocessing`. It takes a
     module-level workload and its arguments, as
     `QLWinSingleTest(workload, *args, **kwargs)`.
   - Every caller is converted in this sub-project. That includes the 22 call
     sites in later domains, and the fakes that later-domain tests substitute
     for the wrapper.
   - A fast `domain_core` test rejects lambda and nested-function workloads.
   - This amends the rule that sub-project 1 must not change later domains:
     their callers change form, not behavior. Their guest nodes run in
     sub-projects 2 and 3. Here, fixture-free fast nodes and the guard test
     cover the conversion.
   - Qiling's `pyproject.toml` keeps its `multiprocess` dependency, which
     upstream Qiling declares.
2. **The base interpreter lacks psutil.**
   - Fourteen `core` controller tests start the base interpreter
     (`sys._base_executable`) outside the virtual environment. The lane startup
     hook in that child imports psutil.
   - Decision: `.vscode/setup.ps1` installs psutil into that base interpreter
     and verifies the import. The README prerequisites say so.
3. **Deep `core` requires r2libr.**
   - Its `requires_r2` nodes fail closed without r2libr, and `setup.ps1`
     installed only the `test` extra.
   - Decision: `setup.ps1` installs Qiling with `[test,RE]` and reports the
     installed r2libr version.

The plan's step for finding empty domains also needed a collected manifest. The
gate now proves an empty domain with a live run, which collects for real: pytest
finds no items and exits with 5, so the controller stops with `windows
collection failed`, and the run's discovery receipts show `items: []` and exit 5.
