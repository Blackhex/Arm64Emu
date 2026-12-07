# Arm64Emu

Windows x64 development workspace for Qiling and its local Unicorn backend.
The `Qiling/` and `Unicorn/` Git submodules record independent upstream revisions.
Qiling's nested rootfs submodule uses the `Blackhex/qiling-rootfs` fork;
Unicorn also declares an optional upstream documentation submodule.
Qiling supports Windows PE and Windows shellcode on x86, x64 and ARM64, and
the bounded explicit ARM64EC hybrid PE path. Windows ARM32 is not supported.
Native ARM64 uses the ARM64 view of supported ARM64X dependencies; real ARM64X
evidence uses an ARM64-header hybrid image, not marker-machine ARM64EC/ARM64X
images. Execution of those marker-machine images is not established.

## Prerequisites

- Git, PowerShell 7 (`pwsh`), and x64 Python 3.15 with the `py` launcher. On
  Python 3.15, `windows-curses` is not installed because it has no 3.15 build,
  and `python-fx` is not installed because its pinned Pillow 10 dependency has
  no 3.15 build. Windows PE emulation uses neither. Only the interactive report
  viewer of `qltool qltui` is unavailable.
- `.vscode/setup.ps1` installs Qiling with its `test` and `RE` extras into
  `.venv`. It also installs `psutil` into the base Python 3.15 interpreter,
  because test supervision starts that interpreter outside the virtual
  environment.
- For Qiling test tasks, a **non-packaged PowerShell 7** (MSI or ZIP install,
  not the Microsoft Store app) must be the first `pwsh` on the `PATH` that VS
  Code uses. A Store PowerShell process cannot be assigned to the test Job, so
  tests that launch nested `pwsh` fail with `AssignProcessToJobObject` access
  denied. The winget `Microsoft.PowerShell` 7.7 package installs the packaged
  MSIX build, so use the release MSI or the `win-x64.zip` instead.
- Visual Studio Build Tools 2026, or another Visual Studio 2026 edition, with
  these components: `Microsoft.VisualStudio.Workload.VCTools`,
  `Microsoft.VisualStudio.Component.VC.Tools.x86.x64`,
  `Microsoft.VisualStudio.Component.VC.Tools.ARM64`,
  `Microsoft.VisualStudio.Component.VC.Tools.ARM64EC`,
  `Microsoft.VisualStudio.Component.VC.CMake.Project` and
  `Microsoft.VisualStudio.Component.Windows11SDK.26100`. The tasks and build
  scripts find it with `vswhere`; earlier Visual Studio versions are not
  supported.
- Internet access for initial Python dependencies and Qiling rootfs fixtures.

After cloning this parent repository, initialize its source submodules:

```powershell
git submodule update --init
```

Open this root folder in VS Code. Build output goes into `build/`, and the
shared Python environment goes into `.venv/`; neither is tracked by Git.

## Workspace Cleanup

`git clean -fdx` is destructive across the checkout where it is run. In this
workspace it removes `.venv/`, `build/`, ignored Windows ARM64 rootfs closures,
local caches, generated exception matrices, and test evidence. Running it in
the `Qiling/`, `Qiling/examples/rootfs/`, or `Unicorn/` submodules has the same
effect on that submodule's ignored files. Review `git clean -ndx` first and
archive certification evidence or private fixture inputs that are not present
in another source of truth.

After a clean, run `.vscode/setup.ps1`, initialize the rootfs submodule with
`Setup/Qiling rootfs`, and recreate the derived PE fixture tree with
`.venv\Scripts\python.exe -m tests.tools.core_fixtures prepare-windows-pe` from
`Qiling/`. Restore or recollect the private x86 and x86-64 DLLs and registry
hives into `build\qiling-pe-fixtures`; `Setup/Qiling rootfs` alone does not
populate this ignored runtime tree. Rebuild the required host and guest tasks,
then restore the private static Windows ARM64 `System32` and registry inputs
with `Setup/Windows ARM64 rootfs`. Restore the pinned UCRT from the URL
documented below if `build/` was removed. The dynamic and ARM64EC setup tasks
can then rebuild their closures from retained static/root inputs and installed
Build Tools. `Verify/... rootfs` tasks only verify installed fixtures; they do
not replace missing private acquisitions or deleted historical evidence.

## Tasks

Qiling test tasks invoke the live controller without opting out of test-data
isolation, so they stop at its default guard. The exceptions are
`Test/Qiling/Smoke/Release/AllowUnisolated` and the
`Test/All/Smoke/Release/AllowUnisolated` aggregate, which pass
`-AllowUnisolated` explicitly. Focused task dependencies can build or verify
fixtures before reaching that guard.

The canonical guest fixtures in `build/guests/` and the Windows ARM64 rootfs
closures under `Qiling/examples/rootfs/` are MSVC 14.52 builds with the
`Microsoft.VC145.CRT` runtime from Visual Studio Build Tools 2026. The guest
`Build/Qiling/Test/Windows ...` and `Setup/Windows ...` tasks rebuild them in
place, except `Setup/Windows ARM64 rootfs`, which needs the original Windows
ARM64 `System32` and registry inputs. Check the static rootfs against a rebuilt
`hello.exe` with `Verify/Windows ARM64 rootfs` instead.
`Setup/Windows ARM64EC runtime rootfs` uses the retained static rootfs, prefers
the pinned UCRT when `build/windows11-arm64-23h2-ucrt/ucrtbase.dll` exists,
and discovers the installed Build Tools 2026 VC runtime when the static
`System32` lacks it. Explicit `-System32`, `-Ucrt` and `-VcRuntimeDirectory`
inputs remain supported and override same-named acquisition files. The task
can therefore regenerate the ARM64EC runtime closure without an SDD staging
worktree. The ARM64EC exception builders require MSVC 14.52.37025 and Windows
SDK 10.0.28000.0. They
write only fresh private `RunId` roots and never rebuild the canonical fixtures.
The `arm64ec_exceptions` Deep and Certification tiers read one validated
12-identity matrix root named by `QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_BUILD_ROOT`.
Build that root with a fresh unique `RunId` using
`pwsh -NoProfile -File .vscode/build-windows-arm64ec-exception-matrix.ps1 -RunId <unique-id> -Topology All -RuntimeLibrary All -Optimization All`,
set the variable to the absolute `build/windows-arm64ec-exception-matrix/<unique-id>`
path, and run the controller with `-AllowUnisolated`; the
`Test/Qiling/Windows ARM64EC Exceptions` tasks alone do not do this.
Certification additionally needs fresh run, results and process-claims roots,
which the controller creates when they are unset.
A copy of the MSVC 14.44 fixtures, with a `SHA256SUMS.txt` manifest, is kept in
`build/fixture-archive-msvc14.44/` as a historical reference.

A `build/` tree that an older Visual Studio generator configured must be
reconfigured once with `--fresh`, which removes only `build/CMakeCache.txt` and
`build/CMakeFiles/`:
`pwsh -NoProfile -File .vscode/run-cmake.ps1 --fresh -S Unicorn -B build -G "Visual Studio 18 2026" -A x64 -DUNICORN_BUILD_TESTS=ON -DBUILD_SHARED_LIBS=ON`.

| Task | Result |
| --- | --- |
| `Build/Unicorn/Host/Release` / `Build/Unicorn/Host/Debug` | Build only the native Unicorn host backend. |
| `Build/Qiling/Host/Release` / `Build/Qiling/Host/Debug` | Install editable Qiling and its dependencies, and verify the existing local backend without building Unicorn. Requires the matching Unicorn host configuration to have been built once. |
| `Build/Host/Release` / `Build/Host/Debug` | Build Unicorn first, then prepare and verify Qiling against that host backend. |
| `Build/Qiling/Test/Release` / `Build/Qiling/Test/Debug` | Build every backend-independent Windows guest binary used by the configured Qiling tests. Both tasks produce the same guest outputs. |
| `Build/All/Release` / `Build/All/Debug` | Build the selected host environment and all Qiling guest test binaries. Release is the default build. |
| `Build/Qiling/Test/Windows ARM64 C MT` | Build the guest `/MT` ARM64 PE sample at `build/guests/arm64_windows/hello.exe`, independent of backend configuration. |
| `Build/Qiling/Test/Windows ARM64 C MD` | Build the separate `/MD /arch:armv8.0` ARM64 PE sample at `build/guests/arm64_windows_md/hello.exe`, independent of backend configuration. |
| `Build/Qiling/Test/Windows ARM64 C++` | Build all eight ARM64 C++ sample variants under `build/guests/arm64_windows_cpp`, covering `/MT` and `/MD` across the four supported workloads. |
| `Build/Qiling/Test/Windows ARM64EC Foundation` | Build the no-CRT Windows ARM64EC/x64 foundation sample set under `build/guests/arm64ec_windows`. |
| `Build/Qiling/Test/Windows ARM64EC Runtime` | Build all six normal C/C++ runtime/type identities under `build/guests/arm64ec_windows_runtime`. |
| `Build/Qiling/Test/Windows TSVC` | Build the eight reduced and eight full ARM64/ARM64EC TSVC variants plus the x64 golden reference. |
| `Setup/Windows ARM64 TSVC rootfs` / `Verify/Windows ARM64 TSVC rootfs` | Create or verify the private native TSVC fixture and its exact build identities. |
| `Setup/Windows ARM64EC TSVC rootfs` / `Verify/Windows ARM64EC TSVC rootfs` | Create or verify the private ARM64EC TSVC fixture and selected-view dependency closure. |
| `Run/TSVC/<variant>/{Release,Debug}` | Run one TSVC variant through plain `qltool` emulation, with no time bound. |
| `Test/Qiling/Windows TSVC/<variant\|All>/{Release,Debug}` | Run the golden TSVC guest tests for one variant or all eight, unisolated, with no time bound. |
| `Test/Qiling/Windows TSVC with Coverage/<variant\|All>/{Release,Debug}` | Run the C1/C2 coverage TSVC guest tests for one variant or all eight. |
| `Collect/TSVC hardware goldens` | On native Windows ARM64 only, collect three exact runs for every current executable. |
| `Setup/Windows ARM64EC runtime rootfs` | Regenerate the separately validated ARM64EC runtime dependency closure into `Qiling/examples/rootfs/arm64ec_windows_runtime` from the retained static rootfs, pinned UCRT and installed Build Tools VC runtime. Explicit acquisition overrides remain supported. |
| `Verify/Windows ARM64EC runtime rootfs` | Verify installed runtime identities and dependency closures without original acquisition directories. |
| `Run/Windows ARM64EC runtime/Release` / `Run/Windows ARM64EC runtime/Debug` | Choose a runtime identity and run explicit hybrid mode with its dedicated profile; defaults to uncached execution. |
| `Test/Unicorn/Native/Release` / `Test/Unicorn/Native/Debug` | Run Unicorn's native CTest engine and CPU suites. |
| `Test/Unicorn/Python/Release` / `Test/Unicorn/Python/Debug` | Run the strict Python binding memory-map and callback-exception regressions. |
| `Test/Qiling/Windows ARM64 C MT/Release` / `Test/Qiling/Windows ARM64 C MT/Debug` | Select the Windows ARM64 loader, ABI, state, and static-C domain. |
| `Test/Qiling/Windows ARM64 C MD/Release` / `Test/Qiling/Windows ARM64 C MD/Debug` | Select the native dynamic C runtime domain. |
| `Test/Qiling/Windows ARM64 C++/Release` / `Test/Qiling/Windows ARM64 C++/Debug` | Select the ARM64 C++ runtime domain. |
| `Test/Qiling/Windows ARM64EC Exceptions/Release` / `Test/Qiling/Windows ARM64EC Exceptions/Debug` | Select the ARM64EC exception domain. |
| `Test/Qiling/Windows ARM64EC Foundation/Release` / `Test/Qiling/Windows ARM64EC Foundation/Debug` | Select the ARM64EC foundation domain. |
| `Test/Qiling/Windows ARM64EC Runtime/Release` / `Test/Qiling/Windows ARM64EC Runtime/Debug` | Select the ARM64EC runtime domain. |
| `Test/Qiling/Smoke/Release` / `Test/Qiling/Smoke/Debug` | Select the local Qiling Smoke tier; the complete run is limited to 300 seconds. Accepted at controller level on both backends with explicit unisolated opt-in. |
| `Test/Qiling/Deep/Release` / `Test/Qiling/Deep/Debug` | Select Smoke plus broader, slower local Qiling tests. Accepted at controller level on both backends with explicit unisolated opt-in. |
| `Test/Qiling/Certification/Release` / `Test/Qiling/Certification/Debug` | Select Deep plus exclusive certification workloads, including the 36 ARM64EC compound exception rows. Accepted at controller level on both backends with explicit unisolated opt-in. |
| `Test/All/{Smoke,Deep,Certification}/{Release,Debug}` | Combine the corresponding Qiling tier with configured Unicorn native and Python tests. `Test/All/Smoke/Release` is the default test. A passing editor run of `Test/All/Smoke/Release/AllowUnisolated` requires a non-packaged PowerShell 7 on VS Code's `PATH`. |
| `Run/Release` / `Run/Debug` | Build and run the native Unicorn ARM64 sample and Qiling's Windows ARM64 sample using the same backend configuration. |
| `Run/Windows ARM64/Release` / `Run/Windows ARM64/Debug` | Run the guest `/MT` ARM64 PE sample through Qiling with the selected local Unicorn backend after rootfs verification. |
| `Run/Windows ARM64 MD/Release` / `Run/Windows ARM64 MD/Debug` | Run the guest `/MD` ARM64 PE sample through Qiling with the selected local Unicorn backend after dynamic-rootfs verification. |
| `Run/Windows ARM64 C++/Release` / `Run/Windows ARM64 C++/Debug` | Run the selected ARM64 C++ `/MT` or `/MD` workload through Qiling with the shared C++ profile and selected backend. |
| `Run/Windows ARM64EC/Release` / `Run/Windows ARM64EC/Debug` | Choose one ARM64EC foundation sample and run it through `qltool run --windows-arm64ec` with the selected backend. |
| `Setup/Qiling rootfs` | Initialize Qiling's nested rootfs submodule at its recorded revision. The initial download can be large. |
| `Setup/Windows ARM64 rootfs` | Prepare the Release workspace environment, then prompt for an ARM64 `System32` source directory and a prepared registry-hive directory, and collect the exact DLLs and hives into `Qiling/examples/rootfs/arm64_windows`. This task does not download files or request elevation. |
| `Verify/Windows ARM64 rootfs` | Prepare the Release workspace environment, then re-validate `Qiling/examples/rootfs/arm64_windows` with the strict manifest, DLL hashes, registry hashes, and the current `/MT` sample-derived preload set. |
| `Setup/Windows ARM64 MD rootfs` | Collect the pinned Windows 11 ARM64 UCRT and the `/MD` sample's actual dynamic dependencies into the isolated `Qiling/examples/rootfs/arm64_windows_md` fixture. |
| `Verify/Windows ARM64 MD rootfs` | Re-validate the isolated dynamic fixture, file hashes, and runtime closure without requiring the original source directories. |
| `Setup/Windows ARM64 C++ rootfs` | Collect the pinned Windows 11 UCRT plus the current ARM64 C++ sample-set dependency closure into the isolated `Qiling/examples/rootfs/arm64_windows_cpp` fixture. |
| `Verify/Windows ARM64 C++ rootfs` | Re-validate the installed ARM64 C++ fixture, current sample identities, and their recorded dependency closure without requiring the original source directories. |
| `Setup/Windows ARM64EC rootfs` | Collect the ARM64EC foundation dependencies into the isolated `Qiling/examples/rootfs/arm64ec_windows` fixture. |
| `Verify/Windows ARM64EC rootfs` | Re-validate the installed ARM64EC fixture, sample identities, and dependency closure without requiring original acquisition directories. |
| `Clean/Release` / `Clean/Debug` | Remove native outputs for that configuration, retaining sources and the Python environment. |

### Windows ARM64 TSVC

To collect hardware goldens from a copied build bundle without the source
machine's MSVC or SDK installation, export a receipt on the original build
machine and carry its printed SHA-256 through a trusted channel separate from
the bundle:

```powershell
& .\.vscode\collect-tsvc-hardware-goldens.ps1 -WriteBuildReceipt build\tsvc-build-receipt.json
```

On the native Windows ARM64 host, copy the build bundle and receipt into the
checkout, provision both matching TSVC rootfs fixtures, and run:

```powershell
$verifiedDigest = '<lowercase SHA-256 received separately>'
& .\.vscode\collect-tsvc-hardware-goldens.ps1 -BuildReceipt build\tsvc-build-receipt.json -BuildReceiptSha256 $verifiedDigest
```

Use `-BuildRoot` if the copied bundle is outside `build\guests\tsvc`. The
relocated path verifies the pinned receipts against the current checkout inputs,
then hashes the actual build artifacts and app-local VC runtimes. Do not trust
a digest supplied only by the copied bundle. Do not commit the receipt or the
build bundle.

The [TSVC Phase 1 baseline](docs/superpowers/tsvc-phase-1-baseline.md) built
and verified the canonical 17-output matrix and the private native and ARM64EC
fixtures. The focused domain passed 21 Smoke and 29 Deep nodes on each of the
Release and Debug backends.

The baseline distinguishes the original harness failures from the post-review
discovery attempts. The TSVC guest tests cover all eight variants and are
`explicit_only`: only the TSVC test tasks run them. Certification hardware
freshness remains unavailable
until real three-run ARM64 hardware evidence is collected.

Focused Windows domain tasks retain their build and fixture-verification
dependencies. Tier tasks do not build or acquire fixtures. Test aggregates
select one Qiling tier plus the configured Unicorn tasks. The live controller
fails closed by default because test-data isolation is not yet available.
For explicitly accepted non-isolated development runs, invoke
`pwsh -NoProfile -File .vscode\run-qiling-tests.ps1 -Backend Release -Tier smoke -Live -AllowUnisolated -FastWorkers logical`
(the worker budget defaults to `auto`; an explicit positive `-WorkerBudget` only narrows it).
The Python lane/discovery equivalent is `--allow-unisolated`. Windows Job
supervision remains required for Python lanes. Child handles created through
Python's `_winapi.CreateProcess` hook are captured before resume; native
process creation, including direct `ctypes` calls, is not exhaustively audited.
Resident memory is sampled, not capped by a hard limit; short-lived peaks can
be missed. Live combined receipts record these limitations. Native Unicorn
CTest tasks request a 3-GiB hard working-set cap in instrumented native test
cases and sample the process tree, reporting observed threshold breaches only
after CTest exits. Other descendants may not have that cap, and descendant
exit accounting remains incomplete. Build dependencies run before this
sampler starts. These options do not make untrusted workloads safe. Use a
non-packaged PowerShell 7: a Microsoft Store PowerShell process cannot be
assigned to the test Job, so nested `pwsh` launches fail.

During a live run the runner keeps MSVC telemetry helpers, `vctip.exe`,
running outside the test Job. A compiler starts its helper when none of that
file version is running, and the helper outlives the build: started by a
test's compile, it would stay in the test Job after the phase and fail the run
as an unclassified native member. A compiler reuses a running helper of its
version instead. Before the lane starts, the runner finds every
`VC\Tools\MSVC\<version>\bin\Hostx64\x64\vctip.exe` in the Visual Studio 2026
installations that vswhere reports, whichever toolset a guest builder
validates or pins. For each distinct vctip.exe file version it starts
`vctip.exe -timeout:0` hidden from the highest toolset that has it, unless a
helper of that image already runs for the current user. It records each
helper it started under `build/test-runs/qiling-vctip/`, stops only those
helpers when the run ends, and at its next start stops helpers that an
interrupted run left behind. A helper that already runs when a run starts, such
as one an ARM64-target compile left from `Hostx64\arm64\vctip.exe` or one
started without `-timeout:0`, may exit during the run. Stop such a helper
before a long Deep run.

`Test/All/Smoke/Release/AllowUnisolated` is the explicitly opted-in editor
aggregate for trusted local workloads. The default aggregate remains guarded.
Native tasks retain per-run CTest logs and `native.json` receipts under
`build/test-runs/unicorn`. Qiling lane phases keep their pytest temp
directories and per-phase `TEMP`/`TMP` under the ignored `build/qlp`; see the
[testing overview](docs/testing-overview.md#phase-temp-directories).

Every test suite sizes its workers as the lower of the logical processor count
(including SMT) and the number of measured per-worker memory estimates that fit
in the available physical memory measured at plan/launch time, after a 512-MiB
coordinator reserve. The heavy-worker, fast-worker and native CTest estimates
are derived from passing receipts and checked in with their provenance in
`Qiling/tests/manifests/measurements.json`. There is no fixed worker cap. The
sampled process-tree limit is the measured available physical memory, and the
3.5-GiB per-process limit remains a hard sampled guard. Smoke's overlapping
heavy workers keep their estimates; fast work gets the remaining CPUs and
memory. Sampled limits still detect actual usage exceeding those estimates.

### Local Acceptance Results

The final local acceptance root, `build/test-runs/acceptance/20261118-main-27`
(a local ignored artifact), passed every gate against an unchanged, frozen
source fence. It used explicit unisolated opt-in and automatic resource-fitted
workers on a 32-logical-CPU, 64-GB host, with pytest 8.4.2, pytest-xdist 3.8.0
and psutil 7.2.2.

| Gate | Release | Debug |
| --- | --- | --- |
| Collection, two runs per backend | 4,773 identical unique nodes | 4,773 identical unique nodes |
| Smoke, three consecutive runs of 3,119 nodes | 162.72, 159.31, 158.33 s | 161.39, 162.46, 158.79 s |
| Deep, 4,743 nodes | 2,671.43 s, 20 heavy workers | 2,676.33 s, 21 heavy workers |
| Certification, 4,773 nodes and 36 compound rows | 4,433.40 s, 21 heavy workers | 4,516.05 s, 21 heavy workers |

Every run passed all selected nodes except the two expected
`tests/test_struct.py` `test_wchar[windows]` and `test_wchar_array[windows]`
xfails, which receipts record as skipped. Receipt audits found every selected
node exactly once, with no retries, failures or undeclared child exits.
Smoke allocated 32 fast workers and overlapped one heavy with 31 fast workers.
Sampled peak process-tree memory was about 9.6–9.9 GB in Smoke's overlapped
phases, 34.8/35.1 GB for Deep and 36.9/34.3 GB for Certification
(Release/Debug). Every Smoke run stayed
within its 300-second bound; Deep and Certification have a 21,600-second bound.
With the former two heavy workers, Deep took about 11,100 seconds (Release) and
11,736 seconds (Debug). Strict build-provenance validation still requires the
recorded SDK inputs.

Through the editor aggregate, with a non-packaged PowerShell 7 first on VS
Code's `PATH`, `Test/All/Smoke/Release/AllowUnisolated` passed. Unicorn native
CTest passed all 12 Release tests in 9.50 seconds with a resource-fitted
allocation recorded in `native.json`, and the Unicorn Python task passed. Qiling
Smoke passed 3,119 nodes (3,117 plus the two wchar xfails) in 139.48 seconds.
Earlier attempts under the Store `pwsh` alias failed 88
`tests/test_pytest_workspace.py` nodes that launch nested `pwsh` with
`AssignProcessToJobObject` access denied.

See the [testing overview](docs/testing-overview.md). Qiling's Windows sample
should print `Hello, World!`; no ARM64 hardware is needed.

## Qiling Core Test Fixtures

Use private Windows fixtures and preserve their source binaries and hives.
The default live gate and explicit non-isolated opt-in described above apply
even when fixtures are ready.

### Windows x86 and x86-64 PE fixtures

The PE Deep tests need pinned Qiling sample files and separately supplied
Windows DLLs and registry hives. Prepare a private fixture outside the Qiling
source tree, using appropriately licensed x86 and x86-64 Windows sources with
the DLLs required by the collector and six prepared hives for each architecture.
The source directories must be separate from the destination. Replace the
placeholder paths below:

```powershell
$python = (Resolve-Path .\.venv\Scripts\python.exe).Path
$env:QL_WINDOWS_ROOTFS_ROOT = Join-Path (Get-Location).Path 'build\qiling-pe-fixtures'
$x86System32 = 'C:\path\to\x86\System32'
$x86Registry = 'C:\path\to\x86\registry'
$x64System32 = 'C:\path\to\x64\System32'
$x64Registry = 'C:\path\to\x64\registry'

Push-Location .\Qiling
try {
  & $python -m tests.tools.core_fixtures prepare-windows-pe
  if ($LASTEXITCODE -ne 0) { throw 'PE fixture preparation failed' }
  & $python examples\scripts\dllscollector.py --arch x86 --system32 $x86System32 `
    --registry $x86Registry --rootfs (Join-Path $env:QL_WINDOWS_ROOTFS_ROOT 'x86_windows')
  if ($LASTEXITCODE -ne 0) { throw 'x86 runtime collection failed' }
  & $python examples\scripts\dllscollector.py --arch x8664 --system32 $x64System32 `
    --registry $x64Registry --rootfs (Join-Path $env:QL_WINDOWS_ROOTFS_ROOT 'x8664_windows')
  if ($LASTEXITCODE -ne 0) { throw 'x86-64 runtime collection failed' }
  foreach ($fixture in @('x86_windows_runtime', 'x8664_windows_runtime')) {
    & $python -m tests.tools.core_fixtures verify --fixture $fixture
    if ($LASTEXITCODE -ne 0) { throw "PE fixture verification failed: $fixture" }
  }
} finally {
  Pop-Location
}
```

The preparation command copies files from the pinned rootfs Git objects; it
does not extract the encrypted PE archives. The collector records hashes for
the supplied DLLs and hives, and verification checks both those hashes and the
pinned files. Keep runtime files and hives private and do not commit them.
The fixture location is selected by `QL_WINDOWS_ROOTFS_ROOT`.

The rootfs fork still contains archived malware samples. Their tests and
the test-only archive extractor have been removed; the archives can still be
copied during fixture preparation. Do not extract or execute them on a shared
machine. The remaining tests do not establish that the rootfs is malware-free.

## Local Backend

Upstream Qiling pins the packaged Unicorn dependency to `2.1.3`. Setup respects
that metadata when installing dependencies, without editing either submodule.
The root tasks explicitly override runtime imports with
`PYTHONPATH=Unicorn/bindings/python` and select `build/Release` or `build/Debug`
through `LIBUNICORN_PATH`, so they execute the checked-out Unicorn sources
instead of the dependency wheel. Outside these tasks, set both variables to
absolute workspace paths to select the same local backend.

Build verification checks Qiling's editable import, Unicorn's source import,
the actual DLL loaded by ctypes, and ARM64 support. `pip check` validates the
installed dependency metadata; the integration tests exercise compatibility
with the overridden source backend. This does not establish compatibility with
Qiling's entire supported platform set.

The Windows ARM64 guest build is separate from the backend configuration. It
emits the default `/MT` sample under `build/guests/arm64_windows`, while the
separate `Build/Qiling/Test/Windows ARM64 C MD` task emits the `/MD` guest under
`build/guests/arm64_windows_md`. `Run/Windows ARM64/*`,
`Test/Qiling/Windows ARM64 C MT/*`, `Run/Windows ARM64 MD/*`, and
`Test/Qiling/Windows ARM64 C MD/*` switch only the local Unicorn DLL through
`LIBUNICORN_PATH=build/Release` or `build/Debug`.

To verify an existing build without reinstalling Python dependencies:

```powershell
& ./.vscode/setup.ps1 -Configuration Release -VerifyOnly
& ./.vscode/setup.ps1 -Configuration Debug -VerifyOnly
```

The build tasks do not fetch or reset the source submodules. Their gitlinks
record commits, not uncommitted edits: commit and publish submodule changes
separately before recording updated revisions in the parent repository.

## Windows ARM64 Rootfs

The local `Qiling/examples/rootfs/arm64_windows` directory is populated with
files from Microsoft's official
[Windows 11 ARM64 ISO](https://www.microsoft.com/en-us/software-download/windows11arm64).
This rootfs is now runnable for one narrow, verified scenario: the local `/MT`
ARM64 `hello.exe` sample running through Qiling's native ARM64 PE view with the
workspace Unicorn backend. It is not a general Windows compatibility claim.

- Source: Windows 11 25H2 English, image index 1 (Home), build `26200.8037`.
- ISO: `Win11_25H2_English_Arm64_v2.iso`, 7,994,415,104 bytes. Its SHA-256 matched
  Microsoft's published value:
  `638AA2C88E94385B00F4F178D071E3DF0B7D9E335577A83BD533B7F2EB65ADF0`.
- Payload: 3,218 unmodified System32 DLLs, approximately 2.36 GiB, and five
  genuine offline registry hives. Every copied DLL and hive was hash-checked
  against the extracted image.
- `HARDWARE` is an explicitly empty hive created with Microsoft's offline
  registry API. The installation image does not contain this boot-generated
  hive; no x64 host hardware values were copied. Qiling's registry loader can
  parse all six prepared hives, but hardware registry contents are not modeled.
- The previously built `/MT` ARM64 sample and its map were copied under `bin/`
  during acquisition only; the live build, verify, run, and test tasks use the
  current outputs at `build/guests/arm64_windows/hello.exe` and `.map`.
- Large media and extracted sources remain in
  `D:/Arm64Emu-cache/windows-arm64`; no Windows installation, boot, or elevation
  was needed. This is a local acquisition note, not a runtime requirement.

The local [acquisition manifest](Qiling/examples/rootfs/arm64_windows/acquisition-manifest.json)
still records the broader copied payload hashes and origins, and the strict
[runtime manifest](Qiling/examples/rootfs/arm64_windows/windows-manifest.json)
now validates the exact `/MT` sample dependency set. At present that manifest
contains exactly three preloaded DLLs: `ntdll.dll`, `KernelBase.dll`, and
`kernel32.dll`, each accepted as `arm64x-native` with CHPE metadata version 2.
The ISO/rootfs acquisition note stays at build `26200.8037`, but the structured
runtime manifest records the actual DLL file versions separately: `kernel32.dll`
is `10.0.26100.7920`, while `KernelBase.dll` and `ntdll.dll` are `10.0.26100.8036`.
It does not preload `ucrtbase.dll` or `mscoree.dll` for this sample.

The effective default Unicorn ARM64 CPU model reported by `Uc.ctl_get_cpu_model()`
in this workspace is `UC_CPU_ARM64_A72` (`2`). The focused Windows ARM64 tasks
run with the checked-out Unicorn Python bindings and either the Release or Debug
workspace DLL, so guest coverage and backend configuration stay explicit.

Typical non-interactive verification and run commands are:

```powershell
pwsh -NoProfile -File ./.vscode/build-windows-arm64.ps1
& ./.venv/Scripts/python.exe ./Qiling/examples/scripts/dllscollector.py --arch arm64 --rootfs ./Qiling/examples/rootfs/arm64_windows --sample ./build/guests/arm64_windows/hello.exe --verify-only
$env:PYTHONPATH = "$PWD/Unicorn/bindings/python"
$env:LIBUNICORN_PATH = "$PWD/build/Release"
& ./.venv/Scripts/python.exe ./Qiling/qltool run -f ./build/guests/arm64_windows/hello.exe --rootfs ./Qiling/examples/rootfs/arm64_windows --verbose off
```

The current pytest acceptance nodes are
`tests/test_pe.py::TestPe::test_pe_win_arm64_hello_static[uncached]` and
`tests/test_pe.py::TestPe::test_pe_win_arm64_hello_static[cold-warm-cache]`.
Both are Deep nodes and passed in the final Deep and Certification runs on
both backends.

## Windows ARM64 Dynamic CRT

The native C Hello World also has a separate `/MD /arch:armv8.0` build. It uses
normal CRT startup and real Windows 11 ARM64 UCRT formatting on Cortex-A72.
`Debug` selects the host Unicorn DLL; both backend configurations use the same
release-CRT `/MD` guest, not `/MDd`.

Run `Build/Qiling/Test/Windows ARM64 C MD`, then `Setup/Windows ARM64 MD rootfs` once.
The setup is implemented by [.vscode/setup-windows-arm64-md.ps1](.vscode/setup-windows-arm64-md.ps1),
and run/test use the opt-in profile
[Qiling/examples/profiles/windows_arm64_md.ql](Qiling/examples/profiles/windows_arm64_md.ql).
The setup requires the retained, Microsoft-signed Windows 11 23H2 ARM64
`ucrtbase.dll` with SHA-256
`5e693cedd61141542b3ba319cf24d91d2915ee27ed6b1a0b8e11b5d289359cf9`, downloaded
from <https://msdl.microsoft.com/download/symbols/ucrtbase.dll/15FCE4811f3000/ucrtbase.dll>,
and retained locally at `build/windows11-arm64-23h2-ucrt/ucrtbase.dll`. The
script rejects mismatched downloads by hash. It also requires the ARM64 VC
runtime directory. It reuses copies of existing ARM64 Windows system files and
hives; nothing is collected into the static fixture. The setup script's
`-System32`, `-Registry`, `-Ucrt`, and `-VcRuntimeDirectory` options select
explicit sources, while `-VerifyOnly` checks the installed fixture without
requiring those source directories.

Use `Run/Windows ARM64 MD/Release` or `Run/Windows ARM64 MD/Debug` to run it.
The matching `Test/Qiling/Windows ARM64 C MD/*` tasks target native initialization,
formatting, normal exit, and uncached/cold/warm acceptance using the same
native CRT profile; those test tasks remain blocked as noted above.

Dynamic outputs live under `build/guests/arm64_windows_md`; runtime files live
under `Qiling/examples/rootfs/arm64_windows_md`. Both are private, ignored
local artifacts. The profile is opt-in. Explicit `CALL` overrides still replace
APIs. `ENTER` and `EXIT` observers use declared prototypes and native return
timing. Unknown native prototypes can still be observed with address hooks. Do
not distribute Microsoft binaries or hive contents. This verifies the selected C
workload, not general C++, exception unwinding, or arbitrary Windows 11 DLL
compatibility.

## Windows ARM64 C++

The C++ workflows build the same sources with `/MT` and `/MD`, using
`/EHsc /GR /arch:armv8.0`. Choose Hello World, type/lifetime checks, or
exception/RAII checks in `/Od` or `/O2` form. Both linkage choices are available
with the Release and Debug host backends; those backends do not select debug
CRT linkage.

Run `Build/Qiling/Test/Windows ARM64 C++`, then `Setup/Windows ARM64 C++ rootfs`.
Use `Run/Windows ARM64 C++/Release` or `Run/Windows ARM64 C++/Debug` and select
the linkage and workload. The matching `Test/Qiling/Windows ARM64 C++/*` tasks include
both linkages, native context probes, and per-build cold/warm checks.

C++ outputs are isolated below `build/guests/arm64_windows_cpp/MT` and `MD`.
The private fixture is `Qiling/examples/rootfs/arm64_windows_cpp`; setup records
each sample's dependencies and their union. `/MT` does not force-load DLLs
needed only by `/MD`.

The build task calls [.vscode/build-windows-arm64.ps1](.vscode/build-windows-arm64.ps1)
with `-SampleSet Cpp`. The setup and verify tasks call
[.vscode/setup-windows-arm64-md.ps1](.vscode/setup-windows-arm64-md.ps1) with
`-SampleSet Cpp`, and verification adds `-VerifyOnly` so it stays independent of
the original source directories. That setup script also accepts an optional
`-SampleManifest` override for a different `samples.json`, along with the same
`-System32`, `-Registry`, `-Ucrt`, `-VcRuntimeDirectory`, and `-Rootfs` source
overrides used for explicit collection. The run tasks use the opt-in profile
[Qiling/examples/profiles/windows_arm64_cpp.ql](Qiling/examples/profiles/windows_arm64_cpp.ql).
Use the existing pinned Windows 11 23H2 ARM64 `ucrtbase.dll` retained at
`build/windows11-arm64-23h2-ucrt/ucrtbase.dll`; the dynamic CRT section above
records its concrete version, hash, and download source.

The C++ profile opts into required native runtime modules and the bounded ARM64
exception path. It does not enable general ARM64EC guests, software SEH,
unhandled-exception parity, GUI applications, or an entire Windows system.

## Windows ARM64EC Foundation

The ARM64EC workflows are opt-in and separate from the ordinary x64, ARM64,
dynamic CRT and C++ paths. Build the generated fixtures with
`Build/Qiling/Test/Windows ARM64EC Foundation`, then run `Setup/Windows ARM64EC rootfs` once.
The setup uses the same private Windows ARM64 acquisition inputs as the existing
Windows workflows plus the guest-built peer DLLs, and `Verify/Windows ARM64EC
rootfs` validates an installed fixture without requiring those source directories.

`Run/Windows ARM64EC/Release` and `Run/Windows ARM64EC/Debug` invoke
`Qiling/qltool run --windows-arm64ec` and prompt for one sample:
`mixed-image`, `ec-exe-x64-dll`, or `x64-exe-ec-dll`. The equivalent explicit
Python construction is:

```python
from qiling import Qiling
from qiling.arch.models import ARM64_CPU_MODEL
from qiling.const import QL_VERBOSE

ql = Qiling(
  ["build/guests/arm64ec_windows/mixed-image/fixture.exe"],
  "Qiling/examples/rootfs/arm64ec_windows",
  windows_arm64ec=True,
  cputype=ARM64_CPU_MODEL.ARM64_A72,
  verbose=QL_VERBOSE.OFF,
  libcache=False,
)
ql.run(timeout=120_000_000)
```

This foundation deliberately uses no CRT startup and runs uncached on Cortex-A72.
`--libcache`, debugger modes, coverage collection, custom profiles, shellcode,
multithreaded execution, and non-A72 CPU selections are unsupported for ARM64EC
foundation runs and fail before partial work is reported as success. A hybrid
CLI run must observe guest termination; a default zero OS exit field alone is
not accepted as success.

The explicit ARM64EC hybrid path now has three bounded layers in this workspace:
the preserved Stage 1 no-CRT foundation, the measured Stage 2 runtime/type and
cache slice, and the Stage 3 compound standard C++ exception matrix. The
matrix was first integrated on MSVC 14.44 at parent `c49332bd`, Qiling
`b977f161`, and Unicorn `8e9c1125`. It is now characterized on MSVC toolset
`14.52.37025`, Windows SDK `10.0.28000.0` and VC runtime `14.52.37029.0` at
Qiling `a9c54ec7` and Unicorn `4c3596a6`. This explicit hybrid-mode claim does
not change the native ARM64 support boundary or establish unrestricted
ARM64/ARM64EC parity.

ARM64EC foundation outputs live under `build/guests/arm64ec_windows`; private
installed foundation files live under `Qiling/examples/rootfs/arm64ec_windows`.
The normal-runtime sample set is separate: generated samples and manifests live
under `build/guests/arm64ec_windows_runtime`, and the installed runtime fixture
lives under `Qiling/examples/rootfs/arm64ec_windows_runtime`. Build and setup
reuse the existing scripts with the dedicated `-SampleSet Arm64ECRuntime`
selection; do not commit or redistribute Microsoft DLLs or registry hives.

Exact runtime workflow tasks:

- `Build/Qiling/Test/Windows ARM64EC Runtime`
- `Setup/Windows ARM64EC runtime rootfs`
- `Verify/Windows ARM64EC runtime rootfs`
- `Run/Windows ARM64EC runtime/Release`
- `Run/Windows ARM64EC runtime/Debug`
- `Test/Qiling/Windows ARM64EC Runtime/Release`
- `Test/Qiling/Windows ARM64EC Runtime/Debug`

The VS Code picker is `windowsArm64EcRuntimeSample` and accepts exactly these
six literal IDs:

- `MT/c-hello`
- `MD/c-hello`
- `MT/cpp-hello`
- `MD/cpp-hello`
- `MT/cpp-types`
- `MD/cpp-types`

The runtime run tasks always use the explicit hybrid path:
`--windows-arm64ec` plus the dedicated
[runtime profile](Qiling/examples/profiles/windows_arm64ec_runtime.ql).
They default to uncached execution because they do not pass `--libcache`;
add `--libcache` manually for the bounded cold/warm cache path.

```powershell
pwsh -NoProfile -File ./.vscode/build-windows-arm64.ps1 -SampleSet Arm64ECRuntime
```

```powershell
$env:PYTHONPATH = (Resolve-Path 'Unicorn/bindings/python')
$env:LIBUNICORN_PATH = (Resolve-Path 'build/Release')
pwsh -NoProfile -File ./.vscode/setup-windows-arm64-md.ps1 -SampleSet Arm64ECRuntime -VerifyOnly
```

```powershell
$env:ARM64EMU_WORKSPACE = (Resolve-Path '.')
$env:PYTHONPATH = (Resolve-Path 'Unicorn/bindings/python')
$env:LIBUNICORN_PATH = (Resolve-Path 'build/Release')
./.venv/Scripts/python.exe Qiling/qltool run `
  -f build/guests/arm64ec_windows_runtime/MD/cpp-types/sample.exe `
  --rootfs Qiling/examples/rootfs/arm64ec_windows_runtime `
  --windows-arm64ec `
  --profile Qiling/examples/profiles/windows_arm64ec_runtime.ql `
  --timeout 300000000 `
  --verbose off
```

The compound exception matrix keeps its 12 identities, ten exception cases and
three cache modes on MSVC 14.52. Certification on Release and Debug accepted
exactly 72 official Cortex-A72 records, 36 per backend, from one private
12-identity build, and each backend half was read back independently. The
x64-frame handler cases stage the Build Tools 2026 `Microsoft.VC145.CRT`
`vcruntime140_1.dll`, file version `14.52.37029.0`, SHA-256
`8aff83cdb6989d2ab849429c9b08d9af0623d7c403149a7d4393ac559a4d741e`. These are
private fixture pins for this matrix, not an arbitrary VC runtime compatibility
claim. The official evidence and the execution rulings are recorded in the
[exception recharacterization spec](docs/superpowers/specs/2026-11-22-arm64ec-exception-recharacterization-design.md#amendments).

Historical validated scope in this workspace (not a current controller receipt):

- The compound exception matrix covers all 12 combinations of `/MT` or `/MD`,
  `/Od` or `/O2`, and `mixed-image`, `ec-exe-x64-dll`, or
  `x64-exe-ec-dll`. Each identity passed uncached, cold, and warm execution on
  both backends: 72 official Cortex-A72 guest records. Every record contains all
  ten same-ISA, cross-ISA, nested, rethrow, RAII, and incomplete-constructor
  cases with native handler/unwind, identity, cleanup, register, cache, audit,
  initialization, and qualified-exit evidence.
- ARM64EC runtime/type and cache stage verified within the six-workload scope.
  The verified matrix includes `/MT` and `/MD` C/C++ normal startup and
  type/lifetime workloads, Release and Debug A72 backends, and
  uncached/cold/warm execution.
- ARM64EC Stage 1 covers the three compiler-built no-CRT arrangements:
  `mixed-image`, `ec-exe-x64-dll`, and `x64-exe-ec-dll`. Each backend has the
  expected nine exclusive uncached Cortex-A72 foundation records: three
  baseline, three register-preservation, two patched-FFS, and one rebased
  selected-view run.
- The ARM64EC foundation evidence executes compiler-owned entry, exit,
  fast-forward, and adjustor thunks. It covers concrete integer, floating-point,
  aggregate, and tested eight-argument variadic fixture calls, plus bounce calls,
  shared TEB and last-error state, native `RtlCompareMemory`, selected Arm64X
  views, required initializers, shared guest state, and observed guest exits.
- On both Release and Debug backends, the selected ARM64 C++ matrix passes 78 tests per backend plus 24 exclusive cache records per backend, covering `/MT` and `/MD` across Hello World, type/lifetime, and `/EHsc` exception workloads.
- The six ARM64EC runtime IDs retain separate evidence sets per backend:
  18 runtime records, 9 mixed-cache records, 9 preserved foundation records,
  6 direct CLI identities, and 24 native ARM64 C++ compatibility records.
- Within those selected workloads, native ARM64 C++ output, allocation, RTTI and cross-casts, virtual dispatch, object lifetime, typed and nested catches, cross-function unwinding, rethrow identity, RAII cleanup, and incomplete-constructor cleanup are verified on Cortex-A72.
- The strict runtime manifest verifies exactly three shared preloads for the shared Windows loader path: `ntdll.dll`, `KernelBase.dll`, and `kernel32.dll`.
- Native-only ARM64 mode continues to accept the default AA64 view of selected
  Arm64X dependencies. ARM64EC execution is a separate explicit hybrid opt-in,
  not an alternate ABI path for ordinary native ARM64 runs.
- The retained runtime build uses MSVC toolset `14.52.37025` and Windows SDK
  `10.0.28000.0`. Its UCRT file is version `10.0.22621.7582`, SHA-256
  `5e693cedd61141542b3ba319cf24d91d2915ee27ed6b1a0b8e11b5d289359cf9`;
  `msvcp140.dll` and `vcruntime140.dll` have file version `14.52.37029.0`.
  These private fixture identities do not imply arbitrary runtime-version support.
- Hybrid cache entries use bounded JSON and binary `*.arm64ec-cache1` records;
  the existing native `*.cache2` format is unchanged. Warm loads reconstruct
  current-process state, rebind command-line and heap values, and rerun required
  initializers. Source bytes and modification times remain unchanged.
- Before the Windows-only cutover, compatibility verification passed 831 Stage 1/2 tests, 115 native ARM64
  `/MT` tests, 50 native ARM64 `/MD` tests, 78 native ARM64 C++ tests, 9
  CPU/Linux tests, 28 ordinary x64 tests, 7 binding regressions and 12 native
  CTest executables per backend. The x64 runs retained only the two existing
  broken-wchar skips. Exact publication sets were independently reread.
- VS Code qualification used the task now named `Test/Qiling/Windows ARM64EC Runtime/Debug`
  task. The task-output API was insufficient; the final command, OS exit and
  actual backend were independently attributed, and the concatenated terminal
  output was retained. Six real CLI identities passed separately per backend;
  this does not mean all seven task variants were executed through VS Code.
- Windows ABI startup, process/thread setup, heap alignment, strict import resolution, guest module paths, metadata lookup, and `ExitProcess` are covered by the focused `test_windows_arm64` module and the helper/acceptance tests above.

The measured Stage 2 acceptance used temporary performance-core affinity only
for validation subprocesses. Default tasks, runtime policy and host-wide settings
were unchanged. The Cortex-A72 guest, `300_000_000` microsecond public timeout,
`10_000_000` assertion-runner instruction count, `30_000_000` microsecond
initializer limit and `600` second hybrid child bound were not relaxed.
Unrestricted slower host cores can miss the 30-second initializer deadline;
this is not a host-independent performance guarantee.

For the current parity assessment and the bounded support matrix, see
[docs/windows-x64-arm64-support-matrix.md](docs/windows-x64-arm64-support-matrix.md).

Current limits:

- This is not unrestricted ARM64/ARM64EC parity. The completed Stage 3 matrix
  verifies the selected mixed-stack standard C++ exception cases, identities,
  compiler modes and cache modes; it is not a general Windows compatibility
  claim.
- The preserved foundation tasks remain no-CRT and uncached by default. The
  separate runtime/type scope covers only the six identities above, while the
  exception matrix uses its own 12 identities. Neither adds a general scheduler,
  CFG enforcement, persistent snapshots, debugger integration, or arbitrary
  ARM64EC application compatibility.
- Broad CRT compatibility outside the selected C and C++ workloads is unverified.
- No general STL, threading, software SEH, unhandled-exception parity, full ARM64 unwind-format conformance, driver, GUI, or arbitrary-application compatibility claim is made here.
- The `HARDWARE` hive stays intentionally empty because it is a runtime-generated hive, not a file present in the installation image.

The original MSVC 14.44 matrix, its retained gates, revisions and evidence
locations are recorded in the [compound exception completion report](docs/superpowers/2026-09-27-windows-arm64ec-compound-exception-matrix-completion.md).
The MSVC 14.52 recharacterization is recorded in the Amendments of the
[exception recharacterization spec](docs/superpowers/specs/2026-11-22-arm64ec-exception-recharacterization-design.md#amendments).

The entire local rootfs is Git-ignored; do not commit or redistribute the
Microsoft DLLs, hives, or extracted source payloads.