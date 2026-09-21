# Windows ARM64EC Exception Policy Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development with FILE-READ-ONLY Explore / GPT-5.4 authors and controller patch/test/commit relay.

**Goal:** Parse an explicit hybrid C++ exception opt-in and separate its cache identity without changing existing runtime-profile identity or native ARM64 policy.

**Architecture:** Extend the existing immutable `HybridRuntimePolicy` with a trailing boolean. Parse it before any hybrid resources are acquired, and include the enabled bit in the existing semantic identity only when true. This bounded policy step does not admit a Windows native exception target; those boundaries remain a separate next implementation step.

**Tech Stack:** ConfigParser, existing Qiling policy/cache semantic identity, existing hybrid profile unittest helpers.

## Status (2026-09-21)

Implemented and reviewed in Qilinga1b2803e0378c55541e3bd70afc60fbe9d2d00ef.
Seven new policy methods passed after observed RED. The full42method policy
class passed on Release13.193s and Debug13.317s, actual exits0/no skips. Legacy
disabled/runtime semantic keys remained identical, and all127 protected fixture
paths/hashes/sizes/exactmtimes plus tested source fingerprints remained unchanged.
Task and final bounded reviews found no issues. This records an explicit opt-in
only; no Windows native exception target is admitted and no exception guest has
executed. The first native slice and full72execution acceptance remain pending.

## Global Constraints

- The approved Stage 3 native-unwinding design and12identity/72exception execution matrix remain mandatory. Policy parsing is not native exception acceptance or full parity.
- Use current master checkouts with reviewed per-task commits. No branch, worktree, push or merge; preserve all private evidence.
- FILE-READ-ONLY Explore/GPT-5.4 authors may read files and return exact patches only. Controller applies and executes; no delegate commands, tests, tasks, edits or commits.
- Modify only `Qiling/qiling/os/windows/windows.py` and `Qiling/tests/test_windows_arm64ec_runtime.py`, extending `HybridRuntimePolicyTests` rather than adding another test module.
- Preserve all fixture binaries, DLLs, hives, manifests, caches and provenance. No acquisition, canonical fixture rebuild, native host guest execution or native exception policy admission.
- Preserve Cortex-A72, public timeout300000000us, count10000000, initializer30000000us, child wall600s, full CRT audits and normal-exit/initializer oracles.
- Native ARM64 `native_cpp_exceptions` remains a distinct policy and remains rejected by hybrid profiles. Ordinary x64/native ARM64 constructor behavior is unchanged.
- Do not change hybrid cache serialization/version or native `.cache2` behavior. Disabled/ordinary runtime profiles must retain their existing semantic keys exactly.

## Contract

Append `cpp_exceptions: bool = False` after the existing `schema` field in
`HybridRuntimePolicy`, retaining positional compatibility. Add the exact
`arm64ec_cpp_exceptions` key to accepted hybrid runtime profile settings.

For an explicit hybrid runtime profile, parse it with the existing
`_policy_boolean` helper and pass the result into the immutable policy.
An absent key means false; ConfigParser boolean spellings retain their existing
semantics. Invalid values fail with a setting-specific ValueError before
architecture/loader/engine acquisition. A true exception bit does not waive the
required `arm64ec_runtime=true`, allowed CRT module list, positive initializer
limit, or rejection of native ARM64 settings. Without an explicit profile the
whole policy remains disabled, including this new field.

In `semantic_key`, keep the old canonical dictionary unchanged when the bit is
false. When true, add the key `cpp_exceptions` with JSON boolean true before
the existing sorted compact JSON hashing. This separates enabled policy caches
without invalidating existing Stage 1/2 cache identities, changing the cache
format, or incorporating live process/exception state.

The parsed field must reach `ql.os.hybrid_runtime_policy` through the existing
constructor path. Keep `process_arch=QL_ARCH.X8664`, `native_cpp_exceptions=False`
and the native ARM64 CRT-module set empty for that hybrid configuration.

## Task 1: Explicit Hybrid Exception Policy

**Files:** existing Windows policy owner and existing runtime policy test class.

**Consumes:** `HybridRuntimePolicy`, `_policy_boolean`,
`parse_hybrid_runtime_profile`, and the existing `policy_for`, `construct`,
`policy_profile`, and `assert_rejected_before_acquisition` test helpers.

**Produces:** the exact trailing `cpp_exceptions` field and profile key above;
no Windows exception hook, continuation target or metadata admission.

- [x] **Step 1: Capture legacy keys and add focused RED coverage.** Before
  production edits, record semantic keys for disabled policy, existing runtime
  policy and its module-order normalization. Add focused methods proving the
  absent/false default, explicit true propagation and distinct identity,
  equivalent file/mapping identity, invalid boolean rejection before resource
  acquisition, and retained runtime/native-policy guards.

```python
policy = self.policy_for(self.policy_profile(arm64ec_cpp_exceptions='true'))
self.assertTrue(policy.cpp_exceptions)
self.assertNotEqual(policy.semantic_key(),
                    self.policy_for(self.policy_profile()).semantic_key())
```

  Observe the expected unsupported-setting/missing-field failure in the new
  selectors on Release before applying production code. Guest binaries are not
  executed by these profile-construction tests.

- [x] **Step 2: Implement the bounded parser and identity change.** Add the
  trailing field, permitted key, `_policy_boolean` call and conditional identity
  entry. No runtime target admission, API dispatch changes or broader cleanup.
  Immediately rerun the exact new test selectors.

```python
if self.cpp_exceptions:
    identity['cpp_exceptions'] = True
```

- [x] **Step 3: Verify compatibility on both backends.** Run the full existing
  `HybridRuntimePolicyTests` class with the new methods, actual local imports and
  native DLL identity, real exits and no new skips. Compare legacy disabled and
  runtime keys to their pre-edit values. Use the class's existing private staging
  and cleanup; protect canonical fixture identity during validation. No guest
  exception or full runtime matrix claim follows from this gate.

```powershell
& 'C:/Projekty/Arm64Emu/.venv/Scripts/python.exe' -m unittest -v `
  test_windows_arm64ec_runtime.HybridRuntimePolicyTests
```

  Run from Qiling/tests with local bindings and each Release/Debug DLL, restoring
  environment/cwd. Retain measured source SHA/size/exactmtime and fixture evidence.

- [x] **Step 4: Review and integrate.** Obtain task spec/quality and one final
  bounded review with measured evidence, apply scoped corrections if needed,
  commit the two tested Qiling files, then integrate this measured plan and
  gitlink. Do not remove evidence or stop at policy completion.

Next: validated hybrid Windows exception target and CONTEXT-pointer boundaries,
ISA-qualified runtime-function lookup where required by actual native ABI, and
the first isolated MD/Od/x64-exe-ec-dll native exception execution. The existing
compile-only characterization and local FH4 provenance remain authoritative inputs;
they are not execution evidence.