# Reading text from scans

How the app turns pictures of pages into text that can be searched and copied. Accuracy is measured in [ocr.md](ocr.md).

## Steps

1. The user chooses **Read text** in the reader's menu, then the languages and the pages. Missing language files are downloaded first.
2. `lib/ocr/reading_job.dart` opens the PDF and goes through it one page at a time. A page that already has text is left alone.
3. The page is drawn at 300 dots per inch, or less if it would have over 12 million pixels. Marks and form fields are left out.
4. Shadows and uneven light are removed with the scanner's grey page style. Without this, Tesseract missed the left half of a test photo. A similar cleanup lowered errors on simulated photos from 12.2% to 7.6% and did not harm clean scans.
5. Tesseract reads the page away from the main thread, with progress and a stop button.
6. The user reads, copies and corrects the lines. Words that Tesseract is unsure of (under 70 of 100) are underlined.
7. **Save text in the PDF** adds the words as invisible text over the picture.

## Engine

The rest of the app sees only `TextReader` in `lib/ocr/text_reader.dart`, so a trained or larger model can take Tesseract's place.

`native/ocr/` builds Tesseract and Leptonica as one small library, about 2.3 MB on Linux. It leaves out Tesseract's old engine, its tools and all image formats. The build downloads the sources at exact versions and checks their SHA-256 values. The interface is four functions in `pocketfolio_ocr.h`.

Tesseract runs with page setting 4, one column of text in mixed sizes. The automatic setting (3) lost the numbers of a list on a test photo. Setting 4 joins the lines of side by side columns, so `lib/ocr/columns.dart` separates them again. It looks for a gap that stays in the same place over at least three lines, with three or more words on each side on average. Tables have shorter cells and are read row by row. On 50 real Sinhala pages setting 4 also made the fewest character errors: 6.4%, against 7.4% with setting 3.

On the same pages, Sinhala alone made 6.4% errors, and Sinhala with English 8.2%. But Sinhala alone turns English words into nonsense. So both are chosen at first, and the app asks the user to choose only what is on the page.

Tesseract adds an invisible joiner (U+200C) after some Sinhala words. The app removes it.

## Invisible text

`lib/engine/pdf_text_layer.dart` writes the text with PDFium.

- The font is Tesseract's own empty font of 572 bytes. Its one glyph draws nothing.
- Each letter with its signs has one code, as in [sinhala-pdf.md](sinhala-pdf.md), so no viewer can change the order of Sinhala signs.
- Words of one line share a height and a straight baseline that follows the line's slope. Otherwise viewers take them for separate lines.
- On a page that is turned by 270 degrees, each line is one piece of text, because PDFium would copy every word as its own line. Words on such pages can be selected a little beside their place.
- A signed file gets the text added at its end, so the signed part does not change. The signature will show that the file was changed later.

## Old Sinhala fonts

Fonts from before Unicode, such as FM Abhaya and DL-Manel, store English letters and only draw them as Sinhala. `lib/engine/old_fonts.dart` knows them by name. The reader checks the first three pages and offers to read the text instead. Such pages are read even though they have text.

The old letters stay in the file, so copying a whole page of the saved PDF gives both. Copying from the reading screen gives clean text. Families that are not on the list are not noticed. The list is based on [Luc Devroye's page on Sri Lankan type](https://luc.devroye.org/srilanka.html).

## Search

The app's search ignores letter case, line breaks and invisible joiners, so "ශ්‍රී" is found however it was typed.

## Tests

`test/ocr_test.dart` reads a two-column English and Sinhala page with the real engine. It needs the built library and the language files:

```
cmake -S native -B build/native -DCMAKE_BUILD_TYPE=Release -DCMAKE_LIBRARY_OUTPUT_DIRECTORY=$PWD/build/libraries
cmake --build build/native
POCKETFOLIO_LIBRARIES=$PWD/build/libraries POCKETFOLIO_LANGUAGES=<folder> flutter test test/ocr_test.dart
```

Without these variables the real readings are skipped. GitHub Actions always runs them. The page picture is our own work.
