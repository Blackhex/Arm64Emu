# Windows x64 PE Loader Regression Fixes

Date: 2026-09-10

Status: Written specification approved; implementation planning requested by the user.

## Goal

Resolve the three measured Windows x64 test errors in Qiling without losing
the verified Windows ARM64 static-CRT and DLL-cache behavior. Keep the fixes
in the shared PE loader and existing test surfaces. No Unicorn change is
indicated by the current evidence.

The acceptance target for the existing 28-case x64 selection is 26 passes,
zero failures or errors, two existing wchar skips, and zero timeouts on both
Release and Debug. The Windows ARM64 acceptance suite must also pass on both
backends, including normal execution and cold/warm DLL-cache execution.

## Scope

- Restore command-line metadata in serialized DLL-cache entries while retaining
  per-process reconstruction and support for caller-supplied cache objects.
- Establish a correct Windows x64 call frame for an ordinary EXE entry point,
  independently of dependency DLL initialization side effects.
- Preserve full CPU-context restoration around dependency DLL initialization,
  x86 behavior, ARM64 stack alignment, and existing return-from-main modes.
- Add focused regression coverage and update the current-state parity report
  from actual post-fix results.

Out of scope are resolving tolerated DLL-initialization bailouts, changing
missing-API policy, adding ARM64 dynamic-CRT or exception-unwinding support,
general Windows application compatibility, and unrelated loader refactoring.
The two existing wchar skips remain unchanged. Tests must not be weakened,
skipped, or redirected to bypass the failing paths.

## Verified Upstream Comparison

Current public Qiling HEAD and master resolve to
`86c927cb329993b14e2586e04d1dd7a90deee5fb`, which is also the parent of the local
ARM64 implementation commit `b599de3f07011cedb53a5d407a64713eca983204`.
The local Unicorn revision is `7c5db94191defc1e04a4f66f4eb1220903cba837`.

The unmodified upstream tests were executed locally with the same guest DLLs,
registry inputs, and Release/Debug Unicorn backends as the local audit. Actual
source imports and loaded backend paths were verified. This is a controlled
local comparison, not a claim about upstream CI.

| Test | Local Qiling | Upstream Release | Upstream Debug |
| --- | --- | --- | --- |
| `test_pe.PETest.test_pe_win_x8664_libcache` | Error: expected two command-line records, received zero. | Pass | Pass |
| `test_windows_cpp_x8664.CppTests_x8664.test_soft_cppex` | Error: misaligned FXSAVE destination. | Pass | Pass |
| `test_windows_cpp_x8664.CppTests_x8664.test_soft_seh` | Error: misaligned FXSAVE destination. | Pass | Pass |

Upstream replaces a supplied cache subclass with a new `QlPeCache`, so the
cache test's custom validator is not exercised there. Independent inspection
confirmed that its generated msvcrt cache contains both `_acmdln` and `_wcmdln`
records. The fix must preserve local cache-instance handling, not copy that
upstream blind spot.

Both loaders initialize a 16-byte-aligned stack before loading dependencies.
Upstream unwinds the successful DLL-call path without restoring its saved
register state, whereas the local loader restores the full CPU context.
Upstream's passing exception tests do not justify depending on its DLL-call
stack side effects. The local diagnostic correction to the EXE-entry stack
restored the expected exception outputs and status checks; an aligned FXSAVE
probe also succeeded. No missing Unicorn instruction is implicated.

## Alternatives Considered

1. **Restore metadata and explicitly frame x64 EXE entry: selected.** Retains
   the shared ARM64 improvements and makes entry correctness independent of
   which DLLs initialize successfully. Requires focused frame and cache tests.
2. **Reinstate upstream x86/x64 DLL-call cleanup.** More closely reproduces
   upstream state transitions, but leaves entry correctness coupled to DLL
   execution and introduces architecture-dependent context-restoration rules.
   This is not the chosen repair.

## Design

### DLL-Cache Metadata

The shared export-processing path already calls `set_cmdline`, which allocates
the current process's command line, patches its export pointer, and returns a
descriptor. Preserve these descriptors instead of discarding them. Each
descriptor contains the export name and its image-relative offset, not a
process-owned heap pointer. Collect descriptors from the actual exports rather
than special-casing msvcrt or assuming that every DLL has two records.

On a cold load, serialize the collected descriptors in `QlPeCacheEntry.cmdlines`.
Keep the existing five-field cache format, filename scheme, and public
boolean-or-cache-instance configuration. The metadata must describe the same
exports that were patched in the cached image.

On a warm load, continue to rebuild command-line pointers, import/export maps,
forwarders, and function metadata for the current emulator. Use a per-load
working image buffer; do not reuse a previous process's heap addresses or
depend on mutating a cache object's retained payload. A command-line change
between runs must be reflected in both narrow and wide exports.

Existing entries with empty command-line metadata remain readable: the PE
exports provide the information needed for reconstruction. Their presence must
not force a cache miss or weaken validation. New entries must contain correct
descriptors. Do not restore trust in serialized process-local maps just to
match upstream internals.

The existing cache subclass assertions must execute. Retain their checks for
two msvcrt command-line records, cache hits, and no unexpected warm-cache saves;
supplement them with guest-visible command-line checks where needed.

### x64 EXE-Entry Frame

Keep the stack initialization used before dependency loading unchanged. The
new frame applies only to `QL_ARCH.X8664` ordinary PE executables, after their
dependencies and imports are initialized and before the final `init_sp` is
recorded. It does not apply to a PE DLL target, driver target, shellcode, x86,
or ARM64. Use the existing driver/DLL distinctions in `QlLoaderPE.run`.

The entry contract is:

- `RSP % 16 == 8` at the EXE entry point, matching a Win64 callee after CALL.
- A reserved, initialized eight-byte return-address slot at RSP.
- Thirty-two bytes of writable shadow space immediately above that slot.
- All frame storage remains inside the mapped stack and does not overlap
  process structures or move the recorded stack bounds.
- The default return-slot placeholder is zero unless the existing configured
  stop policy installs a return sentinel. No new default exit policy is added.
- `init_sp` describes the final entry frame used by execution and stop handling.

Preserve `QL_STOP.STACK_POINTER` and `QL_STOP.EXIT_TRAP` return-from-main
behavior. The frame must be correct with no dependency initializer, a successful
initializer, or a tolerated failed initializer. It must not depend on register
or stack drift from any of those paths.

Do not subtract eight in the common stack initializer or generic calling
convention. Dependency native calls retain their own shadow-space and return
address handling. ARM64 SP remains 16-byte aligned, with LR-based returns.
Full CPU-context restoration on successful and failed dependency initialization
remains intact; repairing the EXE frame is not permission to leak DLL state.

### Error Handling and Compatibility

Keep existing x64 tolerated-DLL-error behavior and ARM64 required-DLL failure
diagnostics. Do not suppress FXSAVE exceptions, skip exception dispatch, fake
guest output or status, or substitute an emulator stop for normal completion.
If a proposed repair changes behavior outside these two contracts, investigate
that boundary before expanding scope.

## Verification

Use the existing test modules and helpers. Introduce a separate test file only
if no existing module is a suitable home. Implementation follows focused
red/green checks before the broader acceptance runs.

The Windows ARM64 acceptance selection comprises all of `test_windows_arm64`,
`test_pe.QLWinSingleTestHelperTests`,
`test_pe.PETest.test_pe_win_arm64_hello_static`, and
`test_pe.PETest.test_pe_win_arm64_hello_static_cached`, on each backend.

| Check | Required result |
| --- | --- |
| Three original failing x64 tests | Pass with their existing assertions on Release and Debug. |
| Cold DLL-cache metadata | Correct export-name/RVA descriptors; supplied cache validator is actually invoked. |
| Warm cache with different command lines | Both narrow and wide guest-visible values reflect the current process; no stale pointers or unexpected cache writes. |
| Warm cache with empty descriptor metadata | Existing cache format still loads and reconstructs current process state. |
| Synthetic x64 EXE entry | Correct return slot, writable shadow space, RSP alignment, and final init_sp without relying on DLL side effects. |
| Successful and failed dependency calls | Full CPU context restored and EXE-entry invariants preserved; failure policy unchanged. |
| Adjacent entry paths | Focused x86 and ARM64 stack/call tests remain green; DLL, driver, and shellcode paths do not receive the ordinary-EXE adjustment. |
| Existing x64 return-from-main modes | Both STACK_POINTER and EXIT_TRAP cases pass. |
| Full existing x64 selection | 26 passes, two unchanged wchar skips, zero failures/errors/timeouts on each backend. |
| Windows ARM64 acceptance | Full selected suite passes on both backends, including real /MT output, guest exit status, and cold/warm-cache checks. |

The existing x64 selection also covers the driver and shellcode workflows.
Focused synthetic tests cover architecture boundaries without requiring a new
Windows rootfs or broadening the feature scope. Do not alter guest DLLs or
fixtures to make the comparison pass. Verify actual local runtime imports and
backend selection for the final runs.

## Deliverables and Review Gate

Deliver the two loader corrections, their focused regressions, and an updated
feature-parity report. The report must retain explicit x64/ARM64 status columns
and its current-state, assessment-only scope: no setup walkthroughs or historical
comparisons. Update only claims supported by the completed verification; the
three repaired tests do not establish general Windows or exception parity.

This document specifies intended behavior, not completed implementation. User
review of this written specification precedes the implementation plan. No
runtime or test code changes are part of this design-document step.

## Relevant Sources

- [Shared PE loader](../../../Qiling/qiling/loader/pe.py).
- [Intel calling conventions](../../../Qiling/qiling/cc/intel.py).
- [Native-call helper](../../../Qiling/qiling/os/fcall.py).
- [PE cache and return-from-main tests](../../../Qiling/tests/test_pe.py).
- [x64 C++ and SEH tests](../../../Qiling/tests/test_windows_cpp_x8664.py).
- [ARM64 and shared Windows regression tests](../../../Qiling/tests/test_windows_arm64.py).
- [Current feature-parity assessment](../../windows-x64-arm64-support-matrix.md).