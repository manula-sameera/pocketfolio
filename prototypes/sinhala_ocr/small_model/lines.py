"""Prepare training lines. Writes lines.bin and lines.json into --out.

Two sources are used, and only their training and validation parts:
- sinhala-pali-ocr-lines, set "main": lines cut from old print;
- Acts from 2000 on in sinhala-ocr-lk-acts-1010: whole pages, which are cut into lines
  here, because the first source has no modern print.
"""
import argparse
import json
import os
import subprocess
import sys
import tarfile
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import cv2
import numpy as np
import pyarrow.parquet as pq
from rapidfuzz import fuzz

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from metrics import normalise  # noqa: E402
from model import HEIGHT  # noqa: E402

# Printed with "Non-commercial distribution". The first two are also test books. The
# first model of 25 December 2026 still used the others, which were found afterwards. Some
# single library pages (opus-lib) carry the notice too, so that source is left out.
LEFT_OUT = {
    "suvisi-gunaya", "chathurarya-sathya", "abhidharma-chandrikava", "abhidharma-margaya",
    "bodhi-poojawa", "dharma-winishchaya", "milinda-prashnaya", "patichcha-samuppada-vivaranaya",
    "pohoya-dinaya", "pujawaliya", "shasanavatharanaya", "vinaya-karma",
}
MAX_WIDTH = 1500 * HEIGHT // 64


def find_lines(png):
    """Lines from Tesseract in reading order, as (box, slope, rough text)."""
    table = subprocess.run(
        ["tesseract", "stdin", "stdout", "-l", "sin", "--psm", "4", "tsv"], input=png,
        capture_output=True, check=True, env={**os.environ, "OMP_THREAD_LIMIT": "1"}).stdout
    lines = {}
    for row in table.decode("utf-8").splitlines()[1:]:
        cells = row.split("\t")
        key = tuple(cells[1:5])
        if cells[0] == "4":
            lines[key] = ([int(c) for c in cells[6:10]], [], [])
        elif cells[0] == "5" and key in lines and cells[11].strip():
            lines[key][1].append([int(c) for c in cells[6:10]])
            lines[key][2].append(cells[11])
    found = [(box, find_slope(words), len(words), " ".join(text))
             for box, words, text in lines.values() if text]
    # The slope of a line with few words is unsure, so it takes the slope of the page.
    sure = [slope for _, slope, count, _ in found if count >= 4]
    page_slope = float(np.median(sure)) if sure else 0.0
    return [(box, slope if count >= 4 else page_slope, text) for box, slope, count, text in found]


def find_slope(words):
    """Median slope between the centres of words that are far apart."""
    centres = [(x + width / 2, y + height / 2, height) for x, y, width, height in words]
    slopes = [(b[1] - a[1]) / (b[0] - a[0]) for i, a in enumerate(centres) for b in centres[i + 1:]
              if b[0] - a[0] > 4 * max(a[2], b[2])]
    return float(np.median(slopes)) if slopes else 0.0


def cut_line(page, box, slope=0.0):
    """Cut a line with some space around it and scale it to the model's height.

    A line that rises or falls by more than a fifth of its height is levelled first.
    """
    x, y, width, height = box
    drop = slope * width
    if abs(drop) > 0.2 * height:
        level = np.float32([[1, 0, 0], [-slope, 1, slope * (x + width / 2)]])
        top = max(0, y - 2 * height)
        level[1, 2] -= top
        page = cv2.warpAffine(page, level, (page.shape[1], 5 * height),
                              flags=cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
        smaller = max(height // 3, round(height - abs(drop)))
        y, height = y - top + (height - smaller) // 2, smaller
    above, beside = round(height * 0.28), round(height * 0.4)
    page = cv2.copyMakeBorder(page, above, above, beside, beside, cv2.BORDER_REPLICATE)
    return to_height(page[y:y + height + 2 * above, x:x + width + 2 * beside])


def to_height(line):
    scale = HEIGHT / line.shape[0]
    size = (max(16, round(line.shape[1] * scale)), HEIGHT)
    return cv2.resize(line, size, interpolation=cv2.INTER_AREA if scale < 1 else cv2.INTER_CUBIC)


def cut_page(job):
    """Pair each found line with a reference line if exactly one fits well."""
    data, text = job
    page = cv2.imdecode(np.frombuffer(data, np.uint8), cv2.IMREAD_GRAYSCALE)
    references = [line for line in map(normalise, text.splitlines()) if len(line) > 3]
    result = []
    for box, slope, rough in find_lines(cv2.imencode(".png", page)[1].tobytes()):
        scores = [fuzz.ratio(normalise(rough), line) for line in references]
        if scores and max(scores) >= 78 and sum(s > max(scores) - 4 for s in scores) == 1:
            result.append((cut_line(page, box, slope), references[int(np.argmax(scores))]))
    return result


def modern_pages(files):
    for file in files:
        columns = ["image", "text", "year"]
        for batch in pq.ParquetFile(file).iter_batches(batch_size=1, columns=columns):
            row = batch.to_pylist()[0]
            if row["year"] >= "2000":
                yield row["image"]["bytes"], row["text"]


def old_lines(folder):
    """Yield (split, source, text, picture) from the downloaded line set."""
    wanted = {}
    for line in (folder / "lines.jsonl").read_text(encoding="utf-8").splitlines():
        row = json.loads(line)
        if (row["split"] in ("train", "val") and row["lang"] in ("si", "sinh")
                and row["source"] != "opus-lib" and row["stratum"] not in LEFT_OUT):
            wanted[row["image"]] = row
    for archive in sorted(folder.glob("img-*.tar")):
        with tarfile.open(archive) as tar:
            for member in tar:
                row = wanted.get(member.name.removeprefix("./"))
                if row:
                    data = np.frombuffer(tar.extractfile(member).read(), np.uint8)
                    line = to_height(cv2.imdecode(data, cv2.IMREAD_GRAYSCALE))
                    yield row["split"], row["source"], normalise(row["text"]), line


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--lines", type=Path, required=True, help="folder of the main set")
    parser.add_argument("--acts", nargs="+", required=True, help="TRAIN split files only")
    parser.add_argument("--out", type=Path, default=Path("work/training"))
    args = parser.parse_args()

    args.out.mkdir(parents=True, exist_ok=True)
    index, offset = [], 0
    with open(args.out / "lines.bin", "wb") as pixels, ProcessPoolExecutor() as pool:
        def add(split, source, text, line):
            nonlocal offset
            if line.shape[1] > MAX_WIDTH:
                return
            # Stored column by column, so that lines of different width can be padded fast.
            pixels.write(line.T.tobytes())
            index.append([split, source, text, offset, line.shape[1]])
            offset += line.size

        for split, source, text, line in old_lines(args.lines):
            add(split, source, text, line)
        count = 0
        for page in pool.map(cut_page, modern_pages(args.acts)):
            for line, text in page:
                add("train" if count % 40 else "val", "modern", text, line)
                count += 1
    (args.out / "lines.json").write_text(json.dumps(index, ensure_ascii=False), encoding="utf-8")
    print(f"{len(index)} lines")


if __name__ == "__main__":
    main()
