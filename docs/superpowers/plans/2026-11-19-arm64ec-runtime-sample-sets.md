# ARM64EC Runtime Sample-Set Contracts Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let the ARM64EC runtime fixture tooling and the PE loader accept more
than one registered runtime sample set, without changing anything for the
existing `arm64ec-runtime` set.

**Architecture:** The build contract gets a registry of runtime sample-set
contracts, keyed by the `sampleSet` that a build index declares. Each contract
names its exact identities, the module each identity publishes, and the
validator for one identity. The collector writes and verifies the runtime
policy for the index's own sample set. The loader accepts any sample set that it
declares. Only `arm64ec-runtime` is registered, so behavior stays the same.
Plan 2, the TSVC harness plan, registers `tsvc-arm64ec` on top of this.

**Tech Stack:** Python 3.13, native pytest run through
[run-qiling-tests.ps1](../../../.vscode/run-qiling-tests.ps1), the Qiling PE
loader, [arm64ec_build_contract.py](../../../Qiling/examples/scripts/arm64ec_build_contract.py)
and [dllscollector.py](../../../Qiling/examples/scripts/dllscollector.py).

**Spec:** [Windows ARM64 TSVC end-to-end design](../specs/2026-11-19-windows-arm64-tsvc-e2e-design.md).
The fixture table in its section 3 builds `arm64ec_windows_tsvc` "through the
existing ARM64EC runtime collector path". That path accepts only
`arm64ec-runtime` today, in three places:

- `load_hybrid_runtime_builds` requires that exact `sampleSet` and the six
  `RUNTIME_IDS`.
- The collector writes and verifies one fixed `RUNTIME_MANIFEST_POLICY`.
- `QlLoaderPE._load_hybrid_runtime_manifest` requires
  `sample_set == 'arm64ec-runtime'`.

The user chose to split Phase 1 into two plans and do this generalization
first.

## Global Constraints

- The CPU model stays `ARM64_A72`. Both backends are required.
- No skips, xfails or oracle waivers.
- No executables in git.
- Canonical fixtures are preserved. Tests use private copies.
- Submodule commits are local. Parent gitlinks are updated after the submodule
  commits.
- The `arm64ec-runtime` behavior does not change: same identities, module name,
  validator, collected manifest content and error messages. The one exception
  is the rejection of an unregistered `sampleSet`, whose message now lists the
  registered names.
- Do not create Git worktrees. Work in the current checkout.
- Run tests only through `.vscode/run-qiling-tests.ps1` with `-Live -AllowUnisolated`,
  from a non-packaged PowerShell 7 session whose working directory is
  `C:\Projekty\Arm64Emu`. Pass exact node lists with the call operator (`& .\.vscode\run-qiling-tests.ps1 ... -Node $nodes`), not
  `pwsh -File`, which does not bind arrays.
- Every new `fast` node gets an entry in
  `Qiling/tests/manifests/local-smoke.json`, because Smoke lists every fast node.
  Do not hand-edit `Qiling/tests/manifests/measurements.json`.

---

## Prerequisites

- The host backends are built (`Build/Host/Release` and `Build/Host/Debug`).
- The existing runtime fixture is installed: index
  `build/guests/arm64ec_windows_runtime/samples.json` and rootfs
  `Qiling/examples/rootfs/arm64ec_windows_runtime`.
- `git status --short` is clean in the parent and in `Qiling` at the start.
- Line numbers in this plan refer to Qiling `c1d64b65`. Earlier tasks shift
  later lines in the test file, so find each insertion point by its quoted
  anchor text.

## Reading Test Results

The controller prints `Combined <Backend>/<tier> outcome: passed` or `failed`,
then the evidence directory. It exits 0 or 1. The pytest output is in
`windows.stdout.log` in that directory. A RED step expects `failed`, with the
named failure in that log. A GREEN step expects `passed`.

## File Structure

| File | Responsibility | Change |
| --- | --- | --- |
| `Qiling/examples/scripts/arm64ec_build_contract.py` | Runtime build index validation | Add `RuntimeSampleSetContract`, `RUNTIME_SAMPLE_SETS`, `runtime_index_sample_set` and `load_hybrid_runtime_index`; route `load_hybrid_runtime_builds` and `runtime_setup_records` through them. |
| `Qiling/examples/scripts/dllscollector.py` | Fixture collection and verification | Add `runtime_manifest_policy(sample_set)`. `build_manifest` takes `runtime_sample_set`; collection and verification use the index's sample set. |
| `Qiling/qiling/loader/pe.py` | Runtime manifest admission | Add `HYBRID_RUNTIME_SAMPLE_SETS` and check membership in it. |
| `Qiling/tests/test_windows_arm64ec_runtime.py` | Tests | Add the class `TestHybridRuntimeSampleSets`, one collector test and one policy test. |
| `Qiling/tests/manifests/local-smoke.json` | Exact Smoke contract | Add 12 fast entries. |

Out of scope: `.vscode/setup-windows-arm64-md.ps1` keeps its
`Arm64ECRuntime` checks. Plan 2 adds its own `TsvcArm64EC` branch.

---

### Task 1: Runtime sample-set registry in the build contract

**Files:**
- Modify: `Qiling/examples/scripts/arm64ec_build_contract.py:3-12` (imports)
- Modify: `Qiling/examples/scripts/arm64ec_build_contract.py:1339-1388`
  (`load_hybrid_runtime_builds` and `runtime_setup_records`)
- Test: `Qiling/tests/test_windows_arm64ec_runtime.py`, a new class inserted
  before `class TestHybridRuntimeBuildRecord` and its decorators (line 1873)
- Modify: `Qiling/tests/manifests/local-smoke.json`

**Interfaces:**
- Consumes: the existing `_validate_runtime_identity(identity: str, root: Path, sample: Mapping[str, object], *, verify_build_inputs: bool) -> Mapping[str, object]`,
  `RUNTIME_IDS: frozenset[str]` and `RUNTIME_MODULE_NAME = 'sample.exe'`.
- Produces:
  - `RuntimeSampleSetContract(name: str, identities: FrozenSet[str], module_name: str, validate_identity: Callable[..., Mapping[str, object]])`,
    a frozen dataclass. `validate_identity` takes the same arguments as
    `_validate_runtime_identity`.
  - `RUNTIME_SAMPLE_SETS: Dict[str, RuntimeSampleSetContract]`, holding only
    `'arm64ec-runtime'`.
  - `runtime_index_sample_set(index_path: Path) -> str`. It reads only the
    header and raises `ValueError` naming `sampleSet` when the set is not
    registered.
  - `load_hybrid_runtime_index(index_path: Path, *, verify_build_inputs: bool = True) -> Tuple[str, Dict[str, Mapping[str, object]]]`.
  - These keep their signatures: `load_hybrid_runtime_builds(index_path, *, verify_build_inputs=True) -> Dict[str, Mapping[str, object]]`
    and `runtime_setup_records(index_path, *, verify_build_inputs=True) -> Dict[str, object]`.
    `runtime_setup_records` now uses the module name of the registered set.

- [x] **Step 1: Write the failing tests**

In `Qiling/tests/test_windows_arm64ec_runtime.py`, find the end of the
`reference_build` fixture and the start of the next class:

```python
            assert foundation_support.output_snapshot(reference.runtime_root) == frozen, 'this case mutated the shared runtime build instead of its own copy'


@pytest.mark.host_windows
@pytest.mark.host_tool
@pytest.mark.domain_arm64ec_runtime
class TestHybridRuntimeBuildRecord:
```

Insert this class between them, so that two blank lines separate it from both
neighbors:

```python
@pytest.mark.fast
@pytest.mark.host_windows
@pytest.mark.domain_arm64ec_runtime
class TestHybridRuntimeSampleSets:
    """A runtime index names its sample set, and each registered set owns its exact
    identities, the module each identity publishes and the validator for one identity."""

    SYNTHETIC = 'synthetic-runtime-set'
    SYNTHETIC_IDS = frozenset({'MD/one', 'MT/one'})

    @staticmethod
    def write_index(root: Path, sample_set, identities, **header) -> Path:
        document = {'schema': 1, 'architecture': 'arm64ec', 'sampleSet': sample_set,
                    'cpuModel': 'ARM64_A72',
                    'samples': [{'id': identity, 'manifest': f'{identity}/build.json'}
                                for identity in sorted(identities)]}
        document.update(header)
        path = root / 'samples.json'
        path.write_text(json.dumps(document), encoding='utf-8')
        return path

    def register_synthetic(self, validated: List[Tuple[str, Path, str, bool]]):
        contract = foundation_support.contract

        def validate(identity, root, sample, *, verify_build_inputs):
            validated.append((identity, root, sample['manifest'], verify_build_inputs))
            return {'id': identity}

        return mock.patch.dict(contract.RUNTIME_SAMPLE_SETS, {
            self.SYNTHETIC: contract.RuntimeSampleSetContract(
                self.SYNTHETIC, self.SYNTHETIC_IDS, 'synthetic.exe', validate)})

    def test_the_registry_holds_exactly_the_original_runtime_set(self):
        contract = foundation_support.contract
        assert sorted(contract.RUNTIME_SAMPLE_SETS) == ['arm64ec-runtime']
        runtime = contract.RUNTIME_SAMPLE_SETS['arm64ec-runtime']
        assert runtime.name == 'arm64ec-runtime'
        assert runtime.identities == RUNTIME_IDS
        assert runtime.module_name == 'sample.exe'

    @pytest.mark.parametrize('declared', ('arm64ec-foundation', None, 7),
                             ids=('unregistered', 'null', 'ill-typed'))
    def test_an_index_naming_no_registered_sample_set_is_rejected_before_any_record_is_read(
            self, tmp_path, declared):
        contract = foundation_support.contract
        validated = []
        index = self.write_index(tmp_path, declared, self.SYNTHETIC_IDS)
        with self.register_synthetic(validated):
            for load in (contract.runtime_index_sample_set, contract.load_hybrid_runtime_builds,
                         contract.runtime_setup_records):
                with pytest.raises(ValueError, match='sampleSet') as captured:
                    load(index)
                assert 'arm64ec-runtime' in str(captured.value)
                assert self.SYNTHETIC in str(captured.value)
        assert validated == []

    def test_a_registered_sample_set_dispatches_to_its_own_contract(self, tmp_path):
        contract = foundation_support.contract
        validated = []
        index = self.write_index(tmp_path, self.SYNTHETIC, self.SYNTHETIC_IDS)
        with self.register_synthetic(validated):
            assert contract.runtime_index_sample_set(index) == self.SYNTHETIC
            assert contract.load_hybrid_runtime_index(index, verify_build_inputs=False) == (
                self.SYNTHETIC, {'MD/one': {'id': 'MD/one'}, 'MT/one': {'id': 'MT/one'}})
            assert contract.runtime_setup_records(index) == {
                'Samples': [{'Id': identity, 'Path': str(tmp_path / identity / 'synthetic.exe')}
                            for identity in ('MD/one', 'MT/one')],
                'Peers': [],
            }
        assert validated == [
            ('MD/one', tmp_path, 'MD/one/build.json', False),
            ('MT/one', tmp_path, 'MT/one/build.json', False),
            ('MD/one', tmp_path, 'MD/one/build.json', True),
            ('MT/one', tmp_path, 'MT/one/build.json', True),
        ]

    @pytest.mark.parametrize('identities', (
        frozenset({'MT/one'}), frozenset({'MD/one', 'MT/one', 'MD/two'}), RUNTIME_IDS),
        ids=('missing', 'extra', 'another-sets-identities'))
    def test_a_registered_sample_set_requires_exactly_its_own_identities(self, tmp_path, identities):
        validated = []
        index = self.write_index(tmp_path, self.SYNTHETIC, identities)
        with self.register_synthetic(validated), pytest.raises(ValueError, match='identities'):
            foundation_support.contract.load_hybrid_runtime_builds(index)
        assert validated == []

    @pytest.mark.parametrize('header', ({'architecture': 'arm64'}, {'cpuModel': 'ARM64_MAX'}),
                             ids=('architecture', 'cpu-model'))
    def test_a_registered_sample_set_keeps_the_runtime_index_header(self, tmp_path, header):
        validated = []
        index = self.write_index(tmp_path, self.SYNTHETIC, self.SYNTHETIC_IDS, **header)
        with self.register_synthetic(validated), pytest.raises(ValueError, match=next(iter(header))):
            foundation_support.contract.load_hybrid_runtime_builds(index)
        assert validated == []
```

The module already imports `json`, `mock`, `Path`, `pytest`, `List`, `Tuple`,
`RUNTIME_IDS` and `foundation_support`. Do not add imports.

- [x] **Step 2: Run the new tests to verify they fail**

Run:

```powershell
$class = 'tests/test_windows_arm64ec_runtime.py::TestHybridRuntimeSampleSets'
$registryNodes = @(
    "${class}::test_the_registry_holds_exactly_the_original_runtime_set",
    "${class}::test_an_index_naming_no_registered_sample_set_is_rejected_before_any_record_is_read[unregistered]",
    "${class}::test_an_index_naming_no_registered_sample_set_is_rejected_before_any_record_is_read[null]",
    "${class}::test_an_index_naming_no_registered_sample_set_is_rejected_before_any_record_is_read[ill-typed]",
    "${class}::test_a_registered_sample_set_dispatches_to_its_own_contract",
    "${class}::test_a_registered_sample_set_requires_exactly_its_own_identities[missing]",
    "${class}::test_a_registered_sample_set_requires_exactly_its_own_identities[extra]",
    "${class}::test_a_registered_sample_set_requires_exactly_its_own_identities[another-sets-identities]",
    "${class}::test_a_registered_sample_set_keeps_the_runtime_index_header[architecture]",
    "${class}::test_a_registered_sample_set_keeps_the_runtime_index_header[cpu-model]"
)
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Live -AllowUnisolated -FastWorkers logical -Node $registryNodes
```

Expected: `Combined Release/deep outcome: failed`. In `windows.stdout.log`, all
10 nodes fail with an `AttributeError` naming `RUNTIME_SAMPLE_SETS`.

- [x] **Step 3: Write the minimal implementation**

In `Qiling/examples/scripts/arm64ec_build_contract.py`, replace the imports

```python
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import sys
from typing import Dict, Mapping, Optional, Sequence, Tuple
```

with

```python
import argparse
from dataclasses import dataclass
import hashlib
import json
import os
from pathlib import Path
import re
import sys
from typing import Callable, Dict, FrozenSet, Mapping, Optional, Sequence, Tuple
```

Then replace the whole of `load_hybrid_runtime_builds` and
`runtime_setup_records`, from `def load_hybrid_runtime_builds(` up to the blank
lines before `def main(`, with:

```python
@dataclass(frozen=True)
class RuntimeSampleSetContract:
    """One ARM64EC normal-CRT sample set the runtime fixture tooling accepts.

    ``identities`` is the exact identity set its index must list, ``module_name`` the
    module each identity directory publishes, and ``validate_identity`` settles one
    identity's build record with the keywords of ``_validate_runtime_identity``.
    """

    name: str
    identities: FrozenSet[str]
    module_name: str
    validate_identity: Callable[..., Mapping[str, object]]


# Every runtime sample set, by the sampleSet its build index declares.
RUNTIME_SAMPLE_SETS: Dict[str, RuntimeSampleSetContract] = {
    'arm64ec-runtime': RuntimeSampleSetContract(
        'arm64ec-runtime', RUNTIME_IDS, RUNTIME_MODULE_NAME, _validate_runtime_identity),
}


def _registered_runtime_sample_set(index: Mapping[str, object]) -> RuntimeSampleSetContract:
    name = index.get('sampleSet')
    if not isinstance(name, str) or name not in RUNTIME_SAMPLE_SETS:
        raise ValueError(f'sample index sampleSet is {name!r}, '
                         f'expected one of {sorted(RUNTIME_SAMPLE_SETS)}')
    return RUNTIME_SAMPLE_SETS[name]


def runtime_index_sample_set(index_path: Path) -> str:
    """The registered sample set a runtime index declares, read from its header alone."""

    index = json.loads(Path(index_path).read_text(encoding='utf-8-sig'))
    if not isinstance(index, dict):
        raise ValueError(f'sample index is not an object: {index_path}')
    return _registered_runtime_sample_set(index).name


def load_hybrid_runtime_index(
    index_path: Path,
    *,
    verify_build_inputs: bool = True,
) -> Tuple[str, Dict[str, Mapping[str, object]]]:
    index_path = Path(index_path)
    root = index_path.parent
    index = json.loads(index_path.read_text(encoding='utf-8-sig'))
    if index.get('schema') != 1:
        raise ValueError(f'unsupported sample index schema: {index.get("schema")}')
    if index.get('architecture') != 'arm64ec':
        raise ValueError(f"sample index architecture is {index.get('architecture')!r}, expected 'arm64ec'")
    contract = _registered_runtime_sample_set(index)
    if index.get('cpuModel') != 'ARM64_A72':
        raise ValueError(f"sample index cpuModel is {index.get('cpuModel')!r}, expected 'ARM64_A72'")

    # The sample set's identities are settled before any manifest or artifact is opened.
    samples = index.get('samples') or []
    if not all(isinstance(item, dict) and isinstance(item.get('id'), str) for item in samples):
        raise ValueError(f'sample index entries are malformed: {samples}')
    identifiers = [item['id'] for item in samples]
    if len(identifiers) != len(set(identifiers)):
        raise ValueError(f'sample index repeats identities: {identifiers}')
    if set(identifiers) != set(contract.identities):
        raise ValueError(f'sample index identities are {sorted(identifiers)}, '
                         f'expected {sorted(contract.identities)}')

    builds = {}
    for sample in samples:
        identity = sample['id']
        try:
            builds[identity] = contract.validate_identity(
                identity, root, sample, verify_build_inputs=verify_build_inputs)
        except ValueError:
            raise
        except (AttributeError, IndexError, KeyError, TypeError) as error:
            raise ValueError(f'{identity}: malformed build record field {error}') from error
    return contract.name, builds


def load_hybrid_runtime_builds(
    index_path: Path,
    *,
    verify_build_inputs: bool = True,
) -> Dict[str, Mapping[str, object]]:
    return load_hybrid_runtime_index(index_path, verify_build_inputs=verify_build_inputs)[1]


def runtime_setup_records(
    index_path: Path,
    *,
    verify_build_inputs: bool = True,
) -> Dict[str, object]:
    sample_set, builds = load_hybrid_runtime_index(index_path, verify_build_inputs=verify_build_inputs)
    module_name = RUNTIME_SAMPLE_SETS[sample_set].module_name
    root = Path(index_path).parent
    samples = [{'Id': identity, 'Path': str(root / identity / module_name)}
               for identity in sorted(builds)]
    # Deliberately empty: a runtime workload never grants guest-built provenance to a
    # CRT or C++ runtime DLL, so trusted_guest_dlls keeps only the foundation peers.
    return {'Samples': samples, 'Peers': []}
```

The architecture, cpuModel, identity, repeat and malformed-entry messages are
the same as before. Only the `sampleSet` message changes.

- [x] **Step 4: Run the new tests to verify they pass**

Run the Step 2 command again (same `$registryNodes`).

Expected: `Combined Release/deep outcome: passed`, with 10 passed.

- [x] **Step 5: Check the existing contract consumers**

These nodes validate a real private six-identity build through the changed
functions, including the CLI path and the identity-set rejections:

```powershell
$record = 'tests/test_windows_arm64ec_runtime.py::TestHybridRuntimeBuildRecord'
$recordNodes = @(
    "${record}::test_runtime_validator_cli_publishes_the_six_sorted_identities_without_peers",
    "${record}::test_a_copied_build_validates_before_any_mutation",
    "${record}::test_rejects_an_extra_runtime_identity",
    "${record}::test_rejects_a_missing_runtime_identity",
    "${record}::test_foundation_mode_still_recognizes_only_the_original_foundation_identities"
)
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Live -AllowUnisolated -FastWorkers logical -Node $recordNodes
```

Expected: `Combined Release/deep outcome: passed`, with 5 passed.

- [x] **Step 6: Add the new nodes to the Smoke manifest**

Run:

```powershell
@'
import json, pathlib
path = pathlib.Path('Qiling/tests/manifests/local-smoke.json')
smoke = json.loads(path.read_text(encoding='utf-8'))
prefix = 'tests/test_windows_arm64ec_runtime.py::TestHybridRuntimeSampleSets::'
names = [
    'test_the_registry_holds_exactly_the_original_runtime_set',
    'test_an_index_naming_no_registered_sample_set_is_rejected_before_any_record_is_read[unregistered]',
    'test_an_index_naming_no_registered_sample_set_is_rejected_before_any_record_is_read[null]',
    'test_an_index_naming_no_registered_sample_set_is_rejected_before_any_record_is_read[ill-typed]',
    'test_a_registered_sample_set_dispatches_to_its_own_contract',
    'test_a_registered_sample_set_requires_exactly_its_own_identities[missing]',
    'test_a_registered_sample_set_requires_exactly_its_own_identities[extra]',
    'test_a_registered_sample_set_requires_exactly_its_own_identities[another-sets-identities]',
    'test_a_registered_sample_set_keeps_the_runtime_index_header[architecture]',
    'test_a_registered_sample_set_keeps_the_runtime_index_header[cpu-model]',
]
entries = [{
    'node_id': prefix + name,
    'host': 'windows',
    'cost': 'fast',
    'domain': 'domain_arm64ec_runtime',
    'family': None,
    'fixtures': [],
    'rationale': 'Exact fast-cost contract with test-local inputs; no guest fixture acquisition during collection.',
    'measured_seconds': {},
    'admission': 'included-by-fast-cost-contract',
} for name in names]
existing = {entry['node_id'] for entry in smoke['nodes']}
assert not existing & {entry['node_id'] for entry in entries}
# Collection order: this class follows TestHybridRuntimeSetup (host_tool, not in Smoke)
# and precedes TestHybridRuntimePolicy.
anchor = next(index for index, entry in enumerate(smoke['nodes'])
              if entry['node_id'].startswith('tests/test_windows_arm64ec_runtime.py::TestHybridRuntimePolicy::'))
smoke['nodes'][anchor:anchor] = entries
path.write_bytes((json.dumps(smoke, indent=4) + '\n').encode('utf-8'))
print('inserted', len(entries), 'at', anchor)
'@ | .\.venv\Scripts\python.exe -
```

Expected: `inserted 10 at <n>`. `git -C Qiling diff --stat -- tests/manifests/local-smoke.json`
shows only insertions.

- [x] **Step 7: Run the Smoke contract and the new nodes**

```powershell
$smokeContract = 'tests/test_pytest_markers.py::test_tracked_smoke_manifest_exactly_matches_native_fast_and_smoke_collection'
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Live -AllowUnisolated -FastWorkers logical -Node (@($smokeContract) + $registryNodes)
```

Expected: `Combined Release/deep outcome: passed`, with 11 passed.

- [x] **Step 8: Commit in the Qiling submodule**

```powershell
git -C Qiling add examples/scripts/arm64ec_build_contract.py tests/test_windows_arm64ec_runtime.py tests/manifests/local-smoke.json
git -C Qiling commit -m "feat: register ARM64EC runtime sample-set contracts"
```

---

### Task 2: Collector runtime policy per sample set

**Files:**
- Modify: `Qiling/examples/scripts/dllscollector.py:28` (contract import)
- Modify: `Qiling/examples/scripts/dllscollector.py:165-172` (`RUNTIME_MANIFEST_POLICY`)
- Modify: `Qiling/examples/scripts/dllscollector.py:810-866` (`build_manifest`)
- Modify: `Qiling/examples/scripts/dllscollector.py:940-943` (`verify_manifest`)
- Modify: `Qiling/examples/scripts/dllscollector.py:1174-1182` (`collect_windows_files` call to `build_manifest`)
- Test: `Qiling/tests/test_windows_arm64ec_runtime.py`, a new method of
  `TestHybridRuntimeCollector` inserted after
  `test_runtime_closure_is_per_identity_and_verifies_without_sources` (ends at
  line 791)
- Modify: `Qiling/tests/manifests/local-smoke.json`

**Interfaces:**
- Consumes: `runtime_index_sample_set(index_path: Path) -> str` from Task 1.
- Produces:
  - `runtime_manifest_policy(sample_set: str) -> Dict[str, object]` in
    `dllscollector`.
  - `RUNTIME_MANIFEST_POLICY == runtime_manifest_policy('arm64ec-runtime')`,
    kept for existing readers.
  - `build_manifest(architecture, rootfs, source_files, registry_entries, sample, guest_built_dlls=None, *, runtime_sample_set: Optional[str] = None)`.
    The keyword `runtime_manifest: bool` is removed; its only caller is
    `collect_windows_files`.
  - `collect_windows_files` writes, and `verify_manifest` checks,
    `runtime_manifest_policy(runtime_index_sample_set(runtime_index))`.

- [x] **Step 1: Write the failing test**

In `Qiling/tests/test_windows_arm64ec_runtime.py`, find the end of
`test_runtime_closure_is_per_identity_and_verifies_without_sources`:

```python
            shutil.rmtree(system32)
            shutil.rmtree(registry)
            collector.verify_manifest(rootfs, 'arm64ec', samples=samples, runtime_index=index)

    def stage_runtime_api_set_sources(self, root: Path, *, ucrt_exports=None, ucrt_metadata=None):
```

Insert this method between those two methods, with one blank line on each
side:

```python
    def test_runtime_manifest_records_and_verifies_the_sample_set_its_index_names(self, tmp_path):
        system32, registry, rootfs, samples, inspect, index = runtime_support.stage_runtime_sources(tmp_path)
        synthetic = 'synthetic-runtime-set'
        with mock.patch.object(collector, 'inspect_pe_binary', side_effect=inspect), \
             self.patch_runtime_build_validation(index, samples):
            with mock.patch.object(collector, 'runtime_index_sample_set', return_value=synthetic) as named:
                manifest = collector.collect_windows_files(
                    'arm64ec', system32, registry, rootfs, samples=samples, runtime_index=index)
                assert manifest['runtime'] == collector.runtime_manifest_policy(synthetic)
                assert manifest['runtime']['sample_set'] == synthetic
                collector.verify_manifest(rootfs, 'arm64ec', samples=samples, runtime_index=index)
                assert named.call_args_list == [mock.call(Path(index))] * 2
            # The staged index itself still names the original set, so the recorded
            # synthetic runtime section no longer matches what verification expects.
            with pytest.raises(ValueError, match='does not match the runtime contract'):
                collector.verify_manifest(rootfs, 'arm64ec', samples=samples, runtime_index=index)
        assert collector.RUNTIME_MANIFEST_POLICY == collector.runtime_manifest_policy('arm64ec-runtime')
```

- [x] **Step 2: Run the test to verify it fails**

```powershell
$collectorNode = 'tests/test_windows_arm64ec_runtime.py::TestHybridRuntimeCollector::test_runtime_manifest_records_and_verifies_the_sample_set_its_index_names'
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Live -AllowUnisolated -FastWorkers logical -Node @($collectorNode)
```

Expected: `Combined Release/deep outcome: failed`. The log shows
`AttributeError`: the `dllscollector` module does not have the attribute
`runtime_index_sample_set`.

- [x] **Step 3: Write the minimal implementation**

In `Qiling/examples/scripts/dllscollector.py`, replace

```python
from arm64ec_build_contract import load_hybrid_runtime_builds, trusted_guest_dlls_for_samples
```

with

```python
from arm64ec_build_contract import (load_hybrid_runtime_builds, runtime_index_sample_set,
                                    trusted_guest_dlls_for_samples)
```

Replace

```python
RUNTIME_MANIFEST_POLICY = {
    'schema': 1,
    'sample_set': 'arm64ec-runtime',
    'linkages': ['MT', 'MD'],
    'cpu': 'ARM64_A72',
    'view_schema': 1,
    'policy': 'arm64ec-runtime-v1',
}
```

with

```python
def runtime_manifest_policy(sample_set: str) -> Dict[str, object]:
    """The runtime section of an ARM64EC runtime fixture collected for ``sample_set``."""

    return {
        'schema': 1,
        'sample_set': sample_set,
        'linkages': ['MT', 'MD'],
        'cpu': 'ARM64_A72',
        'view_schema': 1,
        'policy': 'arm64ec-runtime-v1',
    }


RUNTIME_MANIFEST_POLICY = runtime_manifest_policy('arm64ec-runtime')
```

In `build_manifest`, replace the keyword parameter

```python
    *,
    runtime_manifest: bool = False,
) -> Dict[str, object]:
```

with

```python
    *,
    runtime_sample_set: Optional[str] = None,
) -> Dict[str, object]:
```

and replace

```python
    if architecture == 'arm64ec':
        if runtime_manifest:
            manifest['runtime'] = dict(RUNTIME_MANIFEST_POLICY)
```

with

```python
    if architecture == 'arm64ec':
        if runtime_sample_set is not None:
            manifest['runtime'] = runtime_manifest_policy(runtime_sample_set)
```

In `verify_manifest`, replace

```python
        if runtime_index is not None:
            if manifest.get('runtime') != RUNTIME_MANIFEST_POLICY:
                raise ValueError('ARM64EC runtime manifest does not match the runtime contract')
```

with

```python
        if runtime_index is not None:
            expected_runtime = runtime_manifest_policy(runtime_index_sample_set(Path(runtime_index)))
            if manifest.get('runtime') != expected_runtime:
                raise ValueError('ARM64EC runtime manifest does not match the runtime contract')
```

In `collect_windows_files`, replace

```python
        guest_built_dlls,
        runtime_manifest=runtime_samples is not None,
    )
```

with

```python
        guest_built_dlls,
        runtime_sample_set=(runtime_index_sample_set(Path(runtime_index))
                            if runtime_samples is not None else None),
    )
```

The collector writes the manifest with `sort_keys=True`, so the
`arm64ec-runtime` manifest is byte-for-byte the same as before.

- [x] **Step 4: Run the test to verify it passes**

Run the Step 2 command again.

Expected: `Combined Release/deep outcome: passed`, with 1 passed.

- [x] **Step 5: Check the existing collector paths**

These nodes cover the original runtime collection and verification, and the
verify-only collector against the real installed fixture and index:

```powershell
$collectorClass = 'tests/test_windows_arm64ec_runtime.py::TestHybridRuntimeCollector'
$policyClass = 'tests/test_windows_arm64ec_runtime.py::TestHybridRuntimePolicy'
$collectorChecks = @(
    $collectorNode,
    "${collectorClass}::test_runtime_closure_is_per_identity_and_verifies_without_sources",
    "${collectorClass}::test_runtime_closure_resolves_crt_contracts_through_the_hybrid_ucrt",
    "${policyClass}::test_runtime_rootfs_verification_does_not_require_original_sdk_archives"
)
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Live -AllowUnisolated -FastWorkers logical -Node $collectorChecks
```

Expected: `Combined Release/deep outcome: passed`, with 4 passed.

- [x] **Step 6: Add the new node to the Smoke manifest**

```powershell
@'
import json, pathlib
path = pathlib.Path('Qiling/tests/manifests/local-smoke.json')
smoke = json.loads(path.read_text(encoding='utf-8'))
collector = 'tests/test_windows_arm64ec_runtime.py::TestHybridRuntimeCollector::'
entry = {
    'node_id': collector + 'test_runtime_manifest_records_and_verifies_the_sample_set_its_index_names',
    'host': 'windows',
    'cost': 'fast',
    'domain': 'domain_arm64ec_runtime',
    'family': None,
    'fixtures': [],
    'rationale': 'Exact fast-cost contract with test-local inputs; no guest fixture acquisition during collection.',
    'measured_seconds': {},
    'admission': 'included-by-fast-cost-contract',
}
assert entry['node_id'] not in {item['node_id'] for item in smoke['nodes']}
# Collection order: directly after the test it follows in the class.
anchor = next(index for index, item in enumerate(smoke['nodes'])
              if item['node_id'] == collector + 'test_runtime_closure_is_per_identity_and_verifies_without_sources')
smoke['nodes'].insert(anchor + 1, entry)
path.write_bytes((json.dumps(smoke, indent=4) + '\n').encode('utf-8'))
print('inserted 1 at', anchor + 1)
'@ | .\.venv\Scripts\python.exe -
```

Expected: `inserted 1 at <n>`.

- [x] **Step 7: Run the Smoke contract and the runtime domain's Smoke selection**

```powershell
$smokeContract = 'tests/test_pytest_markers.py::test_tracked_smoke_manifest_exactly_matches_native_fast_and_smoke_collection'
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Live -AllowUnisolated -FastWorkers logical -Node @($smokeContract, $collectorNode)
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier smoke -Domain arm64ec_runtime -Live -AllowUnisolated -FastWorkers logical
```

Expected: both runs print `outcome: passed`; the first one with 2 passed. The
second run is every fast node of the runtime domain plus its Smoke
representatives, including every other `TestHybridRuntimeCollector` test.

- [x] **Step 8: Commit in the Qiling submodule**

```powershell
git -C Qiling add examples/scripts/dllscollector.py tests/test_windows_arm64ec_runtime.py tests/manifests/local-smoke.json
git -C Qiling commit -m "feat: collect ARM64EC runtime policies per sample set"
```

---

### Task 3: Loader admits declared runtime sample sets

**Files:**
- Modify: `Qiling/qiling/loader/pe.py:58` (sample-set constants)
- Modify: `Qiling/qiling/loader/pe.py:1095-1104` (the runtime section check in
  `_load_hybrid_runtime_manifest`)
- Test: `Qiling/tests/test_windows_arm64ec_runtime.py`, a new method of
  `TestHybridRuntimePolicy` inserted after
  `test_a_runtime_manifest_of_another_build_or_policy_is_rejected` (ends at
  line 3265)
- Modify: `Qiling/tests/manifests/local-smoke.json`

**Interfaces:**
- Consumes: nothing from Tasks 1 and 2. The loader reads only the installed
  manifest.
- Produces: `HYBRID_RUNTIME_SAMPLE_SETS: FrozenSet[str]` in `qiling.loader.pe`,
  equal to `frozenset({'arm64ec-runtime'})`. Plan 2 adds `'tsvc-arm64ec'`. The
  error for an undeclared set is
  `windows-manifest.json declares sample_set '<observed>' instead of one of [<sorted declared>]`.

- [x] **Step 1: Write the failing test**

In `Qiling/tests/test_windows_arm64ec_runtime.py`, find the end of
`test_a_runtime_manifest_of_another_build_or_policy_is_rejected` and the
decorators of the next test:

```python
            assert RUNTIME_MANIFEST_NAME in str(captured.value)
            assert not fixture.manifest.exists()

    @pytest.mark.requires_rootfs('arm64ec_windows_runtime')
    @pytest.mark.fast
    @pytest.mark.parametrize('case_index', tuple(range(15)), ids=(
```

Insert this method between them, with one blank line on each side:

```python
    @pytest.mark.requires_rootfs('arm64ec_windows_runtime')
    @pytest.mark.fast
    def test_a_runtime_manifest_may_name_any_sample_set_the_loader_declares(self):
        """The sample set names the build that produced the fixture. The loader admits
        exactly the sets it declares, so a new fixture is accepted once it is declared."""

        fixture = self.installed_runtime()
        ql = self.installed_runtime_process()

        def relabel(document):
            document['runtime']['sample_set'] = 'synthetic-runtime-set'

        message = self.reject_installed_manifest(ql, relabel, 'sample_set', 'synthetic-runtime-set')
        assert 'arm64ec-runtime' in message

        self.resources.enter_context(mock.patch(
            'qiling.loader.pe.HYBRID_RUNTIME_SAMPLE_SETS',
            frozenset({'arm64ec-runtime', 'synthetic-runtime-set'})))
        self.rewrite_installed_manifest(relabel)
        manifest = ql.loader._load_hybrid_runtime_manifest()

        assert manifest['identity'] == fixture.identity
        assert manifest['policy'] == 'arm64ec-runtime-v1'
```

- [x] **Step 2: Run the test to verify it fails**

```powershell
$loaderNode = 'tests/test_windows_arm64ec_runtime.py::TestHybridRuntimePolicy::test_a_runtime_manifest_may_name_any_sample_set_the_loader_declares'
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Live -AllowUnisolated -FastWorkers logical -Node @($loaderNode)
```

Expected: `Combined Release/deep outcome: failed`. The rejection half passes
already. The log shows `AttributeError`: `qiling.loader.pe` does not have the
attribute `HYBRID_RUNTIME_SAMPLE_SETS`.

- [x] **Step 3: Write the minimal implementation**

In `Qiling/qiling/loader/pe.py`, replace

```python
HYBRID_RUNTIME_SAMPLE_SET = 'arm64ec-runtime'
```

with

```python
HYBRID_RUNTIME_SAMPLE_SET = 'arm64ec-runtime'
# Every sample set an installed runtime fixture may declare; all of them are collected
# under the one runtime policy above.
HYBRID_RUNTIME_SAMPLE_SETS = frozenset((HYBRID_RUNTIME_SAMPLE_SET,))
```

In `_load_hybrid_runtime_manifest`, replace

```python
        for field, expected in (('schema', HYBRID_RUNTIME_SCHEMA),
                                ('policy', HYBRID_RUNTIME_POLICY_ID),
                                ('view_schema', HYBRID_RUNTIME_VIEW_SCHEMA),
                                ('sample_set', HYBRID_RUNTIME_SAMPLE_SET),
                                ('cpu', ARM64_CPU_MODEL.ARM64_A72.name)):
            observed = runtime.get(field)

            # a JSON boolean is never the integer schema it happens to compare equal to
            if observed != expected or isinstance(observed, bool) is not isinstance(expected, bool):
                raise ValueError(f'{HYBRID_RUNTIME_MANIFEST_NAME} declares {field} '
                                 f'{observed!r} instead of {expected!r}')
```

with

```python
        for field, expected in (('schema', HYBRID_RUNTIME_SCHEMA),
                                ('policy', HYBRID_RUNTIME_POLICY_ID),
                                ('view_schema', HYBRID_RUNTIME_VIEW_SCHEMA),
                                ('sample_set', HYBRID_RUNTIME_SAMPLE_SETS),
                                ('cpu', ARM64_CPU_MODEL.ARM64_A72.name)):
            observed = runtime.get(field)

            if isinstance(expected, frozenset):
                # one of the declared names, and a name is never anything but a string
                if not isinstance(observed, str) or observed not in expected:
                    raise ValueError(f'{HYBRID_RUNTIME_MANIFEST_NAME} declares {field} '
                                     f'{observed!r} instead of one of {sorted(expected)!r}')
                continue

            # a JSON boolean is never the integer schema it happens to compare equal to
            if observed != expected or isinstance(observed, bool) is not isinstance(expected, bool):
                raise ValueError(f'{HYBRID_RUNTIME_MANIFEST_NAME} declares {field} '
                                 f'{observed!r} instead of {expected!r}')
```

The tuple reads `HYBRID_RUNTIME_SAMPLE_SETS` at call time, so the test's
module-attribute patch takes effect.

- [x] **Step 4: Run the test to verify it passes**

Run the Step 2 command again.

Expected: `Combined Release/deep outcome: passed`, with 1 passed.

- [x] **Step 5: Check the existing manifest admission**

```powershell
$policyClass = 'tests/test_windows_arm64ec_runtime.py::TestHybridRuntimePolicy'
$rejection = "${policyClass}::test_a_runtime_manifest_of_another_build_or_policy_is_rejected"
$admissionChecks = @($loaderNode, "${policyClass}::test_the_installed_runtime_manifest_names_this_main_image_and_its_closure") + @(
    'unknown-main-image', 'ambiguous-identity', 'unsupported-policy', 'unsupported-schema', 'boolean-schema',
    'unsupported-view-schema', 'unsupported-cpu', 'foreign-architecture', 'foundation-document', 'foreign-sample-set',
    'undeclared-linkages', 'unknown-sample-linkage', 'unknown-sample-view', 'substituted-main-view',
    'wrong-main-view-hash', 'ill-typed-main-view-hash', 'absent-manifest' | ForEach-Object { "${rejection}[$_]" })
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Live -AllowUnisolated -FastWorkers logical -Node $admissionChecks
```

Expected: `Combined Release/deep outcome: passed`, with 19 passed. The
`foreign-sample-set` case still rejects `arm64ec-foundation` and names
`sample_set`.

- [x] **Step 6: Add the new node to the Smoke manifest**

```powershell
@'
import json, pathlib
path = pathlib.Path('Qiling/tests/manifests/local-smoke.json')
smoke = json.loads(path.read_text(encoding='utf-8'))
policy = 'tests/test_windows_arm64ec_runtime.py::TestHybridRuntimePolicy::'
entry = {
    'node_id': policy + 'test_a_runtime_manifest_may_name_any_sample_set_the_loader_declares',
    'host': 'windows',
    'cost': 'fast',
    'domain': 'domain_arm64ec_runtime',
    'family': None,
    'fixtures': ['arm64ec_windows_runtime'],
    'rationale': 'Exact fast-cost contract; declared fixtures are verified before execution.',
    'measured_seconds': {},
    'admission': 'included-by-fast-cost-contract',
}
assert entry['node_id'] not in {item['node_id'] for item in smoke['nodes']}
# Collection order: directly after the last case of the rejection matrix it follows.
anchor = next(index for index, item in enumerate(smoke['nodes'])
              if item['node_id'] == policy + 'test_a_runtime_manifest_of_another_build_or_policy_is_rejected[absent-manifest]')
smoke['nodes'].insert(anchor + 1, entry)
path.write_bytes((json.dumps(smoke, indent=4) + '\n').encode('utf-8'))
print('inserted 1 at', anchor + 1)
'@ | .\.venv\Scripts\python.exe -
```

Expected: `inserted 1 at <n>`.

- [x] **Step 7: Run the Smoke contract**

```powershell
$smokeContract = 'tests/test_pytest_markers.py::test_tracked_smoke_manifest_exactly_matches_native_fast_and_smoke_collection'
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Live -AllowUnisolated -FastWorkers logical -Node @($smokeContract, $loaderNode)
```

Expected: `Combined Release/deep outcome: passed`, with 2 passed.

- [x] **Step 8: Commit in the Qiling submodule**

```powershell
git -C Qiling add qiling/loader/pe.py tests/test_windows_arm64ec_runtime.py tests/manifests/local-smoke.json
git -C Qiling commit -m "feat: admit declared ARM64EC runtime sample sets"
```

---

### Task 4: Both-backend verification and parent integration

**Files:**
- Modify: the parent `Qiling` gitlink

**Interfaces:**
- Consumes: the three Qiling commits from Tasks 1 to 3.
- Produces: a parent commit that records the new Qiling head. Plan 2 starts
  from it.

- [x] **Step 1: Confirm a clean submodule with the three commits**

```powershell
git -C Qiling status --short
git -C Qiling log --oneline -4
```

Expected: no status output. The log shows the three commits from Tasks 1 to 3
above `c1d64b65`.

- [ ] **Step 2: Verify the installed runtime fixture through the changed collector** — status unverified

```powershell
$saved = @{ PYTHONPATH = $env:PYTHONPATH; LIBUNICORN_PATH = $env:LIBUNICORN_PATH }
$env:PYTHONPATH = "$PWD\Unicorn\bindings\python"
$env:LIBUNICORN_PATH = "$PWD\build\Release"
try {
    pwsh -NoProfile -File .vscode\setup-windows-arm64-md.ps1 -SampleSet Arm64ECRuntime -VerifyOnly
    "verify exit $LASTEXITCODE"
} finally {
    $env:PYTHONPATH = $saved.PYTHONPATH
    $env:LIBUNICORN_PATH = $saved.LIBUNICORN_PATH
}
```

These are the environment values of the `Verify/Windows ARM64EC runtime rootfs`
task. Running the script directly skips that task's sample rebuild dependency.

Expected: `verify exit 0`. This runs `arm64ec_build_contract.py --runtime --fixture-only`,
then `dllscollector.py --verify-only --arm64ec-runtime-index` on the canonical
fixture, read-only.

- [ ] **Step 3: Run the whole ARM64EC runtime domain on Release** — status unverified

```powershell
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier deep -Domain arm64ec_runtime -Live -AllowUnisolated -FastWorkers logical
```

Expected: `Combined Release/deep outcome: passed`. This domain includes every
guest run that loads the installed runtime manifest through the changed
loader.

- [ ] **Step 4: Run the whole ARM64EC runtime domain on Debug** — status unverified

```powershell
& .\.vscode\run-qiling-tests.ps1 -Backend Debug -Tier deep -Domain arm64ec_runtime -Live -AllowUnisolated -FastWorkers logical
```

Expected: `Combined Debug/deep outcome: passed`.

- [ ] **Step 5: Run whole Smoke on both backends** — not done: the plan was paused before this Smoke run for the Python 3.15 port, and no resumed run is recorded (see Scope Notes of 2026-11-20-workspace-environment-port.md)

```powershell
& .\.vscode\run-qiling-tests.ps1 -Backend Release -Tier smoke -Live -AllowUnisolated -FastWorkers logical
& .\.vscode\run-qiling-tests.ps1 -Backend Debug -Tier smoke -Live -AllowUnisolated -FastWorkers logical
```

Expected: both print `outcome: passed`. The 12 new fast nodes run inside the
300-second whole-run bound.

If any run in Steps 2 to 5 fails, follow superpowers:systematic-debugging.
To learn whether a failure predates this plan, rerun only that node at the base:
`git -C Qiling switch --detach c1d64b65`, run the node, then
`git -C Qiling switch master`. Report a failure that predates this plan to the
user instead of fixing it here. Fix a regression in the owning task's files,
with a RED test first. Do not weaken an existing assertion.

- [x] **Step 6: Commit the parent gitlink**

```powershell
git add Qiling
git commit -m "build: adopt ARM64EC runtime sample-set contracts"
git status --short
```

Expected: the commit records only the `Qiling` gitlink. The final status is
clean.

---

## Scope Notes

- Spec coverage: this plan covers only the prerequisite that the spec's
  `arm64ec_windows_tsvc` fixture row implies, so that the existing runtime
  collector path can accept a second sample set. Plan 2 covers the fork,
  submodule, builder, fixtures, oracle, coverage, tests, tasks and baseline
  discovery.
- Behavior preservation: `RUNTIME_MANIFEST_POLICY`, `RUNTIME_IDS`, the
  `sample.exe` module name, every existing error message except the
  `sampleSet` one, and the sorted-key manifest bytes are unchanged.
  `HYBRID_RUNTIME_SAMPLE_SET` stays defined for any reader.
- Names used across tasks: `RuntimeSampleSetContract`, `RUNTIME_SAMPLE_SETS`,
  `runtime_index_sample_set`, `load_hybrid_runtime_index`,
  `runtime_manifest_policy`, `runtime_sample_set` (keyword) and
  `HYBRID_RUNTIME_SAMPLE_SETS`.
