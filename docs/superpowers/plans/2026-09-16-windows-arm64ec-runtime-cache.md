# Windows ARM64EC Runtime and Cache Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Deliver normal ARM64EC C/C++ runtime and type workloads with both `/MT` and `/MD`, then view-aware DLL caching, without weakening the completed mixed-execution foundation or native compatibility gates.

**Architecture:** Extend the existing two-engine Windows x64-layout process, selected-view PE loader, build validator, and fixture collector. Add an explicit hybrid runtime policy and a bounded, non-executing hybrid cache codec; use one fresh-load/reconstruction publication path and rerun required initialization for every process. Prove all six uncached runtime identities before implementing cache acceptance.

**Tech Stack:** Windows x64, PowerShell 7, MSVC/Windows SDK ARM64EC toolchain, Python 3.13 workspace virtual environment, Qiling/unittest/multiprocess, local Unicorn Release and Debug DLLs, pefile, and Python standard-library hashing/JSON/file APIs.

## Global Constraints

- Stage 3 remains mandatory and separately approved: standard C++ exceptions crossing ARM64EC/x64 stacks in both directions, nested mixed callbacks, rethrow identity, RAII and incomplete-constructor cleanup during unwinding, compatible CRT ownership, and the final combined linkage/backend/cache parity matrix.
- Stage 2 covers normal object lifetime and cleanup in the runtime/type samples.
- It does not add exception-driven cleanup, the `exceptions-od` or `exceptions-o2` workloads, general software SEH, unhandled-exception parity, general threading, GUI, drivers, managed runtimes, or arbitrary Windows application compatibility.
- Keep `windows_arm64ec=True` and `qltool run --windows-arm64ec` as the process selection.
- The coordinator remains the only engine driver.
- Do not re-enter emulation from an engine callback.
- Ordinary native ARM64 and x64 construction, profiles, cache records, defaults, and failure policies remain unchanged.
- Missing `/MT` support cannot become `/MD`-only completion, and a missing `/MD` runtime cannot become a static-only shortcut.
- Changing CPU models, patching vendor DLLs, weakening an oracle, or inserting a skip is not a valid resolution.
- No guest executes natively on the host.
- New downloads or acquisition outside the existing authorized setup process require an explicit user decision.
- Keep the completed Stage 1 build recipe, three identities, fixture contents, and original uncached run/test defaults unchanged.
- Adding the runtime mode to a shared build script must not by itself invalidate or rewrite the verified foundation outputs.
- A cache hit never suppresses required CRT initialization in the new process.
- Cache deserialization must not execute cache-supplied code.
- Runtime admission declarations describe eligible modules when actually loaded from the validated closure; they are not an unconditional preload list.
- Run heavy Windows selections sequentially.
- Preserve exactly the existing wchar skips and their `broken wchar implementation` reason; no new skips or weakened native failure policy may manufacture a pass.
- Source integration and measured completion documentation remain separate commits; private evidence is never staged.
- Do not push, create a branch, or change the approved execution arrangement without the user's execution-stage decision.

---

## Planning Status and Authority

Date: 2026-09-16. The user's `/superpowers writing-plans` request follows the
committed [Stage 2 specification](../specs/2026-09-16-windows-arm64ec-runtime-cache-design.md)
and authorizes this planning transition. It does not select an execution mode
or authorize implementation. All implementation checkboxes start unchecked.
No Stage 2 guest build, runtime run, cache acceptance, or production edit has
been performed while writing this plan.

Execution authorized on 2026-09-16 through `/superpowers subagent-driven-development`.
The user explicitly approved implementation and planned per-task commits in
the current parent, Qiling, and Unicorn `master` checkouts, including committing
this plan. No new branch, worktree, or push is authorized. The user resolved
the preflight review-order conflict in favor of one broad source review at
Task 12 before source integration, followed by a documentation-scoped Task 13
review; do not repeat the broad review after Task 13. The plan-scoped SDD
ledger is the authoritative execution-progress record.

Recovery amendment, explicitly approved on 2026-09-16: an intermediate Task 1
reuse-validation defect unintentionally rebuilt the canonical foundation
artifacts. The user authorized one verified replacement foundation baseline,
after fixing test isolation, preserving rollback copies, and rerunning the
complete original foundation gates on both backends. This is not a general
waiver of immutable-input protection. Preserve the old evidence with its old
hashes, keep native/vendor/hive inputs unchanged, and label replacement-input
evidence separately. Task 2 remains blocked until recovery and Task 1 review
are complete. The user also authorized controller relay of delegate-authored
patches through `apply_patch` when a worker lacks that tool; source authorship,
focused validation, and independent review remain delegated/required.

Planning baseline:

| Repository | Revision |
| --- | --- |
| Parent | `ffa0800c0d5acdfe517b68542bbc4682e91c577d` |
| Qiling | `cab5a06e2a0854ea0f1007a8682c240a71681338` |
| Unicorn | `8e9c1125296fa0631e48cbcc76be1a8b5f9fa745` |

The parent, Qiling, and Unicorn are separate Git repositories. Stage changes
by explicit path in the owning repository; update parent submodule pointers
only during deliberate source integration. Leave unrelated user files and
ignored Stage 1 scratch untouched. The completed Stage 1 plan is historical,
not a queue of unfinished work.

Runtime and cache share the selected-image and process-publication contracts,
so they remain one sequential Stage 2 plan. The uncached runtime checkpoint is
a hard dependency of cache implementation, not permission for partial Stage 2
completion. A newly discovered need for the deferred mixed-stack exception
architecture requires a scope decision, not an improvised extension here.

## File Responsibilities

Paths in this table are workspace-relative. New files are deliberately limited
to a distinct runtime test fixture boundary, a hybrid profile, and a bounded
cache codec. Do not split unrelated existing files or create a second loader,
collector, scheduler, or test framework.

| File | Action and Responsibility |
| --- | --- |
| `.vscode/build-windows-arm64.ps1` | Modify sample-aware reuse and add `Arm64ECRuntime` normal-startup builds; retain existing recipes. |
| `Qiling/examples/scripts/arm64ec_build_contract.py` | Extend with a separate strict runtime index validator; preserve `load_hybrid_builds` and its no-CRT contract. |
| `Qiling/examples/scripts/dllscollector.py` | Extend existing hybrid closure and installed-verification modes for runtime samples. |
| `.vscode/setup-windows-arm64-md.ps1` | Add isolated runtime staging/verification without changing native/foundation destinations. |
| `Qiling/examples/profiles/windows_arm64ec_runtime.ql` | Create the explicit hybrid runtime policy; do not enable native ARM64 exception delegation. |
| `Qiling/qiling/core.py` | Validate the supported hybrid profile early; remove the cache rejection only when reconstruction is implemented. |
| `Qiling/qiling/os/windows/windows.py` | Own selected-view/ISA-aware native runtime admission and strict required-runtime policy. |
| `Qiling/qiling/loader/pe.py` | Own runtime records, initialization, cache selection, shared reconstruction, and transactional publication. |
| `Qiling/qiling/loader/pe_arm64ec.py` | Reuse selected-view validation; expose canonical selected-template reconstruction without reapplying Arm64X transformations. |
| `Qiling/qiling/loader/pe_arm64ec_cache.py` | Create bounded hybrid cache data types/codec and atomic persistence, separate from the legacy native pickle record. |
| `Qiling/qiling/os/windows/arm64ec.py` | Extend only a reproduced coordinator/startup defect; retain single-driver and whole-run budget contracts. |
| `Qiling/qiling/os/windows/fncc.py` | Change only if a reduced runtime/API case proves an entry-ABI observation defect. |
| `Qiling/qiling/os/windows/dlls/` | Touch only the concrete non-CRT API owner identified by a bounded failing startup reproduction. |
| `Qiling/tests/test_windows_arm64ec.py` | Reuse focused fixtures and update obsolete universal profile/cache rejection expectations; keep foundation-default selection independent of runtime fixtures. |
| `Qiling/tests/test_windows_arm64ec_integration.py` | Fix foundation reuse, share observer/execution helpers, and preserve the original nine-case oracle and task defaults. |
| `Qiling/tests/test_windows_arm64ec_runtime.py` | Create all Stage 2-only build/setup/policy/codec/reconstruction/workflow test classes and runtime/mixed-cache acceptance. |
| `Qiling/tests/test_windows_arm64_cpp.py` | Reuse native output/event, symbol, cache and audit helpers; extract a helper only when both callers genuinely share it. |
| `Qiling/tests/test_pe.py` | Reuse `QLWinSingleTest` and temporary-rootfs helpers; preserve native acceptance limits and oracles. |
| `Qiling/qiling/cli.py` | Preserve the existing flag/profile interface and verify explicit observed termination. |
| `.vscode/tasks.json` | Add seven runtime task records and one six-identity picker; preserve existing records. |
| `README.md` | Document runtime commands only after verified acceptance. |
| `docs/windows-x64-arm64-support-matrix.md` | Record the measured Stage 2 boundary and remaining Stage 3 obligations. |

Existing guest sources are immutable inputs: `Qiling/examples/src/windows/hello.c`,
`Qiling/examples/src/windows/except/CppHelloWorld.cpp`,
`Qiling/examples/src/windows/except/TestCppTypes.cpp`, and their existing event
support. No replacement mini-workload or runtime-specific source fork is planned.

Foundation tasks select their existing modules wholesale. Therefore every new
Stage 2-only `TestCase` belongs in `test_windows_arm64ec_runtime.py`, including
pure codec cases and the mixed-cache matrix. Reusable non-test helpers may
stay beside their existing owners. Do not use environment-gated skips or a
custom discovery framework to hide Stage 2 cases in foundation modules.

## Acceptance Identities

Use these independent literal sets in the acceptance checker:

```python
RUNTIME_IDS = frozenset({
    'MT/c-hello', 'MD/c-hello',
    'MT/cpp-hello', 'MD/cpp-hello',
    'MT/cpp-types', 'MD/cpp-types',
})
CACHE_MODES = ('uncached', 'cold', 'warm')
MIXED_IDS = frozenset({
    'mixed-image', 'ec-exe-x64-dll', 'x64-exe-ec-dll',
})
RUNTIME_RECORD_KEYS = frozenset(
    (identity, mode) for identity in RUNTIME_IDS for mode in CACHE_MODES)
MIXED_CACHE_RECORD_KEYS = frozenset(
    (identity, mode) for identity in MIXED_IDS for mode in CACHE_MODES)
FOUNDATION_RECORD_KEYS = frozenset({
    ('mixed-image', 'baseline'),
    ('ec-exe-x64-dll', 'baseline'),
    ('x64-exe-ec-dll', 'baseline'),
    ('mixed-image', 'registers'),
    ('ec-exe-x64-dll', 'registers'),
    ('x64-exe-ec-dll', 'registers'),
    ('mixed-image', 'patched-ffs'),
    ('ec-exe-x64-dll', 'patched-ffs'),
    ('mixed-image', 'rebased'),
})
assert len(RUNTIME_RECORD_KEYS) == 18
assert len(MIXED_CACHE_RECORD_KEYS) == 9
assert len(FOUNDATION_RECORD_KEYS) == 9
```

Run each set on both host backends, `Release` and `Debug`. All EC execution
uses the actual Cortex-A72 model, not MAX. Host backend, guest linkage, guest
optimization, and cache mode are separate axes. The six runtime builds retain
the existing workloads' optimization/compilation intent, not debug CRT linkage.

Generated runtime samples belong only under
`build/guests/arm64ec_windows_runtime`; installed runtime fixtures belong only
under `Qiling/examples/rootfs/arm64ec_windows_runtime`. Evidence belongs in a
new ignored `build/windows-arm64ec-runtime-acceptance/<run-id>` directory,
with `runtime`, `mixed-cache`, and `foundation` record subdirectories for each
backend. Use exclusive record creation so repeated IDs fail instead of replacing
earlier evidence.

## Test Invocation Contract

Define this function in the execution controller's private PowerShell runner,
not in a new tracked framework. Every `Invoke-Stage2Tests` command below refers
to this exact function. Execute the same focused selector on Release and Debug
before closing its task. Run a failing check first on Release; repeat the red
case on Debug when it concerns backend-specific behavior.

```powershell
function Invoke-Stage2Tests {
    param(
        [ValidateSet('Release', 'Debug')][string]$Backend,
        [Parameter(Mandatory = $true)][string[]]$Selectors,
        [string]$EvidenceRoot,
        [ValidateSet('Qiling', 'Unicorn')][string]$Suite = 'Qiling',
        [string]$LogPath
    )
    $workspace = 'C:/Projekty/Arm64Emu'
    $python = Join-Path $workspace '.venv/Scripts/python.exe'
    $settings = [ordered]@{
        ARM64EMU_WORKSPACE = $workspace
        PYTHONPATH = "$workspace/Unicorn/bindings/python"
        LIBUNICORN_PATH = "$workspace/build/$Backend"
        QL_WINDOWS_ARM64_SAMPLE = "$workspace/build/guests/arm64_windows/hello.exe"
        QL_WINDOWS_ARM64_ROOTFS = "$workspace/Qiling/examples/rootfs/arm64_windows"
        QL_WINDOWS_ARM64_MD_SAMPLE = "$workspace/build/guests/arm64_windows_md/hello.exe"
        QL_WINDOWS_ARM64_MD_ROOTFS = "$workspace/Qiling/examples/rootfs/arm64_windows_md"
        QL_WINDOWS_ARM64_MD_UCRT = "$workspace/build/windows11-arm64-23h2-ucrt/ucrtbase.dll"
        QL_WINDOWS_ARM64_CPP_SAMPLES = "$workspace/build/guests/arm64_windows_cpp/samples.json"
        QL_WINDOWS_ARM64_CPP_ROOTFS = "$workspace/Qiling/examples/rootfs/arm64_windows_cpp"
        QL_WINDOWS_ARM64EC_SAMPLES = "$workspace/build/guests/arm64ec_windows/samples.json"
        QL_WINDOWS_ARM64EC_ROOTFS = "$workspace/Qiling/examples/rootfs/arm64ec_windows"
        QL_WINDOWS_ARM64EC_RUNTIME_SAMPLES = "$workspace/build/guests/arm64ec_windows_runtime/samples.json"
        QL_WINDOWS_ARM64EC_RUNTIME_ROOTFS = "$workspace/Qiling/examples/rootfs/arm64ec_windows_runtime"
        QL_WINDOWS_ARM64EC_RUNTIME_RESULTS = $null
        QL_WINDOWS_ARM64EC_RUNTIME_CLI_RESULTS = $null
        QL_WINDOWS_ARM64EC_CACHE_RESULTS = $null
        QL_WINDOWS_ARM64EC_RESULTS = $null
        QL_WINDOWS_ARM64_CPP_RESULTS = $null
    }
    if ($EvidenceRoot) {
        $settings.QL_WINDOWS_ARM64EC_RUNTIME_RESULTS = "$EvidenceRoot/$Backend/runtime"
        $settings.QL_WINDOWS_ARM64EC_RUNTIME_CLI_RESULTS = "$EvidenceRoot/$Backend/cli"
        $settings.QL_WINDOWS_ARM64EC_CACHE_RESULTS = "$EvidenceRoot/$Backend/mixed-cache"
        $settings.QL_WINDOWS_ARM64EC_RESULTS = "$EvidenceRoot/$Backend/foundation"
        $settings.QL_WINDOWS_ARM64_CPP_RESULTS = "$EvidenceRoot/$Backend/native-cpp"
    }
    $previous = @{}
    foreach ($name in $settings.Keys) {
        $previous[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
        [Environment]::SetEnvironmentVariable($name, $settings[$name], 'Process')
    }
    $testDirectory = if ($Suite -eq 'Unicorn') { "$workspace/Unicorn/tests/regress" } else { "$workspace/Qiling/tests" }
    Push-Location $testDirectory
    try {
        $runner = @'
import os
import sys
import unittest
from pathlib import Path
import qiling
import unicorn
from unicorn.unicorn_py3.unicorn import uclib
workspace = Path(os.environ['ARM64EMU_WORKSPACE']).resolve()
assert Path(qiling.__file__).resolve() == workspace / 'Qiling/qiling/__init__.py'
assert Path(unicorn.__file__).resolve() == workspace / 'Unicorn/bindings/python/unicorn/__init__.py'
expected = Path(os.environ['LIBUNICORN_PATH']).resolve() / 'unicorn.dll'
assert Path(uclib._name).resolve() == expected
print(qiling.__file__, unicorn.__file__, uclib._name, sep='\n')
unittest.main(module=None, argv=['unittest', '-v', *sys.argv[1:]])
'@
        if ($LogPath) {
            & $python -c $runner @Selectors 2>&1 | Tee-Object -FilePath $LogPath
        } else {
            & $python -c $runner @Selectors
        }
        if ($LASTEXITCODE -ne 0) { throw "$Backend tests failed: $($Selectors -join ', ')" }
    }
    finally {
        Pop-Location
        foreach ($name in $settings.Keys) {
            [Environment]::SetEnvironmentVariable($name, $previous[$name], 'Process')
        }
    }
}
```

The preflight and unittest selection above execute in the same interpreter;
runtime children also record their own actual import/DLL/CPU identities.
Use `QLWinSingleTest(callable).run(timeout=600)` for each new real runtime or cache
child. Set the assertion runner's public emulation call to `timeout=300_000_000`
microseconds and `count=10_000_000`; a supported result must observe process
exit before either limit. Set the dedicated runtime initializer limit to
`30_000_000` microseconds. Nested scheduled calls consume their enclosing
coordinator budget; they must not reset it. The child wall limit additionally
bounds construction, staging, teardown, and any initializer calls before the
main run. Preserve original foundation and native limits. If these limits
expose nontermination or an unsupported startup dependency, reduce the failure;
do not increase a limit without a reasoned plan amendment.

Every source task ends with the same sequence: its focused red/green check,
enclosing class on both backends, then only its stated adjacent compatibility
selection. Record actual executed IDs and skips. `git diff --check` and editor
diagnostics are additional checks, not substitutes for executable tests.
Commit steps are execution-stage checkpoints, not authorization to execute
this plan now. The controller must obtain the execution/commit arrangement
before starting Task 1.

## Task 1: Preserve Foundation Build Reuse

Status: complete on 2026-09-16 after independent source and recovery-evidence
reviews. The immutable-input incident and explicitly approved replacement
baseline remain documented in the recovery amendment above. Final foundation
recovery verified341tests and exactly9 original records on each backend,
both real high-half mutation controls, and unchanged3332protected plus67x64
recovery-baseline inputs. Evidence is retained under
`build/windows-arm64ec-runtime-acceptance/20260916T1244550278118Z-foundation-recovery`.
Canonical verification now uses the real builder's read-only `-VerifyOnly`
path, not an ordinary build invocation. The live Qiling gitlink remains
unpublished in the parent until Task12. This is not Stage2 runtime completion.

**Files:**
- Modify: `.vscode/build-windows-arm64.ps1` at the foundation fingerprint/reuse and `samples.json` publication blocks.
- Test: `Qiling/tests/test_windows_arm64ec_integration.py`, `HybridBuildTests`.

**Interfaces:**
- Consumes: the existing JSON-string `build.fingerprint`, `build.artifacts`, and planned foundation commands/artifact names.
- Produces: PowerShell `Get-Arm64ECReuseKey([string]$Fingerprint) -> string`, `Test-Arm64ECReusableBuild([object]$Existing, [string]$Fingerprint, [string]$IdentityDirectory) -> bool`, and `Write-Arm64ECJsonIfChanged([string]$Path, [object]$Value, [int]$Depth = 12) -> void`.
- Retains: existing manifest/index schemas, three identity recipes, `load_hybrid_builds(index_path)`, and original artifact bytes on reuse.

**Contract:** a change only to builder provenance or an unrelated runtime
branch cannot trigger a foundation rebuild. Changed commands, source hashes,
tools, linked libraries, declared metadata recipe version, or artifact contents
must invalidate reuse. Unknown/malformed input fails closed. No timestamp-only
acceptance and no unconditional acceptance of old manifests.

- [x] **Step 1: Add a behavioral regression using only temporary build outputs.**

Add this method to `HybridBuildTests`; its existing `stage_builder` supplies
the current script and foundation sources. Build once in the temporary root,
then change only an unused function in that copied script. The current whole-
script fingerprint rebuilds it and fails the reuse/output oracle.

```python
def test_foundation_reuse_survives_unrelated_builder_change(self):
    with tempfile.TemporaryDirectory(prefix='EC reuse ') as temporary:
        root = Path(temporary)
        script = self.stage_builder(root)

        def invoke_builder():
            result = subprocess.run(
                ['pwsh', '-NoProfile', '-File', str(script), '-SampleSet', 'Arm64EC'],
                cwd=root, capture_output=True, text=True, timeout=900)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            return result.stdout

        def snapshot():
            output = root / 'build/guests/arm64ec_windows'
            return {
                str(path.relative_to(output)): (
                    hashlib.sha256(path.read_bytes()).hexdigest(), path.stat().st_mtime_ns)
                for path in output.rglob('*') if path.is_file()
            }

        invoke_builder()
        before = snapshot()
        script.write_text(script.read_text(encoding='utf-8-sig') +
                          '\nfunction Get-UnusedRuntimeMarker { return 1 }\n',
                          encoding='utf-8')
        output = invoke_builder()
        for identity in sorted(HYBRID_IDS):
            self.assertIn(f'Reusing verified ARM64EC identity {identity}', output)
        self.assertEqual(snapshot(), before)
```

- [x] **Step 2: Run the regression and retain the intended failure.**

```powershell
Invoke-Stage2Tests Release @('test_windows_arm64ec_integration.HybridBuildTests.test_foundation_reuse_survives_unrelated_builder_change')
```

Expected: assertion failure about missing reuse or changed temporary outputs,
not an absent compiler/source. Do not run a red rebuild against canonical
Stage 1 outputs. Record all original native/foundation output hashes before
any subsequent canonical build selection.

- [x] **Step 3: Make recipe comparison explicit and preserve unchanged JSON.**

`Get-Arm64ECReuseKey` parses the JSON using `ConvertFrom-Json -AsHashtable`.
Validate its exact known fields, treating absent `recipeSchema` as version 1
for existing foundation records. Exclude only `builder` from semantic equality;
retain that full script hash as recorded provenance, without rewriting a reused
manifest. The normalized key includes version 1, sources, toolset path/version,
SDK version, tools, ABI archive path/hash/members, artifact names, object compiler
commands, and module linker commands. Reject unknown recipe versions. Bump the
recipe version for a change to generated metadata semantics not represented
by those inputs; do not use the hash of the entire shared script as that version.

Implement the reuse branch around these exact operations:

```powershell
$reusable = Test-Arm64ECReusableBuild -Existing $existing `
    -Fingerprint $fingerprintText -IdentityDirectory $identityDirectory
if ($reusable) {
    Write-Host "Reusing verified ARM64EC identity $($identity.Id)"
    $ecSamples += [pscustomobject]@{ Id = $identity.Id; EntryArchitecture = $identity.EntryArchitecture }
    continue
}
Write-Arm64ECJsonIfChanged -Path (Join-Path $ecRoot 'samples.json') -Value $ecIndex -Depth 6
```

The final `Write-Arm64ECJsonIfChanged` replaces the existing final index write,
not the location immediately after `continue`. Its body serializes through
`ConvertTo-Json`, adds exactly one platform newline, compares the existing UTF-8
content, and writes only different content. Use the same JSON/encoding contract
as existing outputs. `Test-Arm64ECReusableBuild` also requires the exact planned
artifact-name set with no duplicates/path escapes and validates every file's
SHA-256. Catch malformed-record and missing-file failures as `False`; do not
suppress compiler or validator errors.

Add focused `HybridBuildTests` methods named
`test_foundation_reuse_rejects_changed_recipe_or_artifact` and
`test_foundation_reuse_preserves_legacy_manifest_provenance`. Use the existing
PowerShell AST function-extraction probe pattern to call the two new functions
with real temporary files. Mutations are: compiler flag, source digest, tool
digest, ABI archive digest, recipe version, missing/extra/duplicate artifact,
traversal path, and changed bytes. Each returns false; builder-only change
returns true and leaves the old manifest bytes/time untouched.

- [x] **Step 4: Recheck reuse and the strict existing build-record contract.**

```powershell
Invoke-Stage2Tests Release @('test_windows_arm64ec_integration.HybridBuildTests', 'test_windows_arm64ec_integration.HybridBuildRecordTests')
Invoke-Stage2Tests Debug @('test_windows_arm64ec_integration.HybridBuildTests', 'test_windows_arm64ec_integration.HybridBuildRecordTests')
```

Before the existing canonical reuse test runs, verify the new temporary test
passes. Require original canonical source/fixture hashes unchanged afterward,
including the index. There must be no new skip; a missing required foundation
fixture is a prerequisite failure, not a successful task.

- [x] **Step 5: Commit the reviewed build-reuse change in its two owners.**

```powershell
git -C C:/Projekty/Arm64Emu/Qiling add -- tests/test_windows_arm64ec_integration.py
git -C C:/Projekty/Arm64Emu/Qiling commit -m 'test: preserve ARM64EC foundation build reuse'
git -C C:/Projekty/Arm64Emu add -- .vscode/build-windows-arm64.ps1
git -C C:/Projekty/Arm64Emu commit -m 'build: key ARM64EC reuse by effective recipe'
```

Check staged paths before each commit; do not include submodule pointers or
private evidence in these commands.

## Task 2: Build and Validate Both-Linkage Runtime Artifacts

**Depends on:** Task 1.

**Files:**
- Modify: `.vscode/build-windows-arm64.ps1`, `Arm64ECRuntime` descriptor/toolchain/build branch.
- Modify: `Qiling/examples/scripts/arm64ec_build_contract.py`.
- Create/Test: `Qiling/tests/test_windows_arm64ec_runtime.py`, new `HybridRuntimeBuildTests` and `HybridRuntimeBuildRecordTests`.

**Interfaces:**
- Consumes: Task 1 reuse/persistence helpers, existing tool discovery, independent map/range/header helpers, and original guest sources.
- Produces: `-SampleSet Arm64ECRuntime`, always all six IDs; explicit `-RuntimeLibrary` with that mode is rejected before creating output.
- Produces: `load_hybrid_runtime_builds(index_path: Path) -> Dict[str, Mapping[str, object]]` and `runtime_setup_records(index_path: Path) -> Dict[str, object]` in the existing build-contract module.
- Produces: validator CLI `--index PATH --runtime --json`; without `--runtime`, the existing foundation interface and strict rules are unchanged.

Runtime output for every ID is `sample.exe`, `sample.map`, `sample.obj`,
`sample-compiler.pdb`, `sample.pdb`, and `build.json` under that identity's
directory. Record any additional real linker outputs in an explicit artifact
set after observing the normal toolchain; do not silently ignore generated
files. The index is `build/guests/arm64ec_windows_runtime/samples.json`:

```json
{
  "schema": 1,
  "architecture": "arm64ec",
  "sampleSet": "arm64ec-runtime",
  "cpuModel": "ARM64_A72",
  "samples": [
    {"id": "MT/c-hello", "manifest": "MT/c-hello/build.json"},
    {"id": "MD/c-hello", "manifest": "MD/c-hello/build.json"},
    {"id": "MT/cpp-hello", "manifest": "MT/cpp-hello/build.json"},
    {"id": "MD/cpp-hello", "manifest": "MD/cpp-hello/build.json"},
    {"id": "MT/cpp-types", "manifest": "MT/cpp-types/build.json"},
    {"id": "MD/cpp-types", "manifest": "MD/cpp-types/build.json"}
  ]
}
```

Each build record has `schema=1`, `id`, `sample`, `runtimeLibrary`,
`optimization='Od'`, `cpuModel='ARM64_A72'`, `entryArchitecture='arm64ec'`,
`inputs`, `toolchain`, `objects`, `modules`, `artifacts`, `roles`, `data_rvas`,
`outputs`, and `fingerprint`. Reuse existing foundation record shapes for
tools/objects/modules/artifacts/roles; do not reuse its no-CRT expectations.
`outputs` uses the existing native helper keys `executable`, `map`, `object`,
`compilerPdb`, `programPdb`, with file hashes recorded/validated independently.
`data_rvas` uses the module-name-keyed shape already used by foundation builds.
The source and `CppTestEvents.h` hashes are required for C++ identities.

`entryArchitecture='arm64ec'` describes the compiler/program target, not the
ISA at the PE entry-point address. A compiler-generated x64 fast-forward
entry is valid; record its actual range ISA and enter through that checked
range instead of forcing the first instruction onto the ARM engine.

- [ ] **Step 1: Add the runtime builder contract test with an independent ID oracle.**

Create the runtime module with the literal `RUNTIME_IDS` set and module imports
`test_pe`, `test_windows_arm64_cpp as cpp_tests`,
`test_windows_arm64ec as focused_tests`, and
`test_windows_arm64ec_integration as foundation_tests`; do not import their
`TestCase` classes into the module namespace.

In `HybridRuntimeBuildTests`, reuse
`foundation_tests.HybridBuildTests.stage_builder(self, root)` through the
existing temporary-root pattern, adding a copy of `examples/src/windows/except` to the
temporary source tree. Name that helper `stage_runtime_builder(root: Path) -> Path`.
Use a direct subprocess for the first behavioral test so failure is the absent
mode, not an import of an as-yet nonexistent validator:

```python
def test_runtime_builder_uses_normal_startup_for_both_linkages(self):
    with tempfile.TemporaryDirectory(prefix='EC runtime ') as temporary:
        root = Path(temporary)
        script = self.stage_runtime_builder(root)
        result = subprocess.run(
            ['pwsh', '-NoProfile', '-File', str(script), '-SampleSet', 'Arm64ECRuntime'],
            cwd=root, capture_output=True, text=True, timeout=900)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        index = root / 'build/guests/arm64ec_windows_runtime/samples.json'
        entries = json.loads(index.read_text(encoding='utf-8-sig'))['samples']
        self.assertEqual({entry['id'] for entry in entries}, {
            'MT/c-hello', 'MD/c-hello', 'MT/cpp-hello',
            'MD/cpp-hello', 'MT/cpp-types', 'MD/cpp-types'})
        for entry in entries:
            build = json.loads((index.parent / entry['manifest']).read_text(encoding='utf-8-sig'))
            arguments = build['objects'][0]['arguments'] + build['modules'][0]['arguments']
            self.assertIn('/arm64EC', arguments)
            self.assertIn('/MACHINE:ARM64EC', arguments)
            self.assertIn('/' + entry['id'].split('/')[0], arguments)
            self.assertFalse(any(argument.upper().startswith(('/ENTRY:', '/NODEFAULTLIB'))
                                 for argument in arguments), arguments)
            self.assertNotIn('/GS-', arguments)
            self.assertEqual(build['modules'][0]['selectedKind'], 'arm64ec')
```

- [ ] **Step 2: Run it before adding the runtime mode.**

```powershell
Invoke-Stage2Tests Release @('test_windows_arm64ec_runtime.HybridRuntimeBuildTests.test_runtime_builder_uses_normal_startup_for_both_linkages')
```

Expected: the existing `ValidateSet` rejects `Arm64ECRuntime`. If a required
compiler/library is absent after implementation, stop the task with the named
input and inventory; do not change the mode to only one linkage.

- [ ] **Step 3: Inventory real inputs, add descriptors, and use normal startup.**

Use existing discovery for `bin/Hostx64/arm64/cl.exe`, its linker, and x64
`dumpbin.exe`/`lib.exe`. Record paths, versions, and hashes. Inspect the actual
members selected from MSVC `libcmt.lib`, `msvcrt.lib`, `libcpmt.lib`,
`msvcprt.lib`, VCRuntime and SDK UCRT/import archives. Directory names alone
do not qualify their ISA. Preserve compiler/linker search order in the record;
use `/VERBOSE:LIB` output and link maps to identify libraries actually selected.
Check resulting selected-image kinds and imported DLLs with the production
view selector plus independent dumpbin/header/range evidence.

Generate the six descriptors from this fixed source table:

```powershell
$runtimeSources = @(
    @{ Name = 'c-hello'; Source = 'Qiling/examples/src/windows/hello.c'; IsCpp = $false },
    @{ Name = 'cpp-hello'; Source = 'Qiling/examples/src/windows/except/CppHelloWorld.cpp'; IsCpp = $true },
    @{ Name = 'cpp-types'; Source = 'Qiling/examples/src/windows/except/TestCppTypes.cpp'; IsCpp = $true }
)
$arguments = @('/nologo', '/W4', "/$linkage", '/GL-', '/Zi', '/arm64EC', '/arch:armv8.0', '/Od', '/Ob0')
if ($build.IsCpp) {
    $arguments += @('/TP', '/EHsc', '/GR', '/DQL_CPP_ACCEPTANCE=1')
} else {
    $arguments += '/TC'
}
$linkArguments = @('/MACHINE:ARM64EC', '/SUBSYSTEM:CONSOLE', '/INCREMENTAL:NO',
                   '/DEBUG:FULL', '/OPT:NOICF', '/VERBOSE:LIB')
```

Use explicit include/output/map/PDB/library arguments in the established
builder style. Keep the compiler driver's normal CRT entry and default-library
selection; do not copy foundation `/ENTRY`, `/NODEFAULTLIB`, `/GS-`, or custom
load-config code. MSVC ARM64 and SDK UCRT archive directories are candidates
to inspect, not permission to relabel native AA64 objects. Select compatible
normal ARM64EC inputs or report the incompatibility with the actual link log.
Save and restore ambient `CL`, `_CL_`, `LINK`, `INCLUDE`, `LIB`, `LIBPATH`, and
`PATH` around the invocation. Reject a linkage override before output creation.

Publish actual `startup`, `main`, and `normal-exit` symbol roles with exact
object/archive owner, RVA/end, and selected ISA. Static CRT/C++/RTTI body roles
must be located from the `/MT` link map, not any similarly named thunk. C++
data roles require `ql_cpp_event_count`, `ql_cpp_events`, and `ql_cpp_failures`.
Validate full role extents against independently obtained selected code ranges;
do not infer them from decorated-name prefixes alone.

- [ ] **Step 4: Implement the strict runtime validator and rejection matrix.**

`load_hybrid_runtime_builds` must validate exact six IDs before iterating,
reject duplicate/missing/extra records, and validate path containment before
reading any referenced artifact. Reuse existing digest/selected-facts/map
helpers where their contracts apply. Validate all source, tool, archive,
artifact and role identities; `/MT` cannot import dynamic CRT DLLs, `/MD`
must have the workload-appropriate CRT imports. Require normal startup and
the recorded command/PE/ISA facts to agree. Recompute facts from files rather
than trusting sidecar JSON. A normal C++ `/EHsc` flag is not hybrid exception
acceptance.

`runtime_setup_records` returns `{'Samples': [{'Id': identity, 'Path': executable}],
'Peers': []}` in sorted identity order. The empty peer list is deliberate:
these workloads do not grant guest-built provenance to runtime DLLs. Keep
`trusted_guest_dlls` restricted to the existing validated foundation peers.

In `HybridRuntimeBuildRecordTests`, use temporary copied records and mutate
one field at a time: repeated/extra ID, `../` path or alias escape, wrong
linkage, `/ENTRY`, `/NODEFAULTLIB`, dropped `/arm64EC`, changed header/selected
kind, missing hash, wrong archive owner, role in the wrong ISA, extra artifact,
and forged dependency provenance. Assert `ValueError` with the identity and
offending field; immutable originals must remain unchanged. Tests for disabled
mode continue to accept only the original foundation record set.

- [ ] **Step 5: Build, classify, and verify reuse without executing a guest.**

```powershell
Invoke-Stage2Tests Release @('test_windows_arm64ec_runtime.HybridRuntimeBuildTests', 'test_windows_arm64ec_runtime.HybridRuntimeBuildRecordTests')
Invoke-Stage2Tests Debug @('test_windows_arm64ec_runtime.HybridRuntimeBuildTests', 'test_windows_arm64ec_runtime.HybridRuntimeBuildRecordTests')
& C:/Projekty/Arm64Emu/.vscode/build-windows-arm64.ps1 -SampleSet Arm64ECRuntime
if ($LASTEXITCODE -ne 0) { throw 'Runtime build feasibility failed' }
& C:/Projekty/Arm64Emu/.venv/Scripts/python.exe C:/Projekty/Arm64Emu/Qiling/examples/scripts/arm64ec_build_contract.py --index C:/Projekty/Arm64Emu/build/guests/arm64ec_windows_runtime/samples.json --runtime --json
if ($LASTEXITCODE -ne 0) { throw 'Runtime build validation failed' }
```

Run the builder again and require byte/time-stable reuse. Snapshot native and
foundation directories before/after. Capture the actual toolchain inventory
and both-linkage classification as feasibility evidence, explicitly labelled
build-only. Tasks 5 and 6 must still prove uncached execution.

- [ ] **Step 6: Commit the reviewed builder and validator in their owners.**

```powershell
git -C C:/Projekty/Arm64Emu/Qiling add -- examples/scripts/arm64ec_build_contract.py tests/test_windows_arm64ec_runtime.py
git -C C:/Projekty/Arm64Emu/Qiling commit -m 'feat: validate ARM64EC runtime build identities'
git -C C:/Projekty/Arm64Emu add -- .vscode/build-windows-arm64.ps1
git -C C:/Projekty/Arm64Emu commit -m 'build: add both-linkage ARM64EC runtime samples'
```

## Task 3: Collect an Isolated, View-Validated Runtime Closure

**Depends on:** Task 2.

**Files:**
- Modify: `Qiling/examples/scripts/dllscollector.py` at `collect_windows_files`, `build_manifest`, and `verify_manifest`.
- Modify: `.vscode/setup-windows-arm64-md.ps1` sample-set routing and runtime verification.
- Test: `Qiling/tests/test_windows_arm64ec_runtime.py`, new `HybridRuntimeCollectorTests` and `HybridRuntimeSetupTests`.

**Interfaces:**
- Consumes: `runtime_setup_records(index_path)`, `load_hybrid_runtime_builds(index_path)`, existing import/API-set/forwarder closure algorithms, and existing Microsoft-signature verification.
- Produces: `collect_windows_files(..., runtime_index: Optional[Path] = None)` and `verify_manifest(..., runtime_index: Optional[Path] = None)` as additional keyword-only arguments; all existing arguments/return types remain unchanged.
- Produces: collector `--arm64ec-runtime-index PATH` together with `--arch arm64ec` and the six `--sample-set ID EXE` pairs.
- Produces: setup `-SampleSet Arm64ECRuntime [-SampleManifest PATH] [-System32 PATH] [-Registry PATH] [-Ucrt PATH] [-VcRuntimeDirectory PATH] [-Rootfs PATH] [-VerifyOnly] [-Overwrite]`.
- Produces: installed `windows-manifest.json` with existing `required_dlls`, `required_hives`, and per-ID `samples`; runtime-specific fields below distinguish it from the foundation.

```json
{
  "runtime": {
    "schema": 1,
    "sample_set": "arm64ec-runtime",
    "linkages": ["MT", "MD"],
    "cpu": "ARM64_A72",
    "view_schema": 1,
    "policy": "arm64ec-runtime-v1"
  }
}
```

This is the new runtime subsection, not the complete manifest. Do not include
the foundation subsection. Each `samples[id]` adds the current executable
`sha256`, `pe_view`, `view_sha256`, and `runtimeLibrary` to the existing
`path`/`required_dlls` record. DLL records retain their exact existing fields:
`path`, `sha256`, `source_sha256`, `machine`, `selected_machine`, `version`,
`pe_view`, `view_sha256`, `chpe_metadata_version`, and `origin_kind`.

- [ ] **Step 1: Add closure isolation and source-independent verification tests.**

Use `WindowsCollectorTests.make_sources` and the neighboring hybrid collector
mock pattern to define `HybridRuntimeCollectorTests.stage_runtime_sources(root)`.
It returns `(system32, registry, rootfs, samples, inspect, runtime_index)`:
six fake sample paths; `/MT` samples import only the system closure; `/MD`
C imports UCRT/VCRuntime; `/MD` C++ also imports MSVCP. The `inspect` callable
returns the same field shape as `HybridCollectorTests.stage_sources` with
distinct source/view hashes and selected ISA facts. Patch build validation
only for these collector infrastructure tests; real validation is a separate
gate. Test the closure result, not genuine native execution, with this oracle:

```python
def test_runtime_closure_is_per_identity_and_verifies_without_sources(self):
    with tempfile.TemporaryDirectory() as temporary:
        system32, registry, rootfs, samples, inspect, index = self.stage_runtime_sources(Path(temporary))
        with mock.patch.object(collector, 'inspect_pe_binary', side_effect=inspect):
            manifest = collector.collect_windows_files(
                'arm64ec', system32, registry, rootfs, samples=samples, runtime_index=index)
            self.assertNotIn('foundation', manifest)
            self.assertEqual(manifest['runtime']['sample_set'], 'arm64ec-runtime')
            static = set(manifest['samples']['MT/c-hello']['required_dlls'])
            dynamic = set(manifest['samples']['MD/cpp-types']['required_dlls'])
            self.assertNotIn('ucrtbase.dll', static)
            self.assertTrue({'ucrtbase.dll', 'vcruntime140.dll', 'msvcp140.dll'} <= dynamic)
            self.assertTrue(all(entry['origin_kind'] == 'microsoft'
                                for entry in manifest['required_dlls']))
            shutil.rmtree(system32)
            shutil.rmtree(registry)
            collector.verify_manifest(rootfs, 'arm64ec', samples=samples, runtime_index=index)
```

The helper's runtime build-validation patch must be installed with a scoped
context or `addCleanup` and return only the six synthetic build records;
it must not patch the dependency algorithm or verification result.

- [ ] **Step 2: Run the focused collector regression.**

```powershell
Invoke-Stage2Tests Release @('test_windows_arm64ec_runtime.HybridRuntimeCollectorTests.test_runtime_closure_is_per_identity_and_verifies_without_sources')
```

Expected: the current collector rejects the new explicit runtime contract.
Do not change the test to accept its current no-CRT foundation marker.

- [ ] **Step 3: Extend existing collection and setup routing.**

Require `runtime_index` only with ARM64EC architecture and the exact validated
six sample paths/hashes. Reuse `collect_arm64_sample_set`; compute each closure
separately and only then its union. Recompute API-set and forwarded imports
from selected views during installed verification. No `/MT` sample may gain
the `/MD` closure merely because the rootfs contains its files.

In setup, call `runtime_setup_records` through the validator CLI with
`--runtime`. The runtime destination and sample-index defaults are the new
runtime namespace. `-Sample` remains invalid with any sample-set mode.
Preserve source/destination, equality, ancestor/descendant, case, and reparse-
ancestor checks. Protect native C, native MD, native C++, x64, and foundation
roots; also prevent every other setup mode from targeting the runtime root.
Do not invoke a native or foundation rebuild as a setup side effect.

Before creating the runtime rootfs, check ignore handling in its nested Git
repository. Planning confirmed that `arm64ec_windows_runtime/` is not yet
ignored there. Resolve that repository's `info/exclude` with
`git rev-parse --git-path info/exclude`, then use the editor patch tool to add
only `/arm64ec_windows_runtime/` if needed, preserving all existing entries.
Recheck with `git check-ignore -v -- arm64ec_windows_runtime/`. This is local
fixture preparation, not a tracked rootfs change or permission to stage any
private DLL/hive. No ignore configuration has been changed during planning.

For the runtime mode only, do not apply the native `Assert-UcrtPin` or reuse
its hardcoded UCRT acquisition metadata. A supplied UCRT or VC-runtime DLL
must have a valid Microsoft signature and an admissible selected EC/x64 view;
without `-Ucrt`, resolve the actual validated source closure rather than
automatically inserting the native-ARM64 pinned UCRT. Record the actual
source/version/hash/selected-view identities. Required absent or wrong-view
inputs fail before reporting a usable fixture. Keep existing native C/Cpp
pins, defaults, and signature checks byte-for-byte in behavior.

Runtime fixtures have no guest-built DLL exemption. Re-derive origin during
verification; a manifest saying `guest-built` is not authority to skip a
signature. Verify-only uses installed files and current guest build records,
not original system/registry acquisition directories. The producer's `source`
path remains provenance, never a verification dependency.

- [ ] **Step 4: Add rejection and protected-state cases, then run the real setup.**

In the two new classes, cover runtime/foundation marker substitution, unknown
IDs, changed executable/DLL/hive hashes, stale/missing DLL records, source/view
hash disagreement, native-AA64 substitution, duplicate basenames with differing
content, wrong signature, forged guest origin, output overlap in both directions,
and a junction/symlink ancestor. Verify a preexisting destination snapshot is
unchanged on rejection. Reuse existing signature/process/path test doubles;
do not introduce a second collector.

```powershell
Invoke-Stage2Tests Release @('test_windows_arm64ec_runtime.HybridRuntimeCollectorTests', 'test_windows_arm64ec_runtime.HybridRuntimeSetupTests', 'test_windows_arm64ec_integration.HybridCollectorTests', 'test_windows_arm64ec_integration.HybridSetupTests')
Invoke-Stage2Tests Debug @('test_windows_arm64ec_runtime.HybridRuntimeCollectorTests', 'test_windows_arm64ec_runtime.HybridRuntimeSetupTests', 'test_windows_arm64ec_integration.HybridCollectorTests', 'test_windows_arm64ec_integration.HybridSetupTests')
& C:/Projekty/Arm64Emu/.vscode/setup-windows-arm64-md.ps1 -SampleSet Arm64ECRuntime
if ($LASTEXITCODE -ne 0) { throw 'Runtime fixture feasibility failed' }
& C:/Projekty/Arm64Emu/.vscode/setup-windows-arm64-md.ps1 -SampleSet Arm64ECRuntime -VerifyOnly
if ($LASTEXITCODE -ne 0) { throw 'Runtime fixture verification failed' }
```

If defaults cannot supply a compatible closure, retain the inventory and
stop for the input/acquisition decision. Do not add an unapproved download,
copy a native-only DLL, or weaken the test. A successful setup is still not
uncached runtime acceptance.

- [ ] **Step 5: Commit collection and setup changes with explicit paths.**

```powershell
git -C C:/Projekty/Arm64Emu/Qiling add -- examples/scripts/dllscollector.py tests/test_windows_arm64ec_runtime.py
git -C C:/Projekty/Arm64Emu/Qiling commit -m 'feat: collect isolated ARM64EC runtime closures'
git -C C:/Projekty/Arm64Emu add -- .vscode/setup-windows-arm64-md.ps1
git -C C:/Projekty/Arm64Emu commit -m 'build: stage and verify ARM64EC runtime fixtures'
```

## Task 4: Add Explicit Hybrid Runtime Policy and Admission

**Depends on:** Task 3.

**Files:**
- Create: `Qiling/examples/profiles/windows_arm64ec_runtime.ql`.
- Modify: `Qiling/qiling/core.py`, `Qiling/qiling/os/windows/windows.py`, `Qiling/qiling/loader/pe.py`.
- Test: `Qiling/tests/test_windows_arm64ec_runtime.py`, new `HybridRuntimePolicyTests`.
- Modify/Test: `Qiling/tests/test_windows_arm64ec.py`, obsolete profile rejection expectations and existing mode/API/loader regressions.

**Interfaces:**
- Consumes: `profile_setup`, the verified runtime manifest from Task 3, selected views, `ExecutableRanges.lookup`, and current active ISA.
- Produces: frozen `HybridRuntimePolicy(enabled: bool, modules: FrozenSet[str], init_timeout_us: int, schema: int = 1)` in `windows.py`, with `semantic_key() -> str`.
- Produces: `QlOsWindows.parse_hybrid_runtime_profile(profile: ConfigParser, *, explicit: bool) -> HybridRuntimePolicy` and `QlOsWindows.is_hybrid_crt_module(name: str) -> bool`.
- Produces: `QlLoaderPE._load_hybrid_runtime_manifest() -> Mapping[str, object]`, `register_hybrid_crt_image(view, image_base: int, dll_name: str) -> None`, and `is_hybrid_crt_address(address: int) -> bool`.
- Produces: `loader.hybrid_crt_images: Dict[int, HybridRuntimeImage]`, where frozen `HybridRuntimeImage` carries `module`, `base`, `source_sha256`, `view_sha256`, `selected_kind`, and absolute `(start, end, isa)` ranges. The `view` parameter is the existing object returned by `select_image_view`.
- Produces in the runtime test module: `stage_foundation_main(register_cleanup) -> Tuple[str, str]`, a thin wrapper around `focused_tests._stage_hybrid_rootfs(register_cleanup, identity='mixed-image', peer=None)` returning its sample/rootfs as strings.
- Retains: `is_native_crt_module`, `native_crt_images`, native ARM64 exception policy, and existing CALL-override precedence.

The new profile contains exactly these additional policy settings:

```ini
[WINDOWS]
arm64ec_runtime = true
arm64ec_crt_modules = ucrtbase.dll,vcruntime140.dll,vcruntime140_1.dll,vcruntime140_threads.dll,msvcp140.dll,msvcp140_1.dll,msvcp140_2.dll,msvcp140_atomic_wait.dll,msvcp140_codecvt_ids.dll,concrt140.dll
arm64ec_crt_init_timeout = 30000000
```

This declares eligible module names, not required/preloaded DLLs. Native
`native_crt_modules` stays empty and `native_cpp_exceptions` stays false.
Normal default-profile Windows x64 structures and existing heap configuration
are retained. Do not modify the native C++ profile.

- [ ] **Step 1: Add an early profile-selection regression.**

Use `stage_foundation_main` in `HybridRuntimePolicyTests` to reuse the existing
foundation staging implementation without inheriting its discovered tests.
For this constructor-only test, patch loader execution, not engine ownership.

```python
def test_hybrid_runtime_profile_is_selected_before_loading(self):
    sample, rootfs = stage_foundation_main(self.addCleanup)
    profile = {'WINDOWS': {
        'arm64ec_runtime': 'true',
        'arm64ec_crt_modules': 'ucrtbase.dll',
        'arm64ec_crt_init_timeout': '30000000',
    }}
    with patch('qiling.loader.pe.QlLoaderPE.run', return_value=None):
        ql = Qiling([sample], rootfs, windows_arm64ec=True, profile=profile,
                    libcache=False, verbose=QL_VERBOSE.OFF)
    try:
        self.assertEqual(ql.process_arch, QL_ARCH.X8664)
        self.assertEqual(ql.os.hybrid_runtime_policy.modules, frozenset({'ucrtbase.dll'}))
        self.assertEqual(ql.os.native_crt_modules, frozenset())
        self.assertFalse(ql.os.native_cpp_exceptions)
        self.assertFalse(ql.os.is_native_crt_module('ucrtbase.dll'))
        self.assertTrue(ql.os.is_hybrid_crt_module('UCRTBASE.DLL'))
    finally:
        ql._close_hybrid_process()
```

- [ ] **Step 2: Confirm the current early profile rejection.**

```powershell
Invoke-Stage2Tests Release @('test_windows_arm64ec_runtime.HybridRuntimePolicyTests.test_hybrid_runtime_profile_is_selected_before_loading')
```

Expected: the existing `ARM64EC custom profiles` rejection. A nonexistent
helper/test selector or a wrong fixture is not this red result.

- [ ] **Step 3: Parse once before acquisition and keep unsupported policies closed.**

For hybrid construction, call existing `profile_setup(QL_OS.WINDOWS, profile)`
before acquiring engines, validate the dedicated policy, retain the parsed
config, and reuse it at the current profile assignment. Native construction
continues its existing path. An explicit unreadable profile file must fail,
not silently degrade to defaults through `ConfigParser.read`.

`explicit=True` requires `arm64ec_runtime=true`. `profile=None` produces a
disabled runtime policy for foundation/cache-only use. Reject path-containing
or unknown CRT names, nonpositive/ill-typed timeout, unknown hybrid policy keys,
native CRT module settings, native exception enablement, and incompatible
constructor CPU/OS/thread/endian settings before resource acquisition. A normal
runtime profile mapping may override the existing heap/Windows configuration;
that is needed for controlled per-process reconstruction tests. It must not
enable debugger, coverage, snapshots, or extra threads.

`semantic_key()` hashes canonical JSON containing the policy schema, enabled
flag, sorted case-normalized module set, initializer limit, selected-view
schema, fixed A72 requirement, and fixed foundation capability-selection
defaults. Equivalent file/mapping profiles produce equal keys. A changed
policy at the same profile path produces a different key. Do not put paths,
current heap addresses, or live pointers in this semantic identity.

- [ ] **Step 4: Register actual selected runtime ownership transactionally.**

Before runtime admission, `_load_hybrid_runtime_manifest` validates the installed
runtime schema/policy, locates the current main image by actual SHA-256 and
one unambiguous sample identity, and validates that sample's closure. Check
record shape, duplicates, basenames, and containment before reading DLL paths.
Do not require acquisition directories or permit a fixture for another build.

For each loaded declared CRT module, `register_hybrid_crt_image` compares actual
source hash, canonical selected-view hash/kind, and checked ISA ranges with
that closure's record. Journal the new admission immediately in the existing
`ExitStack` transaction; rollback removes it along with the selected view and
IAT/LDR state. Do not add native-only AA64 ranges. `/MT` linked bodies remain
owned by the selected main image and need no fake DLL admission.

At import/API dispatch, combine the new predicate without changing existing
override ordering:

```python
native = ql.loader.is_native_crt_address(address)
if ql.windows_arm64ec:
    native = native or ql.loader.is_hybrid_crt_address(address)
```

`is_hybrid_crt_address` requires enabled policy, the current registered module,
an address in its selected executable range, and matching active ISA. Both a
validated x64 fast-forward export and its EC alias are eligible only in their
respective ISA ranges. Apply this before falling back to a Python CRT hook;
explicit `QL_INTERCEPT.CALL` still wins, while ENTER/EXIT only observe with the
entry ABI. Unknown non-CRT APIs remain errors. Do not make an entire system
DLL native merely because it is a dependency.

Exclude known CRT module names from ordinary guest-export admission regardless
of whether the runtime policy is enabled. Otherwise
`_record_hybrid_guest_exports`/`is_hybrid_guest_export` could bypass missing or
invalid CRT admission. Add
`test_crt_export_cannot_bypass_disabled_or_unvalidated_runtime_policy` to
`HybridRuntimePolicyTests`; the corresponding genuine foundation peer export
must remain eligible. A user CALL override retains its explicit precedence,
but cannot serve as acceptance evidence.

Choose the runtime initializer timeout from `hybrid_runtime_policy` in
`_call_hybrid_dll_entrypoint`, preserving the old foundation timeout when
disabled. Keep the existing scheduled initializer success/false/pause paths;
this task does not bypass a startup defect to get a profile test green.

- [ ] **Step 5: Test admission boundaries, cleanup, and native compatibility.**

Add policy tests for the wrong source/view hash, wrong active ISA, address just
outside a checked range, disabled policy, absent manifest, wrong main hash,
duplicate closure entry, and an unknown runtime module. Include allowed EC
and x64 targets, ordinal exports, and a valid user CALL override. Inject
failure after admission/publication and compare images, import tables,
function tables, helper slots, shared mappings, LDR bytes, and live heap
allocations before/after. Assert no admission survives in another instance.
Use the existing load-transaction fixtures rather than mocking the complete
loader. Use engine/loader spies for early rejection and assert zero calls.

```powershell
Invoke-Stage2Tests Release @('test_windows_arm64ec_runtime.HybridRuntimePolicyTests', 'test_windows_arm64ec.HybridModeTests', 'test_windows_arm64ec.HybridApiTests', 'test_windows_arm64ec.HybridLoadTransactionTests')
Invoke-Stage2Tests Debug @('test_windows_arm64ec_runtime.HybridRuntimePolicyTests', 'test_windows_arm64ec.HybridModeTests', 'test_windows_arm64ec.HybridApiTests', 'test_windows_arm64ec.HybridLoadTransactionTests')
```

Keep the existing generic-custom-profile negative case, but replace any
assertion that all profiles are unsupported with precise dedicated-profile
positive/rejection cases. Cache remains rejected at this point. Run affected
native CRT dispatch checks before committing:

```powershell
Invoke-Stage2Tests Release @('test_windows_arm64_dynamic_crt.NativeCrtPolicyTests')
Invoke-Stage2Tests Debug @('test_windows_arm64_dynamic_crt.NativeCrtPolicyTests')
```

The final native acceptance matrix is still required after runtime/cache
integration.

- [ ] **Step 6: Commit only policy, admission, and their focused tests.**

```powershell
git -C C:/Projekty/Arm64Emu/Qiling add -- examples/profiles/windows_arm64ec_runtime.ql qiling/core.py qiling/os/windows/windows.py qiling/loader/pe.py tests/test_windows_arm64ec.py tests/test_windows_arm64ec_runtime.py
git -C C:/Projekty/Arm64Emu/Qiling commit -m 'feat: add explicit ARM64EC native runtime policy'
```

## Task 5: Prove Normal C Startup on Both Linkages

**Depends on:** Task 4.

**Files:**
- Modify: `Qiling/tests/test_windows_arm64ec_runtime.py`.
- Modify only for an observed reduced failure: `Qiling/qiling/loader/pe.py`, `Qiling/qiling/os/windows/windows.py`, `Qiling/qiling/os/windows/arm64ec.py`, or the exact existing non-CRT DLL API owner named by the failing stack.
- Test: existing `HybridInitializerTests`, `HybridApiTests`, and coordinator budget tests in `Qiling/tests/test_windows_arm64ec.py` when their behavior is touched.

**Interfaces:**
- Consumes: Tasks 2-4, `QLWinSingleTest.run(timeout)`, `_stage_windows_arm64_cache_rootfs`, `is_cpp_runtime_python_code`, `is_native_body_instruction`, and `_run_with_hybrid_audit`.
- Produces: `load_runtime_builds() -> Dict[str, Mapping[str, object]]`, a wrapper over the production runtime validator using `QL_WINDOWS_ARM64EC_RUNTIME_SAMPLES`.
- Produces: `stage_runtime_case(directory: Path, identity: str) -> Tuple[Path, Path, List[Path], Mapping[str, object]]`, returning sample, rootfs, selected DLL paths, and build.
- Produces: `run_runtime_case(sample: Path, rootfs: Path, dll_paths: Sequence[Path], build: Mapping[str, object], *, libcache=False, argv: Sequence[str] = (), heap_padding: int = 0, occupied_bases: Sequence[int] = ()) -> dict`.
- Produces: `run_staged_runtime_case(identity: str) -> dict` for isolated uncached execution only; cached processes will share a parent-owned temporary fixture through a separate Task 9 runner.
- Produces: `snapshot_runtime_sources(identity: str) -> Dict[str, str]`, hashing the canonical identity directory, runtime index, and source rootfs files with fresh SHA-256 reads.
- Produces: `assert_runtime_result(result: Mapping[str, object], identity: str, mode: str) -> None` and `record_runtime_result(identity: str, mode: str, result: Mapping[str, object]) -> None`.
- Produces: `HybridRuntimeOracleTests` and `HybridRuntimeAcceptanceTests.test_c_hello_uncached` in the new module.

Keep these helpers in the runtime test module. Import neighboring test modules
as modules, not their `TestCase` classes, to avoid duplicate unittest discovery.
The new result schema uses `id`, `mode`, `cpu_model`, `backend_path`,
`qiling_path`, `unicorn_path`, `output`, `events`, `failures`, `main_returns`,
`termination`, `exit_code`, `stop_reason`, `startup`, `body_roles`,
`initializers`, `required_initializers`, `actual_dlls`, `python_crt_calls`,
`restores`, `saves`, `cache_before`, `cache_after`, `source_hashes`,
`source_hashes_after_cleanup`, and `staged_root_removed`. Task 6 adds the
type-specific `rtti_visits` evidence. Mode is assigned by the parent runner,
not inferred from a hit counter.

The runtime writer validates the literal identity/mode, copies the result,
adds `id` and `mode`, converts stdout bytes to UTF-8 text for JSON, and writes
`QL_WINDOWS_ARM64EC_RUNTIME_RESULTS/<identity>/<mode>.json` with `open('x')`.
It returns without writing only when that environment variable is unset;
the final evidence gate requires it to be set. Preserve the original in-memory
bytes for the runtime predicate and call the writer only after cleanup/input
checks. Serialize only primitive observations, never live engine/Capstone objects.

- [ ] **Step 1: Add exact C output/exit/native-body oracles and the bounded runner.**

`stage_runtime_case` uses the existing staging helper with the current sample's
`required_dlls` only. Copy the original runtime manifest into the temporary
rootfs for admission; the process must validate only its selected sample's
files, not demand other workloads' DLLs. Keep all original manifest identities
and source hashes intact. Reset the staged registry overlay between processes,
using `reset_cpp_overlay`, and never reset source fixtures.

Implement the C acceptance method with the real child helper signature:

```python
def test_c_hello_uncached(self):
    for identity in ('MT/c-hello', 'MD/c-hello'):
        with self.subTest(identity=identity):
            result = test_pe.QLWinSingleTest(
                lambda: run_staged_runtime_case(identity)).run(timeout=600)
            assert_runtime_result(result, identity, 'uncached')
            record_runtime_result(identity, 'uncached', result)
```

The C branch of the independent predicate includes these exact checks, in
addition to the provenance/initialization checks specified below:

```python
assert result['output'] in (b'Hello, World!\n', b'Hello, World!\r\n')
assert result['main_returns'] == [0]
assert result['termination'] == [0]
assert result['exit_code'] == 0 and result['stop_reason'] == 'exit'
assert result['python_crt_calls'] == []
assert {'startup', 'main', 'normal-exit'} <= {entry['role'] for entry in result['startup']}
assert any(entry['role'] == 'stdio' and entry['computations'] and entry['argument_reads']
           for entry in result['body_roles'])
if mode == 'uncached':
    assert result['restores'] == [] and result['saves'] == []
    assert result['cache_before'] == {} and result['cache_after'] == {}
```

`startup` and each `body_roles` entry carry actual module, selected view,
active ISA, addresses, and source/map/export ownership. `computations` contains
executed non-control/non-hint instructions inside the independently identified
body; `argument_reads` contains real reads of the C Hello World format/output
buffer, with bytes and guest addresses. A manifest role label or export-entry
visit alone cannot satisfy either list.

- [ ] **Step 2: Install observation before loading, then run the C gate.**

Wrap `QlLoaderPE.run` with an observer-installing wrapper that calls the original
loader, following `run_hybrid_case` in the foundation integration module. Set
stdout, ExitProcess ENTER observation, mapped-role code/memory hooks, and
initializer recording before invoking that original loader. Use
`_run_with_hybrid_audit(audit, body)` and register the Qiling owner immediately
after construction returns. Its existing constructor guards handle failed
construction. Keep the Python CRT profiler through owner cleanup, including
construction/run/close failures, and restore the previously installed profiler.

Call the guest without changing its entry point or compiler thunks:

```python
profile = Path(__file__).resolve().parents[1] / 'examples/profiles/windows_arm64ec_runtime.ql'
ql = register_resource(Qiling(
    [str(sample), *argv], str(rootfs), windows_arm64ec=True,
    cputype=ARM64_CPU_MODEL.ARM64_A72, profile=str(profile),
    verbose=QL_VERBOSE.OFF, libcache=libcache))
assert ql._hybrid.engines['arm64ec'].ctl_get_cpu_model() == ARM64_CPU_MODEL.ARM64_A72.value
assert ql.process_arch == QL_ARCH.X8664
assert not ql.os.user_defined_api[QL_INTERCEPT.CALL]
ql.run(timeout=300_000_000, count=10_000_000)
assert ql._hybrid.exit_status == 0
```

```powershell
Invoke-Stage2Tests Release @('test_windows_arm64ec_runtime.HybridRuntimeAcceptanceTests.test_c_hello_uncached')
```

Record the first actual outcome. A passing first run needs no invented red
claim; demonstrate predicate sensitivity separately. A failure must report the
actual image/ISA/PC/API or initializer event and preserve its raw log.

- [ ] **Step 3: Reduce any failed startup at its existing owner, then repair that contract.**

The task's known integration surfaces are selected CRT admission, x64-layout
TEB/PEB/heap/command-line initialization, entry-ISA calling convention, and the
existing `schedule_initializer`/`schedule_call`/`_finish_hybrid_initializer`
flow. Do not broaden native target admission speculatively. When a normal
startup Windows API fails, record its actual prototype/arguments and use the
existing API owner and Windows structure definitions for the smallest test.
The permitted implementation cycle is:

```text
actual failing C identity and backend
-> one bounded reproducer with exact arguments/registers/expected Windows result
-> same focused test red
-> edit only the deciding loader/coordinator/API owner
-> same test green
-> rerun the failing C identity
```

This is a feasibility gate, not a promise that currently unexecuted vendor
startup code already works. If the observed defect cannot be expressed with
the existing single-process/coordinator and bounded API contracts, or requires
mixed-stack exceptions, unsupported CPU instructions, vendor patching, or a new
runtime acquisition, stop here and amend the plan with that concrete evidence.
Do not replace unresolved behavior with a Python CRT hook or an unconditional
success return. A directly required startup API is not skipped merely because
its name mentions exceptions.

Required initialization is derived from selected DLL entry points and the
actual closure, not the profile's whole eligible-module list. Every required
CRT initializer must have exactly one successful sentinel return with a
nonzero result; every `required-native` event must succeed. Distinguish the
existing `kernel32`/`kernelbase` modeled bootstraps and true absent entry points;
neither supplies native-initializer credit. A CRT DLL cannot use those labels
to avoid running its required entry point. Test FALSE return, thrown hook
error, timeout, supported pause/resume, and reentrant load from a modeled API.
Preserve caller flow/API-return provenance and the single outer-run budget.

- [ ] **Step 4: Prove the harness rejects false success and preserves source state.**

In `HybridRuntimeOracleTests`, define `runtime_result(identity: str) -> dict`
as a labelled synthetic valid-result factory with the documented fields and
literal expected values. Mutate output, native computation list,
argument reads, default-only exit status, missing main return, each required
initializer's completion/result, wrong ISA/body owner, wrong DLL closure,
Python CRT activity, and unexpected cache paths. Each mutation must raise
`AssertionError`; the intact synthetic control must pass. These are predicate
tests, not runtime records. Test profiler restoration on construction/run/close
exceptions using the existing audit helper tests as the model.

`run_staged_runtime_case` fingerprints all files in the canonical identity
directory and source rootfs before staging and after temporary cleanup, even
when execution raises. Compare the union of before/after paths to catch new
cache/overlay files. Record cache fingerprints separately from immutable inputs.
Install no CALL override, return-value repair, pre-run FFS patch, or native-host
execution. Collect actual source imports/backend path and CPU query in the
child. Capture main return using the entry ISA's real return location and stack
phase; do not assume every main entry has ARM64 LR semantics.

```powershell
Invoke-Stage2Tests Release @('test_windows_arm64ec_runtime.HybridRuntimeOracleTests', 'test_windows_arm64ec_runtime.HybridRuntimeAcceptanceTests.test_c_hello_uncached', 'test_windows_arm64ec.HybridInitializerTests')
Invoke-Stage2Tests Debug @('test_windows_arm64ec_runtime.HybridRuntimeOracleTests', 'test_windows_arm64ec_runtime.HybridRuntimeAcceptanceTests.test_c_hello_uncached', 'test_windows_arm64ec.HybridInitializerTests')
```

Require both C identities to execute successfully on both backends with no
new skips. Retain any reduced production-fix selectors beside their owning
tests and rerun those selectors before closing the task.

- [ ] **Step 5: Commit the reviewed C runtime acceptance and scoped repairs.**

```powershell
git -C C:/Projekty/Arm64Emu/Qiling add -- tests/test_windows_arm64ec_runtime.py
git -C C:/Projekty/Arm64Emu/Qiling diff --name-only
```

Explicitly stage only additional production/test paths actually required by
Step 3 after reviewing their diff; do not stage the entire tree. Then:

```powershell
git -C C:/Projekty/Arm64Emu/Qiling commit -m 'feat: verify both-linkage ARM64EC C startup'
```

## Task 6: Prove C++ Runtime and Type Lifetimes Uncached

**Depends on:** Task 5.

**Files:**
- Modify: `Qiling/tests/test_windows_arm64ec_runtime.py`.
- Reuse without changing native oracles: `Qiling/tests/test_windows_arm64_cpp.py` and the existing guest event header/sources.
- Modify only for a reduced normal-runtime failure: the existing runtime/loader/API owners identified by Task 5's procedure.

**Interfaces:**
- Consumes: Task 5 staging/runner/result/predicate interfaces; `assert_cpp_workload_output`, `CORE_EVENTS`, `map_functions`, and `is_native_body_instruction` from the native C++ tests.
- Produces: `HybridRuntimeAcceptanceTests.test_cpp_hello_uncached` and `test_cpp_types_uncached`, each covering both linkages; `rtti_visits` evidence and C++ branches in `assert_runtime_result`.
- Produces: the hard uncached checkpoint: exactly six successful runtime identities per backend, required before Task 7.

- [ ] **Step 1: Extend the predicate with literal C++ workload expectations.**

Keep these literals in the acceptance tests as independent source-contract
oracles and check that the native helper's events still agree:

```python
CPP_RUNTIME_EVENTS = {
    'cpp-hello': [1, 3, 4, 2],
    'cpp-types': [1, 3, 10, 10, 11, 12, 13, 14, 15, 16, 17, 18, 4, 18, 2],
}
workload = identity.split('/')[1]
native_workload = {'cpp-hello': 'hello', 'cpp-types': 'types'}[workload]
cpp_tests.assert_cpp_workload_output(native_workload, result['output'])
assert result['events'] == CPP_RUNTIME_EVENTS[workload]
assert result['events'] == cpp_tests.CORE_EVENTS[native_workload]
assert result['failures'] == 0
assert result['main_returns'] == [0] and result['termination'] == [0]
assert result['python_crt_calls'] == []
if workload == 'cpp-types':
    assert result['rtti_visits']
    assert result['output'].count(b'GOOD') == 12
    assert result['output'].count(b'BAD') == 0
```

Extend `body_roles` to require actual C++ runtime computation in `/MT` linked
library ranges or `/MD` MSVCP-owned selected ranges. Require at least the
native test's three distinct body-instruction addresses; all must be in the
correct selected ISA, not padding, control-only thunks, or an arbitrary DLL
address. For types, observe the real `RTDynamicCast` computation and guest
object/vtable reads as well as the program's ordered successful/failed-cast
events. Do not execute a throwing reference cast in place of the unchanged
failed pointer cast.

- [ ] **Step 2: Add and run both C++ uncached acceptance methods.**

```python
def test_cpp_types_uncached(self):
    for identity in ('MT/cpp-types', 'MD/cpp-types'):
        with self.subTest(identity=identity):
            result = test_pe.QLWinSingleTest(
                lambda: run_staged_runtime_case(identity)).run(timeout=600)
            assert_runtime_result(result, identity, 'uncached')
            record_runtime_result(identity, 'uncached', result)

def test_cpp_hello_uncached(self):
    for identity in ('MT/cpp-hello', 'MD/cpp-hello'):
        with self.subTest(identity=identity):
            result = test_pe.QLWinSingleTest(
                lambda: run_staged_runtime_case(identity)).run(timeout=600)
            assert_runtime_result(result, identity, 'uncached')
            record_runtime_result(identity, 'uncached', result)
```

```powershell
Invoke-Stage2Tests Release @('test_windows_arm64ec_runtime.HybridRuntimeAcceptanceTests.test_cpp_hello_uncached', 'test_windows_arm64ec_runtime.HybridRuntimeAcceptanceTests.test_cpp_types_uncached')
```

Read failures before editing production. Normal iostream/RTTI startup may
exercise APIs absent from the C path, but that does not authorize enabling
the native ARM64 exception profile. Apply the same reduced-owner red/green
cycle and explicit scope blockers as Task 5.

- [ ] **Step 3: Observe full normal lifetime and validate sensitivity.**

Read `ql_cpp_event_count`, `ql_cpp_events`, and `ql_cpp_failures` using their
validated data RVAs after observed termination and before cleanup. Bound the
count to `1..128`; read little-endian 32-bit events. Capture construction before
main, normal return, destructors/atexit after main, and exact stdout. Both
linkages use the same dedicated profile. Do not share allocation ownership
between separately linked CRTs or claim exception-driven cleanup.

Add predicate mutants for one omitted destructor, reordered constructor,
nonzero failure counter, missing RTTI body, wrong RTTI module/ISA, only a thunk
visit, a Python CRT call during initialization/teardown, and a silently skipped
required initializer. Keep the passing control and failing mutants separate
from genuine runtime evidence. Check shared TEB identity, last-error state,
and entry-phase-appropriate stack alignment where native callbacks cross ISAs;
do not relax the original foundation register oracles.

- [ ] **Step 4: Close the uncached runtime feasibility checkpoint on both backends.**

Use a fresh ignored evidence directory for this checkpoint, distinct from the
later final cache matrix, and pass it as `-EvidenceRoot` to the following calls:

```powershell
$uncachedEvidenceRoot = Join-Path 'C:/Projekty/Arm64Emu/build/windows-arm64ec-runtime-acceptance' ([DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffffffZ') + '-uncached')
New-Item -ItemType Directory -Path $uncachedEvidenceRoot -ErrorAction Stop | Out-Null
Invoke-Stage2Tests Release @('test_windows_arm64ec_runtime.HybridRuntimeOracleTests', 'test_windows_arm64ec_runtime.HybridRuntimeAcceptanceTests') -EvidenceRoot $uncachedEvidenceRoot
Invoke-Stage2Tests Debug @('test_windows_arm64ec_runtime.HybridRuntimeOracleTests', 'test_windows_arm64ec_runtime.HybridRuntimeAcceptanceTests') -EvidenceRoot $uncachedEvidenceRoot
```

At execution, assign `$uncachedEvidenceRoot` to a newly created
`build/windows-arm64ec-runtime-acceptance/<UTC-run-id>-uncached` directory.
Require the exact set `{(identity, 'uncached') for identity in RUNTIME_IDS}`
on each backend, zero new skips, successful required initialization, current
source/backend/A72 identity, and unchanged canonical inputs. No cache files
may exist or be consulted in this checkpoint. Build/fixture success alone
cannot release Task 7.

- [ ] **Step 5: Commit the reviewed normal C++ runtime/type slice.**

```powershell
git -C C:/Projekty/Arm64Emu/Qiling add -- tests/test_windows_arm64ec_runtime.py
git -C C:/Projekty/Arm64Emu/Qiling diff --name-only
```

Review and explicitly stage only the actual scoped owner/test repairs, then:

```powershell
git -C C:/Projekty/Arm64Emu/Qiling commit -m 'feat: verify ARM64EC C++ runtime and normal lifetimes'
```

## Task 7: Implement the Bounded Hybrid Cache Record

**Depends on:** the successful six-identity, both-backend uncached checkpoint in Task 6.

**Files:**
- Create: `Qiling/qiling/loader/pe_arm64ec_cache.py`.
- Modify: `Qiling/qiling/loader/pe_arm64ec.py` for the selected-template data type only.
- Modify: `Qiling/qiling/loader/pe.py`, adding hybrid operations to `QlPeCache` without changing its native methods.
- Test: `Qiling/tests/test_windows_arm64ec_runtime.py`, new `HybridCacheCodecTests` using the existing focused PE fixture helper.

**Interfaces:**
- Produces in `pe_arm64ec.py`: frozen `SelectedImageTemplate(kind: str, preferred_base: int, raw: bytes)`; `raw` means selected PE file-layout bytes, not mapped process memory.
- Produces in `pe_arm64ec_cache.py`: frozen `HybridCacheIdentity` and `HybridCacheEntry` below, `HybridCacheFormatError(ValueError)`, `encode_hybrid_cache(entry) -> bytes`, `decode_hybrid_cache(data: bytes, expected: HybridCacheIdentity) -> HybridCacheEntry`, `load_hybrid_cache(path: Path, expected) -> Optional[HybridCacheEntry]`, and `save_hybrid_cache(path: Path, entry) -> None`.
- Produces on existing `QlPeCache`: `hybrid_cache_filename(path: str, identity: HybridCacheIdentity) -> str`, `restore_hybrid(path: str, identity) -> Optional[HybridCacheEntry]`, and `save_hybrid(path: str, entry) -> None`.
- Retains: five-field `QlPeCacheEntry`, `.cache2` filenames, native `restore`/`save`, and the core hybrid cache guard until Task 8.

```python
@dataclass(frozen=True)
class HybridCacheIdentity:
    source_sha256: str
    source_size: int
    source_kind: str
    selected_kind: str
    view_schema: int
    policy_sha256: str
    cpu_model: int
    schema: int = 1

    def key(self) -> str:
        payload = json.dumps(asdict(self), sort_keys=True, separators=(',', ':'), allow_nan=False)
        return hashlib.sha256(payload.encode('ascii')).hexdigest()

@dataclass(frozen=True)
class HybridCacheEntry:
    identity: HybridCacheIdentity
    template: SelectedImageTemplate
    view_sha256: str
```

`view_sha256` is the SHA-256 of the canonical preferred-base selected mapped
image, matching existing fixture `view_sha256` semantics. It is not the hash
of rebased/process-mutated data. Source kinds map only as follows:
`arm64ec -> arm64ec`, `arm64x -> arm64x-ec`, `x64 -> x64`. Native AA64 and
object-machine ARM64EC records cannot enter this hybrid cache.

The filename preserves the original directory and case-folds the DLL basename:
`<dll-path>.<identity.key()>.arm64ec-cache1`. Do not read `.cache2` to look for a
hybrid hit. Cache schema 1, selected-view schema 1, and semantic policy identity
are independently checked; changed source bytes with preserved timestamps
must create a different identity. Do not memoize source hashes solely by
mtime/size across loads.

- [ ] **Step 1: Write round-trip, namespace, and identity rejection tests.**

Use `focused_tests._hybrid_fixture`, the existing synthetic metadata PE derived
from a private copy of the native C build. This tests cache data/selection,
not compiler-produced ARM64EC execution; no relabeled native code is executed.
The native C build is a prerequisite, but no runtime DLL/guest run is needed.
The round-trip constructs an immutable entry from the raw fixture and the
existing preferred selected view:

```python
def test_round_trip_preserves_an_unbound_selected_template(self):
    with tempfile.TemporaryDirectory() as temporary:
        path = focused_tests._hybrid_fixture(Path(temporary))
        raw = path.read_bytes()
        view = select_image_view(str(path))
        try:
            identity = HybridCacheIdentity(
                source_sha256=hashlib.sha256(raw).hexdigest(), source_size=len(raw),
                source_kind='arm64ec', selected_kind='arm64ec', view_schema=1,
                policy_sha256='b' * 64, cpu_model=ARM64_CPU_MODEL.ARM64_A72.value)
            template = SelectedImageTemplate(view.kind, view.base, raw)
            entry = HybridCacheEntry(identity, template, hashlib.sha256(view.data).hexdigest())
            encoded = encode_hybrid_cache(entry)
            restored = decode_hybrid_cache(encoded, identity)
            self.assertEqual(restored, entry)
            private = bytearray(restored.template.raw)
            private[0] ^= 1
            self.assertEqual(encode_hybrid_cache(restored), encoded)
        finally:
            view.close()
```

Initially the new codec API is absent; record that as new-feature red, not as
proof of a legacy corruption bug. The behavioral integration red is Task 8's
existing cache guard. Add valid-control plus one-field mutation tests for
source hash/size/kind, selected kind, CPU, policy key, cache/view schema, and
canonical base. `decode_hybrid_cache` raises `HybridCacheFormatError`; the
file-level restore converts unusable cache content to a miss.

- [ ] **Step 2: Run the focused new codec selection.**

```powershell
Invoke-Stage2Tests Release @('test_windows_arm64ec_runtime.HybridCacheCodecTests')
```

Keep these tests lightweight and independent of a runtime rootfs. A syntax
error or unrelated missing package is not the intended new-API failure.

- [ ] **Step 3: Implement a bounded data-only envelope and atomic writes.**

Use this exact binary envelope, with no compression or pickle:

```python
MAGIC = b'QLAEC01\0'
HEADER = struct.Struct('<8sIQ')
MAX_METADATA_BYTES = 64 * 1024
MAX_TEMPLATE_BYTES = 128 * 1024 * 1024
MAX_IMAGE_BYTES = 512 * 1024 * 1024

metadata = {
    'identity': asdict(entry.identity),
    'preferred_base': entry.template.preferred_base,
    'template_sha256': hashlib.sha256(entry.template.raw).hexdigest(),
    'view_sha256': entry.view_sha256,
}
encoded_metadata = json.dumps(metadata, sort_keys=True, separators=(',', ':'), allow_nan=False).encode('ascii')
encoded = HEADER.pack(MAGIC, len(encoded_metadata), len(entry.template.raw)) + encoded_metadata + entry.template.raw
```

Before allocation/read, reject a file larger than header plus the two stated
limits. Validate magic and unsigned declared lengths before reading payloads;
require exact file length, no trailing bytes, and a nonempty raw PE payload.
Reject duplicate JSON keys, unknown/missing fields, NaN/infinity, non-ASCII
metadata, invalid UTF-8, invalid hex digests, booleans in integer fields,
negative/out-of-range bases/sizes, mismatched kinds, and unsupported schemas.
The JSON shape is a flat metadata object plus one flat `identity` object;
nested arrays/objects in its scalar fields are invalid. Catch parse/recursion
errors as malformed data without treating them as executable input.

Verify the raw-template checksum, actual payload size, exact expected identity,
and the preferred-base metadata. Task 8 must additionally validate the PE and
recompute canonical selected mapped-image hash before guest publication; a
checksum is corruption detection, not authority to admit code or replace a
fixture's trusted view identity. Do not deserialize ranges, callbacks, class
instances, imported addresses, helper pointers, initialized globals, or contexts.

`load_hybrid_cache` returns `None` for absent, malformed, stale, or incompatible
records. The loader will use full fresh source validation on a miss. Unexpected
I/O errors retain contextual diagnostics; they must not produce a fabricated
hit. `save_hybrid_cache` validates its entry, writes a unique temporary sibling
using `tempfile`, flushes and `os.fsync`s it, closes it, then `os.replace`s the
destination. On failure remove only that temporary file and propagate the
error; never truncate/delete a prior valid entry. No startup-mutated bytes
are available to this codec interface.

- [ ] **Step 4: Exercise malformed input and failed-write state preservation.**

Test zero/oversized/truncated length fields, extra bytes, invalid JSON,
duplicate keys, deeply nested JSON, altered template bytes, bad PE/base metadata,
and malicious pickle-shaped bytes. Patch `pickle.load` and `pickle.loads` to
raise if called and assert neither is reached by hybrid methods. PE semantic
rejection itself is checked through Task 8's materializer, not by pretending
the codec alone is a loader.

Precreate a valid destination, inject a short/failed write and failed
`os.replace`, then assert identical original bytes/mtime and no abandoned
temporary siblings. A missing destination stays absent on a failed save.
Test basename case normalization and native/hybrid namespaces independently.
Keep actual file I/O in temporary directories.

```powershell
Invoke-Stage2Tests Release @('test_windows_arm64ec_runtime.HybridCacheCodecTests')
Invoke-Stage2Tests Debug @('test_windows_arm64ec_runtime.HybridCacheCodecTests')
```

- [ ] **Step 5: Commit the isolated codec and native-compatible cache API.**

```powershell
git -C C:/Projekty/Arm64Emu/Qiling add -- qiling/loader/pe_arm64ec_cache.py qiling/loader/pe_arm64ec.py qiling/loader/pe.py tests/test_windows_arm64ec_runtime.py
git -C C:/Projekty/Arm64Emu/Qiling commit -m 'feat: add bounded versioned ARM64EC cache records'
```

## Task 8: Reconstruct Cached Views Through the Existing Loader

**Depends on:** Task 7.

**Files:**
- Modify: `Qiling/qiling/loader/pe_arm64ec.py`, `Qiling/qiling/loader/pe.py`, `Qiling/qiling/core.py`.
- Test: `Qiling/tests/test_windows_arm64ec_runtime.py`, new `HybridCacheReconstructionTests`.
- Modify/Test: `Qiling/tests/test_windows_arm64ec.py` and `Qiling/tests/test_windows_arm64ec_integration.py`, precise replacements for obsolete universal cache rejection assertions.

**Interfaces:**
- Consumes: Task 7 types/cache API, Task 4 admission policy, current selected-view metadata parser, and the existing binding/ExitStack transaction.
- Produces: `materialize_selected_template(path: str, template: SelectedImageTemplate, *, image_base: Optional[int] = None) -> SelectedImage` in `pe_arm64ec.py`.
- Produces: an appended defaulted `SelectedImage.template: Optional[SelectedImageTemplate] = None` field; preserve all existing positional fields/call sites.
- Produces: `QlLoaderPE._hybrid_cache_identity(path: str) -> HybridCacheIdentity`, using actual source bytes/classification and the parsed semantic policy.
- Produces: `QlLoaderPE._prepare_hybrid_view(view: SelectedImage) -> SelectedImage`, factoring the existing x64 executable-range completion and native-only rejection for both fresh and cached acquisition.
- Retains: public `select_image_view(path, *, image_base=None)`, `load_dll(name, is_driver=False)`, selected image/range semantics, and all native cache/publication behavior.

- [ ] **Step 1: Add the existing-behavior red for enabled hybrid caching.**

Use the real privately staged foundation image and the existing constructor
test pattern; suppress loader execution only for this early-selection test:

```python
def test_hybrid_accepts_the_versioned_cache_owner_before_loading(self):
    sample, rootfs = stage_foundation_main(self.addCleanup)
    cache = QlPeCache()
    with patch('qiling.loader.pe.QlLoaderPE.run', return_value=None):
        ql = Qiling([sample], rootfs, windows_arm64ec=True, libcache=cache,
                    verbose=QL_VERBOSE.OFF)
    try:
        self.assertIs(ql.loader.libcache, cache)
        self.assertEqual(ql.process_arch, QL_ARCH.X8664)
    finally:
        ql._close_hybrid_process()
```

Put the method in `HybridCacheReconstructionTests`, using Task 4's fixture wrapper.
Add focused cold/warm load tests in `HybridCacheReconstructionTests` with a
fresh process per load and original fixture copies. Initially run the mode
test alone:

```powershell
Invoke-Stage2Tests Release @('test_windows_arm64ec_runtime.HybridCacheReconstructionTests.test_hybrid_accepts_the_versioned_cache_owner_before_loading')
```

Expected: the current `ARM64EC DLL cache` error. Do not remove the guard until
Steps 2 and 3 implement the actual reconstruction path.

- [ ] **Step 2: Capture canonical raw selected bytes and extract final materialization.**

In `select_image_view`, capture `selected_raw` after validated symbol-6 and
symbol-7 selection, before any actual-base relocation and before
`parse_data_directories` can mutate parsed import thunks. Preserve this raw
buffer directly; do not regenerate a template with `pe.write()` after import
parsing. Its preferred base is the selected header's original ImageBase.

Move the existing final relocation/reparse/metadata/mapped-image phase into
`materialize_selected_template`. It accepts already selected file-layout bytes;
it never calls Arm64X fixup/override selection on those bytes. Reparse with
`fast_load=True`, validate canonical base, image bounds, machine/view coherence,
sections, relocations, imports/exports, and hybrid metadata before publication.
Keep the existing Arm64X selected-view parser flags and native-only exclusions.
Bound cached `SizeOfImage` by `MAX_IMAGE_BYTES` before materializing buffers.

For a different requested base, relocate the private fast-loaded PE once,
write/reparse it before full directory parsing, then build fresh metadata and
`bytearray` mapped data. The returned `SelectedImage.template` still refers to
the immutable original canonical raw bytes. Plain native calls to the existing
selector keep their current behavior; the hybrid codec rejects their kind.
Move `_selected_hybrid_view`'s x64 section-range completion and native-only
rejection into `_prepare_hybrid_view`. Its fresh wrapper and every cached or
rebased materialization call that helper, so x64-only peers receive checked
executable ranges even without CHPE metadata. Do not change the standalone
selector's x64 return contract merely to repair the loader's cached branch.

Verify canonical mapped hash from the template at its preferred base; compare
it with the cached `view_sha256` and, for runtime admission, the installed
fixture's expected selected-view hash. Do not compare a rebased memory hash
with the canonical fixture hash. During Task 4's uncached path that canonical
identity can be obtained by a separate preferred-view selection; this task
replaces that duplicate selection with the validated immutable template.

- [ ] **Step 3: Join cache hits and misses before binding/publication.**

In the hybrid branch of `load_dll`, create the expected identity from actual
source hash/size, `classify_image`, selected-kind mapping, A72, view schema,
and `hybrid_runtime_policy.semantic_key()`. Check source stability if any
separate read occurs during selection; an unstable source must not acquire
an entry under the wrong hash. A hit materializes the cached template; a miss
uses full `select_image_view` validation and captures its canonical template.

The acquisition portion has this concrete cache API shape:

```python
identity = self._hybrid_cache_identity(dll_path)
cached_hybrid = self.libcache.restore_hybrid(dll_path, identity) if self.libcache else None
if cached_hybrid is None:
    selected_view = self._selected_hybrid_view(dll_path)
    template = selected_view.template
    if self.libcache:
        entry = HybridCacheEntry(identity, template, hashlib.sha256(selected_view.data).hexdigest())
        self.libcache.save_hybrid(dll_path, entry)
else:
    selected_view = self._prepare_hybrid_view(
        materialize_selected_template(dll_path, cached_hybrid.template))
```

Run all record/PE/canonical-hash validation before accepting the hit shown
above. If cached materialization itself is malformed, close its private PE,
treat it as a miss, and validate/load the source afresh. Do not catch a failure
after guest publication/initialization as a cache miss and retry within a
partially used process. Invalid source images always fail.

After acquiring a canonical view, choose the actual available base using the
existing allocation policy. If it differs, close the unused parsed view and
materialize the same template at that base, without rereading/reselecting
Arm64X bytes. Then run the common existing export population, current command-
line allocation, IAT/forwarder/API-set resolution, function tables, ExtraRFE,
alias/guest exports, shared mapping, helper registration, runtime admission,
LDR publication, imports, and required initializer path. Register every undo
immediately; preserve journal nesting, pause-owned transactions, and failure
poisoning after rollback.

Keep all legacy `restore`/`save` branches native-only; the hybrid path must
never instantiate `QlPeCacheEntry` or read `.cache2`. A hybrid hit must not
take the old `loaded=True` shortcut that skips reconstruction or initialization.
Capture/save the template before `_populate_dll_exports`, never afterward.
A later failed initializer can leave a valid immutable disk template, but
no initialized process state or successful acceptance record.

Only now replace both the core constructor guard and the separate
`QlLoaderPE.__init__` guard with precise acceptance of `False`, `None`, `True`,
and a `QlPeCache` instance/subclass supporting the hybrid API.
Reject an arbitrary legacy-only cache object before acquiring engines. Default
foundation invocations still pass `libcache=False`; do not enable their tasks.
Replace old universal rejection cases in `HybridModeTests` and
`HybridWorkflowTests` with the invalid legacy-only-object case; the positive
cache execution/reconstruction cases remain in the Stage 2 test module.

- [ ] **Step 4: Prove rebase, per-process state, rollback, and cache isolation.**

Use the existing synthetic PE builder and real peer fixture helpers, not a
new PE implementation. Add methods to `HybridCacheReconstructionTests` for:

| Test Name | Discriminating Oracle |
| --- | --- |
| `test_warm_rebase_rebuilds_iat_helpers_and_function_metadata` | Occupy preferred base before loading; original occupied bytes remain unchanged; actual mapped IAT, exports/forwarders, helper slots, PE directories, executable ranges, primary tables and ARM64 ExtraRFE all use the new base and correct format. |
| `test_cached_template_receives_no_second_view_fixup_or_relocation` | Preferred and displaced loads agree with independently selected source facts; spy on symbol-6/7 application for cached material and verify known relocated pointer values are adjusted once. |
| `test_warm_command_line_and_heap_state_are_process_local` | Cold and warm have different narrow/wide arguments and a deliberate `0x2000` heap padding; real strings/PEB and CRT export pointers reflect the new arguments and forced new allocation addresses, while cached bytes/time remain unchanged. |
| `test_warm_required_initializer_runs_again` | Separate-process initializer observation/counter returns success in each process; no completed/initialized state is recovered from cache. |
| `test_failed_cached_publication_restores_the_full_loader_snapshot` | Inject failures at IAT binding, helper write, LDR publication, and required initializer; compare the existing loader snapshot plus runtime admission and live heap allocations; verify rollback and expected poisoning. |
| `test_malformed_cache_falls_back_but_invalid_source_still_fails` | Corrupt header/payload/view, observe a miss and fresh validated load; corrupt the actual source and prove the same cache cannot bypass source validation. |
| `test_hybrid_never_calls_the_legacy_pickle_cache` | Patch legacy restore/save and pickle functions to fail; real hybrid cold/warm loads still use only the new methods. |

Additional identity cases change source bytes without changing mtime, the
profile at the same path, cache/view schema, and selected kind. Check current
DLL source hash, canonical selected hash, and independently parsed metadata;
a cached declaration is not the expected oracle. Compare actual shared bytes
from both engines, not just the public memory facade. Do not flush engine
translation caches manually in executable-write coherence tests.

Where a focused loader test suppresses initializers to isolate mapping, label
it accordingly; it does not satisfy the real warm initialization gate in
Task 9. Main images remain uncached and retain their current transactional
ExtraRFE handling. Cache only dependencies; never restore the whole process.

- [ ] **Step 5: Run focused reconstruction and legacy cache compatibility.**

```powershell
Invoke-Stage2Tests Release @('test_windows_arm64ec.HybridModeTests', 'test_windows_arm64ec_runtime.HybridCacheCodecTests', 'test_windows_arm64ec_runtime.HybridCacheReconstructionTests', 'test_windows_arm64ec.HybridLoadTransactionTests', 'test_windows_arm64ec.HybridLoaderRebaseTests', 'test_windows_arm64_dynamic_crt.WarmCrtRelocationTests')
Invoke-Stage2Tests Debug @('test_windows_arm64ec.HybridModeTests', 'test_windows_arm64ec_runtime.HybridCacheCodecTests', 'test_windows_arm64ec_runtime.HybridCacheReconstructionTests', 'test_windows_arm64ec.HybridLoadTransactionTests', 'test_windows_arm64ec.HybridLoaderRebaseTests', 'test_windows_arm64_dynamic_crt.WarmCrtRelocationTests')
```

Also run `test_windows_arm64.WindowsPeCacheRegressionTests` and
`test_windows_arm64.WindowsPeEntryFrameTests` through `Invoke-Stage2Tests` on
both backends. Do not replace the existing five-field native cache assertions
with the new hybrid schema assertions.

- [ ] **Step 6: Commit the complete loader reconstruction slice.**

```powershell
git -C C:/Projekty/Arm64Emu/Qiling add -- qiling/loader/pe_arm64ec.py qiling/loader/pe.py qiling/core.py tests/test_windows_arm64ec.py tests/test_windows_arm64ec_integration.py tests/test_windows_arm64ec_runtime.py
git -C C:/Projekty/Arm64Emu/Qiling commit -m 'feat: reconstruct ARM64EC cached views per process'
```

## Task 9: Verify the Runtime Cold/Warm Matrix

**Depends on:** Task 8.

**Files:**
- Modify: `Qiling/tests/test_windows_arm64ec_runtime.py`.
- Modify: `Qiling/tests/test_windows_arm64ec_integration.py` for one reusable hybrid cache observer only.
- Modify a runtime/cache owner only for a failing reduced case from this task.

**Interfaces:**
- Produces in the existing integration module: `ObservedHybridPeCache(QlPeCache)` with `restores: List[dict]` and `saves: List[str]`.
- Produces in the runtime module: `fingerprint_hybrid_caches(rootfs: Path) -> Dict[str, Tuple[str, int]]` and `run_runtime_cache_pair(identity: str) -> Dict[str, dict]` with exactly `cold` and `warm` keys.
- Produces: `HybridRuntimeCacheMatrixTests.test_all_runtime_identities_cold_and_warm` and focused extra process-state tests; existing uncached methods remain the only writers of the six uncached runtime records.
- Extends runtime results with `expected_dll_paths`, `expected_cache_paths`, `selected_views`, `process_id`, and `process_nonce`; fields are observations/expected fixture identities, not admission authority.

Place the common cache observer in the integration module because the runtime
module already consumes its audit helpers. Do not import the runtime test
module back into the integration module and create a circular dependency.

- [ ] **Step 1: Add cold/warm event predicates and a shared non-substituting observer.**

The observer calls the real cache methods before recording results:

```python
class ObservedHybridPeCache(QlPeCache):
    def __init__(self):
        self.restores = []
        self.saves = []

    def restore_hybrid(self, path, identity):
        entry = super().restore_hybrid(path, identity)
        self.restores.append({
            'path': os.path.normcase(path),
            'cache_path': self.hybrid_cache_filename(path, identity),
            'key': identity.key(), 'hit': entry is not None,
        })
        return entry

    def save_hybrid(self, path, entry):
        result = super().save_hybrid(path, entry)
        self.saves.append(self.hybrid_cache_filename(path, entry.identity))
        return result
```

Derive `expected_dll_paths` from the independently validated per-ID staged
closure. Derive expected cache filenames from the source/selected-policy
identities and the separately tested filename contract, not from observed
restore/save lists. Check exact lists/counters, including duplicates, and
enumerate the complete actual cache set. The mode-specific predicate is:

```python
assert sorted(event['path'] for event in result['restores']) == sorted(result['expected_dll_paths'])
assert set(result['cache_after']) == set(result['expected_cache_paths'])
if mode == 'cold':
    assert result['cache_before'] == {}
    assert all(not event['hit'] for event in result['restores'])
    assert sorted(result['saves']) == sorted(result['expected_cache_paths'])
elif mode == 'warm':
    assert all(event['hit'] for event in result['restores'])
    assert result['saves'] == []
    assert result['cache_before'] == result['cache_after']
```

`fingerprint_hybrid_caches` maps every `*.arm64ec-cache1` filename to fresh
SHA-256 and `st_mtime_ns`. Also reject any `.cache2` or unexpected cache/temp
artifact in these new temporary fixtures. The warm test must consume the
cold files, not a newly staged directory with a misleading `warm` label.

Add `HybridRuntimeOracleTests.test_warm_cache_requires_real_hits_without_rewrite`.
Extend its synthetic valid-result factory with the fields above, then mutate
one hit to false, add a save, change only mtime, change only bytes, omit one
path, add one path, and repeat one restore. The intact warm control passes;
every mutant fails while runtime/native/initializer fields remain valid.

- [ ] **Step 2: Run the focused predicate, then implement the real two-process pair.**

```powershell
Invoke-Stage2Tests Release @('test_windows_arm64ec_runtime.HybridRuntimeOracleTests.test_warm_cache_requires_real_hits_without_rewrite')
```

`run_runtime_cache_pair` fingerprints canonical sources, stages one private
per-ID closure in a parent-owned `TemporaryDirectory`, and invokes the real
runner in two separate `QLWinSingleTest(...).run(timeout=600)` children. Create
`ObservedHybridPeCache()` inside each child. Capture cold fingerprints, reset
only the staged registry overlay, then launch warm without rebuilding or
recopying DLLs. Each child records its actual process ID and a new UUID nonce;
use the nonce and actual process-creation path as freshness proof rather than
assuming OS process IDs can never be reused.

The children run the same profile and public emulation limits as Task 5.
Warm must revalidate and reconstruct its image views, run required initializers
and startup again, and reproduce all native computation/output/lifetime oracles.
Compare actual loaded DLL names with the per-ID closure. Reuse the existing
selected-view record helper for canonical view identities and actual bases;
do not infer active ISA from the image filename.

After both children and cleanup, compare source snapshots including added
paths, set `staged_root_removed`, and return the two complete records. On any
failure, preserve attributable logs and relevant malformed-cache bytes/hash
in the private evidence directory before deleting temporary files. Record
success only after post-cleanup immutable-input checks pass.

- [ ] **Step 3: Run every runtime identity cold/warm and retain the existing uncached path.**

```python
def test_all_runtime_identities_cold_and_warm(self):
    for identity in sorted(RUNTIME_IDS):
        with self.subTest(identity=identity):
            records = run_runtime_cache_pair(identity)
            self.assertEqual(set(records), {'cold', 'warm'})
            self.assertNotEqual(records['cold']['process_nonce'], records['warm']['process_nonce'])
            for mode in ('cold', 'warm'):
                assert_runtime_result(records[mode], identity, mode)
                record_runtime_result(identity, mode, records[mode])
```

```powershell
Invoke-Stage2Tests Release @('test_windows_arm64ec_runtime.HybridRuntimeCacheMatrixTests.test_all_runtime_identities_cold_and_warm')
Invoke-Stage2Tests Debug @('test_windows_arm64ec_runtime.HybridRuntimeCacheMatrixTests.test_all_runtime_identities_cold_and_warm')
```

This class supplies twelve records per backend. Together with the existing
six uncached records, the final runtime set is exactly 18, not 24 or an alias
of the native C++ matrix. Use a fresh evidence root for any full rerun to
avoid replacing records from a different source state.

- [ ] **Step 4: Exercise a real warm process with changed arguments, heap, and load base.**

Add `test_real_warm_runtime_reconstructs_rebased_process_state` using
`MD/c-hello`. Cold uses `argv=('cold-argument',)`; warm uses
`argv=('warm-argument',)`, `heap_padding=0x2000`, and a preferred DLL address
occupied before loader execution. Implement those runner options through the
pre-load observer hook, not through a changed vendor image or cached record.
Record actual narrow/wide PEB and `_acmdln`/`_wcmdln` contents/pointers, mapped
IAT/helper/directory/range bytes, and native body execution at the displaced
base. Require the forced pointer differences and byte/time-identical cache.
Without explicit heap padding, equal guest virtual addresses would be valid.

This extra regression is not a nineteenth runtime matrix record. It has its
own test/failure evidence and does not call the matrix record writer. Add
real initializer-failure and cleanup observation where codec-only mocks
cannot prove the per-process contract.

```powershell
Invoke-Stage2Tests Release @('test_windows_arm64ec_runtime.HybridRuntimeCacheMatrixTests.test_real_warm_runtime_reconstructs_rebased_process_state', 'test_windows_arm64ec_runtime.HybridRuntimeOracleTests')
Invoke-Stage2Tests Debug @('test_windows_arm64ec_runtime.HybridRuntimeCacheMatrixTests.test_real_warm_runtime_reconstructs_rebased_process_state', 'test_windows_arm64ec_runtime.HybridRuntimeOracleTests')
```

- [ ] **Step 5: Commit runtime cache acceptance and any reviewed owning fix.**

```powershell
git -C C:/Projekty/Arm64Emu/Qiling add -- tests/test_windows_arm64ec_runtime.py tests/test_windows_arm64ec_integration.py
git -C C:/Projekty/Arm64Emu/Qiling diff --name-only
```

Stage actual reduced cache/runtime repairs explicitly, then:

```powershell
git -C C:/Projekty/Arm64Emu/Qiling commit -m 'test: verify ARM64EC runtime cold and warm cache matrix'
```

## Task 10: Preserve Mixed Execution Across Cached Processes

**Depends on:** Task 9.

**Files:**
- Modify: `Qiling/tests/test_windows_arm64ec_integration.py`.
- Modify/Test: `Qiling/tests/test_windows_arm64ec_runtime.py`, the Stage 2 cached predicate, matrix runner, record writer, and `HybridMixedCacheMatrixTests`.
- Modify the existing loader/coordinator only for a reduced cached mixed-call failure.

**Interfaces:**
- Extends `run_hybrid_case(sample: Path, rootfs: Path, build: dict, *, variant: str = 'baseline', libcache=False) -> dict`; all existing callers keep the false default and original semantics.
- Produces in the existing integration module: `assert_hybrid_execution(result: dict, identity: str, variant: str) -> None`, extracting only the non-cache portion of the existing oracle without weakening it.
- Retains: `assert_hybrid_result(result, identity, variant)` as the original strict uncached wrapper, with both legacy and hybrid cache absence enforced.
- Produces in the runtime module: `assert_hybrid_cached_result(result: dict, identity: str, mode: str) -> None`, `run_mixed_cache_matrix(identity: str) -> Dict[str, dict]`, and `record_mixed_cache_result(identity: str, mode: str, result: dict) -> None`.
- Produces: `HybridMixedCacheMatrixTests.test_mixed_arrangements_all_cache_modes`, covering exactly three IDs times uncached/cold/warm.

- [ ] **Step 1: Preserve the original oracle and add cache-specific negative controls.**

Refactor the shared execution assertions without changing numeric results,
observed argument reads, initialization, original-source cleanup, per-ISA
native bodies, compiler thunk provenance, full-vector checks, or boundary/
terminal-frame accounting. `assert_hybrid_result` still requires no cache
participation. Do not clear cache fields in a copied result to trick the old
oracle into accepting a cached run.

The new cached predicate calls `foundation_tests.assert_hybrid_execution(result,
identity, 'baseline')` plus the exact cold/warm path/hit/no-rewrite contract from Task 9.
An uncached mixed-cache record uses the original strict wrapper. Keep cache
observation and the shared execution predicate in the existing integration
module; put the new cache-only predicate with its Stage 2 tests in the runtime
module. Update `_cache_paths` to detect both `.cache2` and
`.arm64ec-cache1`; unexpected cache formats cannot escape the uncached oracle.

Add `HybridMixedCacheMatrixTests.test_cached_predicate_keeps_mixed_call_and_view_oracles`.
Use `foundation_tests.HybridAcceptanceTests().hybrid_result(identity)` as the
existing synthetic record builder without importing its class into the runtime
module's namespace. A valid cached-baseline
control passes; mutate one native compare argument read, wrong selected view,
one body ISA, an unresolved handoff, peer initializer count, and a warm rewrite.
Each must fail for its corresponding preserved contract.

- [ ] **Step 2: Run the old predicate controls and the new cached control.**

```powershell
Invoke-Stage2Tests Release @('test_windows_arm64ec_runtime.HybridMixedCacheMatrixTests.test_cached_predicate_keeps_mixed_call_and_view_oracles')
```

Run the existing `HybridAcceptanceTests` predicate methods affected by the
extraction, selected by their exact method names before the production runner
is changed. A failure in a formerly strict uncached oracle is a refactor defect,
not permission to relax the foundation.

- [ ] **Step 3: Stage original no-CRT closures and launch three distinct processes.**

`run_mixed_cache_matrix` stages an original foundation identity using
`stage_hybrid_case`, with no runtime profile and no additional CRT DLLs.
Uncached runs first through `run_hybrid_case(..., libcache=False)`; reset its
private registry overlay before cold. Cold and warm each create their own
`ObservedHybridPeCache` inside a new bounded child, sharing only the parent-
owned immutable staged files and cold cache entries. Reset the overlay before
warm; do not recopy or alter DLLs/cache files between cold and warm.

Check the source snapshots before staging and after cleanup, including added
artifact paths. Preserve actual EC/x64 peer DLL selection, IAT/exports/forwarders,
compiler FFS/entry/exit/adjustor paths, shared process state, required native
initialization, actual body execution, and observed exit. A real guest peer's
`ql_fixture_attaches` is one in each new process, not a carried-over count or
initializer bypass. Keep the original register, patched-FFS, and rebase variants
uncached; do not relabel the baseline cache matrix as coverage of those variants.

```python
def test_mixed_arrangements_all_cache_modes(self):
    for identity in ('mixed-image', 'ec-exe-x64-dll', 'x64-exe-ec-dll'):
        with self.subTest(identity=identity):
            records = run_mixed_cache_matrix(identity)
            self.assertEqual(set(records), {'uncached', 'cold', 'warm'})
            for mode in ('uncached', 'cold', 'warm'):
                if mode == 'uncached':
                    foundation_tests.assert_hybrid_result(records[mode], identity, 'baseline')
                else:
                    assert_hybrid_cached_result(records[mode], identity, mode)
                record_mixed_cache_result(identity, mode, records[mode])
```

The writer uses `QL_WINDOWS_ARM64EC_CACHE_RESULTS/<identity>/<mode>.json`,
exclusive creation, and full source/backend/process identity. It never writes
to `QL_WINDOWS_ARM64EC_RESULTS`, which remains the original foundation namespace.
It copies the result and adds `id=identity` and `mode`, while preserving the
original `identity` and `variant='baseline'` fields used by the foundation
predicate. The parent supplies the complete cache fingerprints and expected
path sets before writing; never reconstruct those expected sets from emitted
restore events.

- [ ] **Step 4: Run new mixed-cache and original nine-case acceptance on both backends.**

```powershell
Invoke-Stage2Tests Release @('test_windows_arm64ec_runtime.HybridMixedCacheMatrixTests', 'test_windows_arm64ec_integration.HybridAcceptanceTests')
Invoke-Stage2Tests Debug @('test_windows_arm64ec_runtime.HybridMixedCacheMatrixTests', 'test_windows_arm64ec_integration.HybridAcceptanceTests')
```

Require nine new mixed-cache records and the original nine uncached foundation
identity/variant records separately in the final evidence run. Preserve the
existing full-vector high-half mutation sensitivity and live FFS patch sequence;
do not convert a compiler tail jump into a claimed register restoration.
New cached mixed-call failures follow the same reduced-owner red/green cycle,
with exact caller flow/API-return provenance retained across initialization.

- [ ] **Step 5: Commit the reviewed cached mixed-execution regression slice.**

```powershell
git -C C:/Projekty/Arm64Emu/Qiling add -- tests/test_windows_arm64ec_integration.py tests/test_windows_arm64ec_runtime.py
git -C C:/Projekty/Arm64Emu/Qiling diff --name-only
```

Review/stage any exact owning repair separately, then:

```powershell
git -C C:/Projekty/Arm64Emu/Qiling commit -m 'test: preserve mixed ARM64EC execution across cache reloads'
```

## Task 11: Add Runtime Workflows and Verify the Real CLI

**Depends on:** Task 10.

**Files:**
- Modify: `.vscode/tasks.json`.
- Modify/Test: `Qiling/tests/test_windows_arm64ec_runtime.py`, new `HybridRuntimeWorkflowTests`.
- Modify/Test: `Qiling/tests/test_windows_arm64ec_integration.py`, the exact additive-task-set assertion and already-obsolete universal cache rejection assertion only.
- Modify `Qiling/qiling/cli.py` only if a focused forwarding/exit-status test demonstrates a defect; its current profile/cache arguments already provide the required interface.

**Interfaces:**
- Produces: the seven task records and picker below, with no change to any existing task/input record.
- Produces: test-only `expected_runtime_tasks() -> Dict[str, dict]`, `expected_runtime_picker() -> dict`, `run_runtime_cli_case(identity: str) -> dict`, and `record_runtime_cli_result(identity: str, result: dict) -> None` in the runtime test module.
- Produces: `HybridRuntimeWorkflowTests.test_exact_runtime_tasks_and_picker`, `test_cli_forwards_runtime_profile_and_cache_before_construction`, `test_real_cli_runtime_matrix`, and `test_foundation_module_selection_excludes_runtime_cases`.
- Consumes: the existing CLI `--windows-arm64ec`, `--profile`, `--libcache`, and microsecond `--timeout`; do not add a second runtime flag or invent a `--count` option.

Exact picker:

```json
{
    "id": "windowsArm64EcRuntimeSample",
    "type": "pickString",
    "description": "Windows ARM64EC runtime sample",
    "default": "MT/c-hello",
    "options": ["MT/c-hello", "MD/c-hello", "MT/cpp-hello", "MD/cpp-hello", "MT/cpp-types", "MD/cpp-types"]
}
```

All task records use `type='process'`, `problemMatcher=[]`, and the following
commands/arguments. Build has `group='build'` and no dependencies. Setup/verify
use the existing two-entry source-binding/Release environment. Run/test use
the complete environment in `Invoke-Stage2Tests`, expressed with
`${workspaceFolder}` and their selected backend, excluding result-directory
variables; never overwrite a user's evidence destination with a fixed path.
Test's working directory is `${workspaceFolder}/Qiling/tests`.

| Exact Label | Command and Arguments | Ordered Dependencies |
| --- | --- | --- |
| `Build/Windows ARM64EC runtime samples` | `pwsh -NoProfile -File ${workspaceFolder}/.vscode/build-windows-arm64.ps1 -SampleSet Arm64ECRuntime` | None |
| `Setup/Windows ARM64EC runtime rootfs` | `pwsh -NoProfile -File ${workspaceFolder}/.vscode/setup-windows-arm64-md.ps1 -SampleSet Arm64ECRuntime` | `Build/All/Release`, `Build/Windows ARM64EC runtime samples` |
| `Verify/Windows ARM64EC runtime rootfs` | Same setup command with final `-VerifyOnly` | `Build/All/Release`, `Build/Windows ARM64EC runtime samples` |
| `Run/Windows ARM64EC runtime/Release` | Workspace Python with the literal run argument array below | `Build/All/Release`, `Build/Windows ARM64EC runtime samples`, `Verify/Windows ARM64EC runtime rootfs` |
| `Run/Windows ARM64EC runtime/Debug` | Same run arguments, explicitly Debug backend environment | `Build/All/Debug`, `Build/Windows ARM64EC runtime samples`, `Verify/Windows ARM64EC runtime rootfs` |
| `Test/Windows ARM64EC runtime/Release` | Workspace Python `-m unittest -v test_windows_arm64ec test_windows_arm64ec_integration test_windows_arm64ec_runtime` | `Build/All/Release`, `Build/Windows ARM64EC runtime samples`, `Verify/Windows ARM64EC runtime rootfs`, `Verify/Windows ARM64EC rootfs` |
| `Test/Windows ARM64EC runtime/Debug` | Same three modules, explicitly Debug backend environment | `Build/All/Debug`, `Build/Windows ARM64EC runtime samples`, `Verify/Windows ARM64EC runtime rootfs`, `Verify/Windows ARM64EC rootfs` |

Use `dependsOrder='sequence'` on every task with dependencies. Literal run
arguments are:

```json
[
    "${workspaceFolder}/Qiling/qltool", "run", "-f",
    "${workspaceFolder}/build/guests/arm64ec_windows_runtime/${input:windowsArm64EcRuntimeSample}/sample.exe",
    "--rootfs", "${workspaceFolder}/Qiling/examples/rootfs/arm64ec_windows_runtime",
    "--windows-arm64ec",
    "--profile", "${workspaceFolder}/Qiling/examples/profiles/windows_arm64ec_runtime.ql",
    "--timeout", "300000000", "--verbose", "off"
]
```

Run defaults are uncached. Tests perform the full uncached/cold/warm set.
CLI exposes a time limit but no instruction-count option; actual CLI probes
use `300_000_000` microseconds plus a `600`-second containing subprocess,
while assertion runners retain their additional instruction limit.

- [ ] **Step 1: Add a structural task/picker regression with independent expected records.**

Implement `expected_runtime_tasks` from the literal table/arrays, including
all option environments and dependency order. `expected_runtime_picker`
returns the JSON object above. Use clear concise `detail` strings describing
normal runtime startup or the complete test matrix; do not describe Stage 2
as full parity. Compare operative fields, not a substring of a command line.

```python
def test_exact_runtime_tasks_and_picker(self):
    workspace = Path(os.environ['ARM64EMU_WORKSPACE'])
    document = json.loads((workspace / '.vscode/tasks.json').read_text(encoding='utf-8'))
    tasks = {entry['label']: entry for entry in document['tasks']}
    self.assertEqual(len(tasks), len(document['tasks']))
    expected = expected_runtime_tasks()
    self.assertEqual({label for label in tasks if 'ARM64EC runtime' in label}, set(expected))
    fields = ('type', 'command', 'args', 'options', 'dependsOn', 'dependsOrder', 'group', 'problemMatcher')
    actual = {label: {field: tasks[label].get(field) for field in fields} for label in expected}
    wanted = {label: {field: record.get(field) for field in fields} for label, record in expected.items()}
    self.assertEqual(actual, wanted)
    pickers = {entry['id']: entry for entry in document['inputs']}
    self.assertEqual(len(pickers), len(document['inputs']))
    self.assertEqual(pickers['windowsArm64EcRuntimeSample'], expected_runtime_picker())
```

```powershell
Invoke-Stage2Tests Release @('test_windows_arm64ec_runtime.HybridRuntimeWorkflowTests.test_exact_runtime_tasks_and_picker')
```

Expected: missing runtime task records. Do not make the test green by changing
the old foundation task labels, environments, dependencies, or picker.

- [ ] **Step 2: Add the seven task objects and check old-task/discovery preservation.**

Append the new objects in the existing Windows task style. Extend the old
foundation workflow assertion to expect the exact union of its seven labels
and these seven runtime labels, rather than asserting that every label
containing `ARM64EC` must be a foundation task. Keep all of its existing record
assertions intact. Compare every preexisting task/input record against the
planning-baseline JSON as a one-time change audit; do not embed a permanently
required historical Git commit into ordinary installed-package tests.

In `test_foundation_module_selection_excludes_runtime_cases`, use
`unittest.TestLoader().loadTestsFromNames(['test_windows_arm64ec',
'test_windows_arm64ec_integration'])`, flatten the suite, and assert that no
ID starts with `test_windows_arm64ec_runtime.`. Also assert that all Stage 2
`TestCase` classes named in Tasks 2-11 have `__module__` equal to the runtime
module. Do not execute that loaded suite inside the discovery test and do
not count discovery as acceptance.

Check backend restoration by running the Release-configured verify prerequisite
and then a Debug runtime CLI child: its actual loaded DLL must be Debug.
Environment text alone is not evidence of that property.

- [ ] **Step 3: Verify CLI forwarding and actual selected-profile execution.**

Use the existing `HybridWorkflowTests.run_cli` helper through the integration
module to test these exact arguments before real execution:

```python
arguments = [
        'run', '-f', 'sample.exe', '--rootfs', 'rootfs', '--windows-arm64ec',
        '--profile', 'windows_arm64ec_runtime.ql', '--libcache',
        '--timeout', '300000000', '--verbose', 'off',
]
ql = mock.Mock()
ql.windows_arm64ec = True
ql.os.exit_code = 0
ql._hybrid.exit_status = 0
code, kwargs, ql, _handled = foundation_tests.HybridWorkflowTests.run_cli(self, arguments, ql=ql)
self.assertEqual(code, 0)
self.assertEqual(kwargs['profile'], 'windows_arm64ec_runtime.ql')
self.assertIs(kwargs['windows_arm64ec'], True)
self.assertIs(kwargs['libcache'], True)
ql.run.assert_called_once_with(timeout=300000000)
```

Retain rejection of debugger/coverage/multithreading and failure when the
hybrid process has no observed exit, regardless of a default OS zero status.

`run_runtime_cli_case(identity)` stages temporary runtime inputs and runs the
real `qltool` parser/entry point in a new subprocess with timeout 600 and the
same arguments as the task after resolving its input. A scoped test wrapper
may observe construction, actual Qiling/Unicorn/DLL imports, A72 query,
profile enablement, initialization and exit; it must call the original CLI
and real Qiling constructor and never replace guest behavior. Check exact
workload output and unchanged original inputs after cleanup. No CALL overrides
or pre-run code patches are allowed. Run all six identities on each backend.

`record_runtime_cli_result` uses the separate
`QL_WINDOWS_ARM64EC_RUNTIME_CLI_RESULTS/<identity>.json` namespace with
exclusive creation; it must not add records to the 18-case runtime matrix.
Each record includes actual backend/source/CPU/profile identity, argv, bounds,
exit status, and workload identity. `test_real_cli_runtime_matrix` calls this
helper for the six literal runtime IDs; mocked parser tests do not write records.

```powershell
Invoke-Stage2Tests Release @('test_windows_arm64ec_runtime.HybridRuntimeWorkflowTests', 'test_windows_arm64ec_integration.HybridWorkflowTests')
Invoke-Stage2Tests Debug @('test_windows_arm64ec_runtime.HybridRuntimeWorkflowTests', 'test_windows_arm64ec_integration.HybridWorkflowTests')
```

- [ ] **Step 4: Verify a final runtime task through the VS Code task runner.**

Load the deferred workspace task tools at execution time. Run the actual
`Run/Windows ARM64EC runtime/Debug` task with the recorded picker choice
`MD/cpp-types`, or the noninteractive `Test/Windows ARM64EC runtime/Debug`
task when direct picker control is unavailable. Attribute output and exit
status to the final runtime task, not only a preceding build/verify terminal.
Preserve the actual task label, dependency outcomes, picker choice where used,
backend evidence, and final exit status in the private workflow report.

If the output API only returns prerequisite output, use independently
attributable final-task output and state that tool limitation. Do not claim
that all seven task variants ran through VS Code. This is the required
workflow-integration gate; do not run multiple expensive equivalent task
variants merely for reassurance. Direct CLI probes above cover both backends
and every workload identity.

- [ ] **Step 5: Commit the workflow source changes without completion claims.**

```powershell
git -C C:/Projekty/Arm64Emu/Qiling add -- tests/test_windows_arm64ec_runtime.py tests/test_windows_arm64ec_integration.py
git -C C:/Projekty/Arm64Emu/Qiling commit -m 'test: verify ARM64EC runtime CLI and workflow selection'
git -C C:/Projekty/Arm64Emu add -- .vscode/tasks.json
git -C C:/Projekty/Arm64Emu commit -m 'build: add ARM64EC runtime and cache workflows'
```

Stage a CLI source fix only if the focused test required it. Leave README and
support-matrix completion wording for Task 13, after measured final gates.

## Task 12: Freeze Inputs, Run Final Gates, and Integrate Source

**Depends on:** Tasks 1-11 and their review gates.

**Files:**
- Private generated evidence only: `build/windows-arm64ec-runtime-acceptance/<run-id>/`.
- Parent source integration: the Qiling gitlink, and the Unicorn gitlink only if a separately reviewed engine change was actually required.
- Production fixes return to their owning task and focused regression; this task is not an unbounded cleanup wave.

**Interfaces:**
- Consumes: the three exclusive record sets, six CLI identities/backend, native C++ 24-record matrix, `Invoke-Stage2Tests`, and current task definitions.
- Produces: `sources-before.json`, `sources-after.json`, `inputs-before.json`, `inputs-after.json`, per-backend named logs/records, and `summary.json` under the private evidence root.
- Produces: one reviewed source-integration commit, distinct from measured completion documentation.

- [ ] **Step 1: Prepare both host builds, then freeze actual source and inputs.**

Use the configured `Build/All/Release` and `Build/All/Debug` tasks, and ensure
the established ARM64 Linux fixture prerequisite is present. Complete any
deliberate runtime build/setup/verify before freezing. Do not invoke native
guest-build dependencies again after the input snapshot; the existing native
builder does not promise timestamp-stable reuse. Run native acceptance by the
exact selectors below, using already validated immutable fixtures.

Create a fresh evidence root and backend log directories:

```powershell
$ErrorActionPreference = 'Stop'
$workspace = 'C:/Projekty/Arm64Emu'
$resultsRoot = Join-Path $workspace ('build/windows-arm64ec-runtime-acceptance/' + [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffffffZ'))
New-Item -ItemType Directory -Path $resultsRoot -ErrorAction Stop | Out-Null
foreach ($backend in @('Release', 'Debug')) {
    New-Item -ItemType Directory -Path "$resultsRoot/$backend/logs" -ErrorAction Stop | Out-Null
}
$ctest = Join-Path $env:ProgramFiles 'Microsoft Visual Studio/2022/Community/Common7/IDE/CommonExtensions/Microsoft/CMake/CMake/bin/ctest.exe'
if (-not (Test-Path -LiteralPath $ctest -PathType Leaf)) { throw 'Configured CTest executable is absent' }
```

Record `git rev-parse HEAD` and `git status --short` separately for parent,
Qiling, and Unicorn. Enumerate source hashes separately in all three repos;
parent `git ls-files` does not recurse into submodules. Use parent `.vscode`
scripts/tasks, Qiling `qiling`, `tests`, `examples/scripts`, original Windows
sources/profiles, and Unicorn engine/binding/test sources. Include relevant
untracked source files with `git ls-files --cached --others --exclude-standard`
before hashing; missing required source is a failure. Record actual Release
and Debug native DLL hashes as well as the imported paths observed in tests.

Fingerprint every canonical guest-build artifact under the native C, native
MD, native C++, foundation, and new runtime output roots. Also fingerprint
fixture manifests, original DLL/EXE/SYS inputs, and the six required hives
`SYSTEM`, `SECURITY`, `SOFTWARE`, `HARDWARE`, `SAM`, `NTUSER.DAT` in the native,
x64, foundation, and runtime Windows fixtures. Do not hash only four parent
scripts and call it a complete source manifest. Compare the union of paths
before/after to detect additions/removals; record cache fingerprints separately.
Use fresh SHA-256 reads, not memoized mtime-only digest helpers.

If an original-input or source mismatch appears during execution, preserve
both states and stop; do not revert user changes. Keep logs and serialized
reports private. Write JSON through structured serialization, not hand-built
JSON strings. Private runner scripts themselves are created with the editor
patch tool, never force-added to Git.

- [ ] **Step 2: Execute these gates sequentially for each backend.**

The selectors below are the established native compatibility selection plus
the Stage 2 test module. They deliberately retain native exception tests
without treating them as hybrid exception coverage.

```powershell
$nativeStatic = @(
    'test_pe.QLWinSingleTestHelperTests', 'test_windows_arm64',
    'test_pe.PETest.test_pe_win_arm64_hello_static',
    'test_pe.PETest.test_pe_win_arm64_hello_static_cached'
)
$nativeCpp = @('test_windows_arm64_cpp', 'test_windows_arm64_cpp_exceptions')
$x64Selection = @(
    'test_pe.PETest.test_pe_win_x8664_hello',
    'test_pe.PETest.test_pe_win_x8664_file_upx',
    'test_pe.PETest.test_pe_win_x8664_clipboard',
    'test_pe.PETest.test_pe_win_x8664_tls',
    'test_pe.PETest.test_pe_win_x8664_fls',
    'test_pe.PETest.test_pe_win_x8664_return_from_main_stackpointer',
    'test_pe.PETest.test_pe_win_x8664_return_from_main_exit_trap',
    'test_pe.PETest.test_pe_win_x8664_customapi',
    'test_pe.PETest.test_pe_win_x8664_cmdln',
    'test_pe.PETest.test_pe_win_x8664_libcache',
    'test_windows_cpp_x8664.CppTests_x8664',
    'test_pe_sys.PETest.test_pe_win_x8664_driver',
    'test_peshellcode.PEShellcodeTest.test_windowssc_x64',
    'test_peshellcode.PEShellcodeTest.test_read_ptr64',
    'test_struct.StructTestWindows'
)
foreach ($backend in @('Release', 'Debug')) {
    $logs = "$resultsRoot/$backend/logs"
    Invoke-Stage2Tests $backend @('test_windows_arm64ec', 'test_windows_arm64ec_integration', 'test_windows_arm64ec_runtime') -EvidenceRoot $resultsRoot -LogPath "$logs/hybrid.log"
    Invoke-Stage2Tests $backend $nativeStatic -LogPath "$logs/arm64-static.log"
    Invoke-Stage2Tests $backend @('test_windows_arm64_dynamic_crt') -LogPath "$logs/arm64-dynamic.log"
    Invoke-Stage2Tests $backend $nativeCpp -EvidenceRoot $resultsRoot -LogPath "$logs/arm64-cpp.log"
    Invoke-Stage2Tests $backend $x64Selection -LogPath "$logs/x64.log"
    Invoke-Stage2Tests $backend @('memmap.MemMap', 'hook_raises_exception') -Suite Unicorn -LogPath "$logs/binding.log"
    Invoke-Stage2Tests $backend @('test_cpu_models', 'test_elf.ELFTest.test_elf_linux_arm64', 'test_elf.ELFTest.test_elf_linux_arm64_static') -LogPath "$logs/linux.log"
    & $ctest --test-dir "$workspace/build" -C $backend --output-on-failure --parallel 4 --timeout 120 2>&1 | Tee-Object -FilePath "$logs/native.log"
    if ($LASTEXITCODE -ne 0) { throw "$backend native CTest gate failed" }
}
```

Record start/end times and exit status for every named gate, and check that
no heavy Windows selections overlapped. One-shot terminal commands use sync
mode without a tool timeout; guests/children have the explicit bounds already
defined. Do not sleep or poll a background terminal. If the tool moves a
command to the background, wait for its completion notification before
continuing dependent work or changing tested source.

Require actual unittest `OK` plus exit zero, not discovery output. When parsing
Windows logs, allow CRLF, for example `(?m)^OK( \(skipped=\d+\))?\r?$`.
The only accepted skips are exactly
`test_struct.StructTestWindows.test_wchar` and
`test_struct.StructTestWindows.test_wchar_array`, both with reason
`broken wchar implementation`. Preserve any existing x64 initializer-bailout
qualification; it is not permission for a hybrid runtime initializer to fail.
No hardcoded repository-wide test count replaces selected-ID/outcome checks.

If a gate fails, stop at that gate, repair the deciding owner using its focused
test, and rerun affected gates against the new source. Distinguish a real test
failure from a summary-parser failure. A parser-only repair may reuse passing
raw logs after verifying their exit status and source/input hashes; do not
rerun expensive passing gates merely to repair report formatting.

- [ ] **Step 3: Validate exact record identities and their native/runtime evidence.**

In the private report checker, import test modules as modules and use their
actual assertion predicates after converting JSON stdout back to bytes.
Use the literal sets in this plan's Acceptance Identities section; the checker
must not derive its expected set from the emitted records themselves.

```python
def load_record_set(directory, expected, fields):
    paths = sorted(directory.rglob('*.json'))
    records = [json.loads(path.read_text(encoding='utf-8')) for path in paths]
    actual = [tuple(record[field] for field in fields) for record in records]
    assert len(actual) == len(expected), (directory, actual, expected)
    assert len(set(actual)) == len(actual), (directory, 'duplicate record identity')
    assert set(actual) == set(expected), (directory, set(actual) ^ set(expected))
    return records

native_cpp_keys = {
    (f'{linkage}/{workload}', mode)
    for linkage in ('MT', 'MD')
    for workload in ('hello', 'types', 'exceptions-od', 'exceptions-o2')
    for mode in ('uncached', 'cold', 'warm')
}
for backend in ('Release', 'Debug'):
    directory = results_root / backend
    runtime = load_record_set(directory / 'runtime', RUNTIME_RECORD_KEYS, ('id', 'mode'))
    mixed = load_record_set(directory / 'mixed-cache', MIXED_CACHE_RECORD_KEYS, ('id', 'mode'))
    foundation = load_record_set(directory / 'foundation', FOUNDATION_RECORD_KEYS, ('identity', 'variant'))
    native_cpp = load_record_set(directory / 'native-cpp', native_cpp_keys, ('id', 'mode'))
    cli = load_record_set(directory / 'cli', {(identity,) for identity in RUNTIME_IDS}, ('id',))
    assert len(runtime) == 18 and len(mixed) == 9 and len(foundation) == 9
    assert len(native_cpp) == 24 and len(cli) == 6
    for record in runtime:
        normalized = dict(record, output=record['output'].encode('utf-8'))
        runtime_tests.assert_runtime_result(normalized, record['id'], record['mode'])
    for record in mixed:
        if record['mode'] == 'uncached':
            foundation_tests.assert_hybrid_result(record, record['id'], 'baseline')
        else:
            runtime_tests.assert_hybrid_cached_result(record, record['id'], record['mode'])
    for record in foundation:
        foundation_tests.assert_hybrid_result(record, record['identity'], record['variant'])
    for record in runtime + mixed + foundation + cli:
        assert Path(record['backend_path']).resolve().parent == (workspace / 'build' / backend).resolve()
        assert Path(record['qiling_path']).resolve() == workspace / 'Qiling/qiling/__init__.py'
        assert Path(record['unicorn_path']).resolve() == workspace / 'Unicorn/bindings/python/unicorn/__init__.py'
```

Bind every record to this run's source/input hashes, actual A72 query and limits.
Verify runtime required-initializer counts/results, cache path/hit/no-rewrite
proof, normal startup/body/lifetime evidence, original foundation handoff and
full-vector evidence, and the actual task-runner result from Task 11. Retain
the three Stage 2/foundation record sets separately in `summary.json`; do not
advertise their sum as one runtime workload matrix. The native C++ 24 records
are a fourth compatibility set, not hybrid exception evidence.

After all execution, write `sources-after.json` and `inputs-after.json` and
compare them with their pre-run counterparts, allowing only the separately
recorded source-integration commit metadata after source freeze. Require
unchanged tested file bytes and canonical inputs. Verify the snapshot includes
both submodule source trees, not merely their parent gitlinks. Archive relevant
private runner/review evidence and verify its hashes before any optional
cleanup; never delete another stage's scratch or user-modified files.

- [ ] **Step 4: Review the whole change and integrate only tested source.**

Use the selected execution workflow's review gates for the whole Stage 2
change. The writing-plans workflow itself does not dispatch a reviewer.
Address substantive findings with one owned regression/fix cycle at a time;
reverify affected source before integration. Recheck staged paths, actual
Qiling/Unicorn heads, and correspondence between tested hashes and committed
source. Do not claim a reviewed delta merely from an agent report.

With the user-approved commit arrangement, update only the relevant parent
gitlink after submodule changes are committed:

```powershell
git -C C:/Projekty/Arm64Emu add -- Qiling
git -C C:/Projekty/Arm64Emu diff --cached --name-only
```

If Unicorn truly changed, separately review and stage its gitlink; otherwise
leave it unchanged. Reject unexpected staged paths. Then:

```powershell
git -C C:/Projekty/Arm64Emu commit -m 'feat: integrate verified ARM64EC runtime and cache stage'
```

No push, merge, new branch, or worktree is implied. Measured completion wording
is still a separate Task 13 commit.

## Task 13: Publish the Measured Stage 2 Boundary

Historical note: nested checklists above preserve the original execution
procedure. The accepted evidence and measured status below are the completion
authority; their original unchecked boxes do not mean the work was not run.

### Measured Execution Status

- [x] Tasks 1-12: implemented, verified, reviewed and integrated at parent
    `870b5117c6caeb1359022e6595d373ac1702b917`, Qiling
    `f3ceecec9fe441796fd1cbe3d0290108abd656a3`, unchanged Unicorn `8e9c1125`.
- [x] Task 13 Step 1: final evidence and source revisions rechecked.
- [x] Task 13 Step 2: bounded public runtime/cache scope documented.
- [x] Task 13 Step 3: local links, command syntax, task identities and runtime
    pins validated; independent documentation-only review completed. These four
    documentation files form the separate measured-scope documentation commit.

**Depends on:** verified Task 12 evidence and reviewed source integration.

**Files:**
- Modify: `README.md`.
- Modify: `docs/windows-x64-arm64-support-matrix.md`.
- Update measured status only: `docs/superpowers/specs/2026-09-16-windows-arm64ec-runtime-cache-design.md` and this plan.

**Interfaces:**
- Consumes: actual final source revisions, private `summary.json`, exact identity sets, accepted limitations, and the source-integration commit.
- Produces: measured completion documentation that explicitly keeps Stage 3 pending.

- [x] **Step 1: Check the evidence before changing public status.**

Reopen the authoritative final summary and attributable logs. Verify both
linkages, both backends, runtime 18/mixed-cache 9/foundation 9 records per
backend, native compatibility, six real CLI identities/backend, original-input
integrity, and the final task-runner qualification. Missing evidence blocks
completion wording. Record actual test counts/skips, not planning estimates.

Measured on 2026-09-20: each backend passed 712 hybrid, 115 static, 50 dynamic,
77 native C++, 28 x64 (only the two existing wchar skips), 7 bindings, 9 Linux
and 12 CTest checks. The final review fixes then passed 96 affected cache tests
per backend, including fresh runtime cold/warm and mixed-cache matrices. This
does not claim a full 714-method rerun on the final source revision. Separate
18 runtime, 9 mixed-cache, 9 foundation, 6 CLI and 24 native C++ records per
backend were checked, retaining the original source snapshots and qualified
post-review revalidation. Source integration is separate from this docs commit.

- [x] **Step 2: Document usable commands and the bounded support claim.**

Add the seven exact runtime task labels and six-ID picker to README workflow
documentation, alongside the unchanged foundation/native commands. Show the
dedicated profile and optional `--libcache`; ordinary native mode must not
appear to execute hybrid images. Explain the new cache namespace and the
fact that warm loads recreate process state and rerun initialization.

Use this claim only after all gates pass:

```text
ARM64EC runtime/type and cache stage verified within the six-workload scope.
The verified matrix includes /MT and /MD C/C++ normal startup and type/lifetime
workloads, Release and Debug A72 backends, and uncached/cold/warm execution.
Mixed-stack standard C++ exceptions and the final combined parity matrix
remain Stage 3 work; this is not full ARM64/ARM64EC parity.
```

Update the support matrix with separate native and explicit hybrid rows.
State the actual validated toolchain/runtime identities and the limits of
that fixture set; do not imply arbitrary runtime-version/application support.
Report exactly which final task was exercised through VS Code and any output-
tool limitation. Do not claim all task variants ran from structural checks.
Update spec/plan status with the measured revisions and completed task boxes;
do not retroactively describe planning-only checks as runtime tests.

- [x] **Step 3: Validate documentation and commit it separately.**

Check local links, task/profile paths, code-block syntax, exact matrix counts,
ASCII/whitespace, and consistency with the retained evidence. Verify no private
binaries, hives, caches, runner scripts, or reports are staged. Do not rerun
runtime acceptance solely for documentation wording when tested source and
inputs remain unchanged.

```powershell
git -C C:/Projekty/Arm64Emu add -- README.md docs/windows-x64-arm64-support-matrix.md docs/superpowers/specs/2026-09-16-windows-arm64ec-runtime-cache-design.md docs/superpowers/plans/2026-09-16-windows-arm64ec-runtime-cache.md
git -C C:/Projekty/Arm64Emu diff --cached --check
git -C C:/Projekty/Arm64Emu diff --cached --name-only
```

After the measured documentation review and explicit staged-path check:

```powershell
git -C C:/Projekty/Arm64Emu commit -m 'docs: record verified ARM64EC runtime and cache scope'
```

End with actual repository status and the remaining separate Stage 3 design/
approval requirement. Do not begin that implementation without its own gates.

## Specification Coverage

| Specification Requirement | Implementing Tasks |
| --- | --- |
| Runtime-first order and both-linkage feasibility | 2-6, hard checkpoint before 7 |
| Six original C/C++ workload identities and normal CRT entry | 2, 5, 6 |
| Real toolchain/archive/DLL provenance and no new unapproved acquisition | 2, 3, 5 |
| Dedicated early hybrid profile, unchanged native policy | 4 |
| Selected-view/ISA runtime admission and override precedence | 4, 5 |
| Required initialization, native body/argument-read evidence, normal exit | 5, 6, 9, 10 |
| Existing nonrecursive coordinator, shared Windows process and bounded execution | 4-6, 8-10 |
| Versioned source/view/policy cache identity, native-cache isolation | 7, 8 |
| Bounded non-executing deserialization and atomic writes | 7 |
| Canonical template, one relocation, fresh process binding/state and rollback | 8, 9 |
| Cold miss/save and warm hit/no-rewrite/hash/time proof | 9, 10 |
| Forced-base and command-line/heap-pointer negatives | 8, 9 |
| Immutable foundation builds and separate runtime fixtures | 1-3, 5, 9, 10, 12 |
| Exact separate 18 runtime / 9 mixed-cache / 9 original foundation sets | 6, 9, 10, 12 |
| Additive workflows, real CLI, actual final VS Code task outcome | 11 |
| Native C/C++/exception/cache, x64, binding, CPU/Linux and CTest compatibility | 12 |
| Only existing two wchar skips and accurate evidence provenance | 12 |
| Source integration separate from measured completion documentation | 12, 13 |
| Stage 3 exception and full-parity obligations remain open | Global Constraints, 5, 6, 13 |

## Plan Review and Execution Handoff

Inline planning self-review completed on 2026-09-16: each specification section
maps to the coverage table, interface/selector names were cross-checked, and
placeholder, local-link, matrix and executable-snippet syntax checks were run.
It clarified synthetic versus compiler-produced fixtures, entry ISA versus
program target, result-writer identity fields, and duplicate workflow IDs.
These are documentation checks, not implementation or runtime acceptance.
The concrete local risks identified while planning are reflected above:
whole-script fingerprint invalidation, the
native-ARM64-only CRT policy, guest-export admission bypass, both cache guards,
cached x64 range completion, process-mutated legacy cache bytes, and whole-
module test discovery accidentally broadening foundation workflows.

The user selected subagent-driven development with a fresh worker and review
gates per task, explicitly approved in-place `master` implementation/commits,
and approved the source-first final review order recorded above. No new branch,
worktree, or push is authorized. All implementation checkboxes remain unchecked
until their actual work and verification have happened; consult this plan's
SDD ledger before resuming or dispatching any task.
