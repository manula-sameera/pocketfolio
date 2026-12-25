"""Read every page of one kind with Tesseract, one page at a time."""
import argparse
import json
import os
import subprocess
import time
from pathlib import Path


def read_page(image, args):
    command = ["tesseract", str(image), "stdout", "-l", args.lang, "--psm", args.psm]
    if args.tessdata:
        command += ["--tessdata-dir", args.tessdata]
    start = time.perf_counter()
    process = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                               env={**os.environ, "OMP_THREAD_LIMIT": str(args.threads)})
    text = process.stdout.read().decode("utf-8")
    process.stdout.close()
    _, status, usage = os.wait4(process.pid, 0)
    process.returncode = os.waitstatus_to_exitcode(status)
    if process.returncode:
        raise RuntimeError(f"Tesseract failed on {image}")
    return text, time.perf_counter() - start, usage.ru_maxrss / 1024


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--kind", default="scan")
    parser.add_argument("--pages", type=Path, default=Path("work/pages"))
    parser.add_argument("--lang", default="sin")
    parser.add_argument("--tessdata", help="folder with the .traineddata file")
    parser.add_argument("--psm", default="3", help="page layout mode")
    parser.add_argument("--threads", type=int, default=4)
    parser.add_argument("--out", type=Path, required=True, help="such as work/runs/tess-scan")
    args = parser.parse_args()

    args.out.mkdir(parents=True, exist_ok=True)
    stats = {}
    for image in sorted((args.pages / args.kind).glob("*.png")):
        text, seconds, megabytes = read_page(image, args)
        (args.out / f"{image.stem}.txt").write_text(text, encoding="utf-8")
        stats[image.stem] = {"seconds": round(seconds, 2), "peak_mb": round(megabytes)}
    (args.out / "stats.json").write_text(json.dumps(stats, indent=1))
    print(f"{len(stats)} pages read into {args.out}")


if __name__ == "__main__":
    main()
