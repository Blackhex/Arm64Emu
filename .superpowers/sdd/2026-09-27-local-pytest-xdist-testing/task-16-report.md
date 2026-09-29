# Task 16 Report: Linux-Host and Optional-Capability pytest Migration

## Result

- Parent base: `e44274e1cef1a91ec148bb6ef037c487e428ef77`
- Qiling base: `59a9685442461c0e4fb5f32ee67bfedaf6ad6461`
- Unicorn revision: `8e9c1125296fa0631e48cbcc76be1a8b5f9fa745`
- Qiling commit: `5a63e98e880a72d6588f88f51b5d940f1d2dc277`
- Qiling commit message: `test: route Linux host contracts through WSL`
- Parent integration commit: `build: verify WSL Qiling test prerequisites` (this commit)
- Manifest: 25 Android, kernel-proxy, and r2 entries changed to native. The four Task 16 modules expose 28 distinct native IDs including the three already-native pathutils entries.

## WSL Setup and Identity

Provisioning and verification used the requested commands from the parent worktree:

```powershell
& .\.vscode\setup-qiling-wsl-tests.ps1 -InstallSystemPackages -Rebuild
& .\.vscode\setup-qiling-wsl-tests.ps1 -VerifyOnly
```

The final immutable receipt is `/root/.cache/arm64emu/local-pytest-xdist-testing/setup-receipt.json` and records:

- Ubuntu-24.04, WSL2 kernel `6.18.33.2-microsoft-standard-WSL2`, x86-64.
- Python `3.12.3`, pytest `8.4.2`, pytest-xdist `3.8.0`, and psutil `7.2.2`.
- Python package-lock SHA-256 `82a1b33bda4e169c583440bd0ff4f685621724dcc1deb04d1a272b984ad3c709`.
- Release `libunicorn.so` SHA-256 `82462eb218a2762dce0b2be37188a13aaf40f3ab0fd4e9805fe58d3bba492642`.
- Debug `libunicorn.so` SHA-256 `029051bf70a0eaef06c3c6ae9fdd56da2afeb655d4b934adc9100b4fb6834dc1`.
- Rootfs commit `f71f45fe1a39d58d8b8cae717f55cebeb37f63c7`.
- Canonical Android tree: 127 entries, SHA-256 `141af84d1da69bda3c19a97be62d660ad9e5c9cd8c31758d25691854f71b92b4`.
- Canonical x8664 Linux tree: 51 entries, SHA-256 `62b1c1224939cefd1329ca4303c421d27b85145240f89a9ceecf4a39e2d0cda9`.

Live setup exposed and test-first repaired these prerequisite defects: Windows path escaping at the `wslpath` boundary, PowerShell `$HOME` collision, Bash-variable expansion through `wsl.exe`, missing psutil declaration, missing source `PYTHONPATH`, absent CMake configure phases, PyPI Qiling replacing the local worktree, linked-worktree Git metadata translation, and JSON booleans embedded as Python source.

## Baseline and RED

The committed unittest selectors were run inside WSL against both Release and Debug before conversion:

- Android: 2 passed on each backend.
- Kernel proxy: 20 passed and 1 errored on each backend. `test_ptr_out_writes_back_to_guest_memory` closed proxy-process descriptors in the test process and raised `OSError: [Errno 9] Bad file descriptor`.
- POSIX path conversion: 1 passed on each backend.
- r2: 2 skipped on each backend with the old `libr is missing` class-level reason.

After changing the cohort manifest rows to `native`, the scoped AST gate rejected the expected `unittest.TestCase`, lifecycle, skip, assertion, cleanup, and cross-test-import constructs. No production emulation behavior was changed to obtain GREEN.

## Conversion and Routing

- Android now has two top-level native pytest nodes, routed as `guest + host_linux + domain_linux_host + requires_rootfs("arm64_android6.0")`.
- Kernel IPC and pointer-size contracts are top-level `fast + domain_core` nodes and are host-neutral.
- The remaining 19 kernel nodes are `guest + host_linux + domain_linux_host + requires_rootfs("x8664_linux")`, with deterministic proxy teardown.
- r2 has two `guest + domain_core + requires_r2` nodes and no host marker. Missing `r2libr` skips only at that capability boundary with the stable reason `requires_r2 capability is unavailable: r2libr is not installed`.
- POSIX path remains `fast + host_linux + domain_core`.
- Collection manifests now record `requires_r2` independently from cost, host, domain, and tier.

The kernel pointer-out conversion removed invalid local `os.close()` calls because the returned descriptors belong to the proxy process. Native Release execution consequently passed all 21 kernel nodes while preserving the test's actual pointer-marshalling contract.

## Sensitivity Check

A reversible empty-output fault was applied separately to the no-proxy baseline and the owning x86-64 ELF hello node:

- `TestKernelProxy::test_no_proxy_no_change` rejected the fault.
- `TestElf::test_elf_linux_x8664` still passed.

The contracts are therefore not equivalent, so the no-proxy baseline remains a separate WSL-routed guest node.

## WSL Pilots

Both pilots invoked `tests/tools/run_pytest_lane.py` with `--host linux --tier deep --heavy-workers 1 --fast-workers 4 --migration-compat` and the same eight receipt-bound node IDs. Release used `LIBUNICORN_PATH=.../build/Release`; Debug used `.../build/Debug`.

- Release receipt: `/root/.cache/arm64emu/local-pytest-xdist-testing/results/task16-release/lane.json`, run `62e4e91f7c7847d8a1569b2b701420fd`.
- Debug receipt: `/root/.cache/arm64emu/local-pytest-xdist-testing/results/task16-debug/lane.json`, run `bd394efb413e4a90864ecc87bbf4788f`.
- Each selected, collected, and executed exactly 8 nodes: 8 passed, 0 failed, 0 skipped.
- Release and Debug node ID sets and outcomes are identical.
- All seven guest nodes ran on `gw0`, proving the one-heavy-worker constraint; the fast path node ran in the fast pool.
- Every node receipt has `child_exits=[]` and `sandbox=""`; no child or sandbox was retained.
- Post-pilot `-VerifyOnly` passed, revalidating source, backend, package lock, rootfs, and pilot identities.

## Other GREEN Evidence

- Native Android Release: 2 passed.
- Native kernel Release: 21 passed.
- Native r2 capability check: 2 skipped at the declared boundary.
- Windows `-n 4` controls: 2 pure kernel nodes passed and 2 r2 nodes skipped at the declared boundary.
- Marker and WSL contract suites: 75 passed.
- Two independent WSL collections: 28 nodes each, identical SHA-256 `d6e4e654eac6f3c176399b5b21383d4c6b86db533f042d9b36ee0d49cb618ae2`.
- Manifest replacement IDs versus live collection: 28 expected, 28 actual, 0 missing, 0 unexpected.
- Manifest semantic diff: 1,564 entries before and after; exactly 25 intended rows changed; no unrelated rows added, removed, or modified.
- Scoped native AST gate: 0 violations.
- Inventory contracts: 9 passed. The one all-legacy assertion remains intentionally deselected until atomic cutover because Tasks 13-16 now contain native rows while unittest workspace tasks remain authoritative.
- Editor diagnostics: no errors in any changed source or wrapper file.
- Parent and Qiling `git -c core.whitespace=cr-at-eol diff --check`: passed.

## Changed Files

Qiling commit:

- `tests/test_android.py`
- `tests/test_kernel_proxy.py`
- `tests/test_r2.py`
- `tests/manifests/pytest-migration.json`
- `tests/support/wsl.py`
- `tests/test_pytest_wsl.py`
- `tests/support/markers.py`
- `tests/conftest.py`
- `tests/test_pytest_markers.py`
- `tests/tools/setup_wsl_tests.py`

Parent integration commit:

- `.vscode/setup-qiling-wsl-tests.ps1`
- `Qiling` gitlink
- `.superpowers/sdd/2026-09-27-local-pytest-xdist-testing/task-16-report.md`

`tests/test_pathutils.py` required no source change: its three manifest rows and POSIX node classification were already native and correct.