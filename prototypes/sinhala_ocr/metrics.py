"""Character and word error rates for Sinhala text."""
import random
import re
import unicodedata

from rapidfuzz.distance import Levenshtein

# Joiners change how a conjunct is drawn, but many typed references omit them.
_JOINERS = dict.fromkeys([0x200C, 0x200D])
_INVISIBLE = dict.fromkeys([0x200B, 0x2060, 0xFEFF, 0x00AD])
# Some references and models write footnote marks as raised digits and bold as **bold**.
_RAISED = str.maketrans("⁰¹²³⁴⁵⁶⁷⁸⁹", "0123456789")
# Fonts draw both kinds of quotation mark alike, and references mix them.
_QUOTES = str.maketrans("“”„‘’‚`", "\"\"\"''''")


def normalise(text, keep_joiners=False):
    """NFC, without invisible characters or bold marks, with whitespace runs as one space."""
    text = unicodedata.normalize("NFC", text).translate(_INVISIBLE).translate(_RAISED)
    text = text.translate(_QUOTES).replace("**", "")
    if not keep_joiners:
        text = text.translate(_JOINERS)
    return re.sub(r"\s+", " ", text).strip()


def errors(reference, prediction, keep_joiners=False):
    """Return edit counts and reference lengths for one page."""
    ref = normalise(reference, keep_joiners)
    hyp = normalise(prediction, keep_joiners)
    return {
        "char_edits": Levenshtein.distance(ref, hyp),
        "chars": len(ref),
        "word_edits": Levenshtein.distance(ref.split(), hyp.split()),
        "words": len(ref.split()),
    }


def body_errors(reference, prediction, reference_header, keep_joiners=False, margin=3):
    """Like errors(), but without the running header and page number.

    Some references include them and others do not. If the reference has a header, it is
    its first paragraph and is removed. The prediction may lose up to `margin` lines at
    the top and at the bottom, whichever cut fits the reference best.
    """
    if reference_header:
        reference = reference.strip().split("\n\n", 1)[1]
    lines = [line for line in prediction.splitlines() if line.strip()]
    cuts = [errors(reference, "\n".join(lines[top:len(lines) - bottom]), keep_joiners)
            for top in range(margin + 1) for bottom in range(margin + 1)]
    return min(cuts, key=lambda cut: cut["char_edits"])


def rate(pages, unit="char"):
    """Total edits over total reference length, so long pages count for more."""
    return sum(p[f"{unit}_edits"] for p in pages) / sum(p[f"{unit}s"] for p in pages)


def interval(pages, unit="char", rounds=2000, seed=1):
    """95% interval for the rate, found by resampling whole pages."""
    rng = random.Random(seed)
    rates = sorted(rate(rng.choices(pages, k=len(pages)), unit) for _ in range(rounds))
    return rates[int(rounds * 0.025)], rates[int(rounds * 0.975) - 1]
