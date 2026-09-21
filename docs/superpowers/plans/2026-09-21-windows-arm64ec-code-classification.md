# Windows ARM64EC Code Classification Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development with FILE-READ-ONLY Explore / GPT-5.4 authors and controller relay.

**Goal:** Supply the RtlIsEcCode operating-system metadata query needed by the selected native unwinder, using Qiling's current code ownership.

**Architecture:** Model only the BOOLEAN query, not the unwind operation. Gate its prototype and exact ntdll entry/body by explicit hybrid exception policy, then classify the queried pointer from the current loaded image and registered ISA range, independently of the caller's ISA. Reuse the native-admission target qualification rather than adding another independent ownership source.

**Tech Stack:** Existing Windows dispatcher, ntdll API prototypes, loader image/range state, existing HybridApiTests.

## Status (2026-09-21)

Implemented in Qiling8776e968ce37b7643d822dec02c660ed96e7f7c9. Five new
classification methods and the enclosing API/policy selection passed72test
methods/backend: Release22.643s/Debug22.458s, actual exits0/no skips. All127
protected fixture paths/fingerprints and three source fingerprints were unchanged.
Task and final reviews approved integration. MinorM1 remains deferred: one test
reuses another class's pure private snapshot helper, a maintenance coupling only.
These72methods are not the72required mixed-exception guest executions; native
unwind semantics and the first mixed exception workload remain pending.

## Evidence

The installed SDK10.0.26100.0 winnt.h declaration at22452 is
`BOOLEAN NTAPI RtlIsEcCode(DWORD64 CodePointer)`, guarded by `_M_ARM64EC`.
Read-only inspection of the selected canonical ntdll with SHA256
`7ba4a7e971ad0d6a2ee0826f5f89353e493e024349eeb6adb55e45ce0f841c51`
identified its selected body as the helper both RtlVirtualUnwind and native
RtlLookupFunctionEntry call before choosing the unwind representation. Its native
implementation reads a Windows process-wide code-page bitmap. Qiling does not
own that native bitmap and currently has no RtlIsEcCode hook. These observations
do not prove complete native exception execution; observed RVAs are not production
constants and must not be pinned in the new tests.

## Global Constraints

- Preserve the approved coordinator-assisted native-unwinding design and full12identity/72exception acceptance. This OS query does not fabricate a catch, destructor, handler or unwind result.
- Work on current approved master checkouts with reviewed per-task commits; no branches, worktrees, push or merge. Preserve all private evidence.
- FILE-READ-ONLY Explore/GPT-5.4 authors return exact patches and never execute commands/tests/tasks or write/commit files. Controller applies and validates.
- Allowed edits: `Qiling/qiling/os/windows/windows.py`, `Qiling/qiling/os/windows/dlls/ntdll.py`, and existing `Qiling/tests/test_windows_arm64ec.py`.
- No canonical guest/DLL/hive/manifest/cache/provenance changes, acquisition, rebuild or host-native guest execution.
- Preserve Cortex-A72, public300000000us/count10000000/initializer30000000us/child600s limits, full CRT audits and initializer/exit oracles.
- Normal Stage2 profiles and native ARM64/ordinary x64 dispatch retain their existing unsupported-query behavior; explicit CALL overrides keep precedence.
- No native bitmap allocation, JIT registration, threading, lookup-table rewrite, NtContinue admission or exception event simulation in this task.
- Query scope is current selected executable code ranges. Do not classify arbitrary data, unknown memory or private coordinator helpers as EC merely because they share a page with code.

## Interfaces

Add a one-name `HYBRID_EXCEPTION_PROTOTYPE_APIS` set containing RtlIsEcCode.
Keep its default prototype hidden unless hybrid runtime and cpp_exceptions are
both enabled. The existing explicit-CALL path still bypasses prototype hiding.

Factor the repeated exact-target check into a private method only if needed:

```python
def _is_hybrid_exception_target(self, api_name, address: int, allowed) -> bool: ...
def is_hybrid_exception_api_target(self, api_name, address: int) -> bool: ...
```

The private check has the same semantics as the current native unwind predicate:
hybrid mode, both policy bits, allowed name, exact current ntdll export/body and
live current owner/active-ISA validation. The new public predicate uses the
modeled prototype set. Existing `is_hybrid_native_exception_target` continues to
use ONLY its RtlVirtualUnwind whitelist and native dispatch path.

In ntdll add the SDK-shaped hook. Qiling's existing DWORDLONG descriptor is
ULONGLONG/PARAM_INT64 and represents the SDK DWORD64 parameter; no new alias is
needed in the shared API type catalog.

```python
@winsdkapi(cc=STDCALL, params={'CodePointer': DWORDLONG})
def hook_RtlIsEcCode(ql: Qiling, address: int, params): ...
```

Before querying, require `ql.os.is_hybrid_exception_api_target('RtlIsEcCode',
address)`. A direct ineligible hook invocation raises a clear QlErrorArch.
For the queried pointer, locate the current containing loader image and the
coordinator range. Return integer1 only if the range is arm64ec and its normalized
image path matches that loaded image. Return0 for x64, plain native ARM64,
unclassified, unmapped-image or foreign/stale ownership. Catch only the range
lookup's expected QlErrorArch, not unrelated execution errors. Do not switch ISA,
restore a context, prune frames, or read the pointed-to guest data.

## Task 1: Modeled Code-ISA Query

**Files:** the two existing Windows owners and existing HybridApiTests.

**Consumes:** explicit policy, exact export/body admission, current loaded image
and ExecutableRanges ownership, `_HybridSystemFixture`, `override/run_api`.

**Produces:** the SDK prototype, its policy/target gate, and a metadata-derived
BOOLEAN classification result. No unwind-body substitution.

- [x] **Step 1: Add focused RED coverage.** Resolve the fixture's actual
  RtlIsEcCode export/body and existing EC/x64 target addresses. Hard-assert
  prerequisites rather than skipping. Invoke through the real dispatcher/calling
  convention for both caller ISAs, querying both target ISAs and observing exact
  0/1 return. Include a pointer above32bits to catch argument truncation.

```python
self.assertEqual(self.run_api(query_body, ((DWORDLONG, ec_pointer),), 'arm64ec'), 1)
self.assertEqual(self.run_api(query_entry, ((DWORDLONG, x64_pointer),), 'x64'), 0)
```

  Observe missing API/unsupported dispatch RED before implementation. Protect
  existing fixture state and restore every policy/observer/range/context change.

- [x] **Step 2: Implement the bounded hook and qualification.** Preserve default
  hidden behavior and CALL precedence, use current loaded-image/range ownership
  independent of caller ISA, and immediately rerun focused selectors.

- [x] **Step 3: Add negative and compatibility checks.** Cover null/heap/unknown,
  missing loaded image, removed/foreign/native-only range, wrong API entry,
  disabled/runtime-only policy and explicit overrides. Direct rejected hooks
  must not mutate registers, memory or handoff frames. No native bitmap writes.
  Test the actual hook and loader ownership rather than mocking their answers.

- [x] **Step 4: Run and review.** Full HybridApiTests plus existing disabled
  policy controls on both local backends, actual import/DLL identities, exits,
  no new skips and immutable-input/source fences. Obtain task and one final
  bounded review, then reviewed Qiling and parent commits with measured status.

```powershell
& 'C:/Projekty/Arm64Emu/.venv/Scripts/python.exe' -m unittest -v `
  test_windows_arm64ec.HybridApiTests
```

After integration, execute a bounded genuine native unwind probe with known
metadata/context/stack facts, resolve any required lookup-format boundary from
evidence, and continue to the first real mixed exception guest. This query is
another operating-system prerequisite, not the requested parity completion.