# Sinhala PDF writing prototype

Writes shaped Sinhala text into new and existing PDFs. The method and results are in [docs/sinhala-pdf.md](../../docs/sinhala-pdf.md).

## Run

You need Dart 3.13 or later, a C++ compiler and a PDFium library file. The Python package `pypdfium2` 5.16.0 contains one.

```sh
dart pub get
dart test
dart run bin/make_samples.dart path/to/libpdfium.so
```

The first run compiles HarfBuzz, which takes about a minute. The last command writes `samples/words.pdf` and adds a line to it as `samples/edited.pdf`.

## Check the viewers

You need Node.js 22 and Poppler's command-line tools.

```sh
cd tool && npm install && npx playwright install chromium && cd ..
node tool/check_viewers.mjs
```

It checks copying in Chrome, pdf.js and Poppler, search in pdf.js, and the look of every line. Screenshots go to `build/`. Chrome's find bar was checked separately and is not part of the script.
