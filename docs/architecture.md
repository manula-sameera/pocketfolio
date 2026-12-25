# Architecture

Proposed on 25 December 2026. The prototypes may change it.

## Layers

| Layer | Contents | Shared between platforms |
| --- | --- | --- |
| Interface | Flutter screens, responsive layout, translation files | Yes |
| App logic (Dart) | Open documents, undo history, downloads, export jobs | Yes |
| Engine interface (Dart) | One set of functions for PDF, shaping, OCR and image cleanup | Yes |
| Engines | PDFium, HarfBuzz, Tesseract or ONNX Runtime | Same source, built per platform |

The interface never calls an engine directly, with one exception: the reader uses pdfrx's viewer widget, which already works on every platform. This matters for the web: Android and Windows call native code through Dart FFI, but the web needs a WebAssembly build of the same code.

## Code

| Folder | Contents |
| --- | --- |
| `lib/library/` | The list of recent files, saved as `library.json` in the app's own folder, and its screen |
| `lib/scan/` | The scan in progress, the live camera, the large preview and the corner editor. `steady_page.dart` decides when to take a photo |
| `lib/reader/` | Viewer, search, page thumbnails and password prompt |
| `lib/ocr/` | Reads text from pages, shows it for correction and saves it. See [reading-text.md](reading-text.md) |
| `lib/downloads/` | The list of optional files, the downloader and its screen. This and `lib/updates/` are the only parts that use the internet |
| `lib/updates/` | Looks for a newer release, downloads it and starts its installation. See [releases.md](releases.md) |
| `native/ocr/` | Builds Tesseract and Leptonica for all platforms |
| `native/text/` | Builds HarfBuzz for all platforms, with three functions for shaping text |
| `lib/edit/` | The screens for new text, covering old text and signing. See [editing.md](editing.md) |
| `lib/forms/` | The screen for filling in a form |
| `lib/pages/` | The page editor: reorder, turn, remove, add and split off pages |
| `lib/markup/` | The marking screen: highlights, drawings and notes. Nothing is written until the user saves |
| `lib/export/` | Makes Word, Excel, HTML, Markdown, image and PDF files, and the screen for it. See [export.md](export.md) |
| `lib/widgets/` | Dialogs used by more than one screen |
| `lib/settings/` | Theme choice and settings screen |
| `lib/engine/` | Reads a PDF's page count and first page for the library. Writes changed page lists to a new PDF. Reads, adds and removes marks. Adds invisible text. Writes new text, covers and signatures, and fills in forms. Reads the text, shapes and pictures of a page for exporting. `text/` shapes text and builds the fonts for it. Decodes photos, cleans up scanned pages and writes them to a PDF |
| `lib/l10n/` | Interface text |

## Components

| Need | Choice | Notes |
| --- | --- | --- |
| Viewing | pdfrx | Android, iOS, Windows, macOS, Linux and web |
| Page changes, annotations, forms, new text | PDFium called directly | pdfrx's page does not list these features |
| Sinhala shaping | HarfBuzz | PDFium does not shape text, and [its developers point to HarfBuzz](https://groups.google.com/g/pdfium/c/pwtg4PBZekU) |
| New Sinhala text | PDFium [custom font map](https://pdfium.googlesource.com/pdfium/+/refs/heads/chromium/6277%5E%21), with one glyph per letter cluster | In the app. See [sinhala-pdf.md](sinhala-pdf.md) |
| Page edge detection and cleanup | Own Dart code in `lib/engine/page_finder.dart` and `page_image.dart` | Finds the four straight lines that best frame a sheet, and says whether it is certain. When it is wrong or finds none, the user drags the corners. Google's scanner needs Google Play services, so it cannot serve Windows or web |
| Camera on Android | `ScanCamera.kt`, on CameraX | Shows the live view, sends small brightness-only frames to Dart one at a time, and takes full-size photos. All three have the same 4:3 shape, so edges seen in a frame fit the photo |
| OCR | See [ocr.md](ocr.md) | |

## Responsive layout

| Window width | Layout |
| --- | --- |
| Under 600 | Bottom navigation. Tools open as a bottom sheet |
| 600 to 1023 | Navigation rail. Page thumbnails can be shown beside the document |
| 1024 and up | Side navigation, thumbnails, document and tool panel together. Keyboard and mouse supported |

Widths are in logical pixels. The layout follows the window, not the device type, so a resized desktop window or a split screen also works.

## Languages

Interface text is stored in Flutter's ARB translation files, with English as the source. Layouts must allow longer text and right-to-left languages. To add a language, add one file.

## Downloads

`lib/downloads/catalog.dart` gives each optional file's name, size, address and SHA-256 value. The files are on the `downloads` branch of this repository, and the address names a fixed commit. Versions and licences are in [third-party.md](third-party.md). The app keeps a file only if its size and SHA-256 value match. A file that the user already has can be added without the internet. No document data is sent.
