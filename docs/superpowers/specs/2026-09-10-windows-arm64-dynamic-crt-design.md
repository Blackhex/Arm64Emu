# Windows ARM64 Dynamic-CRT C Application

Date: 2026-09-10

Status: Implemented and verified on Release and Debug; per-task and broad final reviews approved.

## Goal

Run the existing native C Hello World source compiled with MSVC `/MD` through
Qiling on a Windows x64 host, using genuine Windows 11 ARM64 UCRT and native
VC runtime DLLs. The guest CPU remains Cortex-A72, representing the required
ARMv8.0 application baseline. Do not switch to ARM64_MAX or use a Windows 10
UCRT to make the workload pass.

Success means normal CRT startup, execution of `main` and the real UCRT
formatting implementation, exact Hello World output, and normal termination
with observed guest exit status zero. Verify normal, cold-cache, and warm-cache
execution on both local Release and Debug Unicorn backends.

This is a bounded C `/MD` workload, not general dynamic-CRT, C++, GUI, kernel,
or Windows application compatibility. Existing `/MT` and x64 coverage must be
preserved.

## Scope and Decisions

- Reuse the shared Windows PE loader, calling conventions, Win32 hooks,
  dependency collector, and cache infrastructure.
- Compile the same source with `/MD` and `/arch:armv8.0`, with normal compiler
  and linker CRT startup. Do not use `/ENTRY`, `/NODEFAULTLIB`, or an alternate
  guest entry point to bypass initialization.
- Keep Cortex-A72 for both static and dynamic acceptance. Correct model-based
  feature handling when required by the exercised path; do not advertise LSE
  or RCpc support on A72 or rewrite unsupported guest instructions.
- Pin a Windows 11 UCRT candidate and verify the complete workload before
  calling it supported. Neither a version label nor a successful prefix of
  initialization establishes full compatibility.
- Preserve existing `/MT` outputs, fixture contents, task defaults, and strict
  ARM64 failure diagnostics. Dynamic support is additive and isolated.
- Execute CRT computation natively; continue to emulate Windows OS services
  through the existing shared Win32 abstraction.

Out of scope are C++ iostreams and type operations, full ARM64 exception
unwinding, general multithreading, additional C library demonstrations beyond
what Hello World requires, ARM64EC/alternate-view execution, broad CPU-feature
conformance, and cleanup of tolerated x64 DLL-initialization failures.

No Unicorn change is currently indicated. If execution exposes a backend
defect, first reproduce it independently with an instruction valid for A72 and
correct architectural state. Supporting a newer instruction by mislabeling an
A72 model is not an acceptable fix.

## Evidence and Runtime Selection

The source baseline is parent `fe5222c`, Qiling
`0dc7e9bce5847aaf6c417346d8566aff989ce066`, and Unicorn
`7c5db94191defc1e04a4f66f4eb1220903cba837`.

The Windows 11 25H2 UCRT currently present in the static fixture reaches an
unavailable LDAPR instruction on A72. Disabling feature-query results from
startup did not change that path. This does not establish a universal Windows
ARM64 minimum above ARMv8.0.

The selected dynamic-CRT candidate is:

| Property | Value |
| --- | --- |
| Windows release | Windows 11 23H2 |
| File | ucrtbase.dll |
| File version | 10.0.22621.7582 |
| PE machine | 0xaa64, native ARM64 default view |
| File size | 2,041,904 bytes |
| SHA-256 | 5e693cedd61141542b3ba319cf24d91d2915ee27ed6b1a0b8e11b5d289359cf9 |
| Signature | Valid Microsoft Windows signature, verified locally |
| CHPE metadata | Version 1 |

The candidate was downloaded directly from
[Microsoft's symbol server](https://msdl.microsoft.com/download/symbols/ucrtbase.dll/15FCE4811f3000/ucrtbase.dll).
Its actual hash is independently indexed for Windows 11 23H2. Windows 11 uses
`10.0` file versions too; the major version is not evidence of Windows 10
provenance. Symbol-server timestamp/image-size keys can serve a different file
revision, so verify the actual hash, file version, machine, and signature rather
than assuming a URL uniquely pins the binary. Reject an unexpected download
instead of silently updating the pin.

The candidate is retained separately in `build/windows11-arm64-23h2-ucrt`.
A diagnostic bypass of only its version-1 metadata rejection progressed on
A72 to the missing `kernel32!RestoreLastError` hook without an observed CPU
exception. It did not complete DllMain or run a `/MD` executable. Those bypasses
are not part of this design or its acceptance criteria.

Native ARM64 VC runtime sources are installed with Visual Studio's
`Microsoft.VC143.CRT` redistributable, version `14.44.35211.0`. Use the actual
compiled program's imports to determine which files are required, rather than
loading every runtime DLL. Their compatibility is also subject to acceptance.

## Alternatives Considered

1. **Pinned Windows 11 runtime on A72: selected.** Meets the requested CPU and
   OS-source constraints while extending shared loader and OS behavior. It
   requires version-1 native-view validation and real-runtime integration work.
2. **Current UCRT on ARM64_MAX: rejected.** Gets beyond the observed LDAPR fault
   but does not meet the required ARMv8.0 target.
3. **Python CRT hooks or skipped initialization: rejected.** Could produce the
   expected text without demonstrating that the dynamic CRT actually executes.

## Component Design

### Sample Build and Workflows

Extend the existing ARM64 build script with a runtime-library selection whose
default remains `MT`. Build `MD` from the same Hello World source into
`build/guests/arm64_windows_md`, with its own executable, map, debug outputs, and
build manifest. The existing `build/guests/arm64_windows` output must not be
overwritten. Record `/MD`, `/arch:armv8.0`, and the actual toolchain in the
dynamic build manifest; verify the resulting PE imports dynamic CRT functions.

Add distinct build, setup/verify, run, and test workflows for the dynamic
sample. Both backend configurations use the same release-CRT `/MD` guest;
Debug selects the host Unicorn DLL, not `/MDd`. The dynamic run and test
workflows must select the same native-CRT policy and CPU, so a passing test is
not a special configuration unavailable to the normal run command.

Use separate test inputs for the dynamic executable and rootfs. Existing
`QL_WINDOWS_ARM64_SAMPLE` and `QL_WINDOWS_ARM64_ROOTFS` retain their static
meaning. The implementation plan will name the additive workflow labels and
dynamic input variables consistently.

### Dynamic Fixture and Dependency Closure

Prepare a separate `Qiling/examples/rootfs/arm64_windows_md` fixture through
the shared collector. Stage the pinned UCRT and the required VC runtime files
under canonical DLL names, with their actual provenance preserved. Resolve
the sample's required imports, API-set targets, and required forwarders through
the existing shared closure logic, extending it only where the new workload
requires support. Do not create a separate PE runner or synthetic API DLL set.

System dependencies may initially reuse copies of the existing Windows 11
ARM64 system files. This is an individually verified file set, not a claim of
a single matched Windows installation. Record every consumed file's actual
version, source, and hash. If another dependency requires instructions absent
on A72, select a compatible Windows 11 ARM64 version and reverify its closure;
do not substitute a Windows 10 runtime or switch CPU models.

Keep manifests, DLLs, hives, and caches separated from the static fixture and
Git-ignored. Do not share writable cache or registry-overlay directories across
fixtures. Verify missing, wrong-machine, wrong-hash, and incompatible files
before reporting setup success. Existing static setup and verify-only behavior
must remain valid.

### Version-Aware Native-View Validation

Extend the owning PE validation abstraction to recognize valid CHPE metadata
versions 1 and 2. Use verified version-specific layouts and minimum sizes;
do not merely change the version comparison or reinterpret the version field.
Reuse common native code-map, range, entry-point, and pointer validation where
the layouts actually agree.

Validate counts and spans against the image and its sections, executable
entry/code ranges, and the native default view. Reject truncated metadata,
invalid references, unknown versions, and unsupported alternate execution.
Only absent fields defined as optional for the relevant version may receive
defaults. Existing version-2 validation and negative tests must retain their
strength. Apply the same architecture/native-view checks before cold loading
and cache restoration.

Native AA64 default views remain distinct from ARM64EC execution and alternate
image transformation. This milestone does not enable either. Loading a DLL's
default view must not blindly apply ARM64X alternate-view relocations.

### Native CRT Dispatch

Introduce an explicit per-emulator Windows policy for executing selected CRT
modules natively. The default policy is unchanged. The dynamic workflows opt
in to the validated UCRT and required native VC runtime modules only; no
global fallback for unimplemented APIs is introduced.

The dispatch decision uses the resolved instruction address's owning loaded
image, not only an export name or an importing DLL's label. A CRT export
resolved to native CRT code executes that code even when a generic Python
hook with the same symbol exists. A CRT import resolved to a Windows OS module
continues through shared Win32 hooks. Unrelated libraries and unknown called
OS APIs retain existing failure behavior.

Preserve explicit caller-defined API overrides and instrumentation semantics.
The acceptance configuration must not use an override that simulates CRT
formatting, initialization, or termination. Non-mutating observation of native
code is permitted. A per-test removal of hooks or monkeypatch of the dispatcher
is not a replacement for an integrated run-time policy.

Keep native-module eligibility process-local and tied to successful image
validation. Rebuild it after loading cached images; do not serialize policy
state or let a cache produced by another configuration enable native dispatch.
The native CRT's formatting, stream state, and startup/termination paths must
not accidentally mix with Python CRT objects or helpers.

### Windows Services and CRT Initialization

Implement `RestoreLastError` in the shared Windows error-handling hooks with
DWORD input and void-return semantics, consistent with `SetLastError` and
`GetLastError`. If the native workload reads the TEB's error field directly,
keep that field and the hook-visible value coherent rather than introducing
another divergent store. Limit further OS fixes to concrete blockers exposed
by the selected workload, with focused tests at the behavior's owner.

For every required CRT module with an applicable initialization entry point,
verify native DllMain execution reaches its expected return boundary and returns
nonzero BOOL. An exception, timeout, other premature stop, or false return must
not count as successful initialization. Preserve full caller CPU-context
restoration on both success and failure, and report the DLL and guest address
when initialization fails.

Do not blacklist UCRT or VC runtime entry points to make the sample run.
Existing deliberate core-system DLL initialization policies are preserved;
they do not imply permission to skip the CRT. Scope any stricter completion
checks so existing x64 failure policy and static ARM64 behavior are not silently
changed. New blockers are not permission to add success-returning stubs.

### Cold and Warm Cache Behavior

Reuse the current five-field PE-cache contract and per-load private buffers.
Reconstruct current-process imports, forwarded targets, pointers, metadata,
native-module policy, and required initialization on each load. A cache hit is
not a previously initialized live CRT instance.

Test normal execution without cache, cold cache creation, and warm restoration
in separate emulator instances. Derive expected cache operations from the
actual required DLL closure, not the static sample's three-DLL count. Warm runs
must use the expected cached payloads without unexpected rewrites, while
repeating the same native startup, formatting, output, and termination checks.

## Verification Contract

| Area | Required evidence |
| --- | --- |
| Guest identity | Native AA64 PE built with /MD and /arch:armv8.0; dynamic CRT imports verified; Cortex-A72 selected before emulation. |
| Native initialization | Every applicable required CRT DllMain executes, returns to its boundary, and reports success; caller context is restored. |
| Real formatting | CRT startup and main are reached, followed by non-thunk native formatting instructions inside UCRT, not only an export-entry hook. |
| No Python substitution | The tested formatting/startup path does not invoke Python CRT implementations to produce its result; observation alone cannot manufacture success. |
| Output and exit | Exact `Hello, World!` followed by LF or CRLF; main follows its normal CRT return path and guest ExitProcess is observed with status zero. |
| Cache modes | Uncached, cold, and warm runs each satisfy the same native execution and exit checks on Release and Debug. |
| Metadata validation | Valid version-1 and version-2 native views pass; truncation, invalid bounds, unknown versions, wrong machine, and unsupported alternate execution are rejected. |
| Dispatch isolation | Opted-in validated CRT code runs natively; OS hooks, explicit user overrides, and unrelated-module policy remain correct; default x64 and /MT dispatch is unchanged. |
| Error-handling semantics | RestoreLastError is consistent with the shared last-error contract, including any directly exercised TEB access. |
| Required initialization failures | Synthetic exception, false return, and premature-stop cases remain failures with contextual diagnostics; no reliance on a particular real UCRT failing. |
| Static ARM64 regressions | Existing full Windows ARM64 selection and real /MT normal/cold/warm acceptance pass on both backends. |
| x64 regressions | Existing 28-case selection retains 26 passes, two existing wchar skips, and zero errors, failures, or timeouts on each backend. |

Instrument execution sufficiently to distinguish a Python replacement that
prints identical text from the required native path. Reaching `printf` alone
is insufficient: MSVC can emit a wrapper that calls `__stdio_common_vfprintf`,
which currently has a Python implementation too. Native instruction evidence
must extend into the actual UCRT formatting body.

Replace the existing test that expects the real ucrtbase DllMain to fail with
a deterministic synthetic failure-policy case, reusing the current Windows
test helpers and context tests where suitable. Do not simply delete that
diagnostic coverage. Scale additional tests to exposed blockers without adding
a new test framework or duplicating existing regression suites.

No diagnostic guard bypass, runtime monkeypatch, altered DLL instruction,
manufactured exit status, or emulator timeout is allowed to satisfy acceptance.
The selected candidate remains unverified until all application gates pass.

## Deliverables and Boundaries

Deliver additive sample/workflow support, a verified dynamic fixture, the
version-aware loader and native-CRT policy, necessary shared Windows fixes,
and focused plus end-to-end regression tests. Update user-facing usage
documentation and the parity assessment only from completed verification.

Keep the parity report current-state and assessment-only, with separate x64
and ARM64 status columns and no setup or historical narrative. A passing C
Hello World justifies bounded dynamic-CRT support, not general C++ or exception
parity. Document tested runtime-version and CPU limits without claiming that
every Windows 11 DLL is ARMv8.0-compatible.

The approved design has been implemented for the bounded native C workload.
The [completed implementation plan](../plans/2026-09-10-windows-arm64-dynamic-crt.md)
records the reviewed corrections and verification results: on each backend,
50 dynamic tests and 115 existing Windows ARM64 tests pass, and the original
x64 selection retains 26 passes with two existing wchar skips. Independent
broad whole-change review approved the implementation with no unresolved
findings. Design and completion documentation have scoped commits separate
from runtime integration.

## Relevant Sources

- [ARM64 sample build script](../../../.vscode/build-windows-arm64.ps1).
- [Existing Hello World source](../../../Qiling/examples/src/windows/hello.c).
- [Shared PE loader and validation](../../../Qiling/qiling/loader/pe.py).
- [Windows API dispatch](../../../Qiling/qiling/os/windows/windows.py).
- [Existing Python CRT hooks](../../../Qiling/qiling/os/windows/dlls/msvcrt.py).
- [Shared Windows last-error hooks](../../../Qiling/qiling/os/windows/dlls/kernel32/errhandlingapi.py).
- [Windows dependency collector](../../../Qiling/examples/scripts/dllscollector.py).
- [Windows ARM64 and shared regression tests](../../../Qiling/tests/test_windows_arm64.py).
- [Real PE and cached acceptance tests](../../../Qiling/tests/test_pe.py).
- [Workspace task definitions](../../../.vscode/tasks.json).
- [Current parity assessment](../../windows-x64-arm64-support-matrix.md).
- [Microsoft Windows ARM64 ABI requirements](https://learn.microsoft.com/en-us/cpp/build/arm64-windows-abi-conventions#base-requirements).
- [MSVC ARM64 architecture selection](https://learn.microsoft.com/en-us/cpp/build/reference/arch-arm64).