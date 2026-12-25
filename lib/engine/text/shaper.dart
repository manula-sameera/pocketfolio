import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/widgets.dart' show StringCharacters;

import '../native_library.dart';

/// One glyph of a cluster. Offsets are in font units from the cluster origin.
typedef PlacedGlyph = ({int glyph, int dx, int dy});

/// The smallest piece of text that HarfBuzz keeps together, for example ශ්‍රී.
class Cluster {
  Cluster(this.text, this.glyphs, this.advance);

  final String text;
  final List<PlacedGlyph> glyphs;
  final int advance;
}

/// The font cannot draw [letter].
class MissingLetter implements Exception {
  const MissingLetter(this.letter);

  final String letter;

  @override
  String toString() => 'The font has no "$letter"';
}

/// Shapes left-to-right text with HarfBuzz.
class Shaper {
  Shaper(Uint8List fontBytes)
    : _font = using((arena) {
        final data = arena<Uint8>(fontBytes.length)..asTypedList(fontBytes.length).setAll(0, fontBytes);
        return _open(data, fontBytes.length);
      }) {
    if (_font == nullptr) throw const FormatException('The font could not be used');
  }

  final Pointer<Void> _font;

  /// Throws [MissingLetter] if the font lacks a letter.
  List<Cluster> shape(String text) => using((arena) {
    if (text.isEmpty) return const [];
    final units = arena<Uint16>(text.length)..asTypedList(text.length).setAll(0, text.codeUnits);
    var capacity = text.length * 3 + 16;
    var glyphs = arena<_Glyph>(capacity);
    final count = _shape(_font, units, text.length, glyphs, capacity);
    if (count > capacity) {
      capacity = count;
      glyphs = arena<_Glyph>(capacity);
      _shape(_font, units, text.length, glyphs, capacity);
    }

    final clusters = <Cluster>[];
    var i = 0;
    while (i < count) {
      final start = glyphs[i].start;
      final parts = <PlacedGlyph>[];
      var pen = 0, missing = false;
      for (; i < count && glyphs[i].start == start; i++) {
        final glyph = glyphs[i];
        if (glyph.glyph == 0) missing = true;
        parts.add((glyph: glyph.glyph, dx: pen + glyph.dx, dy: glyph.dy));
        pen += glyph.advance;
      }
      final end = i < count ? glyphs[i].start : text.length;
      // Right-to-left text comes back to front.
      if (missing || end <= start) throw MissingLetter(text.substring(start, end > start ? end : null));
      clusters.add(Cluster(text.substring(start, end), parts, pen));
    }
    return clusters;
  });

  /// The first letter in [text] that the font lacks, or null.
  String? missing(String text) {
    try {
      for (final line in text.split('\n')) {
        shape(line);
      }
      return null;
    } on MissingLetter catch (missing) {
      return missing.letter.characters.first;
    }
  }

  void dispose() => _close(_font);
}

final class _Glyph extends Struct {
  @Int32()
  external int start, glyph, dx, dy, advance;
}

final _library = openNative('pocketfolio_text');
final _open = _library
    .lookupFunction<Pointer<Void> Function(Pointer<Uint8>, Int32), Pointer<Void> Function(Pointer<Uint8>, int)>(
      'pf_font_open',
    );
final _shape = _library
    .lookupFunction<
      Int32 Function(Pointer<Void>, Pointer<Uint16>, Int32, Pointer<_Glyph>, Int32),
      int Function(Pointer<Void>, Pointer<Uint16>, int, Pointer<_Glyph>, int)
    >('pf_font_shape');
final _close = _library.lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>('pf_font_close');
