"""Evaluate the RTL's integer MAC precision modes on the complete MNIST test set."""

import csv
import json
from pathlib import Path

import numpy as np
import torch
from torch.utils.data import DataLoader
from torchvision import datasets, transforms


ROOT = Path(__file__).resolve().parents[2]
MODEL_DIR = ROOT / "model"
WEIGHTS = MODEL_DIR / "weights"
QUANTIZED_PATH = MODEL_DIR / "quantized" / "tiny_mnist_int8.pt"
BATCH_SIZE = 32


def read_mem(name, width, signed=False):
    mask = (1 << width) - 1
    values = [
        int(line, 16) & mask
        for line in (WEIGHTS / f"{name}.mem").read_text().splitlines()
        if line.strip()
    ]
    if signed:
        sign = 1 << (width - 1)
        values = [value - (1 << width) if value & sign else value for value in values]
    return np.asarray(values, dtype=np.int64)


def requantize(accumulators, multipliers, zero_point):
    scaled = (accumulators * multipliers + (1 << 30)) >> 31
    return np.clip(scaled + zero_point, 0, 255).astype(np.uint8)


def masked_products(products, discarded_lsb_count):
    if discarded_lsb_count == 0:
        return products
    return (products >> discarded_lsb_count) << discarded_lsb_count


def mismatch_stats(actual, expected):
    differences = np.abs(actual.astype(np.int16) - expected.astype(np.int16))
    return int(np.count_nonzero(differences)), int(differences.max(initial=0))


def evaluate_batch(input_bytes, mode, weights, zero_points):
    input_zero_point, conv_zero_point, fc_zero_point = zero_points
    conv_weights, conv_bias, conv_multipliers, fc_weights, fc_bias, fc_multipliers = weights

    centered_input = input_bytes.astype(np.int16) - input_zero_point
    windows = np.lib.stride_tricks.sliding_window_view(
        centered_input, (3, 3), axis=(1, 2)
    ).reshape(input_bytes.shape[0], 26 * 26, 9)
    conv_products = windows[:, :, None, :] * conv_weights[None, None, :, :]
    conv_products = masked_products(conv_products, mode)
    conv_accumulators = conv_products.sum(axis=-1, dtype=np.int64)
    conv_accumulators += conv_bias[None, None, :]
    conv_values = requantize(
        conv_accumulators, conv_multipliers[None, None, :], conv_zero_point
    )
    conv_values = np.maximum(conv_values, conv_zero_point).astype(np.uint8)

    conv_maps = conv_values.reshape(input_bytes.shape[0], 26, 26, 8)
    pooled = conv_maps.reshape(input_bytes.shape[0], 13, 2, 13, 2, 8).max(axis=(2, 4))
    features = pooled.transpose(0, 3, 1, 2).reshape(input_bytes.shape[0], 8 * 13 * 13)

    fc_products = (
        (features.astype(np.int16) - conv_zero_point)[:, None, :]
        * fc_weights[None, :, :]
    )
    fc_products = masked_products(fc_products, mode)
    fc_accumulators = fc_products.sum(axis=-1, dtype=np.int64)
    fc_accumulators += fc_bias[None, :]
    fc_values = requantize(fc_accumulators, fc_multipliers[None, :], fc_zero_point)
    return conv_maps, pooled, fc_values


def quantized_intermediates(model, images):
    quantized_input = model.quant(images)
    conv = model.conv(quantized_input)
    pooled = model.pool(model.relu(conv))
    logits = model.fc(torch.flatten(pooled, 1))
    return (
        quantized_input.int_repr().cpu().numpy()[:, 0],
        conv.int_repr().cpu().numpy().transpose(0, 2, 3, 1),
        pooled.int_repr().cpu().numpy().transpose(0, 2, 3, 1),
        logits.int_repr().cpu().numpy(),
    )


def class_metrics(confusion):
    precision = []
    recall = []
    f1 = []
    for class_index in range(10):
        true_positive = int(confusion[class_index, class_index])
        false_positive = int(confusion[:, class_index].sum() - true_positive)
        false_negative = int(confusion[class_index, :].sum() - true_positive)
        p = true_positive / (true_positive + false_positive) if true_positive + false_positive else 0
        r = true_positive / (true_positive + false_negative) if true_positive + false_negative else 0
        precision.append(p)
        recall.append(r)
        f1.append(2 * p * r / (p + r) if p + r else 0)
    return {
        "macro_precision": float(np.mean(precision)),
        "macro_recall": float(np.mean(recall)),
        "macro_f1": float(np.mean(f1)),
    }


def main():
    params = json.loads((WEIGHTS / "model_parameters.json").read_text())
    quantization = params["quantization"]
    weights = (
        read_mem("conv_weights", 8, signed=True).reshape(8, 9),
        read_mem("conv_bias", 32, signed=True),
        read_mem("conv_requant", 32, signed=True),
        read_mem("fc_weights", 8, signed=True).reshape(10, 1352),
        read_mem("fc_bias", 32, signed=True),
        read_mem("fc_requant", 32, signed=True),
    )
    zero_points = (
        int(quantization["input_zero_point"]),
        int(quantization["conv_zero_point"]),
        int(quantization["fc_zero_point"]),
    )
    model = torch.jit.load(str(QUANTIZED_PATH), map_location="cpu").eval()
    test_set = datasets.MNIST(
        root=str(MODEL_DIR / "data"),
        train=False,
        download=False,
        transform=transforms.ToTensor(),
    )
    loader = DataLoader(test_set, batch_size=BATCH_SIZE, shuffle=False, num_workers=0)

    states = {
        mode: {
            "correct": 0,
            "confusion": np.zeros((10, 10), dtype=np.int64),
            "torch_agreement": 0,
            "conv_mismatches": 0,
            "conv_max_abs_difference": 0,
            "pool_mismatches": 0,
            "pool_max_abs_difference": 0,
            "fc_mismatches": 0,
            "fc_max_abs_difference": 0,
        }
        for mode in range(4)
    }
    sample_zero = {"label": int(test_set[0][1]), "modes": []}

    with torch.inference_mode():
        for images, labels in loader:
            input_bytes, torch_conv, torch_pool, torch_fc = quantized_intermediates(model, images)
            labels_np = labels.numpy()
            torch_predictions = torch_fc.argmax(axis=1)
            for mode in range(4):
                conv, pooled, fc = evaluate_batch(
                    input_bytes, mode, weights, zero_points
                )
                predictions = fc.argmax(axis=1)
                state = states[mode]
                state["correct"] += int(np.count_nonzero(predictions == labels_np))
                state["torch_agreement"] += int(np.count_nonzero(predictions == torch_predictions))
                np.add.at(state["confusion"], (labels_np, predictions), 1)

                count, maximum = mismatch_stats(conv, torch_conv)
                state["conv_mismatches"] += count
                state["conv_max_abs_difference"] = max(
                    state["conv_max_abs_difference"], maximum
                )
                count, maximum = mismatch_stats(pooled, torch_pool)
                state["pool_mismatches"] += count
                state["pool_max_abs_difference"] = max(
                    state["pool_max_abs_difference"], maximum
                )
                count, maximum = mismatch_stats(fc, torch_fc)
                state["fc_mismatches"] += count
                state["fc_max_abs_difference"] = max(
                    state["fc_max_abs_difference"], maximum
                )

                if len(sample_zero["modes"]) == mode and int(labels_np[0]) == sample_zero["label"]:
                    first_dataset_batch = len(sample_zero["modes"]) == 0
                    if first_dataset_batch:
                        sample_zero["modes"].append({
                            "mode": mode,
                            "prediction": int(predictions[0]),
                            "fc_outputs": [int(value) for value in fc[0]],
                        })
                    elif sample_zero["modes"][-1]["mode"] == mode - 1:
                        sample_zero["modes"].append({
                            "mode": mode,
                            "prediction": int(predictions[0]),
                            "fc_outputs": [int(value) for value in fc[0]],
                        })

    result_rows = []
    detailed_modes = []
    for mode, state in states.items():
        accuracy = state["correct"] / len(test_set)
        precision_metrics = class_metrics(state["confusion"])
        record = {
            "precision_mode": f"{mode:02b}",
            "discarded_product_lsb_count": mode,
            "samples": len(test_set),
            "correct": state["correct"],
            "accuracy": accuracy,
            "accuracy_percent": 100 * accuracy,
            "agreement_with_pytorch_int8": state["torch_agreement"] / len(test_set),
            "conv_mismatches_vs_pytorch_int8": state["conv_mismatches"],
            "conv_max_abs_difference": state["conv_max_abs_difference"],
            "pool_mismatches_vs_pytorch_int8": state["pool_mismatches"],
            "pool_max_abs_difference": state["pool_max_abs_difference"],
            "fc_mismatches_vs_pytorch_int8": state["fc_mismatches"],
            "fc_max_abs_difference": state["fc_max_abs_difference"],
            **precision_metrics,
            "confusion_matrix": state["confusion"].tolist(),
        }
        detailed_modes.append(record)
        result_rows.append({
            key: value for key, value in record.items()
            if key != "confusion_matrix"
        })

    exact_accuracy = detailed_modes[0]["accuracy"]
    for record, row in zip(detailed_modes, result_rows):
        delta = (record["accuracy"] - exact_accuracy) * 100
        record["accuracy_delta_vs_mode_00_percentage_points"] = delta
        row["accuracy_delta_vs_mode_00_percentage_points"] = delta

    sample_zero["modes"].sort(key=lambda entry: entry["mode"])
    sample_zero_modes_path = MODEL_DIR / "quantized" / "golden0_fc_modes.mem"
    sample_zero_modes_path.write_text(
        "".join(
            f"{value:02x}\n"
            for mode in sample_zero["modes"]
            for value in mode["fc_outputs"]
        )
    )
    output = {
        "dataset": "MNIST official test split",
        "dataset_samples": len(test_set),
        "reference": "Exported RTL weights; signed product masking and Q31 requantization from AI_APPROX_MAC / AI_REQUANTIZATION",
        "comparison_note": "PyTorch backend intermediate mismatches are reported separately; accuracy is measured from the exact integer hardware arithmetic reference.",
        "sample_zero_rtl_test_vectors": sample_zero,
        "modes": detailed_modes,
    }
    report_path = ROOT / "reports" / "phase11_precision_mode_accuracy.json"
    csv_path = ROOT / "reports" / "phase11_precision_mode_accuracy.csv"
    report_path.write_text(json.dumps(output, indent=2) + "\n")
    with csv_path.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=result_rows[0].keys())
        writer.writeheader()
        writer.writerows(result_rows)
    print(json.dumps({
        "samples": len(test_set),
        "modes": [
            {
                "mode": record["precision_mode"],
                "accuracy_percent": record["accuracy_percent"],
                "correct": record["correct"],
                "pytorch_agreement": record["agreement_with_pytorch_int8"],
            }
            for record in detailed_modes
        ],
        "sample_zero_rtl_test_vectors": sample_zero,
        "rtl_test_vector": str(sample_zero_modes_path),
        "reports": [str(csv_path), str(report_path)],
    }, indent=2))


if __name__ == "__main__":
    main()
