"""Add drawn training lines in modern fonts to a folder made by lines.py.

The scanned sources are old books and Acts, which use few typefaces and correct spelling.
A reader trained on them alone mixes up letters in office documents and "corrects" what is
printed. These lines use other fonts, words in random order, wrong spellings, English words,
codes and bullets. The texts come from the training lines.
"""
import argparse
import json
import random
import re
import string
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

from lines import MAX_WIDTH, to_height
from read import restore_joiners

# Font file, how often it is used, and its range of weights if it has one.
FONTS = [
    *((f"abhayalibre/AbhayaLibre-{weight}.ttf", share, None) for weight, share in
      (("Regular", 20), ("Medium", 6), ("SemiBold", 3), ("Bold", 7), ("ExtraBold", 2))),
    ("notoserifsinhala/NotoSerifSinhala[wdth,wght].ttf", 20, (300, 800)),
    ("notosanssinhala/NotoSansSinhala[wdth,wght].ttf", 22, (300, 800)),
    ("yaldevi/Yaldevi[wght].ttf", 8, (300, 700)),
    ("gemunulibre/GemunuLibre[wght].ttf", 6, (300, 700)),
    ("maname/Maname-Regular.ttf", 6, None),
]
# Pairs that people mix up in spelling, so the reader must look and not guess.
SWAPS = ["ලළ", "නණ", "දඳ", "ගඟ", "ශෂ", "ඩඬ", "බඹ", "තථ", "ජඡ", "කඛ", "ටඨ", "දධ", "පඵ", "නත", "අඇ",
         "අආ", "වච", "භහ", "ිී", "ුූ", "ෙේ", "ොෝ", "ැෑ", "්ි"]
ENGLISH = (
    "Action Plan Institutional Integrity Circular Ministry Department Report Committee Officer "
    "Annual Budget Project Section Number Date Name Address Email Office Government National "
    "Public Service Commission Management Development Information System Education Health "
    "Finance Performance Indicator Internal Audit Unit Form Table Page Total Amount Account "
    "Bank University School Hospital Company Limited Private Colombo Kandy Galle Sri Lanka "
    "computer software online website the and for with from this that will are not of to in is"
).split()

# Letters and signs that the scanned sources hardly have.
RARE = ("ෆයිල් ෆෝන් ෆැක්ස් ෆෝරම ටෙලිෆෝන් ෆයිනෑන්ස් ෆැකල්ටි ෆොටෝ ඔෆිස් කෆේ ගෲප් ඓතිහාසික ඓන්ද්රිය ෆේස්බුක් "
        "සොෆ්ට්වෙයාර් ගොල්ෆ් බෆේ ෆිල්ම් +94 + info@mail.lk @").split()


def code(rng):
    letters = "".join(rng.choices(string.ascii_uppercase, k=rng.randint(2, 4)))
    kind = rng.random()
    if kind < 0.4:
        return f"({letters})" if rng.random() < 0.5 else letters
    parts = [letters, "".join(rng.choices(string.ascii_uppercase, k=2)), rng.choice(ENGLISH),
             str(rng.randint(1, 99)), str(rng.randint(1990, 2030))]
    return rng.choice("/-").join(p for p in parts if rng.random() < 0.7) or letters


def english(rng):
    if rng.random() < 0.35:
        letters = rng.choices(string.ascii_lowercase, k=rng.randint(3, 9))
        return "".join(letters).capitalize() if rng.random() < 0.4 else "".join(letters)
    word = rng.choice(ENGLISH)
    return word.upper() if rng.random() < 0.15 else word


def make_text(rng, texts):
    words = rng.choice(texts).split()
    if rng.random() < 0.35:  # words that do not follow from each other
        words = [rng.choice(rng.choice(texts).split()) for _ in words]
    wrong = rng.choice((0, 0, 0.15, 0.4))
    for i, word in enumerate(words):
        if rng.random() < wrong:
            pair = rng.choice([p for p in SWAPS if p[0] in word or p[1] in word] or [None])
            if pair:
                place = rng.choice([n for n, c in enumerate(word) if c in pair])
                other = pair[1 - pair.index(word[place])]
                words[i] = word[:place] + other + word[place + 1:]
    if rng.random() < 0.2:
        for _ in range(rng.randint(1, 3)):
            words.insert(rng.randint(0, len(words)), (code if rng.random() < 0.5 else english)(rng))
    if rng.random() < 0.06:
        words = [english(rng) for _ in range(rng.randint(2, 8))]
    if rng.random() < 0.1:
        words.insert(rng.randint(0, len(words)), rng.choice(
            [f"{rng.randint(1990, 2035)}-{rng.randint(1, 12):02}-{rng.randint(1, 28):02}",
             f"{rng.randint(1, 20)}.{rng.randint(1, 20)}.{rng.randint(1, 9)}", "/", "-", "%", "&"]))
    if rng.random() < 0.06:
        words.insert(rng.randint(0, len(words)), rng.choice(RARE))
    if rng.random() < 0.08:
        words.insert(0, "•")
    return " ".join(words)


def draw(job):
    """One line as (picture, text), or None if a font lacks one of its letters."""
    text, seed, folder, latin = job
    rng = random.Random(seed)
    name, _, weights = rng.choices(FONTS, [share for _, share, _ in FONTS])[0]
    size = rng.randint(34, 64)
    font = ImageFont.truetype(str(folder / name), size)
    if weights:
        pick = {b"Weight": rng.randint(*weights), b"Width": rng.randint(80, 100)}
        axes = [pick[axis["name"]] for axis in font.get_variation_axes()]
        font.set_variation_by_axes(axes)
    other = ImageFont.truetype(rng.choice(latin), round(size * rng.uniform(0.85, 1.05)))

    page = Image.new("L", (size * (len(text) + 8), size * 4), 255)
    pen, x, y = ImageDraw.Draw(page), size * 2, size * 2.5
    space = size * rng.uniform(0.18, 0.55)
    for word in text.split():
        if word == "•":
            half = size * rng.uniform(0.08, 0.16)
            shape = (x, y - size * 0.3 - half, x + 2 * half, y - size * 0.3 + half)
            (pen.ellipse if rng.random() < 0.6 else pen.rectangle)(shape, fill=0)
            x += 2 * half + size * rng.uniform(0.3, 1.2)
            continue
        shown = restore_joiners(word)
        if rng.random() < 0.6:
            shown = shown.replace("ක්ෂ", "ක්\u200dෂ")
        if rng.random() < 0.15:  # the older form of "ර්", above the next letter
            shown = re.sub("ර්(?=[ක-ෆ])", "ර්\u200d", shown)
        use = other if re.search("[A-Za-z]", word) else font
        pen.text((x, y), shown, font=use, fill=0, anchor="ls")
        x += pen.textlength(shown, font=use) + space
    dark = np.asarray(page) < 128
    rows, columns = np.flatnonzero(dark.any(1)), np.flatnonzero(dark.any(0))
    if not len(rows):
        return None
    top, bottom, left, right = rows[0], rows[-1] + 1, columns[0], columns[-1] + 1
    height = bottom - top
    if rng.random() < 0.08:  # the edge of a table
        edge = rng.choice((left - rng.randint(4, 12), right + rng.randint(4, 12)))
        pen.line((edge, 0, edge, page.height), fill=0, width=rng.randint(1, 3))
    if rng.random() < 0.1:  # dirt
        for _ in range(rng.randint(1, 3)):
            at = rng.randint(left, right), rng.randint(top - height // 3, bottom + height // 3)
            pen.ellipse((*at, at[0] + rng.randint(1, 5), at[1] + rng.randint(1, 5)), fill=0)
    # The same space around the line as in cut_line, with a small mistake.
    above, beside = round(height * rng.uniform(0.2, 0.36)), round(height * 0.4)
    page = page.crop((left - beside, top - above, right + beside, bottom + above))
    page = page.filter(ImageFilter.GaussianBlur(rng.uniform(0, size / 34)))
    line = to_height(np.asarray(page))
    return None if line.shape[1] > MAX_WIDTH else (line, text)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=Path("work/training"))
    parser.add_argument("--fonts", type=Path, required=True, help="the ofl folder of google/fonts")
    parser.add_argument("--latin", nargs="+", required=True, help="font files for English")
    parser.add_argument("--count", type=int, default=40000)
    args = parser.parse_args()

    index = json.loads((args.data / "lines.json").read_text(encoding="utf-8"))
    if any(row[1] == "drawn" for row in index):
        raise SystemExit("This folder already has drawn lines")
    offset = index[-1][3] + index[-1][4] * to_height(np.zeros((8, 8), np.uint8)).shape[0]
    rng = random.Random(0)
    with open(args.data / "lines.bin", "r+b") as pixels, ProcessPoolExecutor() as pool:
        pixels.truncate(offset)  # what a stopped run left behind
        pixels.seek(offset)
        for split, count in (("train", args.count), ("val", 300)):
            # Pali spelling is left out, because it is rare in office documents.
            texts = [row[2] for row in index if row[0] == split and len(row[2]) > 5
                     and row[1] in ("modern", "acts", "pitaka-books")]
            jobs = [(make_text(rng, texts), rng.random(), args.fonts, args.latin)
                    for _ in range(count)]
            for result in pool.map(draw, jobs, chunksize=64):
                if result:
                    line, text = result
                    pixels.write(line.T.tobytes())
                    index.append([split, "drawn", text, offset, line.shape[1]])
                    offset += line.size
    (args.data / "lines.json").write_text(json.dumps(index, ensure_ascii=False), encoding="utf-8")
    print(f"{sum(row[1] == 'drawn' for row in index)} drawn lines")


if __name__ == "__main__":
    main()
