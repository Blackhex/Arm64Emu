# Windows ARM64EC Exception Characterization Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task. The user approved execution on the existing master checkouts with reviewed per-task commits and FILE-READ-ONLY delegate-authored patches relayed by the controller.

**Goal:** Produce trustworthy compile-only SDK context and exception topology facts for the first `/MD` `/Od` x64-EXE-to-EC-DLL slice, without enabling exception policy or executing a guest.

**Architecture:** Add a small independent probe reader/test module and isolated compiler wrapper. Reuse existing selected-PE parsing and bounded tool execution. Compiled facts drive the next mixed-unwind implementation plan; this checkpoint does not reduce the approved 12-identity/72-execution Stage 3 obligation.

**Tech Stack:** Existing Python 3.13/unittest/pefile, PowerShell 7, MSVC 14.44.35207, Windows SDK 10.0.26100.0, Qiling selected-image parser and local Release/Debug Unicorn bindings.

## Status (2026-09-20)

- Complete and reviewed: Task 1 Qiling `549c8c50`, Task 2 Qiling `dc639bc7`, Task 3 baseline `523cd305` and entry-prefix correction `92b3265a75e82445cc1011284434737cb5c1532b`; wrapper parent commit `a9c22a50`.
- Final checkpoint coverage is compile-only: 42 characterization-module tests plus 2 existing policy-off controls, for 44 tests per backend. Actual results were Release `63.790s` and Debug `64.267s`, with actual exit `0` and no skips.
- The current retained run is `build/windows-arm64ec-exception-characterization/20260920T1117518636274Z-entry-prefix-fixed`; `characterization.json` SHA-256 is `17a1e584a9b197767debae5b439463f3362245c062d57a6eb516025dd375a9b1`. The earlier `20260920T0927203231976Z-md-od` run and its `c630e8eb8df9b2de3a0e6f21932d2d434b7868436c677022e759bbd0bba0eac9` record are preserved but superseded for entry-thunk conclusions.
- Before/after fences verified 10516 canonical/source fingerprints around the final gates and 43 existing outputs through publication. These are measured fences, not continuous read-sharing locks.
- No runtime guest execution, profile enablement, Stage 3 completion or full mixed-exception parity is claimed. Required unwind roles were cross-checked; helper slots and additional unwind entries remain observations. The public record retains the log-origin hash limitation.
- After the broad review, an ABI check found that absent optional entry metadata did not imply an absent native thunk. The corrected reader decodes the pre-function relative pointer and cross-checks the entry thunk as a fifth required role. One scoped correction and scoped re-review passed; the broad review was not repeated.
- The next native-unwind implementation slice follows the approved architecture automatically; the full 12 identities / 72 runtime executions remain mandatory.

## Global Constraints

- The [approved Stage 3 specification](../specs/2026-09-20-windows-arm64ec-mixed-exceptions-design.md) governs the work.
- No host-native execution of the produced guests, guest emulation, runtime profile enablement, DLL acquisition, canonical rootfs setup or old fixture rebuild in this plan.
- Preserve Stage 1/2 source fixtures, generated canonical guests, all six hives, manifests and runtime pins byte-for-byte and by exact modification time.
- Output only beneath a fresh `build/windows-arm64ec-exception-characterization/<run-id>` directory; reject reuse or unsafe run IDs before writes.
- Do not invoke or dot-source the shared builder's script body. Extract only named existing helper definitions with the PowerShell AST, requiring one match per helper.
- Keep `.vscode/tasks.json`, existing sample sets and existing runtime profiles unchanged.
- Real `SelectedImage` ranges use the existing parser's representation and half-open bounds. Its redirections are tuples, not a dictionary API. Do not invent parser fields.
- Code-range bounds, map-symbol spans, entry-thunk ranges and actual unwind-function extents are different facts. Never report a whole ISA range as a function extent.
- Compile-time context constants are observations, not proof of runtime restoration or exception-object ownership. Missing macros are explicit diagnostics, not accepted all-ones values.
- Every Python entry point is main-guarded for Windows spawn. Every tool invocation retains its real exit status, argument vector and complete bounded output.
- No new branches, worktrees, push, merge or unrelated cleanup. Production/test authorship remains delegated; controller applies exact patches and runs validation.

## Files And Interfaces

Create:

- `Qiling/tests/test_windows_arm64ec_exceptions.py`: pure record decoder, read-only PE/provenance reader and characterization tests. It is not added to runtime acceptance tasks yet.
- `Qiling/examples/src/windows/arm64ec/exception_probe.h`: shared payload and import/export declaration.
- `Qiling/examples/src/windows/arm64ec/exception_probe_ec.cpp`: readonly SDK facts and a noinline EC throw export with normal CRT linkage.
- `Qiling/examples/src/windows/arm64ec/exception_probe_x64.cpp`: x64 main and a noinline typed-catch function importing the EC throw export.
- `.vscode/build-windows-arm64ec-exception-probe.ps1`: isolated compile/link/inspection wrapper; no existing builder recipe changes.

Proposed Python interfaces, all defined by this plan:

```python
def decode_context_facts(payload: bytes) -> dict:
    """Decode the exact 20-word little-endian schema below; reject malformed data."""

def read_context_facts(module_path: Path) -> dict:
    """Read the unique readonly data export through select_image_view; always close it."""

def read_exception_probe(run_directory: Path) -> dict:
    """Independently verify the two-module build and return context/role/provenance facts."""
```

The wrapper interface is:

```powershell
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$RunId,
    [string]$VisualStudioRoot,
    [string]$WindowsSdkVersion = '10.0.26100.0'
)
```

It writes `build.json`, `sample.exe`, `ecpeer.dll`, both maps/PDBs/objects,
the peer import library and separate compile/link/dumpbin logs. `build.json`
has schema1, identity `MD/Od/x64-exe-ec-dll`, mode `compile-only`, toolset/SDK,
source/tool/library SHA256 records, exact commands and process exits, and output
SHA256 records. Its module entries contain raw headers, imports, exports,
map symbols with object/archive ownership and captured load-config/unwind facts.
These producer records must be checked independently by the Python reader.

## Context Record Schema

The unique exported symbol is `ql_ec_context_facts`, a readonly array of exactly
20 little-endian uint32 words. The declaration is `extern "C" __declspec(dllexport)`.

| Word | Meaning |
| --- | --- |
| 0,1,2 | Magic `0x514c4558`, schema1, word count20 |
| 3,4 | `sizeof(ARM64EC_NT_CONTEXT)`, `alignof(ARM64EC_NT_CONTEXT)` |
| 5..9 | `offsetof` X8, Sp, Pc, Lr and V in ARM64EC_NT_CONTEXT |
| 10 | Presence mask for the six macros in words11..16; only low six bits allowed |
| 11..16 | CONTEXT_AMD64, CONTEXT_CONTROL, CONTEXT_INTEGER, CONTEXT_FLOATING_POINT, CONTEXT_XSTATE, CONTEXT_UNWOUND_TO_CALL |
| 17 | Actual `_M_ARM64EC` value, or zero if absent |
| 18,19 | `sizeof(CONTEXT)`, `offsetof(ARM64EC_NT_CONTEXT, ContextFlags)` |

Each absent macro has a clear presence bit and zero value. Report its name in
`missing_macros`; do not pretend a macro exists or treat absence as runtime
support. Existing compiled foundation assertions establish size0x4d0 and
offsets0x78/0x98/0xf8/0x120/0x1a0 as independently expected layout values.
The new probe checks these again against the current SDK, and checks the x64
compatible `CONTEXT` size. Context flag values are read, not guessed.

## Test Commands

Run Python tests from `Qiling/tests`, restoring the caller's environment/cwd:

```powershell
$workspace = 'C:/Projekty/Arm64Emu'
$env:ARM64EMU_WORKSPACE = $workspace
$env:PYTHONPATH = "$workspace/Unicorn/bindings/python"
$env:LIBUNICORN_PATH = "$workspace/build/Release"
Push-Location "$workspace/Qiling/tests"
try {
    & "$workspace/.venv/Scripts/python.exe" -m unittest -v test_windows_arm64ec_exceptions
    if ($LASTEXITCODE -ne 0) { throw 'Characterization tests failed' }
} finally { Pop-Location }
```

Repeat focused test selections with `LIBUNICORN_PATH=build/Debug`; verify actual
imports/DLL identity. Tests may compile in private directories but never execute
the resulting PE modules. Existing installed dependencies suffice.

## Task 1: Decode And Read The SDK Context Record

**Files:** new `Qiling/tests/test_windows_arm64ec_exceptions.py`.

**Produces:** `decode_context_facts` and `read_context_facts`, with unit coverage
in `Arm64ECExceptionContextFactsTests`. No compiler invocation yet.

- [x] **Step 1: Add decoder contract tests before implementation.** Use a
  packed literal record and corrupt one field at a time. The tests must check
  wrong size, magic, schema, count, unknown presence bits, invalid offsets,
  and contradictory absent-macro/nonzero-value pairs.

```python
words = [0x514c4558, 1, 20, 0x4d0, 16, 0x78, 0x98, 0xf8, 0x120, 0x1a0,
         0x3f, 0x100000, 0x100001, 0x100002, 0x100008, 0x100040, 0x20000000,
         1, 0x4d0, 0x30]
payload = struct.pack('<20I', *words)
facts = decode_context_facts(payload)
self.assertEqual(facts['size'], 0x4d0)
self.assertEqual(facts['offsets'], dict(X8=0x78, Sp=0x98, Pc=0xf8, Lr=0x120, V=0x1a0, ContextFlags=0x30))
with self.assertRaises(ValueError):
    decode_context_facts(payload[:-1])
```

- [x] **Step 2: Run `Arm64ECExceptionContextFactsTests` and retain RED evidence.**
  Distinguish initial missing-API errors from subsequent behavioral rejection tests.
- [x] **Step 3: Implement strict decoding.** Require bytes-like input of80bytes,
  unpack `<20I`, validate the header, alignment and bounded field extents, and
  return `size`, `alignment`, `offsets`, `flags`, `missing_macros`,
  `compiler_arm64ec` and `sizeof_context`. Do not equate size/range validity
  with support for arbitrary context groups.
- [x] **Step 4: Add and test the read-only PE wrapper.** Use the real
  `select_image_view(str(path))` API and its `SelectedImage.pe`; locate exactly
  one non-forwarded `ql_ec_context_facts` export, require all80bytes inside one
  initialized readonly non-executable section and a complete `get_data` result.
  Reject a code export, duplicate/forwarded export, truncation and writable data.
  Always close the selected image in `finally`, including decoder failures.
- [x] **Step 5: Run the full new class on Release and Debug, then task review.**
  Use existing PE test helpers where their contracts fit; do not shadow an
  invented selected-view implementation in the tests.
- [x] **Step 6: Commit only the new Qiling test module after approval.**

```powershell
git -C Qiling add -- tests/test_windows_arm64ec_exceptions.py
git -C Qiling commit -m 'test: add strict ARM64EC exception context characterization'
```

## Task 2: Compile The Isolated Two-Module Probe

**Files:** the three probe sources and PowerShell wrapper above; extend the
new test module with `Arm64ECExceptionProbeBuildTests`.

**Consumes:** Task1 reader; actual builder helpers `Test-VersionDirectory`,
`Get-ValidatedToolsetDirectory`, `Get-ValidatedWindowsSdk`, `Assert-File`,
`Assert-Directory`, `Get-FileSha256`, `Get-NormalizedPath`,
`Get-Arm64ECAbiSupportArchive`, `Get-Arm64ECHeaderFacts`,
`Get-Arm64ECMapSymbols`, `Get-Arm64ECModuleFacts`, and `Invoke-Arm64ECCapturedTool`.
Extract their existing function definitions only; include dependencies explicitly.
Inspect captured tool return fields rather than inventing them.

- [x] **Step 1: Add wrapper rejection tests.** Unsafe/duplicate run IDs,
  nonexistent toolchain and unsupported SDK selection must fail before output
  mutation. Use a temporary workspace copy of the wrapper/sources, not canonical
  fixture paths. Assert no guest execution command is present in the emitted
  operation graph; actual tool process statuses remain mandatory.
- [x] **Step 2: Add minimal real sources.** A shared `QlExceptionProbePayload`
  contains a uint64 cookie. Declare `ql_probe_throw_from_ec` as `dllimport` in
  the x64 driver and `dllexport` under `QL_EXCEPTION_PROBE_DLL` in the EC source.
  The EC file exports the context array and a noinline typed throw. The x64
  file has a noinline typed catch and `main` using normal CRT startup.

```cpp
extern "C" __declspec(dllexport) __declspec(noinline)
void ql_probe_throw_from_ec(unsigned long long cookie) {
    throw QlExceptionProbePayload{cookie};
}
```

  The driver calls the imported function inside `try`, catches
  `const QlExceptionProbePayload&`, checks the cookie and returns0 for a match,
  nonzero otherwise. Its executable is never run in this plan. Populate every
  context word with `sizeof`, `alignof`, `offsetof` or the actual macro; compute
  presence bits with preprocessor branches. No fake CHPE/PE header fields in C.
- [x] **Step 3: Implement bounded compilation.** Discover/validate the existing
  14.44.35207 toolset and10.0.26100.0 SDK, and hash exact executables/libraries.
  Compile C++ with `/nologo /MD /EHsc /GR /Od /Zi /c`, plus `/arm64EC` only on
  the ARM64EC compiler. Link EC DLL first, then x64 EXE through its import
  library, with normal CRT startup, `/INCREMENTAL:NO`, maps and debug records.
  Do not use `/NODEFAULTLIB`, custom CRT substitutes or a freestanding entry.
  Reuse the existing runtime library-search ordering and verify actual archive
  ownership; do not accidentally link plain ARM64 runtime bodies into EC code.

```powershell
$result = Invoke-Arm64ECCapturedTool -FilePath $compiler `
    -Arguments $compileArguments -WorkingDirectory $outputDirectory `
    -TimeoutMilliseconds 60000 -MaximumCharacters 4194304
```

  Drain both streams, record actual statuses and fail on nonzero/timeout/output
  overflow. Save/restore CL, _CL_, LINK, _LINK_, INCLUDE, LIB, LIBPATH and PATH.
  Every output directory and build record is created exclusively.
- [x] **Step 4: Inspect, do not execute.** Capture `/headers /imports /exports`,
  `/loadconfig`, unwind information and link-map object/archive ownership through
  bounded dumpbin invocations. Record source/tool/library/output hashes and exact
  command vectors in build.json. Keep complete logs for independent readback.
- [x] **Step 5: Run compile-only build tests, then task review.** Confirm the
  x64 EXE imports the EC peer and its own throw function is an EC DLL export,
  not a vcruntime import. Observe the toolchain's actual exception helper names
  instead of prescribing a particular CxxFrameHandler version.
- [x] **Step 6: Commit only the reviewed new sources/test module and wrapper
  in their owning repositories.** Keep the parent Qiling gitlink deferred until
  this characterization checkpoint is verified as a whole.

## Task 3: Validate Provenance And Close The Checkpoint

**Files:** extend only the new test module and private characterization evidence.

**Produces:** `read_exception_probe(run_directory)` and a verified schema1
`characterization.json` in that run directory, with explicit compile-only status.

- [x] **Step 1: Add negative record tests.** Mutate copied output bytes, hashes,
  machine kind, imported peer name and context export size; require rejection.
  Verify missing logs/owners and path escape are errors. Do not mutate canonical
  outputs or vendor DLLs.
- [x] **Step 2: Independently read both PEs.** The x64 EXE must be rawAMD64
  selected x64. The EC DLL must be rawAMD64 with validated hybrid metadata and
  selected ARM64EC, not ordinary ARM64. Use current parser structures and
  half-open ranges. Data exports have no ISA instruction range. If FFS exists,
  distinguish it from the A64 entry thunk and final throw body. Validate actual
  entry metadata and body ownership; keep map-symbol spans separate from the
  actual runtime-function extents supplied by unwind records.
- [x] **Step 3: Verify SDK facts and role evidence.** Check the compiled size/
  offsets against the independent values above. Report macro presence/values,
  thunk/helper symbols, selected ISA ranges, unwind entries and linked archive
  owners. State explicitly that compile-time ownership is not proof of runtime
  allocation, copy, destruction or deallocation behavior.
- [x] **Step 4: Run the new module on both backends and existing policy-off
  controls.** Include the current
  `HybridRuntimePolicyTests.test_an_absent_profile_leaves_the_runtime_policy_disabled`
  and `test_unsupported_policy_settings_are_rejected_before_any_resource_exists`
  selectors after confirming their exact names locally. Do not enable exceptions
  or silently broaden these controls to unrelated suites.
- [x] **Step 5: Run one real isolated compile/inspection with complete before/
  after canonical source-input fingerprints.** Require source DLL/EXE/hive/build
  path sets, SHA256, sizes and exact modification times unchanged. No canonical
  build/setup dependency is invoked to perform this verification.
- [x] **Step 6: Review and commit the characterization checkpoint.** Preserve
  all diagnostics, real tool exits and raw facts. Do not label compile-only
  tests as guest execution or mixed exception support.

## Next Plan Entry Conditions

Once this checkpoint passes, use its concrete SDK constants, helper symbols,
thunk/unwind records and ownership observations to write the first native
mixed-unwind vertical-slice plan. Continue within the already approved
architecture and full matrix without asking a routine continuation question.
If a required ABI or ownership assumption fails, stop with the reduced evidence
for a design amendment; never silently drop `/MT` or a topology.

The next implementation must still prove real guest dispatch, unwind, typed
catch, same exception-object identity and cleanup for the first `/MD /Od`
topology, then all12 identities/72 executions and retained compatibility gates.
This plan's completion is characterization only, not feature completion.