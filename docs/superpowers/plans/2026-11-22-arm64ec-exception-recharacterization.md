# ARM64EC Exception Recharacterization Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Port the ARM64EC exception probe, lifetime slice and 12-identity compound matrix from MSVC 14.44 to MSVC 14.52, re-characterize every compiler/runtime fact, and prove exactly 72 official guest executions on Release and Debug.

**Architecture:** Keep the existing private `RunId` builders, readers, staging code, cache pair and certification APIs. First port and pin tool/runtime discovery, then replace measured 14.44 compiler facts from real 14.52 build bytes, then run uncached/cold/warm diagnostics, the official certification matrix and the domain gates.

**Tech Stack:** Python 3.15, pytest, pefile, Capstone, PowerShell 7, Visual Studio Build Tools 2026, MSVC 14.52.37025, Windows SDK 10.0.28000.0, VC runtime 14.52.37029.0, Qiling and local Unicorn Release/Debug DLLs.

## Global Constraints

- **Starting state:** parent `e44068b`, Qiling `47f2a0d1`, Unicorn `4c3596a6`; all three trees are clean. Work on the existing `master` checkouts. Do not create a worktree, push, merge or reset.
- **Toolchain:** `14.52.37025` from Visual Studio Build Tools 2026 with the SDK `10.0.28000.0`. The exception builders require the exact toolset and SDK because their measured facts are compiler-specific.
- **VC runtime pin:** the ARM64 Build Tools redist is
  `C:/Program Files (x86)/Microsoft Visual Studio/18/BuildTools/VC/Redist/MSVC/14.52.37025/arm64/Microsoft.VC145.CRT`.
  Its `vcruntime140_1.dll` is version `14.52.37029.0`, size 53600, SHA-256
  `8aff83cdb6989d2ab849429c9b08d9af0623d7c403149a7d4393ac559a4d741e`, and Microsoft-signed.
- **Discovery:** every consumer runs its own vswhere query from
  `%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe` with
  `-products '*' -version '[18.0,)'`. No shared helper script.
- **Canonical fixtures:** `build/guests/*` and
  `Qiling/examples/rootfs/{arm64_windows,arm64_windows_md,arm64_windows_cpp,arm64ec_windows,arm64ec_windows_runtime}`
  are read-only. Never invoke a canonical guest build/setup task in this plan.
- **Private exception outputs:** every new probe, lifetime or matrix build uses a fresh safe `RunId` under its existing `build/windows-arm64ec-exception-*` root. Do not reuse a failed or completed output root.
- **Matrix:** exactly 12 identities from linkage `MT|MD`, optimization `Od|O2`, topology
  `mixed-image|ec-exe-x64-dll|x64-exe-ec-dll`; cache modes
  `uncached|cold|warm`; backends `Release|Debug`. The official set is 72 rows.
- **Runtime contract:** preserve Cortex-A72, stable `process_arch=QL_ARCH.X8664`, shared memory, one active guest thread, 300000000 us public timeout, 10000000 instruction count, 30000000 us initializer timeout and 600 s child wall bound. Do not weaken or waive any predicate.
- **No tolerated failures:** no new skips, `xfail`, timeout increase, `/MD` substitution for `/MT`, or weakened assertion. The two pre-existing `test_wchar[windows]`/`test_wchar_array[windows]` markers remain the only unrelated `core` skips.
- **Measurements:** do not keep a 14.44 value as an alternate. When a fact can be checked structurally, derive it from the generated 14.52 manifest or the module bytes. When the test deliberately certifies a measured identity, record the producing build and replace the literal with the 14.52 value.
- **Test runner:** run Qiling tests only through
  `& .\.vscode\run-qiling-tests.ps1 -Backend X -Tier Y ... -Live -AllowUnisolated -FastWorkers logical`.
  Start a PowerShell 7 session with
  `$env:PATH = 'C:\Users\Blackhex\AppData\Local\Programs\PowerShell\7;' + $env:PATH`.
- **Receipts:** a passing console line is not enough. Read `combined.json` and `windows/lane.json` for every controller run.
- **Git:** local commits only. Commit Qiling changes inside `Qiling/`; update the parent Qiling gitlink only in Task 7. Do not commit generated guests, private roots, Microsoft DLLs, run output or the SDD workspace.
- **Stop conditions:** stop and report `NEEDS_CONTEXT` if a required 14.52 role is absent/ambiguous, a canonical SP2 fixture or retained 14.44 record changes, a tool/runtime identity drifts during an official run, the matrix cannot produce exactly 12 identities or 72 rows, or an emulator gap needs a broader design than a focused owner fix.

---

## Prerequisites

- SP2 is complete at parent `12df8c6`, Qiling `47f2a0d1`, Unicorn `4c3596a6`.
- `.vscode/setup-windows-arm64-md.ps1` can verify the SP2 `arm64ec_windows_runtime` rootfs read-only.
- `C:/Program Files (x86)/Microsoft Visual Studio/18/BuildTools/VC/Redist/MSVC/14.52.37025/arm64/Microsoft.VC145.CRT/vcruntime140_1.dll` exists with the pin above.
- `build/Release/unicorn.dll` and `build/Debug/unicorn.dll` exist.
- The controller accepts Certification only when
  `QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_BUILD_ROOT` points to a validated 12-identity matrix root.

---

### Task 1: Port Toolchain Provenance, VC145 Discovery and Retired-Name Guards

**Files:**
- Modify: `.vscode/build-windows-arm64ec-exception-probe.ps1`
- Modify: `.vscode/build-windows-arm64ec-exception-lifetime.ps1`
- Modify: `.vscode/build-windows-arm64ec-exception-matrix.ps1`
- Modify: `Qiling/tests/support/windows_arm64ec_exceptions.py`
- Modify: `Qiling/tests/test_windows_arm64ec_exceptions.py`
- Modify: `Qiling/tests/test_windows_arm64ec_exception_matrix.py`
- Modify: `Qiling/tests/test_pytest_workspace.py`

**Interfaces:**
- Consumes: the SP2 Build Tools 2026 installation and the current SP3 builders/tests.
- Produces exact shared Python constants in `windows_arm64ec_exceptions.py`:
  `EXCEPTION_TOOLSET_VERSION = '14.52.37025'`,
  `EXCEPTION_WINDOWS_SDK_VERSION = '10.0.28000.0'`,
  `EXCEPTION_VC_RUNTIME_VERSION = '14.52.37029.0'`,
  `EXCEPTION_VCRUNTIME140_1_SHA256 = '8aff83cdb6989d2ab849429c9b08d9af0623d7c403149a7d4393ac559a4d741e'`.
- Produces `discover_exception_vcruntime140_1(*, runtime_directory=None, installations=None, environment=None) -> dict` with exact keys
  `installation`, `directory`, `path`, `file_version`, `size`, `sha256`.
- Produces 14.52 toolset/SDK builder manifests and removes every direct old runtime path/hash from the SP3 files.

- [x] **Step 1: Snapshot protected inputs**

Create a controller-owned fence file beneath
`.superpowers/sdd/2026-11-22-arm64ec-exception-recharacterization/` with SHA-256,
size and mtime for every file under:

- `build/guests/arm64ec_windows/`;
- `build/guests/arm64ec_windows_runtime/`;
- `Qiling/examples/rootfs/arm64ec_windows/`;
- `Qiling/examples/rootfs/arm64ec_windows_runtime/`;
- `build/windows-arm64ec-exception-characterization/20260920T1117518636274Z-entry-prefix-fixed/`;
- the retained 14.44 archive `build/fixture-archive-msvc14.44/`.

```powershell
$fenceRoots = @(
  'build/guests/arm64ec_windows',
  'build/guests/arm64ec_windows_runtime',
  'Qiling/examples/rootfs/arm64ec_windows',
  'Qiling/examples/rootfs/arm64ec_windows_runtime',
  'build/windows-arm64ec-exception-characterization/20260920T1117518636274Z-entry-prefix-fixed',
  'build/fixture-archive-msvc14.44'
)
$records = foreach ($root in $fenceRoots) {
  Get-ChildItem -LiteralPath $root -Recurse -File -Force | ForEach-Object {
    [ordered]@{ path = $_.FullName.Replace((Resolve-Path '.').Path + '\', '').Replace('\', '/');
      sha256 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant();
      size = $_.Length; mtime_ns = $_.LastWriteTimeUtc.Ticks }
  }
}
$fencePath = '.superpowers/sdd/2026-11-22-arm64ec-exception-recharacterization/source-fence-before.json'
New-Item -ItemType Directory -Path (Split-Path -Parent $fencePath) -Force | Out-Null
$fullFencePath = (Resolve-Path (Split-Path -Parent $fencePath)).Path + '\' + (Split-Path -Leaf $fencePath)
$text = ($records | ConvertTo-Json -Depth 4) + "`n"
$stream = [IO.File]::Open($fullFencePath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
try {
  $writer = [IO.StreamWriter]::new($stream, [Text.UTF8Encoding]::new($false))
  try { $writer.Write($text) } finally { $writer.Dispose() }
} finally { $stream.Dispose() }
"fenced $($records.Count) files"
```

The `FileMode.CreateNew` open is intentionally exclusive. If the path exists,
stop rather than overwrite the Task 1 baseline.

- [x] **Step 2: Add RED discovery and retired-name tests**

In `Qiling/tests/test_windows_arm64ec_exceptions.py`, add a small
`TestArm64ECExceptionToolchain` class. Use fake files under `tmp_path` and an
optional `installations` argument so the tests do not need to run vswhere:

```python
def test_exception_vcruntime140_1_discovers_build_tools_2026_redist(tmp_path, monkeypatch):
    installation = tmp_path / 'Microsoft Visual Studio' / '18' / 'BuildTools'
    runtime = installation / 'VC' / 'Redist' / 'MSVC' / EXCEPTION_TOOLSET_VERSION / 'arm64' / 'Microsoft.VC145.CRT'
    version_file = installation / 'VC' / 'Auxiliary' / 'Build' / 'Microsoft.VCRedistVersion.default.txt'
    version_file.parent.mkdir(parents=True)
    runtime.mkdir(parents=True)
    version_file.write_text(EXCEPTION_TOOLSET_VERSION + '\r\n', encoding='utf-8')
    dll = runtime / 'vcruntime140_1.dll'
    dll.write_bytes(b'synthetic')
    expected = {
        'path': str(dll.resolve()), 'file_version': EXCEPTION_VC_RUNTIME_VERSION,
        'size': len(dll.read_bytes()), 'sha256': hashlib.sha256(dll.read_bytes()).hexdigest(),
    }
    with mock.patch.object(exception_support, '_exception_vcruntime140_1_identity', return_value=expected):
        observed = exception_support.discover_exception_vcruntime140_1(installations=[installation])
    assert observed['path'] == expected['path']
    assert observed['sha256'] == expected['sha256']
```

Add negative cases for a missing version file, missing runtime directory,
missing DLL, a conflicting file hash, and a version other than
`14.52.37029.0`. Add a real installed-image `host_tool` test that checks the exact
file identity above. Add an explicit `runtime_directory` test that proves no
vswhere call occurs.

In `Qiling/tests/test_pytest_workspace.py`, extend the consumer contract by
adding the three exception builder texts to `environment`. Extend
`_FIXTURE_TEST_FILES` with:

```python
"test_windows_arm64ec_exceptions.py",
"test_windows_arm64ec_exception_matrix.py",
"support/windows_arm64ec_exceptions.py",
```

The test must reject `2022`, `14.44`, `35207`, `35112`, `VC143`, `Community`
and `Visual Studio 17` in those files and in the three builders.

- [x] **Step 3: Run RED**

```powershell
$nodes = @(
  'tests/test_windows_arm64ec_exceptions.py::TestArm64ECExceptionToolchain',
  'tests/test_pytest_workspace.py::test_visual_studio_consumers_share_one_vswhere_query_and_name_no_older_visual_studio'
)
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Node $nodes -Live -AllowUnisolated -FastWorkers logical
```

Expected: `failed`. The helper is missing, and the retired-name contract finds
old names in the builders/support/tests.

- [x] **Step 4: Port builder defaults and exact pins**

In all three builders:

- replace `WindowsSdkVersion = '10.0.26100.0'` with
  `WindowsSdkVersion = '10.0.28000.0'`;
- replace `[version]'14.44.35207'` with `[version]'14.52.37025'`;
- replace the SDK exact check's `'10.0.26100.0'` with `'10.0.28000.0'`;
- update only the error prose that names the required version.

Do not change output schemas, helper extraction lists, selectors, timeout
bounds, operation graphs or private-root safety code.

- [x] **Step 5: Implement VC145 discovery once in the support module**

Add the constants and function described in Interfaces near the imports. The
function must:

1. use an explicit `runtime_directory` before touching vswhere;
2. otherwise call vswhere once with the shared selector and collect
   installation paths;
3. when `installations` is supplied, use it without invoking vswhere;
4. for each installation, read
   `VC/Auxiliary/Build/Microsoft.VCRedistVersion.default.txt`;
5. accept only the exact `14.52.37025` redist under `VC/Redist/MSVC` and the
   `arm64/Microsoft.VC145.CRT/vcruntime140_1.dll` path;
6. validate the DLL's actual file version, size 53600 and SHA-256 above;
7. return the first complete candidate in vswhere order as a JSON-safe dict;
8. throw a `ValueError` naming the missing/invalid component and the explicit
   `runtime_directory` override.

Use pefile's `VS_FIXEDFILEINFO` from the parsed resource directory for the file
version. The real test must prove the parsed version equals
`14.52.37029.0`.

- [x] **Step 6: Replace every direct old pin**

Replace all VS2022 path literals and the 14.44 SHA-256 in the support module and
the two exception tests with `discover_exception_vcruntime140_1()` plus the
exact constants. Replace every synthetic `toolsetVersion` 14.44.35207 and
Windows SDK 10.0.26100.0 in those files with the 14.52 constants.

Do not mechanically replace prose in historical `docs/superpowers/` files.

- [x] **Step 7: Run GREEN for tooling contracts**

Run the two Step 3 nodes, plus:

```powershell
$more = @(
  'tests/test_windows_arm64ec_exceptions.py::TestArm64ECExceptionProbeBuild::test_probe_wrapper_builds_compile_only_md_od_x64_exe_ec_dll',
  'tests/test_windows_arm64ec_exceptions.py::TestArm64ECExceptionLifetimeBuild::test_stage_exception_lifetime_case_stages_private_runtime_fixture_without_guest_execution',
  'tests/test_windows_arm64ec_exception_matrix.py::TestExceptionMatrixBuildWrapper::test_wrapper_builds_pilot_index_from_real_sources'
)
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Node $more -Live -AllowUnisolated -FastWorkers logical
& .\.vscode\run-qiling-tests.ps1 -Backend Debug -Tier deep -Node $more -Live -AllowUnisolated -FastWorkers logical
```

Expected: every run passes; the three real private builds record toolset
`14.52.37025` and SDK `10.0.28000.0`; the helper records the VC145 identity.

- [x] **Step 8: Commit**

```powershell
git add -- .vscode/build-windows-arm64ec-exception-probe.ps1 .vscode/build-windows-arm64ec-exception-lifetime.ps1 .vscode/build-windows-arm64ec-exception-matrix.ps1
git commit -m 'build: port the ARM64EC exception builders to MSVC 14.52'
git -C Qiling add -- tests/support/windows_arm64ec_exceptions.py tests/test_windows_arm64ec_exceptions.py tests/test_windows_arm64ec_exception_matrix.py tests/test_pytest_workspace.py
git -C Qiling commit -m 'test: pin ARM64EC exception provenance to Build Tools 2026'
```

Leave the parent Qiling gitlink for Task 7.

---

### Task 2: Recharacterize the Probe and Lifetime Slice

**Files:**
- Modify: `Qiling/tests/support/windows_arm64ec_exceptions.py`
- Modify: `Qiling/tests/test_windows_arm64ec_exceptions.py`
- Produce ignored private evidence only under:
  `build/windows-arm64ec-exception-characterization/<RunId>` and
  `build/windows-arm64ec-exception-lifetime/<RunId>`

**Interfaces:**
- Consumes: Task 1's 14.52 builders and `discover_exception_vcruntime140_1()`.
- Produces a 14.52 `read_exception_probe(run_directory)` result and a
  `read_exception_lifetime_build(run_directory)` result whose role/RVA/unwind
  facts are independently derived from the generated bytes.
- Produces one real pytest guest node:
  `TestArm64ECExceptionLifetimeBuild::test_exception_lifetime_real_uncached_on_vc145`.

- [x] **Step 1: Run the probe/lifetime suites as RED**

After Task 1, run these nodes on Release:

```powershell
$nodes = @(
  'tests/test_windows_arm64ec_exceptions.py::TestArm64ECExceptionProbeBuild',
  'tests/test_windows_arm64ec_exceptions.py::TestArm64ECExceptionLifetimeBuild'
)
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Node $nodes -Live -AllowUnisolated -FastWorkers logical
```

Expected: at least the real 14.52 reader/ownership nodes fail on old RVAs, code
bytes, role extents or runtime layout. Pure wrapper rejection controls should
remain green. Save the exact failing nodes in the report; do not patch a
measured value until its traceback identifies the old fact and the generated
14.52 fact is measured independently.

- [x] **Step 2: Build retained private 14.52 records**

Use fresh IDs with no hyphenated generated shell output:

```powershell
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$probeId = "sp3-probe-1452-$stamp"
$lifeId = "sp3-lifetime-1452-$stamp"
pwsh -NoProfile -File .vscode/build-windows-arm64ec-exception-probe.ps1 -RunId $probeId
if ($LASTEXITCODE -ne 0) { throw '14.52 probe build failed' }
pwsh -NoProfile -File .vscode/build-windows-arm64ec-exception-lifetime.ps1 -RunId $lifeId
if ($LASTEXITCODE -ne 0) { throw '14.52 lifetime build failed' }
$probeRoot = (Resolve-Path "build/windows-arm64ec-exception-characterization/$probeId").Path
$lifeRoot = (Resolve-Path "build/windows-arm64ec-exception-lifetime/$lifeId").Path
"probe=$probeRoot`nlifetime=$lifeRoot"
```

Independently run the two readers in a Python `-c` command after the build and
write `characterization.json` / `lifetime-characterization.json` beside the
SDD report with the complete returned dictionaries, JSON-safe and LF-terminated.
The records must contain the 14.52 toolset, SDK, VC145 runtime path/hash and
selected role/unwind facts actually used by the tests.

- [ ] **Step 3: Port probe facts** — not needed: no probe assertion needed porting, because the tests derive these facts from the fresh build (see spec Amendments)

For each failing probe node, compare the independently decoded 14.52 build to
the retained 14.44 record, then make the smallest test/support change:

- read the source, tool and output hashes from `build.json`;
- require exact 14.52 versions;
- take function begin/end, entry-thunk prefix and target, imports, exports,
  selected map owners and unwind rows from the new bytes/manifest;
- keep negative mutations relative to the freshly measured record (for example,
  flip one code byte, increment the end RVA, or replace a role owner).

Do not replace an assertion with a set-membership-only check. Exact count,
identity, selected kind, byte ownership and role coverage stay exact.

- [ ] **Step 4: Port lifetime facts** — not needed: no lifetime assertion needed porting, because the tests derive these facts from the fresh build (see spec Amendments)

Use `read_exception_lifetime_build()` and the staged VC145 runtime to update the
lifetime reader's exact facts:

- `sample.exe` and `ecpeer.dll` selected kinds;
- payload constructor/copy/destructor and guard owner RVAs;
- `__CxxThrowException` / `__CxxFrameHandler3` / `__CxxFrameHandler4` binding;
- x64 and ARM64EC unwind and entry-thunk records;
- native body instruction bytes and function extents;
- runtime hits in `vcruntime140.dll`, `vcruntime140_1.dll` and `ntdll.dll`.

Keep every existing negative mutation and source-fence assertion.

- [x] **Step 5: Add one real lifetime guest node**

Add the following method to `TestArm64ECExceptionLifetimeBuild`:

```python
@pytest.mark.guest
@pytest.mark.requires_rootfs('arm64ec_windows_runtime')
def test_exception_lifetime_real_uncached_on_vc145(self):
    temporary = self.resources.enter_context(tempfile.TemporaryDirectory(prefix='EC exception lifetime '))
    output_root = exception_support.build_lifetime_fixture(self.cleanup, Path(temporary) / 'workspace')
    build = read_exception_lifetime_build(output_root)
    result = run_exception_lifetime_case(build, Path(temporary) / 'private-run')
    assert_exception_lifetime_result(None, result, build)
    assert result['exit_code'] == 0
    assert len(result['records']) == 12
```

Lifetime results store the qualified exit at top-level `exit_code`; adding a
matrix-only `post_run_state` object would duplicate the field without increasing
coverage. The exact count comes from `EXCEPTION_LIFETIME_EVENT_IDS`; if the lifetime
schema's event list changes, update that constant and the test together rather
than weakening the assertion.

- [x] **Step 6: Run focused GREEN on both backends**

```powershell
$nodes = @(
  'tests/test_windows_arm64ec_exceptions.py::TestArm64ECExceptionProbeBuild',
  'tests/test_windows_arm64ec_exceptions.py::TestArm64ECExceptionLifetimeBuild',
  'tests/test_windows_arm64ec_exceptions.py::TestArm64ECExceptionLifetimeOracle',
  'tests/test_windows_arm64ec_exceptions.py::TestArm64ECExceptionLifetimeRuntimeBinding'
)
foreach ($backend in 'Release', 'Debug') {
  & .\.vscode\run-qiling-tests.ps1 -Backend $backend -Tier deep -Node $nodes -Live -AllowUnisolated -FastWorkers logical
}
```

Expected: both runs pass. The new real lifetime node runs as an actual child,
with 12 lifetime records, qualified exit and all runtime/cleanup predicates.

- [x] **Step 7: Commit Qiling changes**

```powershell
git -C Qiling add tests/support/windows_arm64ec_exceptions.py tests/test_windows_arm64ec_exceptions.py
git -C Qiling commit -m 'test: recharacterize ARM64EC exception probe and lifetime on MSVC 14.52'
```

Parent gitlink stays untouched.

---

### Task 3: Build and Recharacterize the 12-Identity Matrix

**Files:**
- Modify: `Qiling/tests/support/windows_arm64ec_exceptions.py`
- Modify: `Qiling/tests/test_windows_arm64ec_exception_matrix.py`
- Produce ignored output under
  `build/windows-arm64ec-exception-matrix/<RunId>`.

**Interfaces:**
- Consumes: Task 1's matrix wrapper pin and Task 2's VC145 discovery/staging.
- Produces `QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_BUILD_ROOT`, a validated
  `index.json` with exactly `MATRIX_IDS` and one `build.json` per identity.
- Produces 14.52 compile-time role, ownership, byte, unwind and native-site facts
  used by later guest tasks.

- [x] **Step 1: Build one private full matrix**

```powershell
$runId = 'sp3-matrix-1452-' + (Get-Date -Format 'yyyyMMdd-HHmmss')
pwsh -NoProfile -File .vscode/build-windows-arm64ec-exception-matrix.ps1 `
  -RunId $runId -Topology All -RuntimeLibrary All -Optimization All
if ($LASTEXITCODE -ne 0) { throw '14.52 full exception matrix build failed' }
$matrixRoot = (Resolve-Path "build/windows-arm64ec-exception-matrix/$runId").Path
$env:QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_BUILD_ROOT = $matrixRoot
"matrix=$matrixRoot"
```

Run an independent Python preflight that calls
`load_exception_matrix_builds(Path(os.environ[...]))`, asserts `tuple(builds) == MATRIX_IDS`,
and reads `toolsetVersion`/`windowsSdkVersion` from every `build.json`. Print
`identities=12; toolset=14.52.37025; sdk=10.0.28000.0` and retain the JSON
inventory beside the task report.

- [x] **Step 2: Run characterization RED**

```powershell
$nodes = @(
  'tests/test_windows_arm64ec_exception_matrix.py::TestExceptionMatrixBuildIndex',
  'tests/test_windows_arm64ec_exception_matrix.py::TestExceptionMatrixBuildWrapper',
  'tests/test_windows_arm64ec_exception_matrix.py::TestExceptionMatrixEHBodyInstructions',
  'tests/test_windows_arm64ec_exception_matrix.py::TestExceptionMatrixNativeBodyInstructions',
  'tests/test_windows_arm64ec_exception_matrix.py::TestExceptionMatrixOwnership'
)
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Node $nodes -Live -AllowUnisolated -FastWorkers logical
```

Expected: existing wrapper/index checks pass after Task 1; one or more
byte/RVA/owner/handler checks fail on 14.52 measured facts. Preserve those
failures as RED evidence.

- [x] **Step 3: Port compile-time matrix facts**

Update only facts proven by the full 14.52 build:

- expected symbol/role RVAs and unwind row ownership;
- instruction bytes and mnemonics used by the exact-body checks;
- EH binding/handler/funclet relationships;
- native body extents, safe-leaf instructions and tail paths;
- `/MT` static CRT archive and owner provenance;
- `/MD` `vcruntime140.dll`/`vcruntime140_1.dll` role binding;
- all tool/library/source hashes in synthetic controls.

When a role template is used only for a negative mutation, make the baseline
read from the real `build` argument, then mutate that baseline. Keep exact
negative checks. Do not make a literal broad enough to accept both 14.44 and
14.52.

- [x] **Step 4: Run compile-only GREEN on both backends**

Rerun the Step 2 list on Release and Debug. Also run the matrix official
contract classes that do not execute guests:

```powershell
$contracts = @(
  'tests/test_windows_arm64ec_exception_matrix.py::TestExceptionMatrixOfficialResultContracts',
  'tests/test_windows_arm64ec_exception_matrix.py::TestExceptionMatrixOfficialWriter',
  'tests/test_windows_arm64ec_exception_matrix.py::TestExceptionMatrixOfficialReader'
)
foreach ($backend in 'Release', 'Debug') {
  & .\.vscode\run-qiling-tests.ps1 -Backend $backend -Tier deep -Node $contracts -Live -AllowUnisolated -FastWorkers logical
}
```

Expected: `TestExceptionMatrixOwnership` binds exactly 12 identities; the
reader, negative controls and 72-row synthetic aggregation pass.

- [x] **Step 5: Prove build-root immutability**

Fingerprint every file under `$matrixRoot` before the two GREEN runs and after
all readers. Assert path set, SHA-256, size and mtime are unchanged. Print
`matrix files <N>; changed 0; added 0; removed 0`.

- [x] **Step 6: Commit**

```powershell
git -C Qiling add tests/support/windows_arm64ec_exceptions.py tests/test_windows_arm64ec_exception_matrix.py
git -C Qiling commit -m 'test: recharacterize the ARM64EC 14.52 exception matrix build'
```

Keep the full matrix root. Its absolute path becomes the `QL_WINDOWS...BUILD_ROOT`
for Tasks 4-6. Parent gitlink remains untouched.

---

### Task 4: Execute Uncached and Cold/Warm Diagnostics for All Twelve Identities

**Files:**
- Modify: `Qiling/tests/test_windows_arm64ec_exception_matrix.py`
- Modify only on classified failures: `Qiling/tests/support/windows_arm64ec_exceptions.py`, the nearest Qiling runtime/coordinator owner, or Unicorn code/bindings.

**Interfaces:**
- Consumes: Task 3's validated 12-identity build root and the SP2 ARM64EC runtime rootfs.
- Produces real uncached results for all 12 identities and cold/warm pairs for all 12 identities on Release and Debug.
- These are diagnostic runs; they do not publish official certification rows.

- [x] **Step 1: Add the missing all-identity cache-pair guest node**

In `TestExceptionMatrixCacheGuest`, add:

```python
@pytest.mark.parametrize('identity', MATRIX_IDS, ids=MATRIX_IDS)
def test_all_identities_cold_and_warm(self, identity, pilot_root_env):
    build_root = Path(os.environ[MATRIX_BUILD_ROOT_ENV]).resolve(strict=True)
    build = load_exception_matrix_builds(build_root)[identity]
    run_root = _matrix_resolve_private_root(os.environ[MATRIX_RUN_ROOT_ENV], MATRIX_RUN_ROOT_ENV)
    results = run_exception_matrix_cache_pair(build, run_root)
    assert set(results) == {'cold', 'warm'}
    for mode in ('cold', 'warm'):
        assert results[mode]['identity'] == identity
        assert results[mode]['cache_mode'] == mode
        assert results[mode]['decoded_log']['count'] == 184
        assert results[mode]['post_run_state']['exit_code'] == 0
        assert_exception_matrix_result(None, results[mode], build)
    assert results['warm']['cache_before'] == results['cold']['cache_after']
    assert results['warm']['cache_after'] == results['cold']['cache_after']
```

Use the class fixture's fresh run/results environment; do not publish a result
from this diagnostic test.

- [x] **Step 2: Run RED on one identity per backend**

```powershell
$node = 'tests/test_windows_arm64ec_exception_matrix.py::TestExceptionMatrixCacheGuest::test_all_identities_cold_and_warm[MD/Od/x64-exe-ec-dll]'
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Node $node -Live -AllowUnisolated -FastWorkers logical
```

Expected for a new test is either passed (coverage addition only) or a focused
emulator/runtime failure. If it fails, use the normal 10-case predicates and the
traceback to classify stale 14.52 staging versus an emulator gap.

- [x] **Step 3: Run every uncached identity**

With `$env:QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_BUILD_ROOT` set to Task 3's full
root, run on each backend:

```powershell
$nodes = @(
  'tests/test_windows_arm64ec_exception_matrix.py::TestExceptionMatrixPilot',
  'tests/test_windows_arm64ec_exception_matrix.py::TestExceptionMatrixSmoke',
  'tests/test_windows_arm64ec_exception_matrix.py::TestExceptionMatrixTopologyGuest'
)
foreach ($backend in 'Release', 'Debug') {
  & .\.vscode\run-qiling-tests.ps1 -Backend $backend -Tier deep -Node $nodes -Live -AllowUnisolated -FastWorkers logical
}
```

Expected: 12 identities per backend satisfy the exact 184-record predicate,
normal exit, ownership, register and audit checks. A duplicate or omitted
identity is a stop condition.

- [x] **Step 4: Run every cold/warm pair**

```powershell
$node = 'tests/test_windows_arm64ec_exception_matrix.py::TestExceptionMatrixCacheGuest::test_all_identities_cold_and_warm'
foreach ($backend in 'Release', 'Debug') {
  & .\.vscode\run-qiling-tests.ps1 -Backend $backend -Tier deep -Node $node -Live -AllowUnisolated -FastWorkers logical
}
```

Expected per backend: 12 nodes, 24 child guest executions, 0 failed; warm has no
cache rewrite and different process UUIDs from cold.

- [ ] **Step 5: Fix only classified emulator/runtime failures** — not needed: no emulator or runtime fix was required (see spec Amendments)

For every failure:

1. Re-read the failing node's `combined.json`, `windows/lane.json`, child logs
   and `result.json`/`failure.json`.
2. Classify stale measurement, runtime provenance or emulator gap.
3. For an emulator gap, add one failing test in the deciding existing owner
   before changing runtime code.
4. Run the focused node immediately after the fix, then rerun the affected
   matrix identity on the same backend and the other backend.
5. Commit the test and fix together with `fix:`.

Never loosen native body ownership, qualified exit, cache byte/mtime or audit
checks.

- [x] **Step 6: Commit diagnostic coverage**

Commit the new parametrized test and any already-reviewed matrix-test changes:

```powershell
git -C Qiling add tests/test_windows_arm64ec_exception_matrix.py
git -C Qiling commit -m 'test: run every MSVC 14.52 exception identity cold and warm'
```

Commit any Qiling/Unicorn emulator fixes separately in the owning repository
with focused evidence. Do not update the parent gitlink.

---

### Task 5: Run the Full Deep Domain and Core Contract Gates

**Files:**
- Modify only what a classified failure requires.

**Interfaces:**
- Consumes: Task 4's passing 12-identity matrix and all code fixes.
- Produces passing Release/Debug Deep receipts for the complete
  `arm64ec_exceptions` domain, plus `core` after the retired-name scan expanded.

- [x] **Step 1: Set the prepared build root and run Deep exceptions**

Keep `$env:QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_BUILD_ROOT` set to Task 3's full
root for the lifetime of this task.

```powershell
foreach ($backend in 'Release', 'Debug') {
  & .\.vscode\run-qiling-tests.ps1 -Backend $backend -Tier deep -Domain arm64ec_exceptions -Live -AllowUnisolated -FastWorkers logical
}
```

Expected: two passing receipts. No node is certification-tier; the real matrix
guest nodes run against the explicit prepared build root.

- [x] **Step 2: Run Smoke and Deep core on both backends**

```powershell
foreach ($backend in 'Release', 'Debug') {
  foreach ($tier in 'smoke', 'deep') {
    & .\.vscode\run-qiling-tests.ps1 -Backend $backend -Tier $tier -Domain core -Live -AllowUnisolated -FastWorkers logical
  }
}
```

Expected: four passing receipts. The only skips are the two pre-existing
QL-WCHAR-HOST-WIDTH `test_wchar` nodes.

- [x] **Step 3: Handle failures**

Use the Task 4 protocol. A stale 14.44 fact is a `test:` port, an emulator defect
is a `fix:`, and a runtime provenance defect stays in the SP3 support module.
Rerun the exact failed node, the whole affected domain run and every run the fix
could affect. Anything requiring a skip, xfail, timeout increase or weakened
assertion is `NEEDS_CONTEXT`.

- [x] **Step 4: Record receipts and commit only fixes**

The task report needs one row per run: backend, tier, outcome, evidence directory,
executed/failed/skipped counts. Commit each focused fix in the repository that
owns it; no parent gitlink update yet.

---

### Task 6: Produce the Official 72-Row Certification and Verify It

**Files:**
- Create ignored evidence driver and records under
  `.superpowers/sdd/2026-11-22-arm64ec-exception-recharacterization/official/`
- Modify only if a classified certification failure requires.

**Interfaces:**
- Consumes: one frozen full 14.52 matrix build, the SP2 ARM64EC runtime closure,
  the two backend DLLs and the current Qiling source revision.
- Produces 36 Release rows + 36 Debug rows + one independent backend receipt per
  backend + one 72-row aggregation summary.

- [x] **Step 1: Freeze official inputs**

Choose a new official build root. Do not reuse Task 3's diagnostic root if any
reader mutation or test changed it. Build it fresh with
`-Topology All -RuntimeLibrary All -Optimization All` and then call
`load_exception_matrix_builds()` to prove the exact 12.

Create an ignored freeze manifest with SHA-256, size and mtime for:

- every file in the build root;
- the three exception builders and shared builder;
- exception C++ sources;
- `Qiling/tests/test_windows_arm64ec_exception_matrix.py`;
- `Qiling/tests/support/windows_arm64ec_exceptions.py`;
- the Qiling `qiling/` Python tree and ARM64EC-related tests;
- the ARM64EC runtime rootfs;
- `build/Release/unicorn.dll` and `build/Debug/unicorn.dll`;
- parent, Qiling and Unicorn HEADs.

Fail before Certification if that freeze changes after either backend run.

- [x] **Step 2: Create shared certification roots**

Under a fresh absolute official root, create:

```powershell
$env:QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_BUILD_ROOT = $officialBuildRoot
$env:QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_RUN_ROOT = $officialRoot + '/matrix-runs'
$env:QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_RESULTS_ROOT = $officialRoot + '/matrix-results'
$env:QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_PROCESS_CLAIMS = $officialRoot + '/matrix-claims/processes.sqlite3'
foreach ($directory in @(
  $env:QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_RUN_ROOT,
  $env:QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_RESULTS_ROOT,
  (Split-Path -Parent $env:QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_PROCESS_CLAIMS)
)) {
  if (Test-Path -LiteralPath $directory) { throw "Certification root exists: $directory" }
  New-Item -ItemType Directory -Path $directory | Out-Null
}
```

The three run/results/claims variables are supplied together, as the controller
requires. They must not overlap the build root or runtime rootfs.

- [x] **Step 3: Run Release Certification**

```powershell
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier certification -Domain arm64ec_exceptions -Live -AllowUnisolated -FastWorkers logical
```

Expected: one passing Certification-tier receipt with 1,018 selected nodes
(the 994 Deep nodes plus 24 certification groups) and 36 published Release
rows. The result root contains only `Release/...` official rows.

- [x] **Step 4: Run Debug Certification into the same result root**

```powershell
& .\.vscode\run-qiling-tests.ps1 -Backend Debug -Tier certification -Domain arm64ec_exceptions -Live -AllowUnisolated -FastWorkers logical
```

Expected: one passing Certification-tier receipt with 1,018 selected nodes
and 36 Debug rows; the Release half is unchanged; the result root now contains
exactly 72 files.

- [x] **Step 5: Independently verify each backend**

For each backend, run a new Python process with that backend's `LIBUNICORN_PATH`
through the test module that wrote the certification rows. Its source SHA-256
is part of the row binding, so using another module's verifier is rejected by
design.

```python
from pathlib import Path
from tests.test_windows_arm64ec_exception_matrix import (
    load_exception_matrix_builds,
    load_exception_matrix_results,
    verify_exception_matrix_backend_results,
)

builds = load_exception_matrix_builds(Path(os.environ['QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_BUILD_ROOT']))
receipt = verify_exception_matrix_backend_results(
    Path(os.environ['QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_RESULTS_ROOT']),
    os.environ['ARM64EMU_BACKEND'], builds,
    run_root=Path(os.environ['QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_RUN_ROOT']))
receipt.update(outer_exit=0, verifier_exit=0, predicate_passed=True)
```

Write the object exclusively as `Release-verified.json` or `Debug-verified.json`.
Each must contain exactly 36 records and the matching `build/Release/unicorn.dll`
or `build/Debug/unicorn.dll` identity.

- [x] **Step 6: Aggregate exactly 72 rows**

Call:

```python
rows = load_exception_matrix_results(
    results_root,
    run_root=run_root,
    verification_receipts={'Release': release_receipt, 'Debug': debug_receipt})
assert len(rows) == 72
```

The call independently checks unique keys/UUIDs, exact result paths, hashes,
source hash/revision, backend receipts, predicate flags and both 36-record
halves. Write `official-summary.json` with the two receipt paths, all 72 keys,
the outer exits and the freeze manifest hash. Print exactly
`Official compound matrix accepted: 72/72`.

- [x] **Step 7: Recheck the freeze**

Compare the Step 1 freeze after both Certification runs and after aggregation.
Expected: 0 changed, 0 added, 0 removed across all official inputs. A drift is a
stop condition even if every guest row passed.

- [x] **Step 8: Handle certification failures**

A failure in a certification node follows Task 4's fix protocol. If code changes,
freeze a new source revision and repeat both backend Certification runs from new
exclusive roots. Never mix rows from revisions or relabel diagnostic rows as
official.

- [x] **Step 9: Commit only classified fixes**

No commit is required for a clean certification run. Any test/runtime fix made
here is committed and review-gated, then both backend Certification runs and the
72-row aggregation are repeated from scratch.

---

### Task 7: Final Core/Domain Gate, Documentation and Parent Integration

**Files:**
- Modify: `README.md`
- Modify: `docs/windows-x64-arm64-support-matrix.md`
- Modify: `docs/superpowers/specs/2026-11-22-arm64ec-exception-recharacterization-design.md` (execution Amendments only)
- Modify: parent `Qiling` gitlink

**Interfaces:**
- Consumes: the Task 5 Deep receipts, Task 6 72-row certification evidence and all reviewed Qiling/Unicorn commits.
- Produces the final parent commits and a current documentation claim for the 14.52 exception matrix.

- [x] **Step 1: Prove the protected inputs did not change**

Re-read the same roots from Task 1 Step 1 into `source-fence-after.json`, also
using an exclusive `FileMode.CreateNew` write. Compare the before/after path
sets, SHA-256, size and mtime. Expected: same count, `changed 0`, `added 0`,
`removed 0`. A difference is a stop condition, even if all SP3 gates passed.

- [x] **Step 2: Final Deep gate at final Qiling HEAD**

After all Qiling code changes, rerun:

```powershell
foreach ($backend in 'Release', 'Debug') {
  & .\.vscode\run-qiling-tests.ps1 -Backend $backend -Tier deep -Domain arm64ec_exceptions -Live -AllowUnisolated -FastWorkers logical
  foreach ($tier in 'smoke', 'deep') {
    & .\.vscode\run-qiling-tests.ps1 -Backend $backend -Tier $tier -Domain core -Live -AllowUnisolated -FastWorkers logical
  }
}
```

Both `arm64ec_exceptions` runs use the Task 6 official matrix build root. Core
may report only the two accepted wchar skips.

- [x] **Step 3: Update README and support matrix**

In the README support section and
`docs/windows-x64-arm64-support-matrix.md`:

- keep the same 12-identity/ten-case/three-cache-mode wording;
- state that the mixed exception matrix is now characterized on MSVC
  `14.52.37025`, SDK `10.0.28000.0` and VC runtime `14.52.37029.0`;
- retain the private-fixture/not-arbitrary-runtime caveat;
- remove the sentence that the exception row was characterized only on 14.44
  and awaits 14.52 re-verification;
- do not rewrite historical 2026-09 plan/spec documents.

- [x] **Step 4: Add execution Amendments**

In the spec's Amendments section record, with commit IDs and evidence directory
names:

- every direct pin and helper interface added;
- the probe/lifetime measured facts that moved;
- the matrix RFE/RVA/byte changes that required test porting;
- every emulator/runtime fix and its focused RED/GREEN receipt;
- the exact 72-row evidence root and source freeze result;
- any user rulings made during execution.

- [x] **Step 5: Commit documents**

```powershell
git add README.md docs/windows-x64-arm64-support-matrix.md docs/superpowers/specs/2026-11-22-arm64ec-exception-recharacterization-design.md
git commit -m 'docs: record the MSVC 14.52 ARM64EC exception matrix'
```

- [x] **Step 6: Commit the Qiling gitlink**

```powershell
git -C Qiling status --short
git add Qiling
git commit -m 'test: record the MSVC 14.52 ARM64EC exception recharacterization (gitlink)'
git status --short
git -C Qiling status --short
git -C Unicorn status --short
```

Expected: all three trees clean. `Unicorn` is added only if Task 4 or 5 made a
reviewed Unicorn commit; otherwise it is unchanged.

- [ ] **Step 7: Final review package** — status unverified

Generate one review package from the SP3 base:

- parent base `e44068b` to final parent HEAD;
- Qiling base `47f2a0d1` to final Qiling HEAD;
- Unicorn base `4c3596a6` to final Unicorn HEAD only if it changed.

Hand the final reviewer the plan, spec, ledger, the parent/Qiling diffs, the
72-row summary, both backend verification receipts and all parked findings.
Resolve findings in one fix dispatch plus one scoped re-review, unless a finding
changes official source bytes. If official source bytes change, rebuild a fresh
matrix and repeat the 72 rows; never mix revisions.

---

## Task-to-Requirement Coverage

- **Builder/runtime port:** Task 1.
- **Probe and lifetime recharacterization:** Task 2.
- **12-identity compile-time matrix ownership:** Task 3.
- **Uncached/cold/warm real diagnostics and emulator gaps:** Task 4.
- **Full Deep and core infrastructure gate:** Task 5.
- **Official 72-row Certification and independent readback:** Task 6.
- **Docs, gitlink and final review:** Task 7.
- **No canonical SP2 fixture changes:** enforced by the Task 1 fence and Task 3/6 private roots.
- **No old 14.44/VS2022 names in SP3 scope:** Task 1's expanded contract.
- **No reduction of the matrix or skips:** all 12 identities and 72 official rows are explicit in Tasks 3-6.
