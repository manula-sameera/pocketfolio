# Plan

Updated 25 December 2026.

PocketFolio opens, scans, edits and converts PDFs on the device, in English and Sinhala. The order of work is: UI design, three prototypes, then the app in phases. The first public release is phase 2, on Android.

## Scope

| Topic | Plan |
| --- | --- |
| Platforms | Android first, then Windows, then web. iOS stays possible |
| Oldest Android | Android 8 (API 26). It can be raised if a feature needs it |
| Screen sizes | One responsive interface for phones, tablets and desktop windows |
| Internet | Used only for optional downloads. Every feature works offline once its files are downloaded, and documents are never uploaded |
| App size | Small base app. OCR models and other large files are optional downloads from GitHub |
| OCR | Printed English and Sinhala, from scans and photographs. Handwriting is out of scope |
| DOCX and XLSX | Exports look like the PDF, not only its text |
| Signing | Drawn signature first, certificate signature later |
| Menu language | English now. Another language can be added with a translation file and no code change |
| Licence | MIT |

## Windows and web

**Windows is practical from the start.** Flutter, [pdfrx](https://pub.dev/packages/pdfrx) and [ONNX Runtime](https://pub.dev/packages/flutter_onnxruntime) all support it, and the native code is the same as on Android. A Windows build is kept working from phase 1 and released after Android.

**Web is possible, with limits.** The same two libraries support it, but custom native code must be compiled again to WebAssembly.

| Area | Expected on the web |
| --- | --- |
| View, search, page changes, annotations | Yes |
| Scan from an image or camera | Yes, with the browser's permission |
| OCR | Yes with small models. Large models will be slow or will not fit in memory |
| Very large PDFs | Limited by browser memory |
| Certificate signing | Needs separate checks, because browsers do not expose the system's certificates |
| Model downloads from GitHub | To be tested. Sources disagree on whether browsers may fetch GitHub release files directly |

The web version therefore starts after the first Android release, with viewing and page tools first.

## Before the app

### UI design

The main screens are designed for phone, tablet and desktop, then reviewed by Manula. App screens are built only after that review.

### Prototype 1: Sinhala OCR

Status: measured on 25 December 2026 on 50 real pages. Tesseract had 6.4% character error overall and 2.3% on Acts printed from 2000 on. A small model of our own has 1.3%. See [the results](ocr.md#results).

Compare the models in [ocr.md](ocr.md) on real pages. The result decides which models are offered as downloads.

### Prototype 2: Sinhala text in PDFs

Status: passed on 25 December 2026 in Chrome, Firefox and Adobe Acrobat. See [sinhala-pdf.md](sinhala-pdf.md).

1. Shape "ශ්‍රී ලංකා" and 20 harder words with HarfBuzz.
2. Write them to a PDF with an embedded font and a Unicode map. If copying fails, add the original text as a hidden replacement (ActualText).
3. Open the file in Adobe Acrobat Reader and Chrome.
4. Pass only if each word looks right, copies back exactly and is found by search in both.

### Prototype 3: exact-layout DOCX

Convert 10 sample PDFs and compare each page with the original. This shows early how close the export can get.

## Phases

| Phase | Included | Done when |
| --- | --- | --- |
| 1. View and scan | Open, search, scan by camera or image, reorder, rotate, merge, split, highlight, notes, drawing | A 500-page file opens and scrolls on the weaker test phone without running out of memory. The Windows build runs |
| 2. OCR, first public release | English and Sinhala OCR, searchable PDF, optional downloads, old-font detection | OCR meets the agreed error limit, and Sinhala search works in the saved PDF |
| 3. Add and sign | New text in both languages, cover-and-replace, form filling, drawn signature. Windows release | Edited files look the same in two other viewers |
| 4. Export | Images, HTML, Markdown, DOCX, XLSX | Exports pass the page comparison below, with Sinhala intact |
| 5. Certificate signing and advanced tools | Certificate signatures, redaction, compare, editing existing text | Signatures validate in Adobe Acrobat Reader. Redacted text cannot be recovered from the file |
| Web version | Starts after phase 2, beginning with viewing and page tools | Main tasks work in current Chrome, Edge and Firefox |

Cover-and-replace hides old text but leaves it in the file. The app must say so and must not present it as redaction.

## DOCX and XLSX that look like the PDF

A PDF stores positions of letters and shapes, not paragraphs and tables, so a converter has to rebuild the document. Converters use [two methods](https://www.compdf.com/blog/fixed-layout-vs-reflowable-layout), and PocketFolio will offer both for DOCX.

| Mode | How it works | Result |
| --- | --- | --- |
| Exact layout (default) | Places each text block, image and table at its position on the page | Looks like the PDF. Long edits are harder because text sits in separate boxes |
| Easy to edit | Rebuilds paragraphs, columns, lists and tables | Edits like a normal document. Line and page breaks can move |

For XLSX, detected tables keep their column widths, borders, merged cells, colours and number formats. A spreadsheet is a grid, so free-form pages cannot match exactly.

No converter matches every file. Results also depend on whether the reader's computer has the same fonts. To measure this, each exported page is rendered and compared with the PDF page, using a fixed set of 20 sample files. The pass limit is set after prototype 3.

Status: built. The first comparison used 16 files, with LibreOffice in place of Microsoft Office. Results are in [export.md](export.md). Checks in Microsoft Word and Excel and the pass limit are still open.

The converter will be our own code. [pdf2docx](https://docsearch.algolia.com/mcp/docs/repo/artifexsoftware/pdf2docx) is MIT and useful as a reference, but it is no longer actively maintained and needs PyMuPDF, which is not MIT.

## Small app, optional downloads

- The base app contains the viewer, scanner and page tools.
- OCR models are downloaded when the user first needs them. The app shows the size first and lets the user delete them later.
- Files are published as GitHub release files in the public repository. Each can be [up to 2 GiB](https://michaelaye.github.io/posts/github-releases-as-data-cdn/index.html).
- The app checks every download against a known SHA-256 value, and can resume a broken download.
- Models can also be added from a file, for phones that are never online.
- Size target: a base Android download under 30 MB. This is a target to test in phase 1, not a measured figure.

Downloads work only after the repository, or a separate one for models, is public.

## Certificate signatures

This is planned for phase 5. The first version signs with a certificate file (.p12 or .pfx) and follows PAdES, the standard for PDF signatures. Trusted timestamps and long-term validation come later, because they need an online service.

[nkpdfsign](https://pub.dev/packages/nkpdfsign) (MIT, written in Dart) is a possible starting point. It is new, supports RSA keys only and cannot draw a visible signature yet. A security review is needed before release.

## Test devices

Samsung A30 and M32, on Android 13 and 16. Android 8 to 12 is tested on emulators.

## Google Play rules

- New apps and updates must [target Android 16 (API 36)](https://support.google.com/googleplay/android-developer/answer/11926878?hl=en).
- From 1 February 2027, updates must [support 16 KB memory pages](https://developer.android.com/16kb-page-size). Every native library is checked for this.

## Risks

| Risk | Response |
| --- | --- |
| No small model reads Sinhala well enough | Train a small model on public data. Until then, mark Sinhala OCR as experimental |
| Copied Sinhala text comes out in the wrong order | Test copying and searching in prototype 2, not only appearance |
| Exact-layout export does not match | Measure page by page, publish known limits and offer both modes |
| Old PDFs use non-Unicode Sinhala fonts | Detect the font by name, then convert it or use OCR |
| Large files exhaust memory | Process one page at a time and test on the weaker phone |
| Three platforms slow the work | Android leads. Windows is only kept building until phase 3, and web waits until after phase 2 |
| A licence blocks release | Record every component before it is added |
