# MAC Edge AI Hardware Accelerator Technical Report

## 1. Project introduction

This project implements a Verilog-based edge-feature pipeline for a 16x16 signed image. It includes approximate MAC, convolution, max pooling, feature extraction, and two divider implementations. The project is a synthesis and simulation study; it does not implement a trained AI classifier or prove physical FPGA operation.

## 2. Problem statement

The design processes convolutional feature maps and computes eight statistics: sums, maxima, minima, and averages for two filters. The original divider uses combinational division by 49. An optimized iterative restoring divider replaces the combinational division with shared state and 38 restoring steps.

## 3. Proposed architecture

The pipeline is:

`16x16 image -> sliding 3x3 window -> two convolution engines/shared controller -> 14x14 maps -> 2x2 pooling -> 7x7 pooled maps -> streaming feature extractor -> eight outputs`

## 4. System block diagram

```text
IMAGE MEMORY
      |
SLIDING WINDOW (196 positions)
      |
TWO-FILTER CONVOLUTION CONTROLLER
      |
14x14 CONVOLUTION MAP 1 / MAP 2
      |
DUAL 2x2 MAX POOL
      |
7x7 POOLED MAP 1 / MAP 2
      |
STREAM ADAPTER
      |
STREAMING FEATURE EXTRACTOR
      |
SUM1 SUM2 MAX1 MAX2 MIN1 MIN2 AVG1 AVG2
```

## 5. Module descriptions

- `INTEGRATED_APPROX_MAC`: signed 8-bit multiply, approximation mode, and bias add.
- `APPROX_MAC_ACCUMULATOR`: clocked accumulation.
- `CONV3X3_ENGINE`: 9-term convolution pass.
- `IMAGE_MEMORY`: 256 signed 8-bit image locations.
- `SLIDING_WINDOW`: 14x14 window addresses and window-ready handshaking.
- `IMAGE_CONV_CONTROLLER`: convolution one filter map.
- `TWO_FILTER_CONV_CONTROLLER`: sequential two-filter controller.
- `MAXPOOL2X2`: 2x2 signed maximum.
- `MAXPOOL2X2_MAP`: 49-value pooling of a 14x14 map.
- `TWO_FILTER_MAXPOOL`: pools both maps.
- `FEATURE_EXTRACTION`: reference combinational full-map statistics.
- `FEATURE_EXTRACTION_SEQ`: original sequential 49-value full-map reference.
- `FEATURE_EXTRACTION_SEQ_ITERATIVE`: 38-step restoring sequential divider.
- `FEATURE_EXTRACTION_STREAM`: runtime-driven sample stream.
- `FULL_EDGE_AI_STREAM_TOP`: integrated streaming top.

## 6. Approximate MAC implementation

The MAC forms a signed 16-bit product and optionally masks low bits according to approximation mode. The bias is sign-extended and added. Signed 32-bit accumulation is preserved. Approximation modes are unchanged.

## 7. Convolution implementation

The existing engine evaluates nine signed pixels and weights. ReLU is represented by clamping negative accumulator results to zero. The two-filter controller performs 196 windows per filter.

## 8. Max-pooling implementation

The pooling modules select the maximum of four signed 32-bit convolution values. A 14x14 map becomes a 7x7 map containing 49 values.

## 9. Feature extraction

Sums use 38-bit signed accumulators. Extrema and averages use 32-bit signed values. The average is exact signed integer division by 49 with truncation toward zero.

## 10. Original divider architecture

The original combinational full-map and streaming implementations calculate `/49` directly in combinational logic. RTL and post-route timing show that this creates a deep critical path for the streaming wrapper.

## 11. Iterative restoring divider architecture

The iterative design:

- Takes the magnitude of a 38-bit sum.
- Performs 38 restoring divisions.
- Applies the sum sign to the quotient.
- Preserves exact truncation toward zero.

## 12. Streaming integration

The integrated top waits for convolution completion, pulses feature-extraction start, and accepts one pooled value while `input_ready` is asserted. Filter 1 receives 49 values followed by Filter 2's 49 values.

## 13. Functional verification

All 19 Phase 5 testbenches pass. The full integrated testbench matches the full-map reference for both convolution maps, both pooled maps, all 49 pooled values per map, and all eight statistics.

## 14. Synthesis methodology

Yosys `synth_ice40` was used with iCE40 target mapping. nextpnr-ice40 used HX8K, CT256, 12 MHz, and seed 1 for fair timing comparisons.

## 15. Area analysis

The MAC wrapper uses 234 packed LCs. Streaming feature extraction uses 1128 LCs original and 1076 LCs iterative. Sequential full-map extraction is near the HX8K limit. The complete current integration overflows the target because full maps and 16109 top-level port bits are exposed.

## 16. Timing analysis

The MAC wrapper passed at 95.68 MHz in the existing timing report. The original streaming feature extractor failed 12 MHz at 8.44 MHz post-route Fmax. The iterative feature extractor passed at 76.18 MHz. The integrated pipeline could not place and therefore has no Fmax.

## 17. Power estimation

No iCE40 absolute-power model is available in the OSS CAD Suite. VCD switching activity was generated for identical streaming workloads and the integrated pipeline. No watts were invented. A vendor power model or placed-netlist power tool is required for defensible absolute power.

## 18. Comparison tables

See:

- [phase1 PPA comparison](/C:/Users/keert/Documents/MAC_EdgeAI/reports/phase1_ppa_comparison.csv)
- [Phase 2 latency comparison](/C:/Users/keert/Documents/MAC_EdgeAI/reports/phase2_latency_comparison.csv)
- [Phase 3 resource utilization](/C:/Users/keert/Documents/MAC_EdgeAI/reports/phase3_resource_utilization.csv)
- [Phase 4 PPA comparison](/C:/Users/keert/Documents/MAC_EdgeAI/reports/phase4_ppa_comparison.csv)
- [Final PPA comparison](/C:/Users/keert/Documents/MAC_EdgeAI/reports/final_ppa_comparison.csv)

## 19. Limitations

- No physical FPGA board.
- No absolute power model.
- Original streaming divider fails 12 MHz.
- Integrated pipeline is not placeable on HX8K.
- No trained inference model or classification result.
- RTL simulation delay is not hardware delay.

## 20. Future improvements

- Stream convolution output directly into 2x2 pooling.
- Remove full-map debug buses from the FPGA top.
- Implement BRAM or smaller-line-buffer storage for convolution rows.
- Pipeline or retime combinational division.
- Add vendor iCE40 power modeling and placed-netlist back-annotation.
- Add timing constraints and PCF I/O assignments.

## 21. Conclusion

The project has strong simulation coverage and isolated post-route timing evidence. The iterative streaming divider passes 12 MHz and has a higher measured throughput than the original in the Phase 2 comparison, while the original fails the clock constraint. Full-pipeline integration is complete in simulation but remains too large and I/O-heavy for the assumed HX8K target.
