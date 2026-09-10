# Windows ARM64 PE Emulation on a Windows x64 Host

Date: 2026-09-09

Status: Design sections and written specification approved by the user.

## Goal

Run a native Windows ARM64 console PE executable on the Windows x64 host
through the existing Qiling framework and the local Unicorn backend. The first
supported program is a reproducible MSVC build using `/MT`, normal CRT startup,
and the statically linked CRT implementation of `printf`.

Success means the program prints `Hello, World!` followed by a newline and
terminates normally with guest exit status zero. This is a bounded compatibility
milestone, not a claim that arbitrary Windows ARM64 applications work.

## Decisions and Scope

- Extend the existing Qiling Windows backend instead of creating a separate
  ARM64 OS backend or a standalone Unicorn PE runner.
- Use the same real-Windows-DLL rootfs model as existing x86/x64 emulation.
  Share code, collection logic, layout, profiles, and architecture-independent
  data where valid. Do not introduce synthetic API DLLs for the acceptance run.
- Use a statically linked release CRT (`/MT`), not `/MD` or `/MTd`. Both Release
  and Debug refer to the host Unicorn backend configurations; both run the same
  `/MT` guest executable.
- Changes in both Qiling and Unicorn are allowed when required by this workload.
  There is no promise that the current Unicorn backend needs no changes.
- Preserve existing x86/x64 Windows behavior and the workspace's native and
  ARM64 Linux workflows.

Out of scope are general Windows application compatibility, GUI applications,
drivers, .NET, ARM64EC executables, alternate-view or mixed-architecture execution,
full Windows exception unwinding, and general multithreaded application support.
The main-thread setup, TLS behavior, and architecture-correct thread creation
and return primitives used by shared Windows code are in scope. Additional
subsystems require an explicit scope decision if the selected workload needs
them.

After acquiring the official Windows 11 ARM64 image, the user requested continued
implementation. Native ARM64 default views of AA64 Arm64X system DLLs are in
scope; their presence does not by itself require mixed-architecture execution.
Validate their native view and metadata without rewriting the binaries or
applying alternate-view fixups. Require the .NET shim only for a guest that
actually requests a managed dependency, which remains unsupported. This
supersedes the initial assumption that all hybrid metadata must be rejected.

## Current Evidence

The workspace is a Git superproject with separate Qiling and Unicorn submodules.
The root tasks select the checked-out Unicorn bindings and the actual Release
or Debug DLL, rather than relying on Qiling's packaged Unicorn dependency.

- `Qiling/qiling/utils.py` already recognizes `IMAGE_FILE_MACHINE_ARM64` PE
  images and selects the Windows OS for normal Windows subsystems.
- `Qiling/qiling/arch/arm64.py` supplies the ARM64 CPU/register abstraction, and
  `Qiling/qiling/cc/arm.py` supplies a basic AArch64 calling convention.
- `Qiling/qiling/os/windows/windows.py` selects only x86/x64 calling conventions
  and unconditionally configures x86 GDT/segment state.
- `Qiling/qiling/loader/pe.py` contains x86/x64 stack-register selection and
  segment-based process-structure placement. It already handles PE mapping,
  import resolution, API-set redirection, and forwarded exports.
- `Qiling/qiling/os/windows/thread.py` assumes x86/x64 startup registers and
  writes x86 NOP bytes at its thread-return sentinel.
- `Qiling/examples/scripts/dllscollector.bat` collects real Windows DLLs and
  registry data into architecture-specific rootfs directories. Its live
  registry collection requires administrator privileges.
- MSVC 14.44.35207 includes an installed `Hostx64/arm64/cl.exe`. This confirms
  the compiler executable is present, not that all SDK/library prerequisites
  have been validated by a build.
- The checked-out rootfs currently contains ARM64 Linux files, not a Windows
  ARM64 DLL set.
- The existing `build/Release/test_arm64.exe` passed 15 tests during design
  exploration. It was not rebuilt for this check, and the result does not prove
  compatibility with Windows CRT startup. The test named `test_arm64_v8_pac`
  exercises `CASAL`, not pointer authentication.

## Alternatives Considered

1. Extend the shared Windows backend: selected because it reuses established
   loader and OS behavior and matches the requested x86/x64 approach. The cost
   is regression testing for shared Windows paths.
2. Create a separate ARM64 Windows backend: offers initial isolation but
   duplicates loader and OS behavior and makes future fixes diverge.
3. Create a dedicated Unicorn PE runner: offers a narrow executable runner but
   requires rebuilding much of Qiling's existing Windows environment.

## Component Responsibilities

### Shared Windows Runtime and ARM64 ABI

Keep architecture selection inside the existing Windows runtime and calling
convention abstractions. Add Windows ARM64 call handling for the signatures
exercised by this workload, with integer/pointer arguments in X0-X7, remaining
arguments on the stack, results in X0, and return addresses in X30/LR. Maintain
16-byte stack alignment, preserve required registers, and avoid the x64 shadow
space assumption. Reuse the generic AArch64 implementation only where its
behavior agrees with the Windows ARM64 ABI.

Initialize the required floating-point/SIMD state through the existing ARM64
architecture API. The statically linked CRT executes its own variadic `printf`
argument handling; the acceptance test must not replace that function with
Qiling's imported-CRT hook.

### Process and Thread State

Bypass x86 GDT/segment configuration for ARM64. Initialize an aligned stack,
entry registers, and X18 pointing at the guest TEB. Reuse the existing 64-bit
TEB, PEB, loader-data, and other structure builders only after checking the
fields used by this workload against Windows ARM64 layouts.

Make shared thread startup, context handling, and return handling architecture
correct. ARM64 thread entry uses the proper parameter and link registers, not
x86 stack return addresses or x86 instruction bytes. Unit-test these primitives
without promising a general multithreading implementation.

### PE Loader

Reuse the existing loader for images, relocation, imports, API sets, exports,
and DLL initialization. Handle ARM64-specific metadata where current shared
logic assumes x64; parsing metadata must not be presented as full exception
unwinding support.

Validate the executable and required DLLs before using them for ARM64 execution.
Validation must also apply when loading from a cache. A 64-bit pointer size is
not sufficient evidence that an AMD64 or hybrid DLL is compatible.

System DLL initialization and unhooked functions can execute guest instructions.
Consequently, the acceptance rootfs cannot silently substitute x64 DLLs just
because many API exports are intercepted. Retain existing loader policies
unless a tested ARM64 requirement needs an architecture-scoped adjustment. Do
not introduce a blanket suppression of initialization failures to make the
sample appear to work.

### Win32 API Hooks

Reuse existing API implementations for the CRT's heap, TLS, environment,
synchronization, console/file output, and process termination operations.
Correct or extend the behavior required by the actual startup-to-exit path.
Do not replace the guest CRT or intercept its internal `printf` implementation.

Architecture-specific register access belongs behind the relevant existing
abstraction. Architecture-neutral API behavior remains shared with x86/x64.

### Unicorn Backend

Start with the existing ARM64 engine. Determine and record an appropriate CPU
model for the selected executable and DLL set; do not claim arbitrary ARM ISA
extension compatibility.

Investigate Windows setup, ABI, and OS API failures in Qiling. Investigate
demonstrated instruction, register, memory, or execution-hook defects in
Unicorn. Reduce every required Unicorn fix to a native regression test that
fails before the fix and passes afterward. Do not mask CPU semantic defects by
patching the guest executable or treating unsupported instructions as NOPs.

## Rootfs and Shared Setup

Use `arm64_windows/Windows/System32`, `arm64_windows/Windows/registry`, and the
other existing Windows rootfs layout conventions. Extend the existing Windows
collection workflow with an explicit ARM64 target and a source-directory or
already-collected-rootfs input. Reuse common directory creation, DLL selection,
and validation logic where applicable rather than maintaining an unrelated
ARM64 collector.

DLLs must come from a legally obtained, compatible Windows ARM64 installation
or extracted image. The Windows x64 host's own System32 directory is not a valid
ARM64 DLL source. Image acquisition, mounting, and extraction are external
prerequisites, not an automatic downloader in this milestone. Do not commit or
redistribute collected Microsoft system DLLs in source control.

The first implementation checkpoint will build and inspect the sample, enumerate
its imports and loader-preloaded dependencies, and validate a real guest DLL
set. Record the required files, source Windows build, versions, hashes, and
machine/hybrid metadata in the resulting setup documentation or manifest.
Do not assume an arbitrary current Windows ARM64 System32 directory contains
only conventional ARM64 DLLs. Unsupported ARM64EC/ARM64X dependencies must be
reported; resolving them by adding mixed-architecture execution would require
an explicit scope change.

Registry layout, common templates, and other architecture-independent data may
be shared where their content is valid for the guest. Do not blindly copy
architecture- or Windows-version-specific registry values. Preserve x86/x64
collection behavior. If collecting live hives requires elevation, document the
command for the user to run explicitly; do not invoke an interactive elevation
prompt from automated setup.

A missing compatible Windows source blocks the real-DLL integration gate. Unit
tests alone must not be reported as completed Windows ARM64 executable support.

## Execution Flow

1. Validate the ARM64 cross-compilation prerequisites and select the local
   Unicorn backend configuration using the existing workspace setup.
2. Build the source-controlled C sample with MSVC `/MT`, the normal linker CRT
   entry point, and no custom startup routine. Use a formatted `printf` call
   that produces the required Hello World line. Verify the call is retained and
   reaches statically linked CRT code rather than being optimized into another
   output routine.
3. Preflight the executable, its required DLLs, and the rootfs. Fail with an
   actionable diagnostic when prerequisites or supported formats are absent.
4. Load the PE, initialize ARM64 Windows process state, resolve dependencies,
   and execute applicable initialization using the shared Windows backend.
5. Execute normal CRT startup, `main`, the real static `printf`, CRT shutdown,
   and guest process termination. Qiling handles the resulting supported Win32
   calls and captures output and guest exit status.
6. Assert completion criteria and report any dependency, API, or CPU failure.

## Failure Contract

For the new ARM64 path and its explicit tasks:

- Missing required files identify the DLL/path and expected rootfs location.
- Incompatible images identify the actual machine or hybrid format and the
  supported ARM64 expectation, including cached-image cases.
- Unresolved required imports identify the importing module and symbol or
  ordinal. They must not be silently left unresolved.
- Unsupported API calls identify the DLL, symbol, and guest call location.
- Instruction or memory failures report the guest PC and available instruction
  context, preserving the underlying error for diagnosis.
- Failed required initialization, timeout, or an instruction budget exhausted
  without normal termination is a failure, not a successful Hello World run.

Keep changes to existing x86/x64 error policy out of scope unless necessary for
a shared defect and protected by regression tests. Diagnostics must not turn
into broad changes to unrelated platform behavior.

## Verification

### End-to-End Acceptance

On Windows x64, run the same native ARM64 `/MT` sample with both Release and
Debug local Unicorn backends. Each run must:

1. Use normal CRT startup and reach the statically linked `printf`
   implementation. A symbol/map-based observation may prove this without
   replacing or modifying execution.
2. Capture exactly `Hello, World!` followed by one newline. Either LF or CRLF is
   acceptable; no other guest output is allowed. Emulator logs are separate
   from the captured guest output.
3. Complete normal CRT termination with guest exit status zero, rather than
   merely stopping emulation or returning a successful test-runner exit code.
4. Have no ignored required imports, APIs, initialization errors, or CPU faults.

No binary patching, custom entry-point bypass, synthetic DLL substitute,
replacement `printf`, or ignored required failure is permitted for acceptance.
Record the compiler and SDK versions, build flags, CPU model, and DLL manifest.

### Focused and Regression Coverage

- Qiling ABI tests: integer/pointer argument registers, stack arguments, return
  values and LR handling, and 16-byte stack alignment.
- Qiling Windows state tests: X18/TEB and used 64-bit structure layouts, initial
  CPU state, and architecture-correct thread startup/context/return primitives.
- PE tests: the touched relocation/import/metadata paths and diagnostics for
  missing files, unresolved imports, incompatible images, and cached loads.
- Shared Windows changes: focused x86/x64 regression tests for affected loader,
  process, calling-convention, and API behavior. Report unavailable real-DLL
  fixtures as a verification gap, not a pass.
- Unicorn changes: reduced native regressions and applicable existing native
  suites. Run the existing workspace native and ARM64 Linux checks as required
  to protect the established workflows.

Prefer existing test modules and helpers. Create new files only when an existing
module is not a suitable home for the focused tests or sample source.

## Workspace Integration

Add explicit Windows ARM64 sample-build, run, and test tasks. Reuse the existing
Release/Debug backend preparation and verification, PYTHONPATH, LIBUNICORN_PATH,
and shared Python environment. Do not change Qiling dependency metadata merely
to select the local backend.

Keep current default native and Linux tasks usable without Windows DLLs. The
new Windows ARM64 tasks must fail clearly if the toolchain or guest rootfs is
missing; they must not silently skip and report success. Document commands,
rootfs setup, the supported sample configuration, and the compatibility limits.

Root task/documentation changes belong in the superproject. Qiling and any
required Unicorn source changes belong in their respective submodules. Do not
alter unrelated files or submodule metadata. Source commits, publishing, and
parent gitlink updates are separate operations requiring authorization beyond
the approved design-document commit.

## Delivery Boundary

Implementation planning follows only after the user reviews this written
specification. The plan begins with the real sample and dependency feasibility
checkpoint, then follows failing focused tests at the owning layer. Completion
requires the real-DLL end-to-end gate, not just ARM64 PE detection, loader
construction, or passing pre-existing ARM64 Linux tests.

If the selected source contains only unsupported hybrid DLLs, the source is
unavailable, or the startup path requires an excluded subsystem, report the
concrete blocker and request a scope decision. Do not silently switch to x64
DLLs, synthetic imports, `/MD`, or a no-CRT sample.