# Testing in Qiling and Unicorn

The detailed package inventory below is a **historical snapshot** from
2026-09-12, Qiling `9ab80b57`, Unicorn `7c5db941`, revised 2026-09-14.
Its case counts and unittest-era descriptions are not current pytest
collection counts or claims that every listed suite was executed. Current
workspace selection and execution are described in the next section.

For guidance on adding or changing tests, see the companion
[test-writing practices](test-writing-practices.md).

## Current Local Test Pyramid

Qiling's correctness tests use native pytest with explicit cost, host and
domain markers. Cost describes the kind of work, not the testing layer:
`fast` is an in-process contract test, `host_tool` runs more expensive host
tools, and `guest` executes a real guest. Unit and integration tests can
therefore occur in any tier; not all Smoke tests are unit tests.

| Tier | Selection | Intended use |
| --- | --- | --- |
| Smoke | `fast` or explicitly marked `smoke`, excluding certification | Intended fast feedback; the **entire Qiling run**, including discovery, is bounded to 300 seconds. |
| Deep | Non-certification eligible tests, including Smoke | Intended broader integration and guest-runtime coverage without the Smoke wall limit. |
| Certification | Eligible tests, including Deep and explicit certification workloads | Intended qualification, including the ARM64EC workload matrix. |

`explicit_only` excludes a node from Smoke, Deep and Certification; it runs
only when its exact node ID is selected, for example by a dedicated task.
`-LastFailed` resolves the previous failures first and discovers them by exact
node ID, so it also re-runs a failed `explicit_only` node.

The [live controller](../.vscode/run-qiling-tests.ps1) fails closed by
default because test-data isolation is not yet available. For explicitly
accepted local development, `-AllowUnisolated` (or the lane CLI's
`--allow-unisolated`) opts out of test-data isolation; Windows Job supervision
remains required for Python lanes. Handles for children created through Python's
`_winapi.CreateProcess` hook are captured before resume, but native process
creation, including direct `ctypes` calls, is not exhaustively audited.
Resident memory limits are sampled rather than hard caps, so short-lived peaks
can be missed. The live combined receipt records these limitations. Native
Unicorn CTest tasks request a 3-GiB hard working-set cap in instrumented test
cases and sample the process tree, reporting observed breaches after CTest
exits. Other descendants may not have that cap, and descendant exits are not
exhaustively accounted for. Build dependencies run outside the sampler.
Untrusted workloads still require isolation.
Use a non-packaged PowerShell 7 (MSI or ZIP install) as the first `pwsh` on
`PATH`, including VS Code's: a Microsoft Store PowerShell process cannot be
assigned to the test Job, so tests that launch nested `pwsh` fail with
`AssignProcessToJobObject` access denied.

The task graph selects one Windows lane; retired non-Windows guest cases are
excluded from normal collection, including exact-node selections. Tier
expressions also exclude `requires_elf` and `retired_non_windows`; the Windows
lane excludes `host_linux`.

Every test suite uses the lower of two worker counts: the logical processors
(including SMT), and the measured per-worker memory estimates that fit in the
available physical memory measured when the run is planned or launched, after
a 512-MiB coordinator reserve. The estimates are checked in, with their source
receipts, percentile and per-backend distributions, in the
[measurement manifest](../Qiling/tests/manifests/measurements.json), built by
[measurements.py](../Qiling/tests/tools/measurements.py): heavy workers reserve
the larger backend p99 of heavy-node peaks (worker plus descendants) rounded up
to 512 MiB (currently 2 GiB); fast workers reserve the lower of 512 MiB and the
measured fast p99 (currently 512 MiB); native CTest reserves its largest sampled
process peak once (× 1.25, rounded up to 512 MiB and capped at the 3.5-GiB
limit; currently 3.5 GiB) and, per further slot, the largest tree peak beyond
that process divided by min(parallelism, tests) − 1, × 1.25, rounded up to
512 MiB (currently 512 MiB).
Unmeasured fixture preflight checks still reserve 3.5 GiB each. There is no
fixed worker cap or extra system reserve; an explicit positive `-WorkerBudget`
(lane `--heavy-workers`) can only narrow the result. The controller records the
measured inputs, estimates and decision in its plan, then passes them and the
resolved process-tree limit to the lane, which records them in
`worker-allocation.json`. The estimates only size worker counts: the sampled
hard guards remain 3.5 GiB per process and the measured available physical
memory for the combined process tree, and exceeding either stops the run.
Certification workloads run exclusively; there are no automatic retries.
Deep and Certification heavy phases run in ordered waves of 50 nodes per heavy
worker (at least 100 nodes), each a fresh pytest-xdist invocation with the same
heavy workers, so retained worker memory cannot accumulate across the whole
heavy selection. A failed wave stops later waves; their nodes are reported as
not executed. Heavy nodes run longest first using the manifest's measured
seconds; unmeasured nodes follow in collection order. Known large-memory nodes
(a measured peak of at least 3 GiB) are dealt round-robin into different waves.
Smoke uses the Smoke manifest's measured seconds. In Smoke's overlapped phases,
heavy workers (at most one per selected heavy node) keep their estimates and
fast work gets the remaining logical processors and memory.
Tier tasks do not build or acquire fixtures. Preserve canonical fixture inputs
and use private worker/node copies.

Qiling supports Windows PE and Windows shellcode on x86, x64 and ARM64, plus
bounded opt-in ARM64EC hybrid PE execution; Windows ARM32 is unsupported.
Existing ARM64X evidence uses an ARM64-header hybrid image, not marker-machine
ARM64EC/ARM64X execution.

Windows x86/x86-64 PE tests also need privately prepared sample and runtime
fixtures. Malware and anti-analysis sample tests have been removed, but the
rootfs fork still contains encrypted malware archives; do not extract or execute
them on a shared machine. Focused C and C++ hello tests passed for both x86
and x64 on Release and Debug with a temporary verified runtime fixture; this
does not establish complete x86 or x64 coverage. See
the [PE fixture setup](../README.md#windows-x86-and-x86-64-pe-fixtures).

### Phase Temp Directories

Each lane phase keeps its pytest basetemp and per-phase `TEMP`/`TMP` under the
git-ignored `build/qlp/qlp-*` directories in the workspace, with
`<phase-root>/t` as `TEMP`. They avoid `%TEMP%` because Windows Storage Sense
deletes files older than seven days, by modification time, from it during a
run, and fixture copies keep their old modification times. Store Python also
redirects new folders under `%LOCALAPPDATA%` to a private package location that
native tools cannot see.

A passing lane removes its phase roots unless a phase's own supervision kept a
live observation-only native helper such as VCTIP. That root gets a
`retained.json` owner record, and the next lane reclaims it once every recorded
member, matched by PID and creation ticks, has exited. A failed lane keeps all
of its phase roots as evidence. `Clean/Qiling/Test Evidence` removes them along
with their run root, listing each root's age and size. It keeps any root with a
live retained member and never touches roots that no cleaned run recorded.

### Final Local Acceptance

The final acceptance root, `build/test-runs/acceptance/20261118-main-27`, is a
local ignored artifact. Every gate passed against an unchanged, frozen source
fence of 10,140 files. Runs used explicit unisolated opt-in, partial
native-descendant accounting, sampled memory limits and automatic
resource-fitted workers on a host with 32 logical CPUs and 64 GB of RAM (about
44–47 GB available at launch). The environment was a Python 3.13 venv with
pytest 8.4.2, pytest-xdist 3.8.0 and psutil 7.2.2, and a non-packaged
PowerShell 7 first on `PATH`.

Two collections per backend produced the same ordered 4,773 unique nodes on
Release and Debug: 3,119 in Smoke, 4,743 in Deep and 4,773 in Certification.
Certification adds 30 nodes to Deep: 24 ARM64EC exception-matrix nodes that
declare 36 compound workload rows per backend, plus six C++ build/setup
certification nodes in `tests/test_windows_arm64_cpp.py`
(`TestCppBuild::test_build_matrix`,
`TestCppBuild::test_cpp_mode_rejects_a_single_linkage_override` and four
`TestCppSetup` nodes). The historical 1,564-ID inventory includes five
explicitly removed sample tests.

| Gate | Release | Debug |
| --- | --- | --- |
| Smoke, three consecutive runs | 162.72, 159.31, 158.33 s | 161.39, 162.46, 158.79 s |
| Deep | 2,671.43 s; 20 heavy workers; peak about 34.8 GB | 2,676.33 s; 21 heavy workers; peak about 35.1 GB |
| Certification | 4,433.40 s; 21 heavy workers; peak about 36.9 GB | 4,516.05 s; 21 heavy workers; peak about 34.3 GB |

Each Smoke run selected 3,119 nodes, each Deep run 4,743 and each
Certification run 4,773. All passed except the two expected
`tests/test_struct.py::test_wchar[windows]` and
`tests/test_struct.py::test_wchar_array[windows]` xfails, which receipts record
as skipped. Certification executed all 36 compound rows per backend (72 in
total). Smoke's allocation fitted 32 fast or 20 heavy workers; its overlapped
phases ran one heavy and 31 fast workers, with sampled combined tree peaks of
about 9.6–9.9 GB across the six runs. Every Smoke run stayed within its
300-second bound; Deep and Certification have a 21,600-second whole-run bound.
Peaks are sampled process-tree resident memory in decimal GB. There were no
retries. Receipt audits found every
selected node exactly once, with no missing or duplicate nodes, no failures and
no undeclared child exits; the controller enforces declared child exits through
`expected_child_exit_codes`. Strict build-provenance validation still requires
the recorded SDK inputs.

For comparison, an earlier accepted Deep run under the former two-heavy-worker
contract took about 11,100 seconds on Release and 11,736 seconds on Debug.

Through the editor aggregate, `Test/Unicorn/Native/Release` passed all 12 CTest
tests in 8.59 seconds and recorded its resource-fitted allocation in
`native.json`. Earlier, all 171 listed Unicorn native cases passed individually
on each backend under a 3-GiB working-set cap, including the large-memory case
that commits over 5 GiB.

With a non-packaged PowerShell 7 (the official `win-x64.zip`) first on VS
Code's `PATH`, a `Test/All/Smoke/Release/AllowUnisolated` run through the VS
Code task API passed. Unicorn native CTest passed 12 tests in 9.50 seconds, the
Unicorn Python task passed, and Qiling Smoke passed 3,119 nodes (3,117 plus the
two wchar xfails) in 139.48 seconds, each node exactly once. Earlier attempts
under the Microsoft Store `pwsh` app alias failed 88
`tests/test_pytest_workspace.py` nodes that launch nested `pwsh` with
`PermissionError: [WinError 5]` from `AssignProcessToJobObject`, and the
controller rejected the incomplete lane receipts.

## Package Ownership and Reading Guide

**A test belongs to the package containing its test source, not every library
it happens to execute.** A Qiling integration test uses Unicorn underneath,
but it is still a **Qiling test**, not part of Unicorn's test count. Likewise,
Unicorn's Python, Rust, Go and Java binding tests all belong to **Unicorn**.

| Test owner | Responsibility under test | Typical input and expected result | Catalog |
| --- | --- | --- | --- |
| **Unicorn** | CPU engine and language bindings | Machine-code bytes produce exact register/memory results, callbacks or engine errors | [Unicorn test categories](#unicorn-test-categories) |
| **Qiling** | Windows PE loader, OS services, ABI, runtime libraries and guest workflows | A Windows PE or shellcode workload uses the emulated environment and produces the expected behavior | [Qiling test categories](#qiling-test-categories) |
| **Arm64Emu workspace** | Selection and orchestration of the two packages' tests | Editor tasks select suites and host backends; they do not create a third CPU/OS test implementation | [Workspace selections and results](#workspace-test-selections-and-results) |

Within each package, every category keeps its **purpose, tested features,
count, execution method, limitations and linked examples together**. Class
tables subdivide that category; their rows are not additional categories to
add to its total.

Read counts according to their units:

- **Executable:** one runner registration, which can contain many cases.
- **Case/method:** one registered test; it can contain many assertions and subtests.
- **Workload execution:** one guest run. Parameter loops can produce several runs from one case.
- **Source file/driver:** inventory only; it may contain many cases or none.

"Unit", "integration", "regression" and "negative" describe how or why a
test works, not disjoint inventories. For example, a real-emulation regression
test can also check rejection of invalid memory access. The package catalogs
below organize the actual suites rather than inventing additive totals for
these overlapping labels.

## Unicorn Test Categories

**Owner of every test in this section: Unicorn.** These tests can run the
Unicorn engine directly without Qiling. They do not test PE loading,
Windows registry behavior or C++ CRT startup. CPU architecture tests do not
imply support for a corresponding Qiling guest OS.

### U1. Unicorn Native CPU and Engine Tests

**Count:** 171 C cases in 12 CTest executables, with matching registrations in
the current private Release and Debug builds. **Runner:** CTest launches executables;
Acutest selects and evaluates their individual `TEST_LIST` cases.

**Purpose:** establish that the engine executes instructions and honors its
public memory, register, hook and execution-control APIs. A typical case opens
an engine, selects a CPU model, maps memory, writes a few instructions, sets
registers, executes, and checks exact values or error codes. This isolates CPU
and engine defects from any guest operating system or executable loader.

The [CMake test registration](../Unicorn/CMakeLists.txt#L1503) builds samples
as well as unit-test executables, but registers only the latter with CTest.
The shared [../Unicorn/tests/unit/unicorn_test.h](../Unicorn/tests/unit/unicorn_test.h)
provides `OK` and `uc_assert_err` helpers and endian conversions.

| Unicorn suite | Cases | Purpose | Features checked | Example |
| --- | ---: | --- | --- | --- |
| x86 | 54 | Protect x86 execution and engine integration | 16/32/64-bit modes, flags, segmentation, x87/FXSAVE, syscall hooks, MMIO, self-modifying code, nested emulation, MMU/TLB | [test_x86_smc_xor](../Unicorn/tests/unit/test_x86.c#L615) |
| ARM | 30 | Protect ARM/Thumb and architectural state transitions | Endianness, privilege changes, Cortex-M state, exception return, coprocessor registers, saved contexts and memory hooks | [test_arm_thumb_sub](../Unicorn/tests/unit/test_arm.c#L37) |
| ARM64 | 15 | Verify AArch64 execution and engine bookkeeping | Stop addresses/counts, code patching, translation invalidation, system registers, hooks, PC synchronization, MMU and memory protection | [test_arm64_until](../Unicorn/tests/unit/test_arm64.c#L19) |
| RISC-V | 21 | Protect RV32/RV64 execution and register behavior | PC updates, floating-point registers, ECALL, MMIO, code patching, MMU and privilege behavior | [test_riscv64_ecall](../Unicorn/tests/unit/test_riscv.c#L442) |
| MIPS | 10 | Prevent branch/delay-slot and decoding regressions | Endianness, stopping in delay slots, MIPS16, floating-point registers and crash reproducers | [test_mips_stop_at_delay_slot](../Unicorn/tests/unit/test_mips.c#L78) |
| PowerPC | 5 | Verify selected instruction and special-register behavior | Integer/FP arithmetic, system-call instruction, condition registers and special registers | [test_ppc32_fadd](../Unicorn/tests/unit/test_ppc.c#L38) |
| M68K | 2 | Verify status-register semantics | Status-register writes and condition flags | [test_move_to_sr](../Unicorn/tests/unit/test_m68k.c#L16) |
| SPARC | 1 | Protect virtual-memory access behavior | Virtual reads | [test_virtual_read](../Unicorn/tests/unit/test_sparc.c#L6) |
| S390X | 1 | Check a basic execution path | Register-load instruction results | [test_s390x_lr](../Unicorn/tests/unit/test_s390x.c#L14) |
| TriCore | **0** | Placeholder, not active case coverage | No assertions registered | [Empty TEST_LIST](../Unicorn/tests/unit/test_tricore.c#L6) |
| Shared memory API | 19 | Protect engine memory-management contracts | Map/unmap, protection, MMIO splitting, large/wrapping addresses, snapshots and virtual/physical access | [test_snapshot](../Unicorn/tests/unit/test_mem.c#L376) |
| Engine controls | 13 | Verify configurable execution behavior | Mode/page-size queries, exit addresses, translation-cache controls, TLB clearing, stop/IP behavior and no-execute handling | [test_uc_ctl_exits](../Unicorn/tests/unit/test_ctl.c#L92) |
| **Total** | **171** | | | |

**Cache meaning in this Unicorn category:** translation-block and TLB caches
belong to the CPU engine. For example,
[test_arm64_code_patching_count](../Unicorn/tests/unit/test_arm64.c#L89) changes
an instruction and invalidates its cached translation. This is not Qiling's
disk cache for loaded DLL images.

**Execution:** the workspace's `Test/Unicorn/Native/Release` and `Debug` tasks select
this category. CTest runs min(logical processors, registered tests, 1 + the
measured per-slot estimates that fit in available physical memory after the
coordinator reserve and the largest-process reserve) executables in parallel,
with a 120-second limit per executable; the `native.json` receipt records the
measured inputs, test count, estimates, parallelism and tree limit. Unicorn's [native CI workflow](../Unicorn/.github/workflows/build-uc2.yml#L1)
also invokes CTest across host/compiler configurations. `--list` enumerates
cases without executing them.

**Limit:** these are targeted checks, not exhaustive ISA conformance. A test
name alone is not coverage evidence: [test_arm64_v8_pac](../Unicorn/tests/unit/test_arm64.c#L120)
executes **CASAL on MAX**, not pointer authentication on A72. CPU syscall
instruction tests verify instruction/hook behavior, not a whole OS syscall
implementation.

### U2. Unicorn Legacy Regression Reproducers

**Owner:** Unicorn. **Inventory:** 35 C files and 70 Python files. The Python
files contain 46 unittest methods across 28 files; other files are standalone
reproducers or helpers, so 105 files does not mean 105 registered test cases.

**Purpose:** keep previously reported engine and binding bugs from returning.
These tend to preserve the particular instruction sequence, hook interaction
or memory layout that triggered the original defect, rather than organize
coverage around every instruction in an architecture.

**Features checked:** crashes and hangs, incorrect PC/flags, invalid memory
access, callback exception propagation, stop/restart behavior, self-modifying
code and reference-lifetime leaks. For example,
[TestExceptionInHook](../Unicorn/tests/regress/hook_raises_exception.py#L22)
checks that an exception raised in a Python callback propagates correctly.

**Execution and limits:** C reproducers have a separate
[Makefile](../Unicorn/tests/regress/Makefile#L1); Python unittest-based cases
use the [regression harness](../Unicorn/tests/regress/regress.py#L1).
Unicorn's [wheel CI](../Unicorn/.github/workflows/build-wheels-publish.yml#L1)
discovers legacy Python regressions. This directory is not automatically part
of the local 12-executable CTest selection. The workspace's
`Test/Unicorn/Python/Release` and `Debug` tasks run the strict
`memmap.MemMap` and `hook_raises_exception` selections (7 tests); standalone
reproducer success criteria can differ from assertion-based unit tests.

### U3. Unicorn Language-Binding Tests and Examples

**Owner:** Unicorn, including its Python binding. **Purpose:** verify that a
language wrapper exposes the engine correctly: arguments and return values
cross the native boundary, registers and buffers retain their values, and
callbacks and object lifetimes behave correctly. These can repeat native C
scenarios because a correct C engine can still have a broken binding.

| Unicorn binding | Count | Purpose and features checked | Example and execution caveat |
| --- | --- | --- | --- |
| Python | 35 test-prefixed functions in 15 files | Demonstrate and exercise register access, memory, architecture modes and hooks through Python | [test_arm64](../Unicorn/bindings/python/tests/test_arm64.py#L29). Many functions print results and catch errors instead of asserting them; do not equate these examples with the strict C cases. |
| Rust | 106 declared tests in 9 modules | Check the Rust engine wrapper using architecture execution, register, memory and control-API scenarios | [test_arm64_until](../Unicorn/bindings/rust/unicorn-engine/src/tests/arm64.rs#L6). [Feature selection](../Unicorn/bindings/rust/unicorn-engine/src/tests/mod.rs#L1) controls which modules compile; [Rust CI](../Unicorn/.github/workflows/Crate-publishing.yml#L1) invokes Cargo tests. |
| Go | 11 tests in 3 files | Protect Go context, common memory/API and x86 wrapper behavior | [TestContext](../Unicorn/bindings/go/unicorn/context_test.go#L7); a separate Go test suite, not CTest cases. |
| Java | 74 test methods in 6 classes | Verify functionality, callbacks, memory, registers, regressions and captured sample output | [TestSamples.testArm](../Unicorn/bindings/java/src/test/java/tests/TestSamples.java#L33); JUnit assumptions can skip unavailable architectures. |
| Ruby | 1 standalone script | Ensure a registered callback survives while the engine needs it and is collectible afterward | [Callback lifetime check](../Unicorn/bindings/ruby/test_hook_gc.rb#L52); exits nonzero on the lifetime regression. |

The following class/module breakdown stays within this binding category.
These counts are **source declarations**, not claims that the binding suites
were executed locally; none are added to the 170 native C cases.

| Unicorn binding / subgroup | Cases | Features exercised by the subgroup | Representative case |
| --- | ---: | --- | --- |
| Rust / ARM | 28 | ARM/Thumb instructions and architectural state through the Rust wrapper | [test_arm_nop](../Unicorn/bindings/rust/unicorn-engine/src/tests/arm.rs#L5) |
| Rust / ARM64 | 14 | AArch64 registers, execution limits and engine integration | [test_arm64_until](../Unicorn/bindings/rust/unicorn-engine/src/tests/arm64.rs#L6) |
| Rust / Controls | 13 | Engine control queries and execution settings | [test_uc_ctl_mode](../Unicorn/bindings/rust/unicorn-engine/src/tests/ctl.rs#L9) |
| Rust / Memory | 14 | Memory mapping and engine memory operations | [test_map_correct](../Unicorn/bindings/rust/unicorn-engine/src/tests/mem.rs#L6) |
| Rust / M68K | 2 | Status-register semantics | [test_move_to_sr](../Unicorn/bindings/rust/unicorn-engine/src/tests/m68k.rs#L6) |
| Rust / MIPS | 8 | Selected MIPS instructions and execution behavior | [test_mips_el_ori](../Unicorn/bindings/rust/unicorn-engine/src/tests/mips.rs#L25) |
| Rust / PowerPC | 5 | Arithmetic and architectural registers | [test_ppc32_add](../Unicorn/bindings/rust/unicorn-engine/src/tests/ppc.rs#L6) |
| Rust / RISC-V | 21 | RV32/RV64 instructions, registers and engine behavior | [test_riscv32_nop](../Unicorn/bindings/rust/unicorn-engine/src/tests/riscv.rs#L6) |
| Rust / S390X | 1 | Register-load instruction | [test_s390x_lr](../Unicorn/bindings/rust/unicorn-engine/src/tests/s390x.rs#L6) |
| Go / Context | 1 | Saving/restoring an engine context | [TestContext](../Unicorn/bindings/go/unicorn/context_test.go#L7) |
| Go / Common API | 4 | Shared engine and memory API behavior | [TestMemUnmap](../Unicorn/bindings/go/unicorn/unicorn_test.go#L7) |
| Go / x86 | 6 | x86 execution and register access | [TestX86](../Unicorn/bindings/go/unicorn/x86_test.go#L29) |
| Java / FunctionalityTests | 5 | General binding functionality and engine queries | [testStatics](../Unicorn/bindings/java/src/test/java/tests/FunctionalityTests.java#L17) |
| Java / HookTests | 3 | Callback registration and invocation | [testEdgeHook](../Unicorn/bindings/java/src/test/java/tests/HookTests.java#L24) |
| Java / MemTests | 4 | Mapping and memory-region API results | [testMemRegions](../Unicorn/bindings/java/src/test/java/tests/MemTests.java#L22) |
| Java / RegressionTests | 4 | Prior binding defects, including vector-register access | [testARM64VReg](../Unicorn/bindings/java/src/test/java/tests/RegressionTests.java#L17) |
| Java / RegTests | 6 | Register value conversion, including nonstandard-width values | [testX86ReadFloat80](../Unicorn/bindings/java/src/test/java/tests/RegTests.java#L20) |
| Java / TestSamples | 52 | Captured sample output compared with expected results | [testArm](../Unicorn/bindings/java/src/test/java/tests/TestSamples.java#L33) |

### U4. Unicorn Fuzzing

**Owner:** Unicorn. **Count:** 13 architecture/mode drivers, not 13 fixed
test inputs. **Purpose:** find crashes and robustness bugs using generated
instruction streams that were not anticipated by hand-written tests.

**Features exercised:** decoding, translation, execution, memory access and
error handling under unusual byte sequences. The driver configurations cover
ARM/Thumb and endian variants, ARM64 endian variants, M68K, MIPS endian
variants, SPARC, x86 16/32/64-bit modes and S390X. The
[ARM64 fuzz entry point](../Unicorn/tests/fuzz/fuzz_emu_arm64_arm.c#L12) maps
input bytes as code, runs at most 4096 instructions and closes the engine.

**Execution and limits:** these are separate fuzz drivers, documented by
[their build rules](../Unicorn/tests/fuzz/Makefile#L1), not the ordinary CTest
cases. The corpus and mutation campaign determine how many inputs run. Not
crashing does not prove that every generated instruction produced the correct
architectural result; semantic unit tests serve that different purpose.

### U5. Unicorn Performance Benchmark

**Owner:** Unicorn. **Inventory:** one copy-on-write benchmark directory.
**Purpose:** measure execution and memory/context snapshot cost, rather than
certify correctness with a fixed expected program result.

**Features measured:** repeated emulation, guest-memory writes and saved
contexts, with timing distributions. The
[benchmark main](../Unicorn/tests/benchmarks/cow/benchmark.c#L137) performs 200
iterations and prints statistics.

**Execution and limits:** this standalone benchmark is outside the local
CTest selection. A timing result is not a correctness assertion: 200 iterations
are not 200 test cases or proof of full copy-on-write correctness.

## Qiling Test Categories

**Owner of every test in this section: Qiling.** Many use Unicorn to execute
guest code, but their purpose is to validate Qiling's loader, OS, ABI or user
workflow. They may use real binaries/root filesystems, synthetic PE metadata,
small machine-code probes, mocked external services, or host build tools.

**Historical inventory:** 482 distinct unittest case IDs across 38 test-named modules;
33 unique cases were marked skipped in the inspected Windows environment.
The historical total included now-retired non-Windows categories, which are
not listed below. Historical counts do not represent current selection.

Discovery produces 608 entries if imported cases are counted twice: the
POSIX aggregator re-imports 65 cases and the performance module 61. Finding a
case is not running it: setup may need unavailable guest fixtures or optional
tools. The categories below state what their tests intend to establish,
separately from the retained passing results at the end.

### Q1. Qiling Windows ARM64 Foundations

**Owner:** Qiling. **Count:** 106 cases in
[the foundation module](../Qiling/tests/test_windows_arm64.py#L1).
**Purpose:** establish the loader and Windows ABI/process contracts needed
before a native ARM64 C program can run reliably. Unlike Unicorn instruction
tests, these ask whether Qiling builds the correct environment around the CPU.

**How it is tested:** synthetic images and missing/invalid inputs isolate
rejection rules; real emulator probes check registers and aligned memory;
fixture and collector tests check files, dependency closure and metadata.
Several cases deliberately protect shared x86/x64 behavior too.

| Qiling test class | Cases | Purpose | Features checked and linked example |
| --- | ---: | --- | --- |
| WindowsArm64FixtureTests | 8 | Reject incompatible or malformed PE inputs | Machine/native-view and metadata checks; [test_rejects_wrong_machine](../Qiling/tests/test_windows_arm64.py#L100) |
| WindowsArm64StateTests | 3 | Preserve architectural state across Windows thread operations | TEB/thread setup, scalar/SIMD save/restore; [test_suspend_resume_preserves_arm64_scalar_and_simd_registers](../Qiling/tests/test_windows_arm64.py#L321) |
| WindowsArm64ModulePathTests | 3 | Expose the correct guest module identity without extra dependencies | Guest paths, truncation, bounded preloads; [test_static_arm64_sample_does_not_force_preload_clr_or_ucrt](../Qiling/tests/test_windows_arm64.py#L390) |
| WindowsArm64LoaderTests | 17 | Load and bind images correctly or fail with useful context | Imports, forwarded names/ordinals/API sets, cycles, relocations and IAT; [off-preferred-base relocation test](../Qiling/tests/test_windows_arm64.py#L856) |
| WindowsPeCacheRegressionTests | 2 | Keep shared cached images separate from mutable process state | Export descriptors and private reconstruction; [test_warm_cache_rebuilds_process_data_without_mutating_payload](../Qiling/tests/test_windows_arm64.py#L1021) |
| WindowsPeEntryFrameTests | 4 | Enter programs with the correct architecture-specific stack frame | x64 entry alignment, return policies and unaffected other paths; [test_x8664_exe_frame_is_independent_of_dependency_outcome](../Qiling/tests/test_windows_arm64.py#L1163) |
| WindowsStateRegressionTests | 5 | Protect existing process state and termination semantics | x86/x64 TEB layouts and masked exit codes; [test_exit_process_records_guest_status_and_stops_emulation](../Qiling/tests/test_windows_arm64.py#L1274) |
| WindowsArm64MetadataTests | 9 | Interpret valid unwind metadata and reject invalid records | Function-table stride/ranges, packed flags and xdata validation; [test_rejects_truncated_arm64_xdata_header](../Qiling/tests/test_windows_arm64.py#L1478) |
| WindowsHeapAlignmentTests | 6 | Supply memory that satisfies the Windows ABI | Alignment after odd allocations, atomics, reuse, bounds and snapshots; [aligned atomic target test](../Qiling/tests/test_windows_arm64.py#L1611) |
| WindowsArm64AbiTests | 8 | Marshal guest calls and returns correctly | X0-X7 arguments, stack slots, value widths and LR; [test_stack_arguments_start_at_sp_without_shadow_space](../Qiling/tests/test_windows_arm64.py#L1723) |
| WindowsSelectorTests | 3 | Choose the correct ABI without changing other architectures | ARM64, x86 cdecl/stdcall and x64 convention selection; [test_x86_selector_preserves_cdecl_and_stdcall_distinction](../Qiling/tests/test_windows_arm64.py#L1797) |
| WindowsCollectorTests | 38 | Build and verify a usable, minimal Windows fixture | DLL/hive copying, hashes, imports/forwarders, overwrite rules and source-independent verification; [test_main_verify_only_uses_existing_rootfs_without_source_inputs](../Qiling/tests/test_windows_arm64.py#L2791) |
| **Total** | **106** | | |

**Historical selection:** the static-C task added **7** `QLWinSingleTestHelperTests` and **2**
real acceptance methods from [../Qiling/tests/test_pe.py](../Qiling/tests/test_pe.py),
giving **115 cases**. Representative methods are
[test_validate_subprocess_rejects_timeout](../Qiling/tests/test_pe.py#L555)
and [test_pe_win_arm64_hello_static](../Qiling/tests/test_pe.py#L717), now
parametrized as `[uncached]` and `[cold-warm-cache]`.

Those nine extra cases are owned by Qiling's shared PE module and counted in
Q4's source inventory, not twice in the 482 total. **Limit:** the static-C
acceptance proves selected native startup/output/exit paths; the 106-case
foundation module alone is not proof of arbitrary Windows applications.

### Q2. Qiling Windows ARM64 Dynamic C Runtime

**Owner:** Qiling. **Count and runner:** 50 unittest cases in
[the dynamic-CRT module](../Qiling/tests/test_windows_arm64_dynamic_crt.py#L1),
selected by `Test/Qiling/Windows ARM64 C MD/Release` or `Debug`.

**Purpose:** show that a native C executable linked with `/MD` can use real
Windows runtime DLLs, rather than merely reproduce output in Python. The
tests also protect the earlier static `/MT` build and fixture.

**How it is tested:** host-tool build/setup checks and synthetic policy tests
lead into real guest execution. Required CRT initializers must return success;
timeouts and premature stops cannot count as success. Actual-owner dispatch,
typed call observers and warm-cache relocation are tested independently.

| Qiling test class | Cases | Purpose | Features checked and linked example |
| --- | ---: | --- | --- |
| ChpeVersionTests | 4 | Decode complete supported native-view metadata | Version layouts, truncated/unknown headers and bounds; [test_supported_versions_decode_their_complete_headers](../Qiling/tests/test_windows_arm64_dynamic_crt.py#L204) |
| DynamicBuildTests | 2 | Keep guest build identities separate | `/MD` output isolation and unchanged `/MT` defaults; [test_linkage](../Qiling/tests/test_windows_arm64_dynamic_crt.py#L260) |
| DynamicWorkflowTests | 2 | Keep editor/CLI execution aligned with acceptance | Task/profile inputs and ordinary CLI; [test_normal_qltool_run_uses_the_native_profile](../Qiling/tests/test_windows_arm64_dynamic_crt.py#L319) |
| NativeCrtPolicyTests | 17 | Execute only the intended native runtime code | Actual module ownership, opt-in boundaries, overrides, return observers and per-process cache policy; [test_api_observers_surround_real_native_execution](../Qiling/tests/test_windows_arm64_dynamic_crt.py#L379) |
| NativeCrtInitializationTests | 6 | Distinguish successful DLL startup from errors | Initializer return, timeout/early-stop rejection and TEB last-error state; [test_timeout_cannot_count_as_success](../Qiling/tests/test_windows_arm64_dynamic_crt.py#L677) |
| UcrtApiSetTests | 7 | Resolve runtime dependencies to the correct real host | CRT API-set names, exports and nested/cyclic forwarders; [test_collector_follows_required_nested_api_set_forwarders](../Qiling/tests/test_windows_arm64_dynamic_crt.py#L758) |
| DynamicFixtureTests | 3 | Make dependency overrides private and verifiable | Canonical names, architecture checks, verification without source directories; [test_override_is_private_canonical_and_source_independent](../Qiling/tests/test_windows_arm64_dynamic_crt.py#L841) |
| DynamicSetupTests | 4 | Prevent setup from corrupting other fixtures | Destination overlap/junction guards, hashes and runtime pin; [test_static_alias](../Qiling/tests/test_windows_arm64_dynamic_crt.py#L1008) |
| DynamicAcceptanceTests | 2 | Prove the selected real C application works | Native formatting/startup/exit, uncached and cold/warm runs; [test_cold_and_warm_native_crt](../Qiling/tests/test_windows_arm64_dynamic_crt.py#L1044) |
| WarmCrtRelocationTests | 1 | Prevent a previously observed warm-IAT regression | Restored image base and unchanged cached payload; [test_warm_iat_uses_relocated_base_without_rewrite](../Qiling/tests/test_windows_arm64_dynamic_crt.py#L1070) |
| A72FeatureTests | 2 | Avoid claiming unavailable CPU features through Windows APIs | A72 LSE/RCpc reporting and unchanged other-architecture policy; [test_a72_never_advertises_lse_or_rcpc](../Qiling/tests/test_windows_arm64_dynamic_crt.py#L1130) |
| **Total** | **50** | | |

**Limit:** this is bounded dynamic-runtime coverage. Feature-reporting tests
check what Qiling tells a guest, not every instruction supported by Unicorn,
and a passing C sample is not broad CRT or C++ compatibility certification.

### Q3. Qiling Windows ARM64 C++ and Exceptions

**Owner:** Qiling, including tests that call real Windows unwind routines.
**Count:** 78 unittest cases: 58 in
[the general C++ module](../Qiling/tests/test_windows_arm64_cpp.py#L1) and 20 in
[the exception module](../Qiling/tests/test_windows_arm64_cpp_exceptions.py#L1).
**Runner:** `Test/Qiling/Windows ARM64 C++/Release` or `Debug` selects both modules.

**Purpose:** verify native C++ library/type/lifetime behavior and standard
`/EHsc` exception recovery with both static and dynamic CRT linkage. This is
application/runtime integration, not an implementation of C++ inside Unicorn.
The build, fixture and evidence tests exist to ensure the acceptance run really
uses the intended binaries, CPU, native code and assertions.

| Qiling test class | Cases | Purpose | Features checked and linked example |
| --- | ---: | --- | --- |
| CppEvidenceTests | 5 | Ensure the harness observes genuine native execution | Real decoded non-control instructions, full Python-hook audit, pinned private dispatcher identity; [test_branches_and_hints_do_not_count_as_native_computation](../Qiling/tests/test_windows_arm64_cpp.py#L169) |
| CppCacheIsolationTests | 2 | Keep writable test state and recorded results isolated | Selected registry overlay removal, exclusive result creation and identity validation; [test_result_recorder_preserves_identity_and_rejects_duplicates](../Qiling/tests/test_windows_arm64_cpp.py#L259) |
| CppCoreAcceptanceTests | 3 | Prove native core C++ behavior for both linkages | Output, allocation, RTTI/cross-casts, virtual dispatch, lifetimes and actual DLL closure; [test_core_matrix](../Qiling/tests/test_windows_arm64_cpp.py#L284) |
| CppWorkflowTests | 2 | Make the usable workflows match the tested contract | Exact task dependencies, selectors, profile/backend paths and real CLI runs; [test_tasks_keep_both_linkages_and_all_workload_choices](../Qiling/tests/test_windows_arm64_cpp.py#L317) |
| CppBuildTests | 2 | Produce distinct reproducible guest build identities | Eight builds, linkage/optimization flags, PE imports and artifact hashes; [test_build_matrix](../Qiling/tests/test_windows_arm64_cpp.py#L388) |
| CppCollectorTests | 5 | Avoid loading another workload's dependencies | Per-sample requirements, union closure, source-independent verification and legacy API compatibility; [test_union_keeps_static_and_dynamic_requirements_separate](../Qiling/tests/test_windows_arm64_cpp.py#L517) |
| CppSetupTests | 3 | Verify all samples without overwriting existing C fixtures | Eight identities, current output hashes and protected roots; [test_cpp_setup_rejects_both_existing_c_roots_before_writes](../Qiling/tests/test_windows_arm64_cpp.py#L660) |
| CppNativePolicyTests | 35 | Bound native delegation and preserve other Windows behavior | Actual-owner runtime/unwind/pointer/SList/memset targets, rejection rules, overrides, cache isolation and legacy x64 fallback; [native memset audit/fill test](../Qiling/tests/test_windows_arm64_cpp.py#L1039) |
| NativeArm64UnwindTests | 3 | Test real native unwinding separately from whole applications | SDK context layout, packed/full-xdata frames, saved GPR/SIMD state and default-off rejection; [native frame-restoration test](../Qiling/tests/test_windows_arm64_cpp_exceptions.py#L200) |
| NtContinueBoundaryTests | 15 | Restore a guest context without an ordinary API return clobbering it | Register masks, X18 preservation, aliases, rollback, missing targets and observer cleanup; [test_groups](../Qiling/tests/test_windows_arm64_cpp_exceptions.py#L423) |
| CppExceptionAcceptanceTests | 1 | Prove compiler-generated exception semantics across four builds | Typed/nested catches, mismatch rejection, cross-frame unwind, rethrow identity, RAII and constructor-failure cleanup; [four-identity exception test](../Qiling/tests/test_windows_arm64_cpp_exceptions.py#L820) |
| CppCacheMatrixTests | 1 | Prove warm execution does not inherit a prior process's initialized state | Sixteen cold/warm runs with exact cache operations, native behavior and no warm rewrite; [test_cache_matrix](../Qiling/tests/test_windows_arm64_cpp_exceptions.py#L838) |
| **Total** | **77** | | |

These acceptance tests require more than a success message. They check actual
native instructions, precise constructor/destructor events, native throw,
handler, dispatcher and unwind roles, no Python CRT-hook invocation throughout
the audited execution, successful required DLL initialization, normal `main`
return, and observed process exit. The exception workload records **43 ordered
events** and checks payloads, rethrow identity and incomplete-construction
cleanup; see [../Qiling/examples/src/windows/except/TestCppEx.cpp](../Qiling/examples/src/windows/except/TestCppEx.cpp).

#### Qiling C++ execution isolation and DLL cache checks

Windows acceptance uses [QLWinSingleTest](../Qiling/tests/support/windows_pe.py#L197) to
execute cases in child processes and reject direct-child crashes, exceptions
and timeouts. This does not establish descendant ownership; the live
controller remains blocked. The framework also tests the process wrapper.

The cache under test here is **Qiling's PE/DLL loading cache**, not Unicorn's
CPU translation/TLB cache. **Uncached** disables the DLL cache, **cold** starts
without cache files and creates them, and **warm** restores existing files in
a new process. Warm runs must not rewrite cache bytes or modification times.
Tests stage private per-identity root filesystems and reset only the selected
process's registry overlay, preserving the source DLLs and hives.

#### Qiling C++ workload count and configuration

| Guest workload | Guest optimization | Runtime linkages | Source |
| --- | --- | --- | --- |
| Hello World | `/Od` | `/MT`, `/MD` | [../Qiling/examples/src/windows/except/CppHelloWorld.cpp](../Qiling/examples/src/windows/except/CppHelloWorld.cpp) |
| Types and lifetimes | `/Od` | `/MT`, `/MD` | [../Qiling/examples/src/windows/except/TestCppTypes.cpp](../Qiling/examples/src/windows/except/TestCppTypes.cpp) |
| Exceptions and RAII | `/Od` | `/MT`, `/MD` | [../Qiling/examples/src/windows/except/TestCppEx.cpp](../Qiling/examples/src/windows/except/TestCppEx.cpp) |
| Exceptions and RAII | `/O2` | `/MT`, `/MD` | Same exception source and assertions |

The four rows produce **eight build identities**. Eight identities times
three cache modes times two host backends gives **48 official workload
records**, or **24 per backend**. These are not 48 extra unittest methods;
some methods loop over multiple identities or cache modes. Other helper tests
may perform additional guest executions without generating official records.

- **Release/Debug** selects the host Unicorn DLL.
- **`/MT` versus `/MD`** selects static versus dynamic guest CRT linkage.
- **`/Od` versus `/O2`** selects guest compiler optimization.
- Debug host testing does not imply guest `/MTd` or `/MDd`.
- The selected native Windows ARM64 workloads use Cortex-A72, not MAX.

**Limit:** a passing native frame probe does not prove full Windows unwind
conformance, and these selected C++ applications do not establish general STL,
software SEH, unhandled-exception parity, arbitrary application or ARM64EC
support. They do establish the particular semantic and isolation checks above.

### Q4. Qiling Shared Windows PE, x86/x64 and Harness Tests

**Owner:** Qiling. **Count:** 49 cases. **Purpose:** exercise the established
Windows loader/OS surface and its test infrastructure, including x86/x64
programs, rather than treat an ARM64-only change as sufficient compatibility
evidence. The shared PE module also contains the ARM64 C acceptance methods.

**How it is tested:** real PE binaries and shellcode exercise guest behavior;
small fake-process tests validate the runner's crash/timeout handling. Selected
cases use [QLWinSingleTest](../Qiling/tests/support/windows_pe.py#L197) child processes to
release engine resources and propagate failures reliably.

| Qiling component / class | Cases | Purpose | Features checked and linked example |
| --- | ---: | --- | --- |
| Shared PE / PETest | 23 | Protect executable loading and Windows application behavior | PE startup, imports, hooks, CLI arguments, TLS/FLS, clipboard and cache paths, including two ARM64 C acceptance methods; [test_pe_win_hello](../Qiling/tests/test_pe.py) |
| Shared PE / QLWinSingleTestHelperTests | 7 | Ensure a broken child run cannot be reported as a pass | Timeout, exit-code and exception handling; [test_validate_subprocess_rejects_timeout](../Qiling/tests/test_pe.py#L555) |
| PE system / PETest | 1 | Exercise Windows driver paths | Loading and executing the x64 driver example; [test_pe_win_x8664_driver](../Qiling/tests/test_pe_sys.py) |
| Windows shellcode / PEShellcodeTest | 4 | Test Windows execution without a normal PE entry path | Shellcode and pointer-access behavior; [test_windows_shellcode](../Qiling/tests/test_peshellcode.py#L67) |
| x86 C++ / CppTests_x86 | 2 | Protect basic 32-bit C++ workflows | Hello World and C++ type behavior; [test_cpp_helloworld](../Qiling/tests/test_windows_cpp_x86.py#L42) |
| x64 C++ / CppTests_x8664 | 6 | Protect existing 64-bit runtime and exception behavior | Hello World, types, C++ exceptions, software SEH and filtered/unfiltered unhandled cases; [test_cpp_helloworld](../Qiling/tests/test_windows_cpp_x8664.py#L42) |
| Windows debugger / DebuggerTest | 1 | Verify the Windows guest debugger path | PE execution through the GDB integration; [test_pe_gdbdebug](../Qiling/tests/test_windows_debugger.py#L74) |
| **Total** | **44** | | |

**Limit:** the workspace's 28-case x64 parity selection is a subset assembled
from these and other Qiling modules, not this entire category. Some existing
x64 passes tolerate dependency-initialization bailouts; they are not proof that
every loaded DLL completes all startup behavior.

A scoped run of 17 x64 PE, driver and C++ nodes passed on both backends using
a private verified fixture. Release took 150.68 seconds and Debug 151.68
seconds. This is not the full parity selection or complete Deep acceptance.

### Historical non-Windows categories

The snapshot also counted non-Windows guest and analysis suites. They are
retired from normal Windows-only collection and are not current workflows.

### Q10. Qiling Structures, Paths, History and CPU-Model Contracts

**Owner:** Qiling. **Count:** 32 cases. **Purpose:** validate reusable
infrastructure that many guest environments rely on. Most checks are focused
data/contract tests, although some create an emulator to inspect real guest
memory. They are not a replacement for guest-program acceptance.

| Qiling suite / class | Cases | Purpose | Features checked and linked example |
| --- | ---: | --- | --- |
| StructTestLinux and StructTestWindows | 18 | Keep Python representations consistent with guest memory | Structure load/save, references, nested fields, volatile reads/writes and wchar layout; [shared test_load_from](../Qiling/tests/test_struct.py#L115) |
| TestPathUtils | 3 | Translate guest paths independently of host conventions | NT/POSIX path conversion; [test_convert_nt_to_posix](../Qiling/tests/test_pathutils.py#L37) |
| HistoryTest | 4 | Make execution-history queries reliable | Selection of executed mappings, including regex filtering; [test_get_regex_matching_exec_maps](../Qiling/tests/test_history.py#L54) |
| CpuModelsTest | 7 | Keep Qiling model enums synchronized with Unicorn's API constants | Name/value correspondence across CPU-model enums; [test_arm64_cpu_models](../Qiling/tests/test_cpu_models.py#L39) |
| **Total** | **32** | | |

**Counting and limits:** the two structure classes each inherit seven common
tests and two skipped wchar tests, giving 18 discovered cases from shared
definitions. CPU-model checks compare constants; they do **not** execute
instructions to prove advertised ISA features. Four structure wchar cases and
one path case were marked skipped in this inventory.

### Q11. Qiling Command-Line Interface

**Owner:** Qiling. **Count:** 8 cases. **Purpose:** check the user-facing
`qltool` entry points, including the installed command, rather than only the
Python embedding API. This catches argument-routing and installation problems
that a direct `Qiling(...)` test can miss.

| Qiling test class | Cases | Features checked and purpose | Example |
| --- | ---: | --- | --- |
| Qltool_Test | 5 | CLI invocation and execution arguments | [test_qltool_exec_args](../Qiling/tests/test_qltool.py#L126) |
| InstalledQltool_Test | 3 | Installed command/version and example integration | [test_qltool_version_and_examples](../Qiling/tests/test_qltool.py#L192) |

**Historical scope:** these CLI cases were distinct from Q3's two tests of the
C++ task graph and selected C++ CLI commands.

**Limit:** these cases cover selected commands and arguments, not every option
combination or guest format. Installed-command tests also require the package
to be installed in the environment used by the runner.

### Q13. Qiling Profiling and Demonstration Scripts

These are not additional correctness tests. The
[profiler](../Qiling/tests/tools/profile_qiling_tests.py) profiles one explicit
pytest node and returns its pytest exit status; the
[viewer](../Qiling/tests/tools/view_perf_results.py) opens its `.perf` output.
The [Windows stdio example](../Qiling/examples/crackme_x86_windows_instruction_count.py)
is a standalone demonstration. Current node counts are determined by
collection, not the historical inventory above.

## Workspace Test Selections and Results

This section describes **Arm64Emu orchestration**, not another test package.
Its rows select tests already cataloged above. The owner column identifies
which package contains those tests even when a task name omits the package.

The task definitions are in [../.vscode/tasks.json](../.vscode/tasks.json).

| Local task or selection | Owner | Purpose |
| --- | --- | --- |
| `Test/Unicorn/Native/{Release,Debug}` | Unicorn | Native CPU/engine CTest suites |
| `Test/Unicorn/Python/{Release,Debug}` | Unicorn | Binding memory and callback regressions |
| `Test/Qiling/{Smoke,Deep,Certification}/{Release,Debug}` | Qiling | Local tier on the selected backend; all three tiers passed at controller level on both backends (see [Final Local Acceptance](#final-local-acceptance)) |
| `Test/Qiling/Windows ARM64 {C MT,C MD,C++}/{Release,Debug}` | Qiling | Focused Deep domain; its nodes passed in the accepted Deep runs, but the focused task was not run separately |
| `Test/Qiling/Windows ARM64EC {Exceptions,Foundation,Runtime}/{Release,Debug}` | Qiling | Hybrid Deep domain; its nodes passed in the accepted Deep runs, but the focused task was not run separately |
| `Run/TSVC/<variant>/{Release,Debug}` | Qiling | Plain `qltool` emulation, no time bound. |
| `Test/Qiling/Windows TSVC/<variant\|All>/{Release,Debug}` | Qiling | Golden guest tests, unisolated, no time bound. |
| `Test/Qiling/Windows TSVC with Coverage/<variant\|All>/{Release,Debug}` | Qiling | C1/C2 coverage guest tests. |
| `Test/All/{Smoke,Deep,Certification}/{Release,Debug}` | Both packages | Unicorn tasks plus the selected Qiling tier; Smoke/Release is the default. A passing editor run of `Test/All/Smoke/Release/AllowUnisolated` requires a non-packaged PowerShell 7 on VS Code's `PATH` |

The [controller](../.vscode/run-qiling-tests.ps1) supports exact `-Node` and
`-Domain` selection and disables live execution by default. Explicit
unisolated execution retains the limitations described above.

### TSVC Phase 1 boundary

The [TSVC Phase 1 baseline](superpowers/tsvc-phase-1-baseline.md) records the
canonical 17-output build, both verified private fixtures, the exact
Release/Debug Smoke and Deep receipts, and the original and post-review
discovery attempts. The TSVC guest tests cover all eight variants and are
`explicit_only`: only the TSVC test tasks run them.

Certification hardware freshness was not selected because the real ARM64
three-run hardware manifest is absent. No hardware evidence, measurement, or
emulator defect label was synthesized. A native-fix plan or ARM64EC design
addendum needs runtime evidence that isolates a specific defect.

### Retained Verified Results and Their Limits

An earlier, pre-pytest-migration local acceptance run recorded the following on
**each** backend. These historical results do not certify the current source:

| Test owner / selection | Release | Debug |
| --- | --- | --- |
| **Qiling** / Windows ARM64 C++ | 77 passed | 77 passed |
| **Qiling** / Windows ARM64 dynamic C | 50 passed | 50 passed |
| **Qiling** / Windows ARM64 static-C selection | 115 passed | 115 passed |
| **Qiling** / original x64 selection | 26 passed, 2 skipped | 26 passed, 2 skipped |

All **48 official C++ workload records** and **3,283 protected C/x64 file
hashes** were verified. The evidence is in
`build/windows-arm64-cpp-acceptance/20260911T2302026275470Z/summary.json`.
This is a local ignored artifact and may not exist in another clone.

These are Qiling acceptance results using Unicorn as the engine. This table
does not report a fresh run of Unicorn's 170 C cases, its binding suites or a
fuzz campaign, and must not be read as an additional combined test inventory.

The two x64 skips are the wchar and wchar-array tests inherited by
`StructTestWindows`, not newly added exceptions to the acceptance criteria.
Seven passing x64 cases still tolerate DLL-initialization bailouts; a passing
case does not imply every dependency startup path is fully implemented.

The results establish the selected workloads, not all 482 Qiling cases, all
instruction encodings, arbitrary applications, general STL coverage, software
SEH/unhandled-exception parity on ARM64, or ARM64EC transitions. Fuzz targets
and binding inventories likewise do not establish that those suites were run
locally. See the separate current capability assessment in
[windows-x64-arm64-support-matrix.md](windows-x64-arm64-support-matrix.md).
