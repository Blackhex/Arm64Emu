# Windows x64 / ARM64 Feature Parity Assessment

Audited: 2026-09-10.

Source revisions: Qiling `b599de3f07011cedb53a5d407a64713eca983204` and Unicorn
`7c5db94191defc1e04a4f66f4eb1220903cba837` (local 2.1.4 source bindings).

## Scope and Reading Guide

This document describes this checkout of Arm64Emu, not the compatibility of
Microsoft Windows itself or every upstream Qiling/Unicorn release. Both guest
architectures run on a **Windows x64 host**. In this document, Windows x64 means
an AMD64 Windows guest, while Windows ARM64 means a native AArch64 Windows guest.
Release and Debug select the host Unicorn DLL; they do not select different
guest architectures or CRT linkage.

There are three separate support questions:

1. **CPU support:** Can Unicorn execute the instruction with the selected CPU
   model, instruction mode, and architectural state?
2. **Windows support:** Does Qiling implement the PE loading, ABI, process state,
   and Windows APIs needed by the guest?
3. **Verification:** Has the complete workload been run successfully with this
   checkout and its actual guest DLLs?

An affirmative answer to one does not establish the other two. In particular,
a CPU model name is not a claim of complete ISA conformance, and an implemented
Win32 hook is not a full Windows implementation.

Status and evidence terms used below:

| Status | Meaning |
| --- | --- |
| Implemented | The described behavior is implemented within the row's stated scope; this is not a claim of complete Windows compatibility. |
| Partial | Some parts are implemented, but functional limitations or unsupported cases remain. |
| Missing | The required runtime path or subsystem is absent. |
| Failing | An exercised path reproducibly fails in this checkout, even if other parts of the feature work. |
| Unverified | Evidence is insufficient to assess workload compatibility; this is not synonymous with missing implementation. |
| Unsupported | The execution path is explicitly rejected or outside the supported Windows runtime boundary. |
| Verified | Exercised by the recorded local acceptance tests or an explicitly described probe. |
| Model-dependent | Available only with a CPU model advertising the relevant feature and appropriate CPU state. |

## Executive Summary

Windows ARM64 shares Qiling's Windows PE loader, Win32 hook collection,
filesystem/registry abstractions, and process components with Windows x64.
It is **not at general application-compatibility parity** with the x64 path.

The verified ARM64 workload is a native MSVC console executable built with
`/MT`, using normal CRT startup and its statically linked `printf`, printing
`Hello, World!`, and terminating with guest exit status zero. Normal execution
and cold/warm DLL cache runs passed with both Release and Debug backends.

The x64-only selection contains 28 cases, tested on **both Release and Debug**.
Each configuration produced **23 passes, 3 errors, 2 skips, and no timeouts**.
The selected x64 suite is **not green**.

The measured x64 advantage is broader passing coverage: CRT console output,
dynamic C++ runtime/type operations, TLS/FLS, clipboard, packed-PE execution,
shellcode, and one emulated driver/IOCTL test. Caught C++ exceptions and software
SEH fail, and the DLL-cache metadata test fails. ARM64's narrower `/MT`
and cold/warm-cache acceptance is verified. Several x64 passes tolerate
DLL-initialization errors, so their pass counts must not be equated with ARM64's
stricter startup contract.

**Assessment boundary:** the architectures have different workload coverage and
Windows DLL versions. Passing test counts demonstrate specific capabilities,
not equivalent application coverage or complete Windows compatibility.

The default ARM64 CPU is **Cortex-A72**, not an abstract "all ARM instructions"
processor. Unicorn also exposes Cortex-A53, Cortex-A57, and a synthetic `MAX`
model. Features enabled only by `MAX` are not automatically available to the
default Windows ARM64 workload.

## Measured x64 Suite Results

### Selection and Outcomes

Coverage includes x64 PE loading and execution, C++ runtime behavior and
exceptions, one driver/IOCTL sample, shellcode, pointer access, and Windows
structure helpers. x86, DOS, and x86 debugger tests are outside this assessment.

| Backend | Selected | Passed | Errors | Skipped | Timed out |
| --- | --- | --- | --- | --- | --- |
| Release | 28 | 23 | 3 | 2 | 0 |
| Debug | 28 | 23 | 3 | 2 | 0 |

Every test has the same outcome on both backends:

| Test group | Cases | Outcome per backend |
| --- | --- | --- |
| x64 PE tests | 10 | 9 pass; DLL-cache test errors. |
| x64 C++ / exception tests | 6 | 4 pass; caught C++ exceptions and software SEH error. |
| x64 driver / IOCTL sample | 1 | Pass, with tolerated initialization bailouts. |
| x64 PE shellcode and pointer access | 2 | Both pass. |
| Windows x64 structure helpers | 9 | 7 pass; 2 `broken wchar implementation` skips. |

### Exact Failing Cases

| Test | Observed error on both backends | Interpretation |
| --- | --- | --- |
| `test_pe.PETest.test_pe_win_x8664_libcache` | `AssertionError: 0 != 2`: two `msvcrt.dll` command-line records are expected, but the loader stores an empty tuple. | x64 cache-metadata compatibility fails; ARM64 cold/warm execution is verified. This does not prove all x64 cached execution is unusable. |
| `test_windows_cpp_x8664.CppTests_x8664.test_soft_cppex` | `UC_ERR_EXCEPTION` on `FXSAVE` in `ntdll.dll`, with its destination misaligned by 8 bytes. | Caught x64 C++ exception recovery fails. ARM64 exception unwinding is explicitly unimplemented. |
| `test_windows_cpp_x8664.CppTests_x8664.test_soft_seh` | The same misaligned `FXSAVE` destination and CPU exception. | x64 software SEH recovery fails. Neither architecture has verified full SEH support. |

The alignment defect originates in the x64 EXE entry stack: the loader
initializes `RSP % 16` to zero, whereas normal Win64 function entry expects
eight after the pushed return address. Controlled checks confirm that the
entry-stack correction restores the expected exception-test behavior and that
`FXSAVE` works on an aligned destination. This is an unresolved Qiling ABI
defect, **not missing FXSAVE support in Unicorn**. ARM64 requires 16-byte SP
alignment and has a separate missing-unwinder limitation.

The cache error is a contract mismatch: the loader stores an empty command-line
tuple, but the test requires two records for `_acmdln` and `_wcmdln`. This is
unrelated to instruction-set support.

The two skipped tests are `StructTestWindows.test_wchar` and
`StructTestWindows.test_wchar_array`. They are decorated with
`unittest.skip('broken wchar implementation')`; they are not x64 runtime passes.

### Qualifications on Passing Cases

- `test_cpp_helloworld` and `test_cpp_types` pass with the dynamic C++ runtime.
   The latter checks RTTI, casts, virtual methods, and destruction. This supports
   those specific C++ features, not all C++ exception behavior.
- `test_cppex_unhandled_filtered` and `test_cppex_unhandled_unfiltered` pass their
   respective output and abnormal-exit assertions. They do not establish caught
   exception recovery, which fails in the other two exception tests.
- The x64 Hello World, command-line, and custom API cases pass while logging a
   tolerated `msvcrt.dll` initialization bailout. Return-from-main cases tolerate
   `mscoree.dll` and `ucrtbase.dll` initialization bailouts.
- The driver test passes its driver-object/IOCTL assertions while logging
   initialization bailouts for `mscoree.dll`, `ucrtbase.dll`, `symcryptk.dll`, and
   `ntoskrnl.exe`. It does not demonstrate a fully initialized Windows kernel.
- Passing runs also log unimplemented Python API hooks, such as `EncodePointer`
   or `DecodePointer`. The x64 policy is permissive and may continue into native
   guest DLL code. The tests use the default x64 failure policy.

## Windows Feature Parity

The status columns assess each architecture separately, within the behavior
described in the row. **Unverified** identifies an evidence gap, not a missing
implementation. **Failing** takes precedence when a tested path has a known error.

| Feature | x64 status | ARM64 status | Windows x64 guest | Windows ARM64 guest | Parity / qualification |
| --- | --- | --- | --- | --- | --- |
| PE32+ machine selection | **Implemented** | **Implemented** | Verified across the selected AMD64 fixtures. | Native AA64 path, verified for the `/MT` sample. | Different ISAs; sharing 64-bit pointers does not make DLLs interchangeable. |
| Main EXE mapping and relocation | **Implemented** | **Implemented** | Shared existing PE loader. | Shared loader with ARM64 validation; real forced DIR64 relocation and IAT contents tested. | Implemented for the exercised paths, not arbitrary PE compatibility. |
| Native Windows DLL loading | **Implemented** | **Implemented** | AMD64 dependencies use the shared PE loader. | Native AA64 dependencies supported, including validated ARM64X default views. | Architecture-specific DLLs are required; successful loading does not imply complete initialization or API compatibility. |
| Static CRT console application | **Unverified** | **Implemented** | A same-source MSVC `/MT` comparison was not run; the legacy x64 Hello World imports `msvcrt.dll`. | Verified normal MSVC `/MT` startup, static `printf`, output, and termination. | Do not label the dynamically linked x64 fixture as `/MT` coverage. |
| Dynamic CRT application | **Partial** | **Failing** | CRT console output and dynamic C++ output/type tests pass; some other CRT initializations are tolerated failures. | Explicit loading of the acquired `ucrtbase.dll` fails during initialization. | Concrete broader x64 workload coverage, not universal dynamic-CRT support; ARM64 `/MD` is outside the supported workload. |
| C++ runtime/type features | **Implemented** | **Unverified** | C++ Hello World, RTTI, casts, virtual methods, and destruction assertions pass. | No corresponding ARM64 C++ integration suite was implemented or run. | x64 has verified coverage; ARM64 is unverified rather than automatically incapable of every C++ operation. |
| Scalar function calling convention | **Implemented** | **Implemented** | Microsoft x64 scalar register/stack convention. | Windows ARM64 scalar convention: X0-X7, stack arguments, X0 result, LR return. | ARM64 integer/pointer calls tested; no blanket aggregate/FP callback ABI claim. |
| Process environment (TEB/PEB) | **Implemented** | **Implemented** | x64 segment-based TEB setup and 64-bit Windows structures. | X18 points at a reserved TEB region; PEB links and initial register/stack state tested. | Shared structures where applicable, architecture-specific initialization. |
| Stack and heap alignment | **Failing** | **Implemented** | Windows 64-bit heap alignment is 16 bytes; the x64 EXE entry-stack offset is incorrect and causes the observed exception-context misalignment. | 16-byte stack alignment and Windows heap alignment tested, including an actual exclusive load/store. | ARM64 stack/heap alignment is verified; the x64 entry-frame defect is an ABI issue, not missing instruction support. |
| Win32 API dispatch | **Implemented** | **Implemented** | Shared hooks; custom API test passes. Missing-hook warnings occur in passing runs under the permissive policy. | Same hook collection; unknown called APIs fail explicitly. | Dispatch is implemented; different failure policies mean pass counts are not directly comparable evidence of API completeness. |
| Required import diagnostics | **Partial** | **Implemented** | Existing more-permissive loader behavior remains. | Missing DLLs, names, ordinals, and unresolved required forwarders produce contextual errors. | Intentional behavior difference, not an x64 compatibility guarantee. |
| Forwarded imports and API sets | **Partial** | **Partial** | Existing loader implementation. | Required-forwarder resolution, ordinals, API-set targets, missing targets, and cycles tested. | API-set handling is a supported heuristic, not a complete Windows loader schema implementation. |
| DLL cache | **Failing** | **Implemented** | The cache test expects two `msvcrt.dll` command-line records but receives zero. Uncached command-line test passes. | Cold/warm execution verified with real cached payloads, per-process state, and exact cache-operation counts. | No cache parity claim until the x64 metadata contract is resolved. |
| Required DLL initialization error handling | **Partial** | **Implemented** | Observed bailouts in six otherwise-passing cases, including Hello World and the driver sample. | Failures in required ARM64 initialization are surfaced. | Status rates error handling, not successful initialization of every DLL; shared system-DLL policies still apply. |
| Main module filename | **Implemented** | **Implemented** | Loader-owned guest path, separate from host source path. | Same path contract, including a sample built outside rootfs; A/W behavior tested. | Shared guest-path handling avoids exposing an invalid host-to-rootfs conversion. |
| Threads and contexts | **Partial** | **Partial** | Existing simple Windows thread manager. | ARM64 entry registers, separate TEB, and full Unicorn context save/restore implemented and tested. | Not a promise of general Windows scheduler or multithreaded application compatibility. |
| TLS and FLS | **Implemented** | **Unverified** | Both dedicated x64 TLS and FLS tests pass. | Basic per-thread state exists; no equivalent TLS/FLS executable pair was run for ARM64. | Verified x64 coverage exceeds ARM64's current test evidence. |
| Packed PE execution | **Implemented** | **Unverified** | The x64 UPX-packed file fixture passes. | No equivalent ARM64 packed-PE integration test was run. | ARM64 remains unverified for this workflow. |
| Clipboard | **Implemented** | **Unverified** | The x64 clipboard test, using debug CRT imports, passes. | Shared hook exists, but no ARM64 clipboard executable test was run. | This is clipboard API coverage, not general GUI parity. |
| Process exit code | **Implemented** | **Implemented** | `ExitProcess` records the DWORD status before stopping. | Same behavior; real zero exit observed and nonzero/truncation cases tested. | An arbitrary emulator stop alone is not accepted as successful termination. |
| Files, handles, environment, registry | **Partial** | **Partial** | Existing shared hook implementations. | Reuses those implementations for the static CRT path. | Partial OS modeling; behavior beyond the exercised path remains API-dependent. |
| Hardware enumeration | **Unverified** | **Unverified** | Registry-backed hardware descriptions are readable; general enumeration/API coverage is unverified. | Shared registry reader; no equivalent hardware-enumeration workload verified. | Reading saved descriptions does not implement devices, drivers, or a Windows kernel. |
| Runtime function-table lookup | **Implemented** | **Partial** | Existing AMD64 12-byte records and lookup paths. | ARM64 8-byte records, packed/full-xdata function lengths, and lookup hooks tested. | Metadata lookup is not exception unwinding. Unsupported ARM64 entries raise when queried. |
| Exception unwinding / SEH | **Failing** | **Missing** | Unhandled filtered/unfiltered C++ tests pass; caught C++ and software SEH tests fail at misaligned `FXSAVE`. | `RtlVirtualUnwind` explicitly raises not-implemented. | x64 has partial measured support, not full exception recovery. ARM64 full SEH/C++ exceptions remain unsupported. |
| ARM64X / ARM64EC | **Unsupported** | **Partial** | No promised alternate-view transformation or ARM64EC execution within an x64 guest. | Validated AA64 native default views of acquired ARM64X DLLs are accepted. ARM64EC/alternate-view execution is unsupported. | ARM64X is a PE/ABI packaging format, not a separate ARM instruction set. |
| Windows ARM32 | **Unsupported** | **Unsupported** | Not implied by x86/x64 guest support. | No Windows ARM32 calling-convention/runtime selection. | Unsupported even though Unicorn has A32/T32 CPU backends. |
| GUI / desktop applications | **Unverified** | **Unverified** | Clipboard and shellcode cases pass; no complete desktop application suite was run. | Shares hook code, but no GUI application milestone was implemented or verified. | Do not equate these API samples with general GUI compatibility. |
| Drivers / kernel-mode Windows | **Partial** | **Missing** | The `sioctl.sys` driver-object/IOCTL test passes, with logged initialization bailouts. | No supported native ARM64 driver environment. | One emulated driver sample is not a Windows kernel or broad driver compatibility. |
| .NET / CLR | **Unverified** | **Unsupported** | DLL names and hooks do not establish a complete managed runtime. | Managed dependencies are outside the supported path; `mscoree.dll` is not force-loaded for native C. | General .NET applications are not claimed supported on either side by this audit. |
| Entire Windows boot / system emulation | **Missing** | **Missing** | Not provided by this Qiling user-program workflow. | Not provided. | No Windows VM, kernel, or hardware-platform emulation parity is claimed. |

### Gap Priorities

1. **Resolve the x64 cache-metadata mismatch.** The cache test errors on both
   backends.
2. **Correct the x64 process-entry stack layout.** The controlled return-slot
   adjustment identifies the source of the misaligned `FXSAVE` destination.
   A production fix must preserve caught exceptions, return-from-main behavior,
   and ARM64 stack alignment, not skip the save or weaken the tests.
3. **Separate permissive x64 success from strict startup parity.** Resolve or
   explicitly characterize tolerated DLL-initialization bailouts before claiming
   that these x64 passes represent complete Windows initialization.
4. **Expand ARM64 workloads deliberately.** Dynamic CRT and C++ runtime tests,
   TLS/FLS, clipboard, and packed PE are the next useful parity measurements.
   Full exception unwinding and driver support are larger missing subsystems.
5. **Implement missing ARM64 subsystems before claiming full parity.** Runtime
   function-table lookup is not exception unwinding, and shared Win32 hooks do
   not provide a kernel or general driver compatibility.

The cache and x64 entry-stack defects are unresolved.

## CPU Compatibility Limits

Windows x64 executes AMD64 instructions; Windows ARM64 executes A64. Unicorn's
separate A32/Thumb and Cortex-M/R capabilities do not provide Windows ARM32
support. Windows API parity therefore does not imply equivalent instruction-set
coverage or compatibility with every binary built for either architecture.

ARM64 application compatibility depends on the CPU model as well as OS support:

| ARM64 capability | Default Cortex-A72 | Explicit MAX | Assessment limit |
| --- | --- | --- | --- |
| Base A64 integer, scalar FP32/FP64, and NEON | Implemented; `/MT` workload verified. | Implemented. | Representative arithmetic, FP64, and vector results checked, not complete ISA conformance. |
| Exclusive atomics, CRC32, AES/PMULL, SHA-1/SHA-256 | Available. | Available. | Representative instructions execute; atomic memory results checked. Crypto acceptance is not full cipher/hash verification. |
| LSE, FP16 arithmetic, integer dot product, SHA-512/SHA-3, RCpc loads, RNDR | Not available. | Selected extensions implemented. | Representative instructions execute on MAX; `CASAL` memory results checked. No complete Windows application coverage on MAX is claimed. |
| SM3/SM4, RDM, FHM, FCMA, JSCVT | Not advertised. | Enabled in source. | No independent runtime verification in this assessment. |
| PAC and BTI protection | No active protection feature. | Instruction/decoder paths exist. | Pointer signing, authentication, and branch-target enforcement are unverified; hint execution can be a NOP. |
| SVE, SVE2, SME/SME2, MTE, BF16, I8MM | Not usable as supported extensions here. | No usable exposed support established in this checkout. | SVE decoder presence does not establish public runtime support; representative SVE/MTE/BF16/I8MM instructions fail. |

MAX is a synthetic model, not complete ARMv8.x or ARMv9 conformance. No
exhaustive x64 ISA survey was performed, so this is not a one-to-one comparison
of x64 SIMD extensions with ARM64 SIMD extensions. Guest FP/SIMD execution also
does not establish floating-point, vector, aggregate, or variadic API-hook ABI
parity; the stated Windows ARM64 ABI coverage is scalar integer/pointer calls.

## Verification Boundary

Recorded application evidence includes:

- Normal `/MT` Hello World, on both Release and Debug local backends.
- Cold cache creation and warm restoration of the three required DLLs, with
   actual CRT execution, output, and guest exit status checked on every run.
- Passing Windows ARM64 acceptance on Debug (109 tests) and Release, plus
   passing native CTest, CPU-model, and ARM64 Linux regression checks.
- Focused x86/x64 calling-convention, process-state, heap, and import
   regression checks.
- The x64-only audit: 28 selected cases per backend, with 23 passes, 3 errors,
   and 2 skips. The three failing cases prevent a full x64 compatibility claim.

These checks are workload evidence, not exhaustive API or ISA conformance.
ARM64 dynamic CRT initialization, alternate ARM64EC execution, full exception
unwinding, GUI applications, drivers, and general application compatibility
are outside the verified workload. Neither architecture provides a booted
Windows system or general hardware emulation through this user-program path.

## Source References

These links refer to the checked-out implementation and tests, rather than a
generic upstream feature list:

- [Windows architecture selection and API dispatch](../Qiling/qiling/os/windows/windows.py).
- [PE loader, native-view validation, imports, and metadata](../Qiling/qiling/loader/pe.py).
- [Windows ARM64 calling convention](../Qiling/qiling/cc/arm.py).
- [Windows thread state](../Qiling/qiling/os/windows/thread.py).
- [Windows runtime-function lookup and explicit ARM64 unwind rejection](../Qiling/qiling/os/windows/dlls/ntdll.py).
- [Qiling ARM64 register/CPU abstraction](../Qiling/qiling/arch/arm64.py).
- [Focused Windows ARM64 tests](../Qiling/tests/test_windows_arm64.py).
- [Real PE and cached acceptance tests](../Qiling/tests/test_pe.py).
- [x64 C++ and exception tests](../Qiling/tests/test_windows_cpp_x8664.py).
- [Driver tests, including the x64 IOCTL sample](../Qiling/tests/test_pe_sys.py).
- [PE shellcode and pointer tests](../Qiling/tests/test_peshellcode.py).
- [Windows structure tests and existing wchar skips](../Qiling/tests/test_struct.py).
- [Qiling CPU model identifiers](../Qiling/qiling/arch/models.py).
- [Unicorn ARM64 model identifiers](../Unicorn/include/unicorn/arm64.h).
- [ARM64 CPU feature configuration](../Unicorn/qemu/target/arm/cpu64.c).
- [A64 instruction decoding and feature gates](../Unicorn/qemu/target/arm/translate-a64.c).
- [Native ARM64 tests, including the misleadingly named CASAL test](../Unicorn/tests/unit/test_arm64.c).
- [Microsoft: ARM64X default ARM64 view](https://learn.microsoft.com/en-us/windows/arm/arm64x-pe).
- [Microsoft: Windows ARM64 ABI conventions](https://learn.microsoft.com/en-us/cpp/build/arm64-windows-abi-conventions).