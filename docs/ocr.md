# OCR

No ready-made model is small, accurate and complete for Sinhala. Tesseract is good enough for clean modern print and stays the default for now. A small model of our own makes about a fifth of its errors on scans, in a 6.6 MB download. The app can use it, but it is not published yet. See [Our own small model](#our-own-small-model).

## Candidates

The error rates in this table are published figures. Our own measurements are under [Results](#results).

| Model | Size | Sinhala character error | Licence | Role |
| --- | --- | --- | --- | --- |
| Tesseract 5, `sin` | [About 1.6 MB](https://archlinux.org/packages/extra/any/tesseract-data-sin/) | [10.69%](https://arxiv.org/abs/2606.29378) on real legal pages | Apache 2.0 | Baseline, and can be trained further |
| [LightOnOCR-2-1B, Sinhala version](https://huggingface.co/avishadilhara/sinhala-lightonocr-2-1b-Qlora) | About 1 billion parameters | [1.05%](https://arxiv.org/abs/2606.29378) on the same pages | Apache 2.0 | Optional high-accuracy download, mainly for Windows. Also a helper for labelling training pages |
| Tesseract 5, `script/Sinhala` | 4.8 MB | Not published | Apache 2.0 | Second baseline. It also reads English |
| [LightOnOCR for old Sinhala and Pali print](https://huggingface.co/pathnirvana/sinhala-pali-ocr-lightonocr-1b) | 1 billion parameters | [2.0%](https://huggingface.co/pathnirvana/sinhala-pali-ocr-lightonocr-1b) on 480 pages, mostly from books | Apache 2.0 | Second high-accuracy candidate. Trained on more kinds of page |
| [Sinhala TrOCR](https://huggingface.co/kaan84/sinhala-print-trocr) | 0.3 billion parameters | 16.9% on synthetic lines | Apache 2.0 | Not planned: larger and less accurate than Tesseract |
| Surya | About 689 million parameters | [8.84%](https://arxiv.org/abs/2606.29378) on the same pages | [Weights restrict commercial use](https://raw.githubusercontent.com/datalab-to/surya/HEAD/README.md) | Not planned |
| PaddleOCR PP-OCRv5 | Not checked | [Sinhala is not listed](https://www.paddleocr.ai/latest/en/version3.x/algorithm/PP-OCRv5/PP-OCRv5_multi_languages.html) | To check | Possible base for a small model trained by us |
| [SriDoc TrOCR](https://huggingface.co/SriDoc/TrOCR-Sin-Printed) | 0.2 billion parameters | 14.45% on synthetic lines | MIT | Not planned: larger and less accurate than Tesseract |
| [CRNN student project](https://github.com/Hellsgate96/sinhala-document-ocr-2026) | About 120 MB | 3.25% on 32 photographed lines | None stated | Cannot be used: no licence and no published model. Shows that a small line model is worth trying |
| Google ML Kit | Not checked | [Sinhala is not listed](https://developers.google.com/ml-kit/vision/text-recognition/v2/languages?authuser=8) | Google terms | Not planned |

The 1.05% result covers legal documents only, which is also what that model was trained on. Other kinds of page may do worse.

The published figures come from different pages, so they cannot be ranked against each other. The reference text of the legal set was also made by correcting the output of Google Document AI, which may favour that service slightly.

## Test pages

| Data set | Contents | Licence | Use |
| --- | --- | --- | --- |
| [sinhala-ocr-lk-acts-1010](https://huggingface.co/datasets/avishadilhara/sinhala-ocr-lk-acts-1010) | Scanned Acts, 1981 to 2019, 202 test pages | CC BY 4.0 | 25 pages |
| [sinhala-pali-ocr](https://huggingface.co/datasets/pathnirvana/sinhala-pali-ocr) | Scanned Buddhist books, 1870s to 2000s, 480 test pages | CC BY 4.0 | 25 pages |
| [AksharaOCR](https://ieee-dataport.org/documents/aksharaocr-real-world-image-based-sinhala-and-sinhala-english-mixed-ocr-datasets) | Over 24,000 lines from real printed documents with uneven light | CC BY 4.0 | Not available yet: needs an IEEE DataPort subscription |

The 25 Acts pages come from 25 different years. The 25 book pages are Sinhala text from three books, and leave out the Pali pages, the Acts pages and the pages transcribed by an AI model.

According to the data set pages, no test page was used to train the matching model. The Acts were split by page, though, so the Acts model has seen other pages of some of the same Acts. Its result on Acts may be flattering.

No open set of phone photographs of whole Sinhala pages was found. Simulated photographs are used first, and real ones are still needed.

## Test method

1. Use the 202 test pages of [sinhala-ocr-lk-acts-1010](https://huggingface.co/datasets/avishadilhara/sinhala-ocr-lk-acts-1010), which are real scans with corrected text. Never train on them.
2. Add at least 50 public pages of other kinds: books, newspapers, forms and letters. Claude types a first version of the text, and Manula corrects it.
3. Add phone photographs of printed pages, because the legal set has scans only.
4. Measure character error, word error, time per page and memory, with and without image cleanup.
5. Run phone tests on the Samsung A30 and M32.

## Decision rule

| Character error on real pages | Next step |
| --- | --- |
| 5% or less | Offer the model as the default download |
| Over 5%, up to 15% | Train it further and measure again |
| Over 15% | Do not offer it |

## Results

Measured on 25 December 2026 on 50 real scanned pages, 25 from Acts and 25 from books. The full table is in [results](../prototypes/sinhala_ocr/results/scores-2026-12-25.md), and the method is in the [test tool](../prototypes/sinhala_ocr/README.md).

| | Tesseract `sin` | LightOnOCR for Acts | LightOnOCR for old books |
| --- | --- | --- | --- |
| Download | 1.7 MB | 1.1 GB | 1.1 GB |
| Character error, all 50 pages | 6.4% (4.9 to 7.9) | 3.3% (2.5 to 4.2) | 1.6% (1.1 to 2.4) |
| Acts from 2000 to 2015, 16 pages | 2.3% | 0.6% | 1.0% |
| Acts from 1981 to 1989, 9 pages | 14.9% | 1.4% | 3.4% |
| Books, 25 pages | 5.3% | 5.5% | 1.3% |
| Word error, all 50 pages | 25.8% | 13.7% | 7.2% |
| Pages with lost lines | 1 | 0 | 3 |
| Time a page on 4 server cores | About 2 seconds, on 1 core | About 85 seconds | About 85 seconds |
| Licence | Apache 2.0 | Apache 2.0 | Apache 2.0 |

The numbers in brackets are 95% intervals. The large models were tested in an 8-bit form to keep the download small. No phone has been timed yet.

### What this means

- **Tesseract stays the default for now.** It passes the 5% limit on modern print but not over all pages (6.4%), so by the rule above it should be trained further. Old print with broken letters is where it fails.
- **Search will miss words.** One word in four has at least one wrong character with Tesseract. On modern Acts it is about one in twelve.
- **The large models do not suit phones.** They need more than 1 GB and take over a minute a page even on a server.
- **The books model can skip text without a sign.** On one page a paragraph is missing, although the rest reads well. With the repetition penalty that its page recommends (1.05), another page had one paragraph replaced by a copy of the next. Without the penalty that page was correct, so the table uses no penalty. The remaining cases also appear at full precision, so the 8-bit form is not the cause. Any use of this model needs a check against a second reader.

### Settings for Tesseract

| Setting | Result |
| --- | --- |
| Page setting (psm) 4 | 6.4%. Setting 6 gave 6.7% and setting 3, the default, gave 7.4%, because they mix up the reading order more often |
| `sin` alone | `sin+eng` was worse on these pages: 8.2%, with lost lines on 6 pages. The pages hold very little English |
| Small `tessdata_fast` file | The larger `tessdata_best` file gave no clear gain: 7.2% against 7.4%, at setting 3 |
| `script/Sinhala` | 7.6%, at setting 3 |
| Cleanup before reading | Simulated photographs went from 12.2% to 7.6%. Clean scans did not change |
| `textord_noise_normratio` 6 | Needed from Tesseract 5.4 on. Those versions compare a line's dots with this setting, where 5.3 used `textord_noise_rowratio`, so lines with many small signs are thrown away as dirt. With 5.5.6 one clean page lost half of its lines. The setting brought the 50 scans from 6.95% to 6.27% and did not change photographs |
| Invisible joiners | Tesseract adds U+200C after many words. The app must remove them, or search and copying break |

### Limits of this test

- The photographs were simulated. Real phone photographs are still needed.
- There were no newspapers, forms, letters or tables. All three books are Buddhist texts.
- The settings were chosen on the same pages that they are reported on, so the best one may look slightly better than it is.
- Reference texts of books come from corrected editions, and their authors expect 1 to 2% of differences from the print. One passage that was not on its page was removed from the reference.

### Our own small model

On 25 December 2026 a small line reader was trained from nothing. Tesseract still finds the lines on the page, and the new model reads them. Training took 100 minutes on 4 processor cores and cost nothing.

| | Tesseract `sin` | Our small model |
| --- | --- | --- |
| Character error, 50 scans | 6.4% (4.9 to 7.9) | 1.5% (1.0 to 1.9) |
| Acts from 2000 to 2015 | 2.3% | 0.4% |
| Acts from 1981 to 1989 | 14.9% | 1.6% |
| Books | 5.3% | 2.0% |
| Word error, 50 scans | 25.8% | 6.7% |
| Scans with lost lines | 1 | 5 |
| Character error, 50 simulated photographs after cleanup | 7.6% | 3.9% (2.4 to 5.9) |
| Simulated photographs with lost lines | 6 | 10 |
| Download | 1.7 MB | 6.5 MB. Tesseract is needed as well |

- **It passes the 5% limit** on scans and on simulated photographs, and is about as accurate as the 1.1 GB models.
- **It loses lines on more pages than Tesseract.** The app should compare the two readings and warn about lines that differ a lot.
- **It needs the cleanup step.** On photographs without cleanup the error is 8.7%.
- **It has almost no English letters.** English lines still need Tesseract.
- **It never writes the invisible joiner** (U+200D) that words such as "ශ්‍රී" need to look right. The error counts ignore joiners, so they do not show this. `restore_joiners` in `read.py` puts it back between "්" and a following "ර" or "ය", except in "ර්ය". That matches the reference texts in 97% of 984 places. Joiners before other letters, found in Pali and old print, are not restored.
- Reading took about 1.1 seconds a page on one server core, after about 2 seconds for finding the lines. No phone has been timed.
- In the app, with its own cleanup and Tesseract 5.5.6, the error on the same pages is 1.5% on scans and 3.3% on simulated photographs.
- The 6.5 MB file (`reader-fp16.onnx`) has the same error as the 13.1 MB one at full precision.

No test page was used for training. Two of the three test books were left out completely, and on their 16 pages the error was 1.5%, against 4.2% for Tesseract. Other pages of the third book were used, and other pages of the same Acts may have been. The way that sloping lines are straightened was tuned on the 50 test pages, so the photograph result may be flattering.

#### Modern office print

The table above is for the version of 25 December. Manula then tried the reader on a scanned office document of five pages from 2025. It made **more** errors there than Tesseract: 4.4% against 3.7%. The model had learned only from old books and Acts, so it mixed up letters that look alike in a modern font, lost English codes, and "corrected" the document's own spelling. Dirt above a line made the letters too small, and table cells ran together.

The version of 26 December is the current one. It learned from the same scanned lines and 38,000 lines drawn in six modern open fonts, with English words, codes, bullets and wrong spellings (`drawn_lines.py`). The app also ignores dirt beside a line and reads table cells one by one. Everything below is measured with the app's own code.

| Character error | Tesseract `sin+eng` | 25 December | 26 December |
| --- | --- | --- | --- |
| Office document, 5 pages | 3.7% | 4.4% | 1.2% |
| 50 scans | 8.6% | 1.5% | 1.3% (0.9 to 1.7) |
| 50 simulated photographs | 8.3% | 3.4% | 2.8% (1.8 to 4.1) |
| Scans with lost lines | 4 | 4 | 1 |

- On the office document, 6.6% of the words had an error, against 15% for Tesseract. The most common one left was a short "ි" for a long "ී".
- **The office result may be flattering.** It is one document. It showed what to add to the training, and some of its common English words are in the word list. None of its lines or Sinhala text were used for training. The right text was typed by Claude from the pictures and not checked by a second reader.
- Taking Tesseract's word where the model is unsure helped the older version, but made this one slightly worse, so the app does not do it.
- The app underlines words that the model is unsure of. On the office document that was about a quarter of the wrong words, and 2% of the right ones.
- The document is not in the repository.

#### Rights to the training data

The model learned from the [line set by Path Nirvana](https://huggingface.co/datasets/pathnirvana/sinhala-pali-ocr-lines) and the training part of the [Acts set](https://huggingface.co/datasets/avishadilhara/sinhala-ocr-lk-acts-1010). Both are published under CC BY 4.0, so both must be credited wherever the model is offered. The drawn lines use words from the same two sources, in fonts under the Open Font License, which does not cover what is made with a font.

Some of the scanned books carry a printed notice, "Non-commercial distribution". `lines.py` leaves out all 13 books where it was found, and all library pages, because some of those have it too.

The notice was looked for by reading the top and bottom of each page with OCR. A first check of up to 6 pages a book missed one book. The second check covered every available page of the 20 books that the second model had used (2,801 pages), and a sample of 539 pages from the two other sources. It found the notice in one more book, on 114 of its 150 pages, and nowhere else. OCR can still miss a notice, and pages that are not in the data set were not seen.

Two earlier models are only for measuring and **must not be published**. The first used 11 books with the notice and the second used one. Their error was the same. In the [score table](../prototypes/sinhala_ocr/results/scores-2026-12-25.md) they are `own-trial` and `own-second`. The version of 25 December is `own`, and that of 26 December is `own-modern`.
