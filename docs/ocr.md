# OCR

No ready-made model is both small and accurate for Sinhala. The likely result is a small default model that we train ourselves, plus a large optional one for stronger devices.

## Candidates

Character error rates are published figures, not our own measurements.

| Model | Size | Sinhala character error | Licence | Role |
| --- | --- | --- | --- | --- |
| Tesseract 5, `sin` | [About 1.6 MB](https://archlinux.org/packages/extra/any/tesseract-data-sin/) | [10.69%](https://arxiv.org/abs/2606.29378) on real legal pages | Apache 2.0 | Baseline, and can be trained further |
| [LightOnOCR-2-1B, Sinhala version](https://huggingface.co/avishadilhara/sinhala-lightonocr-2-1b-Qlora) | About 1 billion parameters | [1.05%](https://arxiv.org/abs/2606.29378) on the same pages | Apache 2.0 | Optional high-accuracy download, mainly for Windows. Also a helper for labelling training pages |
| [Sinhala TrOCR](https://huggingface.co/kaan84/sinhala-print-trocr) | 0.3 billion parameters | 16.9% on synthetic lines | Apache 2.0 | Not planned: larger and less accurate than Tesseract |
| Surya | About 689 million parameters | [8.84%](https://arxiv.org/abs/2606.29378) on the same pages | [Weights restrict commercial use](https://raw.githubusercontent.com/datalab-to/surya/HEAD/README.md) | Not planned |
| PaddleOCR PP-OCRv5 | Not checked | [Sinhala is not listed](https://www.paddleocr.ai/latest/en/version3.x/algorithm/PP-OCRv5/PP-OCRv5_multi_languages.html) | To check | Possible base for a small model trained by us |
| Google ML Kit | Not checked | [Sinhala is not listed](https://developers.google.com/ml-kit/vision/text-recognition/v2/languages?authuser=8) | Google terms | Not planned |

The 1.05% result covers legal documents only, which is also what that model was trained on. Other kinds of page may do worse.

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

None yet.
