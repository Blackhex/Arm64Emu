# Windows ARM64 Native C++ Runtime and Exceptions

Date: 2026-09-11

Status (2026-09-12): Dual-linkage implementation, both-backend acceptance and independent whole-change review are complete and approved.

## Goal

Run native MSVC ARM64 C++ console programs on the Windows x64 host through
the existing Qiling/Unicorn stack. Verify both core C++ runtime/type features
and standard C++ exception recovery in both `/MT` and `/MD` builds, using
real C++ runtime and Windows exception code on Cortex-A72.

This is one milestone with two ordered, mandatory acceptance gates:

1. Core C++ output, allocation, object lifetime, virtual dispatch, and RTTI.
2. Standard C++ throw/catch, cross-function unwinding, rethrow, and RAII cleanup.

Both gates must pass for each linkage. Passing only the core gate or only one
linkage does not complete this milestone. Success must be demonstrated
uncached, cold-cache, and warm-cache on both local Release and Debug backends.
Existing C and x64 coverage must remain intact.

## Fixed Scope

- Keep the Windows x64 host and Cortex-A72 guest CPU. No ARM64_MAX workaround.
- Build each required native AA64 PE32+ sample with both MSVC `/MT` and `/MD`,
  using `/EHsc /GR /arch:armv8.0` for each build. Use the same source and
  semantic assertions for both linkages, not separate emulator implementations.
- Use normal compiler/linker CRT startup and normal termination. Do not use
  `/ENTRY`, `/NODEFAULTLIB`, substituted entry points, or disabled security
  checks to bypass runtime requirements.
- Use genuine Windows 11 system DLLs and compatible native ARM64 MSVC runtime
  DLLs. Do not substitute a Windows 10 runtime to evade an ISA requirement.
- Execute C++ library operations, RTTI, language handlers, and destructor
  bodies as guest code, not Python implementations that reproduce results.
- Prefer the native Windows exception dispatch/unwind machinery, as the x64
  implementation does. Emulate required OS boundaries through shared hooks.
- Preserve the existing Windows loader, scalar ABI, native-runtime policy,
  cache, thread/context abstractions, and strict ARM64 diagnostics.
- Keep C++ build outputs, profiles, fixtures, and writable runtime state
  separate from both existing C fixtures.

Out of scope: software SEH using `RaiseException` with `__try`/`__except`,
filtered/unfiltered unhandled-exception parity, `/EHa` asynchronous exceptions,
general multithreaded applications, exhaustive STL coverage, debug CRT linkage
(`/MTd` and `/MDd`), GUI/driver/kernel execution, ARM64EC guest images, alternate-view
transformation, and arbitrary Windows application compatibility.

The runtime may internally use Windows exception mechanisms for `/EHsc`.
Excluding a separate SEH workload does not permit bypassing the mechanisms
needed for the selected C++ exceptions.

## Baseline and Existing Evidence

| Component | Revision or evidence |
| --- | --- |
| Parent | `63ad216620855fabcd5403249873bc769365a4d2` |
| Qiling | `45e1246f9a8a527c8d3fe45291434381dfdfcc59` |
| Unicorn | `7c5db94191defc1e04a4f66f4eb1220903cba837` |
| Existing dynamic C tests | 50 passes on each backend |
| Existing static Windows ARM64 selection | 115 passes on each backend |
| Existing x64 selection | 26 passes and two existing wchar skips on each backend |

The completed C `/MD` milestone verifies real native formatting, required
CRT initialization, normal exit, and all three cache modes. It does not
establish C++ library or exception compatibility. Existing C `/MT` support
also remains implemented, but its coverage does not verify the statically
linked C++ library, RTTI, or exception helpers. This milestone adds that
coverage alongside dynamic C++ runtime coverage.

The existing x64 C++ suite covers `std::cout`, `typeid`, `dynamic_cast`, virtual
methods, and virtual destruction. Its caught-exception sample checks typed
and nested catches, but does not establish rethrow identity or exact RAII
cleanup order. Its SEH and unhandled-exception cases are separate tests and
remain outside the new ARM64 workload selection.

The shared Windows hooks already delegate much x64 exception processing to
native DLL routines. ARM64 `RtlVirtualUnwind` explicitly raises
not-implemented. Removing that rejection alone is not evidence of correct
unwinding; native metadata handling, context restoration, handler execution,
and guest control flow must all pass the new gates.

## Approaches Considered

1. **Native-first, selected.** Reuse real MSVC C++ runtime code linked into
  the executable or runtime DLLs, together with native Windows exception
  routines. Fix demonstrated loader, state, ABI, or OS
   boundary defects in their existing owners. This follows the shared x64
   direction and avoids reproducing the C++ ABI in Python, but native DLL
   paths and their platform dependencies still need verification.
2. **Qiling-managed ARM64 unwinder.** Keep C++ library code native while
   implementing unwind decoding and context restoration in Qiling. This
   offers direct control but introduces a substantial architecture-specific
   subsystem and a larger conformance burden. It is not authorized as an
   automatic fallback if native-first work encounters a blocker.

Both selected gates remain mandatory. A change of architecture requires a
reviewed design amendment rather than a reduced definition of success.

## Workload Contract

### Gate 1: Core Runtime and Types

Reuse the existing C++ Hello World and type-test sources, extending the latter
only where its checks are insufficient for the agreed contract:

- `std::cout` produces the exact expected Hello World line, accepting LF or
  CRLF line endings only.
- `new` allocates an object used by the guest and `delete` destroys it through
  the intended base pointer.
- Construction and normal destruction occur in the expected order.
- Virtual dispatch reaches the derived implementation.
- `typeid` returns the expected type identities.
- A successful pointer cross-cast resolves the correct subobject, and a
  failing pointer `dynamic_cast` returns null without throwing.
- Virtual destruction runs the appropriate derived and base destructors once.

Preserve the meaning of existing x64 assertions and fixtures. Additional
ARM64 checks must not remove the existing success/failure coverage or require
rewriting the recorded x64 binaries just to fit new expectations.

### Gate 2: Standard C++ Exceptions

Extend the existing caught-exception fixture for these explicit cases:

| Case | Required observation |
| --- | --- |
| Typed catch | The matching handler runs and receives the original type and payload. |
| Nonmatching handler | A wrong-type handler is bypassed; the appropriate outer handler runs. |
| Nested exceptions | Inner handling preserves the correct outer exception state and continuation. |
| Cross-function throw | A throw crosses real call frames and resumes at the correct catch location. |
| Rethrow | `throw;` preserves exception identity and payload through an outer catch. |
| RAII cleanup | Fully constructed automatic objects are destroyed exactly once in reverse lifetime order as their frames unwind. |
| Constructor failure | Fully constructed members/bases are cleaned up; the incomplete object's own destructor is not called. |

Use a deterministic guest-owned event record and explicit payload/state checks.
The harness compares the complete expected sequence, not just counts of
printed success markers. Expectations must not depend on optional copy
elision or other compiler-permitted differences in temporary-object creation.

Compile the exception probe in separate `/Od` and `/O2` variants for both
`/MT` and `/MD`. Keep the cross-function frames present with targeted no-inline
annotations and without whole-program optimization that removes the tested
boundary. Do not disable the optimizer globally in the `/O2` variant or
hardcode one stack layout.

The required set is Hello World, type checks, unoptimized exception checks,
and optimized exception checks, each built with both linkages: eight distinct
build variants. All eight run in every required cache/backend combination.
A failed semantic check must produce an observable failure and nonzero guest
result, not merely a log message followed by success.

## Component Design

### Build and Sample Identity

Extend the existing ARM64 build tooling with a named C++ sample set. Reuse
toolchain/SDK discovery and output-manifest generation; do not introduce a
second independent MSVC setup implementation. Existing C defaults and command
lines retain their meaning.

Write C++ executables, object files, maps, PDBs, and build manifests beneath
`build/guests/arm64_windows_cpp`, separated into `MT` and `MD` subdirectories.
Each linkage, sample, and optimization variant has a distinct output identity,
with no shared writable intermediate files or overwriting between linkages.

Record source hashes, the actual compiler/toolset/SDK, linker arguments,
optimization mode, runtime linkage, and output hashes per sample. Verify
AA64/PE32+ identity and inspect the emitted PE's imports for linkage evidence.
For `/MD`, verify the required dynamic C++ runtime imports. For `/MT`, verify
static runtime selection and that the executable's direct imports do not
require dynamic C/C++ CRT libraries; Windows system DLL imports remain valid.
Release/Debug select the host Unicorn backend independently of guest linkage
and optimization, and never imply `/MTd` or `/MDd`.

### Dependency Collection and Fixtures

Use `Qiling/examples/rootfs/arm64_windows_cpp` as the private C++ fixture.
Extend the existing collector to compute the union of required imports,
API-set targets, and required forwarders for the selected sample set across
both linkages. Associate dependencies with each linkage/sample/optimization
identity; do not infer requirements by enumerating every export or every DLL
in the source directory.

Begin with the verified Windows 11 UCRT `10.0.22621.7582`, retained separately
at `build/windows11-arm64-23h2-ucrt/ucrtbase.dll`, SHA-256
`5e693cedd61141542b3ba319cf24d91d2915ee27ed6b1a0b8e11b5d289359cf9`.
For dynamically required C++ dependencies such as `msvcp140.dll`, use the
installed ARM64 VC runtime source directory initially; actual imports
determine which runtime and auxiliary DLLs are consumed. Do not assume all
files have the same version as `vcruntime140.dll`. `/MT` gets its static C++
runtime from the recorded MSVC/SDK libraries at build time. Do not force-load
dynamic CRT DLLs for `/MT` just because they exist in the fixture union or
are needed by `/MD`; follow its actual required system dependency closure.

Validate consumed files' architecture/native view, versions, signatures, and
hashes, and record their sources. Do not claim the resulting individually
verified file set is a single matched Windows installation. If a required
native path uses an ISA unavailable on A72, investigate the actual instruction
and state, then review a compatible Windows 11 dependency selection and
reverify closure. Do not silently change a pin, patch instructions, or use MAX.

Preserve source and installed C fixture hashes. C++ registry overlays and
caches must not share writable paths with the C fixtures. Keep Microsoft
DLLs, hives, caches, and generated manifests ignored and private.

Verify-only operates on installed files and the current sample set, without
requiring original source directories. It verifies file hashes, runtime
identity, and exact required closure. Preserve hash-matched provenance
annotations during collection, without claiming independent authentication
of those labels during source-independent verification.

### Native C++ Runtime Policy

Add a minimal `Qiling/examples/profiles/windows_arm64_cpp.ql` overlay and reuse
the existing per-emulator native-runtime policy. Extend the bounded CRT
module allowlist only for the required MSVC C++ runtime families; the sample
closure, not the allowlist, determines what is loaded.

Use the same shared policy and exception opt-in for both linkages. `/MT`
runtime bodies linked into the main executable execute as ordinary guest
code; they do not require synthetic DLL registration or a second CRT engine.
The DLL allowlist applies only when the actual dependency closure loads a
runtime DLL.

Eligibility depends on the resolved address's actual validated loaded-image
owner and executable native/default-view ranges. Retain compatible shared
AArch64 ranges inside validated AA64 images while excluding x64 code and
unsupported guest-image machines. Do not equate a C++ export name or import
label with native eligibility.

For each actually loaded required CRT DLL, its initializer must execute and
return success using the existing strict initialization contract. `/MT`
instead proves its linked runtime startup and teardown through the normal
EXE path; absence of a dynamic CRT DLL is not a missing DllMain failure.
Preserve full caller CPU-context restoration, native return-observer
semantics, and explicit user CALL overrides. Acceptance uses observation, not
overrides that manufacture C++ results. Default C and x64 policies remain
unchanged.

### Native Exception Path

Introduce a per-instance ARM64 native C++ exception opt-in in the C++ profile,
defaulting off for existing C workflows. This controls the architecture-specific
native exception path, not general permission to run unimplemented OS APIs.
Only validated, exercised exception entry points receive the necessary
native delegation. Do not add all of `ntdll.dll` to the CRT allowlist or
disable ARM64 missing-API diagnostics globally.

Approved validation amendment (2026-09-11): exception-image eligibility
validates the native code range containing the authorized export, initially
only `RtlVirtualUnwind`, rather than every ntdll code-map range. The real
Windows 11 ntdll has an unrelated out-of-section range at RVA `0x304000`.
Structural PE/CHPE checks and executable bounds for the selected range remain
strict; an absent export or invalid target must not enable whole-image
eligibility. Unrelated ranges receive no permission from this registration.
CRT registration retains full admitted-range validation. Regression tests
must distinguish malformed selected ranges from unrelated ranges, and the
real native unwind and exception acceptance gates remain mandatory.

The same C++ opt-in may delegate the separately validated ntdll pointer
encoding/decoding pair reached by real CRT startup. This bounded OS-service
correction uses actual native routines and typed observers, preserves strict
default C/x64 policy, and does not implement C++ operations in Python. Only
the exact corresponding forwarded API/export addresses receive permission.

The core type workload also requires the coherent native SList initializer,
push and flush family. Under the same opt-in, all three validated ntdll
exports must be present before native use of the guest's aligned header;
off-scope Python initializer behavior remains unchanged. This does not imply
other SList operations or general threading support.

The intended flow is normal CRT startup, guest `main`, native C++ throw and
language handlers, native Windows dispatch/stack walking/unwinding, guest
cleanup and catch continuation, normal return, and CRT termination. Reuse
the existing function-table lookup, PE mapping, passthrough hooks, and
Windows state services where their contracts apply. The same machinery must
handle compiler/CRT code and metadata residing in the `/MT` executable or
the `/MD` runtime DLLs; do not assume language handlers always live in a DLL.

Correct missing ARM64 context or OS-boundary behavior at its existing owner
with focused regressions. Use the Windows ARM64 context layout and calling
convention; x64 and ARM64 context structures are not interchangeable merely
because both use 64-bit pointers. Preserve X18/TEB ownership, stack alignment,
PC/SP/LR control flow, and applicable nonvolatile scalar/SIMD state.

Native routines must consume the real function/unwind metadata for the
executed frames. Do not invent handler addresses, skip invalid metadata,
translate a failed lookup into a successful unwind, or force a catch to run.
Unexercised metadata forms remain unverified, not implicitly supported.

An actual syscall boundary reached by the selected user-mode path may need
a specific faithful OS-service implementation. This does not authorize a
general Windows kernel dispatcher, scheduler, or Python C++ exception engine.
If native-first execution cannot satisfy the agreed gates within these
boundaries, document the reduced blocker and obtain a design amendment.

## Verification and Failure Semantics

Acceptance must establish all of the following for every workload variant:

- The actual local Qiling import, local Unicorn bindings/DLL, guest machine,
  compiler flags, linkage, runtime files, and Cortex-A72 model are verified.
- Every actually required CRT DLL initializer reaches its expected return
  boundary with nonzero BOOL before normal startup proceeds. Do not require
  or fabricate DLL initialization records for statically linked CRT code.
- Normal CRT startup and `main` execute, and core operations reach genuine
  C++ runtime implementation code rather than only an export thunk. Use EXE
  map/symbol and instruction evidence for `/MT`, and the actual loaded runtime
  implementation for `/MD`. Prove normal runtime teardown in both cases.
- Exception workloads visit native dispatch/unwind and language-handler
  paths, execute guest destructors/catches, and satisfy the complete event
  record, payload, identity, and continuation assertions.
- Focused frame/context probes check restored PC/SP/LR and nonvolatile
  values, including saved SIMD state where the exercised ABI frame requires
  it. A correct output string is not a substitute for context correctness.
- No Python C++/CRT substitute supplies iostream, RTTI, exception, or lifetime
  results. Observe startup as well as main-time code to catch substitution
  during DLL initialization.
- The program terminates through the normal CRT path with an observed guest
  zero exit status. A host command returning zero, early emulator stop,
  timeout, missing handler, or partial success output is insufficient.

Keep bounded guest execution and external process timeouts and record their
limits. Unexpected emulator/host exceptions, failed initializers, unsupported
instructions, unexpected missing APIs, false returns, or failed semantic
assertions must fail the gate with module/API or guest-PC context. Expected
guest C++ exceptions must instead satisfy their catch/unwind assertions.
Do not replace failures with unconditional success stubs or suppressed errors.

Use focused synthetic tests for validation and failure policies where useful,
but never treat a synthetic DLL, patched runtime, or monkeypatched dispatcher
as successful application evidence. Extend the existing test framework and
helpers rather than duplicating the completed C harness or building a new
stand-alone PE runner.

## Cache and Regression Gates

Run all four workload/optimization variants for each of `/MT` and `/MD`
uncached, cold-cache, and warm-cache in separate emulator instances on both
Release and Debug: 48 required workload executions before focused and legacy
regression tests. Stage an independent cold/warm cache pair for each build
identity/backend. Its warm run reuses only the cache files produced by its
paired cold run, not a different build identity or backend's cache; each run
gets a fresh registry overlay. Reconstruct current-process imports, runtime
state, exception policy, and required initialization on every load. A cache
hit is not an initialized C++ runtime or a saved exception state.

Retain the five-field cache contract and private per-load payloads. Derive
cache expectations from each executed workload's actual dependency closure,
not the complete fixture union or the C sample's five DLLs. Cold runs must
create the expected entries; warm runs must restore them without unexpected
rewrites. `/MT` still exercises the cache for its required Windows DLLs, not
for its statically linked runtime. Do not reuse writable process state between
test cases.

Run the entire existing C dynamic/static ARM64 selections and the original
x64 selection on both backends. Retain the two existing x64 wchar skips and
do not introduce new skips, expected-failure substitutions, timeouts, or
weakened assertions. Record actual final counts when focused coverage grows.
Check source/fixture integrity, not just test exit codes.

## Workflows and Documentation

Add explicit C++ build, setup, verify, run, and test tasks. The run task offers
the four named workloads and an explicit `/MT` or `/MD` linkage selection.
Both linkages are included in the C++ build/test selections; a default run
choice must not hide either one. Normal runs and tests use the same profile,
runtime policy, CPU, linkage, and selected optimization artifact.

New C++ environment inputs are separate from existing C variables. Preserve
all existing task labels, default build/test chains, and C output paths.
The implementation plan will keep names consistent across build manifests,
the sample selector, fixture verification, and test inputs.

After both gates pass for both linkages, document usage in README and update
the current-only x64/ARM64 parity assessment with explicit status columns and
tested limits. Report `/MT` and `/MD` evidence separately; a pass in one is
not verification of the other. Standard C++ exception recovery is not a claim
of software SEH, unhandled exception parity, or a complete ARM64 unwind
implementation. Do not reintroduce setup history or provenance walkthroughs
into the assessment.

## Verified Completion

The approved implementation passed both mandatory gates for both `/MT` and
`/MD` on Cortex-A72. Qiling `9ab80b57f8932efefb4ae05132940762ae440c4e` was tested
with the unchanged local Unicorn revision on Release and Debug. Each backend
passed 77 C++ tests, 50 native C /MD tests and the 115-test static Windows ARM64
selection. The original x64 selection retained 26 passes and the same two
wchar skips per backend.

All 48 required workload executions were recorded and checked, including all
eight identities in uncached, cold and warm modes on each backend. Native
runtime/exception evidence, exact lifetime and exception events, normal
termination, strict initialization and process/cache isolation were verified.
All 3283 protected C/x64 file hashes remained unchanged. The
[implementation plan](../plans/2026-09-11-windows-arm64-cpp.md) records the
reviewed amendments, retained acceptance evidence and user-approved Task1
chronology deviation. No out-of-scope compatibility is implied by these gates.

The final x64 compatibility ruling preserves the preexisting missing-API
behavior outside ARM64 for the six newly introduced prototype names, rather
than introducing hard failures there. Existing ARM64 validation and explicit
user overrides remain intact. Integration is recorded in parent
`50c0e07d8fd8268b5a5329fcd754b6505e55009e`; this completion record is separate.
Independent whole-change review approved the complete implementation on
2026-09-12 with no blocking findings or additional runtime fixes. The tested
Qiling revision is unchanged, and the plan records the exact reviewed ranges,
acceptance evidence and remaining scope limits.

## Delivery and Review Gates

Write the implementation plan only after the user reviews and approves this
written specification. No implementation, sample compilation, or runtime
probe has been performed for this C++ milestone during brainstorming.

Implementation proceeds through core-runtime and exception gates with
test-backed changes and independent review according to the selected
execution workflow. New blockers require a concrete hypothesis, focused
regression, and reviewed correction within the approved scope. Architecture
changes require an explicit design amendment, not silent fallback.

Design, plan, and completion documentation receive their own scoped commits.
Preserve dirty user files and the completed C milestone; do not recreate its
removed execution ledger or redispatch its tasks. Runtime changes and parent
submodule updates remain in their owning repositories. Do not publish private
runtime files or push changes without authorization.

## Relevant Sources

- [Existing x64 C++ tests](../../../Qiling/tests/test_windows_cpp_x8664.py).
- [C++ Hello World](../../../Qiling/examples/src/windows/except/CppHelloWorld.cpp).
- [C++ type fixture](../../../Qiling/examples/src/windows/except/TestCppTypes.cpp).
- [Caught C++ exception fixture](../../../Qiling/examples/src/windows/except/TestCppEx.cpp).
- [Windows exception hooks](../../../Qiling/qiling/os/windows/dlls/ntdll.py).
- [Shared error/exception API hooks](../../../Qiling/qiling/os/windows/dlls/kernel32/errhandlingapi.py).
- [Native runtime policy](../../../Qiling/qiling/os/windows/windows.py).
- [PE loader and cache](../../../Qiling/qiling/loader/pe.py).
- [Existing ARM64 builder](../../../.vscode/build-windows-arm64.ps1).
- [Dynamic fixture setup](../../../.vscode/setup-windows-arm64-md.ps1).
- [Shared dependency collector](../../../Qiling/examples/scripts/dllscollector.py).
- [Native C runtime acceptance](../../../Qiling/tests/test_windows_arm64_dynamic_crt.py).
- [Current parity assessment](../../windows-x64-arm64-support-matrix.md).
- [Microsoft ARM64 ABI](https://learn.microsoft.com/en-us/cpp/build/arm64-windows-abi-conventions).
- [Microsoft ARM64 exception handling](https://learn.microsoft.com/en-us/cpp/build/arm64-exception-handling).