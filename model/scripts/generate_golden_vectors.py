import json
from pathlib import Path

import torch
from torchvision import datasets, transforms


ROOT = Path(__file__).resolve().parents[2]
MODEL_DIR = ROOT / "model"
quantized = torch.jit.load(str(MODEL_DIR / "quantized" / "tiny_mnist_int8.pt"))
test_set = datasets.MNIST(
    root=str(MODEL_DIR / "data"),
    train=False,
    download=True,
    transform=transforms.ToTensor(),
)

vectors = []
for index in (0, 1, 2, 3, 7, 11, 42, 99):
    image, label = test_set[index]
    with torch.no_grad():
        logits = quantized(image.unsqueeze(0))
        input_q = quantized.quant(image.unsqueeze(0)).int_repr().flatten()
        prediction = logits.argmax(1).item()
        logits_list = logits.flatten().tolist()
    vectors.append({
        "index": index,
        "label": int(label),
        "prediction": int(prediction),
        "input_uint8": [int(v) for v in input_q.tolist()],
        "quantized_logits": logits_list,
    })

(MODEL_DIR / "quantized").mkdir(parents=True, exist_ok=True)
with open(MODEL_DIR / "quantized" / "golden_vectors.json", "w") as handle:
    json.dump(vectors, handle, indent=2)

with open(MODEL_DIR / "quantized" / "golden0.mem", "w") as handle:
    handle.write("\n".join(f"{int(v) & 0xff:02x}" for v in vectors[0]["input_uint8"]) + "\n")

print(json.dumps({"vectors": len(vectors), "predictions": [v["prediction"] for v in vectors]}, indent=2))
