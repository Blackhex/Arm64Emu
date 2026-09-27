# Windows ARM64EC Compound Exception Matrix Completion

Completed: 2026-09-27.

Source revisions:

- Parent: `c49332bdc5a6dd79159d03e144b91b15b6eb50e1`
- Qiling: `b977f16175ac3e0d2c5fd07d946ab3ce423a7a0a`
- Unicorn: `8e9c1125296fa0631e48cbcc76be1a8b5f9fa745`

## Verified Matrix

The official matrix contains these 12 identities:

| Linkage | Optimization | Topologies |
| --- | --- | --- |
| `/MT` | `/Od` | `mixed-image`, `ec-exe-x64-dll`, `x64-exe-ec-dll` |
| `/MT` | `/O2` | `mixed-image`, `ec-exe-x64-dll`, `x64-exe-ec-dll` |
| `/MD` | `/Od` | `mixed-image`, `ec-exe-x64-dll`, `x64-exe-ec-dll` |
| `/MD` | `/O2` | `mixed-image`, `ec-exe-x64-dll`, `x64-exe-ec-dll` |

Each identity ran in `uncached`, `cold` and `warm` modes on the Release and
Debug Unicorn backends. This is $12 \times 3 \times 2 = 72$ real Cortex-A72
guest executions.

Every execution contains ten literal cases:

| Case | Thrower to catcher | Behavior |
| ---: | --- | --- |
| 1 | ARM64EC to ARM64EC | Simple typed catch |
| 2 | x64 to x64 | Simple typed catch |
| 3 | ARM64EC to x64 | Cross-ISA typed catch |
| 4 | x64 to ARM64EC | Cross-ISA typed catch |
| 5 | ARM64EC to x64 | Nested callback with an opposite-direction inner exception |
| 6 | x64 to ARM64EC | Nested callback with an opposite-direction inner exception |
| 7 | ARM64EC to x64 | Typed catch followed by bare rethrow |
| 8 | x64 to ARM64EC | Typed catch followed by bare rethrow |
| 9 | ARM64EC to x64 | Incomplete-constructor cleanup |
| 10 | x64 to ARM64EC | Incomplete-constructor cleanup |

The acceptance predicate requires exactly184 ordered log records, object and
source identity relations, reverse RAII cleanup, absence of the incomplete
aggregate destructor, native throw/dispatch/handler/unwind ownership per case,
real writer instructions and register prestates, storage ownership, the x64
checkpoint and post-return driver marker, full-width nonvolatile register
preservation, successful required initializers, qualified zero-status process
termination, complete audit closure, source immutability and restored affinity.

Cold runs require real cache misses and saves for the exact closure. Warm runs
use a new process, require hits without rewrites, reconstruct current image,
IAT, helper and function-table state, and rerun required initializers.

## Evidence

- Build root: `build/windows-arm64ec-exception-matrix/task-3-all12-current-b29dee18670e483abf3b108ab7cc0b33`
- Official run root: `D:/Arm64Emu-matrix-scratch/task-5-official-phased-retry-aed9cd8294cd4f7b93f6e6c3c809715e-run`
- Official results root: `D:/Arm64Emu-matrix-scratch/task-5-official-phased-retry-aed9cd8294cd4f7b93f6e6c3c809715e-results`
- Official evidence root: `D:/Arm64Emu-matrix-scratch/task-5-official-phased-retry-aed9cd8294cd4f7b93f6e6c3c809715e-evidence`
- Compatibility root: `D:/Arm64Emu-matrix-scratch/task-5-compat-stage12-retry1-aed9cd8294cd4f7b93f6e6c3c809715e`
- Durable audit: `.superpowers/sdd/2026-09-22-windows-arm64ec-compound-exception-matrix/task-5-final-audit.json`

The official receipts contain 36 independently verified records per backend.
The durable audit binds all72 keys, both backend identities and exits, all1032
frozen source fingerprints, all16 compatibility receipts and logs, 2260 exact
observed compatibility test identities, 84 Stage 1/2 publications and48 native
C++ publications. Copy-only corruption checks accepted all72 pristine records
and rejected all216 cleanup-identity, rethrow-identity and SIMD-high-half
mutations without changing the source records.

## Retained Compatibility

| Gate | Release | Debug |
| --- | ---: | ---: |
| Stage 1/2 | 831 passed | 831 passed |
| Native ARM64 `/MT` | 115 passed | 115 passed |
| Native ARM64 `/MD` | 50 passed | 50 passed |
| Native ARM64 C++ | 78 passed | 78 passed |
| CPU/Linux | 9 passed | 9 passed |
| Ordinary x64 | 26 passed, 2 skipped | 26 passed, 2 skipped |
| Unicorn Python binding | 7 passed | 7 passed |
| Native CTest | 12 passed | 12 passed |

The two skips are the existing `test_wchar` and `test_wchar_array` cases with
the `broken wchar implementation` reason.

## Boundaries

This completes the approved compound standard C++ exception matrix. It does not
claim general threading, GUI, driver, managed-code, arbitrary-application,
software-SEH, unhandled-exception or exhaustive unwind-format compatibility.
The earlier single lifetime pair remains separate and is not counted among the
official72.
