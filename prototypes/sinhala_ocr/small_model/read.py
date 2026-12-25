"""Read every page of one kind with the small model, one page at a time.

Tesseract finds the lines and the small model reads them. Straightened pages
(scan_clean, photo_clean) are best, because a crooked line does not fit its box.
"""
import argparse
import json
import re
import time
from pathlib import Path

import cv2
import torch

from lines import cut_line, find_lines
from model import LineReader
from train import decode


def restore_joiners(text):
    """Put back the invisible joiner (U+200D) of the signs in words like "ශ්‍රී" and "විද්‍යාව".

    The model is trained without joiners. "ර්ය", as in "කාර්ය", has none in modern spelling.
    """
    return re.sub("(?<!ර)\u0dca(?=[රය])", "\u0dca\u200d", text)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", type=Path, default=Path("work/reader.pt"))
    parser.add_argument("--kind", default="scan_clean")
    parser.add_argument("--pages", type=Path, default=Path("work/pages"))
    parser.add_argument("--threads", type=int, default=1)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()

    torch.set_num_threads(args.threads)
    saved = torch.load(args.model)
    model = LineReader(len(saved["characters"]) + 1)
    model.load_state_dict(saved["weights"])
    model.eval()
    args.out.mkdir(parents=True, exist_ok=True)
    stats = {}
    for path in sorted((args.pages / args.kind).glob("*.png")):
        page = cv2.imread(str(path), cv2.IMREAD_GRAYSCALE)
        boxes = find_lines(path.read_bytes())
        start = time.perf_counter()
        text = []
        with torch.inference_mode():
            for box, slope, _ in boxes:
                line = torch.from_numpy(cut_line(page, box, slope))[None, None].float() / 255
                text.append(decode(model(line)[0].argmax(0), saved["characters"]))
        # The time to find the lines is not included.
        stats[path.stem] = {"seconds": round(time.perf_counter() - start, 2)}
        (args.out / f"{path.stem}.txt").write_text(restore_joiners("\n".join(text)), encoding="utf-8")
    (args.out / "stats.json").write_text(json.dumps(stats, indent=1))
    print(f"{len(stats)} pages read into {args.out}")


if __name__ == "__main__":
    main()
