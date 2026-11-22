# ARM64EC Exception Recharacterization on MSVC 14.52

Date: 2026-11-22

Status: Approved design for sub-project 3 of 3. Nothing is implemented yet.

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

None at design time.
