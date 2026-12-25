import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:harfbuzz_ffi/harfbuzz_ffi_bindings.dart';

/// One glyph of a cluster. Offsets are in font units from the cluster origin.
typedef PlacedGlyph = ({int glyph, int dx, int dy});

/// The smallest piece of text that HarfBuzz keeps together, for example ශ්‍රී.
class Cluster {
  Cluster(this.text, this.glyphs, this.advance);

  final String text;
  final List<PlacedGlyph> glyphs;
  final int advance;
}

/// Shapes left-to-right text with HarfBuzz.
class Shaper {
  Shaper(Uint8List fontBytes) {
    final data = malloc<Uint8>(fontBytes.length);
    data.asTypedList(fontBytes.length).setAll(0, fontBytes);
    final blob = hb_blob_create(
      data.cast(),
      fontBytes.length,
      hb_memory_mode_t.HB_MEMORY_MODE_DUPLICATE,
      nullptr,
      nullptr,
    );
    malloc.free(data);
    final face = hb_face_create(blob, 0);
    _font = hb_font_create(face);
    hb_face_destroy(face);
    hb_blob_destroy(blob);
  }

  late final Pointer<hb_font_t> _font;

  /// HarfBuzz applies one script's rules to a whole buffer. Text that mixes
  /// English and Sinhala must therefore be split, or the Sinhala is not joined.
  List<Cluster> shape(String text) => [
    for (final (:start, :end, :script) in _runs(text))
      ..._shapeRun(text, start, end, script),
  ];

  /// Spaces, digits, punctuation and joiners stay with the script before them.
  static List<({int start, int end, hb_script_t script})> _runs(String text) {
    const shared = {
      hb_script_t.HB_SCRIPT_COMMON,
      hb_script_t.HB_SCRIPT_INHERITED,
      hb_script_t.HB_SCRIPT_UNKNOWN,
    };
    final functions = hb_unicode_funcs_get_default();
    final runs = <({int start, int end, hb_script_t script})>[];
    var start = 0, at = 0;
    hb_script_t? current;
    for (final rune in text.runes) {
      final script = hb_unicode_script(functions, rune);
      if (!shared.contains(script)) {
        if (current != null && current != script) {
          runs.add((start: start, end: at, script: current));
          start = at;
        }
        current = script;
      }
      at += rune > 0xFFFF ? 2 : 1;
    }
    if (at > start) {
      runs.add((
        start: start,
        end: at,
        script: current ?? hb_script_t.HB_SCRIPT_COMMON,
      ));
    }
    return runs;
  }

  List<Cluster> _shapeRun(
    String text,
    int runStart,
    int runEnd,
    hb_script_t script,
  ) => using((arena) {
    final units = arena<Uint16>(text.length);
    units.asTypedList(text.length).setAll(0, text.codeUnits);

    final buffer = hb_buffer_create();
    try {
      hb_buffer_add_utf16(
        buffer,
        units,
        text.length,
        runStart,
        runEnd - runStart,
      );
      hb_buffer_set_script(buffer, script);
      hb_buffer_guess_segment_properties(buffer);
      hb_shape(_font, buffer, nullptr, 0);

      final count = arena<UnsignedInt>();
      final infos = hb_buffer_get_glyph_infos(buffer, count);
      final positions = hb_buffer_get_glyph_positions(buffer, count);

      final clusters = <Cluster>[];
      var i = 0;
      while (i < count.value) {
        final start = infos[i].cluster;
        final glyphs = <PlacedGlyph>[];
        var pen = 0;
        for (; i < count.value && infos[i].cluster == start; i++) {
          final glyph = infos[i].codepoint;
          final position = positions[i];
          if (glyph == 0) {
            throw FormatException('The font has no glyph', text, start);
          }
          glyphs.add((
            glyph: glyph,
            dx: pen + position.x_offset,
            dy: position.y_offset,
          ));
          pen += position.x_advance;
        }
        final end = i < count.value ? infos[i].cluster : runEnd;
        if (end <= start) {
          throw UnsupportedError('Right-to-left text: ${jsonEncode(text)}');
        }
        clusters.add(Cluster(text.substring(start, end), glyphs, pen));
      }
      return clusters;
    } finally {
      hb_buffer_destroy(buffer);
    }
  });

  void dispose() => hb_font_destroy(_font);
}
