#include "pocketfolio_text.h"

#include <hb.h>

namespace {

// Shapes one part of the text that uses a single script.
int32_t shape_part(hb_font_t* font, const uint16_t* text, int32_t length, int32_t start, int32_t end, hb_script_t script,
                   pf_glyph* glyphs, int32_t capacity, int32_t count) {
  hb_buffer_t* buffer = hb_buffer_create();
  hb_buffer_add_utf16(buffer, text, length, start, end - start);
  hb_buffer_set_script(buffer, script);
  hb_buffer_guess_segment_properties(buffer);
  hb_shape(font, buffer, nullptr, 0);
  unsigned int added = 0;
  const hb_glyph_info_t* infos = hb_buffer_get_glyph_infos(buffer, &added);
  const hb_glyph_position_t* positions = hb_buffer_get_glyph_positions(buffer, &added);
  for (unsigned int i = 0; i < added; i++, count++) {
    if (count >= capacity) continue;
    glyphs[count] = {static_cast<int32_t>(infos[i].cluster), static_cast<int32_t>(infos[i].codepoint),
                     positions[i].x_offset, positions[i].y_offset, positions[i].x_advance};
  }
  hb_buffer_destroy(buffer);
  return count;
}

}  // namespace

PF_TEXT_API void* pf_font_open(const uint8_t* bytes, int32_t length) {
  hb_blob_t* blob =
      hb_blob_create(reinterpret_cast<const char*>(bytes), length, HB_MEMORY_MODE_DUPLICATE, nullptr, nullptr);
  hb_face_t* face = hb_face_create(blob, 0);
  hb_font_t* font = hb_font_create(face);
  hb_face_destroy(face);
  hb_blob_destroy(blob);
  return font == hb_font_get_empty() ? nullptr : font;
}

// HarfBuzz applies the rules of one script to a whole buffer. A line that starts in English would leave the Sinhala
// letters unjoined, so the line is split where the script changes. Spaces, digits, punctuation and joiners stay with the
// script before them.
PF_TEXT_API int32_t pf_font_shape(void* handle, const uint16_t* text, int32_t length, pf_glyph* glyphs,
                                  int32_t capacity) {
  auto* font = static_cast<hb_font_t*>(handle);
  hb_unicode_funcs_t* unicode = hb_unicode_funcs_get_default();
  hb_script_t current = HB_SCRIPT_COMMON;
  int32_t start = 0, count = 0;
  for (int32_t at = 0; at < length;) {
    const int32_t here = at;
    uint32_t letter = text[at++];
    if (letter >= 0xD800 && letter < 0xDC00 && at < length && text[at] >= 0xDC00 && text[at] < 0xE000) {
      letter = 0x10000 + ((letter - 0xD800) << 10) + (text[at++] - 0xDC00);
    }
    const hb_script_t script = hb_unicode_script(unicode, letter);
    if (script == HB_SCRIPT_COMMON || script == HB_SCRIPT_INHERITED || script == HB_SCRIPT_UNKNOWN) continue;
    if (current != HB_SCRIPT_COMMON && current != script) {
      count = shape_part(font, text, length, start, here, current, glyphs, capacity, count);
      start = here;
    }
    current = script;
  }
  return start < length ? shape_part(font, text, length, start, length, current, glyphs, capacity, count) : count;
}

PF_TEXT_API void pf_font_close(void* font) { hb_font_destroy(static_cast<hb_font_t*>(font)); }
