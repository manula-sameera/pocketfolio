"""Convert the trained reader to ONNX, the form that the app would load."""
import argparse
from pathlib import Path

import numpy as np
import onnx
import onnxruntime
import torch
from onnxconverter_common import float16

from model import HEIGHT, LineReader


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", type=Path, default=Path("work/reader.pt"))
    parser.add_argument("--out", type=Path, default=Path("work/reader.onnx"))
    args = parser.parse_args()

    saved = torch.load(args.model)
    model = LineReader(len(saved["characters"]) + 1).eval()
    model.load_state_dict(saved["weights"])
    torch.onnx.export(model, (torch.rand(1, 1, HEIGHT, 800),), args.out, dynamo=False,
                      input_names=["line"], output_names=["scores"],
                      dynamic_axes={"line": {3: "width"}, "scores": {2: "columns"}})
    small = args.out.with_stem(args.out.stem + "-fp16")
    onnx.save(float16.convert_float_to_float16(onnx.load(args.out), keep_io_types=True), small)

    line = torch.rand(1, 1, HEIGHT, 1200)  # another width than the export used
    with torch.inference_mode():
        expected = model(line).numpy()
    for path in (args.out, small):
        session = onnxruntime.InferenceSession(path)
        result = session.run(None, {"line": line.numpy()})[0]
        print(f"{path}: {path.stat().st_size / 1e6:.1f} MB, "
              f"largest difference {np.abs(result - expected).max():.1e}")


if __name__ == "__main__":
    main()
