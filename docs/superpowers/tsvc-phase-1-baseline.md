# TSVC Phase 1 Baseline

Date: 2026-11-25

Parent revision: `514133a59a564d6aad54f0559ff7c49d275e7dee`

Qiling revision: `264652d6c5a6419c55c7b1ce62eb642bb07a058e`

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

`accepted_tsvc_variants()` remains empty. No variant reached golden comparison
or C1/C2 runtime validation on both backends, so no timeout was derived and no
entry was admitted. All eight variants remain available only through CLI
discovery. `Qiling/tests/manifests/measurements.json` was not changed.

## Static and host acceptance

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

## Sixteen-attempt discovery receipt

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

Every row below is an infrastructure/harness prerequisite, not a reproduced
emulator defect. The exception result schema does not expose instruction count
or wall time, so those values are recorded as unavailable rather than inferred
or edited.

| # | Backend | Variant | Pre-execution blocker | Loops | Mismatches | Instructions / wall time | Coverage | Raw evidence |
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

## Gap ledger

No candidate `G1`, `G2`, `G3`, or `G4` is confirmed. No attempt executed far
enough to provide runtime evidence for dispatch throughput, performance-counter
behavior, hybrid coordinator throughput, checksums, or instruction forms.

| ID | Affected attempts | Symptom and evidence | Owner | Smallest reproduction candidate | Status |
| --- | --- | --- | --- | --- | --- |
| `I1` | Both backends; all four native variants and both ARM64EC `/MT` variants | `collect_tsvc_coverage.<locals>.kernel_block()` is invoked without `_user_data`; see baseline rows 1–6 and 9–14 | Qiling TSVC coverage harness | `python -m tests.tools.tsvc run --variant arm64-mt-precise --backend Release` with the real fixture | Open; blocks runtime evidence |
| `I2` | Both backends; `arm64ec-md-precise` and `arm64ec-md-fast` | the private staged root omits loader metadata even though the canonical ARM64EC fixture manifest verifies; see rows 7–8 and 15–16 | Qiling TSVC staging / ARM64EC loader contract | `python -m tests.tools.tsvc run --variant arm64ec-md-precise --backend Release` after canonical setup | Open; blocks guest construction |

The next step is the
[TSVC baseline-unblock plan stub](plans/2026-11-25-windows-arm64-tsvc-baseline-unblock.md).
It is intentionally a harness-only handoff. A native-fix plan or ARM64EC design
addendum must be written only after a rerun produces runtime evidence.
