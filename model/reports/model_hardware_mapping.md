# TinyMNIST Hardware Mapping

## Layer mapping

| Layer | Input/output shape | Arithmetic | RTL |
|---|---|---:|---|
| Input quantization | 1x28x28 UINT8 | Pre-quantized input stream | `MAC_EDGEAI_INFERENCE_TOP` |
| Convolution | 1 input, 8 output channels, 3x3 valid | 48,672 MACs | `AI_CONV_LAYER` |
| ReLU | 8x26x26 UINT8 | Compare/clamp at quantized zero point | `AI_ACTIVATION` |
| Max pool | 8x26x26 to 8x13x13 UINT8 | 1,352 four-way maxima | `AI_POOLING` |
| Fully connected | 1,352 to 10 | 13,520 MACs | `AI_FULLY_CONNECTED` |
| Argmax | 10 UINT8 quantized logits | 9 comparisons | `AI_FULLY_CONNECTED` |

The total is 62,192 MACs per image. A single sequential convolution MAC and a single sequential FC MAC are reused across all output channels, pixels, and classes. The input image and pooled features are stored on chip. The trained FC weights are read serially from an initialized ROM. No inference computation is delegated to Python in the RTL test.

## Numeric mapping

- Input/activation values: UINT8 with stored zero points.
- Weights: signed INT8.
- Biases and layer accumulators: signed INT32.
- Requantization: signed Q31 multiplier, 64-bit product, round by adding 2^30 before arithmetic shift by 31, add output zero point, then saturate to UINT8.
- FC logits are compared after applying each class's own Q31 multiplier and common output zero point.

The trained INT8 parameters are exported by `model/scripts/export_hardware.py` from `tiny_mnist_int8.pt`.

## Phase 11 FPGA result

Target: iCE40 HX8K, CT256, unconstrained I/O, 12 MHz request, seed 1.

- Yosys synthesis completes.
- Current Yosys statistics report 5,722 SB_LUT4, 662 SB_CARRY, 920 flip-flops, and 33 SB_RAM40_4K blocks.
- Current nextpnr packing estimate is 6,856/7,680 logic cells (89.271%) but 33/32 RAM blocks.
- Placement fails because the design needs one more block RAM than the HX8K provides. No routing, Fmax, or critical path is available.
- No physical board validation was performed.

The controller uses a synchronous read/capture schedule for the input image store and row/column counters instead of address divide/modulo logic. This reduces the packed logic estimate substantially, but the memory requirement still exceeds the target. The selected eight-channel model's integer arithmetic reference has been evaluated across all 10,000 official test examples in four precision modes; see `reports/phase11_precision_mode_accuracy.csv`. Detailed PPA status is in `reports/phase11_implementation_status.md`.

## Reproduction

Run `scripts/run_phase9_synthesis.ps1`. Synthesis statistics are in `reports/phase9_yosys_stat.json`; placement output is in `reports/phase9_placement.log`; tabular metrics are in `reports/phase9_resource_utilization.csv`.
