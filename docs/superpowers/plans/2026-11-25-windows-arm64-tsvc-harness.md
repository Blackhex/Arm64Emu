# Windows ARM64 TSVC Harness Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add the Windows-portable TSVC benchmark as a submodule and turn it into a reproducible ARM64/ARM64EC Qiling E2E harness that emits a gap ledger without committing a red or waived test.

**Architecture:** The external `TSVC/` submodule owns the source portability and parameterization. The parent repository owns deterministic MSVC builds, fixture contracts, goldens, instruction coverage, guest execution and VS Code integration. Phase 1 ends with a baseline discovery receipt for all eight variants on both Unicorn backends; native and ARM64EC emulator fixes are separate plans.

**Tech Stack:** PowerShell 7, Visual Studio 2026 MSVC ARM64/ARM64EC cross tools, Python 3.13, pytest, Capstone, PE map files, Qiling, Unicorn, and VS Code tasks.

**Spec:** [Windows ARM64 TSVC End-to-End Emulation Tests](../specs/2026-11-19-windows-arm64-tsvc-e2e-design.md)

## Global Constraints

- The CPU model stays `ARM64_A72`; both Release and Debug Unicorn backends are required.
- Supported variants are exactly `arm64-mt-precise`, `arm64-mt-fast`, `arm64-md-precise`, `arm64-md-fast`, `arm64ec-mt-precise`, `arm64ec-mt-fast`, `arm64ec-md-precise`, and `arm64ec-md-fast`.
- No skips, xfails, oracle waivers, Python CRT substitutes, or tolerance changes without recorded evidence.
- No guest executables are committed. Canonical fixtures are preserved and every test uses a private copy.
- The reduced build must retain full static instruction-form coverage; size-dependent exclusions are forbidden.
- Submodule commits are made in the repository that owns the files, then the
  parent gitlink is updated. Per the user's 2026-11-25 authorization, push the
  `TSVC/` port commits to the benchmark's authorized `main` branch before
  updating the parent `TSVC` gitlink; no new benchmark branch is created.
  Qiling and Unicorn changes likewise commit in their submodules before parent
  gitlinks are committed.
- Do not create Git worktrees. Work in the current checkout.
- Run Qiling verification only through `.vscode\run-qiling-tests.ps1` with `-Live -AllowUnisolated`; pass exact node arrays through the call operator.
- Every new `fast` node is registered in `Qiling/tests/manifests/local-smoke.json`; measurement entries are produced by the normal controller, never hand-authored.
- A variant joins the committed accepted-variant tuple only after it passes; discovery drives red variants outside normal pytest.

## Review Focus

- Malformed or incomplete TSVC stdout is not a checksum result: report the last completed loop and exact offending line. Tested in Task 3.
- `/fp:fast` tolerance must never mask a fused or unfused form lacking an exact-answer test. Tested in Tasks 3 and 4.
- A build-index hash or runtime-manifest hash mismatch must fail before any guest executes. Tested in Tasks 2 and 6.
- ARM64EC runtime discovery must not bypass the selected-view, closure, and native-CRT admission checks. Tested in Task 6.
- Coverage collection must distinguish “never compiled at reduced size,” “compiled but not executed,” and “excluded because unreachable at every size.” Tested in Task 4.

---

## Prerequisites

- The runtime sample-set registry from [ARM64EC Runtime Sample-Set Contracts](2026-11-19-arm64ec-runtime-sample-sets.md) is implemented.
- Visual Studio 2026 with x64, ARM64, and ARM64EC C/C++ tools and the Windows SDK is available.
- Both host backends are built and the retained ARM64 UCRT and private DLL fixture inputs are available.
- The parent repository, `Qiling/`, `Unicorn/`, and the existing rootfs submodule may contain unrelated user work; inspect status before each commit and stage only this plan's files.

## File Structure

| File | Responsibility | Change |
| --- | --- | --- |
| `.gitmodules`, `TSVC` | Pin the portable benchmark branch | Add the `TSVC/` submodule |
| `TSVC/tsvc_platform.h` | Toolchain portability | Add MSVC/GCC allocation, alignment, restrict, and header definitions |
| `TSVC/tsc.c`, `TSVC/dummy.c` | Portable parameterized kernels | Add guarded dimensions, repetition macro, and platform include without changing kernel bodies |
| `.vscode/build-windows-arm64.ps1` | Guest and host reference builds | Add `Tsvc` and all deterministic build/provenance records |
| `Qiling/examples/src/windows/tsvc/tsvc_size_min.h` | Minimal benchmark dimensions | Pin the derived reduced configuration |
| `Qiling/tests/support/tsvc.py` | TSVC domain implementation | Parse, compare, normalize, cover, stage, run, and diagnose |
| `Qiling/tests/tools/tsvc.py` | User-facing harness CLI | Build checks, goldens, size derivation, baseline discovery, and single runs |
| `Qiling/tests/test_windows_tsvc.py` | Test policy and regressions | Exercise parser, schema, builder, fixtures, coverage, guest execution, and hardware freshness |
| `Qiling/examples/scripts/arm64ec_build_contract.py` | ARM64EC fixture contract | Register `tsvc-arm64ec` with its exact identities and validator |
| `Qiling/qiling/loader/pe.py` | Runtime manifest admission | Admit `tsvc-arm64ec` while retaining `arm64ec-runtime` behavior |
| `.vscode/setup-windows-arm64-md.ps1` | Rootfs collection | Add `Tsvc` and `TsvcArm64EC` fixture modes |
| `Qiling/tests/manifests/tsvc-*.json` | Reproducible oracle and exclusions | Store host golden, hardware golden, and hash-bound exclusions |
| `.vscode/tasks.json`, test manifests | Workspace integration | Add build/setup/run/test/collection tasks and marker metadata |
| `README.md`, testing and support docs | User and evidence contract | Document use, tier placement, baseline, and discovered gaps |

---

### Task 1: Port TSVC and add the submodule

**Files:**
- Create: `TSVC/tsvc_platform.h`
- Modify: `TSVC/tsc.c`
- Modify: `TSVC/dummy.c`
- Modify: `.gitmodules`
- Add: `TSVC` gitlink
- Test: `Qiling/tests/test_windows_tsvc.py`
- Modify: `Qiling/tests/manifests/local-smoke.json`

**Interfaces:**
- Produces the default `TSVC_REPS(kernel, expression)` macro, `TSVC_CONFIG` include hook, guarded `LEN`, `LEN2`, and `ntimes`.
- Produces the port on `main`, based at upstream commit
  `b0a31537c99ba0ad6e83b912bcd2433357f84393`.
- The parent pins `TSVC/` at the port tip and `.gitmodules` records
  `branch = main`.

- [x] **Step 1: Write the failing source-contract tests**

Create `Qiling/tests/test_windows_tsvc.py` with module markers
`host_windows` and `domain_windows_tsvc`. Add:

```python
def test_tsvc_submodule_tracks_the_windows_port(workspace_root):
    entries = parse_gitmodules(workspace_root / ".gitmodules")
    assert entries["TSVC"]["url"] == "https://github.com/Blackhex/tsvc-benchmark-msvc.git"
    assert entries["TSVC"]["branch"] == "main"
    assert git_commit(workspace_root / "TSVC") == git_commit(
        workspace_root / "TSVC", "origin/main")
```

Add `test_tsvc_port_parameters_all_kernel_outer_loops`, which derives every
outer-loop kernel from `main()` and asserts all 151 calls and dimensions still
match the upstream source shape, every outer bound uses
`TSVC_REPS(<function>, ...)`, and the default `TSVC_REPS(k, e)` definition is
the identity expression `(e)` when no configuration is selected.

- [x] **Step 2: Run the source-contract tests to verify red**

Run from a non-packaged PowerShell 7:

```powershell
$nodes = @(
  'tests/test_windows_tsvc.py::test_tsvc_submodule_tracks_the_windows_port',
  'tests/test_windows_tsvc.py::test_tsvc_port_parameters_all_kernel_outer_loops'
)
& .\.vscode\run-qiling-tests.ps1 -Live -AllowUnisolated -Backend Release -Tier smoke -Node $nodes
```

Expected: controller outcome `failed`; the first test reports missing `TSVC` and
the second reports a missing port source.

- [x] **Step 3: Port the benchmark on `main`**

With the user's explicit authorization, create the local submodule checkout
from `main` at `b0a3153`, and make separate commits for:

1. `tsvc_platform.h` portability only.
2. guarded dimensions and `TSVC_REPS` parameterization only.

Keep all kernel bodies, helper behavior, `main()` order, printed names, and the
ignored time column unchanged. Exclude `tsc_rose.c` and `rosesimd.c`.

- [x] **Step 4: Push the approved branch and add the parent gitlink**

After the explicit authorization still applies, push `main`, add
`TSVC/` with its branch recorded in `.gitmodules`, initialize it at the pushed
port tip, and confirm ordinary recursive clone initialization can fetch that
commit. Do not leave the parent pointed at an unpublished commit.

- [x] **Step 5: Register and rerun the source-contract tests**

Add the two fast node IDs to `local-smoke.json`, rerun the exact node list, and
expect controller outcome `passed` on Release.

- [x] **Step 6: Commit the submodule and parent-side source contracts**

Commit `test_windows_tsvc.py` and `local-smoke.json` inside `Qiling/`, then in
the parent stage only `Qiling`, `.gitmodules`, `TSVC`, and the directly related
plan/spec amendment. Keep unrelated files unstaged. Commit the parent:

```text
test: bind TSVC Windows benchmark port
```

Include the Copilot co-author trailer.

---

### Task 2: Deterministic TSVC build matrix

**Files:**
- Modify: `.vscode/build-windows-arm64.ps1`
- Test: `Qiling/tests/test_windows_tsvc.py`

**Interfaces:**
- `-SampleSet Tsvc` and `-VerifyOnly` build or verify:
  - eight reduced ARM64/ARM64EC variants;
  - eight `full/<variant>` ARM64/ARM64EC builds;
  - one x64 `host-x64/` reference.
- Each variant directory contains `tsvc.exe`, `tsvc.map`, `tsvc.pdb`, and
  `build.json`.
- `build/guests/tsvc/samples.json` lists the exact sample set and binds each
  executable to its manifest.
- `build.json` records source hashes, size configuration hash, compiler/linker
  paths and arguments, toolset/SDK identity, and every output hash.

- [x] **Step 1: Write the failing build-contract tests**

Add an in-process test for descriptor construction and one `host_tool` test:

```python
def test_tsvc_variant_matrix_is_exact():
    assert tuple(tsvc_variants()) == (
        "arm64-mt-precise", ...
        "arm64ec-md-fast",
    )
```

The host-tool test invokes
`.vscode\build-windows-arm64.ps1 -SampleSet Tsvc`, verifies all seventeen
executables and manifests, verifies the architecture/linkage/FP flags in each
record, runs the builder a second time, and asserts no executable hash changes.

- [x] **Step 2: Run the descriptor test to verify red**

Run the exact fast node through the Smoke controller with `-Backend Release`.
Expected: `failed` because `tsvc_variants()` does not exist.

- [x] **Step 3: Add `Tsvc` and the shared build descriptor**

Add `Tsvc` to the script's `ValidateSet`. Model the descriptors from the
existing C++, runtime, and ARM64EC paths, but keep TSVC independent:

- common compile flags: `/nologo /W4 /O2 /GL- /Zi /TC /std:c17 /Brepro`;
- precise or fast FP flag;
- linkage-specific `/MT` or `/MD`;
- native: `/arch:armv8.0` and `/MACHINE:ARM64`;
- ARM64EC: `/arm64EC /arch:armv8.0` and `/MACHINE:ARM64EC`;
- host x64: `/O2 /fp:precise /MT`, no `/arch`, `/MACHINE:X64`;
- reduced builds only: `/DTSVC_CONFIG=<normalized config path>`.

Use `/pathmap` on compile and `/PDBALTPATH:%_PDB%` on link. Assert the required
tools and libraries before modifying the build root.

- [x] **Step 4: Add manifest and reuse validation**

Implement deterministic cleanup and reuse per identity. Refuse reuse when the
builder, any source, config, tool, flag, artifact name, or output hash differs.
Emit ordered JSON for stable diffs. `-VerifyOnly` performs no write and refuses
only after evaluating every identity.

- [x] **Step 5: Run the fast and host-tool tests**

Run the fast node in Smoke, then the host builder test in Deep. Expected:
controller outcomes `passed`; the Deep receipt records 17 outputs and a
byte-identical second build.

- [x] **Step 6: Commit**

Commit only the builder and TSVC test changes:

```text
build: add deterministic TSVC matrix
```

---

### Task 3: Output parser and golden comparison

**Files:**
- Create: `Qiling/tests/support/tsvc.py`
- Modify: `Qiling/tests/test_windows_tsvc.py`
- Create: `Qiling/tests/manifests/tsvc-golden.json`
- Test: `Qiling/tests/test_windows_tsvc.py`

**Interfaces:**
- `TsvcLoop(name: str, elapsed: Decimal, checksum: str)`.
- `parse_tsvc_output(output: bytes, expected_names: Sequence[str]) -> tuple[TsvcLoop, ...]`.
- `compare_tsvc_loops(actual, expected, *, fast_tolerance: float | None) -> list[TsvcMismatch]`.
- `load_tsvc_golden(path: Path, *, executable_sha256: str | None) -> TsvcGolden`.
- Every failure includes all mismatches or the last completed valid loop.

- [x] **Step 1: Write failing parser and comparator tests**

Add fast cases for:

- valid 151-loop output;
- missing, extra, reordered, and duplicated loops;
- truncated output after a named loop;
- malformed elapsed/checksum tokens;
- MSVC `inf`, `-inf`, `nan`, and `1.#INF` spellings according to the selected
  grammar;
- CRLF and LF;
- exact precise comparison;
- fast relative tolerance and the `1e-6` absolute floor;
- every mismatch reported;
- tolerance metadata without both `reason` and `evidence` rejected.

- [x] **Step 2: Verify red**

Run the parser/comparator node prefix in Smoke. Expected: collection fails or
the selected tests fail because `tests.support.tsvc` does not exist.

- [x] **Step 3: Implement strict parsing and comparison**

The parser accepts only the empty line, header, expected ordered loop lines,
and no trailing content. It stores checksums as exact text. The comparator uses
exact strings for `/fp:precise`; numeric relative/error-floor policy only for
`/fp:fast`; and returns a complete mismatch list.

- [x] **Step 4: Add the golden schema validator**

The validator binds the fork revision and hashes of `tsc.c`, `dummy.c`,
`tsvc_platform.h`, and `tsvc_size_min.h`; validates ordered loop metadata;
checks exact executable hashes; and rejects unknown fields. A stale or missing
hardware golden is explicit, not a guest execution fallback.

- [x] **Step 5: Run the fast tests**

Run the parser/comparator/schema selection in Smoke on both backends. Expected:
`passed` on both.

- [x] **Step 6: Commit**

Commit the support module, tests, and schema skeleton:

```text
test: parse and compare TSVC output strictly
```

---

### Task 4: Static and dynamic instruction coverage

**Files:**
- Modify: `Qiling/tests/support/tsvc.py`
- Create: `Qiling/tests/manifests/tsvc-coverage-exclusions.json`
- Create: `Qiling/examples/src/windows/tsvc/tsvc_size_min.h`
- Modify: `Qiling/tests/test_windows_tsvc.py`

**Interfaces:**
- `parse_map_code_symbols(map_path: Path) -> dict[str, CodeRange]`.
- `disassemble_kernel_code(executable: Path, map_path: Path) -> KernelInstructionSet`.
- `normalize_arm64_instruction(instruction) -> str`.
- `static_c2_coverage(reduced: KernelInstructionSet, full: KernelInstructionSet) -> list[str]`.
- `collect_tsvc_coverage(ql, executable, map_path) -> TsvcCoverage`.
- `validate_tsvc_coverage(coverage, expected, exclusions) -> CoverageReport`.

- [x] **Step 1: Write normalizer and static-gate tests**

Add known normalization assertions for:

- scalar registers of different numbers and widths;
- SIMD arrangements;
- base-plus-immediate and base-plus-shifted-register addressing;
- pre-index and post-index addressing;
- shift/extend operands;
- branch target erasure;
- immediate preservation as a class, not a value.

Add static fixtures showing a reduced-form superset passing and a missing form
failing with the exact normalized signature.

- [x] **Step 2: Verify red**

Run the normalizer/static node prefix in Smoke. Expected: `failed` because the
interfaces are absent.

- [x] **Step 3: Implement map extraction, disassembly, and normalization**

Measure only functions defined in `TSVC/tsc.c` and `TSVC/dummy.c`, excluding the
statically linked CRT. Form signatures erase register numbers, immediates, and
branch targets while retaining width, vector arrangement, addressing mode,
shift/extend kind, and immediate presence. Decode instruction bytes with the
Capstone binding already present in Qiling dependencies.

- [x] **Step 4: Implement the dynamic block collector**

Use Qiling's public block hook bounded to the EXE image. Decode every executed
block's start and size, record executed instruction addresses and normalized
forms, and separately record normalized forms across all loaded images for C2.
If hybrid mode cannot install this hook, fail Phase 1 discovery with a named
emulator gap rather than disabling coverage.

- [x] **Step 5: Add exclusion schema and coverage reporting**

Require every exclusion to name variant, executable SHA-256, function, block
offset, signature, and reviewed all-size-unreachable reason. Reject stale
hashes and size-dependent reasons. Reports distinguish C1 blocks and C2 forms.

- [x] **Step 6: Derive the initial size configuration**

Implement the deterministic candidate loop from the spec, beginning with
`TSVC_REPS_* = 1`. Gate every eight reduced/full build pair statically before
dynamic discovery. Write `tsvc_size_min.h` only after a candidate passes the
static gate, and write a machine-readable coverage receipt outside git by
default. Exhausted or impossible candidates are an explicit failure.

- [x] **Step 7: Run the coverage contract tests**

Run the fast normalizer/static schema nodes on both backends. Run the host-tool
static C2 test in Deep after Task 2's builds exist. Expected: both outcomes
`passed`.

- [x] **Step 8: Commit**

Commit:

```text
test: add TSVC instruction coverage gates
```

---

### Task 5: TSVC CLI and host golden

**Files:**
- Create: `Qiling/tests/tools/tsvc.py`
- Modify: `Qiling/tests/support/tsvc.py`
- Modify: `Qiling/tests/manifests/tsvc-golden.json`
- Modify: `Qiling/tests/test_windows_tsvc.py`

**Interfaces:**
- `python -m tests.tools.tsvc derive-size`
- `python -m tests.tools.tsvc golden --write|--check`
- `python -m tests.tools.tsvc run --variant <id> --backend <Release|Debug> [--trace]`
- `python -m tests.tools.tsvc baseline --backend <Release|Debug>`
- `run_tsvc_guest(...) -> GuestReceipt` is shared by CLI and pytest.

- [x] **Step 1: Write the CLI contract test**

Add a `host_tool` test on private roots. It substitutes test-local build and
runner seams, then asserts:

- each command rejects unknown variants, backends, or conflicting modes;
- `golden --write` refuses a dirty bound-source set;
- `golden --check` performs a rebuild and run without writing;
- `run` produces parse, coverage, stop, instruction-count, and wall-time
  fields;
- `baseline` continues after one failing variant and emits every variant result.

- [x] **Step 2: Verify red**

Run the exact host-tool node in Deep. Expected: `failed` because
`tests.tools.tsvc` cannot be imported.

- [x] **Step 3: Implement the CLI**

All commands use the same validation and guest-runner APIs as pytest. No
argument path may bypass source hashes, build provenance, output grammar, or
exit-code checks. `--trace` is the only mode that adds diagnostic hooks.

- [x] **Step 4: Generate and bind the x64 golden**

Build and run the x64 host reduced reference. Store exact `%f` text, no timing
values, the source/config hashes, and compiler/toolset arguments. Add only
evidenced per-loop precise tolerances; otherwise require exact text.

- [x] **Step 5: Add host golden verification**

`golden --check` rebuilds on a private root, reruns the x64 executable, and
compares the complete JSON document. Test this independently of the committed
golden in a private copy.

- [x] **Step 6: Run the CLI and golden tests**

Run the host-tool nodes in Deep on Release and Debug. Expected: both controller
outcomes `passed`, and `golden --check` reports all 151 loops.

- [x] **Step 7: Commit**

Commit:

```text
test: add TSVC harness CLI and host golden
```

---

### Task 6: Native and ARM64EC fixture contracts

**Files:**
- Modify: `.vscode/setup-windows-arm64-md.ps1`
- Modify: `Qiling/examples/scripts/arm64ec_build_contract.py`
- Modify: `Qiling/qiling/loader/pe.py`
- Modify: `Qiling/tests/test_windows_tsvc.py`
- Modify: `Qiling/tests/test_windows_arm64ec_runtime.py`
- Test: `Qiling/tests/test_windows_tsvc.py`

**Interfaces:**
- `RUNTIME_SAMPLE_SETS["tsvc-arm64ec"]` names the exact four ARM64EC variant
  identities, module `tsvc.exe`, and a TSVC-specific identity validator.
- `HYBRID_RUNTIME_SAMPLE_SETS` admits exactly `arm64ec-runtime` and
  `tsvc-arm64ec`; every other value remains rejected.
- Setup script accepts `-SampleSet Tsvc` and `-SampleSet TsvcArm64EC`, with
  private-copy setup and verify behavior.
- `arm64_windows_tsvc` and `arm64ec_windows_tsvc` are isolated roots.

- [x] **Step 1: Write failing contract tests**

Add fast registry and loader tests that assert:

- `tsvc-arm64ec` has exactly the four expected identities;
- an extra, missing, duplicate, or wrong-architecture sample is rejected;
- `TSVC` native closure collects only the union of its four executable
  dependencies;
- runtime manifest policy is selected from the sample set;
- loader admission of `tsvc-arm64ec` still enforces view hash, sample hash,
  module closure, and canonical selected view.

- [x] **Step 2: Verify red**

Run the exact contract nodes in Smoke on both backends. Expected: `failed`;
`tsvc-arm64ec` is not registered.

- [x] **Step 3: Register `tsvc-arm64ec`**

Implement a TSVC identity validator in `arm64ec_build_contract.py`. It validates
the build index and manifest schema, variant identity, exact `/arm64EC` and
linkage/FP flags, `tsvc.exe` selected view, source/config hashes, and output
hashes. Add the contract and loader admission set entry without altering the
original runtime contract's data or errors.

- [x] **Step 4: Add both setup modes**

`Tsvc` builds the native fixture closure using the four native executables and
the pinned UCRT/VC runtime policy. `TsvcArm64EC` routes through the generalized
runtime collector and its new contract. Both modes reject overlap, reparse
ancestors, unsigned DLL inputs, wrong UCRT/VC hashes, stale sample manifests,
and output that is not a private canonical root.

- [x] **Step 5: Add host-tool private fixture tests**

Copy synthetic and real fixture roots into test-local directories. Assert
Setup/Verify round trips, private-copy isolation, manifest policy fields,
signature requirements, stale-sample rejection, and that an incomplete
four-identity union cannot verify.

- [x] **Step 6: Run the fixture tests**

Run fast registry tests in Smoke, then host-tool fixture tests in Deep on both
backends. Expected: `passed`, with canonical roots unchanged.

- [x] **Step 7: Commit**

Commit:

```text
test: add TSVC Windows fixture contracts
```

---

### Task 7: Guest execution, diagnostics, and acceptance tests

**Files:**
- Modify: `Qiling/tests/support/tsvc.py`
- Modify: `Qiling/tests/tools/tsvc.py`
- Modify: `Qiling/tests/test_windows_tsvc.py`
- Modify: `Qiling/pyproject.toml`

**Interfaces:**
- `accepted_tsvc_variants() -> tuple[str, ...]`.
- `run_tsvc_guest(variant: str, backend: str, *, coverage: bool, trace: bool = False) -> GuestReceipt`.
- Guest receipt contains exit code/observer, raw stdout, parsed loops,
  instruction count, wall time, stop reason, containing image/symbol, and
  coverage report.
- `test_tsvc_matches_golden[variant]` and `test_tsvc_coverage[variant]` use the
  accepted tuple, never a red or skipped parameter.

- [x] **Step 1: Write failing guest-runner tests**

Use synthetic runner/QLing seams on private roots. Assert:

- no `ExitProcess` observation fails even if `ql.os.exit_code` is zero;
- nonzero exit fails with stdout and stop reason retained;
- any Python CRT call fails;
- normal profiles select native `/MT`, native `/MD`, and ARM64EC runtime modes;
- CPU model is exactly `ARM64_A72`;
- both the timeout and measured wall time are retained;
- a stopped PC resolves through PE image and map symbol;
- malformed output reports the last completed loop.

- [x] **Step 2: Verify red**

Run the runner contract node in Smoke. Expected: `failed` because
`run_tsvc_guest` is absent.

- [x] **Step 3: Implement staged guest execution**

Copy only the selected guest, its map, and fixture closure to a private root.
Use the existing dynamic-CRT audit approach, an `ExitProcess` observer, bounded
`ql.run(timeout=...)`, and no Python CRT modules. Select the default, native
`/MD`, or ARM64EC runtime profile from the variant.

- [x] **Step 4: Implement discovery-safe parametrization**

Keep `accepted_tsvc_variants()` initially empty. Add real guest nodes
immediately, but generate parameters from the accepted tuple, so Phase 1
discovery has no red/skip in normal suites. Discovery uses the CLI to attempt
all eight variants outside pytest and records the failed evidence.

- [x] **Step 5: Register policy marker and rerun contracts**

Add `domain_windows_tsvc` to `pyproject.toml`; run the fast guest-runner and
parser tests in Smoke on both backends. Expected: `passed`.

- [x] **Step 6: Commit**

Commit:

```text
test: add TSVC guest runner and diagnostics
```

---

### Task 8: Hardware golden collection and freshness

**Files:**
- Create: `.vscode/collect-tsvc-hardware-goldens.ps1`
- Create when real ARM64 collection is available:
  `Qiling/tests/manifests/tsvc-hardware-golden.json`
- Modify: `Qiling/tests/support/tsvc.py`
- Modify: `Qiling/tests/test_windows_tsvc.py`
- Modify: `.vscode/tasks.json`

**Interfaces:**
- `Collect/TSVC hardware goldens` is ARM64-host-only and requires no Python.
- When collected, the manifest records raw stdout, exact executable SHA-256,
  CPU, Windows build, UCRT/VC runtime versions/hashes, and three identical
  normalized runs per variant. Do not fabricate or commit placeholder hardware
  values.
- Hardware freshness applies only to a matching executable hash; mismatched or
  missing entries are named failures.

- [x] **Step 1: Write failing freshness and collection-contract tests**

Add fast synthetic tests for stale executable hash, missing variant, three-run
disagreement, incorrect host architecture, and a mismatched UCRT hash. Add one
host-tool test that feeds captured synthetic executable receipts to the
collector logic without requiring ARM64 hardware.

- [x] **Step 2: Verify red**

Run the freshness contract nodes in Smoke. Expected: `failed` because the
manifest loader and collector are absent.

- [x] **Step 3: Implement the collector**

The PowerShell collector refuses non-ARM64 Windows before reading guest data.
It validates all eight executables against their manifests, runs each from a
private directory exactly three times, compares stdout after removing only the
time token, and fails rather than writing on any mismatch or nonzero exit.

- [x] **Step 4: Add the freshness check**

Certification compares every current executable hash with the hardware record.
During harness development a missing manifest is a clear blocker for
Certification only, not a skip. `/MD` math-using loops may apply the hardware
value only when the recorded UCRT hash equals the installed pinned rootfs UCRT.

- [ ] **Step 5: Collect real hardware values when an ARM64 host is available** — blocked: no native Windows ARM64 host was available; recorded as an external Certification prerequisite (see tsvc-phase-1-baseline.md)

Run the collection task on native Windows ARM64, review the manifest and
commit it. If no ARM64 host is available during harness execution, record that
external prerequisite in the Phase 1 receipt and do not claim Certification
complete.

- [x] **Step 6: Run the non-hardware collector tests**

Run freshness and collector contract nodes in Smoke and Deep on both backends.
Expected: `passed`; host-only collection is never simulated as a green hardware
run.

- [x] **Step 7: Commit**

Commit:

```text
test: validate TSVC hardware goldens
```

---

### Task 9: Workspace tasks and test policy

**Files:**
- Modify: `.vscode/tasks.json`
- Modify: `Qiling/tests/manifests/local-smoke.json`
- Modify: `Qiling/tests/manifests/measurements.json` (controller-generated only)
- Modify: `Qiling/tests/test_windows_tsvc.py`
- Modify: `Qiling/tests/test_pytest_workspace.py`
- Modify: `Qiling/tests/test_pytest_markers.py`

**Interfaces:**
- Build, setup, verify, run, test, and collect tasks match the names in the
  spec.
- Smoke contains every `fast` node and one native MT precise guest only after it
  is measured and accepted.
- Deep contains host-tool plus accepted guest golden/coverage nodes.
- Certification adds hardware freshness.

- [x] **Step 1: Add failing workspace-policy tests**

Extend existing task/marker policy tests to require every TSVC task and the
exact domain/tier selection. Assert every fast node appears in
`local-smoke.json` and every `host_tool`/`guest` node has a known fixture set.

- [x] **Step 2: Verify red**

Run the exact workspace-policy nodes in Smoke. Expected: `failed` naming the
first missing TSVC task or marker registration.

- [x] **Step 3: Add all VS Code tasks**

Add:

- `Build/Qiling/Test/Windows TSVC`;
- `Setup/Windows ARM64 TSVC rootfs`;
- `Verify/Windows ARM64 TSVC rootfs`;
- `Setup/Windows ARM64EC TSVC rootfs`;
- `Verify/Windows ARM64EC TSVC rootfs`;
- `Run/Windows TSVC/Release`;
- `Run/Windows TSVC/Debug`;
- `Test/Qiling/Windows TSVC/Release`;
- `Test/Qiling/Windows TSVC/Debug`;
- `Collect/TSVC hardware goldens`.

Add the build task to both backend-independent build aggregates. Domain test
tasks depend on the backend build, TSVC build, and fixture verification.

- [x] **Step 4: Add lane fixture descriptors**

Register `arm64_windows_tsvc` and `arm64ec_windows_tsvc` so the controller's
fixture preflight verifies only private copies used by selected TSVC nodes.
No guest node may silently acquire or repair canonical fixtures.

- [x] **Step 5: Run policy tests**

Run the exact marker/workspace nodes plus all TSVC fast nodes in Smoke on both
backends. Expected: `passed` and the Smoke selection includes every fast node.

- [x] **Step 6: Commit**

Commit:

```text
build: integrate TSVC E2E tasks
```

---

### Task 10: Baseline discovery and phase handoff

**Files:**
- Create: `docs/superpowers/tsvc-phase-1-baseline.md`
- Modify: `Qiling/tests/manifests/measurements.json` (controller-generated only)
- Modify: `Qiling/tests/support/tsvc.py` accepted tuple only for passing variants
- Modify: `README.md`
- Modify: `docs/testing-overview.md`
- Modify: `docs/windows-x64-arm64-support-matrix.md`

**Interfaces:**
- Phase 1 receipt records each of sixteen backend/variant attempts, stop reason,
  completed loops, mismatches, instructions, wall time, coverage, and raw
  evidence path.
- `G1`/`G2`/`G3`/`G4` entries are created only when reproduced evidence confirms
  them.
- The phase ends without claiming emulator completeness.

- [x] **Step 1: Run static and host acceptance**

Run the TSVC host-tool selection on Release and Debug. Then run Smoke. Expected:
builder, parser, golden, fixture contract, and coverage static tests pass on both
backends.

- [x] **Step 2: Run all-variant baseline discovery**

Run:

```powershell
& .\.venv\Scripts\python.exe -m tests.tools.tsvc baseline --backend Release
& .\.venv\Scripts\python.exe -m tests.tools.tsvc baseline --backend Debug
```

from `Qiling/`, after setting the workspace Qiling environment used by other
VS Code tasks. The command must complete all variants and return a
machine-readable failure summary; do not stop after the first gap.

- [x] **Step 3: Classify every failure**

For each confirmed failure, create a gap-ledger entry with affected variants,
symptom, evidence path, owning package, smallest reproduction candidate, and
status. Name throughput, API, hybrid coordinator, and exact-answer form
candidate gaps only when the trace supports the root cause.

- [ ] **Step 4: Admit only passing variants** — not done: no variant passed, so none was admitted (see tsvc-phase-1-baseline.md)

Add a variant to `accepted_tsvc_variants()` only if golden and C1/C2 coverage
nodes pass on both backends and the committed timeout is at least three times
the measured slower time, rounded to ten seconds with a sixty-second floor.
Keep all other variants available to CLI discovery.

- [x] **Step 5: Re-run tiers**

For each backend, run the TSVC domain Smoke, Deep, and Certification selections
that are supported by the available fixtures. Run hardware freshness in
Certification only when the ARM64 hardware manifest exists. Do not alter an
oracle to make this step green.

- [x] **Step 6: Document Phase 1 and the next plan**

Update the README task table, testing overview, and support matrix with the
accepted variants, exact backend results, known gaps, fixture requirements, and
the Phase 1 baseline's evidence. State explicitly that unaccepted variants
remain discovery-only. Link the next native-fix plan, or ARM64EC design
addendum, created from the ledger.

- [x] **Step 7: Review and commit**

Review `git diff`, verify no executable or fixture binary is tracked, inspect
both submodule status lines, and confirm every `fast` node is present in
`local-smoke.json`. Commit:

```text
docs: record TSVC E2E baseline
```

---

## Phase Boundary

This plan stops at reproducible harness acceptance and an evidence-backed gap
ledger. A separate native-fix plan implements confirmed G1/G2-style Qiling or
Unicorn defects one owner at a time. A separate ARM64EC design addendum and
plan is required before changing `HybridCoordinator`, because block-granular
execution can invalidate the certified exception-matrix boundary behavior.
