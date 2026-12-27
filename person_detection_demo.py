"""Laptop-side person detection from an image or webcam.

This is a software demonstration using TorchVision's pretrained SSDLite model.
It does not execute the project's Verilog MAC or claim FPGA power/timing.
"""

from __future__ import annotations

import argparse
import csv
import time
from pathlib import Path

import cv2
import numpy as np
import torch
from torchvision.models.detection import SSDLite320_MobileNet_V3_Large_Weights
from torchvision.models.detection import ssdlite320_mobilenet_v3_large


PERSON_CLASS = 1  # TorchVision COCO label index


def load_detector(device: torch.device):
    weights = SSDLite320_MobileNet_V3_Large_Weights.DEFAULT
    model = ssdlite320_mobilenet_v3_large(weights=weights).to(device).eval()
    return model, weights.transforms()


@torch.inference_mode()
def detect(model, transforms, frame: np.ndarray, device: torch.device, threshold: float):
    rgb = cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)
    tensor = torch.from_numpy(rgb).permute(2, 0, 1).float().div_(255.0)
    started = time.perf_counter()
    result = model([transforms(tensor).to(device)])[0]
    if device.type == "cuda":
        torch.cuda.synchronize(device)
    elapsed_ms = (time.perf_counter() - started) * 1000.0

    boxes, scores, labels = result["boxes"].cpu().numpy(), result["scores"].cpu().numpy(), result["labels"].cpu().numpy()
    persons = [(box, float(score)) for box, score, label in zip(boxes, scores, labels)
               if int(label) == PERSON_CLASS and float(score) >= threshold]
    return persons, elapsed_ms


def annotate(frame: np.ndarray, persons, elapsed_ms: float, fps: float | None = None):
    output = frame.copy()
    for box, score in persons:
        x1, y1, x2, y2 = (int(round(v)) for v in box)
        cv2.rectangle(output, (x1, y1), (x2, y2), (40, 220, 40), 2)
        cv2.putText(output, f"Person Detected {score:.1%}", (x1, max(24, y1 - 8)),
                    cv2.FONT_HERSHEY_SIMPLEX, 0.62, (40, 220, 40), 2, cv2.LINE_AA)
    status = f"Person Detected ({len(persons)})" if persons else "No Person Detected"
    cv2.putText(output, status, (12, 28), cv2.FONT_HERSHEY_SIMPLEX, 0.72,
                (40, 220, 40) if persons else (40, 40, 230), 2, cv2.LINE_AA)
    suffix = f"Inference {elapsed_ms:.1f} ms"
    if fps is not None:
        suffix += f" | {fps:.1f} FPS"
    cv2.putText(output, suffix, (12, 56), cv2.FONT_HERSHEY_SIMPLEX, 0.58,
                (255, 255, 255), 2, cv2.LINE_AA)
    return output


def write_measurements(path: Path, rows):
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fieldnames=["frame", "inference_ms", "fps", "person_count", "max_confidence"])
        writer.writeheader()
        writer.writerows(rows)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--image", type=Path, help="Photograph to detect")
    source.add_argument("--camera", type=int, metavar="INDEX", help="Webcam index, usually 0")
    parser.add_argument("--threshold", type=float, default=0.50, help="Person confidence threshold (default: 0.50)")
    parser.add_argument("--output", type=Path, help="Save annotated image (image mode)")
    parser.add_argument("--csv", type=Path, default=Path("person_detection_measurements.csv"), help="Measured frame CSV")
    parser.add_argument("--max-frames", type=int, default=0, help="Stop camera after N frames; 0 means until q")
    args = parser.parse_args()
    if not 0.0 <= args.threshold <= 1.0:
        parser.error("--threshold must be between 0 and 1")

    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(f"Loading pretrained SSDLite MobileNet V3 detector on {device} (first run may download weights)...")
    model, transforms = load_detector(device)
    rows = []

    if args.image:
        frame = cv2.imread(str(args.image))
        if frame is None:
            parser.error(f"Cannot read image: {args.image}")
        persons, elapsed = detect(model, transforms, frame, device, args.threshold)
        annotated = annotate(frame, persons, elapsed)
        output_path = args.output or args.image.with_name(f"{args.image.stem}_detected{args.image.suffix}")
        if not cv2.imwrite(str(output_path), annotated):
            raise OSError(f"Could not write annotated image: {output_path}")
        rows.append({"frame": 1, "inference_ms": f"{elapsed:.3f}", "fps": f"{1000 / elapsed:.3f}" if elapsed else "0",
                     "person_count": len(persons), "max_confidence": f"{max((s for _, s in persons), default=0):.6f}"})
        print(f"{'Person Detected' if persons else 'No Person Detected'}; {len(persons)} person(s); inference {elapsed:.2f} ms")
        print(f"Annotated photograph: {output_path}")
    else:
        camera = cv2.VideoCapture(args.camera)
        if not camera.isOpened():
            parser.error(f"Could not open camera index {args.camera}")
        count = 0
        try:
            while args.max_frames == 0 or count < args.max_frames:
                ok, frame = camera.read()
                if not ok:
                    print("Camera frame read failed; stopping.")
                    break
                persons, elapsed = detect(model, transforms, frame, device, args.threshold)
                count += 1
                fps = 1000.0 / elapsed if elapsed else 0.0
                rows.append({"frame": count, "inference_ms": f"{elapsed:.3f}", "fps": f"{fps:.3f}",
                             "person_count": len(persons), "max_confidence": f"{max((s for _, s in persons), default=0):.6f}"})
                cv2.imshow("MAC EdgeAI | Person Detection (laptop software)", annotate(frame, persons, elapsed, fps))
                if cv2.waitKey(1) & 0xFF == ord("q"):
                    break
        finally:
            camera.release()
            cv2.destroyAllWindows()
        if rows:
            values = [float(row["inference_ms"]) for row in rows]
            print(f"Frames: {len(rows)}; mean inference: {np.mean(values):.2f} ms; mean per-frame FPS: {np.mean([1000 / x for x in values if x > 0]):.2f}")

    write_measurements(args.csv, rows)
    print(f"Frame measurements: {args.csv}")
    print("MAC precision comparison: unavailable for this detector; it does not use the project's Verilog MAC.")
    print("Power, logic-cell area, and FPGA delay: not measured by this laptop software run.")


if __name__ == "__main__":
    main()
