# Phase 11 Verification Summary

## Dataset evaluation

`model/scripts/evaluate_precision_modes.py` evaluated 10,000 official MNIST test examples with each of the four product-truncation modes using exported weights and the RTL's signed product masking and Q31 requantization:

| Mode | Correct | Accuracy | Delta from exact |
|---|---:|---:|---:|
| `00` | 9,446 / 10,000 | 94.46% | 0.00 pp |
| `01` | 9,446 / 10,000 | 94.46% | 0.00 pp |
| `10` | 9,441 / 10,000 | 94.41% | -0.05 pp |
| `11` | 9,433 / 10,000 | 94.33% | -0.13 pp |

These are full-dataset integer-reference results, not full-dataset RTL simulations. Per-mode confusion matrices, macro metrics, class agreement, and layer mismatch counts are in `phase11_precision_mode_accuracy.json`; the CSV contains summary metrics.

## Convolution and PyTorch discrepancy

The Q31 hardware arithmetic and PyTorch FBGEMM are not bit-identical. In exact mode, maximum differences are one UINT8 count; counts across the full dataset are 8,103 conv, 2,623 pooled, and 98 FC values. Hardware-reference and PyTorch INT8 class predictions agree on 9,999/10,000 images. This is a one-count rounding discrepancy, not evidence of a sliding-window address error.

## RTL top and test count

The precision input path is connected through the controller, captured on `start`, and supplied to both convolution and FC MAC datapaths. `testbench/tb_ai_inference_top.v` checks all four modes against mode-specific generated FC values, changes the external mode after `start` to verify latching, and checks the full pooled vector in exact mode.

The complete regression passes **30/30** checked-in Verilog benches, including the updated controller schedule and four-mode top test. Results are in `phase11_regression_results.csv`. The top simulation measures **82,657 cycles** from `start` to `done` after input transfer; this is not a hardware delay measurement.

## FPGA, timing, and power

Post-refactor Yosys synthesis reports 5,722 SB_LUT4, 662 SB_CARRY, 920 flip-flops, and 33 SB_RAM40_4K. nextpnr estimates 6,856/7,680 packed LCs (89.271%) but cannot place the design because it requires 33/32 block RAMs. Placement fails before routing, so no routed delay, Fmax, or timing slack is available. The 12 MHz request is not demonstrated.

CNN workload power in mW is not measured: the design did not place/route. Lattice iCEcube2 includes an HX8K power estimator, but no project estimate or board rail measurement has been run. As context only, the HX8K datasheet static core baseline is approximately 1.37 mW at 0 MHz with a blank pattern; this excludes design switching and board I/O and is not active inference power. Historical VCD activity counts are not power measurements. See `phase11_power_reference.md`.

Automatic dynamic precision selection was not added. The maximum measured accuracy reduction is 0.13 percentage points, and there is no energy or timing evidence to justify adaptive logic.
