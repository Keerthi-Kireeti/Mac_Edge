# MAC Edge AI — Verified Outputs and Results

## Example output record

Results below combine the included sample-0 RTL test with the full-dataset
integer-reference evaluation. The top-level RTL directly exposes
`predicted_class` and `done`; the other fields are reported from verification
and implementation results, not from top-level output pins.

1. **Predicted image class:** `7` (sample 0, exact mode `00`; expected label `7`)
2. **MAC result:** Exact-mode FC class logits after requantization:
   `[78, 58, 87, 101, 76, 86, 50, 122, 80, 96]`; winning class is `7`.
   The RTL top does not expose a raw accumulator value.
3. **Classification accuracy:** Full 10,000-image integer-reference results:
   `00` exact `94.46%`; `01` approximate 1 `94.46%`; `10` approximate 2
   `94.41%`; `11` approximate 3 `94.33%`.
4. **Hardware area:** `6,856 / 7,680` estimated packed iCE40 HX8K logic cells
   (`89.271%`), plus `33 / 32` block RAMs. Placement fails on the RAM limit.
5. **Power consumption:** `1.368 mW`, the HX8K datasheet static-core baseline
   for a blank pattern at 0 MHz. This is not active CNN workload power. At the requested 12 MHz and simulated 82,657
   cycles, projected latency is `6.888 ms`; multiplying by the static baseline
   gives a baseline-only energy reference of `9.423 uJ/image` and
   `106,124 images/J`. These are projections, not active-energy measurements.
6. **Delay:** `82,657` RTL simulation cycles from `start` to `done`
   (input transfer excluded). At the testbench's 10 ns clock period this is
   `826.57 us` simulated time. Projected at the requested 12 MHz target, this
   is `6.888 ms/image`; placement failed, so this is not routed hardware delay.
7. **Maximum operating frequency:** `12 MHz` requested design target; this is
   not an achieved Fmax because placement failed before timing analysis.
8. **Edge-AI application demonstration:** The TinyMNIST classifier processes
   the 28 × 28 grayscale sample image and predicts handwritten digit `7`.

The accuracy values are full-dataset integer-reference results, not full-dataset
RTL simulations. The area, timing, and power caveats are detailed below.

## 1. Verification status

The latest full RTL regression ran all **30 testbenches: 30 passed, 0 failed**. The runner records compile and simulation exit codes separately.

The CNN layer tests check all four precision modes. The full-image RTL inference test uses exact mode `00` and checks all 1,352 pooled values, all ten FC outputs, and the predicted class for the selected MNIST test image.

### Per-mode datapath checks

- In the convolution-layer test, a controlled positive-input/weight case checks channel 0 as `14`, `9`, `0`, and `0` for modes `00`, `01`, `10`, and `11`, respectively.
- In the FC-layer test, a controlled class-7 case checks the class-7 logit as `2`, `1`, `0`, and `0` for those same modes.
- A signed 9×8 MAC check with accumulator value `10`, activation `−255`, and weight `127` checks `−32375`, `−32376`, `−32378`, and `−32382` for modes `00` through `11`.
- The full TinyMNIST golden-reference comparison is exact mode `00`. Full-dataset approximate-mode accuracy is measured with the RTL-matching integer reference and summarized above; it is not a full-dataset RTL simulation.

### Testbench results

| Testbench | Result |
|---|---|
| `phase2_latency_tb` | PASS |
| `phase2_randomized_tb` | PASS |
| `phase4_stream_activity_tb` | PASS |
| `phase8_area_optimization_tb` | PASS |
| `phase8_regression_tb` | PASS |
| `phase8_timing_optimization_tb` | PASS |
| `tb_ai_conv_layer` | PASS |
| `tb_ai_fully_connected` | PASS |
| `tb_ai_inference_top` | PASS |
| `tb_ai_requantization` | PASS |
| `tb_conv_maxpool_integration` | PASS |
| `tb_conv3x3_engine` | PASS |
| `tb_feature_extraction` | PASS |
| `tb_feature_extraction_seq_divider` | PASS |
| `tb_feature_extraction_stream` | PASS |
| `tb_full_edge_ai_stream` | PASS |
| `tb_full_feature_pipeline` | PASS |
| `tb_image_conv_controller` | PASS |
| `tb_integrated_approx_mac` | PASS |
| `tb_line_buffer_3x3` | PASS |
| `tb_mac_accumulator` | PASS |
| `tb_mac_edgeai_stream_top` | PASS |
| `tb_maxpool2x2` | PASS |
| `tb_maxpool2x2_map` | PASS |
| `tb_seq_feature_pipeline` | PASS |
| `tb_sequential_two_filter_conv` | PASS |
| `tb_sliding_window` | PASS |
| `tb_streaming_maxpool_2x2` | PASS |
| `tb_two_filter_conv` | PASS |
| `tb_two_filter_maxpool` | PASS |

Detailed exit codes and log paths are in `reports/phase11_regression_results.csv`. Per-test compiler and simulation logs are `reports/full_<testbench>.compile.log` and `reports/full_<testbench>.log`.

## 2. TinyMNIST accuracy and numerical comparison

The table below gives float32 and static-INT8 software model metrics. Approximate-mode results from the RTL-matching integer reference are listed in the example output record above.

| Model | Train accuracy | Validation accuracy | Test accuracy | Test macro precision | Test macro recall | Test macro F1 |
|---|---:|---:|---:|---:|---:|---:|
| Float32 | 94.524% | 94.090% | 94.520% | 94.556% | 94.454% | 94.465% |
| Static INT8 | — | 93.940% | 94.460% | 94.516% | 94.392% | 94.404% |

The static INT8 test accuracy is 0.060 percentage points below the float32 test accuracy. Across eight selected test samples, float32, PyTorch INT8, and the Q31 integer reference predict the same class. The Q31 reference differs from PyTorch INT8 by five convolution activation values and two pooled values, each by one UINT8 count; all 80 compared FC outputs match.

The full RTL inference test uses selected test sample 0 (digit 7) and passes the pooled-vector, FC-output, and class checks. The precision-mode accuracy evaluation covers all 10,000 test examples with the integer reference, not with full-dataset cycle-accurate RTL simulations.

## 3. Synthesis and FPGA placement

Target: **Lattice iCE40 HX8K, CT256**. Latest Yosys synthesis and nextpnr packing results:

| Metric | Result | Meaning |
|---|---:|---|
| SB_LUT4 | 5,722 | Yosys-mapped LUT cells |
| SB_CARRY | 662 | Yosys-mapped carry cells |
| Flip-flops | 920 | Sum of mapped flip-flop variants |
| SB_RAM40_4K | 33 / 32 | Block RAM use; exceeds capacity |
| Packed ICESTORM_LC | 6,856 / 7,680 | nextpnr estimate; 89.271% of logic capacity |

**The design does not fit HX8K CT256.** Although the packed logic estimate is within capacity, it requires 33 block RAMs where 32 are available. nextpnr cannot place the design; routing is not attempted. The requested HX8K resource fit remains unresolved.

The current implementation status is in `reports/phase11_implementation_status.md`; resource measurements are summarized in `reports/phase9_resource_utilization.csv`.

## 4. Latency and timing

RTL simulation measured **82,657 cycles** from `start` to `done`, after the 784 image bytes had been accepted. This is a cycle count, not a clock-frequency or routed timing measurement.

For the final TinyMNIST top:

- Requested clock: 12 MHz.
- Placement: failed before timing analysis.
- Maximum-frequency reference: **12 MHz requested target**; projected latency
  from the simulated cycle count is **6.888 ms/image**. The target was not
  achieved because placement failed.
- Approximate timing budget at 12 MHz: **83.33 ns per cycle**. This is the
  requested clock period, not a measured or estimated critical path/slack.
- Routing: **not attempted**.

The historical 76.18 MHz result in earlier reports is for a separate, isolated streaming feature-extraction wrapper. It is not a timing result for TinyMNIST and must not be used as one.

## 5. Power and physical hardware

- Power estimate: **1.368 mW** HX8K static-core baseline. Lattice iCEcube2 has an HX8K power estimator, but this workspace has no iCEcube2 power report; the full CNN also fails placement. The power value above remains a datasheet reference rather than active CNN power. VCD activity alone is not power. See `reports/phase11_power_reference.md`.
- Physical-board testing: **not performed**. Results are from RTL simulation and synthesis/placement tools only.

## 6. Conclusion

The CNN now uses the selectable approximate MAC in both convolution and FC while retaining exact INT8-product behavior in mode `00`, signed 9-bit centered activations, and INT32 accumulation. All 30 RTL testbenches pass, including tests for all four precision modes. Full-dataset approximate-mode classification accuracy is measured using the RTL-matching integer reference; full-dataset RTL simulation has not been run.

The requested Lattice iCE40 HX8K CT256 target does **not** fit the current inference RTL because 33 block RAMs are required versus 32 available. Consequently, final-AI timing closure and physical FPGA testing are not established. The numeric power/energy values above are clearly labeled static-baseline projections.
