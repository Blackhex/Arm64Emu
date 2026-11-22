# Canonical Fixtures on MSVC 14.52

Date: 2026-11-20

Status: Approved design for sub-project 2 of 3, implemented on 2026-11-21.
Amended on 2026-11-20 while writing the plan and on 2026-11-21 during
execution; see Amendments.

## Goal

Rebuild the canonical Windows ARM64 and ARM64EC guest fixtures and their rootfs
closures with MSVC 14.52 and its VC runtime, and make their five test domains
pass on that baseline with no Visual Studio 2022 dependency.

## Context

Sub-project 1 ([spec](2026-11-20-workspace-environment-port-design.md)) moved
the workspace to Python 3.15 and Visual Studio Build Tools 2026. It gated only
the `core`, `linux_arm64`, `linux_host` and `windows_pe` domains. The canonical
fixtures are still MSVC 14.44 builds, and the README warns against the tasks
that would rebuild them. A copy of those fixtures, with a `SHA256SUMS.txt`
manifest, is in `build/fixture-archive-msvc14.44/`.

The user's rules from sub-project 1 still apply. A test that depends on Visual
Studio 2022 is ported or removed. No test is marked `xfail`, skipped or kept on
a list of tolerated failures for this reason. The two existing
`xfail(run=False, strict=True)` QL-WCHAR-HOST-WIDTH markers on
`tests/test_struct.py::test_wchar[windows]` and `test_wchar_array[windows]` in
`core` predate this work and stay; Smoke and Deep `core` report them as skipped.

This sub-project adds these domains to the gate:

| Domain | Test files |
| --- | --- |
| `windows_arm64_c_mt` | `tests/test_windows_arm64.py` |
| `windows_arm64_c_md` | `tests/test_windows_arm64_dynamic_crt.py` |
| `windows_arm64_cpp` | `tests/test_windows_arm64_cpp.py`, `tests/test_windows_arm64_cpp_exceptions.py` |
| `arm64ec_foundation` | `tests/test_windows_arm64ec.py`, `tests/test_windows_arm64ec_integration.py` |
| `arm64ec_runtime` | `tests/test_windows_arm64ec_runtime.py` |

Sub-project 3 owns `arm64ec_exceptions`. The paused plan
`2026-11-19-arm64ec-runtime-sample-sets` resumes after sub-project 3, on the
fixtures this sub-project produces.

## Decisions

| Topic | Decision |
| --- | --- |
| Approach | Port first, then rebuild in place with the existing builders and setup script. The archive is the rollback. |
| Windows SDK | The newest installed SDK, which the builder already selects: 10.0.28000.0. No SDK version is pinned. |
| VC runtime source | The default ARM64 redistributable of the Build Tools 2026 installation that vswhere reports. An explicit `-VcRuntimeDirectory` still wins. |
| ARM64EC runtime closure | Keeps explicit-input-only behavior. The rebuild passes the pinned UCRT and the looked-up VC runtime directory explicitly, as the original closure was made. |
| Static ARM64 rootfs | Verified against the new `hello.exe`, not re-acquired. |
| Synthetic toolset trees | Files that this sub-project brings under the retired-name contract move their fake trees to the Build Tools 2026 layout. |

## Verified facts

Checked on 2026-11-20.

**Toolchain**

- Build Tools 2026 18.12 is at
  `C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools`, with MSVC
  14.52.37025.
- Its Windows SDK components are 10.0.26100 and 10.0.28000. Both have ARM64
  `um` and `ucrt` libraries.
- `VC\Auxiliary\Build\Microsoft.VCRedistVersion.default.txt` contains
  `14.52.37025`.
- `VC\Redist\MSVC\14.52.37025\arm64\Microsoft.VC145.CRT` holds `concrt140`,
  `msvcp140`, `msvcp140_1`, `msvcp140_2`, `msvcp140_atomic_wait`,
  `msvcp140_codecvt_ids`, `vccorlib140`, `vcruntime140`, `vcruntime140_1` and
  `vcruntime140_threads`. All have file version 14.52.37029.0.

**Current fixtures**

- Every `build.json` records toolset 14.44.35207 and SDK 10.0.26100.0.
- The closures hold VC runtime 14.44.35211.0:
  - `vcruntime140.dll` in `arm64_windows_md`, `arm64_windows_cpp` and
    `arm64ec_windows_runtime`;
  - `msvcp140.dll` in the last two.
- `kernel32.dll`, `KernelBase.dll` and `ntdll.dll` are byte-identical in the
  static `arm64_windows` rootfs and in all four closures. Their SHA-256 values
  start with `786f4c2d4520`, `6516ddc2e761` and `7ba4a7e971ad`.
- The static rootfs `System32` has no VC runtime DLLs.
- The Windows media cache that the static rootfs came from no longer exists.
- The `arm64ec_windows_runtime` manifest records its sources: the pinned UCRT
  `build/windows11-arm64-23h2-ucrt/ucrtbase.dll`, and the Visual Studio 2022
  redistributable for `vcruntime140.dll` and `msvcp140.dll`.

**Setup script**

`.vscode/setup-windows-arm64-md.ps1` defaults `-VcRuntimeDirectory` to the
Visual Studio 2022 `Microsoft.VC143.CRT` path. How each sample set uses it:

- The C/MD and C++ branches use its value even when the caller does not pass
  it.
- The ARM64EC runtime branch uses it only when it is passed. Tests rely on this:
  without `-Ucrt` and `-VcRuntimeDirectory`, the collector resolves every module
  from `-System32`.
- The ARM64EC foundation rejects it.
- `-VerifyOnly` never reads it.

**Tests**

- Tier selection:
  - Smoke takes fast or smoke nodes, minus certification nodes.
  - Deep takes every node except certification nodes.
  - Certification takes every node.
- `windows_arm64_cpp` has the only certification classes in these domains:
  `TestCppBuild` and `TestCppSetup`.
- The controller takes one `-Domain` per run.
- The five domains' test files import nothing from the exception support module.
- Their SHA-256 constants identify only `ntdll.dll` and two UCRT builds. None
  pins compiler output.
- Tests build only in private sandboxes, from a copy of the builder, and run
  `-VerifyOnly` against the canonical fixtures.
- Retired names (`2022`, `14.44`, `VC143`, `Community`, `Visual Studio 17`)
  occur in these files only:
  - the setup script's default;
  - four lines of a fake Visual Studio 2022 tree in `tests/test_pytest_lane.py`;
  - two lines of a fake toolset in `tests/test_windows_arm64ec_integration.py`.
- `tests/test_pytest_workspace.py` also has a fake `14.44.35207` toolset.

**Exception builders**

Each exception builder checks for toolset 14.44.35207 before it creates any
file. Until sub-project 3, they stop safely.

**Spike**

On 2026-11-20 the builder and the sample sources were copied into a temporary
directory, outside the workspace, and every sample set was built there with
14.52.

- All five sample sets built.
- **Import changes against the 14.44 builds:**
  - Every C and C++ guest gains `kernel32!IsProcessorFeaturePresent`.
  - The `/MD` guests also gain `LoadLibraryExW`, `GetProcAddress` and
    `FreeLibrary`.
  - The ARM64EC runtime `/MT` samples drop `InitializeCriticalSectionAndSpinCount`
    and the four `Tls*` imports.
  - The ARM64EC foundation fixtures keep their sizes and imports.
- **Emulation:** each 14.44 guest and its 14.52 counterpart ran in temporary
  rootfs copies. The 14.52 copies held the 14.52 VC runtime.
  - The 2 C guests, 8 C++ guests, 3 ARM64EC foundation fixtures and 3 ARM64EC
    runtime `/MT` samples exited 0 with identical output.
  - The 3 ARM64EC runtime `/MD` samples stopped at load, because the closure
    manifest records the old sample hashes. Regenerating the closure removes
    that.

## Design

### Pre-check and baseline

1. **Pre-check.** Before anything changes, run one real-child test node for
   each `QLWinSingleTest` caller family that sub-project 1 converted in these
   domains:
   - C++, and C++ exception teardown;
   - dynamic CRT;
   - ARM64EC integration;
   - the runtime cache pair, and the mixed cache matrix.

   The plan names the nodes.

   Some ARM64EC families may be unable to start, because their fixture check
   expects the 14.44 toolset. Those nodes run straight after the rebuild instead,
   before any test is ported. A pickling failure shows up as `PicklingError` or
   "Can't get local object", so it stays recognizable after the rebuild.
2. **Baseline.** Run Deep once for each of the five domains, on the Release
   backend. Run Certification instead of Deep for `windows_arm64_cpp`.
   - These domains have not run on Python 3.15 before. A Python 3.15 failure is
     fixed test-first before the rebuild.
   - Failures caused by the 14.44 fixtures or the missing Visual Studio 2022
     redistributable are recorded as expected RED.
   - The controller stops after a failing fast wave, so a domain's baseline
     covers the nodes that ran.

### VC runtime lookup

- The setup script loses its Visual Studio 2022 default.
- A new function finds the redistributable:
  - It runs vswhere from `${env:ProgramFiles(x86)}\Microsoft Visual
    Studio\Installer\vswhere.exe` with the builder's query,
    `-products '*' -version '[18.0,)' -property installationPath`.
  - For each installation it reads
    `VC\Auxiliary\Build\Microsoft.VCRedistVersion.default.txt`.
  - It resolves exactly one `VC\Redist\MSVC\<version>\arm64\Microsoft.VC*.CRT`
    directory that contains `vcruntime140.dll`.
  - If several installations qualify, the highest redistributable version wins.
- **Where it runs:** only where the old default took effect, which is non-verify
  C/MD and C++ setup without `-VcRuntimeDirectory`. It runs before the script
  reads or writes any fixture file.
- **Protected source:** the script treats the looked-up directory like an
  explicit `-VcRuntimeDirectory` when it checks that the destination does not
  overlap a source.
- **Failures:** if vswhere, an installation, the version file or the CRT
  directory is missing, the script stops. The message names Visual Studio Build
  Tools 2026 and `-VcRuntimeDirectory`.
- **Unchanged behavior:**
  - The ARM64EC runtime and foundation branches.
  - `-VerifyOnly`, so verification still works without Build Tools.

### Contract and test data

- The sub-project 1 contract test
  `test_visual_studio_consumers_share_one_vswhere_query_and_name_no_older_visual_studio`
  lists the setup script as another vswhere consumer. It must contain the
  shared query exactly once and build no Visual Studio path from `ProgramFiles`.
- **Retired-name check.** It also checks these files for `2022`, `14.44`,
  `VC143`, `Community` and `Visual Studio 17`:
  - `.vscode/build-windows-arm64.ps1`, the whole file;
  - `.vscode/setup-windows-arm64-md.ps1`;
  - the seven test files of the five domains;
  - `tests/support/windows_arm64ec.py`, `tests/support/windows_arm64ec_runtime.py`
    and `tests/support/windows_cpp.py`;
  - `tests/test_pytest_lane.py`.
- **Fake toolset trees.** The ones in `tests/test_pytest_lane.py`,
  `tests/test_windows_arm64ec_integration.py` and `tests/test_pytest_workspace.py`
  move to `Microsoft Visual Studio\18\BuildTools` and `14.52.x` names. The code
  under test does not depend on the layout, so only the data changes.
  - This replaces sub-project 1's rule that synthetic toolset names stay, for
    these three files.
  - `tests/test_pytest_workspace.py` itself is not checked, because it holds the
    retired names as test data.

### Fixture rebuild

The rebuild calls the scripts directly, because the VS Code tasks would chain
extra builds. Steps, in order:

1. **Guests.** `build-windows-arm64.ps1` with no arguments (C `/MT`), then with
   `-RuntimeLibrary MD`, `-SampleSet Cpp`, `-SampleSet Arm64EC` and
   `-SampleSet Arm64ECRuntime`.
2. **Closures.**
   - `setup-windows-arm64-md.ps1 -Overwrite` for C/MD, `-SampleSet Cpp` and
     `-SampleSet Arm64EC`. These use the static rootfs `System32` and registry.
   - For `-SampleSet Arm64ECRuntime`, pass
     `-Ucrt build/windows11-arm64-23h2-ucrt/ucrtbase.dll` and
     `-VcRuntimeDirectory` set to the looked-up directory. That is the
     directory the new `arm64_windows_md` manifest records as the source of
     `vcruntime140.dll`.
   - Also pass a `-System32` that holds only `kernel32.dll`, `KernelBase.dll`
     and `ntdll.dll`, copied from the static rootfs. In ARM64EC mode the
     collector refuses an override for a DLL that its `System32` source also
     holds, and the static rootfs holds a `ucrtbase.dll`. The original closure
     was collected the same way, from byte-identical copies of these three DLLs.
3. **Verification.**
   - The static rootfs: `dllscollector.py --arch arm64 --verify-only` with the new
     `build/guests/arm64_windows/hello.exe`.
   - The four closures: `-VerifyOnly`.
   - The ARM64EC foundation build: `build-windows-arm64.ps1 -SampleSet Arm64EC
     -VerifyOnly`.
4. **Record.**
   - The toolset, SDK and VC runtime identities of the new fixtures.
   - That the three Windows DLL hashes are unchanged in every closure.
   - That the archive still matches its `SHA256SUMS.txt`.

The fixtures are ignored by Git, so commits hold only code, tests and
documents.

### Documentation

- **README fixture warning.** It now says three things:
  - the canonical fixtures are MSVC 14.52 builds;
  - the ARM64EC exception tasks still need MSVC 14.44 and stop before writing
    anything until the exception fixtures are characterized again;
  - the 14.44 copy remains in `build/fixture-archive-msvc14.44/`.
- **Retained runtime facts.** In `README.md` (lines 551-554) and
  `docs/windows-x64-arm64-support-matrix.md` (lines 214-217) they become:
  - toolset 14.52.37025;
  - SDK 10.0.28000.0;
  - VC runtime file version 14.52.37029.0.

  The UCRT pin is unchanged.
- **Exception row.** The support matrix notes that the mixed-stack exception row
  was characterized on the MSVC 14.44 builds and awaits re-verification.
- **Qiling sample README.** `Qiling/examples/src/windows/except/README` says to
  compile with Visual Studio Build Tools 2026.
- **Left as they are.** Verification counts elsewhere in the README describe
  past runs.

## Testing

**New `domain_core` tests**

These are `host_tool` tests in `tests/test_pytest_workspace.py`, like
sub-project 1's vswhere tests, because they start PowerShell. They run in Deep
`core`, so they need no Smoke manifest entry.

The first group loads the lookup functions from the setup script, the same way
the exception builders load the builder's discovery function. These tests run
the lookup against the real installation, or against a fake Build Tools tree
that replaces the vswhere query:

- **Real installation:** the lookup returns the ARM64 redistributable of the
  Build Tools 2026 installation that vswhere reports.
- **Default lookup:** it returns the `Microsoft.VC*.CRT` directory of the
  default redistributable version.
- **Several installations:** the highest redistributable version wins.
- **Missing pieces:** a missing vswhere, version file or CRT directory fails
  with the Build Tools 2026 message.

The second group runs a copy of the setup script in a temporary workspace:

- **Explicit directory:** setup run with `-VcRuntimeDirectory` and no vswhere
  never reports a vswhere error.
- **No writes on failure:** a lookup failure leaves an existing destination
  unchanged.
- **Protected source:** setup refuses a destination inside the VC runtime
  directory.

**Existing tests**

The C/MD and C++ setup tests already rely on the default VC runtime. The
baseline should show them failing, and the gate shows them passing.

**Fixing gate failures**

- **A test that pins a 14.44 fact:** port it. Derive the expected value from the
  fixture's own manifest or bytes where possible. Keep a literal only where the
  test deliberately pins a measured fact, and record the measurement.
- **An emulator gap:** write a focused failing test, then fix Qiling or Unicorn.
- **A Python 3.15 problem:** fix it the same way as in sub-project 1.

**Evidence**

- Each RED and GREEN step and each gate run has a controller receipt
  (`combined.json`, `lane.json`).
- The coordinator checks every receipt directly and records it in the progress
  ledger.

## Gate

Sub-project 2 is complete when all of these hold on both backends:

1. The pre-check nodes pass.
2. Smoke and Deep pass for `windows_arm64_c_mt`, `windows_arm64_c_md`,
   `arm64ec_foundation`, `arm64ec_runtime`, `core` and `windows_pe`.
3. Smoke and Certification pass for `windows_arm64_cpp`.
4. The five verification commands in Fixture rebuild pass.
5. The extended contract test passes. It runs in Smoke `core`.
6. If Unicorn changed, `Test/Unicorn/Native/*` and `Test/Unicorn/Python/*` pass.

`windows_pe` is in the gate because it runs
`build/guests/arm64_windows/hello.exe`.

## Out of scope

- **Sub-project 3:**
  - the `arm64ec_exceptions` domain;
  - the exception builders' 14.44.35207 pin;
  - the pinned Visual Studio 2022 `vcruntime140_1.dll` in those tests.
- **The static ARM64 rootfs:** re-acquiring it from Windows media.
- **`Qiling/examples/rootfs/arm64_windows/bin/hello.exe`:** an unused copy from
  2026-09.
- **The archive:** it stays until sub-project 3 is complete.
- **The provenance comment** in `Qiling/examples/src/windows/except/CppHelloWorld.cpp`.
- **Historical documents:** plans and specs under `docs/superpowers/`.

## Stop conditions

Stop and ask the user when any of these happens:

- The rebuild would change a Windows DLL or registry hive identity in a closure.
- vswhere reports no Build Tools 2026 instance with the ARM64 VC runtime
  redistributable.
- A test can pass only by being removed, skipped or weakened.
- An emulator gap needs a design decision beyond a focused fix.
- The archive no longer matches `SHA256SUMS.txt`.
- A baseline failure is neither a Python 3.15 problem nor caused by the 14.44
  fixtures or the missing Visual Studio 2022 redistributable.

## Rollback

Use this if `windows_pe` cannot be made green within this sub-project after the
rebuild:

1. Restore `build/guests/` and the five rootfs directories from
   `build/fixture-archive-msvc14.44/`.
2. Check them against `SHA256SUMS.txt`.
3. Stop and ask the user.

## Amendments

### 2026-11-20, while writing the plan

- **Test cost.** The lookup tests start PowerShell, so they are `host_tool`
  tests rather than fast ones, and they need no Smoke manifest entry. The
  Testing section now says so. It also lists two tests the plan adds: one for
  the real installation and one for the protected source.
- **README recipe.** The README fixture note also gives the explicit ARM64EC
  runtime setup command, because that closure is made from explicit UCRT and VC
  runtime inputs.

### 2026-11-21, during execution

- **Long TEMP and TMP paths.** A TEMP or TMP longer than 260 characters makes
  `GetTempPathW` never return, and `CreateProcessW` calls it when it starts an
  unpackaged executable, such as the Python 3.15 interpreter. The packaged
  Store Python 3.13 did not take that path. The ARM64EC runtime stage fixtures
  set the worker's TEMP and TMP to a 269-character sandbox path, so the
  pre-check hung. They now hand the stage to Python children through `TMPDIR`
  instead (Qiling `2cc78f61`).
- **Pre-existing skips.** The two QL-WCHAR-HOST-WIDTH markers on
  `tests/test_struct.py::test_wchar[windows]` and `test_wchar_array[windows]`
  stay, by user ruling. The no-skip rule covers what this work adds.
- **ARM64EC runtime closure source.** In ARM64EC mode the collector refuses an
  override for a DLL that its `System32` source also holds, so the closure is
  collected from a `System32` that holds only `kernel32.dll`, `KernelBase.dll`
  and `ntdll.dll`. The Fixture rebuild section says so.
- **Builders started with `-Command`.** The test supervisor qualifies a
  compiler helper only through a recognized builder run. It now also recognizes
  `pwsh -Command "& '<builder>' ..."`, with every other provenance check kept,
  by user ruling (Qiling `07b558f4`).
- **Runner-owned VCTIP.** `vctip.exe`, the compiler's telemetry uploader, is
  one process per version that outlives builds. If a compile from a test that
  edits its staged builder, or fails its build by design, starts it inside a
  run, the supervisor cannot qualify it. `vctip.exe -upload:optout` needs
  administrator rights and does not stop the compiler from starting it. By user
  ruling, `.vscode/run-qiling-tests.ps1` keeps one `vctip.exe -timeout:0` per
  `vctip.exe` version outside the supervised run. It reuses one that is already
  running, stops only the ones it started, and cleans up after an interrupted
  run (parent `6cb3a85` and `ee4f617`).
- **Fixture-derived test data.** The 14.52 `vcruntime140.dll` no longer imports
  `strlen` or `wcsncmp`. So four `TestHybridUcrtApiSet` node IDs no longer
  exist. By user ruling, they left `local-smoke.json` and
  `pytest-migration.json`, and the migration statistics were recomputed (Qiling
  `c5b89d6d`). A runtime test that pinned the 14.44 `vcruntime140.dll` layout
  now reads the layout from the fixture's own bytes (Qiling `286883c2`).
