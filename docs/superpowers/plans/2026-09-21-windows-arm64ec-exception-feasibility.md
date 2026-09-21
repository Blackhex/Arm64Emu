# Windows ARM64EC Exception Feasibility Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: use superpowers:subagent-driven-development. Source/test authors are FILE-READ-ONLY Explore / GPT-5.4; the controller applies exact patches, executes and verifies.

**Goal:** Execute the existing MD/Od x64-driver/EC-DLL POD exception probe under the integrated native-unwind and continuation boundaries, retaining a precise first-blocker or success record.

**Architecture:** One private runner stages only private copies, observes real guest execution, and uses the existing bounded child/audit helpers. This diagnostic is not the lifetime/identity acceptance fixture; actual failures drive the next smallest implementation change.

**Tech Stack:** Python3.13, local Qiling/Unicorn, existing PE selector, QLWinSingleTest/multiprocess, protected Windows runtime inputs and the previously built characterization probe.

## Global Constraints

- Approved native-unwinding architecture and final12identity/72guest exception executions remain mandatory. No fabricated catches/destructor replay, Python CRT substitution or second frame ledger.
- Existing master checkouts/reviewed commits; no branches/worktrees/push/merge. Preserve old/private evidence and failed runs.
- No acquisition, vendor patch, canonical guest/rootfs rebuild or host-native execution of guest PEs. New output only under exclusive `build/windows-arm64ec-exception-feasibility/<run-id>`.
- Stage-only is pure PE/hash/manifest work, never Qiling construction or initializer execution. Every invocation has a new safe leaf run ID; reuse rejects before writes.
- Preserve A72, public300000000us, count10000000, initializer30000000us and child600s bounds. Approved affinity0xffff applies only inside the validation child and is restored with actual proof.
- Preserve full Python CRT audit from before loader construction through teardown, required initializer success and observed normal exit. CALL overrides are forbidden.
- Source paths, path sets, hashes, sizes and exact mtimes are fenced before/after; hold read-sharing guards over canonical inputs during execution. No source/editor edits while a heavy gate runs.
- The existing POD sample lacks copy/destructor/RAII/rethrow identity events. Its success is feasibility only, not full first-slice or final parity acceptance.

## Inputs And Interfaces

Baseline: parent7085da1cfa35aa9537cb7ff7bfd89984091736cc, Qiling20685f6779e2b71d508639ce514ac39ffa5bd9fc.

Read the immutable probe from `build/windows-arm64ec-exception-characterization/20260920T1117518636274Z-entry-prefix-fixed` and its characterization SHA
`17a1e584a9b197767debae5b439463f3362245c062d57a6eb516025dd375a9b1`.
Use canonical `Qiling/examples/rootfs/arm64ec_windows_runtime` for five base DLLs and all six hives. Additional local runtime is
`C:/Program Files/Microsoft Visual Studio/2022/Community/VC/Redist/MSVC/14.44.35112/arm64/Microsoft.VC143.CRT/vcruntime140_1.dll`, SHA
`42b5f76f1f0ae03c93fc4c107adf83c5f14e86032474860032cfe672d0836546`, rawAMD64/selectedARM64EC.

Private new APIs in `.superpowers/sdd/2026-09-21-windows-arm64ec-exception-feasibility/probe.py`:

```python
def stage_probe(run_root: Path, backend: str) -> dict: ...
def run_probe_child(stage: dict, backend: str) -> dict: ...
def main(argv: list[str]) -> int: ...
```

### Task 1: Run And Diagnose The Actual Probe

- [x] **Step 1: Author the private runner.** Main-guard all entry logic for Windows spawn. CLI modes are mutually exclusive `--stage-only`, `--spawn-check`, `--run`; each requires `--backend Release|Debug` and `--run-id`. Reject unsafe/reused roots, use exclusive JSON writes, and return nonzero on any failure. Name the above three APIs exactly; keep additional helpers private and local.

- [x] **Step 2: Stage once in the parent.** Reuse the existing helper, then add the two noncanonical DLL sources only to the private system directory:

```python
sample, rootfs, dll_paths = test_pe._stage_windows_arm64_cache_rootfs(
    run_root,
    source_sample=char_root / 'sample.exe',
    source_rootfs=source_rootfs,
    required_dlls=('kernel32.dll', 'kernelbase.dll', 'ntdll.dll',
                   'ucrtbase.dll', 'vcruntime140.dll'))
```

Copy `ecpeer.dll` and its map from the probe plus the pinned local `vcruntime140_1.dll` into private `Windows/System32`. Retain the sample/map in `bin` and all six hives. Verify the actual import closure against these seven DLLs and existing API-set resolution; do not preload unrelated msvcp binaries.

Write only a private `windows-manifest.json`: architecturearm64ec, runtime schema1/policyarm64ec-runtime-v1/sample_setarm64ec-runtime/view_schema1/cpuARM64_A72/linkagesMD. Each DLL uses plain-basename `path`, actual `sha256=source_sha256`, actual canonical selected `view_sha256` and `pe_view`. Its sample record `MD/exception-feasibility` uses actual path/hash/view, `pe_view`, runtimeLibraryMD and the exact seven-DLL closure. Preserve hive provenance. No fabricated hashes or modified loader validation.

- [x] **Step 3: Validate staging and real spawn.** Stage-only checks shape, files/hashes/views/hives and observer inputs without constructing Qiling. Spawn-check executes a real Manager/child handshake through `QLWinSingleTest`, returning the child PID and a literal token; `--help` alone is insufficient. Before launching, run unsafe-ID/reuse and modified-private-manifest negative checks without touching canonical inputs.

- [x] **Step 4: Install observation before loading.** Use `_run_with_hybrid_audit` from the integration tests and `is_cpp_runtime_python_code` from the C++ tests. The observation wrapper around `QlLoaderPE.run` must register `loader.ql` for cleanup and failure capture, install hooks and call the original loader. It must not replace native results or guest code. Derive main/catch/throw/entry/exit-thunk addresses from current characterization plus actual image bases. Resolve runtime throw/dispatch/handler/unwind/continue bodies from live selected exports/ranges, never fixed vendor RVAs. Record only actual executed body evidence, not merely imports or entry registration.

- [x] **Step 5: Execute one Release attempt.** The parent supplies the completed stage dict, and the child does not restage:

```python
result = test_pe.QLWinSingleTest(
    lambda: run_probe_child(stage, backend)).run(timeout=600)
profile = {'WINDOWS': {
    'arm64ec_runtime': 'true',
    'arm64ec_cpp_exceptions': 'true',
    'arm64ec_crt_modules': 'ucrtbase.dll,vcruntime140.dll,vcruntime140_1.dll',
    'arm64ec_crt_init_timeout': '30000000',
}}
ql = register_resource(Qiling(
    [stage['sample']], stage['rootfs'], windows_arm64ec=True,
    cputype=ARM64_CPU_MODEL.ARM64_A72, profile=profile,
    libcache=False, verbose=QL_VERBOSE.OFF))
ql.run(timeout=300000000, count=10000000)
```

The Qiling call belongs inside the audited child body, not the parent. Assert actual local package/native-DLL identity, A72 and stableX8664 process ABI. Observe normal ExitProcess status0 and actual main/catch return; validate all required initializer results and zero audited Python CRT calls. Missing native throw/dispatch/handler/unwind/catch evidence is failure, not a partial PASS.

From workspace root, use the existing task environment with these concrete entry commands (separate unused IDs per attempt):

```powershell
& .venv/Scripts/python.exe .superpowers/sdd/2026-09-21-windows-arm64ec-exception-feasibility/probe.py --stage-only --backend Release --run-id stage-check-01
& .venv/Scripts/python.exe .superpowers/sdd/2026-09-21-windows-arm64ec-exception-feasibility/probe.py --spawn-check --backend Release --run-id spawn-check-01
& .venv/Scripts/python.exe .superpowers/sdd/2026-09-21-windows-arm64ec-exception-feasibility/probe.py --run --backend Release --run-id release-probe-01
```

- [x] **Step 6: Preserve and classify any failure.** Save traceback, actual child/parent statuses, audit, lastPC/ISA, loaded images, pending calls, handoff frames, native-role evidence and initializer states before teardown. Keep audit installed through cleanup. Distinguish staging defects, observer defects and actual guest/engine/OS-boundary failures. Use the first real blocker and a focused regression before any production change; do not fix a guest failure by changing its expected output or removing an oracle. A novel ABI/CRT ownership contradiction requires an explicit amendment.

- [x] **Step 7: Continue from evidence.** If Release fails, repair only the nearest proven owner and rerun the same bounded workload in a fresh root. After Release truly passes, run Debug in another fresh root with identical requirements. Review any product change, retain all fences/records and update measured status. Then continue to the approved identity/cleanup acceptance fixture and full matrix; this diagnostic never discharges those obligations, and that carryforward remains pending.

## Bounded Checkpoint Completion

**POD feasibility is complete; full ARM64EC exception parity is not.**

Qiling checkpoint `88f1dc70034c16a90987c4528c99f29719c909e9` is committed on
`master`; Unicorn `8e9c1125` is unchanged. Four product files changed, with ten
new test methods. Parent integration is `0c09f0f3df9a9cfd7fbffa9a3fa015f9c19aea63`.

- `release-probe-07` passed with parent exit `0` and child PID `39636`.
    `debug-probe-01` passed with parent exit `0` and child PID `25956`.
    Debug execution was enabled only after the Release pass.
- Both probes executed native throw, dispatch, handler and unwind code.
    Separate observations verified program bodies, the entry thunk, typed
    `catch$0`, main/try return `EAX=0` and exact return SP, qualified normal exit
    `0`, four required initializers returning `1`, and an empty full CRT audit.
    Both used A72 and the matching backend DLL, restored affinity, and retained
    unchanged input fingerprints.
- The private observer reads pinned archived DIA `#RtlDispatchException`
    metadata and checks live EC ownership, without a hardcoded vendor RVA.
    Exit proof requires the exact live export or body, active ISA, owner,
    parameter and status. Fallback `exitThunk` observation is optional only for
    this POD path. Failed runs `01` through `06` remain failures.
- The full covering gate passed 567 methods per backend with no errors,
    failures, skips, `xfail` or `xpass`. All 4,120 protected paths retained exact
    hashes, sizes and modification times throughout those gates.
- Two source/runner timestamps changed afterward, but all 4,120 file contents
    stayed identical. Precommit checks stopped; old evidence was preserved and
    no timestamps were restored. Fresh revalidation passed 119 methods per
    backend and held all 4,120 current fingerprints unchanged through commit.
- Independent checkpoint review reported no findings and approved both
    specification compliance and code quality.

The remaining acceptance matrix is **12 identities x 3 cache modes x 2 backends
= 72 real guest executions**. RAII, rethrow identity, ownership,
incomplete-constructor cleanup and final native compatibility checks remain
mandatory. The two POD successes do not replace any of these requirements.