# ARM64EC Exception Recharacterization on MSVC 14.52

Date: 2026-11-22

Status: Approved design for sub-project 3 of 3, implemented on 2026-11-24.

## Goal

Re-characterize and validate the ARM64EC mixed-stack C++ exception domain on
MSVC 14.52, Windows SDK 10.0.28000.0 and the Build Tools 2026 VC145 runtime,
without changing the canonical fixtures produced by sub-project 2.

## Context

Sub-project 1 moved the workspace to Python 3.15 and Visual Studio Build Tools
2026. Sub-project 2 rebuilt the canonical Windows ARM64 and ARM64EC fixtures with
MSVC 14.52.37025, SDK 10.0.28000.0 and VC runtime 14.52.37029.0.

The `arm64ec_exceptions` domain remains pinned to the previous compiler and
runtime:

- `.vscode/build-windows-arm64ec-exception-probe.ps1`;
- `.vscode/build-windows-arm64ec-exception-lifetime.ps1`;
- `.vscode/build-windows-arm64ec-exception-matrix.ps1`;
- `Qiling/tests/test_windows_arm64ec_exceptions.py`;
- `Qiling/tests/test_windows_arm64ec_exception_matrix.py`;
- `Qiling/tests/support/windows_arm64ec_exceptions.py`.

The builders require MSVC 14.44.35207, and the test support code repeatedly
uses the Visual Studio 2022 VC143 `vcruntime140_1.dll` at version
14.44.35112 and SHA-256
`42b5f76f1f0ae03c93fc4c107adf83c5f14e86032474860032cfe672d0836546`.

The retained 14.44 evidence is a valid historical baseline, not a current
acceptance record. The existing private `RunId` output roots already give this
sub-project a safe way to rebuild and compare compiler output without touching
SP2's canonical fixture closures.

The governing behavioral design remains
[`2026-09-20-windows-arm64ec-mixed-exceptions-design.md`](2026-09-20-windows-arm64ec-mixed-exceptions-design.md).
The completed compound-matrix plan remains the source of the identity, case,
cache and 72-record acceptance contract:
[`2026-09-22-windows-arm64ec-compound-exception-matrix.md`](../plans/2026-09-22-windows-arm64ec-compound-exception-matrix.md).

## Decisions

| Topic | Decision |
| --- | --- |
| Approach | Re-characterize in phases: compile-only probe, lifetime slice, all 12 identities, cold/warm pairs, then the official 72 records. |
| Compiler baseline | MSVC 14.52.37025 from Build Tools 2026. The exception builders require this exact toolset because their measured facts are compiler-specific. |
| Windows SDK | 10.0.28000.0, discovered and validated by the existing builder helper. |
| VC runtime | The default 14.52.37025 ARM64 `Microsoft.VC145.CRT` redistributable reported by vswhere. `vcruntime140_1.dll` is the runtime file with version 14.52.37029.0 that x64-frame handler cases stage explicitly. |
| Canonical fixtures | SP2's canonical `build/guests/*` and ARM64 rootfs closures are read-only in SP3. |
| Measurements | 14.44 literals are replaced, not accepted alongside 14.52 facts. Measurements derive from real 14.52 build bytes and manifests. |
| Acceptance | Exact 12 identities x 3 cache modes x 2 backends = 72 official guest executions. No reduction, skip, `xfail`, timeout increase or cross-linkage substitution. |

## Verified facts

Checked on 2026-11-22.

**Builders**

- The probe, lifetime and matrix builders all call
  `Get-ValidatedToolsetDirectory` and then require exactly 14.44.35207.
- They use private output roots:
  - `build/windows-arm64ec-exception-characterization/<RunId>`;
  - `build/windows-arm64ec-exception-lifetime/<RunId>`;
  - `build/windows-arm64ec-exception-matrix/<RunId>`.
- Their source inputs are independent of canonical guest rebuild tasks.
- Their current Windows SDK default is 10.0.26100.0.

**14.52 probe spike**

A throwaway copy of the probe builder, shared builder and probe sources was run
outside the workspace with only the toolset and SDK pins changed:

- It compiled with MSVC 14.52.37025 and SDK 10.0.28000.0.
- It emitted the same `MD/Od/x64-exe-ec-dll` identity and compile-only mode.
- Both modules stayed raw AMD64 machine kind and had the same unwind row count.
- The imported DLL/symbol graph and the exported exception roles were
  unchanged.
- Existing role names such as `ql_probe_throw_from_ec`, `_CxxThrowException`,
  `__CxxFrameHandler4`, catch helpers and unwind maps remained present.
- Their RVAs moved. For example, the EC throw body's symbol and the x64 handler
  and catch-body symbols all changed. This is a re-characterization problem,
  not a blind version-string problem.

**Current test pins**

- `tests/support/windows_arm64ec_exceptions.py` contains 13 direct 14.44/VS2022
  pin hits, including repeated runtime path and SHA-256 constants and a
  `toolsetVersion` literal.
- `tests/test_windows_arm64ec_exceptions.py` contains 4 direct pin hits.
- `tests/test_windows_arm64ec_exception_matrix.py` contains 4 direct pin hits.
- The remainder of the port surface is measured exception data: RVAs,
  instruction bytes, selected-map ownership, handler/import roles, unwind
  rows, entry thunks and runtime DLL identities.

**Domain and tiers**

- The domain has no Smoke manifest entries.
- Deep selects every non-certification exception node.
- `TestExceptionMatrixCertification` is marked `certification` and contains the
  exact 24 semantic certification groups. The controller requires a prepared
  `QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_BUILD_ROOT` and publishes 3 cache-mode
  records for each of 12 identities per backend.

## Matrix contract

The identity key and directory order is `linkage/optimization/topology`:

```text
MT/Od/mixed-image
MT/Od/ec-exe-x64-dll
MT/Od/x64-exe-ec-dll
MT/O2/mixed-image
MT/O2/ec-exe-x64-dll
MT/O2/x64-exe-ec-dll
MD/Od/mixed-image
MD/Od/ec-exe-x64-dll
MD/Od/x64-exe-ec-dll
MD/O2/mixed-image
MD/O2/ec-exe-x64-dll
MD/O2/x64-exe-ec-dll
```

The cache modes are `uncached`, `cold` and `warm`.

The gate's official result set is:

$$
12\ \text{identities} \times 3\ \text{cache modes} \times 2\ \text{backends} = 72.
$$

Every identity has the same ten exception cases and the existing 184-event,
native-owner, register, initializer, audit, normal-exit and identity predicates.
The cold and warm modes remain a stage-once pair; warm reconstruction must not
rewrite cache bytes or mtime.

## Design

### Toolchain and runtime discovery

**Builders**

- Replace the exact 14.44 toolset check with an exact 14.52.37025 check.
- Replace the SDK default 10.0.26100.0 with 10.0.28000.0.
- Keep the builder's existing AST extraction, path containment, safe `RunId`,
  exclusive output, tool capture, source/tool/library hashing and failure
  manifest behavior.
- The builders continue to reject a missing or partial toolset before creating
  an output root.

**Exception test runtime helper**

Add one helper in `tests/support/windows_arm64ec_exceptions.py` with these
responsibilities:

1. Locate vswhere at
   `%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe` and run
   one query with `-products '*' -version '[18.0,)'`.
2. Read
   `VC\Auxiliary\Build\Microsoft.VCRedistVersion.default.txt` from each
   reported installation.
3. Resolve the highest validated ARM64
   `VC\Redist\MSVC\<version>\arm64\Microsoft.VC145.CRT` directory.
4. Resolve `vcruntime140_1.dll`, its file version and SHA-256.
5. Fail before any private destination is written if no complete identity is
   available.

An explicit test override is allowed for synthetic controls. Real certification
uses discovery, not a fixture-provided stand-in.

The 14.52 hash becomes the deliberate runtime pin for SP3. A future redist
change fails closed instead of silently changing certification evidence.

### Measured fact ownership

**Provenance fields**

These fields come directly from the new private build:

- toolset version, directory and executable hashes;
- Windows SDK version, headers, libraries and ABI support archive;
- sample/module hashes and selected views;
- compiler/linker/dumpbin commands and exits;
- runtime DLL path, file version and SHA-256.

Tests reject a record whose facts do not match the paths and bytes it names.

**Exception facts**

These remain exact and independently checked:

- exported context record fields and sizes;
- module/link-map role ownership;
- ARM64EC entry-thunk prefix and target;
- throw, catch and frame-handler code ranges;
- AMD64 and ARM64 unwind rows;
- selected ISA instruction bytes, mnemonics and nonvolatile-register use;
- x64-frame handler binding to `vcruntime140_1.dll`;
- import/copy/auxiliary thunk ownership;
- current image/IAT/exception registrations in every cache mode.

Where the assertion is consistency, derive the expected fact from the private
build manifest or by decoding the fixture bytes. Where the assertion defines a
certified 14.52 fact, preserve a literal generated from the new 14.52 record and
name the evidence that produced it.

No 14.44 value is kept as an accepted alternate.

### Recharacterization phases

**Phase 1: Compile-only probe**

- Port all builder and runtime provenance tests to 14.52.
- Build one fresh probe with the 14.52 toolset and SDK.
- Independently read `build.json` and the module bytes.
- Port the context, role, map, load-config and unwind tests to the 14.52 record.
- Compare the 14.52 record to the retained 14.44 record for a diagnostic diff;
  the old record is not used to satisfy a new test.

**Phase 2: Lifetime slice**

- Build one fresh lifetime sample on 14.52.
- Stage its private rootfs with the pinned UCRT, the rebuilt SP2 ARM64 runtime
  closure and explicit VC145 `vcruntime140_1.dll`.
- Revalidate constructor ownership, same exception-object identity, typed
  catch, rethrow and destruction/cleanup.
- Run on Release and Debug before expanding to the full matrix.

**Phase 3: Matrix build and uncached ownership**

- Run the matrix builder with `Topology All -RuntimeLibrary All -Optimization
  All` to create exactly 12 build descriptors.
- Reject missing, duplicate or extra identities and every path/hash drift.
- Characterize storage, copy, destruction and deallocation ownership for every
  identity before execution.
- Run all 12 uncached identities on Release and Debug.

**Phase 4: Cold and warm pairs**

- Run every identity as a stage-once cold/warm pair on each backend.
- Require cold saves and warm hits, unchanged cache bytes/mtime, reconstructed
  views, IAT and exception state, and freshly successful initializers.
- Keep the 24 backend identity pairs as diagnostics. They are not substituted
  for the official certification rows.

**Phase 5: Official certification**

- Prepare one validated 12-identity build and set
  `QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_BUILD_ROOT` to it.
- Run Certification on Release and then Debug.
- Each backend publishes exactly 36 records: 12 identities with `uncached`,
  `cold` and `warm` data.
- An aggregator independently rejects a missing backend half, duplicate key or
  UUID, stale source/build/runtime identity, nonzero actual child exit, extra
  row or mixed revision.
- The result is exactly 72 official rows and one evidence manifest binding them
  to the repository heads, build root, runtime root and tool identities.

### Failure handling

Classify every RED before changing code:

1. **Stale measurement.** A 14.52 tool, module or runtime moved an RVA, byte
   pattern, hash or version. Port the test to the generated 14.52 fact. Keep the
   assertion exact.
2. **Runtime provenance.** A path, version, hash, signature or override is
   wrong. Fix discovery or staging before touching emulator behavior.
3. **Emulator gap.** A real 14.52 guest reaches execution but Qiling or Unicorn
   lacks required behavior. Add a focused failing test in the nearest existing
   owner and make the smallest fix there. Re-run the test and the affected
   matrix identity.
4. **Unsupported compiler output.** A required role is absent or ambiguous in a
   14.52 build. Stop and report reduced evidence; do not synthesize a role,
   lower the matrix or substitute another linkage/topology.
5. **Anything else.** Stop when the cause cannot be placed in 1-4, or a fix
   would remove, skip or weaken a test.

A build failure never becomes a runtime acceptance result. An uncached or cache
pair never becomes an official certification row. A failed run is retained as
failed evidence, not relabeled or patched into the final set.

## Tests and gate

### Baseline tests

New or ported fast tests cover the VS/runtime discovery helper's behavior with a
fake Build Tools 2026 tree. The real installed-redist lookup is a `host_tool`
test because it starts PowerShell/vswhere.

Contract tests reject `2022`, `14.44`, `35207`, `35112`, `VC143`, `Community`
and `Visual Studio 17` in:

- the three exception builders;
- `tests/test_windows_arm64ec_exceptions.py`;
- `tests/test_windows_arm64ec_exception_matrix.py`;
- `tests/support/windows_arm64ec_exceptions.py`.

The historical plans and specs under `docs/superpowers/` are excluded.

### Tooling gate

On both Release and Debug:

- builder/wrapper rejection tests;
- probe reader/provenance tests;
- lifetime ownership/negative controls;
- matrix build, ownership and result-contract tests;
- shared Windows runtime staging and cache contract tests affected by changed
  discovery or expected identities.

### Domain gate

- **Deep** `arm64ec_exceptions` on Release and Debug.
- **Certification** `arm64ec_exceptions` on Release and Debug, with one
  validated 12-identity build root and exactly 72 official rows.
- **Smoke `core`** and **Deep `core`** on Release and Debug after the
  retired-name contract expands.

The two existing `test_wchar` `xfail(run=False, strict=True)` markers are the
only pre-existing non-passes in `core`; they stay, by the earlier user ruling.

### Evidence verification

The controller reads every `combined.json` and `windows/lane.json`. A passing
console line alone is not a receipt.

The final evidence manifest records:

- parent, Qiling and Unicorn heads;
- the exact 14.52 toolset and SDK;
- the VC145 `vcruntime140_1.dll` path, file version and SHA-256;
- the retained UCRT identity;
- every matrix build descriptor and hash;
- exactly 72 result keys with child/outer exits, UUIDs and evidence hashes;
- source-fence results showing that SP2 canonical fixtures and the retained 14.44
  evidence were unchanged.

## Documentation

Update:

- `README.md`'s support section;
- `docs/windows-x64-arm64-support-matrix.md`'s mixed-stack C++ exception row;
- this spec's Amendments during execution.

The retained 14.44 archive stays as a reference. The 2026-09 characterization
records and plans stay unchanged. The new documents state that the exception
support claim is specific to MSVC 14.52.37025 / SDK 10.0.28000.0 / VC runtime
14.52.37029.0, not an arbitrary VC runtime compatibility claim.

## Out of scope

- Rebuilding the canonical SP2 guest/rootfs fixtures.
- Changing the exception case semantics, ten-case matrix, CPU model, timeouts,
  cache formats or C++ compile modes.
- Historical specs and plans under `docs/superpowers/`.
- ARM64EC behavior outside this C++ exception slice, arbitrary applications,
  general threading, GUI/managed code, drivers, or unhandled SEH parity.
- The paused ARM64EC runtime sample-set plan and TSVC work; they resume after
  SP3 is complete.

## Stop conditions

Stop and ask the user when:

- vswhere reports no complete Build Tools 2026 ARM64 toolchain or no validated
  VC145 `vcruntime140_1.dll`;
- the 14.52 compiler output lacks a required throw, handler, entry-thunk or
  unwind role;
- any canonical SP2 fixture or retained 14.44 evidence changes;
- a test can pass only by removing, skipping or weakening it;
- an emulator change needs a broader design than a focused owner fix;
- the matrix cannot produce exactly 12 identities or exactly 72 official rows;
- a tool/runtime identity changes during an official run;
- the compiler or runtime failure is not a stale measurement, provenance
  problem or focused emulator gap.

## Rollback

There is no canonical-fixture rollback in SP3. Every build and run uses a fresh
private `RunId`; a failed root is retained as evidence. Stop the run, record the
failure and use a different private root for the next attempt.

## Amendments

### 2026-11-22 to 2026-11-24, during execution

Every Qiling change below is test, test-support or test-harness code under
`Qiling/tests/`. No Qiling production code under `qiling/` and no Unicorn source
changed, and no emulator or runtime fix was needed. Evidence directories are
under `build/test-runs/qiling/`; the private SDD workspace is
`.superpowers/sdd/2026-11-22-arm64ec-exception-recharacterization/`.

- **Direct pins and the runtime helper.** The probe, lifetime and matrix
  builders require toolset `14.52.37025` and SDK `10.0.28000.0` (parent
  `33adf77`). The support module adds `EXCEPTION_TOOLSET_VERSION`,
  `EXCEPTION_WINDOWS_SDK_VERSION`, `EXCEPTION_VC_RUNTIME_VERSION`,
  `EXCEPTION_VCRUNTIME140_1_SIZE` (53600) and `EXCEPTION_VCRUNTIME140_1_SHA256`,
  and one helper,
  `discover_exception_vcruntime140_1(*, runtime_directory=None, installations=None, environment=None)`.
  It returns `installation`, `directory`, `path`, `file_version`, `size` and
  `sha256` for the `Microsoft.VC145.CRT` `vcruntime140_1.dll`. It runs vswhere
  once, or not at all when a runtime directory or an installation list is
  given. Every direct 14.44, VS2022 and VC143 literal in the three SP3 test
  files now goes through the helper or the constants (Qiling `b66e2bbf`;
  `TestArm64ECExceptionToolchain`, RED `Release-51142f15`).
- **Retired-name contract.** The shared vswhere contract also reads the three
  exception builders and the three SP3 test files. Its retired list gained
  `35207` and `35112` (Qiling `9eb428f8`). A seeded literal passed the old list
  in `Release-1d0e6d58` and failed the new one in `Release-d595fc89`; GREEN
  `Release-8d6df808` and `Debug-4975f785`.
- **Chained AMD64 unwind records.** The 14.52 x64 CRT emits chained AMD64
  runtime functions, which the probe and lifetime readers rejected. By user
  ruling, Task 1 extended the reader test-first. A chained record now carries
  `chained: {begin, end, unwind}` for its immediate target, and the flags,
  alignment, extent, cycles and table membership of every hop are checked
  (Qiling `b66e2bbf`; `TestArm64ECExceptionChainedAmd64Unwind`, 19 nodes, RED
  `Release-a2f250e3`, GREEN `Release-81c56702`). With the toolchain tests,
  `Release-2c8325e0` and `Debug-b72a6c90` passed 33/33. In both real 14.52
  images every chained record is a one-hop fragment of the CRT's
  `__isa_available_init`. No exception role is chained, so no ultimate-owner
  resolver was added.
- **Probe and lifetime facts.** No probe or lifetime assertion needed porting,
  because those tests derive RVAs, extents, unwind words, entry-thunk prefixes,
  owners and imports from the fresh build. Against the retained 14.44 records:
  - the probe EC throw body moved from `0x5488` to `0x5490` (56 to 48 bytes),
    its entry thunk from `0x7400` to `0x7840`, its exit thunk from `0x73c0` to
    `0x77f8`, and the x64 catch handler from `0x21d4` to `0x240a`;
  - the lifetime EC roles moved by `+0x8` to `+0x20` with the same lengths, its
    entry thunk from `0x7e98` to `0x8300`, the export fast-forward from
    `0xa000` to `0xb000`, the payload `ThrowInfo` from `0xd3d8` to `0xe750`,
    and the x64 catches from `0x2758`/`0x284b` to `0x29d8`/`0x2acb`;
  - the 14.52 x64 CRT no longer imports five kernel32 functions or `memset`,
    and the EC CRT imports `IsProcessorFeaturePresent`.

  The private roots are `sp3-probe-1452-20261122-145207` and
  `sp3-lifetime-1452-20261122-145207` (Qiling `97652768`).
- **Lifetime exit status.** The new real guest node
  `test_exception_lifetime_real_uncached_on_vc145` checks the lifetime result's
  top-level `exit_code`, because lifetime results have no `post_run_state`.
  This is a user ruling; the plan was amended in parent `8a4ee1a` (RED
  `Release-54b6bd6c`; GREEN `Release-fe149fe9` and `Debug-a5235f19`, 275 nodes
  each).
- **Matrix byte shapes.** The 14.52 matrix build (root
  `sp3-matrix-1452-20261123-095222`, 457 files) changed five shapes that the
  readers check exactly. All five were ported (Qiling `17e6ba81`; RED
  `Release-964ee5ce`, 110 of 175 failed; GREEN `Release-27ce5399` and
  `Debug-3d8a5f63`):
  - the O2 x64 record writer folds the 24-byte log header into its slot
    pointer (`shl rcx,5; or rcx,0x18; add rcx,r10`), so five stores use
    offsets `0`, `4`, `8`, `0x10` and `0x18` from `rcx`, and the count goes to
    `[r10+0x10]`;
  - the O2 ARM64EC writer does the same with `lsl` and `orr`, and stores the
    count with `stlr w9,[x8]`;
  - the O2 ARM64EC `main` builds the marker as
    `mov w8,#0x514d0000; movk w8,#0x5254`;
  - the x64 `__GSHandlerCheck_EH4` (40 instructions) makes one call to
    `__GSHandlerCheckCommon` and reaches `__CxxFrameHandler4` by a tail
    `jmp rel32`;
  - the ARM64EC `#__GSHandlerCheck_EH4` (45 instructions) loads the FH4
    address with `adrp`/`add x11` and reaches it by the PAC-checked tail
    `autibsp; eor x12,x30,x11; xpaclri; eor x12,x12,x30; br x12`.

  The wrapper's `callPC` now names the tail transfer. Twelve controls confirm
  that the ported readers reject every 14.44 shape. Two mutation baselines now
  come from the build: the x64 tail opcode `0xE9`, and the `add x11` immediate
  from the x64 getter RVA.
- **PAC-checked tails at runtime.** The GS/EH4 wrapper is bound only as the
  language handler of the Od checkpoint `ql_matrix_x64_run_all`, whose only
  catch is a failure net. Passing guests therefore never execute its tail: 0 of
  64 recorded `RtlLookupFunctionEntry` control PCs fall in `run_all`. The
  identical PAC-checked tail runs in every mixed-image exit thunk, and
  `PACIBSP`/`AUTIBSP` run as Cortex-A72 hint no-ops. A direct A72 probe of the
  tail bytes lands at `x11` with `LR` intact on both backends.
- **Cache pairs and input guards.**
  `TestExceptionMatrixCacheGuest::test_all_identities_cold_and_warm` runs
  every identity as a stage-once cold/warm pair (12 nodes, Qiling `2910a14b`;
  `Release-0bb5872a` and `Debug-0454583d`; uncached `Release-ede2aa83` and
  `Debug-40db83e5`). One uncached Debug run, `Debug-de1d9133`, failed only
  because VS Code re-saved open files with identical content. That moved the
  mtime of two builders inside the matrix children's exact source fence. The
  fence stayed exact. Every later gate held read-only handles on the
  children's inputs: 483 paths, or the 1224 frozen inputs in the official run.
- **Sampler PID reuse.** `ProcessTreeSampler._sample_once` tracked a newly
  enumerated descendant without checking that its handle still named it. A
  recycled PID then failed one Deep node with "child process ID ... was
  reused" (`Debug-21df748d`). The sampler now tracks a descendant only when
  its handle's creation time matches (Qiling `90dc4fc3`;
  `test_process_sampler_skips_descendant_whose_pid_no_longer_names_it`, RED
  `Release-5eaea149`, GREEN `Release-daac191d` and `Debug-66c1fa40`).
- **Lane Job membership.** The lane's psutil process-tree walk follows stale
  parent PIDs. In the first official attempt it reported a foreign OneDrive
  process as a lane descendant, and `windows_job._discover_members` adopted
  it. The heavy phase then ended `killed: unclassified-native-member` after all
  1018 nodes had passed (`Release-221fb9a9`, root
  `sp3-official-1452-20261123-171128`, retained as void evidence). Discovery
  now skips a PID that the Job does not list, that has no retained identity,
  and that fails `IsProcessInJob` (Qiling `a9c54ec7`;
  `test_job_member_discovery_skips_a_process_tree_pid_outside_the_job`, RED
  `Release-3ee79e09`, GREEN `Release-8f679d26`; Deep core `Release-9bd2d2fa`
  and `Debug-5679a20a`).
- **Certification selection and verification.** By user ruling, the
  Certification tier selects the whole domain: 1018 nodes, which are the 994
  Deep nodes plus the 24 semantic certification groups, with 36 official rows
  per backend. The certification nodes publish rows through the test module's
  `write_exception_matrix_result`, which binds `source_sha256` to the test
  module. Backend verification and aggregation therefore use that module's
  `verify_exception_matrix_backend_results` and
  `load_exception_matrix_results`; the support module's copies reject the rows
  as "a different matrix source". The plan was amended in parent `58c70c5`.
- **Official 72-row result.** The accepted run used build root
  `build/windows-arm64ec-exception-matrix/sp3-official-1452-20261123-183444`
  and evidence root `official/sp3-official-1452-20261123-183444/` in the SDD
  workspace. `Release-d2dc0d88` and `Debug-dbe69d06` each passed 1018 nodes
  and published 36 rows. `Release-verified.json` and `Debug-verified.json` read
  back 36 rows each. `evidence/official-summary.json` (SHA-256
  `cde3b3ada0b072761e43cb12c1036736a59f41ac983b9e56c8db53719daba87e`) accepts
  72/72 with 72 unique keys and process UUIDs. The 1224 frozen inputs had 0
  changed, added or removed files after each backend and after aggregation.
- **Final gate.** At Qiling `a9c54ec7`, with
  `QL_WINDOWS_ARM64EC_EXCEPTION_MATRIX_BUILD_ROOT` naming that official build
  root (the Deep matrix nodes read it too) and read-only handles on its 483
  child inputs:
  - Deep `arm64ec_exceptions` passed 994/994 in `Release-13ed5331` and
    `Debug-e0c03957`;
  - Smoke `core` ran 606 nodes in `Release-0ced3939` and `Debug-315b3d2f`: 604
    passed and only the two `test_wchar` nodes were skipped;
  - Deep `core` ran 830 nodes in `Release-14b662f5` and `Debug-bb5701e5`: 828
    passed and the same two were skipped.

  The 3614 files of the source fence, which include SP2's canonical ARM64EC
  fixtures and the retained 14.44 evidence, had 0 changed, added or removed
  files.
