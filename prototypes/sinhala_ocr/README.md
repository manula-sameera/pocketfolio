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
   python3 prepare.py BOOKS_TEST_FILES --name books --group stratum --count 25 \
     --exclude acts bjt-pali lib-1870s lib-1890s lib-1910s lib-1920s lib-1950s lib-1960s
   ```

   The exclusions leave out Acts pages, which would repeat the first set, Pali pages, and pages transcribed by an AI model and not checked by a person.

2. Read them with Tesseract. Page setting 4 gave the best result.

   ```
   python3 run_tesseract.py --kind scan --psm 4 --out work/runs/psm4-scan
   ```

   Repeat with `--kind scan_clean`, `photo` and `photo_clean`.

3. Score them.

   ```
   python3 score.py work/runs/*
   ```

To test another engine, write one `<page id>.txt` for each page into a run folder and score that folder.

## Large models

The two LightOnOCR models are read in two steps, because this was the fastest way without a graphics card. PyTorch turns each picture into model input, and llama.cpp writes the text. Tesseract's text is offered as a draft, and the model keeps only what it would have written itself.

1. Install `requirements-large.txt`. Download the model folder. The Acts model is an adapter, so it also needs its base model, `lightonai/LightOnOCR-2-1B`.
2. Build [llama.cpp](https://github.com/ggml-org/llama.cpp), and convert the model with its `convert_hf_to_gguf.py --outtype q8_0`. Merge the adapter into the base model before converting the Acts model.
3. Compile the second step, with `LLAMA` as the llama.cpp folder and `BUILD` as its build folder.

   ```
   g++ -O3 -march=native -std=c++17 lightonocr_decode.cpp -I$LLAMA/include -I$LLAMA/ggml/include \
     -L$BUILD/bin -lllama -lggml -lggml-base -Wl,-rpath,$BUILD/bin -o work/lightonocr_decode
   ```

4. Read the pages. The number is the repetition penalty.

   ```
   python3 lightonocr_encode.py --model MODEL --drafts work/runs/psm4-scan --out work/input/books-scan
   mkdir -p work/runs/lighton-books-scan
   work/lightonocr_decode MODEL.gguf work/runs/lighton-books-scan 1.0 work/input/books-scan/*.f32
   ```

   Add `--adapter ADAPTER` for the Acts model.

## Our own small model

`small_model/` trains a line reader and tests it. Tesseract finds the lines on each page.

1. Install `requirements-small.txt`. Download `lines.jsonl` and the image archives of the main set of [sinhala-pali-ocr-lines](https://huggingface.co/datasets/pathnirvana/sinhala-pali-ocr-lines) into one folder, and the **training** files of the Acts set.
2. Cut and pack the lines, then train. Both need no graphics card.

   ```
   python3 small_model/lines.py --lines LINES_FOLDER --acts ACTS_TRAINING_FILES
   python3 small_model/drawn_lines.py --fonts GOOGLE_FONTS/ofl --latin LIBERATION_FONTS/*.ttf --count 40000
   python3 small_model/train.py --minutes 120
   ```

   `drawn_lines.py` adds lines drawn in modern fonts, with English words, codes and wrong spellings. The scanned lines have almost none of these. Training stops at the time limit. If it is interrupted, the same command continues it.

3. Read the test pages and score them as above. Use `scan_clean` or `photo_clean`.

   ```
   python3 small_model/read.py --kind scan_clean --out work/runs/own-scan_clean
   ```

4. Convert the model for the app with `python3 small_model/export.py`.

## How errors are counted

- Character error is the number of wrong, missing and extra characters divided by the length of the correct text, over all pages together.
- Text is compared in Unicode NFC form. Runs of spaces and line breaks count as one space.
- Bold marks, raised digits and curly quotation marks count as their plain form.
- Running headers and page numbers are left out, because only some reference texts include them. `--whole-page` counts them.
- A page has lost lines if fewer than half of the characters of any line were found. This shows skipped paragraphs, which an average can hide.
- `corrections.json` removes one passage that was in a reference text but not on its page.
- Joiners (U+200C and U+200D) are ignored by default. `--keep-joiners` counts them.
- The 95% interval comes from resampling whole pages.

`photo` pages are scans that were tilted, shaded, blurred and compressed by `images.py`. They are simulated, so a test on real phone photographs is still needed.
