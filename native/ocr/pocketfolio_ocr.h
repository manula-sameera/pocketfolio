// The interface between the app and Tesseract. lib/ocr/tesseract.dart calls it.
#pragma once

#include <stdint.h>

#if defined(_WIN32)
#define PF_OCR_API extern "C" __declspec(dllexport)
#else
#define PF_OCR_API extern "C" __attribute__((visibility("default")))
#endif

// Loads the language files `<name>.traineddata` in [folder]. [languages] looks like "sin+eng".
// Returns null if a file is missing or damaged.
PF_OCR_API void* pf_ocr_open(const char* folder, const char* languages);

// Reads a page of 8-bit grey pixels, which has no gaps between its rows.
//
// [layout] is one of Tesseract's page segmentation modes. The engine adds its progress to [progress], from 0 to 100, and
// stops when [cancel] is not 0. Both may be read or changed from another thread.
//
// Returns one line of text for each word, or null if it failed or was cancelled:
//   block <tab> paragraph <tab> line <tab> left <tab> top <tab> right <tab> bottom <tab> certainty <tab> word
PF_OCR_API char* pf_ocr_read(void* engine, const uint8_t* pixels, int32_t width, int32_t height, int32_t dots_per_inch,
                             int32_t layout, volatile int32_t* progress, volatile int32_t* cancel);

PF_OCR_API void pf_ocr_free_text(char* text);
PF_OCR_API void pf_ocr_close(void* engine);
