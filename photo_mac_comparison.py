"""Compare the RTL product-LSB truncation modes on one real photograph.

The photo operation is a 3x3 Sobel-style convolution using AI_APPROX_MAC's
signed product masking rule. It is a MAC datapath demonstration, not a person
detector or an AI accuracy measurement. All four outputs use the same input.
"""

from __future__ import annotations

import argparse
import csv
import json
from pathlib import Path

import cv2
import numpy as np


KERNEL = np.array([[-1, 0, 1], [-2, 0, 2], [-1, 0, 1]], dtype=np.int16)
MASKS = {"00": 0x1FFFF, "01": 0x1FFFE, "10": 0x1FFFC, "11": 0x1FFF8}


def signed17(value: np.ndarray) -> np.ndarray:
    value = value & 0x1FFFF
    return np.where(value & 0x10000, value - 0x20000, value)


def convolution(gray: np.ndarray, mode: str) -> np.ndarray:
    padded = cv2.copyMakeBorder(gray, 1, 1, 1, 1, cv2.BORDER_REPLICATE).astype(np.int32)
    accum = np.zeros(gray.shape, dtype=np.int32)
    for ky in range(3):
        for kx in range(3):
            activation = padded[ky:ky + gray.shape[0], kx:kx + gray.shape[1]]
            product = signed17(activation * int(KERNEL[ky, kx]) & MASKS[mode])
            accum += product
    return accum


def display_edges(values: np.ndarray) -> np.ndarray:
    # Same visualization scale across modes, based on exact output.
    return np.clip(np.abs(values), 0, 255).astype(np.uint8)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("image", type=Path, help="Photograph to use as the common input")
    parser.add_argument("--output-dir", type=Path, default=Path("photo_mac_results"))
    parser.add_argument("--show", action="store_true", help="Open a comparison window")
    args = parser.parse_args()

    image = cv2.imread(str(args.image), cv2.IMREAD_COLOR)
    if image is None:
        parser.error(f"Cannot read photograph: {args.image}")
    gray = cv2.cvtColor(image, cv2.COLOR_BGR2GRAY)
    results = {mode: convolution(gray, mode) for mode in MASKS}
    args.output_dir.mkdir(parents=True, exist_ok=True)

    cv2.imwrite(str(args.output_dir / "original.png"), image)
    exact = results["00"]
    rows = []
    for mode in ("00", "01", "10", "11"):
        shown = display_edges(results[mode])
        cv2.imwrite(str(args.output_dir / f"mac_mode_{mode}.png"), shown)
        difference = np.abs(results[mode] - exact)
        cv2.imwrite(str(args.output_dir / f"difference_vs_exact_mode_{mode}.png"),
                    np.clip(difference, 0, 255).astype(np.uint8))
        rows.append({
            "mode": mode,
            "dynamic_precision_mode": {"00": "exact", "01": "discard 1 product LSB",
                                       "10": "discard 2 product LSBs", "11": "discard 3 product LSBs"}[mode],
            "mac_output_min": int(results[mode].min()),
            "mac_output_max": int(results[mode].max()),
            "mean_abs_difference_vs_exact": float(difference.mean()),
            "changed_output_pixels_vs_exact": int(np.count_nonzero(difference)),
        })
    with (args.output_dir / "comparison.csv").open("w", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)

    # One reviewable laptop-screen artifact with all requested report fields.
    screen = np.full((520, 1320, 3), 248, dtype=np.uint8)
    tiles = [cv2.resize(image, (320, 220))] + [cv2.resize(display_edges(results[m]), (320, 220))
                                                for m in ("00", "01", "10", "11")]
    names = ["Original photograph", "Exact MAC 00", "Approx MAC 01", "Approx MAC 10", "Approx MAC 11"]
    positions = [(10, 35, 320, 220), (340, 35, 320, 220),
                 (10, 285, 210, 160), (230, 285, 210, 160), (450, 285, 210, 160)]
    for name, tile, (x, y, width, height) in zip(names, tiles, positions):
        tile = cv2.resize(tile, (width, height))
        cv2.putText(screen, name, (x, y - 8), cv2.FONT_HERSHEY_SIMPLEX, 0.58, (20, 20, 20), 2, cv2.LINE_AA)
        screen[y:y + height, x:x + width] = tile
    lines = [
        "Project output measurements",
        "Same source photograph used in modes 00/01/10/11",
        "MAC output differences vs exact (mean abs):",
        *[f"  {r['mode']}: {r['mean_abs_difference_vs_exact']:.3f}" for r in rows],
        "Standalone MAC FPGA area: 284 logic cells",
        "Standalone MAC reported delay: 18.88 ns",
        "Approx static reference: 1.37 mW (not active MAC power)",
        "Active MAC/CNN power: not measured",
        "Energy efficiency: unavailable without active power",
        "TinyMNIST accuracy, MNIST test set only:",
        "  00 94.46% | 01 94.46% | 10 94.41% | 11 94.33%",
        "Person detector approximate-mode accuracy: unavailable",
        "This photo convolution is a MAC demo, not AI detection.",
    ]
    y = 50
    for index, line in enumerate(lines):
        scale = 0.56 if index else 0.72
        cv2.putText(screen, line, (680, y), cv2.FONT_HERSHEY_SIMPLEX, scale,
                    (30, 30, 30), 2 if index == 0 else 1, cv2.LINE_AA)
        y += 34 if index == 0 else 31
    cv2.imwrite(str(args.output_dir / "comparison_screen.png"), screen)

    # Report only implementation measurements that exist in the project.
    report = {
        "input_image": str(args.image),
        "same_image_used_for_modes": ["00", "01", "10", "11"],
        "operation": "3x3 Sobel-style photo convolution; RTL signed product LSB masks",
        "person_detection": "not performed by this MAC comparison; run person_detection_demo.py separately",
        "ai_accuracy_for_this_photo": "not measured; a labeled task-specific evaluation set is required",
        "existing_tinymnist_integer_reference_accuracy": {"00": 94.46, "01": 94.46, "10": 94.41, "11": 94.33},
        "existing_accuracy_scope": "percent on 10,000 MNIST test images; unrelated to this photograph/person detection",
        "fpga_mac_area_logic_cells": 284,
        "fpga_mac_delay_ns": 18.88,
        "fpga_mac_source_scope": "standalone MAC implementation report; not this photo software runtime or a detector implementation",
        "power_mw": "approximately 1.37 mW datasheet static-core reference only; active power not measured",
        "power_reference_conditions": "iCE40 HX8K, blank pattern, 0 MHz, nominal 1.2 V; not the MAC workload",
        "energy_efficiency": "not measured; no valid active-power measurement",
        "dynamic_precision_mode_used": "see per-mode rows; software evaluates all four modes",
        "mode_results": rows,
    }
    (args.output_dir / "comparison.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(report, indent=2))

    if args.show:
        cv2.imshow("Same-photo MAC precision comparison", screen)
        cv2.waitKey(0)
        cv2.destroyAllWindows()


if __name__ == "__main__":
    main()
