import copy
import json
import random
import subprocess
import sys
from pathlib import Path

import torch
import torch.nn as nn
import torch.nn.functional as F
from torch.utils.data import random_split
from torchvision import datasets, transforms


ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "model"
CHECKPOINT = OUT / "checkpoints"
QUANTIZED = OUT / "quantized"
WEIGHTS = OUT / "weights"
REPORTS = OUT / "reports"

for directory in (CHECKPOINT, QUANTIZED, WEIGHTS, REPORTS):
    directory.mkdir(parents=True, exist_ok=True)

SEED = 20261208
random.seed(SEED)
torch.manual_seed(SEED)


class TinyMNIST(nn.Module):
    def __init__(self):
        super().__init__()
        self.conv = nn.Conv2d(1, 8, kernel_size=3, stride=1, bias=True)
        self.relu = nn.ReLU()
        self.pool = nn.MaxPool2d(kernel_size=2, stride=2)
        self.fc = nn.Linear(8 * 13 * 13, 10)

    def forward(self, x):
        x = self.relu(self.conv(x))
        x = self.pool(x)
        x = torch.flatten(x, 1)
        return self.fc(x)


class QuantizedTinyMNIST(nn.Module):
    def __init__(self):
        super().__init__()
        self.quant = torch.ao.quantization.QuantStub()
        self.conv = nn.Conv2d(1, 8, kernel_size=3, stride=1, bias=True)
        self.relu = nn.ReLU()
        self.pool = nn.MaxPool2d(kernel_size=2, stride=2)
        self.fc = nn.Linear(8 * 13 * 13, 10)
        self.dequant = torch.ao.quantization.DeQuantStub()

    def forward(self, x):
        x = self.quant(x)
        x = self.relu(self.conv(x))
        x = self.pool(x)
        x = torch.flatten(x, 1)
        x = self.fc(x)
        return self.dequant(x)


transform = transforms.Compose([
    transforms.ToTensor(),
])

full_train = datasets.MNIST(
    root=str(OUT / "data"),
    train=True,
    download=True,
    transform=transform,
)
test_set = datasets.MNIST(
    root=str(OUT / "data"),
    train=False,
    download=True,
    transform=transform,
)

train_set, val_set = random_split(
    full_train,
    [50000, 10000],
    generator=torch.Generator().manual_seed(SEED),
)

train_loader = torch.utils.data.DataLoader(
    train_set, batch_size=64, shuffle=True, num_workers=0
)
val_loader = torch.utils.data.DataLoader(
    val_set, batch_size=256, shuffle=False, num_workers=0
)
test_loader = torch.utils.data.DataLoader(
    test_set, batch_size=256, shuffle=False, num_workers=0
)

device = torch.device("cpu")
model = TinyMNIST().to(device)
optimizer = torch.optim.Adam(model.parameters(), lr=1e-3)
criterion = nn.CrossEntropyLoss()


def accuracy(loader):
    model.eval()
    correct = 0
    total = 0
    with torch.no_grad():
        for images, labels in loader:
            images, labels = images.to(device), labels.to(device)
            logits = model(images)
            correct += (logits.argmax(1) == labels).sum().item()
            total += labels.numel()
    return correct / total


epochs = 2
history = []
for epoch in range(epochs):
    model.train()
    running_loss = 0.0
    seen = 0
    for images, labels in train_loader:
        images, labels = images.to(device), labels.to(device)
        optimizer.zero_grad(set_to_none=True)
        logits = model(images)
        loss = criterion(logits, labels)
        loss.backward()
        optimizer.step()
        running_loss += loss.item() * labels.numel()
        seen += labels.numel()
    train_acc = accuracy(train_loader)
    val_acc = accuracy(val_loader)
    history.append({
        "epoch": epoch + 1,
        "loss": running_loss / seen,
        "train_accuracy": train_acc,
        "validation_accuracy": val_acc,
    })
    print(json.dumps(history[-1]))

test_acc = accuracy(test_loader)

torch.save({
    "state_dict": model.state_dict(),
    "config": {
        "model": "TinyMNIST",
        "input": [1, 28, 28],
        "conv_filters": 8,
        "kernel": 3,
        "pool": [2, 2],
        "classes": 10,
        "seed": SEED,
        "epochs": epochs,
        "batch_size": 64,
        "optimizer": "Adam",
        "learning_rate": 0.001,
        "loss": "CrossEntropyLoss",
        "train_samples": 50000,
        "validation_samples": 10000,
        "test_samples": 10000,
        "floating_test_accuracy": test_acc,
    },
    "history": history,
}, CHECKPOINT / "tiny_mnist_float.pt")

# Static post-training quantization.
quant_model = QuantizedTinyMNIST().eval()
quant_model.conv.weight.data.copy_(model.conv.weight.data)
quant_model.conv.bias.data.copy_(model.conv.bias.data)
quant_model.fc.weight.data.copy_(model.fc.weight.data)
quant_model.fc.bias.data.copy_(model.fc.bias.data)
quant_model.qconfig = torch.ao.quantization.get_default_qconfig("fbgemm")
torch.ao.quantization.fuse_modules(
    quant_model, [["conv", "relu"]], inplace=True
)
torch.ao.quantization.prepare(quant_model, inplace=True)

with torch.no_grad():
    calibration_count = 0
    for images, _ in train_loader:
        quant_model(images)
        calibration_count += images.shape[0]
        if calibration_count >= 1000:
            break

torch.ao.quantization.convert(quant_model, inplace=True)

def quant_accuracy(loader):
    correct = 0
    total = 0
    with torch.no_grad():
        for images, labels in loader:
            logits = quant_model(images)
            correct += (logits.argmax(1) == labels).sum().item()
            total += labels.numel()
    return correct / total

quant_test_acc = quant_accuracy(test_loader)
quant_val_acc = quant_accuracy(val_loader)

with open(REPORTS / "training_run.json", "w") as handle:
    json.dump({
        "seed": SEED,
        "epochs": epochs,
        "batch_size": 64,
        "optimizer": "Adam",
        "learning_rate": 1e-3,
        "loss": "CrossEntropyLoss",
        "split": {"train": 50000, "validation": 10000, "test": 10000},
        "history": history,
        "accuracy": {
            "float_train": history[-1]["train_accuracy"],
            "float_validation": history[-1]["validation_accuracy"],
            "float_test": test_acc,
            "quantized_validation": quant_val_acc,
            "quantized_test": quant_test_acc,
        },
    }, handle, indent=2)

torch.jit.save(
    torch.jit.script(quant_model),
    str(QUANTIZED / "tiny_mnist_int8.pt"),
)

qconv = quant_model.conv
qfc = quant_model.fc
subprocess.run(
    [sys.executable, str(OUT / "scripts" / "export_hardware.py")],
    check=True,
)
subprocess.run(
    [sys.executable, str(OUT / "scripts" / "hardware_reference.py")],
    check=True,
)

print(json.dumps({
    "floating_test_accuracy": test_acc,
    "quantized_validation_accuracy": quant_val_acc,
    "quantized_test_accuracy": quant_test_acc,
    "history": history,
}, indent=2))
