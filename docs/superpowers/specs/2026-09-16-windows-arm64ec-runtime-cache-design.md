# Windows ARM64EC Parity: Runtime and Cache Stage

Date: 2026-09-16

Status: Historical approved design. The bounded Stage 2 runtime/type and cache
implementation is verified and integrated as of 2026-09-20 at parent
`870b5117c6caeb1359022e6595d373ac1702b917`, Qiling
`f3ceecec9fe441796fd1cbe3d0290108abd656a3`, and unchanged Unicorn
`8e9c1125296fa0631e48cbcc76be1a8b5f9fa745`. The design below remains the
approved baseline. This is not full ARM64/ARM64EC parity. Stage 3 remains
mandatory: its architecture was approved separately, but its written
specification is not yet approved and mixed-stack exceptions are unimplemented.

## Goal and Completion Boundary

Extend the verified Windows ARM64EC mixed-execution foundation to the existing
native ARM64 C and C++ runtime/type workloads, with normal CRT startup, both
`/MT` and `/MD`, successful required runtime initialization, and equivalent
uncached and cold/warm-cache execution on the local Release and Debug backends.

This is Stage 2 of the approved
[three-stage design](2026-09-14-windows-arm64ec-mixed-execution-design.md).
Stage 1 is complete. Stage 2 preserves its two-engine architecture and mixed-call
contracts; it does not replace that evidence with successful CRT startup alone.
Completing Stage 2 still does not establish the original full parity goal.

Stage 3 remains mandatory and separately approved: standard C++ exceptions
crossing ARM64EC/x64 stacks in both directions, nested mixed callbacks, rethrow
identity, RAII and incomplete-constructor cleanup during unwinding, compatible
CRT ownership, and the final combined linkage/backend/cache parity matrix.

Stage 2 covers normal object lifetime and cleanup in the runtime/type samples.
It does not add exception-driven cleanup, the `exceptions-od` or `exceptions-o2`
workloads, general software SEH, unhandled-exception parity, general threading,
GUI, drivers, managed runtimes, or arbitrary Windows application compatibility.
Internal CRT dependencies required by normal startup must be investigated and
implemented correctly; an API name mentioning exceptions is not grounds for
silently bypassing required startup behavior. A dependency that requires the
deferred mixed-stack exception architecture is an explicit stage-boundary
blocker, not permission to claim that architecture is already implemented.

## Verified Starting Point

The source baseline is:

| Repository | Revision |
| --- | --- |
| Parent | `8f72b018256fe1f1ea8dd9bb5b2ab962f284d604` |
| Qiling | `cab5a06e2a0854ea0f1007a8682c240a71681338` |
| Unicorn | `8e9c1125296fa0631e48cbcc76be1a8b5f9fa745` |

All three worktrees were clean when this design began. The
[support assessment](../../windows-x64-arm64-support-matrix.md) describes the
verified native and hybrid boundaries. Stage 1 evidence is retained privately
under `build/windows-arm64ec-acceptance/20260915T1948178515242Z`; it is prior
evidence, not a Stage 2 run.

Relevant current owners and constraints:

- [Qiling construction](../../../Qiling/qiling/core.py) selects hybrid mode
  before engines, hooks, memory, and loading. It deliberately rejects hybrid
  DLL caching and custom profiles in the foundation.
- [The coordinator](../../../Qiling/qiling/os/windows/arm64ec.py) owns one
  Windows x64-layout process with private Cortex-A72 and x64 engines, shared
  backing, checked executable ranges, nonrecursive calls, and whole-run limits.
- [Selected PE views](../../../Qiling/qiling/loader/pe_arm64ec.py) validate
  ARM64EC/Arm64X metadata, private transformations, and relocation. Native-only
  ARM64 ranges are not eligible for EC execution.
- [The PE loader/cache](../../../Qiling/qiling/loader/pe.py) has a five-field
  native cache record addressed by DLL path and freshness. It does not encode
  hybrid view identity. Merely removing the constructor's cache guard would
  not satisfy this design.
- [Windows runtime policy](../../../Qiling/qiling/os/windows/windows.py)
  currently restricts native CRT module policy to native ARM64. The existing
  native C++ profile also enables native ARM64 exception delegation; that
  profile must not be repurposed as a hybrid runtime policy.
- [Native C++ tests](../../../Qiling/tests/test_windows_arm64_cpp.py) separate
  `hello` and `types` from exception workloads and provide exact output/event,
  native-body, Python-CRT audit, and fixture helpers. The existing
  [Windows test harness](../../../Qiling/tests/test_pe.py) provides isolated
  staging and bounded `QLWinSingleTest` children.

The implementation extends these owners. It must not introduce a second PE
loader, an independent fixture collector, two independent Qiling processes, or
a new general scheduler.

## Decisions and Sequencing

The user selected **runtime first, then caching**:

1. Establish the real toolchain/runtime inputs and uncached normal startup for
   both linkages. Complete the runtime/type workload oracles before treating
   caching as an acceptance path.
2. Add the selected-view cache record and reconstruction contract, then prove
   cold and warm behavior for the runtime matrix and mixed arrangements.
3. Close the additive workflows and compatibility gates together.

Alternatives considered were completing one linkage end to end before the
other, and building hybrid caching before CRT integration. The selected order
exposes runtime feasibility early without allowing one linkage or a cache hit
to conceal an unresolved startup requirement. Both linkages and all cache
modes remain required regardless of implementation order.

## Workload Matrix

Use the existing native workload sources and assertions. Do not substitute a
new minimal program that omits the behavior its native counterpart proves.

| Identity | Workload | Linkage |
| --- | --- | --- |
| `MT/c-hello` | Existing C Hello World | `/MT` |
| `MD/c-hello` | Existing C Hello World | `/MD` |
| `MT/cpp-hello` | Existing C++ Hello World | `/MT` |
| `MD/cpp-hello` | Existing C++ Hello World | `/MD` |
| `MT/cpp-types` | Existing C++ runtime/type/lifetime sample | `/MT` |
| `MD/cpp-types` | Existing C++ runtime/type/lifetime sample | `/MD` |

Each identity is an ARM64EC guest built with the toolchain's normal startup
and entry selection. The no-CRT foundation's custom entry point, selective
archive extraction, and startup-suppressing linker recipe are not the recipe
for these runtime samples. Preserve the native workload's compilation and
optimization intent; Debug/Release select the host Unicorn backend, not
`/MTd`, `/MDd`, or an implicit guest optimization change.

The compiler and linker must produce real final EC-compatible images and
thunks. An ARM64EC object-machine tag, a file extension, or A64-decodable bytes
alone are insufficient. Record sources, commands, tool/library identities,
artifact hashes, imports, selected image kinds, and independently located
symbols/roles using the established build-record practices.

For each backend, the required runtime record set is the Cartesian product
of these six identities and `uncached`, `cold`, `warm`: **18 records**.
The C and C++ Hello World outputs retain the native newline alternatives;
the type workload retains its existing positive/negative markers and ordered
lifetime events. Expected values come from the native workload contract,
not from a result calculated by the new hybrid implementation.

The existing type sample exercises RTTI, successful and failed pointer casts,
cross-casts, allocation, virtual dispatch, and normal virtual destruction. A
failed pointer cast returns null; this workload is not the separate throwing
C++ exception sample. Preserve its twelve `GOOD` markers, zero `BAD` markers,
and the existing ordered constructor/destructor event assertions.

## Toolchain and Runtime Feasibility Gate

Before implementing cache acceptance, inventory the actual installed MSVC
toolset, SDK, linker inputs, and runtime DLL closure for both `/MT` and `/MD`.
Establish which inputs supply EC code, x64 code, or a selectable Arm64X view.
Do not infer compatibility from library directory names or substitute native
AA64 libraries for ARM64EC-compatible inputs.

The gate must:

- Build and classify both C Hello World linkage variants with normal startup.
  Also establish that the C++ workloads link against available compatible
  inputs; build success alone does not establish execution.
- Record the exact required runtime DLLs and their provenance, source hashes,
  selected-view kinds, and version/tool identities. Pin the validated inputs
  in the runtime fixture manifest rather than assuming a vendor version is
  supported before it has been inspected and exercised.
- Demonstrate uncached normal startup and successful observed termination for
  both C variants, then all six runtime/type identities, using actual native
  computation and required initializer evidence.
- Reject a missing or incompatible input before reporting a usable fixture.
  New downloads or acquisition outside the existing authorized setup process
  require an explicit user decision; no guest executes natively on the host.

Missing `/MT` support cannot become `/MD`-only completion, and a missing `/MD`
runtime cannot become a static-only shortcut. An unresolved toolchain, CPU,
view, or CRT requirement stops the gate with a reduced reproduction. Changing
CPU models, patching vendor DLLs, weakening an oracle, or inserting a skip is
not a valid resolution.

## Runtime Architecture and Policy

### Explicit Mode and Profile

Keep `windows_arm64ec=True` and `qltool run --windows-arm64ec` as the process
selection. Add one dedicated hybrid runtime profile through the existing
profile mechanism, shared by both runtime linkages. The implementation plan
will specify its exact keys and file path after inspecting profile loading;
the required public behavior is explicit profile selection before loading,
not a late mutation of a running process.

Only the profile capabilities needed by this design become supported. A
runtime profile is not authority to enable the native ARM64 exception profile,
general debugger/coverage modes, multiple active logical threads, unsupported
snapshots, or a different ARM CPU. Validate incompatible settings before
resource acquisition or report a contextual unsupported-operation error.

Ordinary native ARM64 and x64 construction, profiles, cache records, defaults,
and failure policies remain unchanged. Existing foundation invocations without
the runtime profile remain no-CRT and uncached by default. Hybrid cache use
becomes supported only through the verified Stage 2 cache path; the original
uncached foundation task chains must not silently enable it.

### Native Runtime Admission

Introduce hybrid-aware CRT admission in the existing Windows/loader policy
owners. Do not relax native-AA64 validation and then reuse it for EC code.

For `/MD`, admission requires a declared runtime module from the validated
closure, its source and selected-view identity, and checked executable ranges
owned by the executing ISA. For `/MT`, linked runtime bodies belong to their
executable's validated selected ranges. Runtime symbol presence or an export
entry visit alone does not prove real execution.

Execute admitted CRT computation in guest code, including compiler-generated
entry/exit/adjustor thunks where encountered. Existing explicit CALL overrides
retain their documented precedence, but acceptance must not use them to
implement the CRT behavior under test. ENTER/EXIT observation must follow the
entry ABI and cannot repair guest results. The full Python CRT audit starts
before construction and remains active through cleanup.

Required non-CRT Windows APIs use the existing explicit modeled/native policy.
Any additional bounded native target must have a validated owner, concrete
entry/body provenance, and focused allowed/rejected tests. Unknown required
APIs remain errors, not an unrestricted fallback to any system-DLL code.

### Startup and Process State

The coordinator remains the only engine driver. Required runtime DLL
initializers, main CRT startup, calls, callbacks, normal cleanup, and process
exit share one logical process and the same nonrecursive scheduling and
whole-run budget semantics. Do not re-enter emulation from an engine callback.

Record successful required initialization, the normal native startup path,
native application/CRT bodies, expected outputs/events, and observed
termination. A timeout, unsupported stop, logged initializer bailout, default
zero exit field, or hook-supplied CRT output does not count as success.

Retain shared Windows x64 structure layout, TEB identity through x18/GS, heap
and stack alignment, last-error behavior, command line, module identities,
and handle/registry ownership. Normal constructor/destructor and object
allocation lifetimes in the approved type workload must match native
expectations. Separate CRT instances must not be assumed to share allocation
ownership; Stage 3 will define the ownership contract for exception fixtures.

## View-Aware DLL Cache

### Cache Identity and Compatibility

Extend the existing PE cache owner with a separate, versioned hybrid record
and filename namespace. Keep the current native ARM64/x64 record format and
read/write behavior intact. A native cache entry must never be consumed as a
hybrid entry, or vice versa.

A hybrid hit requires the matching source DLL hash, selected image kind/view,
view-transformation schema, cache schema, and relevant CPU/runtime selection
policy. The runtime profile contributes semantic policy identity, not merely
its filesystem path. Include any inputs that affect selected bytes or retained
metadata; do not infer equivalence from timestamps or matching basenames alone.

Unknown versions, malformed records, hash mismatches, wrong views, and policy
mismatches are unusable cache entries. Fall back to a fresh load only through
the full source-validation path; invalid source images still fail. Cache
deserialization must not execute cache-supplied code. The hybrid format must
use bounded, validated data fields rather than accepting arbitrary executable
pickle content as a trusted image. This does not require migrating the legacy
native cache format in this stage.

### Template and Reconstruction

Cache a private, validated selected-image template and address-independent
metadata before per-process binding or initialization. Persist the template
at a defined canonical base with sufficient checked relocation information to
materialize it once at the actual load base. Preserve the selected transformation
and relocation order; cached material must not receive alternate-view fixups or
base relocations twice.

Do not persist a live process image, initialized mutable CRT globals, engine
contexts, callbacks, host buffer addresses, helper-page addresses, handles,
TEB/PEB pointers, heap allocations, or command-line pointer values as reusable
process state.

Every cached load creates fresh shared backing mapped into both engines and
reconstructs, at the actual base:

- PE headers/directories, section permissions, and checked executable ranges.
- Export entries and aliases, IAT bindings, forwarders, and API-set resolution.
- Function tables and auxiliary metadata with their own validated architecture,
  independent of whichever ISA is active during reconstruction.
- Per-process transition helper slots and image registrations.
- Required loader/LDR publications and native runtime admission records.
- Current command-line/TEB/PEB/heap/registry state through normal process setup.

A cache hit never suppresses required CRT initialization in the new process.
Warm execution must run that initialization and native startup again. Failed
cached loads roll back the same in-process registrations, bindings, mappings,
and allocations as failed fresh loads; they cannot leave a partially usable
process or leak admission into a later instance.

Write cache files atomically. An incomplete or failed serialization cannot
replace a valid entry with a truncated file. A saved template cannot contain
process-mutated memory even if a later initializer fails.

### Cache Acceptance

Use separate processes for these modes:

1. **Uncached:** no cache participation, files, or cache-derived shortcuts.
2. **Cold:** no preexisting hybrid entries; assert the expected misses and exact
   save-path set, then fingerprint the complete cache bytes and modification
   times.
3. **Warm:** a new process consumes the cold entries; assert hits, no writes or
   replacement, unchanged cache bytes/times, current process state, successful
   required initializers, and the same native workload result.

Forced-base tests must occupy a preferred address before loading and verify
actual mapped IAT/helper/directory/range contents and executed native bodies.
Changing the current command line between processes must update both narrow
and wide strings/pointers without rewriting cached templates. A deliberately
different heap layout must change pointers when that is part of the test;
identical virtual addresses in otherwise equivalent fresh processes are valid.

Add negative cases for cross-view/native-versus-hybrid reuse, modified source
hashes, policy/schema mismatches, malformed/truncated records, failed cached
publication, and partial file writes. Check preserved state as well as errors.
Do not manually flush translation caches in a test intended to prove automatic
shared-memory executable-write coherence.

## Fixtures and Workflows

Use separate runtime namespaces:

- Generated samples/manifests: `build/guests/arm64ec_windows_runtime`.
- Private installed runtime rootfs:
  `Qiling/examples/rootfs/arm64ec_windows_runtime`.
- Runtime evidence: a fresh ignored directory under
  `build/windows-arm64ec-runtime-acceptance/<run-id>`.

Keep the completed Stage 1 build recipe, three identities, fixture contents,
and original uncached run/test defaults unchanged. Reuse its source-built
fixtures only as immutable inputs to new temporary Stage 2 cache tests.

Build identity and reuse decisions must reflect the recipe and inputs that
affect that sample set. Adding the runtime mode to a shared build script must
not by itself invalidate or rewrite the verified foundation outputs.

Extend the existing builder and collector modes rather than adding parallel
tools. Collect the exact closure for each runtime identity, separating signed
Microsoft runtime inputs from validated guest-built artifacts using the
existing trust boundary. Verify installed files without requiring their
original acquisition directories. Overlap, ancestor/descendant, alias/junction,
hash, wrong-view, and forged-provenance guards remain required.

Add runtime build/setup/verify tasks and Release/Debug runtime run/test tasks,
with a picker for the six approved IDs and the dedicated runtime profile.
Run tasks default to uncached execution; test tasks select the complete
uncached/cold/warm acceptance set. The implementation plan will spell out
exact task labels, arguments, and environment records in the current task style.
Preserve all existing native and foundation task dependency records. Setup or
verification preparing Release must not make a Debug run load Release.

Run the real CLI with the selected runtime profile on both backends. Verify
the actual final task outcome through the VS Code task runner, not just a
prerequisite build. If an output tool cannot identify that outcome, retain the
limitation explicitly and use independently attributable final-task evidence;
do not claim all task variants were executed merely from structural tests.

## Verification Matrix and Evidence

The new record sets are separate, with exclusive creation per identity/mode:

| Record set | Per backend | Purpose |
| --- | --- | --- |
| Runtime workloads | 6 identities x 3 modes = 18 | Normal C/C++ startup, runtime/type behavior, and runtime cache reconstruction |
| Mixed-arrangement cache regression | 3 Stage 1 arrangements x 3 modes = 9 | Reconstruction of EC/x64 images, peer DLLs, thunks, shared state, and required initializers in fresh processes |
| Original foundation regression | Original 9 identity/variant cases | Preserve uncached baseline, register, live FFS patching, and rebasing contracts |

Mode is not an alias for backend or guest linkage. Do not add the three sets
together and describe the total as one workload matrix. Cold/warm completion
requires the exact identity/mode set, not a fixed repository-wide unittest count.

The new cached mixed-arrangement tests use their original no-CRT dependency
closures. Cache enablement must not force unrelated CRT DLLs to load. Runtime
admission declarations describe eligible modules when actually loaded from
the validated closure; they are not an unconditional preload list.

Use the repository's [test-writing practices](../../test-writing-practices.md).
Reuse existing helpers and assertion runners, keeping the owner in Qiling for
loader/runtime/cache tests. Add Unicorn coverage only when an observed engine
or binding contract requires it. The implementation plan sets finite child
and machine limits explicitly before execution; existing native acceptance
limits remain unchanged and increasing a limit to hide nontermination is not
an accepted fix.

Install observation before loading/constructing the process, and retain it
through teardown. Required evidence includes exact output/events, normal CRT
startup and computation roles, real guest argument reads where relevant,
successful required native initializers, observed exit status, per-ISA code
ownership and handoff evidence, no Python CRT substitutions, and cache
operation/path/state oracles. Stage 1's real mixed-call and full-vector
preservation checks remain mandatory; a runtime export visit alone cannot
replace them.

Each evidence run records actual Qiling and Unicorn Python import paths, the
loaded Release/Debug DLL path, the ARM engine's actual A72 model query, source
revisions and any dirty paths, guest/runtime/build identities, selected views,
limits, cache modes, and outcomes. Hash canonical guest outputs and original
DLL/hive inputs before and after execution; hash cache files separately for
their cold/warm contract. Stage writable registry state only in temporary
fixtures, and keep acquired binaries, hives, generated cache content, and
private logs out of source control.

Run heavy Windows selections sequentially. Preserve raw failure evidence and
distinguish test failures from harness/reporting errors. Bind retained passing
logs to the tested source bytes and inputs; do not rerun an expensive completed
gate merely because its summary parser failed, or claim it passed without
checking the actual output and exit status.

The final compatibility gate retains the native ARM64 C `/MT`, C `/MD`, C++
runtime/exception/cache selections, the established x64 selection, affected
binding tests, native engine tests, CPU-model checks, and ARM64 Linux tests on
both backends. Existing native C++ exceptions are compatibility tests, not
Stage 2 hybrid exception coverage. Preserve exactly the existing wchar skips
and their `broken wchar implementation` reason; no new skips or weakened
native failure policy may manufacture a pass.

## Failure and Completion Rules

A supported runtime path must produce the required native evidence and
observed result. Required initializer failure, corrupt metadata, invalid
target ownership, an unresolved required import/API, timeout, cache identity
mismatch used as a hit, or changed immutable source is a failing gate. The
smallest owning regression and the same focused check must guide each repair.

The final completion record must state **ARM64EC runtime/type and cache stage
verified within the six-workload scope**, not full ARM64/ARM64EC parity. It
must include both linkages, both backends, all three cache modes, the mixed
regression sets, preserved native gates, any accepted limitations, and the
remaining Stage 3 obligations.

Implementation requires a separately approved plan after review of this
specification. Source integration and measured completion documentation remain
separate commits; private evidence is never staged. Do not push, create a
branch, or change the approved execution arrangement without the user's
execution-stage decision.

## Design Review and Next Gate

The user approved the sequencing, workload boundary, runtime architecture,
cache contract, and workflow/verification section on 2026-09-16. This document
records those decisions and leaves toolchain/runtime feasibility explicitly
unverified until the implementation gate runs.

Inline self-review completed on 2026-09-16: scope, matrices, cache/process-state
separation, immutable fixtures, and compatibility were checked against the
current owners and the separate Stage 3 boundary. It clarified pointer-cast
versus exception coverage, foundation build reuse, and the no-CRT closure of
cached mixed-arrangement tests. Local links, exact six workload IDs, distinct
18/9/9 record sets, placeholders, and ASCII/whitespace were checked. These are
documentation checks, not runtime acceptance. No visual companion was needed
for these textual contracts. No Stage 2 production code or test changes were
made during brainstorming.

Next: user review of this written specification, then an implementation plan
through the writing-plans workflow. Neither this document nor prior Stage 1
success authorizes a claim that Stage 2 already executes successfully.