"""Read every page of one kind with a LightOnOCR model, on the processor or a GPU.

Images are encoded one page at a time. Only the text is generated for several pages
at once. Pages that already have a result are skipped, so a stopped run can continue.
"""
import argparse
import json
import time
from pathlib import Path

import torch
from PIL import Image
from transformers import LightOnOcrForConditionalGeneration, LightOnOcrProcessor


class Reader:
    def __init__(self, folder, adapter, device):
        self.device = device
        self.processor = LightOnOcrProcessor.from_pretrained(folder)
        model = LightOnOcrForConditionalGeneration.from_pretrained(folder, dtype=torch.bfloat16)
        if adapter:
            from peft import PeftModel
            model = PeftModel.from_pretrained(model, adapter).merge_and_unload()
        self.model = model.to(torch.bfloat16).to(device).eval()

    def embed(self, path):
        """Turn one page into the input of the text model."""
        conversation = [{"role": "user", "content": [
            {"type": "image", "image": Image.open(path).convert("RGB")}]}]
        # The processor reduces the page to 1540 pixels, the size used in training.
        inputs = self.processor.apply_chat_template(
            conversation, add_generation_prompt=True, tokenize=True,
            return_dict=True, return_tensors="pt").to(self.device, torch.bfloat16)
        ids = inputs["input_ids"]
        embeds = self.model.get_input_embeddings()(ids)
        features = self.model.model.get_image_features(
            pixel_values=inputs["pixel_values"], image_sizes=inputs["image_sizes"])
        features = getattr(features, "pooler_output", features)
        features = torch.cat(list(features)).to(embeds.dtype)
        embeds[ids == self.model.config.image_token_id] = features
        return embeds[0]

    def read(self, paths, max_tokens, penalty):
        start = time.perf_counter()
        pages = [self.embed(p) for p in paths]
        encoded = time.perf_counter()
        longest = max(len(p) for p in pages)
        embeds = pages[0].new_zeros(len(pages), longest, pages[0].shape[1])
        mask = torch.zeros(len(pages), longest, dtype=torch.long, device=self.device)
        for row, page in enumerate(pages):
            embeds[row, longest - len(page):] = page
            mask[row, longest - len(page):] = 1
        output = self.model.generate(inputs_embeds=embeds, attention_mask=mask, do_sample=False,
                                     max_new_tokens=max_tokens, repetition_penalty=penalty)
        done = time.perf_counter()
        pad = self.model.generation_config.pad_token_id
        for ids in output:
            count = int((ids != pad).sum())
            yield self.processor.decode(ids, skip_special_tokens=True), {
                # Shared time, so a page read alone takes longer than this.
                "seconds": round((done - start) / len(paths), 1),
                "encode_seconds": round((encoded - start) / len(paths), 1),
                "tokens": count,
                # A page that reaches the limit was usually repeating itself.
                "stopped": count < max_tokens,
            }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", required=True, help="folder of the model")
    parser.add_argument("--adapter", help="folder of a LoRA adapter for that model")
    parser.add_argument("--kind", default="scan")
    parser.add_argument("--pages", type=Path, default=Path("work/pages"))
    parser.add_argument("--batch", type=int, default=8)
    parser.add_argument("--limit", type=int, help="read only this many pages")
    parser.add_argument("--max-tokens", type=int, default=4096)
    parser.add_argument("--penalty", type=float, default=1.0, help="repetition penalty")
    parser.add_argument("--device", default="cpu")
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()

    args.out.mkdir(parents=True, exist_ok=True)
    stats_file = args.out / "stats.json"
    stats = json.loads(stats_file.read_text()) if stats_file.exists() else {}
    images = [i for i in sorted((args.pages / args.kind).glob("*.png")) if i.stem not in stats]
    images = images[:args.limit]
    reader = Reader(args.model, args.adapter, args.device)
    with torch.inference_mode():
        for first in range(0, len(images), args.batch):
            batch = images[first:first + args.batch]
            for image, (text, page) in zip(batch, reader.read(batch, args.max_tokens, args.penalty)):
                (args.out / f"{image.stem}.txt").write_text(text, encoding="utf-8")
                stats[image.stem] = page
            stats_file.write_text(json.dumps(stats, indent=1))
            print(f"{len(stats)} pages read", flush=True)


if __name__ == "__main__":
    main()
