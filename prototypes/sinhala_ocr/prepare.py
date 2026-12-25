"""Choose test pages and save them with their reference text.

Run once for each data set. Pages are drawn evenly from each group, with a fixed
seed, so the same pages are chosen every time.
"""
import argparse
import json
import random
from collections import defaultdict
from pathlib import Path

import cv2
import numpy as np
import pyarrow.parquet as pq

from images import clean, simulate_photo


def choose(groups, count, seed):
    """Take pages from each group in turn until there are enough."""
    rng = random.Random(seed)
    queues = [rng.sample(rows, len(rows)) for _, rows in sorted(groups.items())]
    chosen = []
    while len(chosen) < count and any(queues):
        for queue in queues:
            if queue and len(chosen) < count:
                chosen.append(queue.pop())
    return chosen


def rows_of(files, columns):
    """Yield (file, row number, row), one page at a time."""
    for file in files:
        number = 0
        for batch in pq.ParquetFile(file).iter_batches(batch_size=1, columns=columns):
            yield file, number, batch.to_pylist()[0]
            number += 1


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("parquet", nargs="+", help="files of the TEST split only")
    parser.add_argument("--name", required=True, help="short name of the data set")
    parser.add_argument("--group", required=True, help="column to balance, such as year")
    parser.add_argument("--exclude", nargs="*", default=[], help="groups to leave out")
    parser.add_argument("--text", default="text")
    parser.add_argument("--image", default="image")
    parser.add_argument("--count", type=int, default=25)
    parser.add_argument("--seed", type=int, default=20261225)
    parser.add_argument("--out", type=Path, default=Path("work/pages"))
    args = parser.parse_args()

    groups = defaultdict(list)
    for file, number, row in rows_of(args.parquet, [args.group, args.text]):
        group = str(row[args.group])
        if group not in args.exclude and row[args.text].strip():
            groups[group].append((file, number))
    chosen = set(choose(groups, args.count, args.seed))

    for kind in ("scan", "photo", "photo_clean", "scan_clean"):
        (args.out / kind).mkdir(parents=True, exist_ok=True)
    # Some data sets mark the part of the page that the reference text covers.
    columns = [args.group, args.text, args.image]
    if "crop" in pq.ParquetFile(args.parquet[0]).schema_arrow.names:
        columns.append("crop")
    pages = []
    for file, number, row in rows_of(args.parquet, columns):
        if (file, number) not in chosen:
            continue
        page_id = f"{args.name}-{len(pages):03d}"
        data = np.frombuffer(row[args.image]["bytes"], np.uint8)
        scan = cv2.imdecode(data, cv2.IMREAD_COLOR)
        if row.get("crop"):
            left, top, right, bottom = map(int, row["crop"])
            scan = scan[top:bottom, left:right]
        photo = simulate_photo(scan, args.seed + len(pages))
        for kind, image in (("scan", scan), ("photo", photo),
                            ("scan_clean", clean(scan)), ("photo_clean", clean(photo))):
            cv2.imwrite(str(args.out / kind / f"{page_id}.png"), image)
        pages.append({"id": page_id, "set": args.name, "group": str(row[args.group]),
                      "file": Path(file).name, "row": number,
                      "width": scan.shape[1], "height": scan.shape[0],
                      "text": row[args.text]})
    target = args.out / f"{args.name}.jsonl"
    target.write_text("".join(json.dumps(p, ensure_ascii=False) + "\n" for p in pages),
                      encoding="utf-8")
    print(f"{len(pages)} pages from {len(groups)} groups saved to {target}")


if __name__ == "__main__":
    main()
