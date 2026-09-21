# Windows ARM64EC Exception Function Lookup Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development with FILE-READ-ONLY Explore / GPT-5.4 authors and controller relay.

**Goal:** Return the correct live runtime-function entry for an EC or x64 ControlPc under explicit hybrid exception policy.

**Architecture:** Keep the existing primary x64 table and lookup API unchanged for normal profiles. Add one loader-owned exception lookup that selects by current code ownership, obtains EC records from the already validated supplementary table, and returns the original mapped record address. Route only a qualified RtlLookupFunctionEntry under the explicit policy through it.

**Tech Stack:** Existing selected-image metadata, supplementary ARM64 extent decoder, Windows API dispatcher, real hybrid API fixtures.

## Status (2026-09-21)

Implemented and reviewed in Qiling1a23d32208d55907cf3ecb3e45dde9e01a405367.
Seven new lookup methods passed after the observed EC-null-answer RED. Enclosing
API/supplementary/default-policy selection passed89methods per backend:
Release51.149s/Debug50.940s, actual exits0/no skips. All127canonical input paths
and fingerprints plus four source fingerprints were unchanged. Task and final
reviews accepted the bounded change. A positive4mod8table test remains an
explicit nonblocking coverage gap; source enforces4byte alignment. No cache or
default primary lookup contract changed. First real mixed C++ exception and
the72guest exception executions remain pending.

## Evidence

Selected native RtlVirtualUnwind has now genuinely consumed an8byte ARM64 packed
record for an EC ControlPc, restoring the0x4d0 EC context on both backends. Static
inspection of the same selected ntdll shows native RtlLookupFunctionEntry choosing
8byte records when RtlIsEcCode is true. The loader currently retains those decoded
records in `hybrid_function_extents` and their checked table RVA/size in selected
`view.metadata.fields[16]`/`[17]`. The existing public primary lookup deliberately
uses12byte x64 entries and does not describe EC bodies; preserve that contract.

## Global Constraints

- Approved native-unwinding design/full12identities/72exception executions remain mandatory. Function lookup is an OS metadata boundary, not an unwind/catch/destructor implementation.
- Current master checkouts with reviewed per-task commits; no branches, worktrees, push or merge. Preserve all evidence.
- FILE-READ-ONLY Explore/GPT-5.4 source/test authors return exact patches, no commands/tests/tasks/writes/commits; controller applies and validates.
- Allowed edits: `Qiling/qiling/loader/pe.py`, `Qiling/qiling/os/windows/windows.py`, `Qiling/qiling/os/windows/dlls/ntdll.py`, and existing `Qiling/tests/test_windows_arm64ec.py`.
- No fixture/DLL/hive/manifest/cache/provenance changes, acquisition, rebuild, vendor patches or host-native guest execution.
- Preserve Cortex-A72, public300000000us/count10000000/initializer30000000us/child600s bounds and full audits/oracles.
- Do not change primary `lookup_function_entry`, `_function_table_arch`, `runtime_function_entry_size`, cache schemas, `lookup_hybrid_function_extent` result shape, or RtlLookupFunctionTable in this task.
- Native ARM64, ordinary x64 and exception-disabled hybrid dispatch keep existing behavior. Explicit CALL overrides retain precedence.
- Reuse current image/range/view/supplementary ownership. No new independent table registry, serialized process pointers, guessed RVAs or handler execution.

## Interfaces

Add a loader method:

```python
def lookup_hybrid_exception_function_entry(self, control_pc: int) -> Tuple[int, int]: ...
```

Return `(image_base, original_mapped_record_address)` for a valid record, or
`(image_base, 0)` when a current owning image has no matching record. Return
`(0, 0)` when no current loaded image/current selected view/code ownership can
authorize the pointer, including native-only ARM64 and foreign/stale ranges.
The lookup is independent of the currently active caller ISA.

Require hybrid mode, current containing image, its current selected view at that
base/path and a coordinator range for that same image. The queried range chooses
the table, never the stable process architecture or active caller ISA.

For arm64ec, reuse `lookup_hybrid_function_extent(base, control_pc)` and check
its source/schema/path/ISA match the current view. Use validated metadata fields
16/17 for table RVA/size; require nonzero aligned/bounded table, complete8byte
records, a matching entry count, and returned index inside it. Derive address as
`base + table_rva + index * 8`. Check the current mapped8bytes equal the returned
`(BeginAddress, UnwindData)` record before returning it. A mismatched/malformed
table or changed record bytes raises QlErrorArch, never a stale native pointer.
Missing supplementary table/extent is a no-record answer, not primary fallback.

For x64, use the unchanged primary lookup/index and original exception-directory
RVA with12byte stride. Verify the mapped triple matches the selected
`BeginAddress, EndAddress, UnwindData` before returning it. Missing primary table
or entry gives `(base, 0)`. Do not replace or modify either table.

Keep `HYBRID_EXCEPTION_PROTOTYPE_APIS` limited to newly hidden prototypes.
Introduce a modeled-target set that also contains RtlLookupFunctionEntry and use
it in `is_hybrid_exception_api_target`; this must NOT hide the already-existing
RtlLookupFunctionEntry prototype outside the new policy. Native whitelist still
contains only RtlVirtualUnwind.

In `hook_RtlLookupFunctionEntry`, take the new path only when the existing exact
target/policy predicate admits RtlLookupFunctionEntry at that current API entry.
Write the returned base to nonzero ImageBase pointer and return the entry address.
Keep HistoryTable handling unchanged. Otherwise run the original hook path
unchanged. Do not turn an unqualified name/address into exception-specific lookup.

## Task 1: Qualified Mixed-ISA Entry Lookup

**Files:** the three existing production owners and HybridApiTests.
**Consumes:** selected views, primary tables, supplementary extent helper,
metadata16/17, live shared memory and exact modeled-target policy.
**Produces:** the exact loader method and qualified hook path above.

- [x] **Step 1: Add the nearest real-image RED tests.** Resolve actual
  RtlLookupFunctionEntry export/body and real EC/x64 PCs with known registered
  records. Independently derive expected table addresses and record bytes from
  the selected view. Query both target ISAs from both caller ISAs through the
  real API runner. Observe the current wrong/null EC answer or missing helper
  before production edits; no fixture/import failure counts as behavioral RED.

```python
self.assertEqual(actual_entry, image.base + extra_rva + expected_index * 8)
self.assertEqual(bytes(self.ql.mem.read(actual_entry, 8)), expected_record)
```

- [x] **Step 2: Implement loader selection and qualified dispatch.** Use
  existing ownership/decoding rather than a second parser. Revalidate live
  record bytes and reject malformed/stale metadata before returning a pointer.
  Immediately rerun the same focused selectors.
- [x] **Step 3: Add negative/compatibility checks.** Wrong caller-independent
  ISA selection, missing/current-view mismatch, removed/foreign/native-only
  ranges, bad table RVA/size/index, changed live record bytes, no-record leaf,
  disabled profile and explicit override. Restore all test-owned mutations and
  prove old primary-table answers/contents stay unchanged. Do not execute the
  native unwinder with malformed data merely to test lookup rejection.
- [x] **Step 4: Verify and review.** Full HybridApiTests and relevant
  supplementary-table/default-policy controls on both backends with actual
  imports/DLL identities, zero new skips, canonical input and source fences.
  Task/final bounded review, reviewed Qiling commit and measured parent integration.

Next connect the validated Windows CONTEXT pointer to queued continuation and
execute the first real MD/Od/x64-driver/EC-DLL exception. Do not stop at lookup
or confuse metadata lookup coverage with the required72guest executions.