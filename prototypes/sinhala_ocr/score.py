"""Score one or more run folders against the reference text.

A run folder holds one <page id>.txt for each page. It may also hold stats.json with
the seconds and peak memory of each page. Any OCR engine can be scored this way.
"""
import argparse
import json
import statistics
from collections import defaultdict
from pathlib import Path

from metrics import body_errors, errors, interval, lost_lines, rate

# Passages in the reference text that are not on the scanned page.
CORRECTIONS = Path(__file__).with_name("corrections.json")


def load_pages(folder):
    lines = (line for f in sorted(folder.glob("*.jsonl"))
             for line in f.read_text(encoding="utf-8").splitlines())
    pages = [json.loads(line) for line in lines]
    corrections = json.loads(CORRECTIONS.read_text(encoding="utf-8"))
    for fix in corrections:
        for page in pages:
            if page["id"] == fix["id"]:
                if fix["remove"] not in page["text"]:
                    raise SystemExit(f"The correction for {fix['id']} does not fit its page")
                page["text"] = page["text"].replace(fix["remove"], "")
    return pages


def score(run, pages, keep_joiners, whole_page, header_sets):
    missing = [p["id"] for p in pages if not (run / f"{p['id']}.txt").exists()]
    if missing:
        raise SystemExit(f"{run} has no result for {len(missing)} pages: {missing[:5]}")
    sets = defaultdict(list)
    for page in pages:
        # A model that writes byte tokens can leave half a letter behind.
        text = (run / f"{page['id']}.txt").read_text(encoding="utf-8", errors="replace")
        if whole_page:
            result = errors(page["text"], text, keep_joiners)
        else:
            result = body_errors(page["text"], text, page["set"] in header_sets, keep_joiners)
        result["lost"] = lost_lines(page["text"], text, page["set"] in header_sets)
        sets[page["set"]].append(result)
        sets["all"].append(result)
    return sets


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("runs", nargs="+", type=Path)
    parser.add_argument("--pages", type=Path, default=Path("work/pages"))
    parser.add_argument("--keep-joiners", action="store_true",
                        help="count a missing or extra joiner as an error")
    parser.add_argument("--whole-page", action="store_true",
                        help="also count running headers and page numbers")
    parser.add_argument("--header-sets", nargs="*", default=["acts"],
                        help="sets whose reference text includes the running header")
    args = parser.parse_args()

    pages = load_pages(args.pages)
    print("| Run | Set | Pages | Character error | 95% interval | Median page "
          "| Word error | Pages with lost lines | Seconds a page | Peak MB |")
    print("| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |")
    for run in args.runs:
        stats_file = run / "stats.json"
        stats = json.loads(stats_file.read_text()) if stats_file.exists() else {}
        for name, results in score(run, pages, args.keep_joiners, args.whole_page,
                                   args.header_sets).items():
            ids = [p["id"] for p in pages if name in ("all", p["set"])]
            timed = [stats[i] for i in ids if i in stats]
            seconds = f"{statistics.mean(s['seconds'] for s in timed):.1f}" if timed else "-"
            memory = max((s["peak_mb"] for s in timed if "peak_mb" in s), default="-")
            low, high = interval(results)
            median = statistics.median(r["char_edits"] / r["chars"] for r in results)
            print(f"| {run.name} | {name} | {len(results)} | {rate(results):.2%} "
                  f"| {low:.2%} to {high:.2%} | {median:.2%} | {rate(results, 'word'):.2%} "
                  f"| {sum(r['lost'] > 0 for r in results)} "
                  f"| {seconds} | {memory} |")


if __name__ == "__main__":
    main()
