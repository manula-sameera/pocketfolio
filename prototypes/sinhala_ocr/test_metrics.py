import unittest

from metrics import body_errors, errors, lost_lines, normalise, rate


class MetricsTest(unittest.TestCase):
    def test_same_text_has_no_errors(self):
        self.assertEqual(rate([errors("ශ්‍රී ලංකා", "ශ්‍රී  ලංකා\n")]), 0)

    def test_joiner_counts_only_when_asked(self):
        with_joiner, without = "ශ්\u200dරී", "ශ්රී"
        self.assertEqual(errors(with_joiner, without)["char_edits"], 0)
        self.assertEqual(errors(with_joiner, without, keep_joiners=True)["char_edits"], 1)

    def test_split_vowel_equals_single_vowel(self):
        self.assertEqual(normalise("ක\u0dd9\u0dcf"), normalise("ක\u0ddc"))

    def test_bold_and_raised_digits_are_not_errors(self):
        self.assertEqual(normalise("**ලංකා**¹"), normalise("ලංකා1"))

    def test_running_header_is_left_out(self):
        page = "12 පනත\n\nලංකා රජය\nනීතිය"
        self.assertEqual(body_errors(page, "ලංකා රජය\nනීතිය", True)["char_edits"], 0)
        self.assertEqual(body_errors("ලංකා රජය\nනීතිය", page + "\n12", False)["char_edits"], 0)
        self.assertEqual(body_errors("ලංකා රජය\nනීතිය", "ලංක රජය\nනීතිය", False)["char_edits"], 1)

    def test_skipped_line_is_lost(self):
        lines = ["උපදේශක සභාවේ සාමාජිකයකු", "ගැසට් පත්‍රයේ පළ කරනු ලබන", "රජයේ සේවයේ නිලධරයකු"]
        self.assertEqual(lost_lines("\n".join(lines), "\n".join(lines), False), 0)
        self.assertEqual(lost_lines("\n".join(lines), lines[0] + "\n" + lines[2], False), 1)

    def test_known_counts(self):
        result = errors("ලංකා රජය", "ලංක රජය")
        self.assertEqual((result["char_edits"], result["chars"]), (1, 8))
        self.assertEqual((result["word_edits"], result["words"]), (1, 2))

    def test_long_pages_count_for_more(self):
        pages = [errors("අ" * 90, "අ" * 90), errors("අ" * 10, "")]
        self.assertAlmostEqual(rate(pages), 0.1)


if __name__ == "__main__":
    unittest.main()
