import 'dart:math';
import 'dart:typed_data';

import 'shaper.dart';

/// Reads the parts of a TrueType font needed to copy glyphs out of it.
class TrueTypeFont {
  TrueTypeFont(this.bytes) : _data = ByteData.sublistView(bytes) {
    final count = _data.getUint16(4);
    for (var i = 0; i < count; i++) {
      final record = 12 + i * 16;
      final tag = String.fromCharCodes(bytes, record, record + 4);
      final offset = _data.getUint32(record + 8);
      final length = _data.getUint32(record + 12);
      tables[tag] = Uint8List.sublistView(bytes, offset, offset + length);
    }
    if (!tables.containsKey('glyf')) {
      throw const FormatException('Only fonts with TrueType outlines work');
    }
    _longLoca = _view('head').getInt16(50) == 1;
  }

  final Uint8List bytes;
  final ByteData _data;
  final Map<String, Uint8List> tables = {};
  late final bool _longLoca;

  ByteData _view(String tag) => ByteData.sublistView(tables[tag]!);

  Uint8List glyph(int id) {
    final loca = _view('loca');
    int at(int i) =>
        _longLoca ? loca.getUint32(i * 4) : loca.getUint16(i * 2) * 2;
    return Uint8List.sublistView(tables['glyf']!, at(id), at(id + 1));
  }

  String get postScriptName {
    final name = _view('name');
    final strings = name.getUint16(4);
    for (var i = 0; i < name.getUint16(2); i++) {
      final record = 6 + i * 12;
      if (name.getUint16(record) != 3 || name.getUint16(record + 6) != 6) {
        continue;
      }
      final start = strings + name.getUint16(record + 10);
      final length = name.getUint16(record + 8);
      return String.fromCharCodes([
        for (var j = 0; j < length; j += 2) name.getUint16(start + j),
      ]);
    }
    return 'Font';
  }
}

/// Builds a small TrueType font in which every cluster is a single glyph.
///
/// PDF readers copy and search one character code at a time. When a cluster is
/// drawn with several glyphs, each reader guesses differently which glyph holds
/// which letters. With one glyph per cluster there is nothing to guess.
class ClusterFontBuilder {
  ClusterFontBuilder(this._source) {
    _glyphs.add(_Glyph(_source.glyph(0), _advanceOf(0)));
  }

  static const _argsAreWords = 0x0001;
  static const _argsAreOffsets = 0x0002;
  static const _hasScale = 0x0008;
  static const _moreComponents = 0x0020;
  static const _hasXYScale = 0x0040;
  static const _hasTwoByTwo = 0x0080;

  final TrueTypeFont _source;
  final List<_Glyph> _glyphs = [];
  final Map<int, int> _copied = {};
  final Map<String, int> _clusters = {};

  int get glyphCount => _glyphs.length;

  /// Returns the glyph that draws [cluster], adding it if it is new.
  int add(Cluster cluster) {
    final key = '${cluster.advance}:${cluster.glyphs}';
    return _clusters[key] ??= _append(
      _compose(cluster.glyphs),
      cluster.advance,
    );
  }

  int _append(Uint8List data, int advance) {
    if (_glyphs.length > 0xFFFF) throw StateError('Too many glyphs');
    _glyphs.add(_Glyph(data, advance));
    return _glyphs.length - 1;
  }

  int _advanceOf(int glyph) {
    final metrics = ByteData.sublistView(_source.tables['hmtx']!);
    final count = ByteData.sublistView(_source.tables['hhea']!).getUint16(34);
    return metrics.getUint16(min(glyph, count - 1) * 4);
  }

  /// Copies a glyph from the source font, with any glyphs it is built from.
  int _copy(int sourceId) {
    final existing = _copied[sourceId];
    if (existing != null) return existing;
    final data = Uint8List.fromList(_source.glyph(sourceId));
    if (data.isNotEmpty) {
      for (final component in _components(data)) {
        ByteData.sublistView(data)
            .setUint16(component.idOffset, _copy(component.id));
      }
    }
    return _copied[sourceId] = _append(data, _advanceOf(sourceId));
  }

  Uint8List _compose(List<PlacedGlyph> glyphs) {
    final visible = [
      for (final g in glyphs)
        if (_source.glyph(g.glyph).isNotEmpty) g,
    ];
    if (visible.isEmpty) return Uint8List(0);

    final result = ByteData(10 + visible.length * 8)..setInt16(0, -1);
    var xMin = 32767, yMin = 32767, xMax = -32768, yMax = -32768;
    for (final (i, g) in visible.indexed) {
      final box = ByteData.sublistView(_source.glyph(g.glyph));
      xMin = min(xMin, box.getInt16(2) + g.dx);
      yMin = min(yMin, box.getInt16(4) + g.dy);
      xMax = max(xMax, box.getInt16(6) + g.dx);
      yMax = max(yMax, box.getInt16(8) + g.dy);
      final last = i == visible.length - 1;
      result
        ..setUint16(
          10 + i * 8,
          _argsAreWords | _argsAreOffsets | (last ? 0 : _moreComponents),
        )
        ..setUint16(12 + i * 8, _copy(g.glyph))
        ..setInt16(14 + i * 8, g.dx)
        ..setInt16(16 + i * 8, g.dy);
    }
    result
      ..setInt16(2, xMin)
      ..setInt16(4, yMin)
      ..setInt16(6, xMax)
      ..setInt16(8, yMax);
    return result.buffer.asUint8List();
  }

  static List<({int id, int idOffset})> _components(Uint8List glyph) {
    final data = ByteData.sublistView(glyph);
    if (data.getInt16(0) >= 0) return const [];
    final result = <({int id, int idOffset})>[];
    var at = 10;
    while (true) {
      final flags = data.getUint16(at);
      result.add((id: data.getUint16(at + 2), idOffset: at + 2));
      at += 4 + (flags & _argsAreWords != 0 ? 4 : 2);
      if (flags & _hasScale != 0) at += 2;
      if (flags & _hasXYScale != 0) at += 4;
      if (flags & _hasTwoByTwo != 0) at += 8;
      if (flags & _moreComponents == 0) return result;
    }
  }

  Uint8List build(String postScriptName) {
    final glyf = BytesBuilder();
    final loca = ByteData((_glyphs.length + 1) * 4);
    final hmtx = ByteData(_glyphs.length * 4);
    var maxAdvance = 0;
    for (final (i, glyph) in _glyphs.indexed) {
      loca.setUint32(i * 4, glyf.length);
      glyf.add(glyph.data);
      glyf.add(Uint8List(-glyf.length & 3));
      hmtx
        ..setUint16(i * 4, glyph.advance)
        ..setInt16(
          i * 4 + 2,
          glyph.data.isEmpty ? 0 : ByteData.sublistView(glyph.data).getInt16(2),
        );
      maxAdvance = max(maxAdvance, glyph.advance);
    }
    loca.setUint32(_glyphs.length * 4, glyf.length);

    ByteData copy(String tag) =>
        ByteData.sublistView(Uint8List.fromList(_source.tables[tag]!));
    final head = copy('head')
      ..setUint32(8, 0)
      ..setInt16(50, 1);
    final hhea = copy('hhea')
      ..setUint16(10, maxAdvance)
      ..setUint16(34, _glyphs.length);

    final sizes = [for (var i = 0; i < _glyphs.length; i++) _measure(i)];
    final composites = sizes.where((s) => s.depth > 0);
    final maxp = copy('maxp')
      ..setUint16(4, _glyphs.length)
      ..setUint16(10, composites.map((s) => s.points).fold(0, max))
      ..setUint16(12, composites.map((s) => s.contours).fold(0, max))
      ..setUint16(28, sizes.map((s) => s.components).fold(0, max))
      ..setUint16(30, sizes.map((s) => s.depth).fold(0, max));

    return _assemble({
      for (final tag in ['OS/2', 'cvt ', 'fpgm', 'prep'])
        if (_source.tables.containsKey(tag)) tag: _source.tables[tag]!,
      'cmap': _emptyCmap(),
      'glyf': glyf.toBytes(),
      'head': head.buffer.asUint8List(),
      'hhea': hhea.buffer.asUint8List(),
      'hmtx': hmtx.buffer.asUint8List(),
      'loca': loca.buffer.asUint8List(),
      'maxp': maxp.buffer.asUint8List(),
      'name': _names(postScriptName),
      'post': (ByteData(32)..setUint32(0, 0x00030000)).buffer.asUint8List(),
    });
  }

  ({int points, int contours, int components, int depth}) _measure(int id) {
    final glyph = _glyphs[id].data;
    if (glyph.isEmpty) return (points: 0, contours: 0, components: 0, depth: 0);
    final data = ByteData.sublistView(glyph);
    final contours = data.getInt16(0);
    if (contours >= 0) {
      final points = contours == 0
          ? 0
          : data.getUint16(10 + (contours - 1) * 2) + 1;
      return (points: points, contours: contours, components: 0, depth: 0);
    }
    final parts = _components(glyph);
    var points = 0, total = 0, depth = 0;
    for (final part in parts) {
      final size = _measure(part.id);
      points += size.points;
      total += size.contours;
      depth = max(depth, size.depth);
    }
    return (
      points: points,
      contours: total,
      components: parts.length,
      depth: depth + 1,
    );
  }

  /// Character codes come from the PDF, so the font needs no characters itself.
  static Uint8List _emptyCmap() {
    final data = ByteData(36)
      ..setUint16(2, 1) // One encoding: Windows, Unicode.
      ..setUint16(4, 3)
      ..setUint16(6, 1)
      ..setUint32(8, 12)
      ..setUint16(12, 4) // Format 4 with only the required end segment.
      ..setUint16(14, 24)
      ..setUint16(18, 2)
      ..setUint16(20, 2)
      ..setUint16(26, 0xFFFF)
      ..setUint16(30, 0xFFFF)
      ..setUint16(32, 1);
    return data.buffer.asUint8List();
  }

  /// Keeps the copyright and licence texts, and gives the subset its own name.
  Uint8List _names(String postScriptName) {
    final source = ByteData.sublistView(_source.tables['name']!);
    final strings = source.getUint16(4);
    final names = <int, Uint8List>{};
    for (var i = 0; i < source.getUint16(2); i++) {
      final record = 6 + i * 12;
      final id = source.getUint16(record + 6);
      if (source.getUint16(record) != 3 ||
          source.getUint16(record + 4) != 0x409 ||
          !const {0, 1, 2, 4, 5, 6, 13, 14}.contains(id)) {
        continue;
      }
      final start = strings + source.getUint16(record + 10);
      names[id] = Uint8List.sublistView(
        source,
        start,
        start + source.getUint16(record + 8),
      );
    }
    names[6] = Uint8List.fromList([
      for (final unit in postScriptName.codeUnits) ...[unit >> 8, unit & 0xFF],
    ]);

    final ids = names.keys.toList()..sort();
    final header = ByteData(6 + ids.length * 12)
      ..setUint16(2, ids.length)
      ..setUint16(4, 6 + ids.length * 12);
    final body = BytesBuilder();
    for (final (i, id) in ids.indexed) {
      header
        ..setUint16(6 + i * 12, 3)
        ..setUint16(8 + i * 12, 1)
        ..setUint16(10 + i * 12, 0x409)
        ..setUint16(12 + i * 12, id)
        ..setUint16(14 + i * 12, names[id]!.length)
        ..setUint16(16 + i * 12, body.length);
      body.add(names[id]!);
    }
    return Uint8List.fromList([
      ...header.buffer.asUint8List(),
      ...body.toBytes(),
    ]);
  }

  static Uint8List _assemble(Map<String, Uint8List> tables) {
    final tags = tables.keys.toList()..sort();
    final power = tags.length.bitLength - 1;
    final header = ByteData(12 + tags.length * 16)
      ..setUint32(0, 0x00010000)
      ..setUint16(4, tags.length)
      ..setUint16(6, 16 << power)
      ..setUint16(8, power)
      ..setUint16(10, (tags.length - (1 << power)) * 16);
    final body = BytesBuilder();
    var headAt = 0;
    for (final (i, tag) in tags.indexed) {
      final table = tables[tag]!;
      final offset = header.lengthInBytes + body.length;
      if (tag == 'head') headAt = offset;
      final record = 12 + i * 16;
      for (var j = 0; j < 4; j++) {
        header.setUint8(record + j, tag.codeUnitAt(j));
      }
      header
        ..setUint32(record + 4, _checksum(table))
        ..setUint32(record + 8, offset)
        ..setUint32(record + 12, table.length);
      body
        ..add(table)
        ..add(Uint8List(-table.length & 3));
    }
    final font = Uint8List.fromList([
      ...header.buffer.asUint8List(),
      ...body.toBytes(),
    ]);
    ByteData.sublistView(font)
        .setUint32(headAt + 8, (0xB1B0AFBA - _checksum(font)) & 0xFFFFFFFF);
    return font;
  }

  static int _checksum(Uint8List table) {
    var sum = 0;
    for (var i = 0; i < table.length; i++) {
      sum += table[i] << (24 - (i & 3) * 8);
    }
    return sum & 0xFFFFFFFF;
  }
}

class _Glyph {
  _Glyph(this.data, this.advance);

  final Uint8List data;
  final int advance;
}
