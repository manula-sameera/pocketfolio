# Third-party components

Nothing is included in the app yet. "To confirm" means that the licence file has not been checked at a fixed version.

| Component | Use | Licence | Status |
| --- | --- | --- | --- |
| Flutter | Interface | BSD 3-Clause | To confirm |
| [pdfrx](https://pub.dev/packages/pdfrx) | Viewing and page changes | MIT | Seen on its package page |
| PDFium | PDF engine | BSD and Apache 2.0 | To confirm |
| HarfBuzz | Text shaping | MIT-style | To confirm |
| OpenCV | Image cleanup | Apache 2.0 | To confirm |
| [Tesseract4Android](https://github.com/adaptech-cz/Tesseract4Android) | OCR on Android | Apache 2.0 | Seen on a fork's page |
| [Tesseract data](https://github.com/tesseract-ocr/tessdata_best) | OCR model | Apache 2.0 | Licence file checked |
| [flutter_onnxruntime](https://pub.dev/packages/flutter_onnxruntime) | Running OCR models | MIT | Seen on its package page |
| [LightOnOCR-2-1B Sinhala](https://huggingface.co/avishadilhara/sinhala-lightonocr-2-1b-Qlora) | Optional OCR model | Apache 2.0 | Seen on its model page. Base model to confirm |
| Hanken Grotesk | Interface font | OFL 1.1 | To confirm |
| [Noto Sans Sinhala](https://fontsource.org/fonts/noto-sans-sinhala/about) | Font for new text | OFL 1.1 | Seen on its font page |
| [pandukabhaya](https://pypi.org/project/pandukabhaya/) | FM Abhaya font mapping | MIT | Seen on its package page |
| [nkpdfsign](https://pub.dev/packages/nkpdfsign) | Certificate signing, possible | MIT | Seen on its package page |
| [sinhala-ocr-lk-acts-1010](https://huggingface.co/datasets/avishadilhara/sinhala-ocr-lk-acts-1010) | OCR tests and training | CC BY 4.0 | Needs credit |
| [sinhala-pali-ocr](https://huggingface.co/datasets/pathnirvana/sinhala-pali-ocr) | OCR tests | CC BY 4.0 | Seen on its data set page. Needs credit |

## Test tools

Used only by the prototypes and not shipped with the app.

| Component | Use | Licence | Status |
| --- | --- | --- | --- |
| Tesseract 5.3.4, Ubuntu package | OCR test | Apache 2.0 | To confirm |
| Tesseract `sin` and `script/Sinhala` data, Ubuntu packages | OCR models under test | Apache 2.0 | `sin` checked in its package's copyright file. `script/Sinhala` to confirm |
| NumPy 2.5.3 | Image arrays | BSD 3-Clause and others | Seen in its package details |
| opencv-python-headless 5.1.0.95 | Image cleanup | Apache 2.0 | Seen in its package details |
| pyarrow 27.0.0 | Reading data sets | Apache 2.0 | Seen in its package details |
| RapidFuzz 4.0.1 | Counting errors | MIT | Seen in its package details |
