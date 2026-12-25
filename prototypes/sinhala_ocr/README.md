# Sinhala OCR prototype

Measures how accurately OCR engines read real printed Sinhala pages. The candidates and results are in [docs/ocr.md](../../docs/ocr.md).

This is test code and is not part of the app. Pages and outputs go to `work/`, which Git ignores.

## Set up

```
apt-get install tesseract-ocr tesseract-ocr-sin tesseract-ocr-script-sinh
pip install -r requirements.txt
python3 -m unittest
```

Downloading the pages needs access to `huggingface.co` and its download hosts.

## Run

1. Choose the pages. Use only the **test** split of each data set, and replace the paths with the downloaded files.

   ```
   python3 prepare.py ACTS_TEST_FILES --name acts --group year --count 25
   python3 prepare.py BOOKS_TEST_FILES --name books --group SOURCE_COLUMN --exclude ACTS_GROUP OPUS_GROUP --count 25
   ```

   The books set also contains Acts pages, which would repeat the first set, and pages transcribed by an AI model and not checked by a person. Leave out both. Its column and group names have not been checked yet.

2. Read them.

   ```
   python3 run_tesseract.py --kind scan --out work/runs/sin-scan
   python3 run_tesseract.py --kind scan --lang Sinhala --out work/runs/script-scan
   ```

   Repeat with `--kind scan_clean`, `photo` and `photo_clean`.

3. Score them.

   ```
   python3 score.py work/runs/*
   ```

To test another engine, write one `<page id>.txt` for each page into a run folder and score that folder.

## How errors are counted

- Character error is the number of wrong, missing and extra characters divided by the length of the correct text, over all pages together.
- Text is compared in Unicode NFC form. Runs of spaces and line breaks count as one space.
- Joiners (U+200C and U+200D) are ignored by default. `--keep-joiners` counts them.
- The 95% interval comes from resampling whole pages.

`photo` pages are scans that were tilted, shaded, blurred and compressed by `images.py`. They are simulated, so a test on real phone photographs is still needed.
