# Windows ARM64 TSVC baseline-unblock handoff

**Status:** Phase 1 review fixes implemented. Guest acceptance is still blocked.

**Evidence:** [TSVC Phase 1 baseline](../tsvc-phase-1-baseline.md)

## Completed in the harness

1. Verified real delivery for the public bounded-EXE and process-wide block
   hooks. The old arity failure was during execution but pre-completed-loop.
2. Verified real ARM64EC `/MD` loader admission from a private root holding
   only the selected manifest identity and verified runtime closure.
3. Kept C1 on the reduced executable and verified the matching full
   executable and map for the process-wide C2 comparison.
4. Added explicit editor opt-in tasks, independent verification of copied
   hardware build receipts, and structured CLI failure telemetry.

The final Release and Debug TSVC Deep selections each passed 29/29.

The final independently bounded replay returned 16/16 structured execution
receipts without external watchdog intervention. Eight native guests
completed only `S000` before `ql.run` returned without `ExitProcess`. Eight
ARM64EC guests reported the hybrid timeout before completing any loop. All
used the configured 120-second guest limit. No attempt reached the checksum
gate, no C1/C2 report passed, and no TSVC variant was admitted. The full
matrix includes actual timing, instructions, last PC, image and symbol,
parse prefix, coverage counters, and raw stdout.

## Follow-up prerequisites

- Start with one native and one hybrid precise tuple under isolated host
  load. Separate time in the existing Python hooks and disassembly from
  guest and backend dispatch using the stop sites in the baseline. The
  instrumented discovery results do not isolate an emulator defect.
- Keep `ARM64_A72`, fixtures, goldens, tolerances, timeouts, and variants
  unchanged for comparable runs. Do not derive acceptance measurements or
  add an accepted entry without golden and C1/C2 success on both backends.
- Obtain real three-run hardware records on native Windows ARM64 before
  running the TSVC hardware freshness Certification node. Never substitute
  synthetic relocation test data for hardware evidence.
- Write a native-fix plan or ARM64EC design addendum only when a controlled
  reproduction identifies a concrete emulator gap. No `G1`–`G4` label is
  assigned by this handoff, and no emulator work is in this fix wave.
