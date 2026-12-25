import 'dart:io';
import 'dart:typed_data';

import 'package:sinhala_pdf/sinhala_pdf.dart';
import 'package:sinhala_pdf/src/shaper.dart';
import 'package:sinhala_pdf/src/truetype.dart';
import 'package:test/test.dart';

void main() {
  final fontBytes = File('fonts/NotoSansSinhala-Regular.ttf').readAsBytesSync();
  late ShapedFont font;
  setUp(() => font = ShapedFont(fontBytes));
  tearDown(() => font.dispose());

  test('ශ්‍රී stays one cluster and keeps its joiner', () {
    final shaper = Shaper(fontBytes);
    addTearDown(shaper.dispose);
    expect(shaper.shape('ශ්\u200dරී').map((c) => c.text), ['ශ්\u200dරී']);
  });

  test('Sinhala is shaped the same beside English', () {
    final alone = font.shape('ශ්\u200dරී').codes;
    expect(font.shape('Sri ශ්\u200dරී').codes.sublist(4), alone);
  });

  test('clusters give back the whole text', () {
    final shaper = Shaper(fontBytes);
    addTearDown(shaper.dispose);
    const text = '(2026) කෝට්ටේ, Sri ධර්\u200dමය!';
    expect(shaper.shape(text).map((c) => c.text).join(), text);
  });

  test('ToUnicode maps one code to a whole cluster', () {
    final code = font.shape('ශ්\u200dරී').codes.single;
    final hex = code.toRadixString(16).padLeft(4, '0');
    expect(font.buildToUnicode(), contains('<$hex> <0dc10dca200d0dbb0dd3>'));
  });

  test('a character missing from the font is reported', () {
    expect(() => font.shape('漢'), throwsFormatException);
  });

  test('the built font is valid and much smaller', () {
    font.shape('ශ්\u200dරී ලංකා');
    final built = font.buildFont();
    expect(built.length, lessThan(fontBytes.length ~/ 5));

    var sum = 0;
    final data = ByteData.sublistView(built);
    for (var i = 0; i < built.length; i += 4) {
      sum = (sum + data.getUint32(i)) & 0xFFFFFFFF;
    }
    expect(sum, 0xB1B0AFBA);
    expect(
      TrueTypeFont(built).postScriptName,
      endsWith('NotoSansSinhala-Regular'),
    );
  });
}
