# Windows ARM64EC Parity: Mixed-Execution Foundation

Date: 2026-09-14

Status: The architecture, three-stage split, foundation design, and foundation
acceptance criteria were approved during brainstorming. The written
specification was approved by the user's writing-plans invocation on
2026-09-14. Stage 1 implementation and review were completed on 2026-09-16:
the mixed-execution foundation is verified on both local backends at parent
`a4a9da4c`, Qiling `cab5a06e`, and Unicorn `8e9c1125`. Stage 2 runtime/type
and cache work was subsequently verified on both backends at parent `f8246835`.
Stage 3 has its own approved specification and plan and is in progress: its
mixed-exception lifetime and uncached compound work are verified, but the
cold/warm compound matrix, official 72-execution gate, compatibility checks,
and final review remain pending. Full parity is not yet claimed.

## Goal and Completion Boundary

Extend the Windows ARM64 capabilities verified in this workspace to Windows
ARM64EC, including real ARM64EC and x64 code executing within one emulated
process on the existing Windows x64 host.

The overall goal includes the current C and C++ workloads with both `/MT` and
`/MD`, standard C++ exceptions, required runtime initialization, normal exit,
uncached and cold/warm execution, and corresponding build/setup/run/test
workflows on both Release and Debug backends. It additionally requires mixed
calls, returns, nested callbacks, and C++ exceptions crossing the ISA boundary
in both directions, with correct rethrow identity and cleanup in both kinds of
frame.

This is a three-stage effort. This document specifies the first stage in
detail and records the obligations of the subsequent stages. Each stage has
its own specification, implementation plan, and verification gate. Completing
the foundation alone must not be reported as ARM64/ARM64EC feature parity.

Parity means matching the current verified ARM64 behavioral scope, not all
Windows features. General STL, software SEH workloads, unhandled-exception
parity, asynchronous exceptions, general multithreaded applications, GUI,
drivers, kernel execution, managed runtimes, and arbitrary application
compatibility are not added by this request. Windows mechanisms needed to
implement the selected standard C++ exceptions are not excluded by the
software-SEH workload exclusion.

## Baseline and Evidence

Historical design baseline: the parent worktree was clean on `master` at
`c38e38c` when this specification was written. Recent commits at that time
recorded integration, completion, and final review of the native ARM64 C++
milestone. The runtime baseline for planning was Qiling `9ab80b57` and Unicorn
`7c5db941`; the verified Stage 1 implementation now lives at the status heads
listed above.

The [current support assessment](../../windows-x64-arm64-support-matrix.md)
records native ARM64 C `/MT` and `/MD` acceptance and bounded C++ runtime/type
and `/EHsc` coverage on Cortex-A72. It records 77 selected C++ tests and 24
exclusive cache records per backend. These are existing recorded results,
not fresh test runs performed during this design session.

The current implementation has these relevant boundaries:

- [PE validation](../../../Qiling/qiling/loader/pe.py) accepts `0xAA64` for
  the ARM64 path and supports validated native default views of Arm64X DLLs.
  It does not implement their alternate x64/EC execution view.
- [Architecture selection](../../../Qiling/qiling/utils.py) maps PE machine
  values to one architecture. It does not establish an ARM64EC process mode.
- [Qiling construction](../../../Qiling/qiling/core.py),
  [architecture state](../../../Qiling/qiling/arch/arch.py), and
  [hook registration](../../../Qiling/qiling/core_hooks.py) currently bind
  execution to one Unicorn engine.
- [Memory operations](../../../Qiling/qiling/os/memory.py) currently apply
  mapping and protection changes through that single engine.
- The [local Unicorn Python binding](../../../Unicorn/bindings/python/unicorn/unicorn_py3/unicorn.py)
  exposes `mem_map_ptr`, context operations, and translation-cache controls.
  Their presence supports the proposed approach but does not prove that a
  correct two-engine process is already feasible through these interfaces.

Microsoft documents ARM64EC as an ABI using A64 instructions, not a new CPU
instruction set. ARM64EC and x64 binaries can share a process; ordinary ARM64
binaries cannot be substituted for either. Arm64X files provide separate
process-dependent views. Both ISAs will execute through Unicorn here, not by
running the guest's x64 functions directly on the host.

## Approaches Considered

1. **Qiling-managed hybrid process with two Unicorn engines, selected.** Reuse
   the ARM64 and x64 CPU backends, one guest address space, and one Windows
   environment. Qiling owns image views, transition helpers, active-engine
   selection, and consistent process state. Compiler-generated guest thunks
   perform signature-specific calling-convention conversion. This fits the
   existing separation between CPU emulation and Windows behavior, but needs
   an early proof of memory coherence and reliable cross-ISA handoffs.
2. **A hybrid engine implemented inside Unicorn.** A native coordinator could
   reduce transition overhead, but requires substantially deeper backend and
   binding changes. It still does not supply Windows image transformations,
   ARM64EC helpers, or exception integration. It is not an automatic fallback.

No native-code execution speed or transition-overhead target is claimed. If
the selected approach cannot meet the foundation contracts, record the
reduced failing evidence and obtain a design amendment before changing the
architecture or weakening acceptance.

## Staged Delivery

| Stage | Deliverable | Completion gate |
| --- | --- | --- |
| 1. Mixed-execution foundation | Explicit hybrid mode, validated image views, shared process memory/state, calls, returns, and nested callbacks using no-CRT compiler-built fixtures. | Verified complete on 2026-09-16: all foundation contracts passed uncached on Release and Debug, with existing regression gates intact and independent review complete. |
| 2. C/C++ runtime and workflow parity | Existing C and C++ runtime/type workloads compiled for ARM64EC, both `/MT` and `/MD`, normal startup, required DLL initialization, API behavior, isolated fixtures, view-aware DLL caching, and equivalent workflows. | Real guest runtime evidence and exact results in uncached, cold, and warm execution on both backends; no substitution of Python CRT results. |
| 3. Mixed-stack exceptions and final parity | Standard exceptions within and across ARM64EC/x64 frames, throws/catches in both directions, nested callbacks, rethrows, RAII and constructor-failure cleanup, and the final parity assessment. | Runtime/type and exception obligations pass together across the approved linkage, optimization, backend, and cache matrix. |

Both `/MT` and `/MD` remain requirements of the overall goal. An unsupported
toolchain or runtime combination requires an explicit reviewed amendment;
it must not silently become `/MD`-only or a skipped acceptance case. Stage 3
must define and verify supported CRT ownership across its mixed-module
fixtures rather than assuming that independent CRT instances share state.

The later specifications will define their exact workload matrices using the
existing native ARM64 sources and assertions. They must not reinterpret the
foundation's intentional no-CRT fixtures as proof of normal CRT startup.

## Foundation Scope

- Keep the Windows x64 host and local Release/Debug Unicorn backends.
- Run ARM64EC instructions on Cortex-A72. Keep the same explicit CPU model
  throughout an acceptance run; do not select `MAX` to manufacture success.
- Execute actual compiler-generated ARM64EC and x64 code, including entry,
  exit, and applicable adjustor thunks and fast-forward sequences.
- Support linked mixed code in one image and mixed executable/DLL processes.
- Use one logical process and a single actively executing guest thread at a
  time. Nested callbacks are required; a new general scheduler is not.
- Validate and apply the Arm64X alternate view needed by the selected
  Windows system dependencies. Leave source files and native views intact.
- Support the Windows API, loader, state, and hook behavior exercised by the
  foundation fixtures without changing existing single-ISA failure policies.
- Reject hybrid DLL-cache use until stage 2 implements its full contract.

Normal C/C++ CRT startup, actual exception propagation, general JIT support,
full CFG enforcement, persistent hybrid VM snapshots, broad DLL detouring,
and general debugger parity are not foundation completion claims. Operations
not implemented in hybrid mode must not silently succeed with partial state.

## Architecture and Interfaces

### Process Mode and Active ISA

Provide an explicit Windows-only hybrid process selection through both Python
construction and the CLI run path. Select it before architecture construction,
hook setup, and PE loading. Default behavior remains the existing single-ISA
execution mode, including ordinary x64 applications.

Separate the stable Windows process ABI from the currently executing ISA.
One coordinator owns the active engine; register access, disassembly, guest
execution, and hook callbacks must agree on that selection. Windows structure
layout and process policy must not change every time execution switches ISA.
Do not implement this as two independent Qiling processes.

Hybrid mode accepts an ordinary x64 executable or a validated ARM64EC hybrid
executable. An incompatible explicit architecture or non-Windows selection
must fail contextually rather than silently changing modes.

### Image View and Executable-Range Ownership

The loader produces a checked process view and an executable-range index for
every loaded image. Consumers use this index to classify execution targets
and locate the metadata needed by transition helpers.

ARM64EC detection must examine final-image headers and hybrid metadata
together. Microsoft documents ARM64EC-linked executables and DLLs as
AMD64-marked hybrid images. `0xA641` identifies intermediate object files and
is not a sufficient detector or acceptance condition for final executables.

For Arm64X dependencies, apply the alternate-view transformations to private
image data. Use the selected view consistently for entry points, imports,
exports, code ranges, and exception metadata. Base relocation and view
transformation must be tested together at a nonpreferred load address.
Reject a plain ARM64 dependency; do not admit native-only A64 ranges just
because their instructions decode on the ARM64 engine.

Check metadata versions, sizes, offsets, ranges, fixup forms, and transition
targets before using them. Unsupported or malformed metadata must fail with
the image identity and relevant location. A failed load must not leave stale
module entries, executable classifications, or helper registrations.

The range index must retain sub-page distinctions. Page-level classification
alone is not sufficient when the selected image contains different code
kinds within a page. Neither filename nor instruction alignment establishes
the ABI of an address.

### Approved Task 4 Policy Amendment (2026-09-14)

This amendment records the user-approved foundation default for the Task 4
symbol-7 function-override path. It is documentation-only approval to resume
the existing repair. It is not runtime acceptance, not guest-success evidence,
and not a claim about the boot policy of a real Windows ARM64 machine.

Keep the public loader surface compatible:

```python
select_image_view(path: str, *, image_base: Optional[int] = None) -> SelectedImage
```

Its bounded private pipeline for Arm64X dependencies is now:

1. Read immutable source bytes and classify the final image.
2. Apply the selected symbol-6 Arm64X view to a private raw copy only.
3. Reparse a fresh private PE from that selected raw copy.
4. Parse, evaluate, validate, and atomically apply supported symbol-7 records
  to the same private selected bytes.
5. Choose the final base and run ordinary base relocation once.
6. Re-read imports, exports, exception metadata, and executable ownership from
  the final private selected view.

The approved default policy for step 4 is explicit Qiling policy, not measured
Windows boot truth:

```text
selector = 0 for user-image views
FunctionOverrideCapabilityMask = NULL
FunctionOverrideOptinCapabilities = NULL
Microsoft hypervisor capability = false
External system-override RVA table = absent
CPU model inputs = Cortex-A72 policy inputs already verified in this workspace
```

Compact evidence identity for this amendment:

- `ntdll.pdb` GUID `9D095BCAD4C50AE0AB829F71BF4AEA9C`, age `1`, SHA256 `3bb857079d724d164e3f81c142e4d0de1c3e54df22e09298560a1d7482380888`
- `ntkrnlmp.pdb` GUID `00D46CC0E2A13E486AC6C224799CFC23`, age `1`, SHA256 `3a2346d8beb860b74978805c7950ecd0c03f8ce2da32f8df8395835ba09aa090`
- Anchors: `RtlpParseBinaryDecisionDiagram`, `RtlpSelectFunctionFromBinaryDecisionDiagram`, `RtlpGetFunctionOverrideCapability`, `RtlApplyFunctionOverrideFixups`, `MiPerformFixups`, `RtlpInitFunctionOverrideCapabilities`

Supported symbol-7 scope is intentionally bounded. Version `1` metadata only is
admitted. Each function record's `BDDOffset` addresses its own bounded BDD
region. The node array must be nonzero, eight-byte aligned in size, and
interpreted from decision root index `0`. A nonroot `{0,0}` node selects the
record's `OriginalRva`. A nonzero `{index,index}` node is a candidate leaf and
its `Value` must be within the record's candidate-RVA array. All other edges
must point strictly forward and remain in bounds. Unknown versions, malformed
graphs, unsupported capabilities, or unresolved inputs must fail closed while
preserving the raw metadata identity for diagnostics.

The approved default capability model is the verified model from the pinned
kernel analysis, not an SDK `PF_*` guess. Unknown or nonmodeled capability
requests stay false under this policy. The current modeled selector-0 default
set is:

```text
AMD64 base ids: 0x5, 0x13b, 0x13f, 0x140, 0x147
ARM64 user ids: 0x10001, 0x10003, 0x10004, 0x1001a, 0x10020, 0x10022,
           0x10023, 0x10024, 0x10026, 0x10036, 0x10037
```

The only currently supported write form is relocation type `2` (`BRANCH26`).
Types `1` and `3` remain unsupported until separately implemented and tested;
this stage must not generalize from unreviewed formulas. Every supported record
must validate its full per-record BDD region, selected candidate, patch bounds,
target ownership, ISA admission, and original instruction word before any byte
is mutated. For the current required surface, the raw type-2 oracle remains:

```text
Record 0: OriginalRva=0x175090 CandidateRva=0x185e78 PatchSite=0x305010
Original word 0x17f9c020 -> OriginalRva
Candidate word 0x17fa039a -> CandidateRva
BRANCH26: patched = (word & 0xfc000000) | (((target - site) >> 2) & 0x03ffffff)
```

Under the approved NULL-policy default, record 0 remains on its original RVA
and record 7 selects candidate 2. Across the current real dependency surface,
20 records are present and 10 branch words change under selector 0; those 10
changed records split across five ARM64EC-owned ranges and five native-ARM64-
owned ranges by current metadata ownership. That ownership remains descriptive,
not permissive: native-only ranges stay classified as native-only and are not
admitted as ARM64EC execution targets even if their private selected bytes were
patched during image preparation.

The loader must validate all supported writes first and then apply them
atomically. Partial mutation, partial capability evaluation, or claiming guest
success from metadata preparation alone is forbidden. The forced-base/source-
hash/native-view invariants and individual import/exception-view oracles remain
part of the Task 4 gate. At the time of this amendment, Stage 1 runtime
behavior was still unverified; that sentence is historical amendment context.
The later Stage 1 execution record now verifies the bounded runtime foundation
without rewriting this research-derived policy amendment.

### Shared Address Space

The memory owner allocates host backing storage and maps it at identical
guest addresses into both engines using the existing Unicorn interface.
Backing storage must remain alive until neither engine can access it.

Mappings, permissions, unmaps, loader writes, heap data, stacks, and writes
performed by guest instructions must represent one coherent address space.
No bulk copy at each ISA transition is an acceptable substitute. Mapping
changes either complete consistently for both engines or leave the process
in an explicit failed state without continued guest execution.

Executable writes require translation-cache coherence in both engines,
including writes made while the other engine is inactive. Track affected
executable ranges and invalidate stale translations before their next use.
Unmapping and remapping an address must not retain translations or backing
storage from its previous lifetime.

### Transition Helpers and Context

Qiling supplies the documented ARM64EC call-check, dispatch, return, and
signature-less forwarding helper behavior needed by the selected fixtures.
The loader initializes their process-local pointers from validated metadata.
Helpers preserve their documented special-ABI registers, not merely the
registers preserved by ordinary Windows API calls.

Execute the compiler's entry and exit thunks. They own signature-dependent
argument placement, return conversion, and vector-register preservation.
Qiling owns the engine-context mapping and emulator-side stack/return
adjustments required by each helper. These are distinct responsibilities;
applying a generic argument shuffle as well as a guest thunk is incorrect.

Calls, indirect calls, tail transfers used by the fixtures, returns, and
nested callbacks must resolve the correct ISA and entry/return convention.
Distinguish entry into an ARM64EC function from return to an ARM64EC
continuation; a return must not invoke an unrelated function entry thunk.
Fast-forward redirection must honor the current validated code, not assume
that a previously recognized sequence remains unmodified.

Represent each logical thread with the state needed to resume both engines,
the active ISA, pending handoff/return information, and its shared TEB/stack
identity. Guest-visible context representation follows the ARM64EC/x64 ABI;
the native ARM64 context layout is not interchangeable with it. Internal
engine save/restore must preserve full register widths and alias-sensitive
state. Incomplete public snapshot or context operations must be rejected.

### Execution Loop and Hooks

One outer loop drives one engine at a time. At a cross-ISA boundary, stop the
current engine, record the transition, perform its validated state transfer,
and resume the target engine. Do not recursively call an emulator from an
engine callback to handle a nested guest call.

Routing must prevent the wrong engine from executing a target. It must also
work when that engine would reject target bytes during translation before
an ordinary instruction callback. An invalid-instruction exception alone is
not an ISA detector. Boundary handling must work within a shared page as well
as across pages and modules.

Public address, instruction, and memory hooks used by the fixtures register
against the logical process and observe the active ISA and its registers.
Private routing hooks must not cause duplicate public events for a single
executed instruction. Callback errors propagate to the caller and stop the
whole run. Do not silently accept an unsupported architecture-specific hook.

Stop requests, instruction budgets, and timeouts apply to the entire logical
run, not afresh to every engine handoff. A requested pause must preserve
enough state for a supported resume. A timeout, routing fault, or unhandled
engine stop is not successful process termination.

### Windows State and API Dispatch

Reuse one loader/module table, heap, handle table, environment, and PEB, with
one TEB per logical thread. ARM64EC `x18` and x64 TEB access must identify the
same logical thread. Last-error state, guest module paths, and allocations
must remain visible across transitions.

Select API argument/result handling using the active entry ABI, independently
of stable process layout. Preserve explicit `CALL` overrides and the timing
of `ENTER`/`EXIT` observers for supported APIs. Helpers with custom ABI rules
must not be dispatched as ordinary scalar Windows functions.

Unknown required imports or unsupported called boundaries fail explicitly in
hybrid mode. Required initializers must satisfy the declared initialization
policy; do not invent successful return records. Existing native ARM64
strictness and ordinary x64 fallback behavior remain unchanged.

## Foundation Data Flow

1. Read the explicit process mode and validate the executable identity.
2. Construct both engines, shared memory, and the hybrid execution strategy.
3. Validate/select each image view, relocate it, map it, resolve imports, and
   register checked code ranges and process-local transition helpers.
4. Initialize one Windows process environment and its initial logical thread.
5. Run the engine selected for the next validated target, handling required
   initialization and later guest execution through the same coordinator.
6. At each handoff, apply the appropriate helper/context contract and continue
   on the other engine; guest thunks execute their own conversion logic.
7. Finish only on the expected observed guest termination, or propagate a
   contextual failure while releasing both engines and shared resources.

## Fixtures and Workflow

Build small MSVC fixtures with explicit entry points and no CRT dependencies.
This is an intentional foundation isolation technique, not a replacement for
the normal startup required by stage 2.

| Arrangement | Required interaction |
| --- | --- |
| ARM64EC executable with linked x64 object code | Both code kinds execute inside one selected image, including calls and return paths. |
| ARM64EC executable and x64 DLL | ARM64EC calls x64, which calls back into ARM64EC, then returns through both boundaries. |
| x64 executable in explicit hybrid mode and ARM64EC DLL | x64 calls ARM64EC, which calls back into x64, then returns through both boundaries. |

Use the existing [guest builder](../../../.vscode/build-windows-arm64.ps1),
[DLL collector](../../../Qiling/examples/scripts/dllscollector.py), setup
conventions, and [Windows subprocess harness](../../../Qiling/tests/test_pe.py)
as the starting owners. Extend their in-scope contracts instead of cloning
an independent build/acquisition/test stack. New modules are justified only
for distinct ownership such as the hybrid coordinator or image-view logic.

Provide opt-in build, setup, verify, run, and test workflows for the foundation
without changing existing default dependency chains. Backend selection must
not rebuild guests with different linkage or silently select another CPU.

Keep generated samples and manifests under
`build/guests/arm64ec_windows`, and stage a separate private fixture under
`Qiling/examples/rootfs/arm64ec_windows`. Record sample identities, image
kinds, required selected views, and per-sample dependency closures. Verify
installed files without requiring original acquisition directories. Preserve
existing fixture contents and hashes; do not distribute Microsoft binaries
or registry hives or use host-native execution of guest code.

Foundation runs are uncached. Requesting a DLL cache for a hybrid process
must produce a clear unsupported-operation error before cache lookup or
writes. Stage 2 must add view-aware cache identities, source/view validation,
private relocated buffers, per-process pointer reconstruction, and exact
cold/warm behavior without altering existing single-ISA cache contracts.

## Verification and Acceptance

### First Implementation Gate: Two-Engine Feasibility

Before broad loader/runtime changes, add the smallest behavior-scoped probe
in the appropriate existing suite. Its falsifiable hypothesis is that the
two public Unicorn engines can support one coherent guest address space and
reliable handoffs without wrong-ISA execution.

The probe must establish immediate cross-engine visibility of guest writes,
permission/unmap coherence, fresh execution after code modification, and
controlled switching before a wrong-ISA target executes. Include a mixed
code-range case within one page and a target that cannot safely be decoded
by the source engine. Exercise stop/error behavior as well as successful
handoffs. Run it on both local backend configurations.

If this gate fails, repair the identified interface defect locally or seek a
reviewed design amendment. Do not continue building the full Windows path on
an unproven assumption or replace the check with two unrelated successful
single-engine runs.

### Focused Contracts

Follow the [test-writing practices](../../test-writing-practices.md) and
inventory existing tests before making test changes. Use the owning
package's existing harness and independent ABI/SDK oracles. Coverage must
include these meaningful risks:

- Correct mode selection and final-image classification, including ordinary
  x64 behavior when hybrid mode is not requested.
- Valid selected-view transformation and forced base relocation, with
  contextual rejection and cleanup for unsupported or malformed metadata.
- Shared-memory lifetime, permissions, executable-write coherence, and
  unmap/remap behavior across both engines.
- Entry, exit, return, and nested-callback state, with distinguishable
  preserved-register patterns rather than zeros alone.
- Whole-run execution limits, hook identity/timing, exception propagation
  from Python callbacks, and unsupported-operation diagnostics.
- Build identity, exact task selection, isolated fixture destinations,
  source-independent verification, and early hybrid-cache rejection.

### Real Mixed-Execution Acceptance

Run each of the three compiler-built arrangements in a bounded child process
on both Release and Debug, always uncached. The selected cases must establish:

- Exact guest return values, output or ordered events, and shared-data changes.
- Native instruction/body evidence for both ARM64EC and x64, including the
  actual compiler thunks; Python substitutes do not prove mixed execution.
- Integer/pointer calls with stack arguments, representative floating-point,
  structure and variadic signatures, and their return values in both
  directions. These are bounded ABI examples, not exhaustive conformance.
- Preserved general-purpose and full-width vector state required by the
  relevant boundary, correct stack alignment, and nested return locations.
- Shared Windows state across transitions, including TEB identity,
  last-error state, and a guest allocation used from both ISAs.
- Required import/initializer outcomes and observed guest termination with
  the expected status, not just a default zero exit field.

The integrated fixture selection must exercise the alternate view of real
Arm64X dependencies, not only synthetic metadata or pure-x64 substitutes.
An incompatible selected DLL on A72 is a blocker or an amendment decision,
not permission to change the CPU silently.

### Compatibility Gate

On both backends, rerun the existing native ARM64 C `/MT`, C `/MD`, C++
dual-linkage and exception/cache selections, and the established x64
selection. Preserve their behavioral assertions and the two documented x64
wchar skips without introducing new skips or expected-failure substitutions.

Because this stage touches engine routing, hooks, or memory ownership, also
run the affected shared-engine/binding checks and the existing native and
ARM64 Linux integration selections. Record actual source imports, loaded
backend paths, selected CPU models, commands, cases, outcomes, and timeouts.
Scale additional tests to changed shared behavior; do not replace named
acceptance gates with repository-wide test-count assertions.

## Risks and Amendment Rules

- Public two-engine APIs may not provide sufficient routing or cache
  coherence. The feasibility gate decides this before wider implementation.
- Final-image metadata and Arm64X transformations are more substantial than
  accepting another machine constant. Required unsupported forms are blockers.
- Native ARM64 runtime DLLs and context layouts cannot be reused as EC
  dependencies or structures without their correct selected-view contracts.
- Mixed exceptions require hybrid frame lookup and context restoration.
  Stage 1 must retain metadata and transition state needed by that work,
  but must not claim or fabricate unwind support before stage 3.
- Strict hybrid diagnostics must not leak into existing ordinary x64 policy,
  and no-CRT foundation shortcuts must not leak into runtime acceptance.

Keep fixes within the approved ownership boundaries. Changing the CPU target,
moving the coordinator into Unicorn, dropping a linkage or cross-ISA exception
requirement, or weakening evidence requires user-approved specification
changes. Persist reduced evidence for a blocker instead of masking it.

## Review and Next Step

The staged approach and all foundation design sections were approved in the
brainstorming dialogue. The user approved the written specification by
invoking writing-plans on 2026-09-14. Use the writing-plans workflow for stage 1
only; later stages retain their own specification and approval gates.

The [stage 1 implementation plan](../plans/2026-09-14-windows-arm64ec-mixed-execution.md)
records task interfaces, feasibility gates, the required acceptance matrix, and
the measured execution record for the verified implementation.

No visual companion was offered because all design decisions were clearer
as textual contracts and trade-offs. No runtime changes, builds, emulator
probes, or tests were performed during brainstorming; that is the historical
baseline for the design session, not the current implementation status.

## References

- [Current Windows x64/ARM64 support assessment](../../windows-x64-arm64-support-matrix.md).
- [Completed native ARM64 C++ design](2026-09-11-windows-arm64-cpp-design.md).
- [Microsoft: ARM64EC interoperability and final-image identification](https://learn.microsoft.com/en-us/windows/arm/arm64ec).
- [Microsoft: ARM64EC ABI and compiler thunks](https://learn.microsoft.com/en-us/windows/arm/arm64ec-abi).
- [Microsoft: ARM64EC register mapping and helper ABI](https://learn.microsoft.com/en-us/cpp/build/arm64ec-windows-abi-conventions).
- [Microsoft: building ARM64EC applications](https://learn.microsoft.com/en-us/windows/arm/arm64ec-build).
- [Microsoft: Arm64X process-dependent views](https://learn.microsoft.com/en-us/windows/arm/arm64x-pe).
