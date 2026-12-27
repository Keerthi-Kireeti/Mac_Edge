"""Turn Yosys and nextpnr logs into the Phase 9 utilization CSV."""

import csv
import json
import re
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
stat_path = ROOT / "reports" / "phase9_yosys_stat.json"
pnr_path = ROOT / "reports" / "phase9_placement.log"
rtl_test_path = ROOT / "reports" / "full_tb_ai_inference_top.log"
regression_path = ROOT / "reports" / "phase11_regression_results.csv"
tb_source_path = ROOT / "testbench" / "tb_ai_inference_top.v"
stat = json.loads(stat_path.read_text())
cells = stat["modules"]["\\MAC_EDGEAI_INFERENCE_TOP"]["num_cells_by_type"]
pnr = pnr_path.read_text() if pnr_path.exists() else ""
rtl_test = rtl_test_path.read_text() if rtl_test_path.exists() else ""

lut4 = cells.get("SB_LUT4", 0)
carry = cells.get("SB_CARRY", 0)
flops = sum(cells.get(kind, 0) for kind in ("SB_DFF", "SB_DFFE", "SB_DFFESR", "SB_DFFSR"))
ram_blocks = cells.get("SB_RAM40_4K", 0)
lc_match = re.search(r"ICESTORM_LC:\s*(\d+)\s*/\s*(\d+)", pnr)
io_match = re.search(r"SB_IO:\s*(\d+)\s*/\s*(\d+)", pnr)
lc_used, lc_capacity = (map(int, lc_match.groups()) if lc_match else (None, 7680))
io_used, io_capacity = (map(int, io_match.groups()) if io_match else (stat["modules"]["\\MAC_EDGEAI_INFERENCE_TOP"]["num_port_bits"], 206))
lc_util = (100.0 * lc_used / lc_capacity) if lc_used is not None else None
placement_failed = "ERROR: Unable to place" in pnr or lc_used is None
freq_match = re.search(r"Max frequency for clock .*?:\s*([0-9.]+) MHz", pnr)
critical_match = re.search(r"Critical path delay:\s*([0-9.]+) ns", pnr)
latency_match = re.search(r"AI INFERENCE LATENCY ns=\d+ cycles=(\d+)", rtl_test)
top_test_passed = False
if regression_path.exists() and rtl_test_path.exists() and tb_source_path.exists():
    with regression_path.open(newline="") as handle:
        top_test_passed = any(
            row["testbench"] == "tb_ai_inference_top" and row["status"] == "PASS"
            for row in csv.DictReader(handle)
        )
    top_test_passed = (
        top_test_passed
        and regression_path.stat().st_mtime >= tb_source_path.stat().st_mtime
        and "AI INFERENCE TOP TEST PASSED" in rtl_test
    )
latency_cycles = (
    int(latency_match.group(1))
    if top_test_passed and latency_match
    else None
)

rows = [
    ("SB_LUT4", lut4, "cells", "synthesized", "Yosys synth_ice40"),
    ("SB_CARRY", carry, "cells", "synthesized", "Yosys synth_ice40"),
    ("Flip-flops", flops, "bits", "synthesized", "Sum of SB_DFF variants"),
    ("SB_RAM40_4K", ram_blocks, "blocks", "synthesized", f"{ram_blocks * 4096} nominal bits"),
    ("Packed ICESTORM_LC", lc_used if lc_used is not None else "", "cells", "placement_failed" if placement_failed else "placed", "nextpnr pack estimate"),
    ("LC capacity", lc_capacity, "cells", "target", "iCE40 HX8K"),
    ("LC utilization", round(lc_util, 3) if lc_util is not None else "", "percent",
     "over_capacity" if lc_used is not None and lc_used > lc_capacity else "within_capacity" if lc_used is not None else "unavailable",
     "Nextpnr estimate"),
    ("Top I/O bits", io_used, "bits", "synthesized", f"{io_used} of {io_capacity} available"),
    ("Clock request", 12, "MHz", "not_evaluated" if placement_failed else "requested", "No routed clock if placement fails"),
    ("Maximum frequency", float(freq_match.group(1)) if freq_match else "", "MHz", "unavailable" if not freq_match else "reported", "nextpnr timing analysis"),
    ("Critical path", float(critical_match.group(1)) if critical_match else "", "ns", "unavailable" if not critical_match else "reported", "nextpnr timing analysis"),
    ("Latency", latency_cycles if latency_cycles is not None else "", "cycles",
     "RTL_simulation" if latency_cycles is not None else "not_measured",
     "Current passing full-top RTL regression; input transfer excluded"),
    ("Throughput", f"1/{latency_cycles}" if latency_cycles is not None else "",
     "images_per_cycle", "RTL_simulation" if latency_cycles is not None else "not_measured",
     "One image per transaction; no clock frequency applied"),
]

out = ROOT / "reports" / "phase9_resource_utilization.csv"
with out.open("w", newline="") as handle:
    writer = csv.writer(handle)
    writer.writerow(("metric", "value", "unit", "status", "notes"))
    writer.writerows(rows)
print(f"Wrote {out}")
