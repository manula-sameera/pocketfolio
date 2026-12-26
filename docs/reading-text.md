# Reading text from scans

How the app turns pictures of pages into text that can be searched and copied. Accuracy is measured in [ocr.md](ocr.md).

## Steps

1. The user chooses **Read text** in the reader's menu, then the languages and the pages. Missing language files are downloaded first.
2. `lib/ocr/reading_job.dart` opens the PDF and goes through it one page at a time. A page that already has text is left alone.
3. The page is drawn at 300 dots per inch, or less if it would have over 12 million pixels. Marks and form fields are left out.
4. Shadows and uneven light are removed. The paper becomes an even light grey, without the stronger contrast of the scanner's grey page style, which lost thin strokes. On four simulated photos with a dark frame, false lines fell from 11 to 2, and nothing got clearly worse on scans or cropped photos. Without any clean-up, Tesseract missed the left half of a test photo. A similar cleanup lowered errors on simulated photos from 12.2% to 7.6% and did not harm clean scans.
5. Tesseract reads the page away from the main thread, with progress and a stop button.
6. The user reads, copies and corrects the lines. Words that Tesseract is unsure of (under 70 of 100) are underlined.
7. **Save text in the PDF** adds the words as invisible text over the picture.

## Engine

The rest of the app sees only `TextReader` in `lib/ocr/text_reader.dart`, so a trained or larger model can take Tesseract's place.

`native/ocr/` builds Tesseract and Leptonica as one small library, about 2.3 MB on Linux. It leaves out Tesseract's old engine, its tools and all image formats. The build downloads the sources at exact versions and checks their SHA-256 values. The interface is four functions in `pocketfolio_ocr.h`, and five in `line_model.h` for our own model.

Tesseract runs with page setting 4, one column of text in mixed sizes. The automatic setting (3) lost the numbers of a list on a test photo. Setting 4 joins the lines of side by side columns, so `lib/ocr/columns.dart` separates them again. It looks for a gap that stays in the same place over at least three lines, with three or more words on each side on average. Tables have shorter cells and are read row by row. On 50 real Sinhala pages setting 4 also made the fewest character errors: 6.4%, against 7.4% with setting 3.

On the same pages, Sinhala alone made 6.4% errors, and Sinhala with English 8.2%. But Sinhala alone turns English words into nonsense. So both are chosen at first, and the app asks the user to choose only what is on the page.

Tesseract adds an invisible joiner (U+200C) after some Sinhala words. The app removes it.

## Lost lines

Tesseract throws away a row that has many more dots than letters, as dirt. Version 5.4 made this rule stricter, and small Sinhala signs count as dots, so real lines were lost without any sign. One clean scan came back with 17 of its 38 lines. The app sets `textord_noise_normratio` to 6, the value that earlier versions used. On 50 real scans, lost lines fell from 23 to 2, and wrong characters from 6.95% to 6.27%. When Tesseract is updated, check this again.

## Our own Sinhala reader, in testing

A small model of our own reads single lines of Sinhala. How it was made and its error rates are in [ocr.md](ocr.md). It is not published, so neither the repository nor a build contains it. The app does not offer it, but **Downloads**, **Add from file** accepts exactly that file, by its SHA-256 value. Once it is there:

1. Tesseract reads the page as before. Its words give the place and slope of each line.
2. Table cells are read one by one. A new cell starts after a drawn rule, or after a gap wider than 1.6 times the height of the words. If dirt makes one word stick out above or below a line, the other words give its height.
3. `line_picture.dart` cuts each line, levels it if needed and scales it to 48 pixels high.
4. The model reads the lines, on up to four processors at once. Lines that are mostly English are left to Tesseract, because the model saw little English. Such a line needs at least one English word of five letters or more that Tesseract is 90% sure of. If over half of the lines on a page are mostly English, one is not needed.
5. `sinhala_reader.dart` puts back the invisible joiners, keeps English words of five letters or more that Tesseract is 90% sure of, and finds the place of each word.
6. A word is underlined if the model is less than 70% sure of one of its letters. If the two readings are less than 50% alike, or the model finds nothing, the whole line is underlined. Tapping it also shows what Tesseract read. Many wrong lines are not marked, and lines that Tesseract does not find are still lost.

Tesseract often takes a broken Sinhala word for a short English one, and is sure of it. So Tesseract's shorter English words are kept only beside a longer one. Elsewhere the model reads them itself, such as "(KPI)" in a Sinhala line.

While the file is there, the reading screen shows how long each page took.

The model needs only convolutions and sums, so `native/ocr/line_model.cpp` runs it, in about 200 lines of code. ONNX Runtime would add many megabytes to the app. `onnx_file.dart` reads the model's file. On 15 lines every answer was the same as ONNX Runtime's, in about twice its time. On 3 whole pages all 99 lines were the same as in the tool that trained the model. The code was also built for both kinds of phone processor and gave the same answers for one line in an emulator. Through the whole app, wrong characters are 1.29% on 50 real scans and 2.80% on 50 simulated photos after a clean-up. On 1 of the scans and 6 of the photos some line is lost. About 10% of the lines on the scans have an underlined word. Real scans in English or in both languages are not tested. A page takes about 1.5 seconds on the test computer, of which Tesseract needs most. No phone has been timed.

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

`test/sinhala_reader_test.dart` checks our own reader with tiny models that it makes itself. If `POCKETFOLIO_SINHALA_MODEL` names the real model and `POCKETFOLIO_SINHALA_CHECK` a folder with reference pages, it compares those too.

Without these variables the real readings are skipped. GitHub Actions always runs them. The page picture is our own work.
