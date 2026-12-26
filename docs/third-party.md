# Third-party components

Components marked "In the app" are included. Some others are used in the prototypes. "To confirm" means that the licence file has not been checked at a fixed version.

| Component | Use | Licence | Status |
| --- | --- | --- | --- |
| Flutter | Interface | BSD 3-Clause | To confirm |
| [pdfrx](https://pub.dev/packages/pdfrx) 3.8.2 | Viewing and page changes | MIT | In the app. Licence file checked |
| PDFium build 8216, from [pypdfium2](https://pypi.org/project/pypdfium2/) 5.16.0 | PDF engine | BSD 3-Clause, with parts under other licences | Licence files checked for the prototype. The app will use the build that pdfrx installs, to confirm |
| [HarfBuzz](https://github.com/harfbuzz/harfbuzz/blob/14.4.0/COPYING) 14.4.0 | Text shaping | Old MIT | In the app, built from source, with its licence. Licence file checked |
| [harfbuzz_ffi](https://pub.dev/packages/harfbuzz_ffi) 0.5.1 | Calling HarfBuzz in the prototype | MIT | Not in the app. Licence file checked |
| [ffi](https://pub.dev/packages/ffi) 2.2.0 | Memory helpers for native calls | BSD 3-Clause | Licence file checked |
| [pdfium_dart](https://pub.dev/packages/pdfium_dart) 0.4.5 | Calling PDFium from Dart | MIT | In the app, already part of pdfrx. Licence file checked |
| [image_picker](https://pub.dev/packages/image_picker) 1.2.4 | Choosing photos | BSD 3-Clause and Apache 2.0 | In the app. Licence file checked |
| [CameraX](https://developer.android.com/jetpack/androidx/releases/camera) 1.6.2 (camera2, lifecycle, view) | The camera on Android | Apache 2.0 | In the app, with its licence. The [project's licence file](https://github.com/androidx/androidx/blob/androidx-main/LICENSE.txt) is checked. Each part's own package file for 1.6.2 also names Apache 2.0, as printed by the Android build |
| [libyuv](https://chromium.googlesource.com/libyuv/libyuv/), inside CameraX's core part | Picture conversion | BSD 3-Clause | In the app, with its licence. Licence text taken from a [GitHub copy](https://github.com/lemenkov/libyuv/blob/main/LICENSE) of the project |
| [image](https://pub.dev/packages/image) 4.14.0 | Writing JPEG files | MIT | In the app. Licence file checked |
| [archive](https://pub.dev/packages/archive) 4.8.0 | Writing Word, Excel and zip files | MIT | In the app. Licence file checked |
| [Tesseract](https://github.com/tesseract-ocr/tesseract/tree/5.5.6) 5.5.6 | Reading text | Apache 2.0 | In the app, with its licence. Licence file checked |
| Tesseract's empty font, `tessdata/pdf.ttf` in the same version | Invisible text in PDFs | Apache 2.0 | In the app as `assets/fonts/Invisible.ttf`. Covered by the same licence file |
| [Leptonica](https://github.com/DanBloomberg/leptonica/tree/1.87.0) 1.87.0 | Picture handling inside Tesseract | BSD 2-Clause | In the app, with its licence. Licence file checked |
| [Tesseract language files](https://github.com/tesseract-ocr/tessdata_fast/tree/87416418657359cb625c412a48b6e1d6d41c29bd), `eng` and `sin`, commit 8741641 | Optional downloads | Apache 2.0 | Not in the app. Unchanged copies with the licence are on the `downloads` branch. Licence file checked |
| [crypto](https://pub.dev/packages/crypto) 3.0.8 | Checking downloaded files | BSD 3-Clause | In the app. Licence file checked |
| [Inno Setup](https://jrsoftware.org/isinfo.php) 6.7.1, from the GitHub Actions Windows image | Windows installer | [Inno Setup License](https://jrsoftware.org/files/is/license.txt) | Its setup program is part of the installer. Licence file of the project's main branch checked. It allows any use and asks that its notices stay |
| Microsoft Visual C++ runtime, from the GitHub Actions Windows image | Needed by the Windows app | Microsoft Visual Studio terms | Beside the Windows app. Unchanged files that Microsoft [lists as redistributable](https://learn.microsoft.com/en-us/visualstudio/releases/2022/redistribution). To confirm |
| [Tesseract data](https://github.com/tesseract-ocr/tessdata_best) | OCR model | Apache 2.0 | Licence file checked |
| [flutter_onnxruntime](https://pub.dev/packages/flutter_onnxruntime) | Running OCR models | MIT | Seen on its package page |
| [LightOnOCR-2-1B Sinhala](https://huggingface.co/avishadilhara/sinhala-lightonocr-2-1b-Qlora) | Optional OCR model | Apache 2.0 | Seen on its model page. Base model to confirm |
| [Hanken Grotesk](https://github.com/google/fonts/tree/main/ofl/hankengrotesk) | Interface font | OFL 1.1 | In the app, with its licence. Licence file checked |
| [file_picker](https://pub.dev/packages/file_picker) 13.6.3 | Choosing a file | MIT | In the app. Licence file checked |
| [shared_preferences](https://pub.dev/packages/shared_preferences) 2.5.6, [path_provider](https://pub.dev/packages/path_provider) 2.1.7, [material_ui](https://pub.dev/packages/material_ui) 1.14.0 | Settings, app folders, interface parts | BSD 3-Clause | In the app. Licence files checked |
| [url_launcher](https://pub.dev/packages/url_launcher) 6.3.3 | Opening links in the browser | BSD 3-Clause | In the app, already part of pdfrx. Licence files checked |
| [intl](https://pub.dev/packages/intl) 0.20.3, [path](https://pub.dev/packages/path) 1.9.1 | Dates and translations, file paths | BSD 3-Clause | In the app. Licence files checked |
| [Noto Sans Sinhala](https://github.com/notofonts/sinhala) 3.000 | Font for new text, regular and bold | OFL 1.1 | In the app, with its licence. Licence file checked. The files are the ["full" versions](https://github.com/notofonts/notofonts.github.io/tree/1409e184a48efb0d93ce4513f9ae5b4e07716afd/fonts/NotoSansSinhala/full/ttf) without hinting, made with the command below |
| [pandukabhaya](https://pypi.org/project/pandukabhaya/) | FM Abhaya font mapping | MIT | Seen on its package page |
| [nkpdfsign](https://pub.dev/packages/nkpdfsign) | Certificate signing, possible | MIT | Seen on its package page |
| [sinhala-ocr-lk-acts-1010](https://huggingface.co/datasets/avishadilhara/sinhala-ocr-lk-acts-1010) | OCR tests and training | CC BY 4.0 | Needs credit |
| [sinhala-pali-ocr](https://huggingface.co/datasets/pathnirvana/sinhala-pali-ocr) | OCR tests | CC BY 4.0 | Seen on its data set page. Needs credit |
| [LightOnOCR for old Sinhala and Pali print](https://huggingface.co/pathnirvana/sinhala-pali-ocr-lightonocr-1b) | OCR tests | Apache 2.0 | Seen on its model page. Not planned for the app |

The font files for new text were made with fontTools, for each weight:

```
python3 -m fontTools.subset NotoSansSinhala-Regular.ttf --unicodes='*' --no-hinting --layout-features='*' \
  --notdef-outline --name-IDs='*' --output-file=assets/fonts/NotoSansSinhala-Regular.ttf
```

2,296 combinations of Sinhala letters and signs have the same shape and place before and after.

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
| [llama.cpp](https://github.com/ggml-org/llama.cpp), commit 237d044 | Runs the large models | MIT | Licence file checked |
| PyTorch 2.16.0 | Runs the large models | BSD 3-Clause and others | Seen in its package details |
| torchvision 0.29.2 | Picture input for the large models | BSD | Seen in its package details |
| [sinhala-pali-ocr-lines](https://huggingface.co/datasets/pathnirvana/sinhala-pali-ocr-lines) | Training lines for the small model | CC BY 4.0 | Seen on its page. Some of its books are printed with "Non-commercial distribution" and are left out, see [ocr.md](ocr.md#rights-to-the-training-data) |
| ONNX 1.24.0 | Converts the small model | Apache 2.0 | Seen in its package details |
| ONNX Runtime 1.32.0, ONNX Script 0.7.2, onnxconverter-common 1.16.0 | Convert and check the small model | MIT | Seen in their package details |
| Transformers 5.27.1, PEFT 0.22.0 | Load the large models | Apache 2.0 | Seen in their package details |
| Pillow 13.0.0, with Raqm 0.11.0, HarfBuzz 14.5.0 and FriBidi 1.0.13 in its package | Opens pictures and draws training lines | MIT-CMU. FriBidi is LGPL 2.1, and the others are MIT | Pillow seen in its package details, the others to confirm |
| Abhaya Libre, Noto Serif Sinhala, Noto Sans Sinhala, Yaldevi, Gemunu Libre and Maname from [google/fonts](https://github.com/google/fonts/tree/ba5b6e57f9ba58c967fbe54dafb5eaa12fcc77c9/ofl), commit ba5b6e5 | Drawn training lines for the small model. The fonts are not in the model | OFL 1.1 | Licence files checked |
| Liberation fonts 2.1.5, Ubuntu package | English letters in the drawn training lines | OFL 1.1 | Licence file checked |

## Development tools

These run checks only and are never shipped.

| Component | Use | Licence | Status |
| --- | --- | --- | --- |
| [lints](https://pub.dev/packages/lints) 6.1.0, [test](https://pub.dev/packages/test) 1.34.0 | Dart checks | BSD 3-Clause | Licence files checked |
| [ReportLab](https://pypi.org/project/reportlab/) 5.0.1 | Made `test/data/form.pdf` and `test/data/report.pdf`, which are our own | BSD 3-Clause | Licence file checked. Not included in the repository |
| [xml](https://pub.dev/packages/xml) 7.2.0 | Checks exported files in the tests | MIT | Licence file checked |
| [pdf.js](https://www.npmjs.com/package/pdfjs-dist) 6.5.438 | Viewer check | Apache 2.0 | Licence file checked |
| [Playwright](https://www.npmjs.com/package/playwright) 1.63.0 | Runs Chromium for the viewer check | Apache 2.0 | Licence file checked |
| Poppler 24.02 | Viewer check, run as a separate program | GPL | To confirm. Not included in the repository |
