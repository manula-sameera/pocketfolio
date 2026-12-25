"""Train the line reader for a fixed time. Writes reader.pt with its characters.

Progress is kept in reader.pt.progress. Run the same command again to go on after a stop.
"""
import argparse
import json
import math
import os
import random
import time
from collections import Counter, defaultdict
from pathlib import Path

import numpy as np
import torch
import torch.nn.functional as F
from rapidfuzz.distance import Levenshtein

from model import HEIGHT, STEP, LineReader

BATCH = 48
PEAK_RATE = 2.5e-3


def load_batch(pixels, rows):
    width = (max(row[4] for row in rows) + 15) // 16 * 16
    batch = np.full((len(rows), width, HEIGHT), 255, np.uint8)
    for i, (_, _, _, offset, columns) in enumerate(rows):
        batch[i, :columns] = pixels[offset:offset + columns * HEIGHT].reshape(columns, HEIGHT)
    pictures = torch.from_numpy(batch).permute(0, 2, 1)[:, None].float().div_(255)
    return pictures.contiguous(memory_format=torch.channels_last)


def wear(x):
    """Imitate worn type, bad scans, uneven light and slightly wrong line cuts."""
    count = len(x)

    def each(low, high):
        return torch.empty(count, 1, 1, 1).uniform_(low, high)

    if random.random() < 0.4:  # heavier or thinner strokes
        kernel = random.choice([(3, 3), (1, 3), (3, 1)])
        pad = (kernel[0] // 2, kernel[1] // 2)
        heavy = random.random() < 0.5
        other = -F.max_pool2d(-x, kernel, 1, pad) if heavy else F.max_pool2d(x, kernel, 1, pad)
        x = torch.lerp(x, other, each(0, 0.8))
    if random.random() < 0.35:  # lower resolution
        size = x.shape[2:]
        x = F.interpolate(x, scale_factor=random.uniform(0.45, 0.9), mode="area")
        x = F.interpolate(x, size, mode="bilinear")
    if random.random() < 0.5:  # height, position and slope
        change = torch.zeros(count, 2, 3)
        change[:, 0, 0] = 1
        change[:, 1, 1].uniform_(0.85, 1.2)
        change[:, 1, 2].uniform_(-0.12, 0.12)
        change[:, 1, 0].uniform_(-0.05, 0.05)
        grid = F.affine_grid(change, x.shape, align_corners=False)
        x = F.grid_sample(x, grid, padding_mode="border", align_corners=False)
    if random.random() < 0.7:  # contrast and paper colour
        x = (x - 1) * each(0.5, 1.15) + each(0.8, 1)
    if random.random() < 0.4:
        x = x + torch.randn_like(x) * random.uniform(0.01, 0.12)
    if random.random() < 0.15:  # small gaps in letters
        gaps = F.interpolate(torch.rand(count, 1, HEIGHT // 3, x.shape[3] // 3), x.shape[2:])
        x = torch.where(gaps > 0.96, 1.0, x)
    return x.clamp(0, 1).contiguous(memory_format=torch.channels_last)


def decode(columns, characters):
    return "".join(characters[c - 1] for c in torch.unique_consecutive(columns).tolist() if c)


def check(model, pixels, rows, characters):
    """Character error for each source in the validation lines."""
    model.eval()
    totals = defaultdict(lambda: [0, 0])
    with torch.inference_mode(), torch.autocast("cpu", torch.bfloat16):
        for first in range(0, len(rows), 50):
            part = sorted(rows[first:first + 50], key=lambda row: row[4])
            for row, columns in zip(part, model(load_batch(pixels, part)).argmax(1)):
                text = decode(columns[:row[4] // STEP + 1], characters)
                totals[row[1]][0] += Levenshtein.distance(text, row[2])
                totals[row[1]][1] += len(row[2])
    return {source: f"{wrong / length:.2%}" for source, (wrong, length) in totals.items()}


def batches(rows):
    """Shuffled batches of lines with similar width, without end."""
    while True:
        random.shuffle(rows)
        for first in range(0, len(rows), 6000):
            part = sorted(rows[first:first + 6000], key=lambda row: row[4])
            groups = [part[i:i + BATCH] for i in range(0, len(part), BATCH)]
            random.shuffle(groups)
            yield from groups


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=Path("work/training"))
    parser.add_argument("--minutes", type=float, default=100)
    parser.add_argument("--out", type=Path, default=Path("work/reader.pt"))
    args = parser.parse_args()

    torch.set_num_threads(os.cpu_count())  # PyTorch counts only half of them on many servers
    random.seed(0)
    torch.manual_seed(0)
    rows = json.loads((args.data / "lines.json").read_text(encoding="utf-8"))
    pixels = np.memmap(args.data / "lines.bin", np.uint8, "r")
    counts = Counter(c for row in rows if row[0] == "train" for c in row[2])
    characters = [c for c, count in sorted(counts.items()) if count >= 20]
    classes = {c: i + 1 for i, c in enumerate(characters)}  # 0 is the CTC blank
    train = [row for row in rows if row[0] == "train" and row[2] and set(row[2]) <= set(classes)
             and row[4] / STEP > len(row[2]) * 1.15]
    # Acts and modern print are rare, so they are shown twice as often.
    train += [row for row in train if row[1] in ("acts", "modern")]
    held_out = defaultdict(list)
    for row in random.sample(rows, len(rows)):
        if row[0] == "val" and row[2] and len(held_out[row[1]]) < 150:
            held_out[row[1]].append(row)
    held_out = [row for part in held_out.values() for row in part]

    model = LineReader(len(characters) + 1).to(memory_format=torch.channels_last)
    average = LineReader(len(characters) + 1).to(memory_format=torch.channels_last)
    average.load_state_dict(model.state_dict())
    weights = [p for p in model.parameters() if p.ndim > 1]
    others = [p for p in model.parameters() if p.ndim <= 1]
    optimiser = torch.optim.AdamW([{"params": weights, "weight_decay": 0.02},
                                   {"params": others, "weight_decay": 0}], betas=(0.9, 0.98))

    def save():
        print(check(average, pixels, held_out, characters), flush=True)
        torch.save({"characters": characters, "weights": average.state_dict()}, args.out)

    progress = args.out.with_name(args.out.name + ".progress")
    first, start = 1, time.time()
    if progress.exists():
        state = torch.load(progress)
        model.load_state_dict(state["model"])
        average.load_state_dict(state["average"])
        optimiser.load_state_dict(state["optimiser"])
        first, start = state["step"] + 1, start - state["seconds"]
        random.seed(first)  # so that the same lines do not come first again
    for step, part in enumerate(batches(train), first):
        done = (time.time() - start) / (args.minutes * 60)
        if done >= 1:
            break
        rate = PEAK_RATE * min(1, step / 400) * (
            0.5 * (1 + math.cos(math.pi * max(0, done - 0.05) / 0.95)) + 0.004)
        for group in optimiser.param_groups:
            group["lr"] = rate
        pictures = wear(load_batch(pixels, part))
        with torch.autocast("cpu", torch.bfloat16):
            output = model(pictures)
        loss = F.ctc_loss(output.float().log_softmax(1).permute(2, 0, 1),
                          torch.tensor([classes[c] for row in part for c in row[2]]),
                          torch.tensor([row[4] // STEP for row in part]),
                          torch.tensor([len(row[2]) for row in part]), zero_infinity=True)
        optimiser.zero_grad()
        loss.backward()
        torch.nn.utils.clip_grad_norm_(model.parameters(), 2.0)
        optimiser.step()
        keep = min(0.998, step / (9 + step))
        with torch.no_grad():
            for old, new in zip(average.state_dict().values(), model.state_dict().values()):
                old.lerp_(new, 1 - keep) if old.is_floating_point() else old.copy_(new)
        if step % 500 == 0:
            print(f"step {step}, loss {loss.item():.3f}, {done:.0%} of the time", flush=True)
            partial = progress.with_name(progress.name + ".new")
            torch.save({"model": model.state_dict(), "average": average.state_dict(),
                        "optimiser": optimiser.state_dict(), "step": step,
                        "seconds": time.time() - start}, partial)
            partial.replace(progress)  # a stop while saving leaves the old file whole
        if step % 2000 == 0:
            save()
    save()
    progress.unlink(missing_ok=True)


if __name__ == "__main__":
    main()
