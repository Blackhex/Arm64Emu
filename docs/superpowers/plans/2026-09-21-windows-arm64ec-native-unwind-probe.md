# Windows ARM64EC Native Unwind Probe Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development with FILE-READ-ONLY Explore / GPT-5.4 authors and controller relay.

**Goal:** Execute the selected native RtlVirtualUnwind against controlled packed ARM64 metadata and verify its actual EC-context output before changing function-table lookup.

**Architecture:** Extend the existing real-system HybridApiTests fixture with one bounded native helper probe. Supply test-owned metadata, an EC-layout CONTEXT and a controlled stack frame; let the genuine guest unwinder compute the result. Observe real entry/body/classification and normal return, then compare explicit output register/stack values and preserved state.

**Tech Stack:** Existing native admission and RtlIsEcCode model, local A72/x64 engines, real selected ntdll, existing CONTEXT codec and hybrid API fixture.

## Status (2026-09-21)

Implemented and reviewed in Qilingebbd4db1aadf2ac00e3edd64fe2b68e736f96a20.
The genuine native packed-frame unwind passed on both local backends, each
executing846instructions and returning normally. SP/FP/PC/LR, full Q6/Q15,
flags0x2010000b, establisher frame and actual A72 model are asserted. Enclosing
73API/policy methods passed Release22.388s/Debug22.861s, actual exits0/no skips;
127canonical inputs and seven participating sources remained unchanged. Task and
final reviews found no new issues; existing helper-coupling MinorM1 remains
nonblocking. Only a test changed. The earlier SP0 failure was test setup before
native execution, fixed by transferring the already valid logical caller stack.
This is not real C++ throw/catch or the72mixed-exception guest acceptance.

## Global Constraints

- Approved native-unwinding architecture and full12identity/72exception acceptance remain mandatory. Synthetic metadata with a genuine native helper is not a C++ throw/catch or mixed-exception acceptance result.
- Current master checkouts and reviewed per-task commits only; no branches, worktrees, push or merge. Preserve all failed and successful private evidence.
- FILE-READ-ONLY Explore/GPT-5.4 authors read and return exact patches only. Controller owns all execution, edits and commits.
- Initial edits are limited to existing `Qiling/tests/test_windows_arm64ec.py`, extending HybridApiTests. A failed real execution must identify the controlling production boundary before any repair; no speculative extra API admission.
- No canonical DLL/guest/hive/manifest/cache/provenance changes, acquisition, rebuild, vendor patches or host-native guest execution.
- Cortex-A72, public300000000us/count10000000/initializer30000000us/child600s limits and full audits/oracles remain unchanged. The existing bounded helper call timeout10000000us is not increased.
- Execute real RtlVirtualUnwind guest code, not a CALL override or Python unwind substitute. RtlIsEcCode remains the already verified OS metadata model.
- Do not rewrite lookup tables, add second frame ledgers, fabricate native events or weaken expected results to turn a failed probe green.

## Controlled Input And Oracle

The ARM64 packed unwind contract is documented by Microsoft. Use the single
prolog/epilog encoding for a64byte function, no saved integer/FP register area,
no parameter homing, chained FP/LR and16byte frame:

```text
Flag=1, FunctionLength=16 (units of4), RegF=0, RegI=0, H=0,
CR=3, FrameSize=1 (units of16), packed word=0x00e00041.
```

This represents `stp fp,lr,[sp,#-16]!; mov fp,sp` and its matching epilog.
Use a currently registered EC code pointer inside a sufficiently large real
selected code range solely for correct code-ISA classification. Set the supplied
FunctionEntry.BeginAddress relative to its live image base and ControlPc at
BeginAddress+0x10, away from the synthetic prolog/epilog. This is explicitly
synthetic unwind metadata; it does not claim to describe that actual function's
real prolog, which is never executed as the frame being unwound.

Allocate the8byte FunctionEntry,0x4d0 EC context and output cells in private
guest heap. Put the controlled16byte frame at an aligned mapped address within
the logical stack well below the native helper's current SP, preserving and
restoring its original bytes. Assert enough separation/bounds before execution.
Do not overlap the helper's active stack or rely on unmapped memory.

Seed a full-core context with flags0x0010000b, canonical supported status fields,
ControlPc, SP and FP at the controlled frame; make old LR/FP distinguishable from
saved values. Store a literal saved FP and a valid selected return PC in the
frame. Distinct full SIMD patterns make a destructive context conversion visible.
Pass HandlerType0, live image base, ControlPc, supplied FunctionEntry pointer,
context pointer and output cells through the real eight-argument EC convention.

On a successful native return, require handler result0, context SP advanced16,
FP restored to the saved FP and PC/LR derived from the saved LR. Assert preserved
unrelated nonvolatile/SIMD fields using direct record-byte/register reads. Record
actual context flags and establisher output and compare them to the documented
or directly established native contract; do not invent unwind-to-call PC
subtraction. Observe actual native body instructions and RtlIsEcCode arguments,
not just the exported entry or a default zero return value.

## Task 1: Genuine Packed-Frame Unwind

**Files:** initially existing HybridApiTests only.
**Consumes:** actual ntdll export/body, `_hybrid_exception_target`, `run_api`,
`HybridContextRecord`, real metadata classification and shared memory.
**Produces:** a bounded native helper regression and measured ABI evidence.

- [x] **Step 1: Add the probe test and run it immediately.** Reuse the nearest
  fixture/helpers, explicit literals and normal cleanup. Real native code must
  execute; CALL replacement of RtlVirtualUnwind or an internal unwinder is forbidden.
  A pass is new native behavior coverage; a failure must retain exact native PC,
  API, context/stack and exception evidence before a local repair is considered.

```python
result = self.run_api(unwind_body, arguments, 'arm64ec')
self.assertEqual(result, 0)
self.assertEqual(restored_sp, frame_sp + 0x10)
self.assertEqual(restored_pc, saved_lr)
```

- [x] **Step 2: Resolve only an observed local blocker.** If the real probe
  fails, trace its exact immediate native/API boundary and add a focused RED
  check before the smallest required production repair. Do not change the CPU,
  limits, native bodies or expected stack/register values. If no failure exists,
  do not manufacture a production edit.
- [x] **Step 3: Verify both backends and sensitivity.** Run the probe and
  enclosing HybridApiTests/disabled-policy controls on Release/Debug, with actual
  imports/DLL, native entry/instruction and normal-return observations. Distinct
  saved values and unchanged unrelated context must reject no-op/partial unwind.
  Protect all canonical inputs and exact tested source fingerprints.
- [x] **Step 4: Review and integrate.** Task and one final bounded review with
  native evidence, reviewed Qiling commit and measured parent plan/gitlink.
  Carry the existing nonblocking snapshot-helper MinorM1 into final Stage3 review.

After this probe, use its actual result to implement any required ISA-qualified
lookup boundary and the queued CONTEXT-pointer continuation, then execute the
first MD/Od/x64-driver/EC-DLL C++ exception. Do not substitute this helper probe
for required object identity, cleanup, native handler and normal guest exit proof.