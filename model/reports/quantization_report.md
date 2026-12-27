# TinyMNIST INT8 Quantization Report

## Method

The model uses post-training static quantization with the PyTorch FBGEMM backend. Calibration consumes 1,024 examples from the training split only. Weights are signed INT8 and symmetric per output channel. Activations are UINT8 and asymmetric per tensor. Biases are represented as signed INT32 using the input scale multiplied by the corresponding weight scale.

The RTL uses a Q31 integer multiplier for requantization:

```text
q = clamp_uint8(((accumulator * multiplier + 2^30) arithmetic_shift_right 31) + output_zero_point)
```

The INT32 accumulator and signed Q31 multiplier produce a signed 64-bit product. Rounding ties move toward positive infinity. Convolution applies the quantized ReLU threshold after requantization. The FC output is compared in the common quantized output domain, so per-class FC scales are applied before argmax.

## Activation quantization

| Tensor | Scale | Zero point | Stored values |
|---|---:|---:|---|
| Input | 0.007870171219110489 | 0 | UINT8 |
| Conv/ReLU output | 0.015133637934923172 | 0 | UINT8 |
| FC output | 0.30937811732292175 | 94 | UINT8 |

## Per-channel convolution parameters

| Channel | Weight scale | Bias scale | Q31 requant multiplier |
|---:|---:|---:|---:|
| 0 | 0.0030585863 | 0.0000240716 | 3,415,792 |
| 1 | 0.0040381346 | 0.0000317808 | 4,509,740 |
| 2 | 0.0019794034 | 0.0000155782 | 2,210,574 |
| 3 | 0.0079420852 | 0.0000625056 | 8,869,625 |
| 4 | 0.0038197145 | 0.0000300618 | 4,265,811 |
| 5 | 0.0035689201 | 0.0000280880 | 3,985,727 |
| 6 | 0.0037659062 | 0.0000296383 | 4,205,719 |
| 7 | 0.0033424683 | 0.0000263058 | 3,732,828 |

FC per-class weight scales, bias scales, and Q31 multipliers are recorded in `model/weights/model_parameters.json`. Separate per-class multipliers are required because the quantized FC weights use per-channel scales.

## Accuracy comparison

Float32 test accuracy is 94.520%; static INT8 test accuracy is 94.460%, a measured decrease of 0.060 percentage points. Validation accuracy is 94.090% float32 and 93.940% INT8.

The conversion script exports all weights, biases, scales, zero points, and multipliers from the saved quantized PyTorch model. It does not generate or hand-edit trained parameter values.

## Generated hardware files

- `model/weights/conv_weights.mem`
- `model/weights/conv_bias.mem`
- `model/weights/conv_requant.mem`
- `model/weights/fc_weights.mem`
- `model/weights/fc_bias.mem`
- `model/weights/fc_requant.mem`
- `model/weights/model_config.vh`
- `model/weights/model_parameters.json`

Regenerate with `python model/scripts/export_hardware.py` after the quantized checkpoint is available.
