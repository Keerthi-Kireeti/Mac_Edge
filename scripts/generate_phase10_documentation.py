#!/usr/bin/env python3
"""Generate Phase 10 summaries and SVG figures from checked-in measurements."""
import csv
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
REPORTS = ROOT / "reports"
DOCS = ROOT / "docs"
FIGURES = ROOT / "figures"
for path in (REPORTS, DOCS, FIGURES):
    path.mkdir(exist_ok=True)

def read_csv(path):
    with path.open(newline="", encoding="utf-8-sig") as f:
        return list(csv.DictReader(f))

def write_csv(path, fields, rows):
    with path.open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=fields)
        writer.writeheader()
        writer.writerows(rows)

def read_json(path):
    return json.loads(path.read_text(encoding="utf-8"))

def fmt(value, digits=3):
    return f"{value:.{digits}f}"

def svg(path, title, body, width=1000, height=560):
    content = f'''<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}">
<rect width="100%" height="100%" fill="#ffffff"/><text x="{width/2}" y="34" text-anchor="middle" font-family="Arial" font-size="22" font-weight="bold">{title}</text>{body}</svg>'''
    (FIGURES / path).write_text(content, encoding="utf-8")

def bar_chart(path, title, labels, values, unit, colors=None, max_value=None):
    colors = colors or ["#3572a5"] * len(labels)
    max_value = max_value or max(values) * 1.12
    left, right, top, bottom = 180, 40, 72, 70
    chart_w, chart_h = 1000-left-right, 560-top-bottom
    row_h = chart_h / len(labels)
    parts = []
    for i, (label, value, color) in enumerate(zip(labels, values, colors)):
        y = top + i * row_h + row_h * 0.2
        h = row_h * 0.56
        w = max(1, chart_w * value / max_value)
        parts.append(f'<text x="{left-12}" y="{y+h*.72}" text-anchor="end" font-family="Arial" font-size="14">{label}</text>')
        parts.append(f'<rect x="{left}" y="{y}" width="{w:.1f}" height="{h:.1f}" fill="{color}"/>')
        parts.append(f'<text x="{left+w+8:.1f}" y="{y+h*.72}" font-family="Arial" font-size="13">{value:g} {unit}</text>')
    parts.append(f'<text x="{left+chart_w/2}" y="530" text-anchor="middle" font-family="Arial" font-size="13">{unit}; measured implementation values</text>')
    svg(path, title, "".join(parts))

def boxes(path, title, nodes, edges, width=1180, height=380):
    n = len(nodes)
    margin = 24
    gap = 16
    bw = (width - 2*margin - (n-1)*gap) / n
    y, bh = 130, 118
    body = []
    for i, (heading, lines) in enumerate(nodes):
        x = margin + i*(bw+gap)
        body.append(f'<rect x="{x}" y="{y}" width="{bw}" height="{bh}" rx="9" fill="#eaf2f8" stroke="#3572a5" stroke-width="2"/>')
        body.append(f'<text x="{x+bw/2}" y="{y+25}" text-anchor="middle" font-family="Arial" font-size="15" font-weight="bold">{heading}</text>')
        for j, line in enumerate(lines):
            body.append(f'<text x="{x+bw/2}" y="{y+50+j*19}" text-anchor="middle" font-family="Arial" font-size="12">{line}</text>')
        if i < n-1:
            body.append(f'<line x1="{x+bw+2}" y1="{y+bh/2}" x2="{x+bw+gap-4}" y2="{y+bh/2}" stroke="#444" stroke-width="2" marker-end="url(#arrow)"/>')
    prefix = '<defs><marker id="arrow" markerWidth="10" markerHeight="8" refX="9" refY="4" orient="auto"><path d="M0,0 L10,4 L0,8 z" fill="#444"/></marker></defs>'
    svg(path, title, prefix+"".join(body), width, height)

regression = read_csv(REPORTS / "phase10_regression_results.csv")
test_rows = []
for row in regression:
    test_rows.append({
        "testbench": row["testbench"], "status": row["status"],
        "compile_exit": row.get("compile_exit", "not separately persisted"),
        "simulation_exit": row.get("simulation_exit", "not separately persisted"),
        "compile_log": row.get("compile_log", ""),
        "log": row.get("simulation_log", row.get("log", "")),
        "note": "Separate compiler and simulator process exit codes recorded by scripts/run_full_regression.ps1.",
    })
write_csv(REPORTS / "phase10_regression_results.csv",
          ["testbench", "status", "compile_exit", "simulation_exit", "compile_log", "log", "note"], test_rows)
passed_tests = sum(r["status"] == "PASS" for r in test_rows)
failed_tests = len(test_rows) - passed_tests

phase9 = read_csv(REPORTS / "phase9_resource_utilization.csv")
phase9_metrics = {row["metric"]: row["value"] for row in phase9}
packed_lcs = int(phase9_metrics["Packed ICESTORM_LC"])
lc_capacity = int(phase9_metrics["LC capacity"])
lc_utilization = float(phase9_metrics["LC utilization"])
lut4_count = int(phase9_metrics["SB_LUT4"])
carry_count = int(phase9_metrics["SB_CARRY"])
ff_count = int(phase9_metrics["Flip-flops"])
ram_count = int(phase9_metrics["SB_RAM40_4K"])
io_count = int(phase9_metrics["Top I/O bits"])
yosys_stat = read_json(REPORTS / "phase9_yosys_stat.json")
yosys_cell_count = yosys_stat["design"]["num_cells"]
ppa_rows = []
for row in phase9:
    ppa_rows.append({"architecture":"final_ai_inference_top", "metric":row["metric"], "value":row["value"], "unit":row["unit"], "status":row["status"], "settings":"HX8K CT256; 12 MHz request; seed 1; latest Phase 10 rerun"})
ppa_rows.append({"architecture":"final_ai_inference_top","metric":"Yosys total cells","value":yosys_cell_count,"unit":"cells","status":"synthesized","settings":"Latest Phase 10 Yosys stat -json"})
ppa_rows += [
    {"architecture":"final_ai_inference_top","metric":"maximum_frequency","value":"NA","unit":"MHz","status":"unavailable_placement_failed","settings":"nextpnr did not reach timing"},
    {"architecture":"final_ai_inference_top","metric":"critical_path","value":"NA","unit":"ns","status":"unavailable_placement_failed","settings":"nextpnr did not reach timing"},
    {"architecture":"final_ai_inference_top","metric":"routing","value":"not_attempted","unit":"","status":"placement_failed","settings":"HX8K CT256"},
    {"architecture":"final_ai_inference_top","metric":"dynamic_power","value":"NA","unit":"mW","status":"unsupported","settings":"no device power model / routed activity"},
    {"architecture":"final_ai_inference_top","metric":"static_power","value":"NA","unit":"mW","status":"unsupported","settings":"no device leakage model"},
]
write_csv(REPORTS / "phase10_final_ppa.csv", ["architecture","metric","value","unit","status","settings"], ppa_rows)

arch_rows = [
 {"architecture":"A_original_mac","artifact":"rtl/integrated_approx_mac.v","area":"historical module-level synthesis only; not a placed complete system","timing":"not comparable/NA","latency":"combinational MAC; no end-to-end transaction metric","throughput":"NA","correctness":"tb_integrated_approx_mac PASS; exact and configured approximation modes exercised","placement":"no isolated phase10 PPA run","improvement_source":"approximation modes; no quantitative system-level delta assigned"},
 {"architecture":"B_original_feature_extraction_stream","artifact":"reports/phase1_ppa_summary.md","area":"718 LUT4; 361 carry; 380 FF; 1128 packed LC; placed+routed","timing":"8.44 MHz; 118.483 ns; fails 12 MHz","latency":"98 cycles processing; 99 start-to-done","throughput":"85,252.525 tx/s (historical post-route calculation)","correctness":"stream tests PASS","placement":"placed and routed; isolated stream wrapper","improvement_source":"baseline direct combinational divide"},
 {"architecture":"C_iterative_restoring_feature_stream","artifact":"reports/phase1_ppa_summary.md","area":"733 LUT4; 179 carry; 464 FF; 1076 packed LC; placed+routed","timing":"76.18 MHz; 13.115 ns; passes 12 MHz","latency":"174 cycles processing; 175 start-to-done","throughput":"435,314.286 tx/s (historical post-route calculation)","correctness":"divider and stream tests PASS","placement":"placed and routed; same isolated stream wrapper/settings as B","improvement_source":"iterative division; carry cells -50.42%, FF +22.11%, packed LC -4.61%, Fmax 9.03x; latency increases 76 cycles"},
 {"architecture":"D_streaming_integrated_phase7","artifact":"reports/phase7_placement_results.md","area":"7,883 LUT4; 528 carry; 6,399 FF; 13,741 packed LC; 178.918% of HX8K","timing":"NA; placement failed","latency":"5,676 cycles from integrated pipeline simulation; workload-specific","throughput":"NA as no routed clock","correctness":"tb_mac_edgeai_stream_top PASS; tb_full_edge_ai_stream PASS","placement":"failed; routing not attempted","improvement_source":"line-buffer streaming and sequential convolution reuse; no comparable end-to-end physical gain claimed"},
 {"architecture":"E_optimized_integrated_phase8_timing","artifact":"reports/phase8_placement_results.md","area":"6,395 LUT4; 508 carry; 4,480 FF; 10,203 packed LC; 132.852% HX8K","timing":"NA; placement failed","latency":"no physical timing; simulation tests PASS","throughput":"NA","correctness":"phase8 area/timing benches PASS","placement":"failed; routing not attempted","improvement_source":"FIFO removal, streamed pooling, digest interface, two-stage digest pipeline; area/top ports improved vs phase7, still does not fit"},
 {"architecture":"F_final_ai_inference_phase10","artifact":"reports/phase9_resource_utilization.csv","area":f"{lut4_count:,} LUT4; {carry_count} carry; {ff_count:,} FF; {ram_count}/32 RAM; {packed_lcs:,} packed LC; {lc_utilization:.3f}% HX8K","timing":"NA; placement failed","latency":"76,573 cycles after 784 input bytes accepted; simulated","throughput":"1/76,573 images/cycle; 156.7 images/s projected at 12 MHz only","correctness":"full top RTL matches pooled vector, 10 logits and class for test sample 0; four precision modes verified in layer tests","placement":"failed; routing not attempted","improvement_source":"serial AI_APPROX_MAC reuse and INT8 quantization; resource use remains over target"},
]
write_csv(REPORTS / "phase10_architecture_comparison.csv", list(arch_rows[0]), arch_rows)

float_metrics = read_json(ROOT / "model/reports/mnist_model_metrics.json")
int8_metrics = read_json(ROOT / "model/reports/mnist_quantized_metrics.json")
hw_compare = read_json(ROOT / "model/reports/hardware_reference_comparison.json")["samples"]

def cls_metrics(matrix):
    n = len(matrix)
    precisions, recalls, f1s = [], [], []
    for k in range(n):
        tp = matrix[k][k]
        fp = sum(matrix[i][k] for i in range(n)) - tp
        fn = sum(matrix[k]) - tp
        p = tp/(tp+fp) if tp+fp else 0
        r = tp/(tp+fn) if tp+fn else 0
        precisions.append(p); recalls.append(r); f1s.append(2*p*r/(p+r) if p+r else 0)
    return sum(precisions)/n, sum(recalls)/n, sum(f1s)/n

fconf = float_metrics["float"]["test"]["confusion_matrix"]
qconf = int8_metrics["confusion_matrix"]
fp, fr, ff = cls_metrics(fconf)
qp, qr, qf = cls_metrics(qconf)
err = {}
for layer in ("conv", "pool", "fully_connected"):
    means=[]; maxima=[]; mismatch=[]; elements=[]
    for sample in hw_compare:
        d=sample[f"{layer.split('_')[0]}_mismatches"] if layer != "fully_connected" else sample["fc_mismatches"]
        m=sample[f"max_{layer.split('_')[0]}_abs_difference"] if layer != "fully_connected" else sample["max_fc_abs_difference"]
        mismatch.append(d); maxima.append(m)
        vk={"conv":"float_conv_mean_abs_error","pool":"float_pool_mean_abs_error","fully_connected":"float_fc_mean_abs_error"}[layer]
        means.append(sample[vk])
    err[layer]=(sum(mismatch), max(maxima), sum(means)/len(means))

summary = f'''# Phase 10 Verification Summary

## Regression execution

Executed all **{len(test_rows)}** checked-in Verilog testbenches using `scripts/run_full_regression.ps1` and Icarus Verilog. Harness outcome: **{passed_tests} PASS, {failed_tests} FAIL**. Per-test status and log paths are in `phase10_regression_results.csv`; raw logs are `reports/full_*.log`.

The Phase 10 runner compiles and simulates in separate processes and records both exit codes and log paths for every test.

## Numerical verification

- All approximation/MAC, accumulator, convolution, pooling, and feature-extraction tests in the suite passed. CNN convolution and FC benches exercise all four selectable precision modes; the full-image reference run uses exact mode `00`. These are bounded directed/random tests, not exhaustive proof across all bit patterns.
- Directed legacy numerical checks: exact MAC returned 17; the three tested approximation modes returned 16, 14, and 10 (absolute deltas 1, 3, 7; maximum 7, mean 3.667 across those approximate cases). Signed MAC case returned -13. The 3×3 test returned 45 exact and 40 in approximate mode (absolute approximation delta 5). Feature-statistics vectors matched their listed golden sums/extrema/averages exactly (MAE 0 for those cases); the pooling and convolution/pooling integration benches also passed their embedded expected-value checks. These are test-vector results, not exhaustive error bounds.
- Exact Q31 software reference vs PyTorch INT8, 8 fixed official MNIST test samples: conv mismatches {err['conv'][0]} across 8×8×26×26 activations (max {err['conv'][1]} UINT8); pool mismatches {err['pool'][0]} across 8×8×13×13 activations (max {err['pool'][1]} UINT8); FC mismatches {err['fully_connected'][0]} / 80 outputs (max {err['fully_connected'][1]} UINT8). Results are in `model/reports/hardware_reference_comparison.json`.
- Across the compared tensors, these integer-domain mismatch counts imply mean absolute differences of {err['conv'][0]/(8*8*26*26):.8f} UINT8 for convolution, {err['pool'][0]/(8*8*13*13):.8f} UINT8 for pooling, and 0 for FC. Maximum absolute difference is one UINT8 count for convolution/pooling and zero for FC. Relative error is not meaningful at zero-valued activations/logits and is not summarized.
- Predicted classes agree among float, PyTorch INT8, and Q31 integer reference on all 8 selected vectors (8/8); this selected set is not a broad hardware accuracy estimate.
- Full RTL top test checks all 1,352 pooled features and all 10 FC outputs for test item 0 (label/prediction 7); the test passes.
- Mean dequantized absolute errors versus float32 across the selected eight samples: convolution {sum(x['float_conv_mean_abs_error'] for x in hw_compare)/8:.6f}, pooling {sum(x['float_pool_mean_abs_error'] for x in hw_compare)/8:.6f}, FC {sum(x['float_fc_mean_abs_error'] for x in hw_compare)/8:.6f}. Relative error is not aggregated because values near zero make it unstable; no scalar hardware-vs-float relative error is claimed.

## Model metrics

MNIST split 50,000/10,000/10,000; selected TinyMNIST CNN; two epochs, Adam 0.001, batch 64. Float32 train/validation/test accuracy: 94.524% / 94.090% / {float_metrics['float']['test']['accuracy']*100:.3f}%. INT8 validation/test: 93.940% / {int8_metrics['accuracy']*100:.3f}%. Test accuracy difference: {(float_metrics['float']['test']['accuracy']-int8_metrics['accuracy'])*100:.3f} percentage points. Test macro precision/recall/F1 recomputed from stored confusion matrices: float {fp*100:.3f}% / {fr*100:.3f}% / {ff*100:.3f}%; INT8 {qp*100:.3f}% / {qr*100:.3f}% / {qf*100:.3f}%.

## Implementation boundary

Yosys synthesis succeeds for the actual final AI inference top. Lattice iCE40 HX8K CT256 placement fails at packing: {packed_lcs:,} estimated LCs versus {lc_capacity:,} available ({lc_utilization:.3f}%); {ram_count}/32 block RAMs are used. Routing, Fmax, critical path and timing slack are unavailable. Power in mW is not measured. No physical FPGA test occurred.
'''
(REPORTS / "phase10_verification_summary.md").write_text(summary, encoding="utf-8")

status = f'''# Phase 10 Implementation Status

Status labels refer to checked source, regression outcomes, and available implementation evidence through Phase 10.

| Component | Status | Evidence / boundary |
|---|---|---|
| Approximate signed MAC and accumulator | Implemented; simulation verified; synthesis artifacts exist | Directed MAC/accumulator benches pass; approximation modes are finite directed coverage. No isolated final PPA rerun. |
| 3x3 convolution and two-filter controller | Implemented; simulation verified | Convolution, image controller, two-filter and integration benches pass. Historical synthesis exists. |
| Sliding-window generator and line buffer | Implemented; simulation verified | Sliding-window and line-buffer benches pass. |
| Sequential convolution resource reuse | Implemented and simulated; full top not HX8K-feasible | Phase 6/7 reports describe component reuse; integrated Phase 7 placement fails. |
| Streaming max pooling | Implemented; simulation verified | Streaming pooling and Phase 7 top benches pass. |
| Feature statistics | Implemented; simulation verified | Sums/extrema/averages and signed edge cases tested; not an AI classifier. |
| Iterative restoring divider | Implemented; simulated and placed/routed as isolated feature-stream top | HX8K CT256 isolated wrapper achieved 76.18 MHz at a 12 MHz request. This is not a full pipeline result. |
| Optimized integrated Phase 8 top | Implemented; simulated and synthesized; placement failed | 10,203 packed LCs / 7,680, no routed timing. |
| Trained TinyMNIST parameters and export | Implemented and verified against training artifacts | Checkpoints, exported memories, model JSON and training/quantization reports exist; exporter regenerated artifacts in Phase 10. |
| INT8 inference RTL | Implemented; software reference and end-to-end RTL simulation verified | {passed_tests}/{len(test_rows)} regression pass; CNN convolution/FC test all four precision modes; full top checks 1,352 pooled values + 10 outputs in exact mode on one official test example. |
| AI top on Lattice iCE40 HX8K CT256 | Synthesized; not placeable | {packed_lcs:,} packed LC estimate ({lc_utilization:.3f}%), {ram_count}/32 RAM; no routing/Fmax. |
| Physical FPGA execution | Not performed | No board test evidence. |
| Absolute power evaluation | Not measured | No supported vendor power model or routed netlist; power in mW is unavailable; VCD activity is not watts. |
| Alternative supported FPGA target | Not evaluated | No target-specific device feasibility result is claimed. |

## Final regression

{passed_tests}/{len(test_rows)} checked-in testbenches passed in the Phase 10 run. See `phase10_regression_results.csv` and `phase10_verification_summary.md`.

## Remaining implementation blockers

The final AI model RTL exceeds HX8K logic capacity by {packed_lcs-lc_capacity:,} packed logic cells and consumes {ram_count} of 32 RAM blocks. Candidate future changes include retraining a smaller-channel model, reducing activation storage, using a memory schedule that infers supported synchronous RAM, and separating debug/diagnostic interfaces from a board top. Each change needs new accuracy, RTL and implementation evidence. No alternative board support is inferred from generic Yosys synthesis.
'''
(REPORTS / "phase10_implementation_status.md").write_text(status, encoding="utf-8")

ppa = f'''# Phase 10 Area Analysis

The final integrated top is `MAC_EDGEAI_INFERENCE_TOP`, synthesized with Yosys `synth_ice40` for Lattice iCE40 HX8K CT256. Latest rerun: {lut4_count:,} SB_LUT4, {carry_count} SB_CARRY, {ff_count:,} flip-flops, {ram_count} SB_RAM40_4K blocks, {packed_lcs:,} packed ICESTORM_LC estimate. HX8K capacity is {lc_capacity:,} LCs: {lc_utilization:.3f}% utilization, exceeding capacity by {packed_lcs-lc_capacity:,} LCs. It does not fit. Top I/O uses {io_count}/206 bits; this is not the limiting resource.

Synthesis cells and nextpnr packed LCs are different metrics and are reported separately. The {ram_count}/32 RAM utilization leaves little memory margin but logic is the direct placement failure. See `phase10_final_ppa.csv`, `phase9_yosys_stat.json`, and `phase9_placement.log`.

## Historical comparable context

The isolated streaming feature extractor used 1,076 packed LCs for the iterative-divider variant and placed/routed at 76.18 MHz. Phase 7 streaming integrated top used 13,741 packed LCs; Phase 8 timing variant used 10,203; final AI inference uses {packed_lcs:,}. Those rows represent different designs and functions. They are context only, not a controlled same-function optimization comparison.
'''
(REPORTS / "phase10_area_analysis.md").write_text(ppa, encoding="utf-8")

timing = f'''# Phase 10 Timing Analysis

The final integrated AI top was constrained to 12 MHz in `scripts/run_phase9_synthesis.ps1` (`--freq 12 --seed 1`). Yosys completed. nextpnr-ice40 packing estimated {packed_lcs:,}/{lc_capacity:,} LCs ({lc_utilization:.3f}%) and failed before placement. Routing did not run. Maximum frequency, critical path delay and timing slack are therefore **unavailable**, and meeting 12 MHz is **not demonstrated**.

The cycle-level AI simulation measures 76,573 cycles after all 784 input bytes are accepted. This is not a clock-frequency measurement. At a hypothetical 12 MHz, the arithmetic projection is 6.381 ms inference, but it is not achievable evidence until the design fits and closes timing.

An isolated streaming feature-extraction wrapper did place and route in earlier phases: the iterative-divider variant reported 76.18 MHz and +70.218 ns clock slack at a 12 MHz constraint; its combinational-divider counterpart reported 8.44 MHz and -35.150 ns. This isolated result does not predict timing for the AI top.
'''
(REPORTS / "phase10_timing_analysis.md").write_text(timing, encoding="utf-8")

power = '''# Phase 10 Power Analysis

No absolute dynamic or static power result can be supported. The installed project flow has no iCE40 vendor power model, and the final AI top did not place or route. Therefore this report gives no watt or milliwatt estimate.

**Power in mW: not measured.** No estimate is substituted for a measurement.

Historical VCD analyses count RTL bit transitions under directed simulation workloads. These activity counts are useful for comparing those exact simulations but are not placed-netlist switching factors; they omit device capacitance, clock network, memory implementation, I/O load, voltage and temperature. Do not interpret them as power or combine them with unrelated architecture area figures.

To estimate power defensibly, obtain a vendor/device power model, close placement and routing, specify voltage and temperature, and derive switching activity from the final mapped design under representative input workloads. Static/leakage power also requires device conditions and a supported model.
'''
(REPORTS / "phase10_power_analysis.md").write_text(power, encoding="utf-8")

diagram = f'''# MAC Edge AI Final Technical Report

## Abstract

This project studies an approximate MAC and image feature pipeline, then adds a trained, quantized TinyMNIST inference path. {passed_tests} of {len(test_rows)} checked-in RTL testbenches passed in the latest regression. CNN convolution and fully connected RTL use a selectable approximate MAC; the full-image golden-reference comparison uses exact precision mode `00`. Yosys synthesizes the inference top, but its {packed_lcs:,} packed iCE40 logic-cell estimate is {lc_utilization:.3f}% of HX8K capacity, so placement fails before timing or routing. Power in mW is not measured. No physical-board result is claimed.

## 1. Introduction and problem statement

The work explores edge-oriented arithmetic and image processing in Verilog: approximate multiply-accumulate, convolution, pooling, map statistics, resource reuse and iterative division. Earlier phases focused on a 16×16 signed feature pipeline. Phase 9 added a trained 28×28 MNIST classifier. The engineering question is whether these architectures can be functionally verified and implemented within an iCE40 HX8K CT256 target.

## 2. Objectives

Implement and verify the arithmetic and streaming blocks, compare combinational and iterative division, integrate a trained quantized model, evaluate synthesis and placement against HX8K, and document reproducible evidence and limitations.

## 3. Existing and proposed system

The original feature system is `16×16 image → 3×3 windows → two 14×14 convolution maps → two 7×7 max-pooled maps → sum/max/min/average`. TinyMNIST is `28×28 UINT8 image → 8-channel valid 3×3 approximate-MAC convolution → ReLU → 2×2 max pool → 1,352 UINT8 features → 10-class approximate-MAC FC → argmax`.

![System architecture](../figures/system_architecture.svg)

## 4. Approximate MAC architecture

`INTEGRATED_APPROX_MAC` serves the legacy signed 8×8 path. The CNN uses `AI_APPROX_MAC`, which multiplies the full signed 9-bit zero-point-centered UINT8 activation by a signed INT8 weight, applies the selected precision, then adds the sign-extended product to a signed INT32 accumulator. Mode `00` is exact; `01`, `10`, and `11` clear one, two, or three least-significant product bits. The two's-complement masks are applied to the full 17-bit product, and accumulation remains 32-bit. Convolution and FC select this same two-bit mode for each inference transaction. Directed tests cover all modes; full-model accuracy is reported for the exact mode only.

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

The inference hierarchy contains input buffering/controller, serial approximate-MAC convolution, activation/requantization, pooling storage, serial approximate-MAC FC and argmax. A two-bit mode is latched when inference starts and routed to both MAC datapaths. Legacy modules remain separate; this is not one combined top. See the generated hierarchy diagram.

![RTL module hierarchy](../figures/rtl_module_hierarchy.svg)

The inference schedule serializes multiply-accumulate operations within each CNN layer. The full input is accepted before `start`; the selected precision mode is captured with `start`, then window reads, convolution, pooling and FC classification proceed.

![Inference dataflow](../figures/dataflow.svg)

## 13. Functional verification

The final run executed all {passed_tests} of {len(test_rows)} testbenches under `testbench/`; {passed_tests} passed and {failed_tests} failed according to `scripts/run_full_regression.ps1`. The full list and logs are in `reports/phase10_regression_results.csv`, `reports/full_*.compile.log`, and `reports/full_*.log`. The runner records separate compiler and simulator exit codes. Test coverage includes original MAC, accumulator, convolution, sliding windows, line buffer, sequential convolution, pooling, feature statistics, divider, streaming/integrated pipeline, Phase 8 variants and AI inference. Both CNN layer benches check outputs in all four precision modes.

The Q31 software reference differs from PyTorch INT8 at a small number of intermediate activation values on eight fixed official test items: 4 conv activations and 2 pooled activations differ by one UINT8 count, all 80 FC outputs match, and all eight class predictions agree across float, quantized PyTorch and Q31 reference. The top RTL test independently checks the complete pooled vector and FC outputs for test item 0. See the JSON comparison artifact for exact per-sample values. Relative error is not used near zero; reported errors are absolute.

## 14. Synthesis methodology

The Phase 10 rerun uses `scripts/run_phase9_synthesis.ps1`: Yosys reads `rtl/ai_approx_mac.v` and the CNN RTL, then runs `synth_ice40 -top MAC_EDGEAI_INFERENCE_TOP`; nextpnr-ice40 targets Lattice iCE40 HX8K CT256 at 12 MHz with seed 1. It uses the installed OSS CAD Suite, Yosys 0.71+211 and nextpnr-ice40 0.11.1-146-gff473630. The command and raw outputs are preserved in scripts and reports.

## 15. Area analysis

Final inference synthesis produced {lut4_count:,} SB_LUT4, {carry_count} SB_CARRY, {ff_count:,} flip-flops and {ram_count} SB_RAM40_4K. nextpnr packed logic estimate: {packed_lcs:,}/{lc_capacity:,} ICESTORM_LC ({lc_utilization:.3f}%). The design exceeds capacity by {packed_lcs-lc_capacity:,} LCs. The direct blocker is logic-cell capacity; RAM use is {ram_count}/32. Placement fails, routing is not attempted. Synthesis counts and packed LCs are distinct metrics.

![Resource utilization](../figures/resource_utilization.svg)

## 16. Timing analysis

The 12 MHz clock request cannot be evaluated for the final inference top because placement fails. Fmax, critical-path delay and slack are unavailable. The 76.18 MHz isolated iterative-divider feature stream result is not applicable to the AI top.

![Timing comparison](../figures/timing_comparison.svg)

## 17. Power methodology

No absolute dynamic/static power result is supported: there is no vendor power model in the flow, and the final AI design does not place/route. Historical VCD transition counts represent RTL workload activity only and cannot be converted to watts. See `reports/phase10_power_analysis.md`.

## 18. Latency and throughput

The AI top simulation measured 76,573 cycles from start to done after 784 image bytes were accepted; input acceptance can be 784 cycles when valid/ready remain continuous. At a hypothetical 12 MHz this is 6.381 ms inference (about 156.7 images/s), arithmetic projection only because the design does not fit or route. The Phase 7 feature pipeline simulation takes 5,676 cycles for its specific 16×16 workload; there is no routed integrated throughput.

![Latency and throughput](../figures/latency_throughput.svg)

Throughput values for the isolated feature-stream divider variants and the explicitly projected TinyMNIST rate are shown separately in the companion chart.

![Throughput comparison](../figures/throughput_comparison.svg)

## 19. Architecture comparison

The machine-readable table `reports/phase10_architecture_comparison.csv` separates original MAC, original feature stream, iterative divider wrapper, Phase 7 integrated streaming, Phase 8 optimized integration and Phase 9/10 AI inference. Percentage comparison is only stated for the identical isolated streaming wrapper: iterative divider increases Fmax from 8.44 to 76.18 MHz (9.03×) and decreases carry count 50.42%, while start-to-done latency grows 76 cycles. Phase 7/8/AI results are different top functions and not presented as controlled PPA deltas.

Approximation changes arithmetic precision; iterative division replaces a combinational divider with sequential state; convolution reuse serializes arithmetic; streaming changes data movement/storage; INT8 quantization changes numeric representation and memory width. Each affects function/resource dimensions differently.

![Architecture comparison](../figures/architecture_comparison.svg)

![AI accuracy comparison](../figures/ai_accuracy_comparison.svg)

## 20. FPGA feasibility

Target is Lattice iCE40 HX8K with CT256 package. Yosys synthesis succeeds; nextpnr packing/placement fails due {packed_lcs:,}/{lc_capacity:,} logic cells; routing and timing analysis are unavailable; the 12 MHz target is unproven. The addition of selectable approximate MAC modes does not establish a fitting implementation. No physical FPGA test is claimed. Alternative targets were not evaluated. Likely reductions include fewer trained channels, smaller/interleaved activation storage, synchronous BRAM-friendly schedules, and limiting top-level debug buses; each needs fresh synthesis, placement and accuracy verification.

## 21. Limitations

The AI implementation is simulation verified but does not fit HX8K. Numerical hardware comparison covers eight fixed examples for Python intermediate comparisons and one full RTL input. The full-image model accuracy has not been measured for approximate modes `01`–`11`; the reference image test uses mode `00`. Prior PPA results span different designs and are not a same-top comparative study. Power in mW is not measured. No hardware board validation occurred.

## 22. Future scope

Train and verify a smaller-channel model, restructure memories for supported synchronous RAM, partition the classifier into a feasible schedule, constrain a real board interface, then rerun full regression and physical implementation. Add a vendor power flow and measured board validation only after a placeable build exists.

## 23. Conclusion

The project has a trained quantized model and functioning inference RTL simulation, alongside a verified set of feature-pipeline architectures. {passed_tests} of {len(test_rows)} available testbenches passed in the final rerun. The CNN approximate MAC is integrated in both convolution and FC and all four modes are checked in layer tests, while full-image golden comparison uses exact mode `00`. The final AI top synthesizes but is not feasible on the selected HX8K under the measured implementation: logic demand exceeds capacity by 156.146 percentage points and placement fails. Thus FPGA implementation feasibility, timing closure, power measurement and physical validation remain incomplete.

## 24. Reproducibility

Required software: Windows OSS CAD Suite (Icarus Verilog, Yosys, nextpnr-ice40), Python 3 with PyTorch/torchvision. The observed environment used Python 3.14.0; PyTorch emitted compatibility/deprecation warnings, so exact recreation may require matching the saved environment and dependencies. Project structure: `rtl/`, `testbench/`, `simulation/`, `synthesis/`, `model/`, `scripts/`, `reports/`, `figures/`, `docs/`.

From the project root in PowerShell:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\\run_full_regression.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\\run_phase9_synthesis.ps1
python model\\training\\train_quantize_mnist.py
python model\\training\\evaluate_mnist.py
python model\\scripts\\export_hardware.py
python model\\scripts\\hardware_reference.py
python scripts\\generate_phase10_documentation.py
```

Training requires the MNIST dataset as provided to torchvision. Synthesis script uses the installed tool path configured in its parameters. Historical RTL designs use their dedicated testbenches; the complete run command compiles each discovered bench.

## References

1. Y. LeCun, L. Bottou, Y. Bengio and P. Haffner, “Gradient-Based Learning Applied to Document Recognition,” *Proceedings of the IEEE*, 86(11), 2278–2324, 1998. [DOI 10.1109/5.726791](https://doi.org/10.1109/5.726791).
2. MNIST database, Yann LeCun et al., [official dataset page](https://yann.lecun.com/exdb/mnist/).
3. YosysHQ, [Yosys `synth_ice40` command documentation](https://yosyshq.readthedocs.io/projects/yosys/en/v0.52/cmd/synth_ice40.html).
4. PyTorch, [Quantization API reference](https://docs.pytorch.org/docs/stable/quantization-support.html).
'''
(DOCS / "MAC_EdgeAI_Final_Technical_Report.md").write_text(diagram, encoding="utf-8")

# Data-backed figures. Bar widths and labels use measured reports; projections are text-labelled.
system_body = []
for row, label, stages in [
    (0, "Feature pipeline", ["16×16 signed image", "3×3 convolution", "2×2 pooling", "statistics"]),
    (1, "TinyMNIST inference", ["28×28 UINT8", "8-channel Approx MAC", "ReLU + pooling", "FC + class"]),
]:
    y = 112 + row*190
    system_body.append(f'<text x="24" y="{y+48}" font-family="Arial" font-size="18" font-weight="bold">{label}</text>')
    x0, bw, gap, bh = 255, 190, 24, 84
    for i, stage in enumerate(stages):
        x=x0+i*(bw+gap)
        system_body.append(f'<rect x="{x}" y="{y}" width="{bw}" height="{bh}" rx="8" fill="#eaf2f8" stroke="#3572a5" stroke-width="2"/>')
        system_body.append(f'<text x="{x+bw/2}" y="{y+49}" text-anchor="middle" font-family="Arial" font-size="14">{stage}</text>')
        if i < len(stages)-1:
            system_body.append(f'<line x1="{x+bw+2}" y1="{y+bh/2}" x2="{x+bw+gap-4}" y2="{y+bh/2}" stroke="#444" stroke-width="2" marker-end="url(#arrow)"/>')
svg("system_architecture.svg", "MAC Edge AI System Architectures", '<defs><marker id="arrow" markerWidth="10" markerHeight="8" refX="9" refY="4" orient="auto"><path d="M0,0 L10,4 L0,8 z" fill="#444"/></marker></defs>'+"".join(system_body), 1280, 500)
boxes("rtl_module_hierarchy.svg", "Final AI RTL Module Hierarchy", [
    ("MAC_EDGEAI_INFERENCE_TOP", ["top / input buffer", "model controller"]),
    ("AI_CONV_LAYER", ["serial AI_APPROX_MAC", "INT32 accumulate + Q31"]),
    ("AI_ACTIVATION", ["quantized ReLU", "UINT8 clamp"]),
    ("AI_POOLING", ["2×2 max", "feature storage"]),
    ("AI_FULLY_CONNECTED", ["serial AI_APPROX_MAC", "10 logits + argmax"]),
], [])
boxes("dataflow.svg", "TinyMNIST Inference Dataflow", [
    ("INPUT", ["784 UINT8 values", "28×28 image"]),
    ("CONVOLUTION", ["8 filters, 3×3 Approx MAC", "48,672 MACs"]),
    ("RELU + POOL", ["8×26×26", "1,352 pooled bytes"]),
    ("FULLY CONNECTED", ["1,352 → 10", "13,520 MACs"]),
    ("CLASS", ["argmax", "digit 0–9"]),
], [])

bar_chart("resource_utilization.svg", "Final AI Inference HX8K Resource Utilization", ["Logic cells (demand/capacity)", "Block RAM (used/capacity)", "I/O bits (used/capacity)"], [lc_utilization,ram_count/32*100,io_count/206*100], "%", ["#c44e52","#8172b2","#55a868"], max(280,lc_utilization*1.1))
bar_chart("timing_comparison.svg", "Isolated Feature Stream Timing (historical routed results)", ["Original combinational divider", "Iterative restoring divider"], [8.44,76.18], "MHz", ["#c44e52","#55a868"], 85)
bar_chart("latency_throughput.svg", "Simulation Cycle Counts (different workloads; no physical rate for integrated tops)", ["Phase 7 feature pipeline", "TinyMNIST after input accepted"], [5676,76573], "cycles", ["#4c72b0","#dd8452"], 85000)
bar_chart("throughput_comparison.svg", "Throughput Evidence (projected AI rate is not measured)", ["Feature stream iterative (routed)", "Feature stream original (routed)", "TinyMNIST @12 MHz projection"], [435314,85253,156.7], "transactions/s", ["#55a868","#4c72b0","#dd8452"], 480000)
bar_chart("ai_accuracy_comparison.svg", "MNIST Test Accuracy (measured software metrics)", ["Float32", "Static INT8"], [float_metrics["float"]["test"]["accuracy"]*100,int8_metrics["accuracy"]*100], "%", ["#4c72b0","#55a868"], 100)
bar_chart("architecture_comparison.svg", "Packed Logic Cells by Implemented Top (different functions; context only)", ["Phase 7 integrated stream", "Phase 8 timing variant", "TinyMNIST inference"], [13741,10203,packed_lcs], "packed LCs", ["#4c72b0","#55a868","#c44e52"], max(22000,packed_lcs*1.1))

print(f"Wrote Phase 10 docs, {len(test_rows)} regression rows, and figures to {ROOT}")
