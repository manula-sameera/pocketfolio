#include "pocketfolio_ocr.h"

#include <tesseract/baseapi.h>
#include <tesseract/ocrclass.h>
#include <tesseract/resultiterator.h>

#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <memory>
#include <string>
#include <vector>

namespace {

struct Watch {
  volatile int32_t* progress;
  volatile int32_t* cancel;
};

bool cancelled(void* data, int) { return *static_cast<Watch*>(data)->cancel != 0; }

// Tesseract's own reader fails on Windows when a folder name has letters outside the system's code page.
bool read_file(const char* name, std::vector<char>* data) {
  std::ifstream file(std::filesystem::u8path(name), std::ios::binary);
  if (!file) return false;
  data->assign(std::istreambuf_iterator<char>(file), std::istreambuf_iterator<char>());
  return !data->empty();
}

}  // namespace

PF_OCR_API void* pf_ocr_open(const char* folder, const char* languages) {
  auto engine = std::make_unique<tesseract::TessBaseAPI>();
  if (engine->Init(folder, 0, languages, tesseract::OEM_LSTM_ONLY, nullptr, 0, nullptr, nullptr, false, read_file) != 0) {
    return nullptr;
  }
  // Messages about single pages would only fill the phone's log.
#if defined(_WIN32)
  engine->SetVariable("debug_file", "nul");
#else
  engine->SetVariable("debug_file", "/dev/null");
#endif
  // Rows with many dots are thrown away as dirt. Small Sinhala signs count as dots, so real lines were lost with the
  // default of 2. Before version 5.4, Tesseract used 6 here.
  engine->SetVariable("textord_noise_normratio", "6");
  return engine.release();
}

PF_OCR_API char* pf_ocr_read(void* handle, const uint8_t* pixels, int32_t width, int32_t height, int32_t dots_per_inch,
                             int32_t layout, volatile int32_t* progress, volatile int32_t* cancel) {
  auto* engine = static_cast<tesseract::TessBaseAPI*>(handle);
  engine->SetPageSegMode(static_cast<tesseract::PageSegMode>(layout));
  engine->SetImage(pixels, width, height, 1, width);
  engine->SetSourceResolution(dots_per_inch);

  Watch watch{progress, cancel};
  tesseract::ETEXT_DESC monitor;
  monitor.cancel = cancelled;
  monitor.cancel_this = &watch;
  monitor.progress_callback2 = [](tesseract::ETEXT_DESC* state, int, int, int, int) {
    *static_cast<Watch*>(state->cancel_this)->progress = state->progress;
    return false;
  };
  const bool failed = engine->Recognize(&monitor) != 0 || *cancel != 0;

  std::string lines;
  std::unique_ptr<tesseract::ResultIterator> word(failed ? nullptr : engine->GetIterator());
  int block = -1, paragraph = -1, line = -1;
  if (word && !word->Empty(tesseract::RIL_WORD)) {
    do {
      if (word->IsAtBeginningOf(tesseract::RIL_BLOCK)) block++;
      if (word->IsAtBeginningOf(tesseract::RIL_PARA)) paragraph++;
      if (word->IsAtBeginningOf(tesseract::RIL_TEXTLINE)) line++;
      int left, top, right, bottom;
      std::unique_ptr<char[]> text(word->GetUTF8Text(tesseract::RIL_WORD));
      if (!text || !word->BoundingBox(tesseract::RIL_WORD, &left, &top, &right, &bottom)) continue;
      for (int value : {block, paragraph, line, left, top, right, bottom,
                        static_cast<int>(word->Confidence(tesseract::RIL_WORD))}) {
        lines += std::to_string(value) + '\t';
      }
      lines += text.get();
      lines += '\n';
    } while (word->Next(tesseract::RIL_WORD));
  }
  // Frees the page, but keeps the languages loaded for the next one.
  engine->Clear();
  if (failed) return nullptr;
  auto* result = static_cast<char*>(std::malloc(lines.size() + 1));
  if (result) std::memcpy(result, lines.c_str(), lines.size() + 1);
  return result;
}

PF_OCR_API void pf_ocr_free_text(char* text) { std::free(text); }

PF_OCR_API void pf_ocr_close(void* engine) { delete static_cast<tesseract::TessBaseAPI*>(engine); }
