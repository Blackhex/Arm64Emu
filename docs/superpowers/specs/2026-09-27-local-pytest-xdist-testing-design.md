# Local Qiling Testing Pyramid: Pytest And Xdist Redesign

> **Scope superseded:** The user subsequently restricted this workspace to
> Windows hosts and Windows guests. WSL and non-Windows guest requirements
> below are historical. The user subsequently accepted partial descendant
> accounting and sampled resident-memory thresholds for local development;
> they are not hard containment guarantees. Test-data isolation remains
> unavailable without explicit unisolated opt-in.

Date: 2026-09-27

Status: Approved design. This specification covers local developer test
execution only. No pytest migration, task cutover, fixture provisioning, or
acceptance result is claimed yet.

## Goal

Replace the current Qiling Python unittest execution model with a sustainable
local testing pyramid that gives useful feedback after an ordinary edit in less
than five minutes on the current development machine, while retaining explicit
deep and exhaustive local validation.

The redesign must:

- convert all Qiling Python correctness tests to native pytest;
- remove duplicate discovery and merge genuinely duplicate contracts;
- make independent tests safely parallel through pytest-xdist;
- isolate mutable guest state, caches, outputs, and evidence per worker;
- retain exhaustive matrices, including the 72-row ARM64EC compound exception
  matrix, as an explicit local certification tier;
- route Linux-host-dependent tests through the installed WSL 2 environment;
- keep Release and Debug backend selection explicit; and
- update the maintained testing documentation at cutover.

The primary optimization target is local elapsed time and useful failure
locality. Reducing a reported test count is not itself a goal. Distinct failure
modes remain covered even when a slower end-to-end test traverses the same code.

## Current Problems

The current workspace tasks and unittest modules mix several different kinds
of evidence under broad module selectors:

- fast parser, metadata, policy, and task-contract checks;
- compiler and fixture setup tests that launch expensive host tools;
- real guest emulation and subprocess acceptance;
- cache and topology matrices; and
- multi-hour certification evidence.

This causes four concrete problems:

1. Broad tasks serialize work that has no shared mutable state.
2. Fast failures are hidden behind minutes or hours of unrelated guest work.
3. Aggregator modules and overlapping task selectors execute some assertions
  more than once. Fresh full discovery of the current `Qiling/tests` tree
  records 1,690 entries but only 1,564 unique unittest IDs: 126 entries are
  imported duplicates. The maintained Q1-Q13 inventory's 483/609 subtotal is a
  narrower catalog, not the full post-ARM64EC suite.
4. The current `Test/All/*` graph repeats the ARM64EC Foundation modules through
   the Runtime selector while newer exception modules are not selected by that
   aggregate.

Recent local measurements illustrate the imbalance: the Windows ARM64 C `/MT`
selection takes about 212 seconds, `/MD` about 280 seconds, and one C++ Debug
selection about 810 seconds. The completed 72-row ARM64EC exception matrix took
about 7.1 hours. These workloads cannot share one inner-loop meaning.

## Scope

### In Scope

- Qiling Python correctness tests collected from `Qiling/tests`, except
  workloads that load ELF binaries.
- Native pytest fixtures, parametrization, markers, collection hooks, and
  pytest-xdist scheduling.
- Local Windows and WSL execution from VS Code tasks or equivalent local
  commands.
- Local Linux Unicorn builds required by WSL tests.
- Worker-private rootfs overlays, caches, outputs, ports, and evidence.
- Test inventory reconciliation and reviewed deduplication.
- Smoke, deep, certification, and focused domain commands.
- Measured local duration and peak-memory receipts.
- Updating [test-writing-practices.md](../../test-writing-practices.md) and
  [testing-overview.md](../../testing-overview.md).

### Out Of Scope

- ELF-loaded workloads in the local test tiers. The ELF implementation and
  its tests remain available for direct expert execution; raw-code Linux and
  all other non-ELF workloads remain in scope.
- CI configuration, remote workers, hosted runners, or CI sharding policy.
- Change-aware test selection.
- Converting Unicorn's native C tests away from CTest.
- Replacing Qiling or guest behavior to make tests faster.
- Weakening CPU models, timeouts, assertions, native-execution evidence, or
  immutable-input checks.
- Automatically running both Release and Debug for one command.
- Deleting an exhaustive matrix because it is expensive.
- Rewriting historical plans, completion records, or retained evidence.

## Alternatives Considered

### Split The Existing VS Code Graph

The current unittest modules could be divided into more tasks and independent
tasks launched concurrently. This is the smallest change, but module-internal
loops would remain serial, duplicate discovery would remain, and VS Code tasks
do not provide sufficiently precise worker isolation or adaptive resource
control.

### Manifest-Driven Unittest Runner

A custom runner could describe atomic unittest selectors, resource classes, and
exclusive locks. It would solve most scheduling problems, but it would recreate
collection, parametrization, reporting, and scheduling machinery already
provided by pytest and xdist.

### Native Pytest With Xdist

This is the selected approach. Pytest supplies stable node-level selection,
fixtures, markers, parametrization, and collection validation. Xdist supplies
maintained process scheduling. Project code remains responsible only for the
domain-specific boundaries: backend selection, immutable fixture validation,
worker sandboxes, cross-host orchestration, and evidence receipts.

## Architecture

All Qiling correctness tests become native pytest tests in one externally
visible cutover. Pytest's compatibility support for `unittest.TestCase` may be
used during development, but no unittest-only class, `subTest`, `addCleanup`, or
unittest discovery path remains after cutover.

The existing task graph stays authoritative while migration happens behind it.
The new pytest tasks replace the old Qiling test tasks together only after all
cutover gates pass. There is no permanent mixed-runner state.

Guest builds and canonical rootfs setup remain outside pytest. Collection must
not compile code, download inputs, mutate a rootfs, probe a slow external tool,
or create persistent test output. Selected tests consume verified immutable
artifacts and fail clearly when required preparation is absent.

Shared test infrastructure moves into a non-discovered `tests/support/`
package. Test modules may import helpers, fixtures, oracles, and data from that
package. They may not import test classes or test functions from another test
module.

```mermaid
flowchart TD
    T[Local task: tier + backend] --> P[Prerequisite validation]
    P --> C[Deterministic collection]
    C --> W[Windows host lanes]
    C --> L[WSL Linux host lanes]
    W --> WF[Fast xdist phase]
    W --> WH[Host-tool and guest phase]
    L --> LF[Fast xdist phase]
    L --> LH[Host-tool and guest phase]
    WF --> R[Combined local receipt]
    WH --> R
    LF --> R
    LH --> R
```

The Windows controller owns the overall run ID, resource budget, phase order,
and combined result. Windows and WSL use separate pytest invocations because an
xdist worker pool must have one interpreter, platform, path model, and identical
collection. Xdist parallelism occurs independently inside each host lane.

### Planned Owners And Interfaces

The migration adds these explicit owners:

- `Qiling/pyproject.toml` registers `testpaths`, strict marker behavior, and
  pytest defaults. It does not encode a machine-specific worker count.
- `Qiling/tests/conftest.py` owns marker registration, collection validation,
  prerequisite fixtures, worker sandbox fixtures, and receipt hooks.
- `Qiling/tests/support/` owns reusable helpers, fixture descriptors, oracles,
  and mutation utilities. It is not a collection root.
- `Qiling/tests/manifests/pytest-migration.json` is the tracked baseline and
  disposition map.
- `Qiling/tests/manifests/local-smoke.json` is the tracked exact Smoke coverage
  manifest.
- `Qiling/tests/tools/run_pytest_lane.py` runs one already-routed host lane and
  emits a structured lane receipt.
- `Qiling/tests/tools/check_native_pytest.py` owns the cutover-only AST/static
  gate for removing unittest execution constructs from collected Qiling tests.
- `.vscode/run-qiling-tests.ps1` is the Windows controller used by workspace
  tasks. It validates prerequisites, assigns the shared resource budget,
  invokes Windows and WSL lanes, and publishes one combined result.

The controller and lane runner accept stable structured arguments: backend,
tier, optional domain marker, optional exact node IDs, run root, worker budget,
and `--last-failed`. They do not infer a backend from an already imported
Unicorn library.

## Test Classification

Classification has three independent dimensions. A test is never placed in a
special WSL tier merely because Linux executes it.

### Cost Class

Every collected node has exactly one cost marker:

- `fast`: no real guest workload and no expensive compiler/setup subprocess;
  includes parsers, metadata, policy, task contracts, pure oracles, and bounded
  synthetic engine checks.
- `host_tool`: invokes a compiler, linker, collector, setup script, or similarly
  expensive host process without running a real guest workload.
- `guest`: constructs Qiling for a real guest, launches a guest subprocess, or
  performs runtime/cache/acceptance execution.

Collection fails when a node has zero or multiple cost markers.

Initial classification uses behavior, not elapsed-time guesses:

1. Any node that constructs Qiling with a real executable/rootfs, invokes
  `qltool`, uses `QLWinSingleTest`, or validates a real guest result is `guest`.
2. Otherwise, any node that invokes a compiler, linker, collector, setup script,
  package installer, or comparable external preparation is `host_tool`.
3. All remaining pure, synthetic, or in-process contract nodes are `fast`.
4. A node that both builds and runs a guest is `guest`; where the two contracts
  can be asserted independently, split it into `host_tool` and `guest` nodes.
5. Unclear nodes take the more expensive class until a focused measurement and
  code review justify reclassification.

The baseline inventory records the reason for every assignment. Timing and
memory receipts audit the classification after conversion; they do not define
correctness or silently rewrite markers.

### Purpose Tier

- `smoke`: an optional marker for reviewed non-fast nodes admitted to the inner
  loop; the runtime fixture collector verification remains in Smoke as
  `host_tool` after its cost reclassification.
- ordinary deep coverage: all non-certification nodes; no marker is needed.
- `certification`: exhaustive combinatorial or evidence-publication work that
  runs only when explicitly selected.

`smoke` and `certification` are mutually exclusive. All supported fast contracts
are included in Smoke unless a measured and reviewed exception is documented.

The `requires_elf` marker identifies actual ELF-loading workloads, not a Linux
guest OS or an ELF-named test module. The local Smoke, Deep, and Certification
tiers exclude those nodes. Collection manifests record a boolean `requires_elf`
for every node; the controller rejects missing or conflicting scope metadata,
reports excluded nodes in its plan, and rejects an explicitly selected ELF node.

### Host And Capability

Host and capability markers route rather than rank tests:

- `host_windows` for a genuinely Windows-host-dependent node;
- `host_linux` for a genuinely Linux-host-dependent node;
- fixture markers such as `requires_rootfs(<name>)`;
- tool markers such as `requires_msvc` or `requires_r2`; and
- architecture/domain markers used by focused commands.

A host marker is justified only when the oracle depends on the host kernel,
filesystem/path semantics, process API, or another platform facility. The guest
OS named by a rootfs does not by itself require that host. A missing optional
tool is a capability boundary, not a host boundary. Existing module- or
class-level platform skips must be reviewed at node granularity so pure
contracts are not hidden behind an unrelated integration requirement.

A selected node runs in its natural Smoke, Deep, or Certification group and is
sent to the required host lane. If a selected tier contains a WSL smoke node,
that node is part of Smoke; Linux execution does not automatically demote it.

## Linux And WSL Routing

The local machine has Ubuntu 24.04 under WSL 2 on an x86-64 Linux kernel. The
workspace is visible under `/mnt/c`, but the WSL environment is not currently
provisioned for the redesigned tests: pytest, CMake, pkg-config, and the
`arm64_android6.0` and `x8664_linux` rootfs trees are absent. The recorded
rootfs repository contains both trees, but its current Windows sparse checkout
contains only `arm64_linux` and `x8664_windows`.

The WSL setup owns:

- a Linux-native Python virtual environment;
- Release and Debug Linux Unicorn builds producing `libunicorn.so`;
- a Linux-native sparse rootfs cache containing the exact required trees;
- dependency and fixture manifests keyed by source/configuration identity; and
- worker sandboxes under the Linux filesystem.

The Windows `.venv` and `unicorn.dll` are never loaded inside WSL. The WSL
runner points `PYTHONPATH` at the current Qiling and Unicorn Python sources and
`LIBUNICORN_PATH` at the selected Linux build. Source may be read from the
mounted working tree, but all high-write build, environment, rootfs overlay,
cache, and result paths live in the WSL filesystem.

The WSL controller does not modify the Windows rootfs sparse checkout. Missing
WSL setup is a prerequisite error when a selected tier contains Linux-host
nodes; it is not converted into a broad skip.

Before general WSL routing is accepted, a focused pilot must pass on both Linux
Unicorn configurations. The supported pilot verifies source/backend identity,
Unix `socketpair` and inherited-descriptor behavior, one raw proxy syscall/FD
case, the POSIX path node, child cleanup, and unchanged cached rootfs inputs.
Failure blocks WSL routing and remains visible; it does not move those nodes
back to the Windows lane or waive them from their natural tier.

Current host guards require finer classification during conversion:

- Real Android guest nodes in [test_android.py](../../../Qiling/tests/test_android.py)
  require ELF and are outside the local tiers; the non-ELF contracts remain.
- [test_kernel_proxy.py](../../../Qiling/tests/test_kernel_proxy.py) currently
  skips its whole class outside Linux. Pure IPC serialization and pointer-size
  contracts become cross-platform `fast` nodes. The no-proxy baseline is merged
  with its existing Linux guest owner when equivalence is proven. Genuine proxy
  lifecycle, host-syscall, FD, and pointer-marshalling nodes remain
  `guest + host_linux`, require `x8664_linux`, and are outside the local tiers
  when they load ELF.
- The POSIX-only direction in
  [test_pathutils.py](../../../Qiling/tests/test_pathutils.py) is
  `fast + host_linux`; its NT-host direction remains `fast + host_windows`.
- [test_r2.py](../../../Qiling/tests/test_r2.py) is capability-routed by
  `requires_r2`, not inherently WSL-routed. It runs on a host where the pinned
  optional dependency is installed and its fixture is available.

Kernel proxy implementation uses an ordinary Unix socket pair, inherited file
descriptors, libc `syscall`, and an x86-64 host syscall table. Excluding its
ELF-loaded guest tests is not a claim that those tests pass.

## Collection And Deduplication

Pytest collection is deterministic and side-effect-free. Every xdist worker in
one host lane must collect the same ordered node IDs. Parametrized IDs use
semantic axes such as linkage, optimization, topology, cache mode, and fixture
identity rather than generated indexes.

Collection hooks reject:

- unknown or invalid marker combinations;
- missing or multiple cost markers;
- duplicate node IDs;
- unstable node IDs between repeated collection;
- test-module imports of other test classes/functions; and
- writes or expensive external work during collection.

Marker declarations live in `Qiling/pyproject.toml`; validation lives in
`Qiling/tests/conftest.py`. `requires_rootfs` takes exactly one literal rootfs
name, for example `@pytest.mark.requires_rootfs("x8664_linux")`. Tool markers
take no arguments. Domain markers are registered from a fixed source-controlled
list. `--strict-markers` is always enabled.

`pytest_collection_modifyitems` validates marker combinations and assigns no
implicit cost class. `pytest_collection_finish` checks collected node-ID
uniqueness and emits the ordered collection manifest. Stability is proven by
two clean collection runs on each host and by comparing their manifests;
semantic parameter IDs are required for every nontrivial parameter axis, and
generated numeric suffixes cannot satisfy the stability gate.

Every worker in one lane must report the byte-identical ordered node-ID list;
any difference halts execution and retains both manifests. Windows and WSL lane
manifests are expected to differ because routing occurs before invocation. The
controller verifies that their disjoint union equals the global selected-node
plan and that no node was dropped or assigned to both hosts.

Deduplication follows these rules:

1. Remove duplicate discovery. `Qiling/tests/test_posix.py`
   no longer wildcard-imports correctness suites; marker expressions replace
   that aggregate.
2. Move `Qiling/tests/test_perf.py` outside test
   discovery as an explicit profiling tool. Its exception-suppressing loop is
   not correctness evidence.
3. Convert loops and `subTest` matrices to pytest parametrization so rows become
   independently schedulable nodes.
4. Merge repeated build, manifest, and setup assertions only when a reviewed
   parametrized contract retains the same inputs, oracle, and mutation
   sensitivity.
5. Preserve distinct layers. A fast cache decoder contract and a warm-cache C++
   guest test are not duplicates merely because both exercise caching.
6. Remove aggregate overlap. ARM64EC Runtime does not import or select the
   Foundation modules; tier and domain marker expressions select each node once.
7. Retain all exhaustive evidence rows under `certification`, including all 72
   ARM64EC compound exception executions.

Before conversion, produce a baseline inventory of every unique correctness
case in `Qiling/tests/manifests/pytest-migration.json`. Each record contains the
old fully qualified ID, owning contract, old discovery aliases, cost/host
classification, disposition, replacement node IDs, oracle summary, sensitivity
control, local executability, and review status. Each old case receives exactly
one reviewed disposition:

- `preserved` with its new node ID;
- `parametrized` with its new parameterized node IDs;
- `merged` with the owning replacement node and equivalence evidence; or
- `declassified` with the profiling/demo/tool destination and rationale; or
- `removed` with a reason and no replacement when the user explicitly removes
  the case from the supported test scope.

The disposition map, not a lower total count, records any explicitly removed
coverage and proves that the migration did not silently discard coverage.

For a preserved or parametrized case that can run locally, the old selector and
new node run against the same immutable fixture/backend before cutover and must
produce the same expected outcome. A merged case additionally needs a focused
fault or mutation that every old owner rejected and the replacement still
rejects. Source review is required where a node cannot execute on either local
host. A declassified record must show that the old item supplied no correctness
failure signal. One dedicated migration review approves all nontrivial merges
and declassifications before their old definitions are removed.

Sensitivity verification is one-time migration evidence per nontrivial merge,
not a permanent mutation-testing framework. Prefer an existing negative control;
otherwise inject one reversible dependency fault or mutate one worker-private
input that represents the stated contract. Run every old owner and the proposed
replacement against that same fault, require each to fail for the intended
reason, restore it, and require the normal controls to pass. Never alter a
canonical fixture or vendor binary. The disposition record stores the command,
fault description, result receipt, and approving review. Source-only review is
permitted only for a node unavailable on both local hosts and is recorded as a
remaining validation boundary.

Two tests are duplicate contracts only when they share the same owning API
boundary, relevant setup, operation, observable oracle, and discriminating
failure. Traversing the same production code is insufficient. A Qiling test
that uses Unicorn to prove loader or OS behavior remains Qiling-owned; a pure
engine or binding contract remains Unicorn-owned and is outside this conversion.

## Isolation Model

Canonical source fixtures, guest builds, acquired DLLs, hives, and manifests are
read-only inputs. A run records their path, hash, size, and modification time
before execution and verifies them afterward.

Isolation has three levels:

- Session fixtures validate canonical inputs and allocate one unique run root.
- Worker fixtures create one private rootfs/cache base per xdist worker.
- Function fixtures reset or create only the mutable paths declared by a test:
  registry overlays, cache records, output files, ports, and evidence.

Fixture families may be copied once per worker and cheaply reset between tests.
Tests that intentionally mutate binary bytes receive a dedicated copy, never a
link to a canonical file. No worker writes a shared result filename.

A worker seed is immutable after creation. Read-only files may be shared by
symlink or junction only when the test cannot write through that path. Mutable
files are real copies. Between nodes, the function fixture deletes each declared
mutable path and recopies it from the verified worker seed; it never truncates in
place or computes a best-effort reverse diff. Registry overlays, cache
directories, build outputs, and evidence directories are unique per node.
`host_tool` nodes always receive isolated output directories and cannot publish
into another node's seed. Fixture descriptors declare mutable paths and scope;
the central fixture owner, not the test body, performs reset and post-run checks.

The existing bounded `QLWinSingleTest` child-process boundary remains for tests
that need crash, timeout, or native-library isolation. An xdist worker schedules
the pytest node; it does not create another general-purpose inner worker pool.

`xdist_group` is reserved for a genuinely exclusive resource that cannot be
privatized, such as a fixed debugger port or host proxy. It must not serialize an
entire domain merely because tests historically shared one rootfs path. Every
grouped node also carries `exclusive_resource(name, reason)`; collection rejects
a group without a nonempty concrete resource and rationale, or one whose group
name disagrees with that resource. A pre-cutover audit reviews every remaining
exclusive group.

Successful worker sandboxes are deleted. Failed sandboxes are retained with the
node ID, backend, host lane, exact command, process exits, logs, elapsed time,
peak memory, and input fingerprints.

The Windows controller publishes
`build/test-runs/<run-id>/summary.json`. Windows node artifacts live below
`build/test-runs/<run-id>/windows/<worker>/<node-slug>/`. WSL node artifacts
live below `~/.cache/arm64emu/test-runs/<run-id>/linux/`; its lane summary is
copied into the controller run root. Receipt indexes map node IDs to artifact
paths, including for `--last-failed`.

Test execution never silently prunes failed evidence. An explicit
`Clean/Qiling/Test Evidence` task removes retained run roots after showing their
age and size. Successful node sandboxes are removed only after their result and
resource receipt have been durably included in the combined summary.

Each node receipt is JSON with schema version, run ID, semantic node ID,
outcome, host lane, backend, cost class, purpose tier, worker ID, UTC start/end,
wall-clock seconds, peak resident bytes, child process exits, sandbox path,
input-manifest hash, and retained artifact paths. Lane receipts add selected,
collected, executed, skipped, failed, and workload-row counts plus worker-limit
inputs. The controller writes the normalized union to
`build/test-runs/<run-id>/receipts.json` and references its hash from
`summary.json`.

Tests that explicitly exercise a failing child process declare its asserted
nonzero exit codes with `@pytest.mark.expected_child_exit_codes(...)`. Their
node receipts retain every observed child exit and include the validated codes;
the controller rejects undeclared or malformed nonzero exits. Old receipts
without this optional field retain the original fail-closed behavior.

## Parallel Scheduling

Each participating host lane uses two phase types:

1. `fast` uses xdist work stealing and a high adaptive worker count.
2. `host_tool` and `guest` use xdist load grouping and a conservative adaptive
   worker count.

For Smoke, fast and heavy phases may run concurrently after selection and
prerequisite validation if a reviewed non-fast node is selected. Overlapping
heavy workers (at most one per selected heavy node) keep their measured heavy
estimates; the fast wave gets the remaining logical processors and the fast
estimates that fit in the remaining available memory. A later fast wave may
reclaim the heavy share after the heavy phase has completed.

For the Windows Smoke fast-wave schedule, keep the two selected domains with
the largest node counts as separate waves and combine all remaining domains
into one deterministic wave. Break equal counts by first-seen domain order,
preserve node order within each wave, and order waves by their first selected
node. This bounds the current eight-domain Smoke run to three fast-phase
launches while retaining separate process pools for its two largest domains;
it does not change selection, worker allocation, or resource limits.

If either overlapping phase fails, cancel the other phase, stop launching
subsequent waves, retain failure evidence, and fail the lane. Already-started
heavy work is not represented as prevented. The lane supervises the combined
process tree against the existing per-process and aggregate memory limits and
waits for its owned children before publishing the failed result. Deep and
Certification retain ordered phases: a fast failure prevents the heavy phase
from starting.

Windows and WSL lanes share one controller-level CPU and memory budget; each
lane may not independently consume the machine-wide maximum.

Every pool, and every other parallel test runner, uses the lower of the logical
processor count (including SMT) and the number of measured per-worker memory
estimates that fit in the available physical memory measured at plan/launch
time, after the 512-MiB coordinator reserve. The heavy, fast and native CTest
estimates are derived from passing receipts and checked in with their
provenance (source receipts, percentile, per-backend distribution); the 3.5-GiB
per-process threshold remains the hard sampled guard. There is no fixed cap; an
explicit local override can only narrow the result. The sampled process-tree
limit is the measured available physical memory, passed from the controller to
the lane. Deep and Certification heavy waves hold 50 nodes per heavy worker, at
least 100, schedule measured heavy nodes longest first and deal known
large-memory nodes into different waves. Neither pool uses unbounded `-n auto`.

Use xdist's maintained scheduling hooks and `--dist worksteal` or
`--dist loadgroup`; do not introduce a project-specific scheduler unless the two
phase model is measured and shown insufficient. Set `--max-worker-restart=0` so
a native crash remains visible rather than being hidden by worker replacement.

Every node emits a local duration and peak-memory receipt. Receipts are inputs
to future worker-cap calibration and cost-class audits, not correctness results.
A test whose observed behavior consistently contradicts its declared cost class
must be reclassified through review.

## Prerequisite Preparation

Preparation is explicit, idempotent, and outside pytest execution.

- Existing Windows guest build, setup, and verify tasks remain the owners of
  Windows artifacts until cutover. The new controller invokes verify-only
  checks; it never performs acquisition or compilation during collection.
- `Setup/Qiling/Test/WSL` creates or updates the Linux-native virtual
  environment, both Unicorn configurations, and the rootfs cache. It writes a
  manifest containing distribution/kernel, Python, dependency, source, Unicorn,
  and rootfs identities.
- `Verify/Qiling/Test/WSL` is read-only and validates that manifest and all
  required files.

"Prepared fixtures" means every prerequisite named by the selected manifest is
present and matches its setup receipt. Smoke, Deep, and Certification run only
the read-only preflight. A missing or stale prerequisite fails before collection
with the exact setup/verify task needed to repair it. Test execution never
downloads packages or expands the sparse rootfs cache.

Setup and verify receipts use versioned JSON. The WSL receipt contains:

```json
{
  "schema": 1,
  "host": {"distribution": "Ubuntu-24.04", "kernel": "...", "arch": "x86_64"},
  "python": {"version": "...", "executable": "...", "packages_sha256": "..."},
  "source": {"parent": "...", "qiling": "...", "unicorn": "..."},
  "unicorn": [
    {"configuration": "Release", "path": "...", "sha256": "..."},
    {"configuration": "Debug", "path": "...", "sha256": "..."}
  ],
  "rootfs": {"commit": "...", "trees": [{"name": "...", "manifest_sha256": "..."}]}
}
```

`packages_sha256` hashes a normalized package/version lock. Each Unicorn
library is checked by path, hash, architecture, and import probe. Each rootfs
tree hash covers its relative path, type, size, and file hash rather than only
directory metadata. Any missing field, identity mismatch, downgrade, collision,
or unexpected extra mutable file is a hard verify failure. Setup may replace a
receipt only after a complete successful rebuild; verify never repairs it.

## Local Commands

Every command selects one backend explicitly.

### Qiling Tiers

- `Test/Qiling/Smoke/<Release|Debug>` runs every supported locally applicable `fast` node
  and any reviewed `host_tool` or `guest` nodes marked `smoke`. The runtime
  fixture collector verification is retained as a `host_tool` Smoke node. The
  complete command, including any
  naturally selected WSL nodes, must remain below five minutes on the current
  development machine with prepared fixtures.
- `Test/Qiling/Deep/<Release|Debug>` runs every supported locally applicable node
  except `certification`. It is intended for significant checkpoints rather than
  every edit.
- `Test/Qiling/Certification/<Release|Debug>` runs every supported locally
  applicable Qiling node, including exhaustive matrices and evidence publication. It is
  explicitly allowed to take hours.

Focused domain commands remain available as marker or path selections. They use
the same collection rules, isolation, host routing, and resource controller as
the aggregate tiers.

The supported controller interface is tier/backend plus optional `--domain`,
`--node`, or `--last-failed`; it translates those inputs into registered pytest
marker expressions for each host lane. Raw `pytest -m` and exact node IDs remain
available for expert debugging, but workspace tasks do not encode ad hoc `-k`
expressions. Expert pytest commands can still select ELF tests directly.
`--last-failed` selects node IDs from the previous combined receipt;
the new receipt links those IDs to newly retained evidence paths.

### Workspace Aggregates

- `Test/All/Smoke/<Release|Debug>` combines Qiling Smoke, Unicorn native CTest,
  and the selected Unicorn Python regressions.
- `Test/All/Deep/<Release|Debug>` combines Qiling Deep with the corresponding
  broader Unicorn checks.
- `Test/All/Certification/<Release|Debug>` combines Qiling Certification with
  all configured Unicorn checks.

Independent package commands may overlap only when the controller's global
resource budget permits it. Aggregate selection must execute each supported
Qiling node exactly once.

`--last-failed` and explicit node-ID selection are supported local conveniences.
Change-aware selection is not part of this feature. No command automatically
pairs Release and Debug.

## Smoke Coverage Contract

Smoke includes all supported fast contracts. The six previously selected real guest
representatives now belong to Deep:

- Windows ARM64 C `/MT`;
- Windows ARM64 C `/MD`;
- Windows ARM64 C++;
- ARM64EC Foundation;
- ARM64EC Runtime; and
- one compound ARM64EC exception topology.

These nodes retain their existing guest execution, fixtures, and assertions in
Deep. Their exclusion means Smoke no longer establishes a
real-guest vertical slice for those families; such integration failures are
detected by Deep or Certification. The compound node keeps its historical
`smoke` name, not a Smoke tier marker. ELF-loaded workloads are excluded from
all local tiers; raw-code Linux tests remain eligible.

Linux-host and optional-capability nodes are routed according to their host and
capability, not included or excluded merely because of WSL. Non-fast nodes may
be admitted to Smoke only by a reviewed selection change. A coverage-contract
test verifies the exact selection and that the six moved nodes remain in Deep.

`Qiling/tests/manifests/local-smoke.json` contains a schema version,
five-minute budget, required family names, and the exact semantic node IDs with
their host, cost class, fixture prerequisites, and coverage rationale. The
required family list includes the runtime collector. The selected markers and this manifest
must agree exactly at collection.

The disposition inventory must close before the Smoke manifest is finalized.
The coverage-contract test and exact-node execution must pass before timing is
measured. If WSL nodes are selected, both WSL pilot configurations must also
pass first.

The Smoke selection may change only through review with measured timing and
coverage rationale. Incidental file order or newly collected parameters cannot
silently expand the inner loop.

## Failure Policy

- Missing prerequisites for a selected tier are errors, not skips.
- A genuinely unavailable host or optional capability may skip only when its
  marker declares that boundary and supplies a stable reason.
- Unexpected xpasses fail.
- Collection mismatch, duplicate IDs, worker crashes, timeouts, leaked child
  processes, canonical-input changes, shared-output collisions, or failed
  cleanup fail the run.
- No test is automatically retried.
- A failed Smoke phase cancels its overlapping peer and prevents later waves;
  for ordered tiers, a failed fast phase prevents expensive execution.
- Existing explicit known limitations retain precise dispositions; they are not
  generalized into platform-wide skips.

The orchestrator reports separate collection, execution, workload-row, skip,
and certification-evidence counts. It never presents collection or profiling
completion as a passing correctness run.

## Migration And Cutover

Delivery is one user-visible cutover implemented through independently
verifiable internal stages:

1. Freeze the baseline inventory and disposition map.
2. Add pytest configuration, strict markers, collection validation, and support
   package boundaries without changing current workspace tasks.
3. Extract shared helpers and convert modules to native pytest.
4. Remove duplicate aggregators and move profiling/demo entry points outside
   discovery after their dispositions are reviewed.
5. Add worker sandboxing and Windows xdist phases.
6. Provision the WSL-native environment, Linux Unicorn builds, sparse rootfs
   cache, and host-routed phases.
7. Add duration/memory receipts and adaptive worker budgeting.
8. Establish and measure Smoke, Deep, Certification, and focused selectors.
9. Run equivalence and certification gates.
10. Switch all Qiling workspace tasks and maintained testing documentation
    together; remove obsolete unittest-only runner paths.

The old task graph remains the supported fallback until every cutover gate
passes. Partial conversion commits may exist, but users do not receive a mixed
permanent interface.

During migration, compatibility collection of `unittest.TestCase` is permitted
only through internal migration commands. Existing workspace tasks continue to
run the old suite. Cutover is blocked until an AST/static gate finds no Qiling
correctness `TestCase` subclasses, `subTest`, `addCleanup`, `unittest.main`, or
unittest skip decorators. `unittest.mock` may remain as a mocking library.

`Qiling/tests/tools/check_native_pytest.py` performs that gate over collected
`Qiling/tests/test_*.py` modules and any configured test package. It is run by
pre-cutover validation and remains in the fast contracts afterward. Direct
`pytest.mark.skip`, `pytest.mark.skipif`, and ad hoc `pytest.skip()` in test
bodies are rejected. Central prerequisite fixtures may skip only for declared
host/capability markers. Known supported defects use strict xfail with a stable
tracked limitation ID; unexpected xpass therefore fails.

## Cutover Gates

Cutover requires all of the following:

- Every baseline correctness case has one reviewed disposition.
- Both configuration-specific WSL pilot runs pass before Linux-host nodes are
  admitted to aggregate tasks.
- Full Windows and WSL `pytest --collect-only` passes with deterministic,
  duplicate-free node IDs.
- Every collected node has exactly one cost class and valid tier/host markers.
- All supported, locally available converted tests pass on both explicitly
  selected host backend configurations at least once.
- The full 72-row ARM64EC compound exception certification passes on Release and
  Debug after conversion.
- Three consecutive prepared-fixture Smoke runs per backend, including any
  naturally selected WSL smoke nodes, each finish below five minutes.
- Canonical inputs remain byte-for-byte unchanged through every acceptance run.
- Worker crash, timeout, leak, collision, and mutation negative controls are
  observed to fail the owning gate.
- The new aggregate task graph selects each supported Qiling node exactly once.
- [test-writing-practices.md](../../test-writing-practices.md) describes native
  pytest fixtures, parametrization, markers, isolation, xdist safety, WSL
  routing, and evidence expectations.
- [testing-overview.md](../../testing-overview.md) matches actual collection,
  marker/tier ownership, prerequisites, unique node counts, and measured local
  durations.

Cutover gates are ordered. Inventory/dispositions and stable collection close
first; WSL pilots close before Linux nodes enter aggregates; the exact Smoke
manifest and coverage contract close before timing. The timing gate measures
controller wall-clock time from read-only prerequisite preflight through final
combined summary, including WSL launch, and excluding setup/build acquisition.
All three consecutive runs for each backend must individually finish in less
than 300 seconds; averages or best-of-three results do not qualify. Runs use the
same recorded machine profile and prepared inputs, with no manual warm-up or
source changes between them.

## Documentation Contract

Maintained documentation is generated or checked against actual collection and
task definitions rather than manually inferred totals.

The test-writing guide must teach contributors how to:

- choose the owning package and smallest useful test layer;
- assign exactly one cost marker and appropriate tier/host capabilities;
- use native pytest fixtures and semantic parametrization;
- keep collection side-effect-free and xdist-safe;
- isolate mutable guest state and retain failed evidence;
- preserve native execution and completion oracles; and
- select focused, Smoke, Deep, or Certification commands.

The testing overview must record:

- unique node counts rather than imported discovery entries;
- cost, tier, domain, host, and prerequisite ownership;
- measured durations and resource envelopes;
- Windows and WSL setup boundaries; and
- the distinction between tests, workload rows, skips, and certification
  evidence.

Historical plans and evidence keep the runner names and counts that were true
when they were produced.

## Risks And Mitigations

- **Migration silently loses assertions:** require the reviewed disposition map
  and mutation-sensitive equivalence before deleting old cases.
- **Parallel tests corrupt shared fixtures:** make canonical inputs read-only,
  isolate every mutable path, and verify fingerprints after runs.
- **Too many workers make tests slower:** use separate fast/heavy phases, a
  shared host budget, measured memory receipts, and a conservative initial cap.
- **WSL diverges from the current working tree:** read current sources directly
  and keep only generated state in Linux-native caches; record source identity
  in every receipt.
- **WSL behavior is mistaken for generic Linux certification:** document WSL 2,
  kernel, distribution, Python, Unicorn build, and fixture identities in the
  local receipt.
- **Optional tools create false green skips:** selected missing prerequisites
  fail unless an explicit capability boundary allows a stable skip.
- **End-to-end tests erase useful unit coverage:** deduplicate only equivalent
  contracts, never merely overlapping execution paths.
- **The new runner becomes another framework:** use pytest and xdist extension
  points; keep project orchestration limited to host routing, isolation,
  resources, and evidence.

## Completion Boundary

This feature is complete only when the old Qiling unittest task interface has
been replaced, all cutover gates pass, the under-five-minute Smoke target is
measured on both backends, WSL-routed nodes execute in their natural groups, and
the maintained testing documents match the actual collected suite.

CI remains out of scope. A later CI design may consume the same markers and
isolation contracts, but it must not retroactively define or weaken this local
developer workflow.