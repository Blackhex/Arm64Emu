# TSVC Phase 1 Baseline

Date: 2026-11-25

Original parent revision: `514133a59a564d6aad54f0559ff7c49d275e7dee`

Original Qiling revision: `264652d6c5a6419c55c7b1ce62eb642bb07a058e`

Unicorn revision: `4c3596a6dcd8b78701060242850a0128235c3d4a`

## Result boundary

Phase 1 established the build, fixture, static-contract, and discovery
interfaces. It did **not** establish guest-runtime acceptance for any TSVC
variant and does not establish emulator completeness.

The canonical 17-output TSVC build and both private fixture roots were initially
absent. The installed MSVC 14.52 toolchain and retained private runtime inputs
were available, so this run built `build/guests/tsvc` and created and verified:

- `Qiling/examples/rootfs/arm64_windows_tsvc`
- `Qiling/examples/rootfs/arm64ec_windows_tsvc`

The build index SHA-256 was
`f36f44585d4bc5eb34bfdf6668eccfb7ae60fc1bbc33e6008104dc274f6a40ce`.
The native and ARM64EC fixture manifest SHA-256 values were respectively
`2fc11d67bc644560df9e790ba3be19e790201da7cc1e3db34a4a830d737d893a`
and `daa21703a66591d39f834789b2870e2df7ba069d8ae376e48016ca1837b2a6ae`.
These ignored, private fixtures and all guest executables remain untracked.

`accepted_tsvc_variants()` remains empty. No variant passed the combined golden
and C1/C2 gates on both backends, so no acceptance timeout was derived and no
entry was admitted. All eight variants remain CLI discovery-only.
Superseded on 2026-12-06: `accepted_tsvc_variants()` and the CLI discovery
command were removed; see the
[TSVC Run and Test Tasks Design](specs/2026-12-06-tsvc-run-tasks-design.md).
`Qiling/tests/manifests/measurements.json` was not changed.

## Original static and host acceptance

All commands used the live controller with explicit unisolated opt-in,
`-FastWorkers logical`, and domain `windows_tsvc`.

| Selection | Result | Selected | Evidence |
| --- | --- | ---: | --- |
| Release Smoke | passed | 21 | `build/test-runs/qiling/Release-0a93167647c6415ebba000612789cf3c` |
| Debug Smoke | passed | 21 | `build/test-runs/qiling/Debug-3e926872c1214b0988649748c5320a3d` |
| Release Deep | passed | 29 | `build/test-runs/qiling/Release-8923053c0866488094d0516517b88aac` |
| Debug Deep | passed | 29 | `build/test-runs/qiling/Debug-cef07243a49c41d48f627021b624b602` |

An earlier Release Deep attempt,
`build/test-runs/qiling/Release-27c7856a8f67430781b80087ed3904d8`,
failed only because `build/guests/tsvc` was absent. Building the canonical
matrix resolved that infrastructure prerequisite; the same selection then
passed. This was not an emulator defect.

Certification was not run because
`Qiling/tests/manifests/tsvc-hardware-golden.json` does not exist. The hardware
freshness node is unsupported until eight real three-run ARM64 hardware records
are collected; no substitute manifest was created.

## Original sixteen-attempt discovery receipt

The exact commands, run from `Qiling/` with the matching workspace backend,
were:

```powershell
& ..\.venv\Scripts\python.exe -m tests.tools.tsvc baseline --backend Release
& ..\.venv\Scripts\python.exe -m tests.tools.tsvc baseline --backend Debug
```

Both returned exit code 1 after reporting all eight variants. The retained raw
machine summaries are:

- `.superpowers/sdd/2026-11-25-windows-arm64-tsvc-harness/task-10-baseline-release.json`
  (SHA-256 `a53b43c41108c94d54c73a9d8376724aa6fd7457fa7829bb653491745649bbf7`)
- `.superpowers/sdd/2026-11-25-windows-arm64-tsvc-harness/task-10-baseline-debug.json`
  (SHA-256 `e694ffaa3f027af68bdb6d6ac35dd0f5cfc0b55bbe993133f62d4be125bbd186`)

Every row below records a harness failure, not a reproduced emulator defect.
The real public-hook regression reproduced the callback failures **during
execution but pre-completed-loop**; the ARM64EC `/MD` loader failures were
during construction. The historical exception schema did not expose instruction
count or wall time. Those fields remain unavailable in the original evidence.

| # | Backend | Variant | Harness failure | Loops | Mismatches | Instructions / wall time | Coverage | Raw evidence |
| ---: | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | Release | `arm64-mt-precise` | coverage block callback requires an undelivered `_user_data` argument; empty stdout, no exit, `pc=None` | none | not evaluated | unavailable | not evaluated | Release JSON `results[0]` |
| 2 | Release | `arm64-mt-fast` | same callback-arity blocker | none | not evaluated | unavailable | not evaluated | Release JSON `results[1]` |
| 3 | Release | `arm64-md-precise` | same callback-arity blocker | none | not evaluated | unavailable | not evaluated | Release JSON `results[2]` |
| 4 | Release | `arm64-md-fast` | same callback-arity blocker | none | not evaluated | unavailable | not evaluated | Release JSON `results[3]` |
| 5 | Release | `arm64ec-mt-precise` | same callback-arity blocker | none | not evaluated | unavailable | not evaluated | Release JSON `results[4]` |
| 6 | Release | `arm64ec-mt-fast` | same callback-arity blocker | none | not evaluated | unavailable | not evaluated | Release JSON `results[5]` |
| 7 | Release | `arm64ec-md-precise` | staged private root lacks the `windows-manifest.json` required while resolving `vcruntime140.dll` | none | not evaluated | unavailable | not started | Release JSON `results[6]` |
| 8 | Release | `arm64ec-md-fast` | same staged-manifest blocker | none | not evaluated | unavailable | not started | Release JSON `results[7]` |
| 9 | Debug | `arm64-mt-precise` | coverage block callback requires an undelivered `_user_data` argument; empty stdout, no exit, `pc=None` | none | not evaluated | unavailable | not evaluated | Debug JSON `results[0]` |
| 10 | Debug | `arm64-mt-fast` | same callback-arity blocker | none | not evaluated | unavailable | not evaluated | Debug JSON `results[1]` |
| 11 | Debug | `arm64-md-precise` | same callback-arity blocker | none | not evaluated | unavailable | not evaluated | Debug JSON `results[2]` |
| 12 | Debug | `arm64-md-fast` | same callback-arity blocker | none | not evaluated | unavailable | not evaluated | Debug JSON `results[3]` |
| 13 | Debug | `arm64ec-mt-precise` | same callback-arity blocker | none | not evaluated | unavailable | not evaluated | Debug JSON `results[4]` |
| 14 | Debug | `arm64ec-mt-fast` | same callback-arity blocker | none | not evaluated | unavailable | not evaluated | Debug JSON `results[5]` |
| 15 | Debug | `arm64ec-md-precise` | staged private root lacks the `windows-manifest.json` required while resolving `vcruntime140.dll` | none | not evaluated | unavailable | not started | Debug JSON `results[6]` |
| 16 | Debug | `arm64ec-md-fast` | same staged-manifest blocker | none | not evaluated | unavailable | not started | Debug JSON `results[7]` |

## Post-review discovery

Review-fix base: `c9b1a98c84661b5a129e1f2f4e3ea497d7e80197`.
Review-fix Qiling revision: `ea9b60689c16d40fdeb34439a1df434d6a5858ea`.
The canonical build and both fixture manifest hashes matched the original
identities above. The public-hook regression passed and the real private
ARM64EC `/MD` loader regression admitted the staged guest using its verified
selected closure. The harness now uses the reduced build for C1 and the
verified matching full build for process-wide C2.

The final TSVC Deep domain passed on both backends using the live controller,
explicit `-AllowUnisolated`, `-FastWorkers logical`, and `-Domain windows_tsvc`:

| Backend | Passed / selected | Evidence |
| --- | ---: | --- |
| Release | 29/29 | `build/test-runs/qiling/Release-9b3c6c25b9cb4551a2f515b2928b1104` |
| Debug | 29/29 | `build/test-runs/qiling/Debug-f5f7ed52fb9b489b840db4327bcfa1f9` |

The exact aggregate commands were started again after these fixes. Both were
stopped after more than five minutes without an aggregate receipt. An initial
per-variant replay then started all 16 tuples with an external 210-second
process watchdog. Native attempts reached execution; the ARM64EC attempts
last reported construction. That replay is retained as
`final-baseline-matrix.json` (SHA-256
`19f9b9f3e20de41995065cb3ac8f56e67888d9db48a90b813107b4b1831077b3`),
separate from the original receipt and the final replay.

A controlled diagnostic moved the existing Python CRT audit's event and
filename filtering ahead of path parsing. The native guest reached a completed
`S000` before the configured bound. The final replay uses that harness-only
change without changing which CRT calls the audit detects.

### Final sixteen-attempt receipt

The final replay invoked the real `run --variant <id> --backend <backend>`
CLI for each tuple in a separate process, logged phase transitions, and
sampled guest progress. It used the in-tree Qiling and Unicorn Python
bindings and the matching `build/Release/unicorn.dll` or
`build/Debug/unicorn.dll`. It kept the `ARM64_A72` model and 120-second guest
bound. The external 210-second per-process watchdog did not fire.

All sixteen CLI calls returned 1 with a structured `run`-stage receipt.
All stopped in the staged `tsvc.exe` without `ExitProcess` or a golden
comparison. The eight native runs returned at about 120 seconds after
printing only the first loop (`S000`). The eight ARM64EC runs reported
`TimeoutError` **during execution but pre-completed-loop** in `#set`, with no
output header. Neither family completed C1 or C2; the coverage counts below
describe partial execution, not a static or dynamic coverage regression.
The recorded PC is the last observed guest instruction.

| Backend | Variant | Instructions / guest wall seconds | PC / symbol | Validated loop prefix | C1 executed/missing; C2 forms missing |
| --- | --- | ---: | --- | --- | ---: |
| Release | `arm64-mt-precise` | 598103 / 120.03 | `0x140019868` / `set1d+0x1c8` | 1 (`S000`) | 42/3489; 76 |
| Release | `arm64-mt-fast` | 598021 / 120.02 | `0x14001ae50` / `set1d+0x260` | 1 (`S000`) | 47/3639; 76 |
| Release | `arm64-md-precise` | 634985 / 120.01 | `0x140019f28` / `set1d+0x1a8` | 1 (`S000`) | 48/3483; 65 |
| Release | `arm64-md-fast` | 650755 / 120.02 | `0x14001b660` / `set1d+0x260` | 1 (`S000`) | 46/3642; 75 |
| Release | `arm64ec-mt-precise` | 106411 / 120.00 | `0x14001d9d0` / `#set+0x170` | 0 | 22/3898; 106 |
| Release | `arm64ec-mt-fast` | 106443 / 120.00 | `0x14001d1d8` / `#set+0x168` | 0 | 21/3735; 114 |
| Release | `arm64ec-md-precise` | 115474 / 120.00 | `0x14001d750` / `#set+0x160` | 0 | 17/3893; 115 |
| Release | `arm64ec-md-fast` | 115837 / 120.00 | `0x14001cf68` / `#set+0x168` | 0 | 17/3729; 122 |
| Debug | `arm64-mt-precise` | 594571 / 120.01 | `0x140019868` / `set1d+0x1c8` | 1 (`S000`) | 42/3489; 76 |
| Debug | `arm64-mt-fast` | 594329 / 120.01 | `0x14001ae50` / `set1d+0x260` | 1 (`S000`) | 47/3639; 76 |
| Debug | `arm64-md-precise` | 628687 / 120.02 | `0x140019f28` / `set1d+0x1a8` | 1 (`S000`) | 48/3483; 65 |
| Debug | `arm64-md-fast` | 640460 / 120.02 | `0x14001b660` / `set1d+0x260` | 1 (`S000`) | 46/3642; 75 |
| Debug | `arm64ec-mt-precise` | 101498 / 120.00 | `0x14001d9c0` / `#set+0x160` | 0 | 22/3898; 106 |
| Debug | `arm64ec-mt-fast` | 101292 / 120.00 | `0x14001d1d4` / `#set+0x164` | 0 | 21/3735; 114 |
| Debug | `arm64ec-md-precise` | 110165 / 120.00 | `0x14001d758` / `#set+0x168` | 0 | 17/3893; 115 |
| Debug | `arm64ec-md-fast` | 110120 / 120.00 | `0x14001cf6c` / `#set+0x16c` | 0 | 17/3729; 122 |

Raw receipts and the wrapper are retained at
`.superpowers/sdd/2026-11-25-windows-arm64-tsvc-harness/`. The final
`review-baseline-matrix.json` (SHA-256
`8ce724f57164b4c57aa0574b3de3a0d10d82a250dad2908c4f5ac44567c429f8`)
lists the sixteen `review-attempt-<backend>-<variant>` CLI JSON,
checkpoint, and stderr files with hashes. Each CLI JSON includes raw stdout
in base64 and full C2 form diagnostics. The replay preserves row order.

No `G1`–`G4` root cause is confirmed. The instrumented guests ran concurrently
with tests. This evidence does not distinguish instrumentation costs from
emulator dispatch, timer, or hybrid coordination behavior.

See the [baseline-unblock handoff](plans/2026-11-25-windows-arm64-tsvc-baseline-unblock.md)
for follow-up. No emulator source changed.

## Throughput Task 4 controlled diagnosis

Task 4 profiled one native precise variant (`arm64-mt-precise`) and one
ARM64EC precise variant (`arm64ec-mt-precise`) on Release and Debug. Each
backend/variant used five separate 30-guest-second controls: full TSVC
instrumentation, no instruction-count hook, no Python CRT audit, no coverage,
and minimal TSVC instrumentation. These twenty diagnostic runs are **not**
acceptance evidence and did not admit a variant or change a golden, timeout,
tolerance, coverage exclusion, or measurement manifest.

The committed
[profile evidence summary](evidence/tsvc-task-4-profile-summary.json) contains
all twenty original measurements, twelve correction measurements, source
identities, raw receipt/log SHA-256 values, required cProfile categories, and
representative minimal-profile records. Raw `.prof` binaries remain local and
uncommitted. The summary SHA-256 is
`8cad46f1467f3022e51a235de15d506ba75433ba201d77f6d087d1b65af23ea8`
for the committed LF-normalized blob.

Review found that the first profiler implementation replaced the ordinary
runner's pre-existing `sys.setprofile` audit with `sys.settrace`. The ordinary
path now again uses `sys.setprofile` and restores the previous callback
exactly. Only an explicit profiling run opts into `sys.settrace`, allowing
`cProfile` and the audit to coexist. Full, no-audit, and minimal controls were
rerun for both variants and backends after that correction. The original
full/no-audit audit-cost comparison is superseded; its no-coverage and minimal
structural evidence remains applicable.

The profiling-only audit wrapper directly accumulated callback calls and
`perf_counter_ns` elapsed time:

| Backend | Variant | Full instr/s | No-audit instr/s | Audit calls | Direct audit seconds |
| --- | --- | ---: | ---: | ---: | ---: |
| Release | native | 6,456.4 | 11,621.3 | 31,085,173 | 5.894 |
| Debug | native | 6,417.7 | 11,375.8 | 30,979,252 | 5.924 |
| Release | ARM64EC | 1,566.4 | 2,249.1 | 45,306,954 | 8.526 |
| Debug | ARM64EC | 1,495.7 | 2,098.8 | 44,612,284 | 8.506 |

Direct timing includes the timer instrumentation itself. Full and no-audit
runs also make different guest progress, so their delta is not a substitute
for cumulative callback work. Because Python trace callback bodies are not
attributed by `cProfile`, every report explicitly marks the
`python_crt_audit` cProfile category unavailable with zero calls and time.

### Native G1: confirmed

The corrected minimal profiles completed nine loops through `S115`. They
observed 4,393,653 Release and 4,264,677 Debug `hook_winapi` calls;
`__hook_code_cb` was cumulative for 27.412 and 27.010 seconds and Qiling
`_hook_trace_cb` for 25.502 and 25.169 seconds. The original no-coverage
controls also observed exactly one `hook_winapi` call for every counted guest
instruction: 2,381,831 Release and 2,342,330 Debug.

This confirms G1's concrete native-dispatch claim: the global WinAPI hook
enters Python for every guest instruction. **The Task 5 gate is open.**
Acceptance remains unchanged and Task 5 must separately preserve loader and
dispatch behavior.

### ARM64EC G3: confirmed

The corrected minimal profiles again kept
`HybridCoordinator._run_once` active for the full 30-second guest interval.
They invoked the Unicorn binding `emu_start` 593,034 times in Release and
470,957 times in Debug. Release completed only `S000`; Debug completed no
loop.

This independently confirms G3's one-instruction-per-Python-iteration
coordinator cost. The next ARM64EC step is **Task 6 design only**. No
`HybridCoordinator` edit is authorized by this evidence and none was made.

The profiler contract remains registered in `local-smoke.json`. That
registration is required for the new fast synthetic test; the no-admission
boundary applies to guest variants, not tests.

## Throughput Task 6 ARM64EC design gate

G3's design-only follow-up is
[`2026-11-25-arm64ec-tsvc-throughput-design.md`](specs/2026-11-25-arm64ec-tsvc-throughput-design.md).
It records the exact Task 4 evidence, the current scalar coordinator
invariants, three strategies, the selected guarded block-granular design, and
the Release/Debug exception and TSVC validation gates.

The addendum is awaiting approval. Its review revision specifies exact
entered/completed reconciliation, scalar hook/continuation guards, executable
memory generations, deadline handling, cache/telemetry contracts, and a
deterministic minimal-control performance decision. It makes no Qiling or
Unicorn implementation claim, changes no throughput target, and admits no TSVC
variant.

The final clarification preserves the coordinator's actual order-dependent
compound-stop behavior, pins zero/interior/instruction-active timeout cases
and first-stop cleanup masking, and requires paired scalar/candidate receipts
for native `arm64-md-precise` full/minimal validation.
