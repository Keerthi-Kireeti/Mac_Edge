"""Export the trained TorchScript INT8 MNIST model to Verilog memories."""

import json
from pathlib import Path

import torch


ROOT = Path(__file__).resolve().parents[2]
MODEL = ROOT / "model"
QUANTIZED = MODEL / "quantized" / "tiny_mnist_int8.pt"
WEIGHTS = MODEL / "weights"
WEIGHTS.mkdir(parents=True, exist_ok=True)


def write_mem(name, values, width):
    mask = (1 << (width * 4)) - 1
    path = WEIGHTS / f"{name}.mem"
    path.write_text("\n".join(f"{int(v) & mask:0{width}x}" for v in values) + "\n")


def module_method(module, name):
    return module._c._get_method(name)()


model = torch.jit.load(str(QUANTIZED), map_location="cpu").eval()
training_run_path = MODEL / "reports" / "training_run.json"
training_run = json.loads(training_run_path.read_text()) if training_run_path.exists() else {}
conv_state = module_method(model.conv, "__getstate__")
conv_weight_q = conv_state[10]
conv_bias_float = conv_state[11].detach().to(torch.float64)
fc_weight_q, fc_bias_float = module_method(model.fc._packed_params, "_weight_bias")
fc_bias_float = fc_bias_float.detach().to(torch.float64)

conv_weights = conv_weight_q.int_repr().to(torch.int8).flatten().tolist()
fc_weights = fc_weight_q.int_repr().to(torch.int8).flatten().tolist()
conv_weight_scales = conv_weight_q.q_per_channel_scales().to(torch.float64)
fc_weight_scales = fc_weight_q.q_per_channel_scales().to(torch.float64)

input_scale = float(model.quant.scale.item())
input_zero_point = int(model.quant.zero_point.item())
conv_scale = float(model.conv.scale)
conv_zero_point = int(model.conv.zero_point)
fc_scale = float(model.fc.scale)
fc_zero_point = int(model.fc.zero_point)

conv_bias_scales = input_scale * conv_weight_scales
fc_bias_scales = conv_scale * fc_weight_scales
conv_bias = torch.round(conv_bias_float / conv_bias_scales).to(torch.int32)
fc_bias = torch.round(fc_bias_float / fc_bias_scales).to(torch.int32)
conv_multipliers = torch.round(
    (conv_bias_scales / conv_scale) * (1 << 31)
).to(torch.int32)
fc_multipliers = torch.round(
    (fc_bias_scales / fc_scale) * (1 << 31)
).to(torch.int32)

write_mem("conv_weights", conv_weights, 2)
write_mem("conv_bias", conv_bias.tolist(), 8)
write_mem("conv_requant", conv_multipliers.tolist(), 8)
write_mem("fc_weights", fc_weights, 2)
write_mem("fc_bias", fc_bias.tolist(), 8)
write_mem("fc_requant", fc_multipliers.tolist(), 8)

parameters = {
    "dataset": "MNIST",
    "dataset_license": "CC BY-SA 3.0",
    "dataset_source": "https://yann.lecun.com/exdb/mnist/",
    "preprocessing": "ToTensor, quantized to uint8 with input scale and zero point below",
    "split": {"train": 50000, "validation": 10000, "test": 10000},
    "training": {
        key: training_run[key]
        for key in ("seed", "epochs", "batch_size", "optimizer", "learning_rate", "loss")
        if key in training_run
    },
    "accuracy": training_run.get("accuracy", {}),
    "model": {
        "name": "TinyMNIST",
        "input_shape": [1, 28, 28],
        "conv": {"in_channels": 1, "out_channels": 8, "kernel": 3, "bias": True},
        "relu": True,
        "pool": {"kernel": 2, "stride": 2, "type": "max"},
        "flatten": [8, 13, 13],
        "fc": {"in_features": 1352, "out_features": 10, "bias": True},
        "parameters": 13610,
        "macs_per_image": 62192,
    },
    "quantization": {
        "method": "post-training static quantization (FBGEMM), integer Q31 hardware requantization",
        "weight_dtype": "signed int8, per-output-channel symmetric",
        "activation_dtype": "uint8, asymmetric per tensor",
        "accumulator_dtype": "signed int32 (RTL holds an extended signed accumulator)",
        "requantization": "round((accumulator * multiplier + 1073741824) / 2147483648), then add output zero point and saturate",
        "rounding_ties": "toward positive infinity",
        "input_scale": input_scale,
        "input_zero_point": input_zero_point,
        "conv_scale": conv_scale,
        "conv_zero_point": conv_zero_point,
        "conv_weight_scales": conv_weight_scales.tolist(),
        "conv_bias_scales": conv_bias_scales.tolist(),
        "conv_requant_multiplier_q31": conv_multipliers.tolist(),
        "conv_zero_point_applied_before_relu": conv_zero_point,
        "fc_scale": fc_scale,
        "fc_zero_point": fc_zero_point,
        "fc_weight_scales": fc_weight_scales.tolist(),
        "fc_bias_scales": fc_bias_scales.tolist(),
        "fc_requant_multiplier_q31_per_class": fc_multipliers.tolist(),
        "bias_dtype": "signed int32, quantized with input_scale * per-channel weight_scale",
        "fc_output_saturation": "uint8 [0,255]",
    },
    "memory_files": {
        "conv_weights": "weights [out_channel][kernel_row][kernel_col], signed int8 hex",
        "conv_bias": "per-channel int32 two's-complement hex",
        "conv_requant": "per-channel Q31 multiplier, signed int32 hex",
        "fc_weights": "weights [class][feature], signed int8 hex",
        "fc_bias": "per-class int32 two's-complement hex",
        "fc_requant": "per-class signed int32 Q31 multiplier hex",
    },
}
(WEIGHTS / "model_parameters.json").write_text(json.dumps(parameters, indent=2) + "\n")
(WEIGHTS / "model_config.vh").write_text(
    "`define AI_INPUT_WIDTH 28\n"
    "`define AI_INPUT_HEIGHT 28\n"
    "`define AI_CONV_OUT_CHANNELS 8\n"
    "`define AI_CONV_KERNEL 3\n"
    "`define AI_POOLED_WIDTH 13\n"
    "`define AI_POOLED_HEIGHT 13\n"
    "`define AI_FC_INPUTS 1352\n"
    "`define AI_NUM_CLASSES 10\n"
    f"`define AI_INPUT_ZERO_POINT 8'd{input_zero_point}\n"
    f"`define AI_CONV_ZERO_POINT 8'd{conv_zero_point}\n"
    f"`define AI_FC_ZERO_POINT 32'd{fc_zero_point}\n"
)
print(json.dumps({
    "conv_q31": conv_multipliers.tolist(),
    "fc_q31": fc_multipliers.tolist(),
    "input_zero_point": input_zero_point,
    "conv_zero_point": conv_zero_point,
    "fc_zero_point": fc_zero_point,
}, indent=2))
