"""Evaluate saved float and INT8 models on disjoint MNIST splits."""

import csv
import json
from pathlib import Path

import torch
import torch.nn as nn
from torch.utils.data import DataLoader, random_split
from torchvision import datasets, transforms


ROOT = Path(__file__).resolve().parents[2]
MODEL_DIR = ROOT / "model"
REPORT_DIR = MODEL_DIR / "reports"
REPORT_DIR.mkdir(parents=True, exist_ok=True)
SEED = 20261208


class TinyMNIST(nn.Module):
    def __init__(self):
        super().__init__()
        self.conv = nn.Conv2d(1, 8, 3)
        self.relu = nn.ReLU()
        self.pool = nn.MaxPool2d(2, 2)
        self.fc = nn.Linear(8 * 13 * 13, 10)

    def forward(self, x):
        x = self.pool(self.relu(self.conv(x)))
        return self.fc(torch.flatten(x, 1))


def collect(model, loader, confusion=False):
    matrix = [[0 for _ in range(10)] for _ in range(10)]
    correct = 0
    total = 0
    model.eval()
    with torch.inference_mode():
        for images, labels in loader:
            predictions = model(images).argmax(1)
            correct += (predictions == labels).sum().item()
            total += labels.numel()
            if confusion:
                for expected, predicted in zip(labels.tolist(), predictions.tolist()):
                    matrix[expected][predicted] += 1
    result = {"accuracy": correct / total, "samples": total}
    if confusion:
        precision = []
        recall = []
        f1 = []
        for class_index in range(10):
            tp = matrix[class_index][class_index]
            fp = sum(matrix[row][class_index] for row in range(10) if row != class_index)
            fn = sum(matrix[class_index][col] for col in range(10) if col != class_index)
            p = tp / (tp + fp) if tp + fp else 0.0
            r = tp / (tp + fn) if tp + fn else 0.0
            f = 2 * p * r / (p + r) if p + r else 0.0
            precision.append(p)
            recall.append(r)
            f1.append(f)
        result.update({
            "confusion_matrix": matrix,
            "precision_per_class": precision,
            "recall_per_class": recall,
            "f1_per_class": f1,
            "macro_precision": sum(precision) / 10,
            "macro_recall": sum(recall) / 10,
            "macro_f1": sum(f1) / 10,
        })
    return result


transform = transforms.ToTensor()
full_train = datasets.MNIST(
    root=str(MODEL_DIR / "data"), train=True, download=False, transform=transform
)
test_set = datasets.MNIST(
    root=str(MODEL_DIR / "data"), train=False, download=False, transform=transform
)
train_set, val_set = random_split(
    full_train, [50000, 10000], generator=torch.Generator().manual_seed(SEED)
)
train_loader = DataLoader(train_set, batch_size=512, shuffle=False, num_workers=0)
val_loader = DataLoader(val_set, batch_size=512, shuffle=False, num_workers=0)
test_loader = DataLoader(test_set, batch_size=512, shuffle=False, num_workers=0)

checkpoint = torch.load(
    MODEL_DIR / "checkpoints" / "tiny_mnist_float.pt",
    map_location="cpu",
    weights_only=False,
)
float_model = TinyMNIST().eval()
float_model.load_state_dict(checkpoint["state_dict"])
quant_model = torch.jit.load(
    str(MODEL_DIR / "quantized" / "tiny_mnist_int8.pt"), map_location="cpu"
).eval()

float_metrics = {
    "train": collect(float_model, train_loader),
    "validation": collect(float_model, val_loader),
    "test": collect(float_model, test_loader, confusion=True),
}
quant_metrics = {
    "validation": collect(quant_model, val_loader),
    "test": collect(quant_model, test_loader, confusion=True),
}

report = {
    "dataset": "MNIST",
    "seed": SEED,
    "split": {"train": 50000, "validation": 10000, "test": 10000},
    "float": float_metrics,
    "quantized_int8": quant_metrics,
}
(REPORT_DIR / "mnist_model_metrics.json").write_text(json.dumps(report, indent=2) + "\n")
(REPORT_DIR / "mnist_quantized_metrics.json").write_text(
    json.dumps(quant_metrics["test"], indent=2) + "\n"
)
(REPORT_DIR / "mnist_float_metrics.json").write_text(
    json.dumps(float_metrics["test"], indent=2) + "\n"
)

csv_path = ROOT / "reports" / "phase9_accuracy_comparison.csv"
with csv_path.open("w", newline="") as handle:
    writer = csv.DictWriter(handle, fieldnames=[
        "model", "train_accuracy", "validation_accuracy", "test_accuracy",
        "macro_precision", "macro_recall", "macro_f1",
    ])
    writer.writeheader()
    writer.writerow({
        "model": "TinyMNIST float32",
        "train_accuracy": float_metrics["train"]["accuracy"],
        "validation_accuracy": float_metrics["validation"]["accuracy"],
        "test_accuracy": float_metrics["test"]["accuracy"],
        "macro_precision": float_metrics["test"]["macro_precision"],
        "macro_recall": float_metrics["test"]["macro_recall"],
        "macro_f1": float_metrics["test"]["macro_f1"],
    })
    writer.writerow({
        "model": "TinyMNIST static INT8",
        "train_accuracy": "",
        "validation_accuracy": quant_metrics["validation"]["accuracy"],
        "test_accuracy": quant_metrics["test"]["accuracy"],
        "macro_precision": quant_metrics["test"]["macro_precision"],
        "macro_recall": quant_metrics["test"]["macro_recall"],
        "macro_f1": quant_metrics["test"]["macro_f1"],
    })

print(json.dumps({
    "float": {key: value["accuracy"] for key, value in float_metrics.items()},
    "quantized_int8": {key: value["accuracy"] for key, value in quant_metrics.items()},
    "test_metrics": {
        "float_macro_f1": float_metrics["test"]["macro_f1"],
        "quantized_macro_f1": quant_metrics["test"]["macro_f1"],
    },
}, indent=2))
