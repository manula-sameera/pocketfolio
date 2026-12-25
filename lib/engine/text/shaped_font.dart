import 'dart:typed_data';

import 'shaper.dart';
import 'to_unicode.dart';
import 'truetype.dart';

/// Collects shaped text, then gives the font data that a PDF needs to show it.
class ShapedFont {
  ShapedFont(Uint8List fontBytes) : this._(TrueTypeFont(fontBytes));

  ShapedFont._(TrueTypeFont font) : _font = font, _shaper = Shaper(font.bytes), _builder = ClusterFontBuilder(font);

  final TrueTypeFont _font;
  final Shaper _shaper;
  final ClusterFontBuilder _builder;

  /// Code 0 is reserved for a missing glyph.
  final List<({int glyph, String text})> _codes = [(glyph: 0, text: '\uFFFD')];
  final Map<({int glyph, String text}), int> _codeOf = {};

  /// Shapes [text] and gives the character codes to write. The same shape with different text gets its own code, so
  /// the original spelling is always what a reader copies.
  List<int> shape(String text) {
    final codes = <int>[];
    for (final cluster in _shaper.shape(text)) {
      final entry = (glyph: _builder.add(cluster), text: cluster.text);
      codes.add(
        _codeOf[entry] ??= () {
          if (_codes.length > 0xFFFF) throw StateError('Too many codes');
          _codes.add(entry);
          return _codes.length - 1;
        }(),
      );
    }
    return codes;
  }

  Uint8List buildFont() => _builder.build('${_subsetTag()}+${_font.postScriptName}');

  /// Big-endian glyph number for each character code.
  Uint8List buildCidToGidMap() {
    final map = ByteData(_codes.length * 2);
    for (final (code, entry) in _codes.indexed) {
      map.setUint16(code * 2, entry.glyph);
    }
    return map.buffer.asUint8List();
  }

  /// The PDF table that turns character codes back into text.
  String toUnicode() => buildToUnicode(_codes.skip(1).map((entry) => entry.text));

  /// Six letters that differ between subsets, as the PDF format asks.
  String _subsetTag() {
    var hash = 17;
    for (final entry in _codes) {
      hash = (hash * 31 + entry.glyph) & 0x3FFFFFFF;
      for (final unit in entry.text.codeUnits) {
        hash = (hash * 31 + unit) & 0x3FFFFFFF;
      }
    }
    return String.fromCharCodes([for (var i = 0; i < 6; i++, hash ~/= 26) 65 + hash % 26]);
  }

  void dispose() => _shaper.dispose();
}
