# Task 3 Report: per-instance native CRT dispatch and actual-return API observers

## Status

DONE

## What I Implemented

- Added opt-in ARM64 native CRT policy parsing on `QlOsWindows` with per-instance `native_crt_modules`, validated positive `native_crt_init_timeout`, and non-ARM64 rejection.
- Added per-process native CRT image registration and actual-address eligibility checks in the PE loader, based on validated loaded image ownership and executable ranges, without serializing policy state into cache entries.
- Updated Windows import dispatch precedence so explicit CALL overrides still win, native CRT addresses bypass Python substitutes, and unknown non-native ARM64 APIs remain strict.
- Added typed native ENTER/EXIT observer support using `winsdkapi` prototype metadata, actual native return observation, stack/thread matching, LIFO return handling, and scoped cleanup.
- Wrapped `QlOsWindows.run()` in `native_api_observer_scope()` so unfinished observations are discarded on normal completion, exceptions, or early stops.
- Extended `test_windows_arm64_dynamic_crt.py` with the required native policy, ownership, override, observer, cleanup, cache, strictness, and LIFO-order tests.
- Added `Qiling/examples/profiles/windows_arm64_md.ql` with the Task 3 `[WINDOWS]` native CRT opt-in settings.

## TDD Evidence

### RED

Command:

```powershell
$workspace = 'C:/Projekty/Arm64Emu'
$python = Join-Path $workspace '.venv/Scripts/python.exe'
$env:ARM64EMU_WORKSPACE = $workspace
$env:PYTHONPATH = Join-Path $workspace 'Unicorn/bindings/python'
$env:LIBUNICORN_PATH = Join-Path $workspace 'build/Release'
$env:QL_WINDOWS_ARM64_SAMPLE = Join-Path $workspace 'build/guests/arm64_windows/hello.exe'
$env:QL_WINDOWS_ARM64_ROOTFS = Join-Path $workspace 'Qiling/examples/rootfs/arm64_windows'
$env:QL_WINDOWS_ARM64_MD_SAMPLE = Join-Path $workspace 'build/guests/arm64_windows_md/hello.exe'
$env:QL_WINDOWS_ARM64_MD_ROOTFS = Join-Path $workspace 'Qiling/examples/rootfs/arm64_windows_md'
$env:QL_WINDOWS_ARM64_MD_UCRT = Join-Path $workspace 'build/windows11-arm64-23h2-ucrt/ucrtbase.dll'
Remove-Item Env:QL_FAST_TEST -ErrorAction SilentlyContinue
& $python -c "import os; from pathlib import Path; import qiling, unicorn; from unicorn.unicorn_py3.unicorn import uclib; root=Path(os.environ['ARM64EMU_WORKSPACE']).resolve(); assert Path(qiling.__file__).resolve().is_relative_to(root/'Qiling'); assert Path(unicorn.__file__).resolve().is_relative_to(root/'Unicorn'); assert Path(uclib._name).resolve().samefile(Path(os.environ['LIBUNICORN_PATH'])/'unicorn.dll'); print('Local runtime verified')"
Push-Location (Join-Path $workspace 'Qiling/tests')
try { & $python -m unittest -v test_windows_arm64_dynamic_crt.NativeCrtPolicyTests }
finally { Pop-Location }
```

Relevant output:

```text
Local runtime verified
...
AttributeError: 'QlLoaderPE' object has no attribute 'register_native_crt_image'
...
AttributeError: 'QlLoaderPE' object has no attribute 'is_native_crt_address'
...
AttributeError: type object 'QlOsWindows' has no attribute 'parse_native_crt_modules'
...
Ran 12 tests in 0.116s

FAILED (errors=14)
```

Why this failure was expected:

- The new tests targeted APIs and policy/observer behavior that did not exist yet: native policy parsing, per-image native registration, actual-address ownership checks, and native observer support.

### GREEN

Command:

```powershell
$workspace = 'C:/Projekty/Arm64Emu'
$python = Join-Path $workspace '.venv/Scripts/python.exe'
$env:ARM64EMU_WORKSPACE = $workspace
$env:PYTHONPATH = Join-Path $workspace 'Unicorn/bindings/python'
$env:LIBUNICORN_PATH = Join-Path $workspace 'build/Release'
$env:QL_WINDOWS_ARM64_SAMPLE = Join-Path $workspace 'build/guests/arm64_windows/hello.exe'
$env:QL_WINDOWS_ARM64_ROOTFS = Join-Path $workspace 'Qiling/examples/rootfs/arm64_windows'
$env:QL_WINDOWS_ARM64_MD_SAMPLE = Join-Path $workspace 'build/guests/arm64_windows_md/hello.exe'
$env:QL_WINDOWS_ARM64_MD_ROOTFS = Join-Path $workspace 'Qiling/examples/rootfs/arm64_windows_md'
$env:QL_WINDOWS_ARM64_MD_UCRT = Join-Path $workspace 'build/windows11-arm64-23h2-ucrt/ucrtbase.dll'
Remove-Item Env:QL_FAST_TEST -ErrorAction SilentlyContinue
Push-Location (Join-Path $workspace 'Qiling/tests')
try {
    & $python -m unittest -v test_windows_arm64_dynamic_crt.NativeCrtPolicyTests
    if ($LASTEXITCODE -ne 0) { throw 'Native dispatch or observer contract failed.' }
    & $python -m unittest -v test_windows_arm64.WindowsArm64LoaderTests test_windows_arm64.WindowsSelectorTests test_pe.PETest.test_pe_win_x8664_customapi
    if ($LASTEXITCODE -ne 0) { throw 'Default hook or selector regression failed.' }
} finally { Pop-Location }
```

Relevant output:

```text
test_api_observers_surround_real_native_execution ... ok
test_cached_image_does_not_inherit_native_policy ... ok
test_default_policy_and_os_owner_still_use_python_hooks ... ok
test_enter_stop_never_schedules_an_exit ... ok
test_exit_override_applies_after_the_native_return ... ok
test_explicit_call_override_wins ... ok
test_native_ordinal_needs_no_python_prototype_without_observers ... ok
test_opted_in_resolved_crt_owner_runs_native_code ... ok
test_policy_rejects_non_crt_and_path_entries ... ok
test_return_observers_match_stack_and_use_lifo_order ... ok
test_unfinished_native_exit_observer_is_discarded ... ok
test_unknown_os_api_stays_strict ... ok
test_wrong_machine_never_registers_native_eligibility ... ok

Ran 13 tests in 0.206s

OK
...
Ran 21 tests in 56.985s

OK
```

## Other Validation

Command:

```powershell
git -C (Join-Path $workspace 'Qiling') diff --check
git -C (Join-Path $workspace 'Qiling') status --short -- qiling/loader/pe.py qiling/os/windows/windows.py qiling/os/windows/fncc.py tests/test_windows_arm64_dynamic_crt.py examples/profiles/windows_arm64_md.ql
```

Relevant output:

```text
M qiling/loader/pe.py
M qiling/os/windows/fncc.py
M qiling/os/windows/windows.py
M tests/test_windows_arm64_dynamic_crt.py
?? examples/profiles/windows_arm64_md.ql
```

## Files Changed

- `Qiling/qiling/loader/pe.py`
- `Qiling/qiling/os/windows/windows.py`
- `Qiling/qiling/os/windows/fncc.py`
- `Qiling/tests/test_windows_arm64_dynamic_crt.py`
- `Qiling/examples/profiles/windows_arm64_md.ql`

## Commit

- `73de9606` `feat(windows): opt ARM64 CRT modules into native execution`

## API Decisions And Adaptations

- Added the brief-required `ql_api_cc` and `ql_api_params` metadata to `winsdkapi` wrappers, while also leaving the first internal metadata attributes in place to avoid accidental breakage during this task's iteration.
- `parse_native_crt_modules()` additionally rejects path-like entries such as `../ucrtbase.dll` so the required path-entry policy test fails early and clearly.
- Native return observations use token-keyed frame records rather than `(retaddr, thread, sp)` map keys so multiple pending frames at the same return address can coexist and be processed in LIFO order.
- Hook cleanup is performed via `_prune_native_return_hooks()` after return processing and at scope exit. This preserves the required scoped cleanup and avoids mutating the live Unicorn address-hook list while it is being iterated.
- Native observer parameter rewrites preserve raw values when unchanged and allocate replacement heap-backed buffers for `STRING`, `WSTRING`, and `GUID` replacements using the existing emulated process heap.

## Self-Review

- The implementation stays inside the task boundary: no Task 4 DllMain wrapping, no cache format changes, no policy serialization, and no permissiveness changes for unknown non-native APIs.
- Focused native policy tests and the required neighboring dispatch regressions both pass on the local Release backend.

## Concerns

- No blocking concerns.
- Git warned that `tests/test_windows_arm64_dynamic_crt.py` and `examples/profiles/windows_arm64_md.ql` will normalize `CRLF` to `LF` on future Git operations; this did not affect the current validation or commit.

## Fix Round 1/5: redirected ENTER passes effective address to EXIT

### Scope

- Fixed only the reviewer finding that queued native EXIT observers received the original import address after an ENTER override redirected execution.
- Touched only `Qiling/qiling/os/windows/windows.py` and `Qiling/tests/test_windows_arm64_dynamic_crt.py`.

### RED

Command:

```powershell
& {
    $ErrorActionPreference = 'Stop'
    $workspace = 'C:/Projekty/Arm64Emu'
    $python = Join-Path $workspace '.venv/Scripts/python.exe'
    $env:ARM64EMU_WORKSPACE = $workspace
    $env:PYTHONPATH = Join-Path $workspace 'Unicorn/bindings/python'
    $env:LIBUNICORN_PATH = Join-Path $workspace 'build/Release'
    $env:QL_WINDOWS_ARM64_SAMPLE = Join-Path $workspace 'build/guests/arm64_windows/hello.exe'
    $env:QL_WINDOWS_ARM64_ROOTFS = Join-Path $workspace 'Qiling/examples/rootfs/arm64_windows'
    $env:QL_WINDOWS_ARM64_MD_SAMPLE = Join-Path $workspace 'build/guests/arm64_windows_md/hello.exe'
    $env:QL_WINDOWS_ARM64_MD_ROOTFS = Join-Path $workspace 'Qiling/examples/rootfs/arm64_windows_md'
    $env:QL_WINDOWS_ARM64_MD_UCRT = Join-Path $workspace 'build/windows11-arm64-23h2-ucrt/ucrtbase.dll'
    Remove-Item Env:QL_FAST_TEST -ErrorAction SilentlyContinue
    & $python -c "import os; from pathlib import Path; import qiling, unicorn; from unicorn.unicorn_py3.unicorn import uclib; root=Path(os.environ['ARM64EMU_WORKSPACE']).resolve(); assert Path(qiling.__file__).resolve().is_relative_to(root/'Qiling'); assert Path(unicorn.__file__).resolve().is_relative_to(root/'Unicorn'); assert Path(uclib._name).resolve().samefile(Path(os.environ['LIBUNICORN_PATH'])/'unicorn.dll'); print('Local runtime verified')"
    Push-Location (Join-Path $workspace 'Qiling/tests')
    try { & $python -m unittest -v test_windows_arm64_dynamic_crt.NativeCrtPolicyTests.test_redirected_enter_passes_effective_address_to_exit }
    finally { Pop-Location }
}
```

Relevant output:

```text
Local runtime verified
test_redirected_enter_passes_effective_address_to_exit (test_windows_arm64_dynamic_crt.NativeCrtPolicyTests.test_redirected_enter_passes_effective_address_to_exit) ... FAIL

======================================================================
FAIL: test_redirected_enter_passes_effective_address_to_exit (test_windows_arm64_dynamic_crt.NativeCrtPolicyTests.test_redirected_enter_passes_effective_address_to_exit)
----------------------------------------------------------------------
Traceback (most recent call last):
  File "C:\Projekty\Arm64Emu\Qiling\tests\test_windows_arm64_dynamic_crt.py", line 343, in test_redirected_enter_passes_effective_address_to_exit
    self.assertEqual(observed, [(alternate, 9)])
AssertionError: Lists differ: [(1644171264, 9)] != [(1644171328, 9)]

Ran 1 test in 0.015s

FAILED (failures=1)
```

Why this failure was expected:

- Native execution followed the redirected guest PC and returned `9`, but the queued EXIT observer still received the original import entry address instead of the effective redirected address.

### GREEN

Command:

```powershell
& {
    $ErrorActionPreference = 'Stop'
    $workspace = 'C:/Projekty/Arm64Emu'
    $python = Join-Path $workspace '.venv/Scripts/python.exe'
    $env:ARM64EMU_WORKSPACE = $workspace
    $env:PYTHONPATH = Join-Path $workspace 'Unicorn/bindings/python'
    $env:LIBUNICORN_PATH = Join-Path $workspace 'build/Release'
    $env:QL_WINDOWS_ARM64_SAMPLE = Join-Path $workspace 'build/guests/arm64_windows/hello.exe'
    $env:QL_WINDOWS_ARM64_ROOTFS = Join-Path $workspace 'Qiling/examples/rootfs/arm64_windows'
    $env:QL_WINDOWS_ARM64_MD_SAMPLE = Join-Path $workspace 'build/guests/arm64_windows_md/hello.exe'
    $env:QL_WINDOWS_ARM64_MD_ROOTFS = Join-Path $workspace 'Qiling/examples/rootfs/arm64_windows_md'
    $env:QL_WINDOWS_ARM64_MD_UCRT = Join-Path $workspace 'build/windows11-arm64-23h2-ucrt/ucrtbase.dll'
    Remove-Item Env:QL_FAST_TEST -ErrorAction SilentlyContinue
    Push-Location (Join-Path $workspace 'Qiling/tests')
    try { & $python -m unittest -v test_windows_arm64_dynamic_crt.NativeCrtPolicyTests.test_redirected_enter_passes_effective_address_to_exit }
    finally { Pop-Location }
}
```

Relevant output:

```text
test_redirected_enter_passes_effective_address_to_exit (test_windows_arm64_dynamic_crt.NativeCrtPolicyTests.test_redirected_enter_passes_effective_address_to_exit) ... ok

Ran 1 test in 0.014s

OK
```

### Covering Test Slice

Command:

```powershell
& {
    $ErrorActionPreference = 'Stop'
    $workspace = 'C:/Projekty/Arm64Emu'
    $python = Join-Path $workspace '.venv/Scripts/python.exe'
    $env:ARM64EMU_WORKSPACE = $workspace
    $env:PYTHONPATH = Join-Path $workspace 'Unicorn/bindings/python'
    $env:LIBUNICORN_PATH = Join-Path $workspace 'build/Release'
    $env:QL_WINDOWS_ARM64_SAMPLE = Join-Path $workspace 'build/guests/arm64_windows/hello.exe'
    $env:QL_WINDOWS_ARM64_ROOTFS = Join-Path $workspace 'Qiling/examples/rootfs/arm64_windows'
    $env:QL_WINDOWS_ARM64_MD_SAMPLE = Join-Path $workspace 'build/guests/arm64_windows_md/hello.exe'
    $env:QL_WINDOWS_ARM64_MD_ROOTFS = Join-Path $workspace 'Qiling/examples/rootfs/arm64_windows_md'
    $env:QL_WINDOWS_ARM64_MD_UCRT = Join-Path $workspace 'build/windows11-arm64-23h2-ucrt/ucrtbase.dll'
    Remove-Item Env:QL_FAST_TEST -ErrorAction SilentlyContinue
    Push-Location (Join-Path $workspace 'Qiling/tests')
    try { & $python -m unittest -v test_windows_arm64_dynamic_crt.NativeCrtPolicyTests }
    finally { Pop-Location }
}
```

Relevant output:

```text
Ran 14 tests in 0.219s

OK
```

### Change

- Added `test_redirected_enter_passes_effective_address_to_exit` to prove alternate guest code executes and EXIT receives that effective address.
- Changed the queued native return frame in `observe_native_api()` to store `next_address` instead of the original import entry address.

### Commit

- `48fde9e0` `fix(windows): preserve redirected native exit address`