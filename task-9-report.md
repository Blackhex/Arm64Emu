# Task 9 report

Implemented the Windows TSVC workspace integration and test policy.

## Changes

- Added the TSVC build, native/ARM64EC setup and verify, Release/Debug run, and
  Release/Debug Qiling domain tasks.
- Added the TSVC build to both Qiling test-build aggregates and preserved the
  single existing hardware-golden collection task.
- Registered selected-only verify descriptors for `arm64_windows_tsvc` and
  `arm64ec_windows_tsvc`.
- Added exact task, fixture, domain, tier, and synthetic-node policy coverage.
- Registered all missing TSVC fast contracts in the exact Smoke manifest.

Qiling policy commit: `9abb8e7b`.

## TDD and verification

- RED: Release `Release-4269eb0660924d32a79d6dc61dcdbda1` failed on the
  missing TSVC tasks and fixture descriptors.
- Exact policy: Release `Release-98136d5137f041799c6aeaba604ecc99`
  and Debug `Debug-ccfa3e808ba64a8e92817c0e6d22de17` passed.
- Full TSVC Smoke (21 nodes): Release
  `Release-90602fbae2b54d98b1bb7eb19adc7020` and Debug
  `Debug-542ecb3a4973466eacbc30fc77de3546` passed with
  `-Live -AllowUnisolated -FastWorkers logical`.

Canonical TSVC fixtures remain absent and were not acquired by synthetic
Smoke nodes. No guest variant or hardware golden was accepted or fabricated.
Because there is no accepted measured guest node, the controller generated no
`measurements.json` change.
