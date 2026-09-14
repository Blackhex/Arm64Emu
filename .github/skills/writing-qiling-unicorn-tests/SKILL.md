---
name: writing-qiling-unicorn-tests
description: 'Use when adding, updating, or reviewing tests for Qiling or Unicorn in the Arm64Emu workspace, including regression coverage for CPU emulation, Python bindings, loaders, Windows ARM64 runtimes, fixtures, or DLL caches.'
---

# Write Qiling and Unicorn Tests

Apply the repository's test-writing practices to the requested change. This
skill routes to the maintained guide; it does not replace or duplicate it.

## Required Reference

Before selecting a test location or editing tests, read
[test-writing practices](../../../docs/test-writing-practices.md) in full.
Resolve links relative to this skill directory, not the terminal's working
directory. The workspace root is three directories above this file.

If the guide is missing or unreadable, report the missing prerequisite before
making test changes; do not invent its contents. Consult the
[testing overview](../../../docs/testing-overview.md) when suite ownership,
coverage or task selection is unclear. Confirm current source and runner
definitions rather than treating inventory counts as permanent facts.

## Choose the Test Layer

| Contract | Preferred test |
| --- | --- |
| Unicorn CPU or C API behavior | Existing architecture/shared C Acutest suite |
| Python conversion, callback exceptions or object lifetime | Unicorn Python binding/regression test |
| Qiling loader, ABI, OS, fixture or guest-runtime behavior | Existing Qiling Python unittest class and helpers |

The test language is independent of the guest language. C and Python tests
can exercise the same native engine; Python-specific binding contracts need
Python coverage. Follow the relevant binding's framework for other languages.

## Workflow

1. Before editing, state **Owner/language**, **Contract/fixture architecture**,
   **Observable oracle**, and **Next check** (exact selector and backend).
   Ground these in the nearest implementation, test/helper and runner.
2. Extend the nearest suitable suite. For a bug fix, demonstrate the intended
   failure before implementation, then rerun the same check after the change.
   For a review-only request, report findings without editing.
3. Apply the guide's assertion, fixture, mock, cleanup and acceptance rules.
   For cache reconstruction, assert per-process command-line contents and
   preserved cache bytes. If the fixture deliberately pads the heap, also
   assert the expected pointer change. Otherwise, equal guest virtual
   addresses are valid.
4. Verify registration and selection: C `TEST_LIST`/CTest or Python unittest
   method/class/module. Inspect [workspace tasks](../../../.vscode/tasks.json)
   for required environments and compatibility selections. Static C, dynamic C
   and C++ Windows tasks are separate; the default task does not include them.
   Do not broaden task selections without user approval.
5. Run the focused check, enclosing tests and affected integration selections
   in that order, scaling to the change. Use the guide's configuration and
   cache requirements; preserve unrelated work and immutable source fixtures.
6. Finish with changed tests, observed failure/pass evidence, exact commands,
   backend and fixture identities where relevant, skips and unrun checks.
   Complete the guide's review checklist before claiming completion.

## Common Mistakes

- Choosing a language from the guest binary instead of the API under test.
- Replacing native behavior with a mock, or accepting output without termination.
- Changing A72 to MAX, adding a skip, or weakening an assertion to obtain a pass.
- Treating discovery, cached prior results or profiling completion as a test run.

For examples and executable commands, use the guide's linked source cases and
runner examples. Keep detailed practices there so future updates apply here.
