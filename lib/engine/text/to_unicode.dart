import 'dart:math';

/// The PDF table that turns character codes back into text. The first of [texts] has code 1, because code 0 is kept for
/// missing glyphs.
String buildToUnicode(Iterable<String> texts) {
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
  final list = texts.toList();
  // The format allows at most 100 entries in one block.
  for (var start = 0; start < list.length; start += 100) {
    final end = min(start + 100, list.length);
    out.writeln('${end - start} beginbfchar');
    for (var i = start; i < end; i++) {
      out.writeln('<${hex(i + 1)}> <${list[i].codeUnits.map(hex).join()}>');
    }
    out.writeln('endbfchar');
  }
  out.write('endcmap\nCMapName currentdict /CMap defineresource pop\nend\nend\n');
  return out.toString();
}
