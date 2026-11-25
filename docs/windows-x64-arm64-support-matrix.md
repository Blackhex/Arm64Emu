# Windows x64 / ARM64 Feature Parity Assessment

Audited: 2026-09-27.

Source revisions: parent `c49332bdc5a6dd79159d03e144b91b15b6eb50e1`, Qiling
`b977f16175ac3e0d2c5fd07d946ab3ce423a7a0a`, and Unicorn
`8e9c1125296fa0631e48cbcc76be1a8b5f9fa745` (local 2.1.4 source bindings).

> **Evidence boundary:** The workload results and "Verified" labels below were
> audited before the Windows-only cutover and have not been re-audited row by
> row. The current pytest Smoke, Deep and Certification tiers, including all 36
> ARM64EC compound exception rows per backend, have since passed at controller
> level on Release and Debug; see the
> [final local acceptance](testing-overview.md#final-local-acceptance). The
> mixed-stack C++ exception row was later recharacterized on MSVC 14.52; see
> [Explicit ARM64EC Hybrid Scope](#explicit-arm64ec-hybrid-scope).
>
> The mixed exception matrix was recharacterized on 2026-11-24 at Qiling
> `a9c54ec7` / Unicorn `4c3596a6`; its exact evidence is recorded in the SP3
> spec Amendments and evidence root.

## Scope and Reading Guide

This assessment describes Arm64Emu, not the compatibility of Microsoft Windows
itself or every upstream Qiling/Unicorn release. Both guest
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

The ARM64 C Hello World is verified with both static `/MT` and dynamic `/MD`
linkage on Cortex-A72. The dynamic case uses Windows 11 UCRT 10.0.22621.7582,
normal CRT startup, successful required CRT initialization, native formatting,
and observed zero-status process termination. Uncached and cold/warm-cache runs
pass on both Release and Debug backends.

ARM64 C++ is also verified on Cortex-A72 with both `/MT` and `/MD` across the
selected workloads: console output, allocation, RTTI and cross-casts, virtual
dispatch, object lifetime, and standard `/EHsc` typed and nested catches,
cross-function unwinding, rethrow identity, RAII destruction, and incomplete
constructor cleanup. Each backend passes 78 C++ tests plus the full 24-record
exclusive cache matrix. This is bounded workload evidence, not general C++,
software SEH, unhandled-exception parity, exhaustive unwind-format coverage, or
full Windows application parity.

Windows ARM64EC has measured Stage 1 foundation, Stage 2 runtime/cache and Stage
3 compound standard C++ exception evidence in explicit hybrid mode. The Stage 3
matrix, characterized on MSVC 14.52.37025, covers 12 `/MT`/`/MD`, `/Od`/`/O2`
and topology identities in uncached, cold and warm modes on Cortex-A72 and both
local backends, for 72 official guest records. The three no-CRT foundation
arrangements and six normal runtime/type identities remain separate regression
sets. This is bounded workload evidence, not unrestricted parity.

The TSVC Phase 1 harness has passing static and host-tool Smoke/Deep selections
on both backends, but no TSVC guest-runtime variant is accepted. All sixteen
baseline attempts stopped at documented harness prerequisites before checksum
or dynamic coverage evidence. This leaves TSVC compatibility **unverified**;
it is not evidence that a candidate emulator defect exists or does not exist.
See the [Phase 1 baseline](superpowers/tsvc-phase-1-baseline.md).

The x64-only selection contains 28 cases, tested on **both Release and Debug**.
Each configuration produced **26 passes, zero failures or errors, two skips,
and no timeouts**. The selected x64 suite passes with the documented skips.

The measured x64 advantage is broader passing coverage: CRT console output,
software SEH, TLS/FLS, clipboard, packed-PE execution, shellcode, and one
emulated driver/IOCTL test. x64 DLL-cache metadata and command-line behavior
pass. ARM64 now has verified `/MT` and native `/MD` C acceptance plus bounded
C++ runtime and standard `/EHsc` coverage on both backends, but that is still
materially narrower than the current x64 workload. Several x64 passes tolerate
DLL-initialization errors, so pass counts are not equivalent to strict startup
or general Windows compatibility.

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
| Release | 28 | 26 | 0 | 2 | 0 |
| Debug | 28 | 26 | 0 | 2 | 0 |

Every test has the same outcome on both backends:

| Test group | Cases | Outcome per backend |
| --- | --- | --- |
| x64 PE tests | 10 | All pass; some runs tolerate DLL-initialization errors. |
| x64 C++ / exception tests | 6 | All pass, including caught C++ exceptions and software SEH. |
| x64 driver / IOCTL sample | 1 | Pass, with tolerated initialization bailouts. |
| x64 PE shellcode and pointer access | 2 | Both pass. |
| Windows x64 structure helpers | 9 | 7 pass; 2 `broken wchar implementation` skips. |

### Cache and Exception Coverage

| Test | Verified behavior |
| --- | --- |
| `test_pe.PETest.test_pe_win_x8664_libcache` | Cold metadata contains both command-line records; warm execution uses the current narrow/wide command line and satisfies cache-hit/no-save assertions. |
| `test_windows_cpp_x8664.CppTests_x8664.test_soft_cppex` | Caught C++ exceptions complete all 14 success checks with no failure markers and exit status zero. |
| `test_windows_cpp_x8664.CppTests_x8664.test_soft_seh` | Software SEH completes all four success checks with no failure markers and exit status zero. |

The x64 EXE entry frame provides a return slot and shadow space with
`RSP % 16 == 8`. Dependency CPU contexts are restored independently of that
frame. ARM64 retains 16-byte SP alignment, but its full exception unwinder is
unimplemented. Passing the x64 exception samples does not establish complete
Windows exception compatibility.

The two skipped tests are `StructTestWindows.test_wchar` and
`StructTestWindows.test_wchar_array`. They are decorated with
`unittest.skip('broken wchar implementation')`; they are not x64 runtime passes.

### Qualifications on Passing Cases

- `test_cpp_helloworld` and `test_cpp_types` pass with the dynamic C++ runtime.
   The latter checks RTTI, casts, virtual methods, and destruction. This supports
   those specific C++ features, not all C++ exception behavior.
- `test_cppex_unhandled_filtered` and `test_cppex_unhandled_unfiltered` pass their
   respective output and abnormal-exit assertions. The caught C++ exception and
   software SEH tests also pass.
- The x64 Hello World, command-line, and custom API cases pass while logging a
   tolerated `msvcrt.dll` initialization bailout. The DLL cache test passes while
   logging `mscoree.dll`, `msvcrt.dll`, and `ucrtbase.dll` initialization bailouts.
   Return-from-main cases tolerate `mscoree.dll` and `ucrtbase.dll` initialization
   bailouts.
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
| Native Windows DLL loading | **Implemented** | **Implemented** | AMD64 dependencies use the shared PE loader. | Native AA64 dependencies are supported, including validated ARM64X default views. | Architecture-specific DLLs are required; successful native-view loading does not imply complete initialization, ARM64EC alternate-view execution, or API compatibility. |
| Static CRT console application | **Unverified** | **Implemented** | A same-source MSVC `/MT` comparison was not run; the legacy x64 Hello World imports `msvcrt.dll`. | Verified normal MSVC `/MT` startup, static `printf`, output, and termination. | Do not label the dynamically linked x64 fixture as `/MT` coverage. |
| Dynamic CRT application | **Partial** | **Partial** | CRT console output and dynamic C++ output/type tests pass; some other CRT initializations are tolerated failures. | One native C `/MD` workload and the selected `/MD` C++ workloads are verified on Cortex-A72 with Windows 11 UCRT 10.0.22621.7582, normal CRT startup, successful required initialization, native formatting, zero exit status, and uncached plus cold/warm cache passes on Release and Debug. | x64 still has broader verified dynamic-CRT workload coverage; ARM64 broad CRT compatibility outside the selected C and C++ workloads remains unverified. |
| C++ runtime/type features | **Implemented** | **Implemented** | C++ Hello World, RTTI, casts, virtual methods, and destruction assertions pass. | Native ARM64 C++ output, allocation, RTTI and cross-casts, virtual dispatch, and object lifetime are verified with both `/MT` and `/MD` on Cortex-A72 across the selected workloads and cache modes on Release and Debug. | Implemented within the selected workloads; this is not a claim of general STL, threading, or arbitrary-application compatibility. |
| Scalar function calling convention | **Implemented** | **Implemented** | Microsoft x64 scalar register/stack convention. | Windows ARM64 scalar convention: X0-X7, stack arguments, X0 result, LR return. | ARM64 integer/pointer calls tested; no blanket aggregate/FP callback ABI claim. |
| Process environment (TEB/PEB) | **Implemented** | **Implemented** | x64 segment-based TEB setup and 64-bit Windows structures. | X18 points at a reserved TEB region; PEB links and initial register/stack state tested. | Shared structures where applicable, architecture-specific initialization. |
| Stack and heap alignment | **Implemented** | **Implemented** | Ordinary x64 EXEs receive a return slot and shadow space with RSP modulo 16 equal to 8; Windows heap alignment is 16 bytes. | 16-byte stack and heap alignment tested, including exclusive load/store. | x64 EXE, dependency-call, and ARM64 entry requirements remain distinct; return-from-main modes pass. |
| Win32 API dispatch | **Implemented** | **Implemented** | Shared hooks; custom API test passes. Missing-hook warnings occur in passing runs under the permissive policy. | Same hook collection; unknown called APIs fail explicitly. | Dispatch is implemented; different failure policies mean pass counts are not directly comparable evidence of API completeness. |
| Required import diagnostics | **Partial** | **Implemented** | Existing more-permissive loader behavior remains. | Missing DLLs, names, ordinals, and unresolved required forwarders produce contextual errors. | Intentional behavior difference, not an x64 compatibility guarantee. |
| Forwarded imports and API sets | **Partial** | **Partial** | Existing loader implementation. | Required-forwarder resolution, ordinals, API-set targets, missing targets, and cycles tested. | API-set handling is a supported heuristic, not a complete Windows loader schema implementation. |
| DLL cache | **Implemented** | **Implemented** | Cache metadata, custom validator invocation, cold/warm command-line values, and per-process pointer reconstruction are verified. | Cold/warm execution verified with real payloads, per-process state, and exact cache-operation counts. | Verified for the exercised cache contract and workloads, not arbitrary DLL compatibility. |
| Required DLL initialization error handling | **Partial** | **Implemented** | Observed bailouts in seven otherwise-passing cases, including Hello World, the DLL cache test, and the driver sample. | Failures in required ARM64 initialization are surfaced. | Status rates error handling, not successful initialization of every DLL; shared system-DLL policies still apply. |
| Main module filename | **Implemented** | **Implemented** | Loader-owned guest path, separate from host source path. | Same path contract, including a sample built outside rootfs; A/W behavior tested. | Shared guest-path handling avoids exposing an invalid host-to-rootfs conversion. |
| Threads and contexts | **Partial** | **Partial** | Existing simple Windows thread manager. | ARM64 entry registers, separate TEB, and full Unicorn context save/restore implemented and tested. | Not a promise of general Windows scheduler or multithreaded application compatibility. |
| TLS and FLS | **Implemented** | **Unverified** | Both dedicated x64 TLS and FLS tests pass. | Basic per-thread state exists; no equivalent TLS/FLS executable pair was run for ARM64. | Verified x64 coverage exceeds ARM64's current test evidence. |
| Packed PE execution | **Implemented** | **Unverified** | The x64 UPX-packed file fixture passes. | No equivalent ARM64 packed-PE integration test was run. | ARM64 remains unverified for this workflow. |
| Clipboard | **Implemented** | **Unverified** | The x64 clipboard test, using debug CRT imports, passes. | Shared hook exists, but no ARM64 clipboard executable test was run. | This is clipboard API coverage, not general GUI parity. |
| Process exit code | **Implemented** | **Implemented** | `ExitProcess` records the DWORD status before stopping. | Same behavior; real zero exit observed and nonzero/truncation cases tested. | An arbitrary emulator stop alone is not accepted as successful termination. |
| Files, handles, environment, registry | **Partial** | **Partial** | Existing shared hook implementations. | Reuses those implementations for the static CRT path. | Partial OS modeling; behavior beyond the exercised path remains API-dependent. |
| Hardware enumeration | **Unverified** | **Unverified** | Registry-backed hardware descriptions are readable; general enumeration/API coverage is unverified. | Shared registry reader; no equivalent hardware-enumeration workload verified. | Reading saved descriptions does not implement devices, drivers, or a Windows kernel. |
| Runtime function-table lookup | **Implemented** | **Partial** | Existing AMD64 12-byte records and lookup paths. | ARM64 8-byte records, packed/full-xdata function lengths, and lookup hooks tested. | Metadata lookup is not exception unwinding. Unsupported ARM64 entries raise when queried. |
| Exception unwinding / SEH | **Partial** | **Partial** | Unhandled filtered/unfiltered C++ tests, caught C++ exceptions, and software SEH pass. | Standard `/EHsc` typed and nested catches, cross-function unwinding, rethrow identity, RAII destruction, and incomplete-constructor cleanup are verified with both `/MT` and `/MD` in `/Od` and `/O2`, including uncached and cold/warm-cache execution on both backends. Broad CRT exceptions, software SEH, unhandled-exception parity, and broader unwind-format compatibility remain unverified or unsupported. | x64 has broader measured exception coverage; ARM64 verifies the selected standard C++ exception workloads, not full Windows exception compatibility. |
| ARM64X / ARM64EC | **Partial** | **Partial** | Ordinary x64 mode only; the native x64 column does not cover ARM64EC execution or alternate Arm64X view selection. | Native AA64 default-view loading only; the native ARM64 column does not cover ARM64EC code paths. | ARM64X is a PE/ABI packaging format, not a separate ARM instruction set. The separate explicit hybrid mode is measured below; these native columns do not claim ARM64EC execution as a native ARM64 feature. |
| Windows ARM32 | **Unsupported** | **Unsupported** | Not implied by x86/x64 guest support. | No Windows ARM32 calling-convention/runtime selection. | Unsupported even though Unicorn has A32/T32 CPU backends. |
| GUI / desktop applications | **Unverified** | **Unverified** | Clipboard and shellcode cases pass; no complete desktop application suite was run. | Shares hook code, but no GUI application milestone was implemented or verified. | Do not equate these API samples with general GUI compatibility. |
| Drivers / kernel-mode Windows | **Partial** | **Missing** | The `sioctl.sys` driver-object/IOCTL test passes, with logged initialization bailouts. | No supported native ARM64 driver environment. | One emulated driver sample is not a Windows kernel or broad driver compatibility. |
| .NET / CLR | **Unverified** | **Unsupported** | DLL names and hooks do not establish a complete managed runtime. | Managed dependencies are outside the supported path; `mscoree.dll` is not force-loaded for native C. | General .NET applications are not claimed supported on either side by this audit. |
| Entire Windows boot / system emulation | **Missing** | **Missing** | Not provided by this Qiling user-program workflow. | Not provided. | No Windows VM, kernel, or hardware-platform emulation parity is claimed. |

### Explicit ARM64EC Hybrid Scope

This table describes only `--windows-arm64ec` with the dedicated runtime profile,
not ordinary native x64 or ARM64 mode.

| Hybrid feature | Status | Verified boundary |
| --- | --- | --- |
| Normal C/C++ startup and types | **Verified** | Six `/MT` and `/MD` runtime identities on A72, Release and Debug; successful required initialization, native body/lifetime evidence and normal exit. |
| Hybrid DLL cache | **Verified** | Uncached/cold/warm matrix, bounded `*.arm64ec-cache1` records, current-process reconstruction, no warm rewrite and rerun initialization; native `*.cache2` remains unchanged. |
| Mixed foundation | **Verified** | Mixed-image, EC EXE to x64 DLL and x64 EXE to EC DLL; separate uncached and cache regression records. |
| Mixed-stack C++ exceptions | **Verified** | Twelve identities cover both throw/catch directions, nested callbacks, bare-rethrow identity, RAII and incomplete-constructor cleanup across `/MT`/`/MD`, `/Od`/`/O2`, three topologies, uncached/cold/warm modes and both backends. |

The retained runtime build uses MSVC toolset `14.52.37025`, Windows SDK
`10.0.28000.0`, UCRT file version `10.0.22621.7582` with SHA-256
`5e693cedd61141542b3ba319cf24d91d2915ee27ed6b1a0b8e11b5d289359cf9`, and
VC runtime DLL file version `14.52.37029.0`. The mixed-stack C++ exception
matrix is characterized on the same toolset and SDK. Its x64-frame handler
cases stage the Build Tools 2026 `Microsoft.VC145.CRT` `vcruntime140_1.dll`,
file version `14.52.37029.0`, SHA-256
`8aff83cdb6989d2ab849429c9b08d9af0623d7c403149a7d4393ac559a4d741e`.
Certification on Release and Debug accepted exactly 72 official records, 36
per backend, from one private 12-identity build with all 1224 frozen inputs
unchanged. These are private fixture pins, not an arbitrary runtime-version
compatibility claim.

Before the Windows-only cutover, compatibility validation ran 831 Stage 1/2, 115 native ARM64 `/MT`, 50
native ARM64 `/MD`, 78 native ARM64 C++, 28 x64, 7 binding and 9 CPU/Linux tests,
plus 12 CTest executables per backend. The only skips were the two existing
`broken wchar implementation` structure tests. Per backend, independent
readback accepted 42 Stage 1/2 publications and 24 native C++ publications.
The official exception matrix separately accepted 36 records per backend, and
all 216 copy-only cleanup-identity, rethrow-identity and SIMD-high-half
corruptions were rejected. All 1032 frozen sources remained current.

The task now named `Test/Qiling/Windows ARM64EC Runtime/Debug` passed during Task
11. Its final command, OS exit and backend were independently attributed when
the output API was insufficient; concatenated terminal output was retained.
The six real CLI identities passed on both backends. Structural task checks do
not imply all seven runtime task variants were executed through VS Code.

Validation subprocesses used user-approved temporary performance-core affinity.
Default tasks, runtime policy and host-wide settings were unchanged, as were
the A72 guest, 300000000us public timeout, 10000000 assertion-runner instruction
count, 30000000us initializer limit and 600s hybrid child bound. Slower cores
under unrestricted scheduling can hit the initializer deadline; no
host-independent throughput guarantee is made.

### Gap Priorities

1. **Characterize tolerated DLL-initialization failures.** Passing x64 workloads
   do not establish complete Windows initialization or strict startup parity.
2. **Expand ARM64 workload coverage.** TLS/FLS, clipboard, packed PE, broader
   dynamic-CRT applications, and additional C++ library domains still need
   corresponding application tests.
3. **Broaden ARM64 exception coverage.** The selected standard C++ `/EHsc`
   workloads pass, but software SEH, unhandled-exception parity, and broader
   unwind-format compatibility remain out of scope.
4. **Keep kernel and driver claims bounded.** One x64 IOCTL sample and shared
   Win32 hooks do not establish general driver or hardware compatibility.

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
- Normal `/MD` Hello World on Cortex-A72, using Windows 11 UCRT 10.0.22621.7582,
   with successful required CRT initialization, native formatting, and observed
   zero-status termination on both Release and Debug.
- ARM64 C++ on Cortex-A72 with both `/MT` and `/MD`: 78 tests per backend, 24
   exclusive cache records per backend, native body evidence for normal main,
   `ExitProcess`, and the selected standard C++ exception roles in uncached,
   cold, and warm execution.
- Uncached dynamic execution plus cold cache creation and warm restoration of the
   required ARM64 dynamic CRT DLL set on both backends, with actual CRT
   execution, output, and guest exit status checked on every run.
- Pre-cutover Windows ARM64 acceptance on Release and Debug, including cache
   and entry-frame regressions, plus historical native CTest, CPU-model, and
   ARM64 Linux checks. Linux guest coverage is retired.
- Focused x86/x64 calling-convention, process-state, heap, and import
   regression checks.
- The x64-only audit: 28 selected cases per backend, with 26 passes and two
   unchanged wchar skips; no failures, errors, or timeouts.
- Windows ARM64EC Stage 1 foundation: three no-CRT compiler-built arrangements
   with nine exclusive uncached Cortex-A72 guest records per backend, exercising
   compiler-owned entry/exit/fast-forward/adjustor thunks, bounded signature
   examples including the tested eight-argument variadic fixture, shared Windows
   state, selected Arm64X views, required initializers, and observed exits.
- Windows ARM64EC Stage 3 compound exceptions on MSVC 14.52: 12 identities
   formed from both CRT linkages, both optimization levels and all three
   mixed-code topologies; each passed uncached, cold and warm execution on
   Release and Debug. Every record verifies all ten exception cases, native
   handler/unwind ownership, rethrow and cleanup identity, full-width
   checkpoint state, initialization, cache behavior, audit closure and
   qualified exit.
- TSVC Phase 1 static/build/fixture evidence on Release and Debug: 21 Smoke and
  29 Deep nodes passed per backend. The eight guest variants remain
  discovery-only because all sixteen runtime attempts were blocked before
  execution; no TSVC emulator capability is claimed.

These checks are workload evidence, not exhaustive API or ISA conformance.
ARM64 broad dynamic-CRT compatibility beyond the verified native C workload,
ARM64EC compatibility beyond the verified foundation, runtime/type and compound
exception identities, full exception unwinding,
GUI applications, drivers, and general application compatibility are outside
the verified workload. Neither architecture provides a booted Windows system
or general hardware emulation through this user-program path.

See the [compound exception completion report](superpowers/2026-09-27-windows-arm64ec-compound-exception-matrix-completion.md)
for the original MSVC 14.44 matrix, revisions, retained gates and evidence
roots, and the Amendments of the
[exception recharacterization spec](superpowers/specs/2026-11-22-arm64ec-exception-recharacterization-design.md#amendments)
for the MSVC 14.52 evidence.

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