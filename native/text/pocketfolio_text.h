// The interface between the app and HarfBuzz. lib/engine/text/shaper.dart calls it.
#pragma once

#include <stdint.h>

#if defined(_WIN32)
#define PF_TEXT_API extern "C" __declspec(dllexport)
#else
#define PF_TEXT_API extern "C" __attribute__((visibility("default")))
#endif

// One glyph, in the order in which it is drawn. Distances are in font units.
struct pf_glyph {
  // Where the letters of this glyph start in the text. Glyphs that belong together have the same start.
  int32_t start;
  // 0 if the font has no such letter.
  int32_t glyph;
  int32_t dx, dy;
  int32_t advance;
};

// Copies the font file. Returns null if there is no memory left.
PF_TEXT_API void* pf_font_open(const uint8_t* bytes, int32_t length);

// Shapes a line of UTF-16 text, which may mix scripts. Writes up to [capacity] glyphs, and returns how many there are.
PF_TEXT_API int32_t pf_font_shape(void* font, const uint16_t* text, int32_t length, pf_glyph* glyphs, int32_t capacity);

PF_TEXT_API void pf_font_close(void* font);
