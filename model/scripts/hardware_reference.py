"""Integer golden reference for the exact Q31 arithmetic used by the RTL."""

import json
from pathlib import Path

import torch
import torch.nn as nn
from torchvision import datasets, transforms


ROOT = Path(__file__).resolve().parents[2]
MODEL_DIR = ROOT / "model"
WEIGHTS = MODEL_DIR / "weights"
QUANTIZED = torch.jit.load(str(MODEL_DIR / "quantized" / "tiny_mnist_int8.pt"), map_location="cpu").eval()
FLOAT_CHECKPOINT = torch.load(
    MODEL_DIR / "checkpoints" / "tiny_mnist_float.pt",
    map_location="cpu",
    weights_only=False,
)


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


def read_mem(name, width, signed=False):
    mask = (1 << width) - 1
    values = [int(line, 16) & mask for line in (WEIGHTS / f"{name}.mem").read_text().splitlines() if line.strip()]
    if signed:
        sign = 1 << (width - 1)
        values = [v - (1 << width) if v & sign else v for v in values]
    return values


def write_mem(path, values, width=2):
    mask = (1 << (width * 4)) - 1
    path.write_text("\n".join(f"{int(v) & mask:0{width}x}" for v in values) + "\n")


def requantize(accum, multiplier, zero_point):
    value = ((accum * multiplier + (1 << 30)) >> 31) + zero_point
    return min(255, max(0, value))


def mismatch_stats(expected, actual):
    diffs = [abs(int(a) - int(b)) for a, b in zip(expected, actual)]
    return {
        "elements": len(diffs),
        "mismatches": sum(diff != 0 for diff in diffs),
        "max_absolute_difference": max(diffs, default=0),
    }


def float_error_stats(reference, quantized_values, scale, zero_point):
    reconstructed = [(int(value) - zero_point) * scale for value in quantized_values]
    diffs = [abs(float(expected) - actual) for expected, actual in zip(reference, reconstructed)]
    return {
        "elements": len(diffs),
        "mean_absolute_error": sum(diffs) / len(diffs) if diffs else 0.0,
        "max_absolute_error": max(diffs, default=0.0),
    }


conv_w = read_mem("conv_weights", 8, signed=True)
conv_b = read_mem("conv_bias", 32, signed=True)
conv_m = read_mem("conv_requant", 32)
fc_w = read_mem("fc_weights", 8, signed=True)
fc_b = read_mem("fc_bias", 32, signed=True)
fc_m = read_mem("fc_requant", 32)
params = json.loads((WEIGHTS / "model_parameters.json").read_text())
qparams = params["quantization"]
input_zp = qparams["input_zero_point"]
conv_zp = qparams["conv_zero_point"]
fc_zp = qparams["fc_zero_point"]

test_set = datasets.MNIST(
    root=str(MODEL_DIR / "data"), train=False, download=False,
    transform=transforms.ToTensor(),
)
float_model = TinyMNIST().eval()
float_model.load_state_dict(FLOAT_CHECKPOINT["state_dict"])

vectors = []
comparison_rows = []
for sample_index in (0, 1, 2, 3, 7, 11, 42, 99):
    image, label = test_set[sample_index]
    qinput = QUANTIZED.quant(image.unsqueeze(0)).int_repr().flatten().tolist()
    input_values = [int(v) for v in qinput]

    conv_map = [[[0 for _ in range(26)] for _ in range(26)] for _ in range(8)]
    for channel in range(8):
        for y in range(26):
            for x in range(26):
                acc = conv_b[channel]
                weight_base = channel * 9
                for ky in range(3):
                    for kx in range(3):
                        pixel = input_values[(y + ky) * 28 + x + kx] - input_zp
                        acc += pixel * conv_w[weight_base + ky * 3 + kx]
                value = requantize(acc, conv_m[channel], conv_zp)
                conv_map[channel][y][x] = max(conv_zp, value)

    pooled = []
    for channel in range(8):
        for y in range(13):
            for x in range(13):
                pooled.append(max(
                    conv_map[channel][2 * y][2 * x],
                    conv_map[channel][2 * y][2 * x + 1],
                    conv_map[channel][2 * y + 1][2 * x],
                    conv_map[channel][2 * y + 1][2 * x + 1],
                ))

    fc_outputs = []
    for klass in range(10):
        acc = fc_b[klass]
        offset = klass * 1352
        for feature_index, feature in enumerate(pooled):
            acc += (feature - conv_zp) * fc_w[offset + feature_index]
        fc_outputs.append(requantize(acc, fc_m[klass], fc_zp))

    with torch.no_grad():
        float_logits = float_model(image.unsqueeze(0)).flatten()
        float_conv = float_model.relu(float_model.conv(image.unsqueeze(0)))
        float_pool = float_model.pool(float_conv)
        float_fc = float_model.fc(torch.flatten(float_pool, 1)).flatten()
        quant_input = QUANTIZED.quant(image.unsqueeze(0))
        quant_conv = QUANTIZED.conv(quant_input)
        quant_pool = QUANTIZED.pool(QUANTIZED.relu(quant_conv))
        quant_fc = QUANTIZED.fc(torch.flatten(quant_pool, 1))
        quant_logits = QUANTIZED(image.unsqueeze(0)).flatten()
        torch_conv = quant_conv.int_repr().flatten().tolist()
        torch_pool = quant_pool.int_repr().flatten().tolist()
        torch_fc = quant_fc.int_repr().flatten().tolist()

    hardware_conv = [v for channel in conv_map for row in channel for v in row]
    conv_stats = mismatch_stats(torch_conv, hardware_conv)
    pool_stats = mismatch_stats(torch_pool, pooled)
    fc_stats = mismatch_stats(torch_fc, fc_outputs)
    float_conv_stats = float_error_stats(
        float_conv.flatten().tolist(), hardware_conv,
        qparams["conv_scale"], qparams["conv_zero_point"],
    )
    float_pool_stats = float_error_stats(
        float_pool.flatten().tolist(), pooled,
        qparams["conv_scale"], qparams["conv_zero_point"],
    )
    float_fc_stats = float_error_stats(
        float_fc.tolist(), fc_outputs,
        qparams["fc_scale"], qparams["fc_zero_point"],
    )
    hardware_prediction = max(range(10), key=lambda k: fc_outputs[k])
    quant_prediction = int(quant_logits.argmax().item())
    float_prediction = int(float_logits.argmax().item())

    vectors.append({
        "index": sample_index,
        "label": int(label),
        "float_prediction": float_prediction,
        "quantized_prediction": quant_prediction,
        "hardware_reference_prediction": hardware_prediction,
        "input_uint8": input_values,
        "hardware_fc_outputs_uint8": fc_outputs,
        "quantized_fc_outputs_uint8": [int(v) for v in torch_fc],
        "float_logits": [float(v) for v in float_logits.tolist()],
        "quantized_logits": [float(v) for v in quant_logits.tolist()],
        "intermediate_comparison": {
            "conv": conv_stats,
            "pool": pool_stats,
            "fully_connected": fc_stats,
        },
        "float_to_hardware_dequantized_error": {
            "conv": float_conv_stats,
            "pool": float_pool_stats,
            "fully_connected": float_fc_stats,
        },
    })
    comparison_rows.append({
        "index": sample_index,
        "label": int(label),
        "float_prediction": float_prediction,
        "quantized_prediction": quant_prediction,
        "hardware_reference_prediction": hardware_prediction,
        "conv_mismatches": conv_stats["mismatches"],
        "pool_mismatches": pool_stats["mismatches"],
        "fc_mismatches": fc_stats["mismatches"],
        "max_conv_abs_difference": conv_stats["max_absolute_difference"],
        "max_pool_abs_difference": pool_stats["max_absolute_difference"],
        "max_fc_abs_difference": fc_stats["max_absolute_difference"],
        "float_conv_mean_abs_error": float_conv_stats["mean_absolute_error"],
        "float_pool_mean_abs_error": float_pool_stats["mean_absolute_error"],
        "float_fc_mean_abs_error": float_fc_stats["mean_absolute_error"],
    })

    if sample_index == 0:
        (MODEL_DIR / "quantized").mkdir(parents=True, exist_ok=True)
        write_mem(MODEL_DIR / "quantized" / "golden0.mem", input_values)
        write_mem(MODEL_DIR / "quantized" / "golden0_pooled.mem", pooled)
        write_mem(MODEL_DIR / "quantized" / "golden0_fc.mem", fc_outputs)
        first_window = [input_values[(y * 28) + x] for y in range(3) for x in range(3)]
        first_conv = [conv_map[channel][0][0] for channel in range(8)]
        write_mem(MODEL_DIR / "quantized" / "golden0_window.mem", first_window)
        write_mem(MODEL_DIR / "quantized" / "golden0_conv.mem", first_conv)

with open(MODEL_DIR / "quantized" / "golden_vectors.json", "w") as handle:
    json.dump(vectors, handle, indent=2)
with open(MODEL_DIR / "reports" / "hardware_reference_comparison.json", "w") as handle:
    json.dump({"samples": comparison_rows}, handle, indent=2)
print(json.dumps(comparison_rows, indent=2))
