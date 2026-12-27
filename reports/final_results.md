# Final Results

## Tool versions

- Yosys: `0.71+211`, git sha1 `bc7e35f27`
- nextpnr-ice40: `0.11.1-146-gff473630`
- Icarus Verilog: installed OSS CAD Suite
- GTKWave: installed OSS CAD Suite

## Target assumptions

- Lattice iCE40 HX8K
- CT256 package
- 12 MHz clock constraint
- Placement seed 1
- No PCF pin constraints; nextpnr placed I/O automatically

## A. Original MAC architecture

The `MAC_TIMING_WRAPPER` implementation completed placement and routing:

- LUT4: 195
- Carry cells: 26
- Flip-flops: 55
- Block RAM: 0
- Packed ICESTORM_LC: 234 / 7680
- Logic utilization: 3.046875%
- Maximum frequency: 95.6846 MHz
- Critical period: 10.4518 ns

## B. Streaming feature divider comparison

| Metric | Original | Iterative | Iterative change |
|---|---:|---:|---:|
| LUT4 | 718 | 733 | +2.09% |
| Carry cells | 361 | 179 | -50.42% |
| Flip-flops | 380 | 464 | +22.11% |
| ICESTORM_LC | 1128 | 1076 | -4.61% |
| Logic utilization | 14.6875% | 14.0104% | -0.6771 percentage points |
| Fmax | 8.44 MHz | 76.18 MHz | 802.37% increase |
| Processing latency | 98 cycles | 174 cycles | 77.55% increase |
| Transactions/s | 85252.525 | 435314.286 | +410.63% |
| Feature values/s | 8354747.475 | 42660800.000 | +410.63% |

The original fails 12 MHz. The iterative implementation passes, but has longer processing latency. Throughput is higher because its measured Fmax is much higher.

## C. Original sequential feature extraction

Placement failed at 92.0% utilization:

- LUT4: 3499
- Carry cells: 363
- Flip-flops: 381
- ICESTORM_LC: 7074 / 7680
- Fmax: unavailable

## D. Iterative sequential feature extraction

Placement failed:

- LUT4: 3445
- Carry cells: 181
- Flip-flops: 465
- ICESTORM_LC: 6958 / 7680
- Fmax: unavailable

## E. Full integrated pipeline

The integrated pipeline is functionally verified but not placeable:

- LUT4: 18218
- Carry cells: 9394
- Flip-flops: 18852
- Block RAM: 0
- Packed ICESTORM_LC: 42830 / 7680
- I/O utilization: 16109 / 206 ports
- Placement: failed
- Fmax: unavailable

## Power

Absolute power is unavailable because OSS CAD Suite provides no iCE40 absolute-power model or final placed-netlist power flow. RTL VCD activity was generated, but it is not converted into watts. No supply voltage, temperature, or leakage values are fabricated.

## F. TinyMNIST approximate-MAC inference (latest RTL integration)

The CNN now uses `AI_APPROX_MAC` in both serial convolution and fully connected datapaths, preserving a signed 9-bit zero-point-centered activation, INT8 weights, and signed INT32 accumulation. The top-level precision mode is sampled at inference start. Modes `00`, `01`, `10`, and `11` provide exact multiplication or clear one, two, or three least-significant product bits. Both CNN layer testbenches pass all modes; full-image golden-reference comparison uses exact mode `00`.

Latest HX8K CT256 synthesis: 12,107 SB_LUT4, 661 SB_CARRY, 7,159 flip-flops, 31/32 SB_RAM40_4K, and 19,490 estimated packed ICESTORM_LC (253.776% of 7,680). Placement fails before routing. Final full regression: 30/30 testbenches pass. Fmax and critical-path timing for the AI top are unavailable; power in mW is not measured. No physical board test was performed. See `phase10_final_ppa.csv`, `phase10_regression_results.csv`, `phase10_timing_analysis.md`, and `phase10_power_analysis.md`.
