# MAC Edge AI Final Technical Report

## Abstract

This project studies an approximate MAC and image feature pipeline, then adds a trained, quantized TinyMNIST inference path. Phase 11 passes all 30 checked-in RTL testbenches and evaluates the RTL integer arithmetic reference on all 10,000 official test examples in all four precision modes; accuracy ranges from 94.33% to 94.46%. Current synthesis estimates 6,856/7,680 packed iCE40 logic cells (89.271%) but requires 33/32 block RAMs, so placement fails before timing or routing. Power in mW is not measured. No physical-board result is claimed.

## 1. Introduction and problem statement

The work explores edge-oriented arithmetic and image processing in Verilog: approximate multiply-accumulate, convolution, pooling, map statistics, resource reuse and iterative division. Earlier phases focused on a 16×16 signed feature pipeline. Phase 9 added a trained 28×28 MNIST classifier. The engineering question is whether these architectures can be functionally verified and implemented within an iCE40 HX8K CT256 target.

## 2. Objectives

Implement and verify the arithmetic and streaming blocks, compare combinational and iterative division, integrate a trained quantized model, evaluate synthesis and placement against HX8K, and document reproducible evidence and limitations.

## 3. Existing and proposed system

The original feature system is `16×16 image → 3×3 windows → two 14×14 convolution maps → two 7×7 max-pooled maps → sum/max/min/average`. TinyMNIST is `28×28 UINT8 image → 8-channel valid 3×3 approximate-MAC convolution → ReLU → 2×2 max pool → 1,352 UINT8 features → 10-class approximate-MAC FC → argmax`.

![System architecture](../figures/system_architecture.svg)

## 4. Approximate MAC architecture

`INTEGRATED_APPROX_MAC` serves the legacy signed 8×8 path. The CNN uses `AI_APPROX_MAC`, which multiplies the full signed 9-bit zero-point-centered UINT8 activation by a signed INT8 weight, applies the selected precision, then adds the sign-extended product to a signed INT32 accumulator. Mode `00` is exact; `01`, `10`, and `11` clear one, two, or three least-significant product bits. The two's-complement masks are applied to the full 17-bit product, and accumulation remains 32-bit. The top-level mode is connected to the inference controller, latched at transaction start, and supplied to both convolution and FC MACs. Full-dataset integer-reference accuracy is 94.46%, 94.46%, 94.41%, and 94.33% for modes `00` through `11`.

## 5. Convolution architecture

The feature pipeline uses a nine-product 3×3 engine and a controller for 196 window positions per map. The historical two-filter controller schedules filters in sequence. Dedicated convolution and integration tests pass. TinyMNIST serially reuses `AI_APPROX_MAC` for the nine products of each 3×3 window, across 8 output channels and 26×26 valid windows; accumulated INT32 sums are then requantized and activated.

## 6. Streaming line buffer and sequential reuse

The 16×16 streaming path includes a line-buffer/window generator and sequentially reused convolution arithmetic. Line-buffer, sliding-window and sequential convolution tests pass. Phase 7 integrated placement is unsuccessful: 13,741 packed LCs versus 7,680 HX8K. Streaming reduces stored/interconnected data in parts of the design but does not itself establish a fitting top.

## 7. Streaming max pooling

The feature path includes 2×2 signed max pooling. The optimized Phase 8 architecture streams pooling and removes large pooled FIFO state. Pooling tests pass. Phase 8 timing variant still estimates 10,203 packed LCs and fails HX8K placement.

## 8. Feature extraction

For each 49-value pooled map, the design computes a signed sum, maximum, minimum and integer average; two maps produce eight statistics. Average division truncates toward zero. These deterministic statistics are not an AI classifier. Directed feature and pipeline reference benches pass.

## 9. Iterative restoring divider

The iterative divider performs 38 restoring steps over the magnitude of a signed 38-bit sum, then restores the sign. In the isolated streaming feature wrapper, the divider variant placed and routed at 76.18 MHz on HX8K with a 12 MHz request, versus 8.44 MHz for the combinational divider. Carry use fell from 361 to 179 (-50.42%); packed LCs fell from 1,128 to 1,076 (-4.61%); latency rose from 99 to 175 start-to-done cycles. These values apply only to that wrapper.

## 10. AI model architecture and training

TinyMNIST classifies 28×28 handwritten digit images into classes 0 through 9. It uses 8 convolution filters, ReLU, 2×2 max pooling, flattening, and a 10-output fully connected layer. It contains 13,610 parameters and performs 62,192 MACs per image. Training used MNIST, split 50,000/10,000/10,000, seed 20261208, two epochs, Adam at 0.001, batch 64 and cross entropy. The saved checkpoints and report files are under `model/`.

Float train/validation/test accuracy was 94.524%/94.090%/94.520%. Static INT8 validation/test accuracy was 93.940%/94.460%; the test accuracy difference was 0.060 percentage points. These are model/software quantization metrics and do not measure the accuracy of approximate RTL modes `01`–`11`. Macro precision, recall, F1 and confusion matrices are recorded in `model/reports/mnist_model_metrics.json` and `mnist_quantized_metrics.json` and summarized in `reports/phase10_verification_summary.md`.

## 11. Quantization methodology

Post-training static quantization uses FBGEMM and 1,024 training-split calibration examples. Weights are signed INT8, activations UINT8, biases INT32. Requantization uses a signed Q31 multiplier, a 64-bit product, addition of 2³⁰, arithmetic shift by 31, zero-point addition and UINT8 saturation. RTL weights are exported from the trained quantized checkpoint by `model/scripts/export_hardware.py`; the Phase 10 synthesis flow re-ran the exporter and software reference generator.

## 12. RTL implementation and hierarchy

The inference hierarchy contains input buffering/controller, serial approximate-MAC convolution, activation/requantization, pooling storage, serial approximate-MAC FC and argmax. A two-bit mode is latched when inference starts and routed to both MAC datapaths. The controller's image memory uses a synchronous read/capture schedule, and row/column counters replace address divide/modulo logic. The updated schedule passes the RTL regression and the current synthesis figures are reported below. Legacy modules remain separate; this is not one combined top. See the generated hierarchy diagram.

![RTL module hierarchy](../figures/rtl_module_hierarchy.svg)

The inference schedule serializes multiply-accumulate operations within each CNN layer. The full input is accepted before `start`; the selected precision mode is captured with `start`, then window reads, convolution, pooling and FC classification proceed.

![Inference dataflow](../figures/dataflow.svg)

## 13. Functional verification

The Phase 11 run executed all 30 of 30 testbenches under `testbench/`; 30 passed and 0 failed. The updated top-level test checks all four precision modes, mode latching, pooled values in exact mode, and sample-0 FC vectors. Results are in `reports/phase11_regression_results.csv`; the Phase 10 logs remain historical.

On the full official test set, the mode `00` Q31 reference differs from PyTorch FBGEMM at 8,103 convolution activations (of 54,080,000), 2,623 pooled activations (of 13,520,000), and 98 FC outputs (of 100,000); every mismatch is at most one UINT8 count. Class predictions agree on 9,999 of 10,000 images. This is a fixed-point/backend rounding difference, not a claim that the RTL is bit-identical to FBGEMM. Per-mode details are in `reports/phase11_precision_mode_accuracy.json`.

## 14. Synthesis methodology

The current run uses `scripts/run_phase9_synthesis.ps1`: Yosys reads `rtl/ai_approx_mac.v` and the CNN RTL, then runs `synth_ice40 -top MAC_EDGEAI_INFERENCE_TOP`; nextpnr-ice40 targets Lattice iCE40 HX8K CT256 at 12 MHz with seed 1. It uses the installed OSS CAD Suite, Yosys 0.71+211 and nextpnr-ice40 0.11.1-146-gff473630. The command and raw outputs are preserved in scripts and reports.

## 15. Area analysis

The current refactored synthesis produces 5,722 SB_LUT4, 662 SB_CARRY, 920 flip-flops, and 33 SB_RAM40_4K. nextpnr estimates 6,856/7,680 packed ICESTORM_LCs (89.271%) but fails placement because RAM usage is 33/32. Routing is not attempted. The 19,490-LC estimate is a historical pre-refactor baseline. Synthesis counts and packed LCs are distinct metrics.

![Resource utilization](../figures/resource_utilization.svg)

## 16. Timing analysis

The 12 MHz clock request cannot be evaluated for the current inference top because placement fails before routing. Fmax, critical-path delay, and slack are unavailable. The earlier 76.18 MHz isolated iterative-divider feature stream result is not applicable to the AI top.

![Timing comparison](../figures/timing_comparison.svg)

## 17. Power methodology

No CNN workload power result is available: the final AI design does not place/route. Lattice iCEcube2 does include an HX8K power estimator, but no estimate or physical rail measurement has been run for this project. For context only, the Lattice HX8K datasheet gives a typical static core current of 1.14 mA; at 1.2 V this is approximately 1.37 mW under a blank-pattern, 0 MHz condition. This excludes the CNN's dynamic switching and board I/O, so it is not an inference-power estimate. Historical VCD transition counts cannot be converted to watts. See `reports/phase11_power_reference.md`.

## 18. Latency and throughput

The current AI top simulation measures 82,657 cycles from start to done after 784 image bytes were accepted. At a hypothetical 12 MHz this projects to 6.888 ms, but it is not a measured physical delay or routed throughput because placement fails. The pre-refactor 76,573-cycle result is historical. The Phase 7 feature pipeline simulation takes 5,676 cycles for its separate 16×16 workload.

![Latency and throughput](../figures/latency_throughput.svg)

Throughput values for the isolated feature-stream divider variants and the explicitly projected TinyMNIST rate are shown separately in the companion chart.

![Throughput comparison](../figures/throughput_comparison.svg)

## 19. Architecture comparison

The machine-readable table `reports/phase10_architecture_comparison.csv` separates original MAC, original feature stream, iterative divider wrapper, Phase 7 integrated streaming, Phase 8 optimized integration and Phase 9/10 AI inference. Percentage comparison is only stated for the identical isolated streaming wrapper: iterative divider increases Fmax from 8.44 to 76.18 MHz (9.03×) and decreases carry count 50.42%, while start-to-done latency grows 76 cycles. Phase 7/8/AI results are different top functions and not presented as controlled PPA deltas.

Approximation changes arithmetic precision; iterative division replaces a combinational divider with sequential state; convolution reuse serializes arithmetic; streaming changes data movement/storage; INT8 quantization changes numeric representation and memory width. Each affects function/resource dimensions differently.

![Architecture comparison](../figures/architecture_comparison.svg)

![AI accuracy comparison](../figures/ai_accuracy_comparison.svg)

## 20. FPGA feasibility

Target is Lattice iCE40 HX8K with CT256 package. Current RTL uses 6,856/7,680 packed LCs but requires 33/32 block RAMs; nextpnr placement fails before routing. The 12 MHz target is unproven. No physical FPGA test is claimed. Alternative targets were not evaluated.

## 21. Limitations

The AI implementation has a passing four-mode RTL top test, a 30/30 RTL regression, and full-dataset integer-reference evaluation for all modes: 94.46%, 94.46%, 94.41%, and 94.33% for `00`–`11`. Current synthesis and failed placement are reported in `reports/phase9_resource_utilization.csv`; the top simulation latency is 82,657 cycles. Routing, timing, and CNN workload power are unavailable, and no hardware board validation occurred. The 1.37 mW datasheet static reference is not an active design estimate.

## 22. Future scope

Train and verify a smaller-channel model, restructure memories for supported synchronous RAM, partition the classifier into a feasible schedule, constrain a real board interface, then rerun full regression and physical implementation. Add a vendor power flow and measured board validation only after a placeable build exists.

## 23. Conclusion

The project has a trained quantized model and inference RTL, alongside a verified set of feature-pipeline architectures. The historical Phase 10 run passed 30 of 30 testbenches; the updated top-level four-mode test and synchronous memory schedule still need execution. The CNN approximate MAC is integrated in both convolution and FC, and full-dataset integer-reference accuracies are available for all four modes. The last pre-refactor AI implementation exceeded HX8K logic capacity by 156.146 percentage points and failed placement. Current area, timing, power, and physical validation remain unmeasured.

## 24. Reproducibility

Required software: Windows OSS CAD Suite (Icarus Verilog, Yosys, nextpnr-ice40), Python 3 with PyTorch/torchvision. The observed environment used Python 3.14.0; PyTorch emitted compatibility/deprecation warnings, so exact recreation may require matching the saved environment and dependencies. Project structure: `rtl/`, `testbench/`, `simulation/`, `synthesis/`, `model/`, `scripts/`, `reports/`, `figures/`, `docs/`.

From the project root in PowerShell:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\run_full_regression.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\run_phase9_synthesis.ps1
python model\training\train_quantize_mnist.py
python model\training\evaluate_mnist.py
python model\scripts\export_hardware.py
python model\scripts\hardware_reference.py
python model\scripts\evaluate_precision_modes.py
python scripts\generate_phase10_documentation.py
```

Training requires the MNIST dataset as provided to torchvision. Synthesis script uses the installed tool path configured in its parameters. Historical RTL designs use their dedicated testbenches; the complete run command compiles each discovered bench.

## References

1. Y. LeCun, L. Bottou, Y. Bengio and P. Haffner, “Gradient-Based Learning Applied to Document Recognition,” *Proceedings of the IEEE*, 86(11), 2278–2324, 1998. [DOI 10.1109/5.726791](https://doi.org/10.1109/5.726791).
2. MNIST database, Yann LeCun et al., [official dataset page](https://yann.lecun.com/exdb/mnist/).
3. YosysHQ, [Yosys `synth_ice40` command documentation](https://yosyshq.readthedocs.io/projects/yosys/en/v0.52/cmd/synth_ice40.html).
4. PyTorch, [Quantization API reference](https://docs.pytorch.org/docs/stable/quantization-support.html).
