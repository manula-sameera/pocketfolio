# PocketFolio

A lightweight PDF reader, scanner and editor with English and Sinhala support. Documents stay on the device.

**Status:** phase 1 is built and was tried on a phone by Manula. The app can open, read and search PDFs, scan paper into a PDF, highlight, draw and add notes, and reorder, rotate, merge and split pages. The Sinhala PDF writing prototype has passed. Reading text from scans, in English and Sinhala, is being tested. New text, covering and replacing text, signing and filling in forms are built (phase 3), and so is exporting to Word, Excel, images, HTML and Markdown (phase 4). Both still need testing on phones. Files to install are under [Releases](https://github.com/manula-sameera/pocketfolio/releases), and the app offers newer versions by itself.

PocketFolio is built with Flutter. Android is released first, then Windows, then a web version.

## Documentation

| Document | What it covers |
| --- | --- |
| [Plan](docs/plan.md) | Scope, phases, tests that decide when a phase is done, and risks |
| [Decisions](docs/decisions.md) | What was decided, when and why |
| [Architecture](docs/architecture.md) | How the parts fit together on each platform |
| [UI design](docs/design.md) | Design link, screens and style |
| [Reading text](docs/reading-text.md) | How the app reads scans and makes PDFs searchable |
| [Editing](docs/editing.md) | New text, covering old text, signatures and forms |
| [Exporting](docs/export.md) | Word, Excel and other files: how they are made, how close they are and their limits |
| [Releases](docs/releases.md) | Versions, signing, the Windows installer and how the app updates itself |
| [OCR](docs/ocr.md) | Model options, test method and results |
| [Sinhala text in PDFs](docs/sinhala-pdf.md) | How Sinhala is written so that it displays, copies and searches correctly |
| [Third-party components](docs/third-party.md) | Licence of every library, model, font and data set |

## Build

Use Flutter 3.50.4.

```
flutter pub get
flutter test
flutter build apk --release --split-per-abi
flutter build windows --release
```

GitHub Actions also builds both on every code change. The files are under "Artifacts" on each run. Merging into `main` publishes a release.

## Licence

[MIT](LICENSE). Bundled and downloaded components keep their own licences.
