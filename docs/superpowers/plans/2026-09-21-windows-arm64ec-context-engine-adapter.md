# Windows ARM64EC Context Engine Adapter Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development. Continue automatically with FILE-READ-ONLY source/test delegates and controller validation on the approved master checkouts.

**Goal:** Transfer supported x64-compatible CONTEXT groups between immutable records and the two existing engines, preserving unrequested state and rolling back failed restores.

**Architecture:** Add pure status conversions and narrowly scoped methods to `HybridContext`. These are register-transport primitives, not NtContinue or exception-policy admission. The coordinator remains responsible for target ISA, stack, thread, ledger and execution validation before any continuation.

**Tech Stack:** Existing Python/unittest, `HybridContextRecord`, real Cortex-A72/x64 Unicorn register APIs, verified Windows SDK layout and native capture/copy observations.

## Status (2026-09-21)

Implemented and reviewed in Qiling commits `c7c6d8eb` and
`f8381884ceb0d512663d4f84166044810db9195f`. The final five-class selection passed
69tests on each local backend: Release0.164s, Debug0.228s, actual exits0 and no
skips. Tested source hashes/sizes/exact mtimes remained unchanged through commits.
Task and final plan reviews found no code defects. Capture/restore primitives
remain unwired to continuation or exception policy; no guest PE exception run
or full Windows context compatibility is claimed.

## Global Constraints

- The approved [Stage 3 specification](../specs/2026-09-20-windows-arm64ec-mixed-exceptions-design.md) remains binding. No Python catches/destructor replay, vendor patches, increased budgets, MAX CPU, or skipped acceptance cases.
- Keep Cortex-A72; public300000000us, count10000000, initializer30000000us and child600s unchanged. Synthetic bounded CPU tests are not guest application acceptance.
- Existing master checkouts, reviewed per-task commits and parent integration are approved. No worktree/branch/push/merge. Preserve previous private evidence.
- Source/test authors are FILE-READ-ONLY Explore/GPT-5.4 delegates; controller relays patches and runs checks. Tests remain in `Qiling/tests/test_windows_arm64ec.py`.
- Production changes stay in `Qiling/qiling/os/windows/arm64ec_context.py`. No new production/test files, policy enablement, guest fixture rebuild, rootfs edits, DLL acquisition, cache changes or task expansion.
- These methods must not call emu_start, switch active ISA, change thread identity/stack bounds, prune frames or modify coordinator queues. Unselected engine state stays unchanged on success; both engines and thread state are restored on failure.
- Capture is side-effect-free. Restore never treats successful reg_write alone as proof that the backend retained a value.

## Grounded Semantics

The local ARM64EC-selected ntdll capture body writes flags0010000b and explicitly
converts NZCV/FPCR/FPSR to EFLAGS/MXCSR. Its x64 context-copy helper confirms the
physical groups: CONTROL includes RIP,RSP,CS,SS,EFLAGS; INTEGER includes the other
15GPR slots; FLOAT includes MXCSR at34 and the FXSAVE storage100..2a0. This adapter
implements those physical groups; it does not infer an ISA from their placement.

The existing raw record is authoritative for field layout, not restoration
permission. X18 and GS_BASE have no context slots and remain unchanged.
ARM64EC extra integer aliases in x87 storage belong to this physical FLOAT
transport group. Requested core groups are bits1,2,8; the unwind marker is
record metadata, never a request to guess or adjust a return address.

Real backend probes establish two limitations to test explicitly: A72 masks
FPCR exception-enable/FZ16 bits; x87 FPTAG readback classifies live FP contents.
A synthetic FXSAVE64 probe confirms saved FP slots are logical ST order, rotated
by TOP, while its tag bits describe physical slots. Do not assume FP0 is ST0.
The probe did not establish FXSAVE's data-pointer fidelity; pointer transport
tests use the register API and must not claim general FXSAVE instruction parity.

## Task 1: Pure Status Conversion

**Files:** existing context module and new `HybridContextStatusTests` in its
existing hybrid test module.

**Produces:**

```python
def encode_arm64ec_status(nzcv: int, fpcr: int, fpsr: int) -> tuple[int, int]: ...
def decode_arm64ec_status(
    eflags: int, mxcsr: int, *, current_fpcr: int, current_fpsr: int
) -> tuple[int, int, int]: ...
```

Encode returns `(eflags, mxcsr)`; decode returns `(nzcv, fpcr, fpsr)`. Inputs are
unsigned32-bit integers excluding bool. Encode NZCV accepts only bits31..28.
Decode MXCSR rejects reserved bits16..31. Decode preserves current FPCR/FPSR
bits outside the explicit mapping; it does not alter engines or claim every
mapped FPCR bit is implemented by Cortex-A72.

Exact native-capture projection:

```python
nzcv_to_eflags = ((31, 7), (30, 6), (29, 0), (28, 11))
fpsr_to_mxcsr = ((0, 0), (1, 2), (2, 3), (3, 4), (4, 5), (7, 1))
fpcr_enable_to_mxcsr_mask = ((8, 7), (9, 9), (10, 10), (11, 11), (12, 12), (15, 8))
fpcr_to_mxcsr = ((19, 6), (22, 14), (23, 13), (24, 15))
```

EFLAGS starts at202; NZCV condition bits are added. Exception-enable bits are
inverted when mapped to MXCSR mask bits; all other listed mappings are direct.
Decode performs the inverse projection, not arbitrary x64-flag translation.

- [x] **Step 1: Add tests and observe RED.** Use local API lookup so missing
  functions do not break module imports. Include these independent literals:

```python
self.assertEqual(encode(0, 0, 0), (0x202, 0x1f80))
self.assertEqual(encode(0xf0000000, 0, 0x9f), (0xac3, 0x1fbf))
self.assertEqual(encode(0, 1 << 22, 0), (0x202, 0x5f80))
self.assertEqual(encode(0, 1 << 23, 0), (0x202, 0x3f80))
self.assertEqual(encode(0, 1 << 8, 0), (0x202, 0x1f00))
```

  Test each mapped bit independently, both rounding bits, status flags, inverted
  masks, preservation of unmapped current state, invalid widths/types and
  all16condition combinations. Expected values must not use production tables.

- [x] **Step 2: Implement pure conversions.** Use the existing unsigned-value
  validation style; constants are immutable tuples. Do not introduce FPCR
  capability assumptions or silently accept MXCSR reserved bits.

- [x] **Step 3: Run focused and covering checks on both backends.** Select
  `HybridContextStatusTests`, then include `HybridContextRecordTests` and
  `HybridContextTests`; verify actual imported source and native DLL paths.
- [x] **Step 4: Task review and commit.** Commit only the two Qiling files after
  verified results and review. Parent gitlink waits until both adapter tasks pass.

## Task 2: Group-Scoped Capture And Transactional Restore

**Files:** same context module; add `HybridContextRecordTransferTests` next to
the existing context classes, reusing `_engines()` and `HybridThread`.

**Consumes:** `HybridContextRecord`, Task1 conversions, existing pair
`capture()`/`restore()` snapshots. **Produces:**

```python
class HybridContext:
    def capture_record(self, isa: str, template: HybridContextRecord) -> HybridContextRecord: ...
    def restore_record(self, isa: str, record: HybridContextRecord) -> None: ...
```

Both require an exact supported ISA and a HybridContextRecord; reject wrong
types before writes. Core-group bits come from the record header. Capture copies
the supplied template and edits only requested fields; flags and all other bytes
remain unchanged. It captures current register values, not the caller frame of
RtlCaptureContext. No PC adjustment or handoff inference occurs here.

Group transport rules:

- CONTROL x64: RSP,RIP,EFLAGS and selectorsCS/SS at38/42. CONTROL EC: SP,PC,NZCV
  via EFLAGS44; AMD64 selectors remain opaque and unchanged for EC.
- INTEGER: 15x64 GPRs exceptRSP/RIP, or their existing INTEGER_OVERLAY EC aliases.
- FLOAT EC: Q0..15, all8 X87_LOW_OVERLAY aliases and X16/X17, plus FPCR/FPSR
  converted through MXCSR34. Capture also writes the duplicate MXCSR118. Keep
  other x87 control/header bytes opaque; they are not ARM64EC register state.
- FLOAT x64: XMM0..15 and FP0..7 in logical TOP order. Transport FPCW100/2bytes,
  FPSW102/2, abridged FTW104/1, FOP106/2, 64-bit FIP108 and FDP110; canonical
  MXCSR34 is used for restore, and capture writes both34 and118. FXSAVE64 pointer
  storage is used for the x64 view; legacy FCS/FDS do not receive separate writes.
  Other reserved bytes and MXCSR-mask bytes remain template-owned.
- For x64 FP slots, physical index is `(TOP + logical_index) % 8`. Abridged tag
  conversion preserves physical empty/nonempty state; compare abridged readback,
  not an invented echo of the backend's full classified tag word.

Restore first builds and validates its complete intended write set, then saves
both-engine/thread state with existing capture(). Write only the requested
target engine fields. Verify architecturally significant readback for all writes,
including full vectors, FP mantissa/exponents, selectors/status and FPCR/FPSR.
Reserved/opaque bytes are not engine state and are not verified as such. A backend
masking a requested value is rejection, followed by restore(saved) and re-raise.
No exception from the write/readback path may leave a partially applied record.
No requested-group omission may silently become a whole-engine restore.

- [x] **Step 1: Add real-engine tests and observe RED.** Seed both engines with
  distinct values and existing thread/frame metadata. Use literal record bytes
  for restore, and independent expected offsets for capture, not codec roundtrip
  alone. Cover each core group separately, their combinations and the unwind
  marker; unrequested target fields and the whole inactive engine stay unchanged.

```python
engines = _engines()
thread = HybridThread('arm64ec', 0x700000, 0x900000, 0x8f0000, [])
context = HybridContext(engines, thread)
raw = bytearray(0x4d0)
raw[0x30:0x34] = (0x00100002).to_bytes(4, 'little')
record = HybridContextRecord(raw)
captured = context.capture_record('arm64ec', record)
self.assertEqual(captured.flags, 0x00100002)
self.assertEqual(thread.active_isa, 'arm64ec')
```

  Test full Q/XMM upper halves, x87 TOP3 with nonempty and empty physical slots,
  TEB aliases, blocked EC registers, YMM high halves and frame order. Failure
  injection after a successful register write must restore both full engine
  snapshots and thread metadata. Also test EC FLOAT with MXCSR1f00: A72 cannot
  retain FPCR.IOE, so restoration must reject and roll back without switching CPU.

- [x] **Step 2: Implement capture.** Use existing record register aliases for
  mapped values and bounded byte writes for status/environment fields. No guest
  memory reads/writes, emulation calls, flags overrides or global state changes.
- [x] **Step 3: Implement transactional restore.** Keep group selection separate
  from preparation, application and readback. Reuse the existing pair snapshot;
  do not add another thread/frame ledger. Rerun each focused failing check first.
- [x] **Step 4: Run both-backend covering tests.** Include all new status/record/
  transfer classes, existing HybridContextTests and HybridCoordinatorTests.
  No profile or production caller is added, so guest acceptance remains separate.
- [x] **Step 5: Task/final review, commit and integrate.** Preserve exact tested
  source identities and prior evidence; update measured plan status. No merge or
  push. Report unsupported states rather than claiming complete Windows context
  or floating-point compatibility.

## Commands And Next Boundary

Run from `Qiling/tests` with workspace `.venv/Scripts/python.exe`,
PYTHONPATH=Unicorn/bindings/python and LIBUNICORN_PATH=build/Release or build/Debug.
Restore cwd/environment after each command and reject skipped gates.

```powershell
& 'C:/Projekty/Arm64Emu/.venv/Scripts/python.exe' -m unittest -v `
  test_windows_arm64ec.HybridContextStatusTests `
  test_windows_arm64ec.HybridContextRecordTransferTests `
  test_windows_arm64ec.HybridContextRecordTests `
  test_windows_arm64ec.HybridContextTests `
  test_windows_arm64ec.HybridCoordinatorTests
```

Continue to coordinator-owned target/thread/stack/ledger validation and native
exception delegation. These primitives alone must never enable NtContinue or
prune handoff frames. Full12identities/72exception executions and retained
compatibility gates remain mandatory before a parity claim.