# Windows ARM64EC Parity: Mixed-Stack C++ Exceptions

Date: 2026-09-20

Status: The user explicitly approved this written Stage 3 specification and its
coordinator-assisted native-unwinding architecture before the characterization
plan. Compile-only exception characterization is complete, but no Stage 3
runtime exception implementation, guest execution, or acceptance result is
claimed.

## Goal And Baseline

Complete the remaining standard C++ exception obligations of the approved
[three-stage design](2026-09-14-windows-arm64ec-mixed-execution-design.md).
Both ARM64EC and x64 code must execute in the same emulated Windows process,
with exceptions crossing their frames in both directions, nested callbacks,
rethrow identity, RAII and incomplete-constructor cleanup.

Stage 2 runtime/type and cache support is integrated at parent `870b5117`,
documented at parent `f82468356c9a2ced1593979b130de35b45598a8c`, with Qiling
`f3ceecec9fe441796fd1cbe3d0290108abd656a3` and unchanged Unicorn
`8e9c1125296fa0631e48cbcc76be1a8b5f9fa745`. Its measured boundary is recorded
in the [support matrix](../../windows-x64-arm64-support-matrix.md).
Stage 1 and Stage 2 acceptance remain requirements, not substitutes for this stage.

General threading, GUI, drivers, managed runtimes, arbitrary applications,
general software-SEH workloads and unhandled-exception parity remain out of
scope. Windows mechanisms genuinely needed by the selected standard C++
exceptions are not excluded by that software-SEH workload boundary.

## Architecture And Alternatives

Use coordinator-assisted native unwinding. Real guest throw, language-handler,
dispatch, unwind and destructor bodies remain authoritative. Qiling supplies
validated operating-system boundaries, metadata lookup, ISA transitions and
context restoration; it must not fabricate catches, replay expected destructor
events, substitute Python CRT results, or execute guest x64 code on the host.

A fully guest-native dispatcher with more Windows internals was considered,
but would widen dependencies without removing the need for emulation-boundary
assistance. A Python exception bridge is rejected because it would not prove
the required native semantics. No second independent mixed-stack ledger is added.

Retain stable `process_arch=QL_ARCH.X8664`, the private A72 and x64 engines,
shared same-address memory, one active guest thread and nonrecursive execution.
The active ISA is execution state, not a change to the process-visible Windows ABI.

## Existing Owners

- [arm64ec.py](../../../Qiling/qiling/os/windows/arm64ec.py): consume the
  existing `HandoffFrame`, suspension and scheduled-call state during unwinding.
- [arm64ec_context.py](../../../Qiling/qiling/os/windows/arm64ec_context.py):
  register overlays and both-engine context restoration.
- [windows.py](../../../Qiling/qiling/os/windows/windows.py): explicit hybrid
  exception policy, validated target admission and continuation boundaries.
- [pe.py](../../../Qiling/qiling/loader/pe.py) and
  [pe_arm64ec.py](../../../Qiling/qiling/loader/pe_arm64ec.py): selected-view
  ownership, runtime-function tables, supplementary unwind extents and cache
  reconstruction. Preserve immutable canonical templates.
- Existing Windows API hooks provide only the required validated OS boundary;
  native ARM64 and ordinary x64 default policies remain separate.

New helper APIs belong to these owners or a focused adjacent module where that
reduces complexity. Their exact interfaces must be specified in the implementation
plan, not invented independently by later workers. Unrelated refactoring is excluded.

## ABI And Context Contract

Microsoft's [ARM64EC ABI](https://learn.microsoft.com/en-us/windows/arm/arm64ec-abi)
requires x64-compatible `CONTEXT` representation for both ISAs, with the
`ARM64EC_NT_CONTEXT` overlay. Native `ARM64_NT_CONTEXT` is not a substitute.
SDK layouts, field offsets and flags must be established by compile-time probes
and checked against the existing hybrid register mapping before enabling the policy.

Do not rely on blocked ARM64EC registers `x13`, `x14`, `x23`, `x24`, `x28`, or
`v16` through `v31` across context-bearing boundaries. Preserve the applicable
integer overlay, `x18` TEB identity and full x64 nonvolatile SIMD state.
Compiler entry thunks require full XMM6-XMM15 preservation, including high halves;
their `save_any_reg` family (`0xE7`) and `save_next` (`0xE6`) metadata matter.

The [ARM64 exception metadata contract](https://learn.microsoft.com/en-us/cpp/build/arm64-exception-handling)
defines packed/full unwind data, fragments, epilog scopes and custom context
opcodes including `MSFT_OP_EC_CONTEXT`. Select metadata by the validated code
range's ISA, not by the stable process architecture alone. Check versions,
sizes, alignment, indexes and ownership before use. Reject malformed metadata,
stale image registrations and plain native ARM64 ranges in the hybrid process.

## Boundary Transactions

Before a cross-ISA continuation changes state, validate context groups/flags,
layout, target executable ownership and ISA, thread identity, stack bounds and
alignment, and its relation to the existing handoff ledger. Apply engine-context,
active-ISA and ledger changes atomically. Rejection or restoration failure must
leave both engines and ledger unchanged; unsupported targets must not silently run.

Prune only frames actually abandoned by the validated unwind. Preserve older
callbacks and unrelated scheduled calls. Context groups not requested remain
unchanged. Validate unwind-to-call semantics from metadata/SDK evidence rather
than guessing from a return address. Within-ISA language and unwind operations
continue through the genuine guest bodies.

Exception behavior is disabled in the normal Stage 2 runtime profile. A separate
explicit exception profile enables only the targets and metadata needed by this
fixture set. Explicit user API overrides and default unsupported-policy behavior
retain their established precedence outside that profile.

## CRT Ownership Gate

Microsoft documents [separate CRT state and heap ownership](https://learn.microsoft.com/en-us/cpp/c-runtime-library/potential-errors-passing-crt-objects-across-dll-boundaries).
Identical compiler versions do not prove independent CRT instances can exchange
ownership. Do not assume exception storage is necessarily heap allocated.

Before enabling each new topology/linkage, inspect its actual build graph,
imports, exception metadata, compiler thunks and runtime roles. Establish the
intended storage, copy, destruction and deallocation owners from compiler/runtime
evidence. Then prove those owners during the first bounded real guest execution.
Do not claim an ownership combination until both characterization and execution pass.

For `/MD`, prove the shared runtime closure and actual helper ownership. For
mixed-image `/MT`, prove any claimed single CRT owner from the linked image.
For split-module `/MT`, prove compatible lifetime handling across the independent
runtime domains, including origin-owned cleanup where applicable. Do not hide a
failure by switching to `/MD`, replacing a required module with a no-CRT stub,
patching vendor binaries, or modeling the catch in Python.

If the installed toolchain/runtime cannot support a required `/MT` combination,
retain the reduced evidence and stop for a reviewed design amendment. It is a
completion blocker, not a skipped case or permission for an `/MD`-only claim.

## Fixtures And First Vertical Slice

Use a new isolated exception sample set and rootfs; existing foundation, native
C/C++ and Stage 2 runtime inputs must not be rebuilt or overwritten. Reuse the
existing build/index/collector conventions, with exact declared dependency
closures and no host-native execution of the built guests.

Build 12 identities: three topologies (`mixed-image`, `ec-exe-x64-dll`,
`x64-exe-ec-dll`), two CRT linkages (`MT`, `MD`) and two optimization modes
(`Od`, `O2`). Each identity uses one compound fixture with distinct case IDs,
ordered event bands and failure sentinels, following the native `TestCppEx`
pattern. Independent scenarios cover within-ISA controls, both cross-ISA throw/
catch directions, nested callbacks, rethrow identity, RAII and constructor failure.

Distinguish a throw-expression source object from the exception object retained
by the runtime. Normal throwing/catching can copy where the language permits;
rethrow must preserve the observed exception object's identity. Record payload,
copy/destruction events and their actual module/ISA owners rather than assuming
an address must match a source local variable.

The first vertical slice is `/MD`, `/Od`, `x64-exe-ec-dll`, uncached: real EC
throw to an x64 typed catch, with observed exception identity, cleanup and native
throw/dispatch/handler/unwind evidence. Verify its context and ownership
characterization first. Then expand to the reverse direction and nested cleanup,
the remaining topology, `/O2`, `/MT`, and finally cold/warm reuse. The first slice
is a feasibility gate, not a reduced completion claim.

## Cache And Acceptance

Run all 12 identities uncached, cold and warm on Release and Debug: 72 hybrid
exception executions. Each execution must satisfy its independent scenario
assertions. Keep execution counts separate from method and assertion counts.
These runs supplement the Stage 1/2 and native compatibility selections.

Warm loads reconstruct selected views and process-owned exception registrations,
then rerun required initialization. Never serialize live contexts, frame ledgers,
thrown-object state or mutable process pointers. Retain the hybrid cache format
and native `.cache2` contract unless a separately reviewed format change is needed.

Acceptance requires exact events/payloads, observed throw/catch ISAs, real native
throw/dispatch/handler/unwind/destructor execution, correct cleanup order and
rethrow identity, nonvolatile register preservation, normal exit zero, required
initializer success, full Python CRT audit through teardown, actual imports/
backend/profile/CPU/process identity and unchanged original inputs.

Negative controls must reject wrong-ISA or out-of-range continuation, invalid
context groups, stale metadata and partial state mutation, and must detect
skipped cleanup, corrupted rethrow identity and SIMD high-half corruption.

Keep Cortex-A72 and the existing hybrid limits: public timeout300000000us,
instruction count10000000, initializer limit30000000us and child wall bound600s.
The real CLI has no instruction-count option. The approved temporary P-core
validation policy remains validation-only. No increased limits, MAX model,
weakened audit, skipped required case or patched vendor DLL can establish success.

## Delivery And Completion

After written-spec approval, create a concrete task-by-task plan with focused
RED/GREEN checks, immutable fixture gates and independently reviewable changes.
Continue on the approved existing master checkouts; no branch, worktree, push
or merge is implied. Preserve private evidence and vendor provenance.

Final parity requires all 72 exception executions plus retained runtime/type,
cache, mixed-foundation and native compatibility obligations; required reviews;
verified source integration; and measured documentation identifying the exact
supported fixtures and exclusions. Until then, full ARM64/ARM64EC parity remains
unclaimed.