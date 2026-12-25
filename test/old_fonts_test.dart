import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';
import 'package:pocketfolio/engine/old_fonts.dart';
import 'package:pocketfolio/engine/pdf_pages.dart';

/// A one-page PDF that shows "YS% ,xld", which is ශ්‍රී ලංකා in the FM fonts.
String pdfWithFont(String font) {
  const content = 'BT /F1 24 Tf 72 700 Td (YS% ,xld) Tj ET';
  final objects = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>',
    '<< /Length ${content.length} >>\nstream\n$content\nendstream',
    '<< /Type /Font /Subtype /TrueType /BaseFont /$font /Encoding /WinAnsiEncoding >>',
  ];
  final out = StringBuffer('%PDF-1.4\n');
  final places = <int>[];
  for (final (i, object) in objects.indexed) {
    places.add(out.length);
    out.write('${i + 1} 0 obj\n$object\nendobj\n');
  }
  final table = out.length;
  out.write('xref\n0 ${objects.length + 1}\n0000000000 65535 f \n');
  for (final place in places) {
    out.write('${place.toString().padLeft(10, '0')} 00000 n \n');
  }
  out.write('trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\nstartxref\n$table\n%%EOF\n');
  return '$out';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('knows old Sinhala fonts by name', () {
    for (final name in [
      'FMAbhayax',
      'ABCDEF+FMAbhaya',
      'FM-Malithi',
      'DL-Manel',
      'DL-KIDURU',
      'Kaputadotcom',
      'AMS Bindu',
    ]) {
      expect(isOldSinhalaFont(name), isTrue, reason: name);
    }
    for (final name in [
      'NotoSansSinhala',
      'ABCDEF+IskoolaPota',
      'KaputaUnicode',
      'Arial',
      'FMX',
      'DLIFLC',
      'NirmalaUI',
      '',
    ]) {
      expect(isOldSinhalaFont(name), isFalse, reason: name);
    }
  });

  test('finds them in a PDF', () async {
    final root = Directory.systemTemp.createTempSync('pocketfolio');
    addTearDown(() => root.deleteSync(recursive: true));
    Pdfrx.cacheDirectoryPath = root.path;
    for (final (font, old) in [('ABCDEF+FMAbhayax', true), ('Arial', false)]) {
      final file = File(p.join(root.path, '$font.pdf'))..writeAsStringSync(pdfWithFont(font));
      final document = await PageSource(file.path).open();
      expect(await usesOldSinhalaFont(document, document.pages.first), old, reason: font);
      await document.dispose();
    }
  });
}
