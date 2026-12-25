"""Step 1 of reading pages with a LightOnOCR model: turn page images into model input.

For each page this writes <page id>.f32, the input of the text model as 32-bit numbers,
and <page id>.draft, Tesseract's text as token numbers. Step 2 is lightonocr_decode.cpp.
"""
import argparse
import time
from pathlib import Path

import numpy as np
import torch
from PIL import Image
from transformers import LightOnOcrForConditionalGeneration, LightOnOcrProcessor


class Encoder:
    def __init__(self, folder, adapter=None):
        self.processor = LightOnOcrProcessor.from_pretrained(folder)
        model = LightOnOcrForConditionalGeneration.from_pretrained(folder, dtype=torch.bfloat16)
        if adapter:
            from peft import PeftModel
            model = PeftModel.from_pretrained(model, adapter).merge_and_unload()
        self.model = model.to(torch.bfloat16).eval()

    def encode(self, path):
        conversation = [{"role": "user", "content": [
            {"type": "image", "image": Image.open(path).convert("RGB")}]}]
        # The processor reduces the page to 1540 pixels, the size used in training.
        inputs = self.processor.apply_chat_template(
            conversation, add_generation_prompt=True, tokenize=True,
            return_dict=True, return_tensors="pt").to(torch.bfloat16)
        ids = inputs["input_ids"]
        embeds = self.model.get_input_embeddings()(ids)
        features = self.model.model.get_image_features(
            pixel_values=inputs["pixel_values"], image_sizes=inputs["image_sizes"])
        features = getattr(features, "pooler_output", features)
        embeds[ids == self.model.config.image_token_id] = torch.cat(list(features)).to(embeds.dtype)
        return embeds[0].float().numpy()

    def tokens(self, text):
        text = text.replace("\u200c", "").strip()
        return self.processor.tokenizer.encode(text, add_special_tokens=False)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", required=True, help="folder of the model")
    parser.add_argument("--adapter", help="folder of a LoRA adapter for that model")
    parser.add_argument("--kind", default="scan")
    parser.add_argument("--pages", type=Path, default=Path("work/pages"))
    parser.add_argument("--drafts", type=Path, help="Tesseract run folder for the same pages")
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()

    args.out.mkdir(parents=True, exist_ok=True)
    encoder = Encoder(args.model, args.adapter)
    with torch.inference_mode():
        for image in sorted((args.pages / args.kind).glob("*.png")):
            target = args.out / f"{image.stem}.f32"
            if target.exists():
                continue
            if args.drafts:
                text = (args.drafts / f"{image.stem}.txt").read_text(encoding="utf-8")
                np.array(encoder.tokens(text), np.int32).tofile(target.with_suffix(".draft"))
            start = time.perf_counter()
            encoder.encode(image).tofile(target)
            print(f"{image.stem}: {time.perf_counter() - start:.1f} seconds", flush=True)


if __name__ == "__main__":
    main()
