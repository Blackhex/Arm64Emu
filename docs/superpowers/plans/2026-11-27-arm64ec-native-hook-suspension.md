# ARM64EC Native Hook Suspension Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Remove ARM64EC's per-instruction Python code hook for eligible clean blocks by adding a native Unicorn per-hook suspend/resume API, then certify all exception and TSVC behavior before any default cutover.

**Architecture:** Unicorn owns callback suppression and handle lifetime without changing registration order. Qiling owns transactional public-hook inventory, per-engine suspension tokens, pre-entry fallback, post-entry fatality, exact checkpoint observers, and clean-only counter/flow commit. The exception matrix proves at least one real suspended block per candidate row, and the final TSVC gate decides whether the private candidate switch merits default enablement.

**Tech Stack:** C, Unicorn, Python ctypes bindings, pytest, Qiling, Capstone, PowerShell 7.

**Spec:** [ARM64EC Sparse Block Suspension Design](../specs/2026-11-27-arm64ec-sparse-block-suspension-design.md)

## Global Constraints

- Scalar ARM64EC behavior remains the semantic reference and remains the default.
- No TSVC timeout, size, golden, tolerance, coverage exclusion, CPU model, fixture, or accepted-variant change.
- No guest replay after `emu_start` has been called.
- No partial candidate prefix may publish public counters, flow, success telemetry, or a successful receipt.
- Any post-entry timeout, fault, mutation, witness mismatch, postcheck failure, or restoration failure is fatal for that process run.
- Native suspension preserves hook registration order and never deletes/re-adds the hook.
- Public Qiling hooks retain existing callback order and live-list semantics.
- The candidate matrix is exactly 12 identities × 3 cache modes × 2 backends = 72 candidate rows, paired with 72 scalar rows.
- Each candidate row must witness one clean suspended block of length `>= 8`; fallback-only equality is rejected.
- Qiling and Unicorn commits happen in their owning submodules, then parent gitlinks are updated.
- Run controller tests with `-Live -AllowUnisolated -FastWorkers logical`.

---

## File Structure

| File | Responsibility |
| --- | --- |
| `Unicorn/include/uc_priv.h` | Add per-hook suspended/in-flight state and engine lookup support |
| `Unicorn/include/unicorn/unicorn.h` | Public suspend/resume/query declarations and error semantics |
| `Unicorn/uc.c` | Handle validation, serialized suspend/resume, dispatch suppression |
| `Unicorn/tests/unit/test_ctl.c`, `Unicorn/tests/unit/test_arm64.c` | Native lifecycle, cache, timeout, and ordering coverage |
| `Unicorn/bindings/python/unicorn/unicorn_py3/unicorn.py` | `Uc.hook_suspend`, `hook_resume`, `hook_is_suspended` |
| `Unicorn/bindings/python/tests/test_hook_suspend.py` | Binding parity and typed error tests |
| `Qiling/qiling/core_hooks.py` | Committed logical/native inventory and transactional public-hook staging |
| `Qiling/qiling/os/windows/arm64ec.py` | Per-engine suspension lifecycle, candidate attempt, restoration, clean commit |
| `Qiling/qiling/os/windows/thread.py` | ARM64EC scheduler participation in private coordinator observation |
| `Qiling/tests/test_windows_arm64ec.py` | Inventory, mutation, observer, suspension, failure, and no-replay tests |
| `Qiling/tests/support/windows_arm64ec_exceptions.py` | Exact checkpoint observer and passive candidate witness plumbing |
| `Qiling/tests/test_windows_arm64ec_exception_matrix.py` | Scalar/candidate pair binding, witness, and 144-row certification |
| `Qiling/tests/tools/profile_tsvc.py`, `Qiling/tests/test_windows_tsvc.py` | Paired TSVC throughput controls and cutover gate |
| `docs/superpowers/evidence/arm64ec-native-suspension-summary.json` | Compact committed evidence; no binary `.prof` files |

---

### Task 1: Native Unicorn per-hook suspension

**Files:**
- Modify: `Unicorn/include/uc_priv.h`
- Modify: `Unicorn/include/unicorn/unicorn.h`
- Modify: `Unicorn/uc.c`
- Test: `Unicorn/tests/unit/test_ctl.c`
- Test: `Unicorn/tests/unit/test_arm64.c`

**Interfaces:**
- Consumes a `uc_hook` handle returned by `uc_hook_add`.
- Produces:
  - `uc_err uc_hook_suspend(uc_engine *uc, uc_hook hook)`
  - `uc_err uc_hook_resume(uc_engine *uc, uc_hook hook)`
  - `uc_err uc_hook_is_suspended(uc_engine *uc, uc_hook hook, bool *suspended)`
- A suspended hook remains in the same native hook list and position. No
  callback is dispatched for it.

- [x] **Step 1: Write native lifecycle tests**

In `Unicorn/tests/unit/test_ctl.c`, add:

```c
static void test_uc_hook_suspend_lifecycle(void);
static void test_uc_hook_suspend_preserves_order(void);
static void test_uc_hook_suspend_invalid_handle(void);
```

Assertions:

- suspend/resume are idempotent for one valid `UC_HOOK_CODE` handle;
- suspended callback count stays zero while a neighbor callback continues;
- deleting a suspended hook and resuming/querying it returns `UC_ERR_HOOK`;
- foreign/zero/closed handles return `UC_ERR_HOOK`.

In `Unicorn/tests/unit/test_arm64.c`, add one translation-block test:

```c
static void test_arm64_suspended_code_hook_across_tb(void);
```

It executes more than one translation block, observes no suspended callback,
resumes the handle, and observes callbacks without cache flush or re-register.

- [x] **Step 2: Run the two focused C tests to verify red**

Run:

```powershell
ctest --test-dir build -R "test_(ctl|arm64)" --output-on-failure
```

Expected: compile failure because the three APIs are undeclared.

- [x] **Step 3: Add hook state and lookup**

Add `bool suspended` and an in-flight claim count to `struct hook`. Add an
engine-local lock or existing engine synchronization guard covering:

- handle lookup;
- dispatch claim;
- suspend waiting;
- resume;
- delete;
- close.

`uc_hook_suspend` validates the handle without dereferencing foreign pointers,
rejects self-suspension from the callback claim with `UC_ERR_RESOURCE`, waits
for external claimed callbacks, sets `suspended`, and returns only at a
quiescent point. `uc_hook_resume` clears it in place. Query reads exact native
state.

- [x] **Step 4: Skip suspended hooks in dispatch**

In `helper_uc_tracecode` and the TCG-memory/block dispatch sites that consume
`struct hook`, check `hook->suspended` before bound checks and callback
invocation. Do not remove list entries, alter `refs`, alter `to_delete`, or
flush translated blocks.

- [x] **Step 5: Run the focused native tests**

Run the same CTest selector. Expected: all lifecycle, invalid-handle, ordering,
and no-flush translation-block tests pass.

- [x] **Step 6: Run the existing Unicorn unit suite**

Run:

```powershell
ctest --test-dir build -C Release --output-on-failure
ctest --test-dir build -C Debug --output-on-failure
```

Expected: existing tests remain green.

- [x] **Step 7: Commit in Unicorn**

```powershell
git -C Unicorn add include/uc_priv.h include/unicorn/unicorn.h uc.c tests/unit/test_ctl.c tests/unit/test_arm64.c
git -C Unicorn commit -m "feat: add Unicorn hook suspension"
```

Include the required Copilot co-author trailer.

---

### Task 2: Python suspension binding

**Files:**
- Modify: `Unicorn/bindings/python/unicorn/unicorn_py3/unicorn.py`
- Modify: `Unicorn/bindings/python/unicorn/unicorn_py3/unicorn.py` exports if needed
- Create: `Unicorn/bindings/python/tests/test_hook_suspend.py`

**Interfaces:**
- Consumes the Task 1 C ABI.
- Produces:
  - `Uc.hook_suspend(handle: int) -> None`
  - `Uc.hook_resume(handle: int) -> None`
  - `Uc.hook_is_suspended(handle: int) -> bool`

- [x] **Step 1: Write binding tests**

```python
def test_hook_suspend_resume_matches_native_callback_state():
    ...

def test_hook_suspend_maps_invalid_and_foreign_handles():
    ...

def test_hook_suspend_survives_multiple_emu_start_calls():
    ...
```

Use an ARM64 NOP shellcode and two code hooks so the test proves callback
suppression without relying on Qiling.

- [x] **Step 2: Run binding tests to verify red**

Run:

```powershell
python -m pytest -q Unicorn/bindings/python/tests/test_hook_suspend.py
```

Expected: `AttributeError` for the missing methods.

- [x] **Step 3: Bind the ABI**

Add ctypes prototypes for the three APIs. Convert non-OK status to `UcError`.
Validate the query output as exact C `bool`. Retain callback handles in
`_callbacks` while suspended.

- [x] **Step 4: Run binding and existing Unicorn Python tests**

Run the new file plus the existing Python tests. Expected: all pass on both
Release and Debug libraries.

- [x] **Step 5: Commit in Unicorn**

Commit the binding files and tests in Unicorn. Update the parent Unicorn
gitlink in a separate commit.

---

### Task 3: Transactional Qiling hook inventory

**Files:**
- Modify: `Qiling/qiling/core_hooks.py`
- Modify: `Qiling/qiling/core_hooks_types.py`
- Modify: `Qiling/tests/test_windows_arm64ec.py`
- Test: `Qiling/tests/test_core_hooks.py` if that file exists; otherwise the
  nearest existing core-hook test file selected by discovery.

**Interfaces:**
- `HookInventorySnapshot` includes logical records, native records, exact
  address sets, native registration order, and committed generation.
- `QlCoreHooks.hook_inventory() -> HookInventorySnapshot`.
- `QlCoreHooks.prepare_hook_transaction(change)`, `commit_hook_transaction()`,
  and `rollback_hook_transaction()` are internal.
- `QlCoreHooks.public_hook_generation` increments once only after commit.
- Transaction errors never expose a staged handle to dispatch.

- [x] **Step 1: Add failing transaction tests**

Cover:

- exact-address add/delete;
- generic code add/delete;
- block and memory add/delete;
- failed native add/cleanup;
- callback-thread deferred activation;
- external-thread quiescent swap;
- same-address logical hooks sharing one 64 KiB native dispatcher;
- address-before-generic native order;
- clear and idempotent second deletion.

- [x] **Step 2: Run focused tests to verify red**

Run the selected Qiling core-hook and ARM64EC hook classes on Release and
Debug. Expected: missing inventory/transaction interfaces.

- [x] **Step 3: Implement committed inventory**

Build canonical desired native sequences for both hybrid engines. Stage every
new native dispatcher as non-claimable. Never publish a staging record to the
logical inventory. On success, activate staged records at one gate, retire old
records, verify deletion, then publish and increment once. On failure, retire
staged records and preserve the committed inventory/generation.

- [x] **Step 4: Implement callback-thread overlay**

If a callback requests a public mutation, retain the old sequence for the rest
of the current boundary. In the boundary epilogue, atomically activate staged
records, retire old records, publish the desired inventory, and release the
gate. No next boundary is admitted between old retire and staged activation.

- [x] **Step 5: Add inventory consumers**

Expose a read-only snapshot and a per-engine private hook record lookup. Keep
existing `hook_add`, `hook_del`, `clear_hooks`, and `HookRet` behavior
unchanged to callers.

- [x] **Step 6: Run focused and existing hook suites**

Run ARM64EC hook tests and the full existing Qiling hook unit selection on both
backends. Expected: callback order and live-list behavior remain unchanged.

- [x] **Step 7: Commit in Qiling**

Commit Qiling changes, then update the parent Qiling gitlink.

---

### Task 4: ARM64EC suspension lifecycle and clean commit

**Files:**
- Modify: `Qiling/qiling/os/windows/arm64ec.py`
- Modify: `Qiling/qiling/os/windows/thread.py`
- Modify: `Qiling/tests/test_windows_arm64ec.py`
- Modify: `Qiling/tests/test_windows_arm64ec_exceptions.py`

**Interfaces:**
- `BlockSuspensionToken` binds one engine/ISA/private-code-handle/suspension
  epoch and is consumed once.
- `CandidateAttempt` separately tracks hook lifecycle and run outcome.
- `HybridCoordinator._run_block` suspends the active private code hook,
  executes one plan, snapshots PC/timeout/generations, restores, and commits
  only after a clean result and verified restoration.
- The existing planner is reused; pre-entry mismatch returns scalar fallback.

- [x] **Step 1: Write lifecycle state tests**

Add exact transition tests for:

- `ACTIVE -> SUSPEND_REQUESTED -> SUSPENDED -> RESTORE_REQUESTED -> ACTIVE`;
- suspend/query failure before entry;
- pre-entry plan mismatch after acknowledged suspension;
- restore success after engine return, timeout, postcheck timeout, fault,
  mutation, and close;
- resume/query failure preventing commit;
- invalid token, reused token, wrong engine/ISA, and close during suspension.

- [x] **Step 2: Write clean/failed candidate tests**

Prove:

- clean `A[n]` increments `instructions` by `n` once;
- PC, `_flow`, and `last_flow` commit after restoration;
- native/postcheck timeout and engine fault leave saved counters/flow;
- post-entry mutation is fatal and never replayed;
- original execution error remains primary if restoration also fails;
- exactly-once finalization records every error slot.

- [x] **Step 3: Run focused tests to verify red**

Run focused ARM64EC coordinator and exception-context nodes on Release and
Debug. Expected: missing lifecycle/token interfaces and no native suspension.

- [x] **Step 4: Implement private hook suspension**

Obtain the active engine's private code-hook handle from the Qiling inventory,
call Python `hook_suspend`, verify native suspended state, and arm a witness
token. Do not delete or register public/private hooks through this path.

- [x] **Step 5: Implement one clean candidate engine entry**

Call `emu_start(A[0], A[n], timeout, count=n)`. Query timeout and PC, snapshot
generations and witness, then enter `RESTORE_REQUESTED`. Restore and verify the
private hook before any scalar callback, helper, continuation, counter/flow
commit, or `RunResult`.

- [x] **Step 6: Implement fatal post-entry handling**

All post-entry timeout, fault, mutation, unexpected PC, witness mismatch,
generation mismatch, or restoration error preserves counters/flow and poisons
the coordinator through existing cleanup policy. No retry occurs.

- [x] **Step 7: Run focused scalar/candidate suites**

Run all Task 4 coordinator, hook, timeout, continuation, memory, and exception
context nodes in scalar and explicit candidate modes on Release and Debug.
Expected: scalar remains unchanged; candidate passes only the new valid cases.

- [x] **Step 8: Commit in Qiling**

Commit Qiling changes, update the parent gitlink, and retain the candidate
switch off by default.

---

### Task 4R: Cleanup failure precedence and resource teardown

**Files:**
- Modify: `Qiling/tests/support/windows_arm64ec.py`
- Modify: `Qiling/qiling/core.py`
- Modify: `Qiling/tests/test_windows_arm64ec_integration.py`
- Modify: `Qiling/tests/test_windows_arm64ec.py`

**Interfaces:**
- Consumes the Task 4 coordinator close contract: close may retain and raise
  a restoration failure, and `_close_complete` remains false on failed
  restoration.
- Produces error-preserving audit cleanup: an active body/execution exception
  remains primary while a close exception is retained as a secondary failure.
- Produces complete process cleanup: selected-view, coordinator, and shared
  resources each receive one cleanup attempt; the first cleanup error remains
  primary and later cleanup errors are attached as secondary failures.

- [x] **Step 1: Write audit cleanup regressions**

Add a fast test beside the existing hybrid-audit cleanup tests which makes the
body raise `RuntimeError('guest boom')`, makes the registered hybrid close raise
`RuntimeError('restore boom')`, and proves:

- `_run_with_hybrid_audit` raises the exact `guest boom` object;
- the exact `restore boom` object is retained on that primary error;
- the profiler is restored.

Also retain the existing case where close is the only failure and must be the
primary raised error.

- [x] **Step 2: Write complete process-cleanup regressions**

Add construction-cleanup tests which inject coordinator close failure and
prove that:

- `SharedMemory.close` is still called once;
- every selected view and shared resource receives its cleanup attempt;
- the coordinator close error remains primary when shared close also fails;
- the shared close error is retained as a secondary failure;
- repeated cleanup does not omit shared teardown because coordinator close
  retained the same error.

- [x] **Step 3: Run focused cleanup tests to verify red**

Run the new audit and construction-cleanup nodes on Release and Debug:

```powershell
pwsh -NoProfile -File .\.vscode\run-qiling-tests.ps1 `
  -Backend Release -Tier deep -Live -AllowUnisolated -FastWorkers logical `
  -Node @(
    'tests/test_windows_arm64ec_integration.py::TestHybridAcceptance::test_hybrid_audit_preserves_guest_failure_when_close_also_fails',
    'tests/test_windows_arm64ec.py::TestHybridConstructionCleanup::test_cleanup_attempts_shared_after_coordinator_failure',
    'tests/test_windows_arm64ec.py::TestHybridConstructionCleanup::test_cleanup_preserves_coordinator_failure_when_shared_also_fails'
  )
```

Repeat with `-Backend Debug`. Expected: the audit helper raises the close
error instead of the active body error, and `SharedMemory.close` is not called
after coordinator close failure.

- [x] **Step 4: Preserve audit error precedence**

Change `_run_with_hybrid_audit` so an active body/constructor exception is
captured before cleanup. If hybrid close also fails, retain that close error
as a secondary failure on the active exception and raise the active exception.
If there is no active exception, raise the close error normally. Restore the
previous profiler in all cases.

- [x] **Step 5: Make process cleanup exhaustive**

Change `Qiling._close_hybrid_process` to attempt selected-view cleanup,
coordinator cleanup, and shared-memory cleanup independently. Each phase runs
even after an earlier phase raises. Raise the first cleanup error after all
phases have run, retaining later errors as secondary failures.

- [x] **Step 6: Run focused Task 4 and Task 4R suites**

Run the exact Task 4R nodes, then the complete 95-node Task 4 selection, on
Release and Debug. Expected:

- active execution/construction errors remain primary;
- cleanup errors are retained as secondary failures;
- shared close is attempted despite coordinator close failure;
- all Task 4 scalar and candidate nodes remain green;
- no focused test is skipped.

- [x] **Step 7: Commit the breaker-extension repair**

Commit Qiling changes with the required Copilot co-author trailer, update the
parent Qiling gitlink, append a `Task 4R` report to the active SDD ledger, and
request a fresh scoped review. Mark Task 4 complete only after that review is
clean. Do not start Task 5 from an open Task 4R review.

---

### Task 5: Exact observer migration and one-identity witness

**Files:**
- Modify: `Qiling/tests/support/windows_arm64ec_exceptions.py`
- Modify: `Qiling/tests/test_windows_arm64ec_exception_matrix.py`
- Modify: `Qiling/qiling/os/windows/arm64ec.py`
- Test: `Qiling/tests/test_windows_arm64ec_exceptions.py`

**Interfaces:**
- `add_certification_checkpoint(address, callback) -> checkpoint_id`.
- `remove_certification_checkpoint(checkpoint_id)`.
- `HybridBlockWitnessSnapshot` contains attempt id, plan id, engine identity,
  suspension epoch, suspension-active callback count, block count, first/last
  native block event, clean-entry proof, overflow, and restoration proof.
- Every exact checkpoint is a scalar boundary.

- [x] **Step 1: Split current matrix observers**

Identify all stateful operations in the existing global code/memory observer.
Register code checkpoint callbacks only at the exact driver/handler/runtime
addresses used by the matrix. Register log-memory observations at exact
declared write ranges through the coordinator checkpoint API. Remove the
process-wide generic public hooks from candidate setup.

- [x] **Step 2: Add passive block witness**

The existing private `UC_HOOK_BLOCK` callback records only native block
address/size and the exact suspension token. It never calls Python application
policy, writes guest state, or changes coordinator control.

- [x] **Step 3: Add candidate evidence requirements**

The row fails if:

- suspension token was not armed;
- no block with length `>= 8` ran;
- any private Python code callback happened while suspended;
- hook restoration was not proved before the next scalar checkpoint;
- witness overflow, mismatched engine/epoch, or out-of-plan block occurs.

- [x] **Step 4: Add one-identity certification test**

Use `MT/Od/mixed-image-uncached` in both Release and Debug:

- scalar run produces the existing 184-event record;
- candidate run produces the same record;
- candidate block witness proves one clean block;
- exact source/build/runtime/fixture/hash/exit predicates remain green.

- [x] **Step 5: Run the one-identity test to verify red then green**

Expected RED before observer migration or witness: candidate either scalar-only
or rejected. Expected GREEN: one candidate identity passes and proves actual
sparse suspension.

- [x] **Step 6: Commit in Qiling**

Commit observer and witness changes, then update the parent gitlink.

---

### Task 5S: Startup-scale hook publication

**Files:**
- Modify: `Qiling/qiling/core_hooks.py`
- Modify: `Qiling/qiling/loader/pe.py`
- Modify: `Qiling/tests/test_windows_arm64ec.py`
- Modify: `Qiling/tests/test_windows_arm64.py`

**Interfaces:**
- `QlCoreHooks.hook_addresses(callback, addresses) -> Mapping[int, HookRet]`
  registers all absent exact-address dispatchers in one public hook transaction.
- `QlLoaderPE.publish_winapi_dispatches(entries)` publishes one mapping of
  current loader bindings, retaining `publish_winapi_dispatch` for single
  callers.
- Loader import publication and hybrid alias publication each compose their
  exact-address additions before committing native inventory.

**Root-cause contract:**

- Adding `n` unique page-distinct addresses must call `_stage_native` once,
  rebuild each engine's native inventory once, and increment the public hook
  generation once.
- Bulk failure must restore every logical hook registration, exact-address
  entry, region entry, and HookRet ownership state; committed inventory and
  generation remain byte-for-byte unchanged.
- Coalesced 64 KiB dispatchers, address-before-code order, HookRet removal,
  existing alias rollback, and candidate-disabled/scalar behavior are
  unchanged.

- [x] **Step 1: Add failing bulk publication tests**

Add focused tests proving 128 page-distinct additions stage exactly once and
publish exactly one generation; same-page additions still share one native
dispatcher; bulk native failure restores the exact committed inventory; loader
bulk publication preserves each address entry and supports later single remove.

- [x] **Step 2: Verify RED**

Run the new tests on Release and Debug. Expected: missing
`hook_addresses`/`publish_winapi_dispatches`, while existing single publication
controls remain green.

- [x] **Step 3: Implement atomic bulk exact hooks**

Register all HookAddr logical records, mutate a copied logical state once, run
one transaction, and return exact address -> HookRet mappings. On any failure,
forget all new logical records and leave the committed snapshot unchanged.

- [x] **Step 4: Batch loader publication**

Publish all `import_symbols` addresses and all hybrid alias bodies per DLL in
one bulk call. Preserve rollback when alias metadata or native publication
fails. Keep `publish_winapi_dispatch` as the single-address compatibility
surface.

- [x] **Step 5: Verify focused throughput contract**

Run the bulk/inventory/loader regressions on Release and Debug, plus the
existing hook and WinAPI publication lifecycle selections. Expected: exact
operation counts pass, no semantic/lifecycle regression, no skip.

- [x] **Step 6: Retry the unchanged one-identity gate**

Rerun the Task 5 `MT/Od/mixed-image-uncached` Release and Debug one-identity
pair under the unchanged 600-second limit. The scalar row must produce the
historical 184-event record; the candidate row must equal it and include one
qualified suspension witness with a block length of at least 8 and zero
private code callbacks while suspended.

- [x] **Step 7: Commit and report**

Commit in Qiling, update the parent gitlink, and append a Task 5S report.
If the unchanged gate still times out or produces no witness, document the
new root-cause evidence and keep Task 5 blocked; do not start Task 6.

---

### Task 5U: Count-bounded nested translation blocks

**Files:**
- Modify: `Unicorn/uc.c`
- Create: `Unicorn/qemu/include/exec/tb-cflags.h`
- Modify: `Unicorn/qemu/include/exec/exec-all.h`
- Modify: `Unicorn/tests/unit/test_arm64.c`

**Interfaces:**
- A finite `uc_emu_start(..., count=n)` may not reuse a translated block whose
  compile-flags count bound differs from `n`.
- Nested count-bounded starts retain their own exact `until` and instruction
  limit when called from an active outer translation.

**Root cause:**

The live ARM64EC candidate begins a nested two-instruction engine entry while
an outer block is translated for a longer run. `uc->emu_count` is used by the
native count hook but is absent from `CF_COUNT_MASK`, so TB lookup reuses the
outer block. Its block callback reports 32 bytes for an 8-byte plan even though
engine, ISA, token and hook identity all match.

- [x] **Step 1: Add nested ARM64 regression**

Register an ARM64 A72 `UC_HOOK_BLOCK` callback around sixteen NOPs. In the
first outer block callback, suspend a separate code hook, call nested
`uc_emu_start(code_start, code_start + 8, 0, 2)`, and retain the inner block
callback's start/size. Stop the outer run after the nested return.

Assert:

- the inner block starts at `code_start`;
- its size is exactly 8 bytes;
- nested PC is `code_start + 8`;
- outer and inner invocations are distinguished and bounded;
- hook suspension/restoration remains observable.

- [x] **Step 2: Verify RED on Release and Debug**

Rebuild `test_arm64.exe`, select the registered test, and run it on both
backends. Expected before implementation: the inner block reports the
outer 64-byte extent, so the 8-byte assertion fails.

- [x] **Step 3: Key bounded TB translation by finite count**

Before nested or ordinary finite-count execution, set the requested
`count` in `cflags_next_tb` (bounded by `CF_COUNT_MASK`) while preserving the
existing CPU/cflags flags. The next lookup must not reuse a TB compiled with a
different finite bound. No hook deletion, TB flush, count-hook order change, or
Qiling witness relaxation is allowed.

- [x] **Step 4: Verify native suites**

Run the focused ARM64 case and full `test_arm64.exe` on Release and Debug, then
the existing Unicorn focused Python hook selection. Retry the Qiling one-
identity Release pair and then Debug pair under the unchanged 600-second bound.

- [x] **Step 5: Commit and hand off**

Commit in Unicorn, update the parent Unicorn gitlink, append a Task 5U report,
and request review. Only a fresh exact 184-event match plus qualified candidate
witness on both backends can complete Task 5; do not start Task 6 from a
native-only pass.

---

### Task 5V: General nested and bounded Unicorn execution correctness

User decision: generalize Unicorn rather than scope its contract to Qiling's
sequential usage. Task 5U commits `d25020b5`, `b1e7c9be` and `5059445c` are the
base. This task closes every remaining finding from the Task 5U reviews.

**Files:**
- Modify: `Unicorn/uc.c`
- Modify: `Unicorn/include/uc_priv.h`
- Modify: `Unicorn/qemu/accel/tcg/cpu-exec.c`
- Modify: `Unicorn/qemu/accel/tcg/tcg-runtime.c`
- Modify: `Unicorn/qemu/accel/tcg/translate-all.c`
- Modify: `Unicorn/qemu/include/tcg/tcg-op.h`
- Modify: `Unicorn/tests/unit/test_arm64.c`
- Modify: `Unicorn/tests/unit/test_x86.c` (exact one-instruction retry only)

**Contract:**

1. While a finite count is active, every guest instruction is entered only
   through a TB looked up with the active invocation's remaining-count bound.
   This covers dispatcher lookups, patched direct jumps and indirect
   `lookup_tb_ptr` jumps, including at exhaustion.
2. An explicit exact `cflags_next_tb` request (for example x86 precise SMC)
   is never widened, in the dispatcher or in `uc_gen_tb`.
3. Count exhaustion stops before any further block callback, through generic
   and inline dispatch, including combined `UC_HOOK_BLOCK | UC_HOOK_CODE`
   registrations.
4. Timeouts belong to the invocation that armed them. A child timeout ends
   only the child; an ancestor timeout that fires during a child also stops
   the ancestor after the child returns. Each invocation's timer is joined
   promptly when it completes. Parent stop, CPU exit and decrementer state are
   restored exactly after a normal child return.
5. Changing exits during emulation retranslates the active TB without
   charging a count for an instruction that is restarted, and invalidation
   never leaks a fault, error or stop into the run.
6. Exits remain part of TB identity; jump-buffer depth stays bounded.

- [x] **Step 1: Add one failing native regression per contract item**

Required cases (ARM64 A72 unless noted):

- child count < until and child until < count, each asserting exact PC,
  inner block extent and post-restoration parent callback;
- a linked two-instruction loop and an indirect `br` loop with a finite count,
  asserting exact retired instructions via a register side effect;
- exhaustion with two block hooks (generic path) and with one combined
  `UC_HOOK_BLOCK | UC_HOOK_CODE` hook;
- a timed child that times out inside an untimed parent, which then completes
  its own bounded run; the existing outer-timeout case stays green;
- a `count=1` run whose code hook changes the exit list, asserting the first
  instruction still executes;
- installing an exit at an unmapped address from a hook leaves the run
  successful;
- x86 self-modifying code inside one TB under a finite count, asserting exact
  retirement and final state.

- [x] **Step 2: Verify RED on Release and Debug**
- [x] **Step 3: Implement the contract with no full TB flush**
- [x] **Step 4: Run all native Unicorn suites (CTest) on Release and Debug,
  plus the Python hook-suspension selection**
- [x] **Step 5: Rerun the Task 5 one-identity pair on Release and Debug under
  the unchanged 600-second limit**
- [x] **Step 6: Commit in Unicorn, update the parent gitlink, report, review**

---

### Task 6A: Windows section protections and VirtualProtect

The first Task 6 run (Qiling `4d8de410`, parent `08e1289`) certified all
144 rows but failed the TSVC gate. Every TSVC candidate plan fell back with
`writable-exec`, because the PE loader maps images with default (RWX)
permissions. The user chose to make the loader match Windows rather than
relax admission.

**Files:**
- Modify: `Qiling/qiling/loader/pe.py` (image and DLL mapping, after
  relocation/import/ARM64EC fixups)
- Modify: `Qiling/qiling/os/windows/dlls/kernel32/memoryapi.py`
  (`VirtualProtect`, `VirtualQuery`), and the ntdll protect API if present
- Test: the nearest existing Qiling Windows loader/memory unittest modules

**Contract:**
- After loading completes, each mapped PE image (main and DLLs) has
  page protections derived from its section characteristics:
  - `IMAGE_SCN_MEM_EXECUTE`, `_READ` and `_WRITE` map to Unicorn
    execute, read and write permissions.
  - Headers are read-only.
  - A page shared by several sections gets the union of their permissions.
  - Gaps get no access, or read-only if Windows maps them that way.
- Host-side Qiling writes (`ql.mem.write`, hooks, patching) keep working on
  protected pages.
- `VirtualProtect` changes the page permissions, writes the previous
  `PAGE_*` value to `lpflOldProtect`, and fails with the Windows error for
  unmapped or invalid ranges. `VirtualQuery` reports the real protection.
- Guest writes to non-writable pages stop emulation with
  `UC_ERR_WRITE_PROT`, consistent with Qiling's existing unmapped-access
  handling. Delivering them as `STATUS_ACCESS_VIOLATION` through SEH is out
  of scope (Qiling has no memory-fault-to-SEH path; the exception matrix uses
  only C++ throw/catch).
- `VirtualAlloc` returns page-granular regions, so `VirtualProtect` and
  `VirtualFree` never affect unrelated allocations. `PAGE_EXECUTE` and
  execute-only sections stay readable, as on Windows.
- No TSVC, fixture, golden, timeout or CPU-model change.
- Existing Windows suites stay green on Release and Debug.

- [x] **Step 1: Write failing tests**
  - section protections for an ARM64 and an ARM64EC image and one DLL;
  - `VirtualProtect` round trip and `lpflOldProtect`;
  - a guest write to `.text` faulting, then succeeding after `VirtualProtect`.
- [x] **Step 2: Verify RED on Release and Debug**
- [x] **Step 3: Implement**
- [x] **Step 4: Run focused tests, then the repository Windows selections on
  Release and Debug; triage every new failure to root cause**
- [x] **Step 5: Commit in Qiling, update the parent gitlink, report, review**

### Task 6B: Cached ARM64EC fallback decisions

The candidate planner rebuilds an uncached plan at every instruction it
cannot suspend. This costs about 30% against scalar.

**Contract:**
- Fallback decisions are cached under the same invalidation identity as
  admitted plans: page permissions, code generation, and hook inventory.
- Any change to that identity re-evaluates admission. For example, a
  `VirtualProtect` from RWX to RX makes the address admissible.
- Witness, restoration and fatality semantics are unchanged; scalar stays
  the default.

- [x] **Step 1: Write failing tests**
  - a repeated fallback is computed once;
  - each invalidation source causes re-evaluation.
- [x] **Step 2: Verify RED, then implement**
- [x] **Step 3: Run focused tests and the Task 5 one-identity pair on Release
  and Debug**
- [x] **Step 4: Commit, report, review**

After Tasks 6A and 6B are review-clean, rerun Task 6 from Step 2. All 144
rows and the TSVC controls from the first run are stale.

### Task 6C: Prompt Unicorn timeout wake-up

With 6A in place, candidate blocks are admitted, but each bounded entry
costs about one Windows timer tick (~12–15 ms).
- `_timeout_fn` (`Unicorn/uc.c`) polls `level_done[level]` with
  `usleep(TIMEOUT_STEP)`, and Windows rounds that up to a scheduler tick.
- `uc_emu_start` then joins the thread, so it waits that long.
- The Task 5 one-identity candidate row now hits its 300 s guest timeout.

**Contract:**
- Each level's timer waits on a per-level wake primitive, using a timed wait
  that ends at the deadline. The invocation signals that primitive when it
  finishes, so the join returns promptly.
- Timeout semantics are unchanged: per-level ownership, ancestor
  propagation, `UC_QUERY_TIMEOUT`, and the Task 5V tests.
- No change to Qiling's watchdog contract.

- [x] **Step 1: Write the failing native test.** Run 200 bounded
  `uc_emu_start` calls, each with a 1-second timeout and a few
  instructions. Assert the total wall time is below a bound that fails with
  tick-rounded polling (for example under 1 s, versus ~3 s on Windows).
- [x] **Step 2: Verify RED on Release and Debug, implement, then run all
  native suites, CTest and the Python tests**
- [x] **Step 3: Commit in Unicorn, update the parent gitlink, report, and
  review**

All of 6A, 6B and 6C must be review-clean before the Task 5 one-identity
pair and the Task 6 rerun.

### Task 6D: Remove per-entry candidate overhead

Profiling (`.superpowers/sdd/2026-11-27-arm64ec-native-hook-suspension/candidate-entry-profile.md`)
shows that a suspended entry costs about 378 µs unprofiled, against
28.5 µs per scalar instruction:

| Cost | Per entry |
| --- | --- |
| Timer thread create and join | ~106 µs, plus ~105 µs of side effects |
| Post-checks, run 4 times | 110 µs |
| Admission re-validation, run twice | 68 µs |

Prototyping "no timer + validate once" gave 1.19× (Release) and 1.31×
(Debug) scalar under the profiled gate. The user chose this option
(no contract change) over branch-inclusive plans and loop batching.

#### 6D-U: Persistent Unicorn timer

**Contract:**
- Each nesting level keeps a persistent timer thread. It is created lazily on
  the first timed `uc_emu_start` at that level and stopped and joined in
  `uc_close`.
- `uc_emu_start` arms the thread with a deadline. When the invocation
  finishes, it disarms the thread and waits for an acknowledgement, so the
  timer can never fire for an invocation that has already returned or for a
  later one.
- Timeout semantics are unchanged: per-level ownership, `timed_out_level`,
  ancestor propagation, stop reassertion, `UC_QUERY_TIMEOUT`, all Task 5V and
  6C tests, and the Win32 per-thread exit fix.
- Repeated `uc_open`/`uc_close` neither leaks threads nor handles.

- [x] Step 1: Write a failing native test. Time 2,000 sequential timed
  `uc_emu_start` calls of a few instructions each. The bound must fail with
  per-call thread creation; record the measured baseline. Also add tests that
  a disarmed timer never fires late, and that 100 open/close cycles stay
  bounded in thread and handle counts.
- [x] Step 2: Verify RED on Release and Debug, then implement
- [x] Step 3: Run all native suites, CTest and the Python tests on both
  backends
- [x] Step 4: Commit in Unicorn, update the parent gitlink, write the report,
  get a review

#### 6D-Q: Validate once per candidate entry

**Contract:**
- Every admission and post-check that runs today still runs, once per entry,
  at the point where its result is required. Checks covering the same state
  are not repeated unless that state could have changed in between.
- Witness, restoration, fatality, error precedence and telemetry semantics
  are unchanged. Every existing ARM64EC test stays green without assertion
  changes, except call-count assertions that pin the duplication itself.
  Justify each such change in the report.
- Scalar mode is untouched; candidate mode stays off by default.

- [x] Step 1: Write failing tests that count each check's invocations per
  entry and assert exactly one
- [x] Step 2: Verify RED, then implement
- [x] Step 3: Run the focused ARM64EC tests, the Windows selections and the
  Task 5 one-identity pair on Release and Debug
- [x] Step 4: Add `profile_tsvc.py --no-profile`, test-first. It runs the
  same runner and receipt without enabling cProfile and records
  `profiled: false` in the receipt. Then run a TSVC smoke comparison (30 s,
  mt-precise minimal, candidate vs scalar, both backends, profiled and
  unprofiled), for diagnostics only.
- [x] Step 5: Commit, write the report, get a review

After 6D is review-clean, rerun Task 6 from Step 2.

### Task 6E: Whole-branch review fixes

The final whole-branch review of parent `9ad16aa` (Unicorn `92639223`,
Qiling `6b8fbd6a`) found the following. The user chose to fix all of them
and rerun Task 6 once.

#### 6E-U: Unicorn hook retirement and dead code

**Contract:**
- Deleted hooks are freed once nothing can reference them. That is at
  the latest at the end of the outermost `uc_emu_start`, after inline
  TBs that point at them are invalidated, or immediately when no
  emulation is active.
- Any handle-lifetime guarantee the Task 1–2 suspend, resume or query API
  needs for deleted handles is preserved explicitly and tested, not by
  keeping every hook until `uc_close`.
- Hook deletion lookup is not linear in the number of historical deletes.
- Memory and per-delete cost stay bounded when hooks are added and
  deleted in a loop.
- The unused 6C `QemuEvent` API is removed.

Steps:
- [x] Step 1: Write a failing native test: N rounds of add, delete and
  `emu_start` stay within a bound on retained hooks, memory or time per
  round. Also test the deleted-handle query and resume semantics.
- [x] Step 2: Verify RED on Release and Debug, implement, then run all
  native suites, CTest and the Python tests.
- [x] Step 3: Commit, update the gitlink, write the report and review.

#### 6E-Q: Hooked-workload fast path and outcome accounting

**Contract:**
- When the committed public hook inventory contains a generic code,
  block or memory hook that forces candidate fallback, candidate mode
  skips block planning and admission entirely. It then costs the same as
  scalar, while the fallback telemetry still records the reason without
  per-instruction planning.
- Every candidate terminal attempt outcome is counted in `stop_*`: clean,
  count, postcheck timeout, native timeout, fault, mutation, postcheck
  failure and restoration failure. The TSVC gate accepts only clean and
  count outcomes, plus the planned end of the time window.
  - A suspended block is count-bounded and runs no callbacks, so a
    deadline-caused stop (postcheck timeout, or a native timeout whose
    Unicorn timer was armed from the run deadline) can only be the run's
    configured time limit expiring.
  - The gate accepts exactly one such terminal stop per receipt, wherever it
    lands: 0 reconciliation failures, 0 partial blocks, and the configured
    deadline as the stop reason.
  - Every other timeout, fault, mutation or failure is rejected (user ruling:
    the planned end of a time-boxed run must never fail the gate).
- The stale RWX comment in the matrix sealing helper is corrected.
- Scalar mode is unchanged; candidate mode stays off by default.

Steps:
- [x] Step 1: Write failing tests: — amended: a deadline-derived native timeout is the one accepted terminal deadline stop; other native timeouts are rejected (f5c26c4)
  - planning is not invoked under a generic public code hook;
  - each terminal outcome is counted;
  - the gate rejects a native-timeout receipt.
- [x] Step 2: Verify RED, implement, then run the focused tests, the Windows
  selections and the one-identity pair.
- [x] Step 3: Commit, update the gitlink, write the report and review.

#### Gate amendment (Task 6 Step 5)

For the full-instrumentation controls, nothing can be suspended while a
public code hook is active, so a strict throughput gain is impossible by
design. Their gate is "no median regression":
- candidate median entered instructions per guest second ≥ 0.97 × scalar
  median;
- Unicorn `emu_start` entries per instruction no higher than scalar, after
  discounting at most one terminal entry per receipt that retired zero
  instructions because the time window ended.

The minimal controls keep the strict gain and structural-reduction gates,
with the same single terminal-entry discount. The evaluator enforces both, on
both backends.

After 6E-U and 6E-Q are review-clean, rerun Task 6 from Step 2.

---

### Task 6: Full 144-row certification and TSVC gate

**Files:**
- Modify: `Qiling/tests/test_windows_arm64ec_exception_matrix.py`
- Modify: `Qiling/tests/tools/profile_tsvc.py`
- Modify: `Qiling/tests/test_windows_tsvc.py`
- Create: `docs/superpowers/evidence/arm64ec-native-suspension-summary.json`
- Modify: `docs/superpowers/specs/2026-11-27-arm64ec-sparse-block-suspension-design.md` only for measured status, never semantics

**Interfaces:**
- Candidate certification mode requires exact scalar roots from the same
  revision/build and rejects extra/missing rows.
- Each official scalar/candidate guest row binds to its saved bytes, process
  identity, source revision, build hash, mode, witness, and execution mode.
- TSVC profiler exposes `--arm64ec-blocks scalar|candidate`.

- [x] **Step 1: Harden pair inventory and provenance**

Require exact 36 scalar and 36 candidate guest/result files per backend. Bind
each official record to saved guest bytes and Qiling revision. Reject detached,
foreign, stale, extra, or missing rows. Normalize only private paths, run IDs,
and documented stage-local mtimes/content paths.

- [x] **Step 2: Run the 72 scalar baseline rows**

Run 36 Release and 36 Debug scalar certification rows at a bounded worker
count that does not timeout. Preserve every official receipt.

- [x] **Step 3: Run the 72 candidate rows**

Run the same matrix with sparse suspension. Fail immediately on:

- zero clean block witnesses;
- any private Python code callback inside suspension;
- any restoration/witness failure;
- timeout/fault/mutation/postcheck mismatch;
- any semantic/provenance difference.

- [x] **Step 4: Compare all 72 pairs**

Require the exact 184-event log, all existing exception/cache/initializer/
provenance/process/exit fields, and matching source/build/runtime hashes.
Throughput counters are diagnostic only and not equality fields.

- [x] **Step 5: Run paired TSVC controls** — passed in the third Task 6 run (parent 1c58af5) under the amended gate: unprofiled runs, full-control no-regression (Gate amendment under Task 6E) and one terminal deadline stop (f5c26c4); runs 1 and 2 were blocked

For each backend, run five alternating scalar/candidate minimal and full
30-second controls for `arm64ec-mt-precise`, plus paired
`arm64ec-md-precise` full/minimal controls.

Measure each control twice:
- **Gate:** without the profiler, using `profile_tsvc.py --no-profile`
  (user decision, 2026-12-03). The profiler is our own diagnostic
  instrumentation, not part of TSVC. It inflates Python-heavy candidate
  paths more than scalar.
- **Diagnostic:** under cProfile, for per-phase attribution only.

Preserve all receipts. Require, on the unprofiled runs:

- no restoration/reconciliation failure;
- valid output prefix;
- no median completed-loop regression;
- structurally fewer private Python code callbacks/Unicorn `emu_start`
  entries;
- strictly greater median entered instructions/guest second on both
  backends.

Profiled runs must also show no restoration/reconciliation failure and a
valid output prefix. Their throughput is recorded, not gated.

- [x] **Step 6: Record cutover recommendation**

Write a compact JSON summary with raw receipt hashes and counters. Amend the
design status only with measured status. Recommend default enablement only if
Task 1–5 evidence is green. Otherwise keep scalar default and record the exact
blocker.

- [x] **Step 7: Run full final verification**

Run the focused matrix, TSVC domain, and complete repository-supported
Release/Debug Deep selections relevant to ARM64EC. Run a final whole-branch
review. Do not enable candidate mode by default.

- [x] **Step 8: Commit final evidence**

Commit in Qiling, then parent gitlink, evidence, and documentation. Update the
parent status only with verified results.

---

## Completion

The redesign is implemented only when:

1. Unicorn C and Python suspension APIs pass Release/Debug tests.
2. Qiling public hook inventory and ARM64EC lifecycle tests pass.
3. One Release and one Debug candidate matrix identity prove at least one
   clean suspended block of length `>= 8`.
4. All 72 candidate rows pass against 72 exact scalar counterparts.
5. Every candidate row has positive block/suspension witness evidence and no
   private code callback inside suspension.
6. Paired TSVC throughput satisfies every gate on both backends.
7. The candidate switch remains private/off by default until a separate cutover
   review.

If the 72-row gate or TSVC gate fails, stop, keep scalar default, and add no
success-shaped result.
