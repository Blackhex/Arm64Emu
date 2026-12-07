# Windows ARM64 TSVC End-to-End Emulation Tests

Date: 2026-11-19

Status: Approved design. All seven design sections were approved during
brainstorming. Nothing is implemented yet: no fork, submodule, build, fixture,
test, golden or emulator fix exists.

## Goal

Use the TSVC loop benchmark from the Polaris Research Group (University of
Illinois), published as
[peihunglin/TSVC_benchmark](https://github.com/peihunglin/TSVC_benchmark), as
an end-to-end workload for Qiling's Windows ARM64 and ARM64EC emulation on the
workspace Unicorn backend. Fix every emulator gap TSVC exposes in the package
that owns the gap.

## Decisions

| Topic | Decision |
| --- | --- |
| Fix scope | Fix every gap TSVC exposes. No defect is waived. |
| Targets | Native ARM64 `/MT` and `/MD`, and ARM64EC `/MT` and `/MD`. |
| Code generation | `/O2 /fp:precise` and `/O2 /fp:fast` for every target. |
| Source | Fork `Blackhex/tsvc-benchmark-msvc` with a parameterized Windows port, as root submodule `TSVC/`. |
| Problem size | One minimal size configuration that loses no emulation coverage, enforced by coverage gates. |
| Oracle | Committed x64 host goldens plus committed ARM64 hardware goldens collected by a VS Code task. No executables in git. |
| Fix ownership | The owning package: Qiling with a pytest regression, or Unicorn with an Acutest/CTest regression. |

## Background

These facts were verified while designing:

- Upstream TSVC is `tsc.c` and `dummy.c` at commit
  `b0a31537c99ba0ad6e83b912bcd2433357f84393`. `main()` calls 151 loop kernels
  in a fixed order. Each kernel repeats an inner loop in an outer
  `for (int nl = 0; nl < EXPR; nl++)` loop and then prints
  `NAME <time> <checksum>`. The checksum is TSVC's `check(n)` result: the
  float sum of the arrays the loop wrote, or the loop's scalar result for
  reductions, printed with `%f`.
- Sizes are unconditional `#define LEN 32000`, `#define LEN2 256` and
  `#define ntimes 200000`. Outer bounds multiply or divide `ntimes`, for
  example `2*ntimes`, `ntimes/10`, `200*(ntimes/LEN2)`, `4*(ntimes/LEN)` and
  `2000*ntimes`. The full size is on the order of 10^12 guest instructions,
  which emulation cannot run.
- The source is GCC/POSIX C: `sys/param.h`, `sys/times.h`, x86-only
  `xmmintrin.h`, `__attribute__((aligned(16)))` in both prefix and suffix
  positions, `__restrict__`, `memalign`, and its own `int max()`/`int min()`
  functions, which collide with the `max`/`min` macros in MSVC's
  `stdlib.h`. Timing divides `clock()` by `1000000.0`, which assumes Linux's
  `CLOCKS_PER_SEC`.
- The ARM64 guest builder is
  [.vscode/build-windows-arm64.ps1](../../../.vscode/build-windows-arm64.ps1#L7),
  with sample sets `C`, `Cpp`, `Arm64EC` and `Arm64ECRuntime`, using the MSVC
  `Hostx64` cross tools. Isolated rootfs fixtures are collected by
  [.vscode/setup-windows-arm64-md.ps1](../../../.vscode/setup-windows-arm64-md.ps1#L10),
  whose manifests bind the sample identities they serve. clang-cl is not
  installed.
- Under VS 2022, `/fp:precise` emits no floating-point contractions and keeps
  source rounding, and the default floating-point environment preserves
  subnormals
  ([/fp documentation](https://learn.microsoft.com/en-us/cpp/build/reference/fp-specify-floating-point-behavior)).
  x64 and ARM64 `/fp:precise` builds of the same source should therefore print
  identical checksums, except where the two math libraries differ.
- Windows 10 and later always load the system `ucrtbase.dll`, even when an
  application carries a newer local copy
  ([UCRT deployment](https://learn.microsoft.com/en-us/cpp/windows/universal-crt-deployment)).
- [`QlOsWindows.load`](../../../Qiling/qiling/os/windows/windows.py#L1308)
  registers a global `hook_code(self.hook_winapi)`, so every guest instruction
  calls into Python.
- [`HybridCoordinator._run_once`](../../../Qiling/qiling/os/windows/arm64ec.py#L1200)
  retires one guest instruction per Python iteration: it decodes the
  instruction, then calls `emu_start(..., count=1)`.
- [`hook_QueryPerformanceCounter`](../../../Qiling/qiling/os/windows/dlls/kernel32/profileapi.py#L16)
  returns FALSE without writing a value.
- The existing guest acceptance pattern is
  [`run_dynamic_case`](../../../Qiling/tests/test_windows_arm64_dynamic_crt.py#L68):
  A72, captured stdout, an `ExitProcess` observer, an audit that no Python CRT
  substitute ran, and a bounded `ql.run(timeout=...)`.

## 1. Scope, Phases and Completion

### Variant Matrix

| Variant id | Target | CRT | Floating point |
| --- | --- | --- | --- |
| `arm64-mt-precise` | Native ARM64 | `/MT` | `/O2 /fp:precise` |
| `arm64-mt-fast` | Native ARM64 | `/MT` | `/O2 /fp:fast` |
| `arm64-md-precise` | Native ARM64 | `/MD` | `/O2 /fp:precise` |
| `arm64-md-fast` | Native ARM64 | `/MD` | `/O2 /fp:fast` |
| `arm64ec-mt-precise` | ARM64EC | `/MT` | `/O2 /fp:precise` |
| `arm64ec-mt-fast` | ARM64EC | `/MT` | `/O2 /fp:fast` |
| `arm64ec-md-precise` | ARM64EC | `/MD` | `/O2 /fp:precise` |
| `arm64ec-md-fast` | ARM64EC | `/MD` | `/O2 /fp:fast` |

Every variant runs on both the Release and the Debug Unicorn backend: 16 guest
executions per full matrix. The CPU model stays `ARM64_A72`.

### Phases

Each phase gets its own implementation plan.

1. **Harness.** The fork and port, the `TSVC/` submodule, builds, the size
   configuration, goldens, the coverage tooling, both rootfs fixtures, fast and
   host_tool tests, and the workspace tasks. The phase ends with a baseline
   discovery run of all 8 variants on both backends, recorded in the gap
   ledger.
2. **Native fix loop.** Fix gaps until the four native variants pass on both
   backends within their tier bounds. The expected first item is gap G1.
3. **ARM64EC fix loop.** Gap G3 first gets its own design addendum, a spec and
   then a plan, informed by the evidence from Phase 2. ARM64EC-specific gaps
   follow until the four ARM64EC variants pass.

A variant's guest nodes join the test parametrization only after that variant
passes. Until then the discovery tool drives the fix loop. No variant is ever
committed as a red, skipped or xfailed test. The accepted variants are a
committed tuple in `Qiling/tests/support/tsvc.py`.

### Completion Criteria

The work is complete when all of the following hold:

- All 8 variants pass their golden and coverage guest nodes on both backends,
  in their tiers.
- The x64 golden verifier, the static coverage check and the hardware-golden
  freshness check pass. Every variant's hardware golden matches its current
  executable.
- Every gap-ledger entry is closed with a regression test in its owning
  package.
- Smoke, Deep and Certification acceptance pass on both backends with TSVC
  included.
- The README, the testing overview and the support matrix describe the
  result.

## 2. Fork, Port and Repository Layout

### Repositories

- Fork `peihunglin/TSVC_benchmark` to `Blackhex/tsvc-benchmark-msvc`
  (`gh repo fork --fork-name tsvc-benchmark-msvc`). The fork is the `origin`
  remote and `peihunglin/TSVC_benchmark` is `upstream`, the same arrangement as
  `Qiling/` and `Unicorn/`.
- The port is committed to `Blackhex/tsvc-benchmark-msvc`'s `main`
  branch, amended from the earlier `windows-arm64` branch decision by the
  user's 2026-11-25 execution instruction. That branch starts at upstream
  `b0a3153`.
- The parent gains a root submodule `TSVC/` with the fork URL and
  `branch = main` in `.gitmodules`.
- Creating the fork and pushing to it are shared-system actions. Each needs
  the user's explicit authorization at the time it happens.

### Port Commits

The port is a short series of small, reviewable commits. An unconfigured
build keeps upstream sizes and semantics, so the same source also produces the
full-size coverage reference.

1. **Portability.** A new `tsvc_platform.h`, included by `tsc.c` and
   `dummy.c`, selects headers per toolchain. Under MSVC it omits
   `sys/param.h`, `sys/times.h` and `xmmintrin.h`, none of which `tsc.c` uses.
   It defines:
   - `TSVC_ALIGNED(n)` as `__declspec(align(n))` under MSVC or
     `__attribute__((aligned(n)))` otherwise. Aligned declarations move the
     attribute to prefix position, keeping upstream alignment.
   - `TSVC_RESTRICT` as `__restrict` under MSVC or `__restrict__` otherwise.
   - `tsvc_aligned_alloc(alignment, size)` as `_aligned_malloc` under MSVC or
     `memalign` otherwise.
   - `#undef max` and `#undef min` after the CRT headers under MSVC.
2. **Parameterization.**
   - `#ifndef` guards around `LEN`, `LEN2` and `ntimes` in `tsc.c`, and around
     `LEN` and `LEN2` in `dummy.c`.
   - Each kernel's outer bound `nl < EXPR` becomes
     `nl < TSVC_REPS(<kernel>, EXPR)`, where `<kernel>` is the kernel's
     function name. The default is `#define TSVC_REPS(k, e) (e)`.
   - An optional `TSVC_CONFIG` hook (`#include TSVC_CONFIG`) lets a size
     configuration define `LEN`, `LEN2` and
     `#define TSVC_REPS(k, e) TSVC_REPS_##k`. Any kernel without a
     `TSVC_REPS_<kernel>` constant then fails to compile.

Left unchanged: kernel bodies, `init`, `set`, `set1d`/`set2d`, `check`, the
`main` call order and the `clock()` time column. That column keeps upstream's
Linux `CLOCKS_PER_SEC` assumption, so Windows times print 1000 times too
small. The oracle ignores the column. The ROSE/SSE variants (`tsc_rose.c`,
`rosesimd.c`) are not built.

### Workspace Layout

| Path | Content |
| --- | --- |
| `TSVC/` | The submodule. |
| `Qiling/examples/src/windows/tsvc/tsvc_size_min.h` | The committed size configuration (Section 5). |
| `Qiling/tests/manifests/tsvc-golden.json` | The x64 host golden. |
| `Qiling/tests/manifests/tsvc-hardware-golden.json` | The ARM64 hardware goldens. |
| `Qiling/tests/manifests/tsvc-coverage-exclusions.json` | The reviewed coverage exclusions. |
| `Qiling/tests/test_windows_tsvc.py` | The tests. |
| `Qiling/tests/support/tsvc.py` | The parser, loaders, comparator, normalizer, coverage collector and guest runner. |
| `Qiling/tests/tools/tsvc.py` | The command-line tool, run as `python -m tests.tools.tsvc` from `Qiling/` with the workspace `.venv`. |

## 3. Builds, Size Configuration and Fixtures

### Builder

`.vscode/build-windows-arm64.ps1` gains `-SampleSet Tsvc`. It reuses the
script's toolset and SDK validation, its native and ARM64EC normal-CRT compile
and link paths, and its `build.json` provenance, following the `Cpp` and
`Arm64ECRuntime` pattern. Outputs go under `build/guests/tsvc/`:

| Output | Purpose |
| --- | --- |
| `<variant>/` for each of the 8 variants | `tsvc.exe`, `.map`, `.pdb` and `build.json`. These are the executed guests. |
| `full/<variant>/` for each of the 8 variants | The same flags without a size configuration, so upstream sizes. Compiled and linked only, never executed; input to the static coverage gate. |
| `host-x64/` | An x64 `/O2 /fp:precise /MT` build of the same source and size configuration. It runs natively on the x64 host to produce and verify the x64 golden. |
| `samples.json` | An index of all of the above. |

Each `build.json` records the SHA-256 of `tsc.c`, `dummy.c`,
`tsvc_platform.h` and the size configuration; the compiler path, toolset
version and arguments; the SDK; and the SHA-256 of every output.

### Flags

All builds use
`/nologo /W4 /O2 /GL- /Zi /TC /std:c17 /Brepro`, plus `/fp:precise` or
`/fp:fast`, `/MT` or `/MD`, and `/DTSVC_CONFIG=<size configuration>` for the
reduced builds. Links use `/Brepro`.

- Native ARM64: `/arch:armv8.0`, linked with `/MACHINE:ARM64`.
- ARM64EC: `/arm64EC /arch:armv8.0`, linked with `/MACHINE:ARM64EC`.
- `/GL-` keeps `dummy()` in its own translation unit, as upstream intends, so
  it is never inlined into the kernels.
- x64 host reference: no `/arch` option (the SSE2 default), linked with
  `/MACHINE:X64`.
- `/Brepro` makes builds deterministic: unchanged inputs on an unchanged
  toolset and SDK reproduce the same executable hash. The compiler also gets
  `/pathmap:<workspace>=.` and the linker `/PDBALTPATH:%_PDB%`, so no
  absolute path is embedded in an executable and the hash also reproduces in
  a different workspace location. The hardware goldens depend on this.

### Size Configuration

`tsvc_size_min.h` defines `LEN`, `LEN2` and one `TSVC_REPS_<kernel>` per
kernel, with the values derived in Section 5. The builder rejects a size
configuration whose kernel set differs from the fork's kernels.

### Rootfs Fixtures and Runtime Profiles

Both fixtures follow the isolated per-sample-set pattern of
`arm64_windows_cpp` and `arm64ec_windows_runtime`, and are collected and
verified by `setup-windows-arm64-md.ps1`:

| Fixture | Sample set | Content |
| --- | --- | --- |
| `Qiling/examples/rootfs/arm64_windows_tsvc` | `-SampleSet Tsvc` | The union closure of the four native variants: `ntdll.dll`, `KernelBase.dll` and `kernel32.dll`, plus the pinned Windows 11 22621.7582 `ucrtbase.dll` and `vcruntime140.dll` for `/MD`. |
| `Qiling/examples/rootfs/arm64ec_windows_tsvc` | `-SampleSet TsvcArm64EC` | The closure of the four ARM64EC variants, through the existing ARM64EC runtime collector path. |

The guests use the existing Qiling runtime profiles: the default profile for
native `/MT`, `windows_arm64_md.ql` for native `/MD`, and
`windows_arm64ec_runtime.ql` for ARM64EC.

## 4. Oracle

### Output Contract

The parser accepts only this grammar and quotes the offending line on any
deviation:

1. The empty line printed by `set()`.
2. The header `Loop`, `Time(Sec)`, `Checksum`, separated by whitespace.
3. Exactly the fork's kernels in `main()` order (151 at upstream `b0a3153`;
   the list is derived from the pinned source), using their printed names
   (`S000`, `S1111`, `va` and so on). Each line is `NAME <time> <checksum>`.
   The time must parse as a decimal number and is otherwise ignored. The
   checksum is the `%f` token, including MSVC's `inf` and `nan` spellings.
4. Nothing else.

The guest must end through `ExitProcess(0)` with `ql.os.exit_code == 0`. If
output is truncated, the failure names the last completed loop and the stop
reason.

### x64 Host Golden

`Qiling/tests/manifests/tsvc-golden.json` contains:

- the fork commit and the SHA-256 of `tsc.c`, `dummy.c`, `tsvc_platform.h`
  and `tsvc_size_min.h`;
- the host compiler's toolset version and arguments;
- `loops`: the ordered `{name, checksum}` entries, each checksum stored as
  the exact `%f` text, plus optional per-loop
  `tolerance: {relative, reason, evidence}`;
- `fast_tolerance`: the default relative tolerance for `/fp:fast` variants.

This golden needs no ARM64 hardware and is always available.

### ARM64 Hardware Goldens

The VS Code task `Collect/TSVC hardware goldens` runs on a Windows ARM64 host.
It needs only PowerShell 7; it neither builds anything nor needs Python.

- **Executables.** No executables are ever committed. The default way to get
  them is to run `Build/Qiling/Test/Windows TSVC` on the ARM64 host: the
  `Hostx64/arm64` cross tools run there under x64 emulation, and `/Brepro`
  with the same sources, flags, toolset and SDK reproduces byte-identical
  executables. The alternative is an out-of-band copy of the git-ignored
  `build/guests/tsvc` directory.
- **Checks.** The task refuses to run unless the host is native ARM64. It
  verifies each executable against its `build.json` hash.
- **Runs.** Each of the 8 executables runs natively 3 times from a private
  directory. `/MD` variants use app-local copies of the VC runtime DLLs that
  the matching rootfs manifest records; `ucrtbase.dll` always comes from the
  system. Every run must exit with 0, and the 3 runs must produce identical
  stdout apart from the time column.
- **Output.** `Qiling/tests/manifests/tsvc-hardware-golden.json`, reviewed and
  committed by the user. It holds, per variant, the raw stdout and the
  executable's SHA-256, plus the CPU name, the Windows build, and the system
  `ucrtbase.dll` and app-local VC runtime versions and hashes. The Python test
  parser is the only parser.

### Comparison Policy

- **Hardware golden applies.** A variant's hardware golden applies only when
  its recorded SHA-256 equals the current executable's. Then every loop must
  match it as exact text, in both floating-point modes, with one exception:
  in `/MD` variants, loops whose results depend on UCRT math functions (s451,
  `sinf`/`cosf`) use the hardware value only when the hardware host's
  `ucrtbase.dll` hash equals the pinned rootfs UCRT. Otherwise those loops fall
  back to the x64 policy, and the report says so.
- **x64 policy, `/fp:precise` variants.** Exact text equality for every loop.
  A per-loop tolerance is allowed only where the x64 and ARM64 math libraries
  are shown to differ. The expected candidate is s451. The golden records the
  evidence.
- **x64 policy, `/fp:fast` variants.** A relative tolerance, by default
  `1e-4` with an absolute floor of one printed unit (`1e-6`). The comparison
  passes when
  `abs(actual - golden) <= max(1e-4 * abs(golden), 1e-6)`. Per-loop
  overrides need evidence.
- **Reports.** A failure lists every mismatching loop with its expected and
  actual value, not only the first.
- **Known-answer rule.** A tolerance cannot tell fused from unfused
  multiply-add, nor catch an off-by-one-ulp rounding error. In the final state,
  no normalized instruction form (Section 5) may be exercised only by
  tolerance-checked loops. Any such form needs an exact known-answer
  regression test in Unicorn's ARM64 suite, with correctly rounded expected
  results computed exactly, for example in Python with `fractions`. The
  coverage tool lists these forms, and each missing test is a ledger gap.
  With fresh hardware goldens, only the `/MD` math caveat can produce such
  forms.

### Golden Maintenance

- `python -m tests.tools.tsvc golden --write` rebuilds the host reference into
  a private root, runs it natively, and rewrites `tsvc-golden.json` for a
  reviewed diff.
- `python -m tests.tools.tsvc golden --check` and its host_tool test do the
  same rebuild and run without writing, and assert equality with the committed
  golden and its bound hashes.
- Changing the size configuration regenerates the x64 golden and makes the
  hardware goldens stale.

## 5. Coverage Gates and Size Derivation

"Size configuration" here means the problem size compiled into the guest:
`LEN`, `LEN2` and each kernel's outer repetition count. It is not performance
profiling. "Profile" in this design refers only to Qiling's `.ql` runtime
profiles.

### Measured Code and Collection

- **Kernel code** is every function defined in the fork's `tsc.c` and
  `dummy.c`: the kernels, `set`, `set1d`, `set1ds`, `set2d`, `sum1d`,
  `check`, `init`, the small helpers, `dummy` and `main`. Each variant's
  linker map locates it. The statically linked CRT is not measured.
- **Collection** is a coverage run of the guest with a block hook bounded to
  the EXE image, registered through Qiling's public hook API. That gives one
  callback per executed translation block, not per instruction. Capstone
  decodes each executed block's start and size into executed instructions.
  Executed instruction forms are also collected across the whole process,
  every image included, for gate C2. If hybrid mode lacks block-hook support,
  that is a ledger gap fixed in Qiling.

### Normalized Instruction Form

A form is the mnemonic plus the operand classes: register class and width,
vector arrangement such as `.4s` or `.2d`, addressing mode such as base plus
immediate, base plus shifted register, or pre- or post-index, shift or extend
kind, and whether an immediate is present. Register numbers, immediate values
and branch targets are erased.

### Gates

Both gates apply to every variant on both backends.

- **C1, instruction coverage.** Every kernel-code instruction executes in the
  reduced run, except entries in `tsvc-coverage-exclusions.json`.
  - Each exclusion names the variant, the executable SHA-256, the function,
    the block's offset within the function, the block's normalized-form
    signature, and a reason the block is unreachable **at every size**.
  - Examples: s481's `exit(0)` path, since `d[i]` is never negative; runtime
    alias or stride versions that TSVC's fixed arguments never select, in
    `s151s`, `s171` and `s175`; and compiler-inserted trap branches whose
    conditions TSVC's data never meets.
  - Size-dependent exclusions are never allowed. An exclusion whose
    executable hash no longer matches is reported as stale and must be
    re-reviewed.
- **C2, form coverage.** Every normalized form in the kernel code of
  `full/<variant>` (compiled only) executes somewhere in the reduced run of
  the same variant. A static precheck requires the reduced build's kernel
  forms to include every full build's kernel form.

### Size Derivation

`python -m tests.tools.tsvc derive-size` proceeds as follows:

1. Enumerate `(LEN, LEN2)` candidates in increasing estimated cost that satisfy
   the source's index constraints: `LEN % 40 == 0` (upstream's stated
   requirement, which also satisfies the stride-5 loops), `LEN >= 32`
   (`s31111`), `LEN >= LEN2` (`s4116` and the 2-D kernels that index 1-D
   arrays by `LEN2`) and `LEN + 63 <= LEN2 * LEN2` (`s422` to `s424`, which
   also covers `aa[0][i]` in `s258` and `vbor`). Every `TSVC_REPS_*` starts
   at 1.
2. Run the static C2 precheck against all 8 full builds. The first candidate
   that passes for every variant goes forward.
3. Run dynamic C1 and C2 for every variant that already completes. Classify
   each uncovered block:
   - repetition-dependent: raise that kernel's `TSVC_REPS`;
   - size-dependent: move to the next candidate;
   - unreachable at every size: add a reviewed exclusion.
4. Emit `tsvc_size_min.h` and a coverage receipt with per-variant counts, the
   exclusions used, and estimated and measured guest instructions. Regenerate
   the x64 golden.

A variant that cannot complete yet contributes only the static C2 precheck.
Each newly passing variant must pass dynamic C1 and C2 before its guest nodes
join the tiers, adjusting the size configuration and goldens if needed.

## 6. Tests, Tiers and Tasks

### Test Nodes

`Qiling/tests/test_windows_tsvc.py` is marked `host_windows` and
`domain_windows_tsvc`. New markers and node metadata are registered as the
existing test-policy manifests require.

**fast nodes**

- Parser: valid output, truncated output, extra, missing, reordered and
  duplicated loops, malformed numbers, and MSVC `inf`/`nan` spellings.
- Comparator: exact text, the tolerance and floor arithmetic, rejection of a
  tolerance without reason and evidence, and reporting of every mismatch.
- Schema and hash binding of both golden files and of the exclusion file.
- The size configuration covers exactly the fork's kernels with outer loops.
- Known normalizer cases.
- The accepted variant tuple is a subset of the 8 variant ids.

**host_tool nodes**, all on private roots

- Builder contract: the 8 reduced, 8 full and host outputs; the flags of each
  variant; `build.json` provenance; and `/Brepro` determinism, checked by
  building twice and comparing hashes.
- The x64 golden verifier.
- The static C2 precheck.
- Setup and Verify for both TSVC fixtures, on private copies.
- Hardware-golden freshness, which fails if any variant's hardware golden is
  missing or stale and names the collection task. This node is in
  Certification only.

**guest nodes**, per accepted variant, with each lane running one backend

- `test_tsvc_matches_golden[<variant>]` runs Qiling with `ARM64_A72` and the
  variant's runtime profile. It captures stdout, requires an observed
  `ExitProcess(0)`, and audits that no Python CRT substitute ran, as the
  dynamic-CRT tests do. It then parses the output and applies the comparison
  policy.
- `test_tsvc_coverage[<variant>]` checks gates C1 and C2.
- Every run is bounded by `ql.run(timeout=...)`. During discovery the bound is
  1800 seconds, only to stop hangs. The committed bound is three times the
  measured wall time on the slower backend, rounded up to 10 seconds, with a
  60-second minimum.
  Superseded by [TSVC Run and Test Tasks Design](2026-12-06-tsvc-run-tasks-design.md):
  the guest tests now run with no time bound.

### Tier Placement

| Nodes | Tier |
| --- | --- |
| fast | Smoke and above, by the existing marker rules. |
| host_tool, except freshness | Deep and above. |
| Golden and coverage guest nodes | Deep and above. |
| `test_tsvc_matches_golden[arm64-mt-precise]` | Also Smoke, marked `smoke`, if its measured cost fits Smoke's 300-second whole-run bound, recorded in `local-smoke.json` and `measurements.json`. |
| Hardware-golden freshness | Certification. |

The golden and coverage guest-node placement is superseded by
[TSVC Run and Test Tasks Design](2026-12-06-tsvc-run-tasks-design.md): those
nodes are `explicit_only` and run only through the TSVC test tasks.

### Workspace Tasks

| Task | Purpose |
| --- | --- |
| `Build/Qiling/Test/Windows TSVC` | Build all TSVC outputs. Also added to the `Build/Qiling/Test/{Release,Debug}` aggregates. |
| `Setup/Windows ARM64 TSVC rootfs` and `Verify/Windows ARM64 TSVC rootfs` | Collect and verify `arm64_windows_tsvc`. |
| `Setup/Windows ARM64EC TSVC rootfs` and `Verify/Windows ARM64EC TSVC rootfs` | Collect and verify `arm64ec_windows_tsvc`. |
| TSVC run and test tasks | Superseded by [TSVC Run and Test Tasks Design](2026-12-06-tsvc-run-tasks-design.md). |
| `Collect/TSVC hardware goldens` | Collect hardware goldens on a Windows ARM64 host. |

## 7. Fix Loop

### Discovery

`python -m tests.tools.tsvc run --variant <id> --backend <Release|Debug>` uses
the same runner as the guest nodes. It reports:

- the loops completed and every mismatching loop;
- the stop reason: the PC resolved to image and symbol through the map, its
  disassembly, and any unhandled API or engine error;
- guest instructions retired, wall time and instructions per second.

Diagnostics never change behavior. Extra hooks are added only with `--trace`.

Superseded by [TSVC Run and Test Tasks Design](2026-12-06-tsvc-run-tasks-design.md):
the `run` subcommand was removed; use the `Run/TSVC/<variant>/<backend>` and
TSVC test tasks instead.

### Gap Ledger

Each defect gets one entry recording its id, affected variants, symptom,
evidence path, owning package, root cause, regression test, fix commit and
status. The ledger lives in each phase's private SDD progress file while work
is in flight. The support matrix summarizes the final state.

### Fix Protocol

For each gap:

1. Reproduce it with the smallest test in the owning package: a Unicorn
   Acutest/CTest case for instruction or engine semantics, or a Qiling pytest
   for the loader, Windows APIs, CRT policy, dispatch or the hybrid
   coordinator. Observe the failure.
2. Fix it in the owning package and observe the test pass.
3. Rerun the enclosing suites and the affected TSVC variants on both backends,
   then record the result in the ledger.

Never allowed: changing the CPU model, skips or xfails, loosening an oracle or
tolerance without evidence, Python substitutes for native guest code, or
raising a timeout instead of fixing throughput. A bound may grow only with a
measured, recorded justification.

### Known Candidate Gaps

Each candidate is confirmed by evidence before it is fixed.

- **G1, native dispatch throughput.** `QlOsWindows.load()` registers a global
  `hook_code(hook_winapi)`, so every guest instruction enters Python.
  - Fix direction: address-targeted dispatch, with hooks only at published API
    entry addresses (`import_symbols` and hybrid aliases).
  - Those hooks stay in step with the loader's publication and rollback
    journal: loads, unloads, `LoadLibrary` and `GetProcAddress`.
  - Dispatch precedence is preserved (CALL overrides, native-CRT eligibility,
    observers) on x86, x64, ARM64 and ARM64EC, and the existing Windows suite
    stays green on both backends.
  - If Unicorn's linear scan of hooks during translation then dominates, an
    indexed lookup for single-address hooks becomes a Unicorn change with its
    own C test.
- **G2, `QueryPerformanceCounter`.** The kernel32 Python hook is a stub that
  returns FALSE without writing. TSVC's `clock()` may reach it. First verify
  which binding TSVC uses: the kernel32 hook, or the ntdll
  `RtlQueryPerformanceCounter` forwarder target.
- **G3, ARM64EC throughput.** `HybridCoordinator._run_once` retires one
  instruction per Python iteration. The fix needs block-granular execution with
  boundary detection (ISA range changes, helpers, return sentinels) that
  preserves the certified ARM64EC exception-matrix behavior. It gets a separate
  design addendum at the start of Phase 3.
- **G4, tolerance-only forms.** Any normalized form that only tolerance checks
  exercise, and that lacks an exact known-answer Unicorn test (Section 4).

### Throughput

Each guest node records guest instructions and wall time in its receipts and
in `measurements.json`. There is no fixed instructions-per-second target, but
every node must fit its tier's bound on both backends.

### Error Handling

- Build or fixture provenance mismatches fail before execution.
- Guest failures keep stdout, the stop reason and the diagnostics.
- Golden or hash mismatches fail and show the exact differences.
- Coverage failures list the uncovered blocks with function, offset and forms.

## Constraints

- The CPU model stays `ARM64_A72`. Both backends are required.
- No skips, xfails or oracle waivers.
- No executables in git.
- Creating the fork and pushing branches need the user's explicit
  authorization at the time.
- Canonical fixtures are preserved. Tests use private copies.
- Submodule commits are local. Parent gitlinks are updated after the
  submodule commits.

## Non-Goals

- The ROSE/SSE variants, `/Od` builds and clang builds.
- TSVC as an x86 or x64 guest.
- Accurate benchmark timing on Windows.
- Linux or ELF targets.

## Documentation

At completion, update the README (tasks table and a TSVC section), the
[testing overview](../../testing-overview.md) (the TSVC domain and its tiers),
the [support matrix](../../windows-x64-arm64-support-matrix.md) (TSVC results
and closed gaps), and the
[test-writing practices](../../test-writing-practices.md) if the golden or
coverage gates introduce new practices.
