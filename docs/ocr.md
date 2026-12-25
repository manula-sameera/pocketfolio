# OCR

No ready-made model is both small and accurate for Sinhala. The likely result is a small default model that we train ourselves, plus a large optional one for stronger devices.

## Candidates

Character error rates are published figures, not our own measurements.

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

Before the two LightOnOCR models are compared, check that no test page was in either model's training pages. The books set includes 410 Acts pages, which may overlap with the legal set.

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

No accuracy has been measured on real pages yet. The test tool is ready in [prototypes/sinhala_ocr](../prototypes/sinhala_ocr/README.md). The pages could not be downloaded on 25 December 2026, because the workspace blocked Hugging Face.

The tool was checked on four computer-made pages, which are too easy to say anything about real accuracy. They did show one thing to handle in the app: Tesseract adds invisible joiners (U+200C) after some words. These would break search and copying, so the app must remove them.
