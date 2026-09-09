# Arm64Emu

Windows x64 development workspace for Qiling and its local Unicorn backend.
The `Qiling/` and `Unicorn/` Git submodules record independent upstream revisions.

## Prerequisites

- Git, PowerShell 7 (`pwsh`), and x64 Python 3.13 with the `py` launcher.
- Visual Studio 2022 Community with C++ build tools, a Windows SDK, and its
  bundled CMake. Adjust the executable paths in [.vscode/tasks.json](.vscode/tasks.json)
  for other Visual Studio installations.
- Internet access for initial Python dependencies and Qiling rootfs fixtures.

After cloning this parent repository, initialize its source submodules:

```powershell
git submodule update --init
```

Open this root folder in VS Code. Build output goes into `build/`, and the
shared Python environment goes into `.venv/`; neither is tracked by Git.

## Tasks

| Task | Result |
| --- | --- |
| `Build/Unicorn/Release` / `Build/Unicorn/Debug` | Build only the native Unicorn backend. |
| `Build/Qiling/Release` / `Build/Qiling/Debug` | Install editable Qiling and its dependencies, and verify the existing local backend without building Unicorn. Requires the matching Unicorn configuration to have been built once. |
| `Build/All/Release` / `Build/All/Debug` | Build Unicorn first, then prepare and verify Qiling. Release is the default build. |
| `Test/Release` / `Test/Debug` | Run Unicorn's native CTest suite, seven Qiling CPU-model checks, and dynamic/static ARM64 Linux ELF tests. Release is the default test. |
| `Run/Release` / `Run/Debug` | Build and run the native Unicorn ARM64 sample, then Qiling's ARM64 Linux Hello World using the same backend configuration. |
| `Setup/Qiling rootfs` | Initialize Qiling's nested rootfs submodule at its recorded revision; test and Qiling run tasks invoke this automatically. The initial download can be large. |
| `Clean/Release` / `Clean/Debug` | Remove native outputs for that configuration, retaining sources and the Python environment. |

`Build/Release` and `Build/Debug` remain aliases for the corresponding
`Build/All/*` tasks. Separate `Test/Unicorn/*`, `Test/Qiling/*`, and
`Run/Unicorn/*` / `Run/Qiling/*` tasks are also available. Test and run tasks
still build their prerequisites automatically. The original native x86-64
sample and sample-picker tasks remain available.

The combined tests are focused integration checks, not Qiling's complete
multi-platform suite. Qiling's sample should print `Hello, World!`; no ARM64
hardware or Linux VM is needed.

## Local Backend

Upstream Qiling pins the packaged Unicorn dependency to `2.1.3`. Setup respects
that metadata when installing dependencies, without editing either submodule.
The root tasks explicitly override runtime imports with
`PYTHONPATH=Unicorn/bindings/python` and select `build/Release` or `build/Debug`
through `LIBUNICORN_PATH`, so they execute the checked-out Unicorn sources
instead of the dependency wheel. Outside these tasks, set both variables to
absolute workspace paths to select the same local backend.

Build verification checks Qiling's editable import, Unicorn's source import,
the actual DLL loaded by ctypes, and ARM64 support. `pip check` validates the
installed dependency metadata; the integration tests exercise compatibility
with the overridden source backend. This does not establish compatibility with
Qiling's entire supported platform set.

To verify an existing build without reinstalling Python dependencies:

```powershell
& ./.vscode/setup.ps1 -Configuration Release -VerifyOnly
& ./.vscode/setup.ps1 -Configuration Debug -VerifyOnly
```

The build tasks do not fetch or reset the source submodules. Their gitlinks
record commits, not uncommitted edits: commit and publish submodule changes
separately before recording updated revisions in the parent repository.