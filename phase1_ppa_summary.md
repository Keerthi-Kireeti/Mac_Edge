# Phase 1 PPA Comparison

## Scope

This phase compares the verified original combinational-divider sequential feature extractor against the verified iterative restoring-divider sequential feature extractor. Both designs use `FEATURE_SEQ_RUNTIME_TOP` and the Lattice iCE40 HX8K/CT256 target.

## Fair comparison configuration

- Target: iCE40 HX8K, CT256 package
- Clock constraint: 12 MHz
- Placement seed: 1
- PCF: unconstrained I/O placement
- Timing mode: timing allowed to fail during placement/route to preserve the measured failure
- Synthesis: Yosys `synth_ice40`
- PPA conclusion: synthesis placement estimates only; no physical FPGA result

## Resource comparison

| Implementation | LUT4 | Carry cells | Flip-flops | ICESTORM_LC | Utilization |
|---|---:|---:|---:|---:|---:|
| Original combinational divider | 3499 | 363 | 381 | 7074 | 92.0% |
| Iterative restoring divider | 3445 | 181 | 465 | 6958 | 90.6% |

Percentage changes relative to the original:

| Metric | Iterative change |
|---|---:|
| LUT4 | -1.54% |
| Carry cells | -50.14% |
| Flip-flops | +22.05% |
| ICESTORM_LC | -1.64% |

## Placement and timing status

- Original: synthesis completed, but nextpnr could not find a legal placement at 92.0% LC utilization.
- Iterative: synthesis completed, but nextpnr could not legally place a state/divider logic cell at 90.6% LC utilization.
- Critical-path delay: not available because neither implementation was placed and routed successfully.
- Maximum operating frequency: not available for the same reason.
- Routing and timing failures: placement failures prevented routing and timing analysis.

## Existing report evidence

- `reports/feature_seq_synthesis.log`
- `reports/feature_seq_iterative_synthesis.log`
- `reports/feature_seq_original_timing.log`
- `reports/feature_seq_iterative_timing.log`
- `reports/phase1_original_nextpnr.log`
- `reports/phase1_iterative_nextpnr.log`
- `reports/phase1_original_simulation.log`
- `reports/phase1_iterative_simulation.log`

## Functional verification

The existing signed-divider testbench passed for both implementations with zero errors. The checked cases cover positive and negative non-multiples of 49 and the 49-times-INT32_MIN 38-bit sum and average case.

## Acceptance assessment

Phase 1 acceptance is met as a reproducible negative PPA measurement: both implementations were synthesized and placement was attempted under identical target/package/seed/frequency settings. No unsupported timing or performance improvement claim is made.
