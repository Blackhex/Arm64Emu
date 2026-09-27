# Testing in Qiling and Unicorn

Inventory snapshot: **2026-09-12**, Qiling `9ab80b57`, Unicorn `7c5db941`.
Organization revised: **2026-09-14**. Counts come from source inspection,
unittest discovery and the compiled Unicorn executables' `--list` output;
they are not a claim that every listed suite was executed.

For guidance on adding or changing tests, see the companion
[test-writing practices](test-writing-practices.md).

## Package Ownership and Reading Guide

**A test belongs to the package containing its test source, not every library
it happens to execute.** A Qiling integration test uses Unicorn underneath,
but it is still a **Qiling test**, not part of Unicorn's test count. Likewise,
Unicorn's Python, Rust, Go and Java binding tests all belong to **Unicorn**.

| Test owner | Responsibility under test | Typical input and expected result | Catalog |
| --- | --- | --- | --- |
| **Unicorn** | CPU engine and language bindings | Machine-code bytes produce exact register/memory results, callbacks or engine errors | [Unicorn test categories](#unicorn-test-categories) |
| **Qiling** | Loaders, OS services, ABI, runtime libraries and guest workflows | An executable or firmware image loads, uses the emulated environment and produces the expected behavior | [Qiling test categories](#qiling-test-categories) |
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
Unicorn engine directly without Qiling. They do not test PE/ELF loading,
Windows registry behavior, Linux filesystem emulation, or C++ CRT startup.

### U1. Unicorn Native CPU and Engine Tests

**Count:** 170 C cases in 12 CTest executables, identical registrations in the
inspected Release and Debug builds. **Runner:** CTest launches executables;
Acutest selects and evaluates their individual `TEST_LIST` cases.

**Purpose:** establish that the engine executes instructions and honors its
public memory, register, hook and execution-control APIs. A typical case opens
an engine, selects a CPU model, maps memory, writes a few instructions, sets
registers, executes, and checks exact values or error codes. This isolates CPU
and engine defects from any guest operating system or executable loader.

The [CMake test registration](../Unicorn/CMakeLists.txt#L1488) builds samples
as well as unit-test executables, but registers only the latter with CTest.
The shared [../Unicorn/tests/unit/unicorn_test.h](../Unicorn/tests/unit/unicorn_test.h)
provides `OK` and `uc_assert_err` helpers and endian conversions.

| Unicorn suite | Cases | Purpose | Features checked | Example |
| --- | ---: | --- | --- | --- |
| x86 | 54 | Protect x86 execution and engine integration | 16/32/64-bit modes, flags, segmentation, x87/FXSAVE, syscall hooks, MMIO, self-modifying code, nested emulation, MMU/TLB | [test_x86_smc_xor](../Unicorn/tests/unit/test_x86.c#L615) |
| ARM | 30 | Protect ARM/Thumb and architectural state transitions | Endianness, privilege changes, Cortex-M state, exception return, coprocessor registers, saved contexts and memory hooks | [test_arm_thumb_sub](../Unicorn/tests/unit/test_arm.c#L37) |
| ARM64 | 15 | Verify AArch64 execution and engine bookkeeping | Stop addresses/counts, code patching, translation invalidation, system registers, hooks, PC synchronization, MMU and memory protection | [test_arm64_until](../Unicorn/tests/unit/test_arm64.c#L20) |
| RISC-V | 21 | Protect RV32/RV64 execution and register behavior | PC updates, floating-point registers, ECALL, MMIO, code patching, MMU and privilege behavior | [test_riscv64_ecall](../Unicorn/tests/unit/test_riscv.c#L442) |
| MIPS | 10 | Prevent branch/delay-slot and decoding regressions | Endianness, stopping in delay slots, MIPS16, floating-point registers and crash reproducers | [test_mips_stop_at_delay_slot](../Unicorn/tests/unit/test_mips.c#L78) |
| PowerPC | 5 | Verify selected instruction and special-register behavior | Integer/FP arithmetic, system-call instruction, condition registers and special registers | [test_ppc32_fadd](../Unicorn/tests/unit/test_ppc.c#L38) |
| M68K | 2 | Verify status-register semantics | Status-register writes and condition flags | [test_move_to_sr](../Unicorn/tests/unit/test_m68k.c#L16) |
| SPARC | 1 | Protect virtual-memory access behavior | Virtual reads | [test_virtual_read](../Unicorn/tests/unit/test_sparc.c#L6) |
| S390X | 1 | Check a basic execution path | Register-load instruction results | [test_s390x_lr](../Unicorn/tests/unit/test_s390x.c#L14) |
| TriCore | **0** | Placeholder, not active case coverage | No assertions registered | [Empty TEST_LIST](../Unicorn/tests/unit/test_tricore.c#L6) |
| Shared memory API | 18 | Protect engine memory-management contracts | Map/unmap, protection, MMIO splitting, large/wrapping addresses, snapshots and virtual/physical access | [test_snapshot](../Unicorn/tests/unit/test_mem.c#L278) |
| Engine controls | 13 | Verify configurable execution behavior | Mode/page-size queries, exit addresses, translation-cache controls, TLB clearing, stop/IP behavior and no-execute handling | [test_uc_ctl_exits](../Unicorn/tests/unit/test_ctl.c#L92) |
| **Total** | **170** | | | |

**Cache meaning in this Unicorn category:** translation-block and TLB caches
belong to the CPU engine. For example,
[test_arm64_code_patching_count](../Unicorn/tests/unit/test_arm64.c#L90) changes
an instruction and invalidates its cached translation. This is not Qiling's
disk cache for loaded DLL images.

**Execution:** the workspace's `Test/Unicorn/Native/Release` and `Debug` tasks select
this category, with four parallel CTest executables and a 120-second limit per
executable. Unicorn's [native CI workflow](../Unicorn/.github/workflows/build-uc2.yml#L1)
also invokes CTest across host/compiler configurations. `--list` enumerates
cases without executing them.

**Limit:** these are targeted checks, not exhaustive ISA conformance. A test
name alone is not coverage evidence: [test_arm64_v8_pac](../Unicorn/tests/unit/test_arm64.c#L121)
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

**Inventory:** 482 distinct unittest case IDs across 38 test-named modules;
33 unique cases were marked skipped in the inspected Windows environment.
The twelve counted categories Q1-Q12 below partition those 482 cases. Q13
contains aggregators and profiling/demo scripts, not additional unique cases.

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
| WindowsArm64FixtureTests | 8 | Reject incompatible or malformed PE inputs | Machine/native-view and metadata checks; [test_rejects_wrong_machine](../Qiling/tests/test_windows_arm64.py#L211) |
| WindowsArm64StateTests | 3 | Preserve architectural state across Windows thread operations | TEB/thread setup, scalar/SIMD save/restore; [test_suspend_resume_preserves_arm64_scalar_and_simd_registers](../Qiling/tests/test_windows_arm64.py#L432) |
| WindowsArm64ModulePathTests | 3 | Expose the correct guest module identity without extra dependencies | Guest paths, truncation, bounded preloads; [test_static_arm64_sample_does_not_force_preload_clr_or_ucrt](../Qiling/tests/test_windows_arm64.py#L499) |
| WindowsArm64LoaderTests | 17 | Load and bind images correctly or fail with useful context | Imports, forwarded names/ordinals/API sets, cycles, relocations and IAT; [off-preferred-base relocation test](../Qiling/tests/test_windows_arm64.py#L946) |
| WindowsPeCacheRegressionTests | 2 | Keep shared cached images separate from mutable process state | Export descriptors and private reconstruction; [test_warm_cache_rebuilds_process_data_without_mutating_payload](../Qiling/tests/test_windows_arm64.py#L1063) |
| WindowsPeEntryFrameTests | 4 | Enter programs with the correct architecture-specific stack frame | x64 entry alignment, return policies and unaffected other paths; [test_x8664_exe_frame_is_independent_of_dependency_outcome](../Qiling/tests/test_windows_arm64.py#L1173) |
| WindowsStateRegressionTests | 5 | Protect existing process state and termination semantics | x86/x64 TEB layouts and masked exit codes; [test_exit_process_records_guest_status_and_stops_emulation](../Qiling/tests/test_windows_arm64.py#L1258) |
| WindowsArm64MetadataTests | 9 | Interpret valid unwind metadata and reject invalid records | Function-table stride/ranges, packed flags and xdata validation; [test_rejects_truncated_arm64_xdata_header](../Qiling/tests/test_windows_arm64.py#L1444) |
| WindowsHeapAlignmentTests | 6 | Supply memory that satisfies the Windows ABI | Alignment after odd allocations, atomics, reuse, bounds and snapshots; [aligned atomic target test](../Qiling/tests/test_windows_arm64.py#L1574) |
| WindowsArm64AbiTests | 8 | Marshal guest calls and returns correctly | X0-X7 arguments, stack slots, value widths and LR; [test_stack_arguments_start_at_sp_without_shadow_space](../Qiling/tests/test_windows_arm64.py#L1681) |
| WindowsSelectorTests | 3 | Choose the correct ABI without changing other architectures | ARM64, x86 cdecl/stdcall and x64 convention selection; [test_x86_selector_preserves_cdecl_and_stdcall_distinction](../Qiling/tests/test_windows_arm64.py#L1754) |
| WindowsCollectorTests | 38 | Build and verify a usable, minimal Windows fixture | DLL/hive copying, hashes, imports/forwarders, overwrite rules and source-independent verification; [test_main_verify_only_uses_existing_rootfs_without_source_inputs](../Qiling/tests/test_windows_arm64.py#L2762) |
| **Total** | **106** | | |

**Local execution:** the workspace's static-C task adds **7** `QLWinSingleTestHelperTests` and **2**
real acceptance methods from [../Qiling/tests/test_pe.py](../Qiling/tests/test_pe.py),
giving **115 cases**. Representative methods are
[test_validate_subprocess_rejects_timeout](../Qiling/tests/test_pe.py#L263),
[test_pe_win_arm64_hello_static](../Qiling/tests/test_pe.py#L358), and
[test_pe_win_arm64_hello_static_cached](../Qiling/tests/test_pe.py#L373).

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
| ChpeVersionTests | 4 | Decode complete supported native-view metadata | Version layouts, truncated/unknown headers and bounds; [test_supported_versions_decode_their_complete_headers](../Qiling/tests/test_windows_arm64_dynamic_crt.py#L245) |
| DynamicBuildTests | 2 | Keep guest build identities separate | `/MD` output isolation and unchanged `/MT` defaults; [test_md_build_keeps_existing_static_output](../Qiling/tests/test_windows_arm64_dynamic_crt.py#L292) |
| DynamicWorkflowTests | 2 | Keep editor/CLI execution aligned with acceptance | Task/profile inputs and ordinary CLI; [test_normal_qltool_run_uses_the_native_profile](../Qiling/tests/test_windows_arm64_dynamic_crt.py#L355) |
| NativeCrtPolicyTests | 17 | Execute only the intended native runtime code | Actual module ownership, opt-in boundaries, overrides, return observers and per-process cache policy; [test_api_observers_surround_real_native_execution](../Qiling/tests/test_windows_arm64_dynamic_crt.py#L440) |
| NativeCrtInitializationTests | 6 | Distinguish successful DLL startup from errors | Initializer return, timeout/early-stop rejection and TEB last-error state; [test_timeout_cannot_count_as_success](../Qiling/tests/test_windows_arm64_dynamic_crt.py#L719) |
| UcrtApiSetTests | 7 | Resolve runtime dependencies to the correct real host | CRT API-set names, exports and nested/cyclic forwarders; [test_collector_follows_required_nested_api_set_forwarders](../Qiling/tests/test_windows_arm64_dynamic_crt.py#L793) |
| DynamicFixtureTests | 3 | Make dependency overrides private and verifiable | Canonical names, architecture checks, verification without source directories; [test_override_is_private_canonical_and_source_independent](../Qiling/tests/test_windows_arm64_dynamic_crt.py#L881) |
| DynamicSetupTests | 4 | Prevent setup from corrupting other fixtures | Destination overlap/junction guards, hashes and runtime pin; [test_junction_cannot_alias_the_static_fixture](../Qiling/tests/test_windows_arm64_dynamic_crt.py#L1038) |
| DynamicAcceptanceTests | 2 | Prove the selected real C application works | Native formatting/startup/exit, uncached and cold/warm runs; [test_cold_and_warm_native_crt](../Qiling/tests/test_windows_arm64_dynamic_crt.py#L1070) |
| WarmCrtRelocationTests | 1 | Prevent a previously observed warm-IAT regression | Restored image base and unchanged cached payload; [test_relocated_warm_iat_uses_restored_base_and_preserves_payload](../Qiling/tests/test_windows_arm64_dynamic_crt.py#L1098) |
| A72FeatureTests | 2 | Avoid claiming unavailable CPU features through Windows APIs | A72 LSE/RCpc reporting and unchanged other-architecture policy; [test_a72_never_advertises_lse_or_rcpc](../Qiling/tests/test_windows_arm64_dynamic_crt.py#L1157) |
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
| CppEvidenceTests | 5 | Ensure the harness observes genuine native execution | Real decoded non-control instructions, full Python-hook audit, pinned private dispatcher identity; [test_branches_and_hints_do_not_count_as_native_computation](../Qiling/tests/test_windows_arm64_cpp.py#L565) |
| CppCacheIsolationTests | 2 | Keep writable test state and recorded results isolated | Selected registry overlay removal, exclusive result creation and identity validation; [test_result_recorder_preserves_identity_and_rejects_duplicates](../Qiling/tests/test_windows_arm64_cpp.py#L640) |
| CppCoreAcceptanceTests | 3 | Prove native core C++ behavior for both linkages | Output, allocation, RTTI/cross-casts, virtual dispatch, lifetimes and actual DLL closure; [test_core_runtime_and_types_for_both_linkages](../Qiling/tests/test_windows_arm64_cpp.py#L658) |
| CppWorkflowTests | 2 | Make the usable workflows match the tested contract | Exact task dependencies, selectors, profile/backend paths and real CLI runs; [test_tasks_keep_both_linkages_and_all_workload_choices](../Qiling/tests/test_windows_arm64_cpp.py#L699) |
| CppBuildTests | 2 | Produce distinct reproducible guest build identities | Eight builds, linkage/optimization flags, PE imports and artifact hashes; [test_cpp_builds_both_linkages_without_changing_c_outputs](../Qiling/tests/test_windows_arm64_cpp.py#L767) |
| CppCollectorTests | 5 | Avoid loading another workload's dependencies | Per-sample requirements, union closure, source-independent verification and legacy API compatibility; [test_union_keeps_static_and_dynamic_requirements_separate](../Qiling/tests/test_windows_arm64_cpp.py#L893) |
| CppSetupTests | 3 | Verify all samples without overwriting existing C fixtures | Eight identities, current output hashes and protected roots; [test_cpp_setup_rejects_both_existing_c_roots_before_writes](../Qiling/tests/test_windows_arm64_cpp.py#L994) |
| CppNativePolicyTests | 35 | Bound native delegation and preserve other Windows behavior | Actual-owner runtime/unwind/pointer/SList/memset targets, rejection rules, overrides, cache isolation and legacy x64 fallback; [native memset audit/fill test](../Qiling/tests/test_windows_arm64_cpp.py#L1342) |
| NativeArm64UnwindTests | 3 | Test real native unwinding separately from whole applications | SDK context layout, packed/full-xdata frames, saved GPR/SIMD state and default-off rejection; [native frame-restoration test](../Qiling/tests/test_windows_arm64_cpp_exceptions.py#L157) |
| NtContinueBoundaryTests | 15 | Restore a guest context without an ordinary API return clobbering it | Register masks, X18 preservation, aliases, rollback, missing targets and observer cleanup; [test_continue_group_masks_restore_only_requested_register_sets](../Qiling/tests/test_windows_arm64_cpp_exceptions.py#L363) |
| CppExceptionAcceptanceTests | 1 | Prove compiler-generated exception semantics across four builds | Typed/nested catches, mismatch rejection, cross-frame unwind, rethrow identity, RAII and constructor-failure cleanup; [four-identity exception test](../Qiling/tests/test_windows_arm64_cpp_exceptions.py#L687) |
| CppCacheMatrixTests | 1 | Prove warm execution does not inherit a prior process's initialized state | Sixteen cold/warm runs with exact cache operations, native behavior and no warm rewrite; [test_all_build_identities_with_cold_and_warm_cache](../Qiling/tests/test_windows_arm64_cpp_exceptions.py#L706) |
| **Total** | **77** | | |

These acceptance tests require more than a success message. They check actual
native instructions, precise constructor/destructor events, native throw,
handler, dispatcher and unwind roles, no Python CRT-hook invocation throughout
the audited execution, successful required DLL initialization, normal `main`
return, and observed process exit. The exception workload records **43 ordered
events** and checks payloads, rethrow identity and incomplete-construction
cleanup; see [../Qiling/examples/src/windows/except/TestCppEx.cpp](../Qiling/examples/src/windows/except/TestCppEx.cpp).

#### Qiling C++ execution isolation and DLL cache checks

Windows acceptance uses [QLWinSingleTest](../Qiling/tests/test_pe.py#L185) to
execute cases in child processes. This avoids retaining large amounts of
Unicorn state in the Windows Python process and allows the harness to reject
child crashes, exceptions and timeouts. The test framework also has dedicated
tests for the process wrapper itself, not just guest programs.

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
cases use [QLWinSingleTest](../Qiling/tests/test_pe.py#L185) child processes to
release engine resources and propagate failures reliably.

| Qiling component / class | Cases | Purpose | Features checked and linked example |
| --- | ---: | --- | --- |
| Shared PE / PETest | 27 | Protect executable loading and Windows application behavior | PE startup, imports, hooks, CLI arguments, TLS/FLS, clipboard and cache paths, including two ARM64 C acceptance methods; [test_pe_win_x8664_hello](../Qiling/tests/test_pe.py#L338) |
| Shared PE / QLWinSingleTestHelperTests | 7 | Ensure a broken child run cannot be reported as a pass | Timeout, exit-code and exception handling; [test_validate_subprocess_rejects_timeout](../Qiling/tests/test_pe.py#L263) |
| PE system / PETest | 2 | Exercise selected DLL/system and driver paths | Loading and executing the supplied Windows system examples; [test_pe_win_x86_sality](../Qiling/tests/test_pe_sys.py#L28) |
| Windows shellcode / PEShellcodeTest | 4 | Test Windows execution without a normal PE entry path | Shellcode and pointer-access behavior; [test_windowssc_x86](../Qiling/tests/test_peshellcode.py#L40) |
| x86 C++ / CppTests_x86 | 2 | Protect basic 32-bit C++ workflows | Hello World and C++ type behavior; [test_cpp_helloworld](../Qiling/tests/test_windows_cpp_x86.py#L23) |
| x64 C++ / CppTests_x8664 | 6 | Protect existing 64-bit runtime and exception behavior | Hello World, types, C++ exceptions, software SEH and filtered/unfiltered unhandled cases; [test_cpp_helloworld](../Qiling/tests/test_windows_cpp_x8664.py#L23) |
| Windows debugger / DebuggerTest | 1 | Verify the Windows guest debugger path | PE execution through the GDB integration; [test_pe_gdbdebug](../Qiling/tests/test_windows_debugger.py#L42) |
| **Total** | **49** | | |

**Limit:** the workspace's 28-case x64 parity selection is a subset assembled
from these and other Qiling modules, not this entire category. Some existing
x64 passes tolerate dependency-initialization bailouts; they are not proof that
every loaded DLL completes all startup behavior.

### Q5. Qiling ELF, POSIX and Linux Integration

**Owner:** Qiling. **Count:** 85 cases. **Purpose:** verify that Qiling can
load Unix-style programs and implement enough OS behavior for their workflows.
Unlike Unicorn ECALL/syscall-instruction tests, these check the surrounding
file, process, memory and network behavior supplied by Qiling.

**Execution and limits:** predominantly real guest programs using the relevant
root filesystem; some tests also need host networking or platform facilities.
Different guest architectures test the same OS concepts through different ABIs.
Discovery alone does not establish that every fixture/platform is usable.

| Qiling suite | Cases | Purpose | Features checked and linked example |
| --- | ---: | --- | --- |
| ELFTest in ELF module | 53 | Verify loading and ordinary OS integration | Static/dynamic ELF, syscalls/hooks, snapshots, paths, files, directory entries, mappings and epoll; [test_elf_linux_arm64](../Qiling/tests/test_elf.py#L448) |
| ELFTest in multithread module | 24 | Protect process/thread and concurrent I/O behavior | execve/cloexec, clone, thread scheduling and TCP/UDP/HTTP workloads; [test_multithread_elf_linux_arm64](../Qiling/tests/test_elf_multithread.py#L90) |
| ELF_KO_Test | 3 | Exercise selected Linux kernel-module environments | Loading and running supplied module examples; [test_demigod_m0hamed_x86](../Qiling/tests/test_elf_ko.py#L19) |
| RISCVTest | 4 | Exercise RISC-V Linux through Qiling's loader and OS | RV32/RV64 guest program execution; [test_riscv32_hello_linux](../Qiling/tests/test_riscv.py#L14) |
| Router ELFTest | 1 | Test an application-level embedded Linux workflow | Tenda AC15 HTTP daemon execution; [test_tenda_ac15_arm](../Qiling/tests/test_tendaac15_httpd.py#L33) |
| **Total** | **85** | | |

### Q6. Qiling Mach-O and macOS Integration

**Owner:** Qiling. **Count:** 3 cases. **Purpose:** exercise the Mach-O loader
and the selected emulated macOS user/kernel-extension environments. These are
platform integration tests, not CPU-only tests or a claim to emulate all macOS.

| Qiling suite | Cases | Features checked and purpose | Example |
| --- | ---: | --- | --- |
| MACHOTest in user module | 2 | Load and run selected x64 macOS executables with their guest dependencies | [test_macho_macos_x8664](../Qiling/tests/test_macho.py#L21) |
| MACHOTest in kext module | 1 | Exercise a supplied kernel-extension loading/execution path | [test_macho_macos_superrootkit](../Qiling/tests/test_macho_kext.py#L23) |

**Execution:** the separate [macOS test script](../Qiling/tests/test_macho.sh#L1)
selects these modules; macOS libraries and kext fixtures are prerequisites, not
automatically supplied by the local ARM64 Linux smoke task.

### Q7. Qiling Firmware, UEFI and Raw-Code Integration

**Owner:** Qiling. **Count:** 28 cases. **Purpose:** validate execution
environments that do not follow an ordinary desktop executable path. Here
Qiling's firmware mapping, peripherals or service hooks are the main subject;
Unicorn still executes the underlying instructions.

| Qiling suite | Cases | Purpose | Features checked and linked example |
| --- | ---: | --- | --- |
| MCUTest | 18 | Verify firmware interactions with modeled hardware | GPIO/LED, UART, DMA, I2C, SPI, interrupts, timers, RTOS, snapshots and patching on selected MCUs; [test_mcu_dma_stm32f411](../Qiling/tests/test_mcu.py#L114) |
| Test_UEFI | 2 | Exercise the supplied UEFI execution environment | Selected x64 UEFI applications and their service interactions; [test_x8664_uefi_santizier](../Qiling/tests/test_uefi.py#L24) |
| BlobTest | 2 | Test loading/execution of raw images | Supplied raw-code/bootloader workflows; [test_uboot_arm](../Qiling/tests/test_blob.py#L17) |
| TestShellcode | 6 | Exercise OS/architecture setup without a full executable | Selected raw shellcode workflows, including Linux x86; [test_linux_x86](../Qiling/tests/test_shellcode.py#L91) |
| **Total** | **28** | | |

**Execution and limits:** tests use their firmware or shellcode fixtures. A
passing peripheral example does not establish cycle-accurate hardware timing,
every device register, or all firmware on that MCU family.

### Q8. Qiling Other Guest Platforms

**Owner:** Qiling. **Count:** 8 cases. **Purpose:** protect distinct platform
loaders and execution environments that are not interchangeable with Linux or
Windows. Each uses its own guest sample and platform assumptions.

| Qiling suite | Cases | Features checked and purpose | Example |
| --- | ---: | --- | --- |
| Android / TestAndroid | 2 | Selected Android ARM64 guest execution; both cases were marked skipped in the inspected environment | [test_android_arm64](../Qiling/tests/test_android.py#L49) |
| EDL / TestAndroid | 1 | Selected ARM64 EDL workload, not general Android application coverage | [test_edl_arm64](../Qiling/tests/test_edl.py#L51) |
| QNX / QNXTest | 3 | QNX-specific program loading and execution, including a static ARM sample | [test_arm_qnx_static](../Qiling/tests/test_qnx.py#L19) |
| DOS / DOSTest | 1 | Selected 8086 DOS program and environment | [test_dos_8086_hello](../Qiling/tests/test_dos.py#L19) |
| DOS EXE / DOSTest | 1 | The separate DOS EXE loading path | [test_dos_8086_hello](../Qiling/tests/test_dos_exe.py#L13) |
| **Total** | **8** | | |

**Limit:** these small platform selections are smoke/integration coverage, not
comprehensive platform compatibility. Required guest assets and skip markers
must be checked before treating an inventory count as executable coverage.

### Q9. Qiling Debugger and Analysis Integration

**Owner:** Qiling. **Count:** 15 cases, excluding the separate Windows
debugger case already counted in Q4. **Purpose:** check that external or
interactive analysis tools see and control the emulated program correctly,
not merely that the program can execute without a debugger.

| Qiling suite | Cases | Features checked and purpose | Example |
| --- | ---: | --- | --- |
| DebuggerTest in debugger module | 7 | GDB/debugger interaction with guest execution and control | [test_gdbdebug_file_server](../Qiling/tests/test_debugger.py#L103) |
| DebuggerTest in QDB module | 6 | Qiling debugger operation on selected guest architectures/workflows | [test_qdb_mips32el_hello](../Qiling/tests/test_qdb.py#L28) |
| R2Test | 2 | radare2 address/analysis integration | [test_addr_flag](../Qiling/tests/test_r2.py#L22) |

**Execution and limits:** these can require optional debugger/analysis tools;
both radare2 cases were marked skipped in the inspected environment. Test
discovery is therefore not evidence that all debugger integrations were run.

### Q10. Qiling Structures, Paths, History and CPU-Model Contracts

**Owner:** Qiling. **Count:** 32 cases. **Purpose:** validate reusable
infrastructure that many guest environments rely on. Most checks are focused
data/contract tests, although some create an emulator to inspect real guest
memory. They are not a replacement for guest-program acceptance.

| Qiling suite / class | Cases | Purpose | Features checked and linked example |
| --- | ---: | --- | --- |
| StructTestLinux and StructTestWindows | 18 | Keep Python representations consistent with guest memory | Structure load/save, references, nested fields, volatile reads/writes and wchar layout; [shared test_load_from](../Qiling/tests/test_struct.py#L77) |
| TestPathUtils | 3 | Translate guest paths independently of host conventions | NT/POSIX path conversion; [test_convert_nt_to_posix](../Qiling/tests/test_pathutils.py#L32) |
| HistoryTest | 4 | Make execution-history queries reliable | Selection of executed mappings, including regex filtering; [test_get_regex_matching_exec_maps](../Qiling/tests/test_history.py#L49) |
| CpuModelsTest | 7 | Keep Qiling model enums synchronized with Unicorn's API constants | Name/value correspondence across CPU-model enums; [test_arm64_cpu_models](../Qiling/tests/test_cpu_models.py#L50) |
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
| Qltool_Test | 5 | CLI invocation and execution arguments | [test_qltool_exec_args](../Qiling/tests/test_qltool.py#L26) |
| InstalledQltool_Test | 3 | Installed command/version and example integration | [test_qltool_version_and_examples](../Qiling/tests/test_qltool.py#L74) |

**Execution:** these run through the CLI test module and are also selected by
Qiling's POSIX aggregator. They are distinct from Q3's two tests of this
workspace's C++ task graph and selected C++ CLI commands.

**Limit:** these cases cover selected commands and arguments, not every option
combination or guest format. Installed-command tests also require the package
to be installed in the environment used by the runner.

### Q12. Qiling Kernel Proxy

**Owner:** Qiling. **Count:** 21 cases in `KernelProxyTest`; all were marked
skipped on the inspected Windows host. **Purpose:** verify the optional path
that forwards selected system calls to a proxy, rather than implement every
call using Qiling's normal OS emulation.

**Features checked:** proxy startup/lifetime, IPC, syscall name/number
translation, return errors, file-descriptor translation/duplication, guest
input/output buffers and user-hook precedence. The linked
[test_ptr_out_writes_back_to_guest_memory](../Qiling/tests/test_kernel_proxy.py#L419)
checks output-buffer handling across that boundary.

**Execution and limits:** this is optional integration coverage dependent on a
usable proxy environment. Its inventory must not be described as 21 local
passes or general host-kernel compatibility.

### Q13. Qiling Aggregation, Profiling and Demonstration Scripts

**Owner:** Qiling. **Additional unique unittest cases:** zero. **Purpose:**
assemble existing suites, measure performance or demonstrate a workflow. These
files explain why counting test-named modules or discovered entries can inflate
the apparent functional inventory.

| Qiling script | Count unit | Purpose and features | Example / limit |
| --- | --- | --- | --- |
| POSIX aggregator | 65 re-imported cases | Select existing ELF, RISC-V and CLI test classes as one suite | [test_posix module](../Qiling/tests/test_posix.py#L1); not 65 new cases |
| Performance runner | 61 reused methods | Profile ELF, Mach-O and shellcode workloads with cProfile and write timing data | [ql_profile](../Qiling/tests/test_perf.py#L34); catches exceptions while profiling, so not an independent correctness gate |
| Windows stdio demonstration | 0 discovered unittest cases | Drive guest I/O and inspect instruction counts in a standalone workflow | [solve](../Qiling/tests/test_windows_stdio.py#L37); not a unittest class |

**Package CI selection:** the checked-in
[Linux test script](../Qiling/tests/test_onlinux.sh#L1) selects 140 discovered
cases in this inventory. The [Windows script](../Qiling/tests/test_pe.bat#L1)
selects 42 unittest cases plus the standalone stdio demonstration. The
[Qiling CI workflow](../Qiling/.github/workflows/build-ci.yml#L1) chooses these
platform scripts; it does not simply run every one of the 482 unique cases.
These counts describe selection, not a claim that every CI platform passed.

**Qiling inventory reconciliation:** Q1-Q12 contain
106 + 50 + 78 + 49 + 85 + 3 + 28 + 8 + 15 + 32 + 8 + 21 = **483 unique cases**.
Adding Q13's re-imported 65 and 61 gives **609 discovery entries**, not new
coverage.

## Workspace Test Selections and Results

This section describes **Arm64Emu orchestration**, not another test package.
Its rows select tests already cataloged above. The owner column identifies
which package contains those tests even when a task name omits the package.

The task definitions are in [../.vscode/tasks.json](../.vscode/tasks.json).

| Local task or selection | Test owner | Count per backend | Selected category and purpose |
| --- | --- | --- | --- |
| `Test/Unicorn/Native/Release` or `Debug` | **Unicorn** | 12 executables / 170 C cases | U1: native CPU/engine checks |
| `Test/Unicorn/Python/Release` or `Debug` | **Unicorn** | 7 unittest cases | Strict shared-memory and callback-exception binding regressions |
| `Test/Qiling/Linux ARM64/Release` or `Debug` | **Qiling** | 9 unittest cases | Q10's seven CPU-enum checks and Q5's two dynamic/static ARM64 Linux ELF runs |
| `Test/Qiling/Windows ARM64 C MT/Release` or `Debug` | **Qiling** | 115 unittest cases | Q1 plus nine shared Q4 methods: validate the Windows foundation and real static-C path |
| `Test/Qiling/Windows ARM64 C MD/Release` or `Debug` | **Qiling** | 50 unittest cases | Q2: validate native dynamic C runtime integration |
| `Test/Qiling/Windows ARM64 C++/Release` or `Debug` | **Qiling** | 78 unittest cases | Q3: validate selected C++ semantics, native evidence, build/workflow and cache contracts |
| `Test/Qiling/Windows ARM64EC Foundation/Release` or `Debug` | **Qiling** | Foundation modules | Validate no-CRT ARM64EC/x64 mixed execution and workflows |
| `Test/Qiling/Windows ARM64EC Runtime/Release` or `Debug` | **Qiling** | Foundation plus runtime modules | Validate normal runtime and uncached/cold/warm ARM64EC matrices |
| `Test/All/Release` or `Debug` | **Both packages**, selected by the workspace | All preceding configured suites | Comprehensive orchestration for one backend; the ARM64EC Runtime task intentionally overlaps Foundation coverage |
| Original x64 parity selection | **Qiling** | 28 unittest cases | Subset of Q4 and Q10 protecting existing Windows behavior; [local runner](../build/x64-parity/run_suite.py#L1) |

The task selections overlap portions of the repository inventory. For example,
the static-C task includes PE helper and acceptance methods that also appear
in the general PE module; task totals are not a partition of the 482 cases.

For a focused Qiling check, run
`python -m unittest -v test_windows_arm64_cpp.CppEvidenceTests` from its test
directory with the workspace environment configured. `PYTHONPATH` selects the
local Unicorn Python binding; `LIBUNICORN_PATH` selects the Release or Debug
native engine DLL. Qiling tests remain Qiling-owned in either configuration.

### Retained Verified Results and Their Limits

The retained local acceptance run records the following on **each** backend:

| Test owner / selection | Release | Debug |
| --- | --- | --- |
| **Qiling** / Windows ARM64 C++ | 77 passed | 77 passed |
| **Qiling** / Windows ARM64 dynamic C | 50 passed | 50 passed |
| **Qiling** / Windows ARM64 static-C selection | 115 passed | 115 passed |
| **Qiling** / original x64 selection | 26 passed, 2 skipped | 26 passed, 2 skipped |

All **48 official C++ workload records** and **3,283 protected C/x64 file
hashes** were verified. The evidence is in
[../build/windows-arm64-cpp-acceptance/20260911T2302026275470Z/summary.json](../build/windows-arm64-cpp-acceptance/20260911T2302026275470Z/summary.json).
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
