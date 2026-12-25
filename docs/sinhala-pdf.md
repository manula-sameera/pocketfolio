# Sinhala text in PDFs

Prototype 2, tested on 25 December 2026. The code is in [prototypes/sinhala_pdf](../prototypes/sinhala_pdf).

**Result:** new Sinhala text displays correctly, copies back exactly and is found by search in Chrome, Firefox and Adobe Acrobat. Prototype 2 passes. A run on an Android phone is still open.

## Method

1. Split the line where the script changes, for example between English and Sinhala.
2. Shape each part with HarfBuzz. It returns clusters, the smallest groups of letters that stay together, such as ශ්‍රී.
3. Build a small font from Noto Sans Sinhala in which **each cluster is one glyph**.
4. Write the line with PDFium. A Unicode map in the PDF ties each glyph to the exact letters that were typed.

Step 3 is what makes copying reliable. Sinhala vowel signs can be drawn before the letter they follow in the text, so a cluster drawn with several glyphs leaves each viewer to guess the order. With one glyph per cluster there is no order to guess. Hidden replacement text (ActualText), the fallback in the plan, was not needed.

Step 1 is required. When a line began in English, HarfBuzz used English rules for all of it and drew ශ්‍රී wrongly, while copying still worked. Copy tests alone do not catch this.

## Tests

The test file has 25 Sinhala words and phrases, and one mixed English and Sinhala line added to the finished PDF in a second step. The words cover joined letters, repaya, yansaya, rakaransaya and vowel signs on both sides of a letter.

| Viewer | Look | Copy | Search |
| --- | --- | --- | --- |
| Chrome's PDF viewer (Chromium build 1243 from Playwright) | Checked by eye | All 26 lines exact | 6 phrases typed into its find bar, all found |
| pdf.js 6.5.438 | Matches the reference | All 26 lines exact | All 26 found |
| Poppler 24.02 (used by Evince and Okular) | Matches the reference | All 26 lines exact | Not tested |
| Chrome, Firefox and Adobe Acrobat 2026.001.21691 (64-bit), checked by Manula | Every word correct | A few words, exact | ශ්‍රී ලංකා found |

The reference is the same line drawn by Chromium with the original font. Under 0.01% of dark pixels were more than one pixel away from it. The same comparison reports at least 18% when joined letters are left unjoined, so it does notice errors. Chromium also uses HarfBuzz, so Manula's check by eye is the independent one.

Manula also exported the file to Word from Acrobat. The Sinhala text came out correctly, in the Nirmala UI font.

## What this means for the app

- **Search must ignore the joiner (U+200D).** People type both ශ්‍රී and ශ්රී. Chrome finds all three places with either spelling. pdf.js found 2 with the joiner and 1 without. PocketFolio's own search should behave like Chrome's.
- A cluster is selected as a whole. A user cannot select only the vowel sign of a letter.
- The embedded font is small. The 25 words with their font make a 12 KB PDF. The full font is 90 KB.
- The compiled HarfBuzz library is 3.3 MB on 64-bit Linux, before compression, with features the app does not need. Trim it if the size target gets tight.
- For DOCX export, Nirmala UI is a font to consider for Sinhala, since Acrobat chooses it. Prototype 3 should test it.

## Limits

- Only fonts with TrueType outlines work. Fonts with CFF outlines, common in `.otf` files, are refused.
- Right-to-left text is refused.
- A character that the font lacks stops the write with an error. The app needs a fallback font or a message.
- Line wrapping is not included.
- Tested on Linux with PDFium build 8216. pdfrx currently installs build 8125, which has the same functions but was not run here.
