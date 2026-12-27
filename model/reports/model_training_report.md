# TinyMNIST Training Report

## Model choice

The selected model is a custom one-channel CNN: valid 3x3 convolution with 8 filters, ReLU, 2x2 max pooling, flatten, and a 10-class fully connected layer. It has 13,610 trainable parameters and 62,192 multiply-accumulate operations per 28x28 image. The serialized weights are INT8; biases are INT32.

This model is a better match for the existing shared, sequential MAC datapath than a MobileNet-style network. A binary or low-bit network remains a research option, but would need different training and arithmetic verification. The small CNN retains the normal signed INT8 dot-product path and keeps the reference implementation straightforward.

## Candidate comparison

The candidates below use 28x28 MNIST input. Counts for untrained candidates are architecture calculations, not measured results.

| Candidate | Parameters | MACs/image | INT8 / memory note | Accuracy evidence | Hardware assessment |
|---|---:|---:|---|---|---|
| Tiny custom CNN, 8 filters (selected and trained) | 13,610 | 62,192 | 13,592 INT8 weight bytes plus INT32 biases/scales | Measured: 94.520% float test, 94.460% INT8 test | Matches the shared serial MAC; complete HX8K build exceeds logic capacity |
| Tiny custom CNN, 4 filters (reduced-width candidate) | 6,810 | 31,096 | 6,796 INT8 weight bytes plus smaller feature memory | Not trained in this phase | About half the weights/MACs; requires new checkpoint and RTL width configuration |
| MobileNet-style depthwise + pointwise block, 8 channels, then same FC | 13,682 | 105,456 | INT8-compatible; adds per-channel layer scales | Not trained in this phase | Adds a depthwise and pointwise layer schedule absent from the current RTL and more MACs than the selected model |
| Binary/1-bit version of the 8-filter CNN | Topology-dependent | Topology-dependent | Could reduce weight storage, but changes the multiply operation | Not trained in this phase | Requires binary training and a dedicated binary datapath |

The measured custom CNN is the only candidate here with an accuracy result and a direct fit to the existing datapath. The completed synthesis shows that its full design still exceeds HX8K logic capacity; the four-filter model is a concrete follow-up candidate, but its accuracy and fit have not been claimed.

## Dataset and split

- Dataset: MNIST handwritten digits, 10 classes (digits 0 through 9).
- Source: [MNIST database](https://yann.lecun.com/exdb/mnist/), loaded with `torchvision.datasets.MNIST`.
- License: [Creative Commons Attribution-ShareAlike 3.0](https://creativecommons.org/licenses/by-sa/3.0/).
- Original data: 60,000 training images and 10,000 held-out test images, each 28x28 grayscale.
- Split: a seeded random split of the 60,000 training images into 50,000 training and 10,000 validation samples; the official 10,000-image test set remains separate.
- Preprocessing: `ToTensor`, giving float32 pixel values in [0, 1]. Quantization calibration uses only the training split.

The fixed seed is `20261208`. Validation and test samples are excluded from gradient updates; the test set is also excluded from quantization calibration.

## Training configuration

- PyTorch model: `TinyMNIST`.
- Epochs: 2.
- Optimizer: Adam, learning rate 0.001.
- Batch size: 64.
- Loss: cross entropy.
- Training checkpoint: `model/checkpoints/tiny_mnist_float.pt`.
- Training and quantized model script: `model/training/train_quantize_mnist.py`.
- Full measured split metrics and confusion matrices: `model/reports/mnist_model_metrics.json`.

## Measured accuracy

| Model | Train | Validation | Test |
|---|---:|---:|---:|
| Float32 | 94.524% | 94.090% | 94.520% |
| Static INT8 | Not separately measured on train | 93.940% | 94.460% |

On the 10,000-sample test set, float32 macro precision/recall/F1 are 94.556% / 94.454% / 94.465%. Static INT8 macro precision/recall/F1 are 94.516% / 94.392% / 94.404%. Per-class metrics and both confusion matrices are in the JSON report.

These values were measured by `model/training/evaluate_mnist.py` against the saved checkpoints. They are not extrapolated from the hardware test vector.
