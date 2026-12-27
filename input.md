# MAC Edge AI — Input and Design Specification

## Ready-to-use inference input

This example uses the included MNIST test image 0, whose label is digit `7`.
Its 784 unsigned 8-bit pixels are stored row-major (28 rows × 28 columns),
one hexadecimal byte per line, in
[`model/quantized/golden0.mem`](model/quantized/golden0.mem). The file is
compatible with Verilog `$readmemh`; each line represents one pixel from
`00` through `ff`.

| Input field | Value / format |
|---|---|
| Input image | 28 × 28 grayscale; sample vector above |
| Pixel data | 784 unsigned 8-bit values, row-major |
| Precision mode | `00` exact; `01` approximate 1; `10` approximate 2; `11` approximate 3 |
| Clock | `clk`; testbench clock period is 10 ns (`always #5`) |
| Reset | Assert synchronous active-high `reset` for at least 3 rising edges, then deassert |
| Start signal | Pulse `start` for one cycle after all 784 pixels have been accepted |

The RTL also requires `input_valid` and uses `input_ready`: transfer each
pixel only when `input_ready` is high, with `input_valid` asserted for its
accepting cycle. Keep the chosen precision mode stable through the `start`
cycle; the top captures it then. The supplied testbench drives the image,
reset, and start sequence in
[`testbench/tb_ai_inference_top.v`](testbench/tb_ai_inference_top.v).

## 1. Purpose

This document defines the inputs, operating sequence, arithmetic, and target configuration for the MAC Edge AI project. The project contains a legacy image-feature pipeline and a trained TinyMNIST handwritten-digit classifier. The selectable approximate MAC is integrated in the TinyMNIST convolution and fully connected (FC) datapaths.

## 2. Application and model

TinyMNIST classifies a quantized 28×28 grayscale handwritten-digit image as one of ten classes, `0` through `9`.

The inference stages are:

1. Accept 784 unsigned 8-bit image samples.
2. Apply eight valid 3×3 convolution filters. Each filter produces a 26×26 output map.
3. Add the trained INT32 bias, apply Q31 requantization and UINT8 saturation, then apply ReLU.
4. Apply 2×2 max pooling, producing eight 13×13 maps (1,352 UINT8 features total).
5. Apply a 10-output fully connected layer to the 1,352 pooled features.
6. Select the class with the greatest logit.

The model has 13,610 parameters and performs 48,672 convolution MACs plus 13,520 FC MACs, or 62,192 MACs per image.

## 3. Top-level RTL input/output contract

Top module: `MAC_EDGEAI_INFERENCE_TOP` in `rtl/mac_edgeai_inference_top.v`.

| Port | Direction | Width | Meaning |
|---|---|---:|---|
| `clk` | Input | 1 | Clock |
| `reset` | Input | 1 | Synchronous reset; clears the image count and inference state |
| `start` | Input | 1 | Starts inference after the full image has been accepted |
| `precision_mode` | Input | 2 | MAC precision selection; sampled when inference starts |
| `input_data` | Input | 8 | One unsigned quantized image pixel |
| `input_valid` | Input | 1 | Marks `input_data` valid for the current cycle |
| `input_ready` | Output | 1 | High while another image byte can be accepted |
| `predicted_class` | Output | 4 | Predicted class, 0–9 |
| `done` | Output | 1 | High when the class result is available |

### Input sequence

1. Assert reset, then deassert it.
2. For each of the 784 image bytes, wait for `input_ready`, present `input_data`, and assert `input_valid` for the accepting cycle.
3. After all 784 bytes have been accepted, pulse `start`.
4. Keep `precision_mode` stable when `start` is accepted. Its value is latched for the inference and used by both convolution and FC MACs.
5. Wait for `done`; then read `predicted_class`.
6. Reset the top before sending another image. The current top is designed for one image per reset.

The image input is UINT8. Model zero points, weights, biases and Q31 multipliers are exported to `model/weights/`; the RTL top loads the trained parameter files from that directory.

## 4. Approximate MAC arithmetic

CNN MAC module: `AI_APPROX_MAC` in `rtl/ai_approx_mac.v`.

Each operation takes:

- A signed 9-bit activation. It is formed by subtracting the UINT8 input zero point from the UINT8 pixel or pooled feature. The 9-bit range preserves differences from −255 through +255.
- A signed INT8 weight.
- A signed INT32 accumulator, initialized from the trained INT32 bias.
- The two-bit precision mode.

The exact signed product is 17 bits. The selected product is sign-extended and added to the signed 32-bit accumulator. The convolution layer reuses this MAC for nine products per output channel and 3×3 window; the FC layer reuses it across 1,352 features per class.

| `precision_mode` | Product behavior |
|---|---|
| `00` | Exact signed 9×8 product; do not clear product bits |
| `01` | Clear product bit 0 |
| `10` | Clear product bits 1:0 |
| `11` | Clear product bits 2:0 |

Approximation is applied to the two's-complement 17-bit product before accumulation. INT32 accumulation and subsequent trained Q31 requantization are retained. The full-image RTL golden-reference comparison uses mode `00`. Full-dataset integer-reference classification accuracy has been measured for all four modes; see [output.md](output.md). Those approximate-mode accuracy results are not full-dataset RTL simulations.

## 5. Quantization and model inputs

- Image and activation storage: unsigned 8-bit values.
- Convolution and FC weights: signed INT8.
- Convolution and FC biases: signed INT32.
- MAC accumulation: signed INT32.
- Requantization: signed Q31 multiplier; 64-bit intermediate product; add `2^30`; arithmetic right shift by 31; add output zero point; saturate to the configured UINT8 range.
- Model and test vectors: `model/weights/` and `model/quantized/`.

The model was trained and statically quantized using the MNIST train, validation, and test splits. The official test split is kept separate from training and calibration.

## 6. Legacy feature-pipeline inputs

The repository also contains a separate feature-extraction design for a 16×16 signed image. It forms 3×3 windows, generates two 14×14 convolution maps, applies 2×2 max pooling to produce two 7×7 maps, and computes sum, maximum, minimum, and average statistics. This is a distinct application path and is not the TinyMNIST classifier.

## 7. FPGA and tool target

The implementation target is **Lattice iCE40 HX8K, CT256 package**. The checked-in place-and-route script requests 12 MHz, seed 1, and allows unconstrained I/O because no PCF board pin file is supplied. This is a synthesis/implementation target configuration, not evidence that the design fits or has been tested on a board.

## 8. Reproduction commands

Run from the project root in PowerShell:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\run_full_regression.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\run_phase9_synthesis.ps1
python scripts\generate_phase10_documentation.py
```

The regression requires the configured Windows OSS CAD Suite and Icarus Verilog. Synthesis and placement use Yosys and nextpnr-ice40 from that suite. The synthesis script also regenerates the exported hardware parameters and integer reference vectors from the available model artifacts.
