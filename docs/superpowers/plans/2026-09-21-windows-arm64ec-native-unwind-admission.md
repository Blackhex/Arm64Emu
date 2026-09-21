# Windows ARM64EC Native Unwind Admission Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development with FILE-READ-ONLY Explore / GPT-5.4 authors and controller relay.

**Goal:** Let an explicitly enabled hybrid exception policy delegate the current selected `ntdll!RtlVirtualUnwind` export/body to genuine guest code.

**Architecture:** Add one bounded admission predicate beside the existing native pointer predicate. Require exact current export/body binding and live loaded-image/range/active-ISA ownership for either address. Reuse the existing native observation branch, which already leaves explicit CALL overrides in control.

**Tech Stack:** Existing Windows API dispatcher, selected-image ownership, real hybrid system fixture, Python unittest.

## Status (2026-09-21)

Implemented and reviewed in Qiling074f91a92573acd78823ebb5a95bb2f507191a0c.
Four ownership tests and three dispatcher tests passed after separate observed
RED checks. The enclosing API class plus two disabled-policy controls passed
67methods per backend: Release22.333s/Debug22.977s, actual exits0/no skips. All127
protected fixture paths/fingerprints and tested source fingerprints were unchanged.
Task and final bounded reviews found no issues. This admits exactly the current
selected RtlVirtualUnwind export/body under explicit policy; it does not prove
native unwind semantics or the first mixed exception/72execution acceptance.

## Global Constraints

- The approved Stage3 native-unwinding design and full12identity/72exception executions remain mandatory. Admission-path tests do not prove unwind semantics or full parity.
- Continue on approved current master checkouts with reviewed per-task commits; no branch, worktree, push or merge. Preserve private evidence.
- Source/test authors are FILE-READ-ONLY Explore/GPT-5.4 delegates returning exact patches; controller alone applies, tests and commits. No delegate execution or writes.
- Modify only `Qiling/qiling/os/windows/windows.py` and `Qiling/tests/test_windows_arm64ec.py`, extending existing `HybridApiTests` and its `_HybridSystemFixture` helpers.
- No fixture, DLL, hive, manifest, cache, provenance, task or profile-file changes; no acquisition, canonical rebuild or host-native guest execution.
- Preserve Cortex-A72, public300000000us/count10000000/initializer30000000us/child600s bounds and full audits/oracles. No new skips to make checks pass.
- Do not change native ARM64 or ordinary x64 policy. Normal hybrid runtime profiles stay opted out; explicit user CALL overrides retain precedence.
- Do not change function-table lookup, record stride or unwind decoding in this task. Microsoft documents x64-compatible CONTEXT and ARM64 unwind encodings for EC code, but static native lookup behavior still needs direct verification.
- Do not expose NtContinue/ZwContinue or model a throw, catch, handler or destructor here. This task admits exactly one selected native routine, not a DLL-wide bypass.

## Interface And Checks

Add `HYBRID_NATIVE_EXCEPTION_APIS = frozenset(('RtlVirtualUnwind',))` and:

```python
def is_hybrid_native_exception_target(self, api_name, address: int) -> bool: ...
```

The predicate returns false unless all these hold:

- `ql.windows_arm64ec` is true.
- `hybrid_runtime_policy.enabled` and `.cpp_exceptions` are both true.
- The API name is in the one-name whitelist above.
- The current `import_address_table['ntdll.dll']` has that export.
- `address` equals that export or its current `loader.hybrid_api_body(export)`.
- `loader.is_hybrid_selected_body_address(address, 'ntdll.dll')` confirms current
  loaded-image identity, registered code range and matching active ISA.

The last check applies to BOTH export and body. An x64 fast-forward export must
not be admitted while the EC ISA is active, nor the EC body while x64 is active.
Missing/replaced bindings or stale/foreign/native-only ranges grant nothing.

Add this predicate to the existing `hook_winapi` native-eligibility chain. Do not
change native observation or explicit override ordering. An enabled real body
dispatch should reach ENTER observation and leave PC/SP at the native entry,
not call the Python RtlVirtualUnwind hook. A CALL override instead performs its
normal modeled return. Disabled behavior stays on the existing dispatcher path.

## Task 1: Bounded Native Unwind Target

**Files:** Windows policy/dispatch owner and existing hybrid API test class.

**Consumes:** parsed `HybridRuntimePolicy.cpp_exceptions`, `hybrid_api_body`,
`is_hybrid_selected_body_address`, `_dispatch_windows_api`, `_HybridSystemFixture`,
and existing `HybridApiTests.override/run_api` conventions.

**Produces:** the exact bounded predicate and its native-eligibility wiring.

- [x] **Step 1: Add focused RED tests.** Use the fixture's actual current
  ntdll export and recorded body, with explicit assertions that both are present
  rather than adding a skip. Test valid entry/x64 and body/EC combinations;
  disabled/runtime-only policy; wrong API, address and ISA; missing/changed
  binding; and live ownership removal/mismatch. Restore every altered fixture
  property/range after each subcase. Do not mock the ownership predicate.

```python
eligible = getattr(self.ql.os, 'is_hybrid_native_exception_target', None)
self.assertTrue(callable(eligible))
self.assertTrue(eligible('RtlVirtualUnwind', entry))
```

  Run only new named methods on Release. Expected RED is the absent predicate
  or current EC Python-hook rejection, not a missing fixture/import.

- [x] **Step 2: Implement predicate and dispatcher wiring.** Use the existing
  loader ownership helper for both address forms; return false for any rejected
  condition. Immediately rerun the same focused selectors.

```python
native = native or self.is_hybrid_native_exception_target(api_name, address)
```

- [x] **Step 3: Verify dispatch and precedence.** Add direct native-entry
  dispatch observations with real calling-convention argument setup. Assert
  resolved ENTER parameters and unchanged entry PC/SP, and prove that the normal
  Python hook did not substitute the function. Separately exercise an explicit
  CALL override and its normal result/return. These are dispatch-path checks,
  not proof that the unwind body correctly consumes real pdata/xdata.

- [x] **Step 4: Cover both backends and review.** Run full `HybridApiTests`
  plus the relevant disabled-policy controls on local Release/Debug, with actual
  imports/native DLL, real exits, no new skips, and protected canonical fixture
  plus source path/hash/size/exactmtime checks. Obtain task and final bounded
  review, commit tested Qiling files and integrate this measured plan/gitlink.

```powershell
& 'C:/Projekty/Arm64Emu/.venv/Scripts/python.exe' -m unittest -v `
  test_windows_arm64ec.HybridApiTests
```

Use the existing ARM64EC task environments and private staging, restoring cwd
and environment. Continue to the CONTEXT-pointer/continuation boundary and the
isolated first native exception probe; do not stop at this admission checkpoint.