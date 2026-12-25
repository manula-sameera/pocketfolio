import 'dart:typed_data';

import 'shaper.dart';
import 'truetype.dart';

/// A shaped line: the character codes to write and the line's width.
class ShapedLine {
  ShapedLine(this.codes, this.width);

  final List<int> codes;

  /// Width in font units. Multiply by font size / [ShapedFont.unitsPerEm].
  final int width;
}

/// Collects shaped text, then gives the font data that a PDF needs to show it.
class ShapedFont {
  ShapedFont(Uint8List fontBytes) : this._(TrueTypeFont(fontBytes));

  ShapedFont._(TrueTypeFont font)
    : _font = font,
      _shaper = Shaper(font.bytes),
      _builder = ClusterFontBuilder(font),
      unitsPerEm = ByteData.sublistView(font.tables['head']!).getUint16(18);

  final TrueTypeFont _font;
  final Shaper _shaper;
  final ClusterFontBuilder _builder;
  final int unitsPerEm;

  /// Code 0 is reserved for a missing glyph.
  final List<({int glyph, String text})> _codes = [(glyph: 0, text: '\uFFFD')];
  final Map<({int glyph, String text}), int> _codeOf = {};

  /// Shapes [text]. The same shape with different text gets its own code, so
  /// the original spelling is always what a reader copies.
  ShapedLine shape(String text) {
    final codes = <int>[];
    var width = 0;
    for (final cluster in _shaper.shape(text)) {
      final entry = (glyph: _builder.add(cluster), text: cluster.text);
      codes.add(
        _codeOf[entry] ??= () {
          if (_codes.length > 0xFFFF) throw StateError('Too many codes');
          _codes.add(entry);
          return _codes.length - 1;
        }(),
      );
      width += cluster.advance;
    }
    return ShapedLine(codes, width);
  }

  Uint8List buildFont() =>
      _builder.build('${_subsetTag()}+${_font.postScriptName}');

  /// Big-endian glyph number for each character code.
  Uint8List buildCidToGidMap() {
    final map = ByteData(_codes.length * 2);
    for (final (code, entry) in _codes.indexed) {
      map.setUint16(code * 2, entry.glyph);
    }
    return map.buffer.asUint8List();
  }

  /// The PDF table that turns character codes back into text.
  String buildToUnicode() {
    String hex(int value) => value.toRadixString(16).padLeft(4, '0');
    final out = StringBuffer('''
/CIDInit /ProcSet findresource begin
12 dict begin
begincmap
/CIDSystemInfo << /Registry (Adobe) /Ordering (UCS) /Supplement 0 >> def
/CMapName /Adobe-Identity-UCS def
/CMapType 2 def
1 begincodespacerange
<0000> <ffff>
endcodespacerange
''');
    // The format allows at most 100 entries in one block.
    for (var start = 1; start < _codes.length; start += 100) {
      final end = (start + 100).clamp(0, _codes.length);
      out.writeln('${end - start} beginbfchar');
      for (var code = start; code < end; code++) {
        final text = _codes[code].text.codeUnits.map(hex).join();
        out.writeln('<${hex(code)}> <$text>');
      }
      out.writeln('endbfchar');
    }
    out.write('''
endcmap
CMapName currentdict /CMap defineresource pop
end
end
''');
    return out.toString();
  }

  /// Six letters that differ between subsets, as the PDF format asks.
  String _subsetTag() {
    var hash = 17;
    for (final entry in _codes) {
      hash = (hash * 31 + entry.glyph) & 0x3FFFFFFF;
      for (final unit in entry.text.codeUnits) {
        hash = (hash * 31 + unit) & 0x3FFFFFFF;
      }
    }
    return String.fromCharCodes([
      for (var i = 0; i < 6; i++, hash ~/= 26) 65 + hash % 26,
    ]);
  }

  void dispose() => _shaper.dispose();
}
