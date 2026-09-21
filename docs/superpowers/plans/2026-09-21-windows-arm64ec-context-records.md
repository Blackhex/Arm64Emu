# Windows ARM64EC Context Records Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development. The user approved automatic continuation on the existing master checkouts, per-task commits, and FILE-READ-ONLY delegate-authored source/test patches relayed by the controller.

**Goal:** Add an immutable, lossless raw x64/ARM64EC CONTEXT record codec as the first production prerequisite for coordinator-assisted native unwinding.

**Architecture:** Extend the existing context owner with a byte-record type. It reads the verified SDK overlay without touching engines or interpreting which registers a requested context group permits restoring. Engine adaptation, continuation validation and policy admission follow separately within the approved Stage 3 architecture.

**Tech Stack:** Python/unittest, existing Qiling context module and hybrid tests, Windows SDK 10.0.26100.0 layout, local Release/Debug Unicorn bindings.

## Status (2026-09-21)

Implemented and reviewed in Qiling `8e8ff25a3e67ad4257f6cfd00d372b6e06f763a9`.
The 11 new record tests plus5 existing context tests passed on both local backends:
Release0.010s and Debug0.012s, actual exits0, no skips. Task and final bounded-slice
reviews reported no findings; tested file bytes/sizes/exact mtimes were unchanged
through the Qiling commit. This is raw storage support only, not register-group
restoration, exception admission or guest execution. Native Stage3 remains pending.

## Global Constraints

- The approved [mixed-exception specification](../specs/2026-09-20-windows-arm64ec-mixed-exceptions-design.md) governs the work. This prerequisite is not complete CONTEXT restoration, exception execution or full parity.
- Existing master checkouts and per-task commits are authorized. No branches, worktrees, push, merge or unrelated cleanup.
- Source/test authors remain FILE-READ-ONLY Explore/GPT-5.4 delegates. The controller applies patches, runs checks, reviews evidence and commits reviewed changes.
- Preserve canonical guests, DLLs, all six hives, manifests, cache records and provenance. No canonical rebuild/setup, DLL acquisition or host-native guest execution.
- Cortex-A72, public timeout300000000us, instruction count10000000, initializer limit30000000us and child bound600s remain unchanged. This pure codec does not execute a guest.
- Do not modify `HybridContext`, coordinator behavior, policies, tasks, loaders or cache formats. No exception profile is enabled by this task.
- Extend `Qiling/qiling/os/windows/arm64ec_context.py`; reuse `Qiling/tests/test_windows_arm64ec.py` beside `HybridContextTests`. No new production or test file is needed.

## Record Contract

```python
@dataclass(frozen=True)
class HybridContextRecord:
    data: bytes

    @property
    def flags(self) -> int: ...

    def registers(self, isa: str) -> dict[str, int | tuple[int, int]]: ...

    def replace_registers(
        self, isa: str, values: Mapping[str, int | tuple[int, int]]
    ) -> 'HybridContextRecord': ...
```

The constructor has only `data`, not a flags override. Accept only bytes,
bytearray or memoryview, copy to immutable bytes, then require exactly0x4d0bytes.
Decode `.flags` from the DWORD at0x30; it can never disagree with `.data`.
Require architecture0x00100000 and at least one bit from core group mask0x0000000b
(CONTROL1, INTEGER2, FLOATING_POINT8). Permit optional UNWOUND_TO_CALL0x20000000.
Reject every other bit, including SEGMENTS4, DEBUG_REGISTERS0x10, XSTATE0x40 and
native ARM64 architecture flags. Prefix new constants with `CONTEXT_RECORD_`.

Accessors are raw storage views, not instructions to restore register groups.
All modeled fields are readable regardless of the accepted core group subset.
Opaque EFLAGS, MXCSR, segment/debug/reserved/vector-extension bytes are preserved
but not exposed or interpreted in this slice. No NZCV or FP-control conversion.

Names and ISA arguments are exact and case-sensitive. Supported ISAs are `x64`
and `arm64ec`; unknown ISA raises ValueError. Unknown/blocked register names raise
KeyError. Scalar register values are unsigned integers, excluding bool, with
64-bit integer or128-bit vector width. x64 FP values are exactly2-tuples of
unsigned64-bit mantissa and unsigned16-bit exponent, both excluding bool.
Wrong value/container types raise TypeError; negative/overflow values raise
ValueError. `values` must be a Mapping. Every failed call leaves original bytes
and caller input unchanged. Every successful update changes only named storage.

## Verified Layout

The independent SDK definition is `winnt.h` lines6895..7058 under the installed
10.0.26100.0 SDK. The corrected compiler characterization confirms size0x4d0,
alignment16, X8=.78, SP=.98, PC=.f8, LR=.120, V=.1a0 and ContextFlags=.30.

```python
x64_offsets = {
    'RAX': 0x78, 'RCX': 0x80, 'RDX': 0x88, 'RBX': 0x90,
    'RSP': 0x98, 'RBP': 0xa0, 'RSI': 0xa8, 'RDI': 0xb0,
    'R8': 0xb8, 'R9': 0xc0, 'R10': 0xc8, 'R11': 0xd0,
    'R12': 0xd8, 'R13': 0xe0, 'R14': 0xe8, 'R15': 0xf0,
    'RIP': 0xf8,
}
vector_offsets = {index: 0x1a0 + index * 16 for index in range(16)}
fp_offsets = {index: 0x120 + index * 16 for index in range(8)}
```

Reuse existing `INTEGER_OVERLAY` logical pairs with these literal x64 offsets.
Add ARM64EC SP/RSP and PC/RIP. Existing `X87_LOW_OVERLAY` maps X30,X6,X7,X9,X10,
X11,X12,X15 to the low64 bits of FP0..7. Four16-bit words at128/138/148/158 form
X16, least significant first;168/178/188/198 similarly form X17. Map Q0..15 to
XMM0..15, preserving all128 bits. Canonical EC names use X29 and X30, not FP/LR.
X18, X13, X14, X23, X24, X28 and Q16..31 have no accessor. Group flags are not
register-map keys and are never rewritten by `replace_registers`.

## Task 1: Implement And Verify The Record

**Files:** the existing context module and `test_windows_arm64ec.py` only.
**Consumes:** `INTEGER_OVERLAY`, `X87_LOW_OVERLAY`, verified SDK offsets.
**Produces:** `HybridContextRecord` with the exact interface above.

- [x] **Step 1: Add focused tests first.** Add `HybridContextRecordTests` beside
  `HybridContextTests`. Access the absent API through a module alias/getattr or
  local import so the RED failure does not prevent existing tests importing.
  Use literal offsets, not production tables, as the expected-byte oracle.

```python
raw = bytearray([0xa5] * 0x4d0)
raw[0x30:0x34] = (0x0010000b).to_bytes(4, 'little')
raw[0x78:0x80] = bytes.fromhex('1122334455667788')
record = record_type(raw)
self.assertEqual(record.registers('arm64ec')['X8'], 0x8877665544332211)
self.assertEqual(record.registers('x64')['RAX'], 0x8877665544332211)
expected = bytearray(raw)
expected[0x128:0x12a] = bytes.fromhex('cdab')
updated = record.replace_registers('x64', {'FP0': (0xa5a5a5a5a5a5a5a5, 0xabcd)})
self.assertEqual(updated.data, bytes(expected))
self.assertEqual(updated.registers('arm64ec')['X16'] & 0xffff, 0xabcd)
self.assertEqual(record.data, bytes(raw))
```

  Cover detached immutable input for all3buffer types, exact/invalid lengths,
  all accepted core-group combinations with/without marker, and invalid flag
  families/bits. Cover every integer pair, scattered X16/X17, all8FP pairs,
  all16SIMD values with distinguishable upper halves, full untouched-byte equality,
  unknown/blocked names/ISAs, invalid mapping/pair/scalar types, bool, negative and
  overflow values. Returned dictionaries must not alias internal state.

- [x] **Step 2: Run the RED class.** Select
  `test_windows_arm64ec.HybridContextRecordTests` on Release. Retain the actual
  missing-API failure before implementation; never mislabel import/setup failure.

- [x] **Step 3: Implement the pure codec.** A frozen record validates/copies in
  `__post_init__`. `.flags` reads its stored DWORD. `registers` returns a fresh map;
  scalar reads use little-endian fixed-width slices, FP returns mantissa/exponent
  tuples, X16/X17 combine their four words. `replace_registers` validates the ISA,
  mapping keys and values, copies bytes into a local bytearray, writes only the
  selected slices and constructs a fresh record. Do not call any engine API.

```python
value = sum(int.from_bytes(raw[0x128 + index * 16:0x12a + index * 16], 'little')
            << (16 * index) for index in range(4))
```

- [x] **Step 4: Run the focused class GREEN, then both classes on both backends.**
  Run from `Qiling/tests` using the workspace virtualenv. Save/restore environment
  and cwd; assert actual local Qiling/Unicorn imports and loaded native DLL path.

```powershell
$env:PYTHONPATH='C:/Projekty/Arm64Emu/Unicorn/bindings/python'
$env:LIBUNICORN_PATH='C:/Projekty/Arm64Emu/build/Release'
& 'C:/Projekty/Arm64Emu/.venv/Scripts/python.exe' -m unittest -v `
  test_windows_arm64ec.HybridContextRecordTests test_windows_arm64ec.HybridContextTests
```

  Repeat with Debug. No guest compiler, rootfs, acquisition or full runtime gate is
  needed for an otherwise uncalled byte codec; preserve existing test selection.

- [x] **Step 5: Review the task and final bounded slice.** Review exact two-file
  diff, independent byte oracles, invalid-input behavior, resource immutability
  and unchanged existing context behavior. Resolve findings with focused checks.

- [x] **Step 6: Commit and integrate the reviewed tested source.** Qiling commit
  includes only the two touched files. Parent records the reviewed gitlink and
  measured plan status; no branch/push/merge. Check tested hashes through commits.

```powershell
git -C Qiling add -- qiling/os/windows/arm64ec_context.py tests/test_windows_arm64ec.py
git -C Qiling commit -m 'feat: add ARM64EC context record codec'
git add -- Qiling docs/superpowers/plans/2026-09-21-windows-arm64ec-context-records.md
git commit -m 'chore: integrate ARM64EC context record codec'
```

## Next Boundary

Continue automatically to the engine-context adapter and atomic coordinator
continuation work using this verified storage contract. Before policy enablement,
prove requested-group semantics, thread/target/stack validation, rollback and
genuine native exception dispatch. The complete12-identity/72-execution Stage 3
matrix remains required; this codec is not a reduced completion criterion.