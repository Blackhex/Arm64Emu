# SDD ledger - plan: docs/superpowers/plans/2026-11-25-arm64ec-guarded-block-execution.md

## Rulings

- Ruling: execution starts in the current checkout because the workspace policy prohibits creating a worktree without explicit user request.
- Ruling: the 72 candidate executions are distinct from the 72 scalar baselines needed for byte-for-byte comparison; Task 5 intentionally runs 72 scalar plus 72 candidate, while the spec names the candidate gate as 72 executions.
- Ruling: Task 4's private block switch remains off by default. Task 6 may recommend cutover only after Task 5 semantic equality and throughput gates pass.
- Ruling: Task 1 planner telemetry is diagnostic-only and cannot authorize block execution.

## Preflight scan

| Tasks | Shared file/interface | Scan result / ruling |
| --- | --- | --- |
| 1 | `arm64ec.py`, plan/cursor/telemetry | Self-consistent: no execution switch or behavior change. |
| 1 -> 3 | planner -> shadow validator | Task 3 consumes immutable plans and only observes scalar execution. |
| 1 -> 4 | planner/cursor -> guarded `_run_block` | Task 4 cannot start until Task 3 proves scalar-boundary equivalence. |
| 2 -> 1,3,4 | hook/memory generations -> plan identity and invalidation | Generations are captured in plans and checked before execution; barriers act only on active plans. |
| 2 -> 5 | mutation semantics -> exception certification | Existing scalar memory/hook behavior remains unchanged; focused regressions pin it. |
| 3 -> 4 | shadow receipts -> execution authority | The private switch is enabled only after mismatches are impossible in focused scalar tests. |
| 4 -> 5 | candidate execution -> full matrix | Task 5 blocks any throughput run on a semantic mismatch. |
| 5 -> 6 | 144 semantic receipts -> TSVC gate | Task 6 runs only after 72 scalar and 72 candidate receipts compare. |
| 3,4,5 | `HybridCoordinator._run_once` | Tasks integrate sequentially: observe, then execute, then certify; no parallel implementation. |
| 4,6 | private switch/profiler | Existing scalar control remains named and default; candidate is explicit. |
| 1-6 | Qiling submodule files | Commit inside Qiling, then update parent gitlink. |

All task self-checks match their tests to the code they produce. No task mandates a vacuous assertion or duplicated dispatch policy. The preflight has no blocking conflict.

## Status

- Spec reviewed implementation-ready at parent `3065580`.
- Plan committed as `9e40a12` and approved by the user for subagent-driven execution.
- Base: `9e40a126072f099fa059bb5e2088e38117713e1e`.
- Task 1: complete (commits 9e40a12..2b7d55a, review clean after fix round 1).
  - Qiling commit: `8754bbe0a97b916935dfb3bcdb8434ed2e3c2a64`.
  - Fix round 1 Qiling commit: `19ef942f5e3115896bab769cf3c449b59cc63659`.
  - Report: `task-1-report.md`.
  - Planner nodes: 18/18 Release and 18/18 Debug.
  - Focused coordinator/exception cohort: 134/134 Release and 134/134 Debug.
- Task 2: complete (commits 2b7d55a..3834b37, review clean after fix round 1).
  Hook/mapping/page generations invalidate before mutations; active plans stop
  once with first provenance and clean/partial fallback semantics. Barrier
  nodes 12/12 and focused cohort 113/113 pass on both backends.
- Task 3: complete (commits 3834b37..345117d, review clean after fix round 1).
  Shadow plans compare immutable predicted/actual scalar boundaries, with
  stack state captured per activation; 23 shadow and 273 focused nodes pass on
  each backend.
- Task 4: complete.
  - Qiling commit: `77c70cd2de3b34db7f6a946991b85b69229f5d1b`.
  - Fix round 1 Qiling commit: `d5195944d1399846034be0dd83c287a7a476daff`.
  - Report: `task-4-report.md`.
  - Guarded block nodes: 34/34 Release and 34/34 Debug after fix round 1.
  - Focused coordinator/context/exception cohort: 305/305 Release and 305/305
    Debug.
- Task 2: complete (hook and memory generation barriers).
  - Qiling commit: `144c1f17a18f564665d9d8aee0103b1bfc6b3ae7`.
  - Fix round 1 Qiling commit: `308d703c9800989030c350da5c9507e634bdd5db`.
  - Report: `task-2-report.md`.
  - Exact barrier nodes: 12/12 Release and 12/12 Debug.
  - Focused hook/memory/loader/coordinator cohort: 113/113 Release and 113/113 Debug.
