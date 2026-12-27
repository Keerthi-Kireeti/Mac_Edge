# MAC Edge AI

## Overview

Verilog implementation of an approximate MAC Edge AI hardware feature pipeline and a Phase 9 trained MNIST inference path:

- 16x16 signed image
- Two 3x3 convolution filters
- 14x14 convolution maps
- 2x2 max pooling
- 7x7 pooled maps
- Streaming signed feature extraction

Phase 9 adds a trained, statically quantized TinyMNIST model with serial INT8 convolution, max pooling, fully connected classification, a Python integer golden reference, and end-to-end Verilog simulation. The complete inference RTL does not fit the measured iCE40 HX8K target and has not been programmed onto a physical FPGA.

## Directory structure

```text
rtl/         RTL source
testbench/   Icarus testbenches
simulation/  VCD/VVP outputs
reports/     synthesis, timing, PPA and verification reports
docs/        technical report
scripts/     reproducibility scripts
synthesis/   generated JSON and ASC files
model/       Phase 9 training, checkpoints, quantization, weights and reports
```

## Single-file RTL bundle

All synthesizable RTL modules are also collected in [`MAC_EdgeAI_All_RTL.v`](./MAC_EdgeAI_All_RTL.v). The iterative `FEATURE_EXTRACTION_SEQ` implementation is selected by default; define `MAC_EDGEAI_USE_ORIGINAL_SEQ` when compiling to select the original divider implementation instead. The Phase 9 inference top still loads its trained parameter data from `model/weights/*.mem` at simulation time.

For example, compile the inference top from the project root with:

```powershell
iverilog -g2012 -s MAC_EDGEAI_INFERENCE_TOP -o simulation\inference.vvp MAC_EdgeAI_All_RTL.v
```

## Required tools

- OSS CAD Suite 20261206
- Yosys 0.71+211
- nextpnr-ice40 0.11.1-146-gff473630
- Icarus Verilog
- GTKWave

## Phase 5 regression

From the project root:

```powershell
& C:\Users\keert\Downloads\MAC\oss-cad-suite-windows-x64-20261206\oss-cad-suite\environment.bat
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\run_phase5_regression.ps1
```

The summary is in `reports/final_verification_matrix.csv`.

## Streaming PPA rerun

```powershell
nextpnr-ice40 --hx8k --package ct256 --json feature_stream_original.json --asc synthesis\phase1_stream_original.asc --freq 12 --seed 1 --pcf-allow-unconstrained --timing-allow-fail --log reports\phase1_original_timing.log
nextpnr-ice40 --hx8k --package ct256 --json feature_stream_iterative.json --asc synthesis\phase1_stream_iterative.asc --freq 12 --seed 1 --pcf-allow-unconstrained --timing-allow-fail --log reports\phase1_iterative_timing.log
```

## Integrated pipeline compile and simulation

```powershell
iverilog -g2012 -s tb_full_edge_ai_stream -o simulation\tb_full_edge_ai_stream.vvp rtl\integrated_approx_mac.v rtl\mac_accumulator.v rtl\conv3x3_engine.v rtl\image_memory.v rtl\sliding_window.v rtl\image_conv_controller.v rtl\two_filter_conv_controller.v rtl\maxpool2x2.v rtl\maxpool2x2_map.v rtl\two_filter_maxpool.v rtl\feature_extraction.v rtl\feature_extraction_stream.v rtl\full_edge_ai_stream_top.v testbench\tb_full_edge_ai_stream.v
vvp simulation\tb_full_edge_ai_stream.vvp
```

## Complete synthesis

```powershell
yosys -Q -p "read_verilog rtl/integrated_approx_mac.v rtl/mac_accumulator.v rtl/conv3x3_engine.v rtl/image_memory.v rtl/sliding_window.v rtl/image_conv_controller.v rtl/two_filter_conv_controller.v rtl/maxpool2x2.v rtl/maxpool2x2_map.v rtl/two_filter_maxpool.v rtl/feature_extraction_stream.v rtl/full_edge_ai_stream_top.v; synth_ice40 -top FULL_EDGE_AI_STREAM_TOP -json synthesis\phase3_full_edge_ai_stream.json; stat"
```

## Complete placement

```powershell
nextpnr-ice40 --hx8k --package ct256 --json synthesis\phase3_full_edge_ai_stream.json --asc synthesis\phase3_full_edge_ai_stream.asc --freq 12 --seed 1 --pcf-allow-unconstrained --timing-allow-fail --log reports\phase3_full_edge_ai_stream_timing.log
```

## Phase 7 optimized streaming architecture

The optimized Phase 7 RTL is:

- `rtl/line_buffer_3x3.v`
- `rtl/sequential_two_filter_conv.v`
- `rtl/streaming_maxpool_2x2.v`
- `rtl/mac_edgeai_stream_top.v`

Compile and simulate:

```powershell
iverilog -g2012 -s tb_mac_edgeai_stream_top -o simulation\phase7_top.vvp rtl\integrated_approx_mac.v rtl\mac_accumulator.v rtl\conv3x3_engine.v rtl\line_buffer_3x3.v rtl\sequential_two_filter_conv.v rtl\streaming_maxpool_2x2.v rtl\feature_extraction_stream.v rtl\mac_edgeai_stream_top.v testbench\tb_mac_edgeai_stream_top.v
vvp simulation\phase7_top.vvp
```

Synthesize:

```powershell
yosys -Q -p "read_verilog rtl/integrated_approx_mac.v rtl/line_buffer_3x3.v rtl/sequential_two_filter_conv.v rtl/streaming_maxpool_2x2.v rtl/feature_extraction_stream.v rtl/mac_edgeai_stream_top.v; synth_ice40 -top MAC_EDGEAI_STREAM_TOP -json synthesis\phase7_mac_edgeai_stream.json; stat"
```

Place and route:

```powershell
nextpnr-ice40 --hx8k --package ct256 --json synthesis\phase7_mac_edgeai_stream.json --asc synthesis\phase7_mac_edgeai_stream.asc --freq 12 --seed 1 --pcf-allow-unconstrained --timing-allow-fail --log reports\phase7_timing.log
```

## Important status

- No physical FPGA board was used.
- No CNN workload power value is claimed. A datasheet-only HX8K static core
  reference is approximately 1.37 mW at 0 MHz with a blank pattern; this is not
  active inference power. See `reports/phase11_power_reference.md`.
- The iterative streaming implementation passes the 12 MHz target.
- The original streaming divider misses 12 MHz.
- The complete integrated pipeline does not fit the HX8K target.

## Phase 8 optimized RTL

```powershell
iverilog -g2012 -s phase8_area_optimization_tb -o simulation\phase8_area_tb.vvp rtl\integrated_approx_mac.v rtl\line_buffer_3x3.v rtl\sequential_two_filter_conv.v rtl\feature_extraction_stream.v rtl\feature_extraction.v rtl\two_filter_conv_controller.v rtl\image_memory.v rtl\sliding_window.v rtl\image_conv_controller.v rtl\conv3x3_engine.v rtl\mac_accumulator.v rtl\maxpool2x2.v rtl\maxpool2x2_map.v rtl\two_filter_maxpool.v rtl\optimized\streaming_pool_direct.v rtl\optimized\area_optimized_top.v testbench\phase8_area_optimization_tb.v
vvp simulation\phase8_area_tb.vvp

yosys -Q -p "read_verilog rtl/integrated_approx_mac.v rtl/line_buffer_3x3.v rtl/sequential_two_filter_conv.v rtl/feature_extraction_stream.v rtl/optimized/streaming_pool_direct.v rtl/optimized/area_optimized_top.v; synth_ice40 -top AREA_OPTIMIZED_TOP -json synthesis\phase8_area_optimized.json; stat"
nextpnr-ice40 --hx8k --package ct256 --json synthesis\phase8_area_optimized.json --asc synthesis\phase8_area_optimized.asc --freq 12 --seed 1 --pcf-allow-unconstrained --timing-allow-fail --log reports\phase8_area_timing.log

yosys -Q -p "read_verilog rtl/integrated_approx_mac.v rtl/line_buffer_3x3.v rtl/sequential_two_filter_conv.v rtl/feature_extraction_stream.v rtl/optimized/streaming_pool_direct.v rtl/optimized/area_optimized_top.v rtl/optimized/timing_optimized_top.v; synth_ice40 -top TIMING_OPTIMIZED_TOP -json synthesis\phase8_timing_optimized.json; stat"
nextpnr-ice40 --hx8k --package ct256 --json synthesis\phase8_timing_optimized.json --asc synthesis\phase8_timing_optimized.asc --freq 12 --seed 1 --pcf-allow-unconstrained --timing-allow-fail --log reports\phase8_timing.log
```

## Phase 9 trained inference

The selected model is `TinyMNIST`: 8 INT8 convolution channels, ReLU, 2x2 max pooling, 1,352 pooled features, and a 10-class INT8 fully connected layer. MNIST is split into 50,000 training, 10,000 validation, and 10,000 official test examples. The test set is kept separate from gradient updates and quantization calibration.

The top accepts one 784-byte quantized image per reset. Wait until `input_ready` is high before each byte, then pulse `start` after the image is accepted; `done` marks the class output as valid. Reset the top before sending another image.

Install a compatible PyTorch and torchvision environment, then run from the project root:

```powershell
python model\training\train_quantize_mnist.py
python model\training\evaluate_mnist.py
python model\scripts\export_hardware.py
python model\scripts\hardware_reference.py
```

The training script saves `model/checkpoints/tiny_mnist_float.pt` and `model/quantized/tiny_mnist_int8.pt`, then exports trained parameters. It uses post-training static quantization with 1,024 calibration examples from the training split. `evaluate_mnist.py` measures train/validation/test accuracy, confusion matrices, precision, recall, and F1. The Python integer reference compares intermediate convolution, pooled, and FC values to the PyTorch models and writes fixed test vectors consumed by the Verilog testbench.

Generated files live under `model/weights/`: convolution/FC weights, INT32 biases, Q31 multipliers, `model_config.vh`, and `model_parameters.json`. The selected test input and golden intermediate outputs are under `model/quantized/`.

The TinyMNIST convolution and FC layers use `rtl\ai_approx_mac.v`. The top-level `precision_mode[1:0]` is sampled at inference start and shared by both MAC datapaths: `00` is exact; `01`, `10`, and `11` clear one, two, or three product LSBs. The centered UINT8 activation remains signed 9-bit and the accumulator signed 32-bit.

Evaluate the exact RTL integer arithmetic over all 10,000 official test images in every precision mode:

```powershell
python model\scripts\evaluate_precision_modes.py
```

This writes `reports/phase11_precision_mode_accuracy.csv` and `.json`, and generates `model/quantized/golden0_fc_modes.mem` for the four-mode top-level regression. The measured hardware-reference accuracies are 94.46%, 94.46%, 94.41%, and 94.33% for modes `00`, `01`, `10`, and `11`. The reference follows RTL product masking and Q31 rounding; its per-layer differences from PyTorch FBGEMM are separately counted in the report. The precision-mode classification test on the full RTL top uses MNIST sample 0 only; full-dataset accuracy is measured by the integer reference, not cycle simulation.

Run every checked-in testbench, including Phases 1–9:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\run_full_regression.ps1
```

Pass `-OssCadSuite '<path to OSS CAD Suite>'` if the installation is not at the script's default path. The regression runner first refreshes the 10,000-image precision-mode results and four-mode RTL test vector, so it requires the same PyTorch/torchvision and local MNIST data as the evaluator.

The complete Phase 9 model and HX8K synthesis/placement flow is:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\run_phase9_synthesis.ps1
```

Pass `-OssCadSuite '<path to OSS CAD Suite>'` if the installation is not at the script's default path.

The post-refactor top simulation measures 82,657 cycles after input transfer. Current synthesis reports 6,856/7,680 packed ICESTORM_LCs (89.271%) and 33/32 RAM blocks; nextpnr fails placement on RAM capacity before routing. No Fmax, routed delay, physical FPGA inference, or CNN workload power claim is made. A datasheet-only static core reference of approximately 1.37 mW is documented separately; it is not active inference power. See `reports/phase11_implementation_status.md`, `reports/phase11_precision_mode_accuracy.csv`, `reports/phase9_resource_utilization.csv`, and `reports/phase11_power_reference.md`.

## Phase 11 current validation

The current regression executes all 30 checked-in testbenches; all 30 pass. Detailed results and separate compile/simulation exit codes are in `reports/phase11_regression_results.csv`.

The Phase 10 pass also executed all 30 testbenches; its reports are a historical baseline.

The current AI inference top synthesizes for Lattice iCE40 HX8K CT256 but does not fit: it uses 33/32 RAM blocks. Logic estimates are 6,856/7,680 packed cells (89.271%). Placement fails before routing, so the 12 MHz target, Fmax, critical path, and CNN workload power are unavailable. The datasheet-only static core reference is approximately 1.37 mW and does not represent active inference. No physical-board test is claimed. The updated regression passes 30/30 benches, including the four-mode top test. Phase 10's 19,490-LC / 31-RAM result is a historical pre-refactor baseline.

Key Phase 10 files:

- `reports/phase10_implementation_status.md`
- `reports/phase10_verification_summary.md`
- `reports/phase10_final_ppa.csv`
- `reports/phase10_area_analysis.md`
- `reports/phase10_timing_analysis.md`
- `reports/phase10_power_analysis.md`
- `reports/phase10_architecture_comparison.csv`
- `docs/MAC_EdgeAI_Final_Technical_Report.md`
- `figures/` (SVG architecture diagrams and data-backed charts)

Regenerate the Phase 10 documentation and figures from stored measurements with:

```powershell
python scripts\generate_phase10_documentation.py
```

Run the final verification again with:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\run_full_regression.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\run_phase9_synthesis.ps1
```

The complete report distinguishes simulated, synthesized, placed/routed, projected, and unavailable results. Phase 10 does not start another RTL development phase.

## Laptop person-detection demo

`person_detection_demo.py` accepts a real photograph or a webcam stream. It uses TorchVision's pretrained SSDLite MobileNet V3 COCO detector, draws a box and confidence for each person, and displays `No Person Detected` when none passes the selected confidence threshold. The first run may download the pretrained weights. Python packages `torch`, `torchvision`, `opencv-python`, and `numpy` are required.

## Browser image upload UI

`mac_edgeai_ui.py` provides a browser interface for uploading an image and running the existing 3x3 Sobel-style MAC comparison on it. It displays outputs from modes `00`, `01`, `10`, and `11`, reports signed-output ranges and differences from exact mode `00`, and lets you download the CSV measurements and each edge image. This is a laptop software demonstration of the RTL product masking rule; it does not run the photo on FPGA hardware or perform person detection.

Install the UI dependency in the project's Python environment and start the local app:

```powershell
python -m pip install -r requirements-ui.txt
python -m streamlit run mac_edgeai_ui.py
```

Streamlit prints a local URL (usually `http://localhost:8501`) to open in your browser. The app also requires the existing `opencv-python` and `numpy` dependencies used by `photo_mac_comparison.py`.

```powershell
python person_detection_demo.py --image path\to\photo.jpg
python person_detection_demo.py --camera 0
```

Press `q` to stop webcam mode. Use `--threshold 0.6` to change the confidence threshold. Image mode saves an annotated copy next to the source image; use `--output path\to\result.jpg` to choose another path. Both modes write per-frame inference milliseconds, reciprocal FPS, person count, and maximum confidence to `person_detection_measurements.csv` (change with `--csv`). These measurements describe laptop software inference on the selected device.

This detector is not integrated with `AI_APPROX_MAC` or the TinyMNIST RTL. Therefore its person-detection accuracy across MAC precision modes, MAC-mode outputs, FPGA delay, FPGA area, and active power are unavailable. The existing MNIST precision accuracy and standalone-MAC synthesis reports remain separate results and must not be presented as measurements of person detection.

## Same-photo MAC precision comparison

To run the project's signed product LSB masking rule over the same real photograph in all four modes, use:

```powershell
python photo_mac_comparison.py path\to\photo.jpg --show
```

This software datapath demonstration applies a fixed 3x3 Sobel-style convolution. It saves the original, the exact and three approximate edge outputs, per-mode absolute-difference images against exact, and a CSV/JSON comparison under `photo_mac_results`. The output names record the selected mode. The operation exercises the product masking used by `AI_APPROX_MAC`; it is not an AI detector. The reported 284 logic cells and 18.88 ns are the project's standalone MAC implementation results, not measurements of this Python run or of a person detector. Active power and energy efficiency are unavailable without a valid power measurement. The included TinyMNIST accuracies are kept labeled as MNIST results and do not measure photo or person-detection accuracy.
The photo comparison also writes `comparison_screen.png`, a single review screen with the original, all four mode outputs, measured output differences, the sourced standalone MAC area/delay, the separate TinyMNIST accuracy table, the 1.37 mW datasheet static reference, and explicit active-power/energy/person-detection accuracy status.
