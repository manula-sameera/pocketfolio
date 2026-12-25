import 'dart:convert';
import 'dart:io';

import 'package:sinhala_pdf/sinhala_pdf.dart';

/// Usage: dart run bin/make_samples.dart path/to/libpdfium.so [output folder]
void main(List<String> arguments) {
  if (arguments.isEmpty) {
    stderr.writeln('Give the path of a PDFium library.');
    exit(64);
  }
  final pdfium = Pdfium.open(arguments.first);
  final output = arguments.length > 1 ? arguments[1] : 'samples';
  final font = File('fonts/NotoSansSinhala-Regular.ttf').readAsBytesSync();
  final samples = jsonDecode(
    File('samples/lines.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  List<TextLine> lines(String key) => [
    for (final line in samples[key] as List)
      TextLine(
        line['text'] as String,
        x: (line['x'] as num).toDouble(),
        y: (line['y'] as num).toDouble(),
        size: (line['size'] as num).toDouble(),
      ),
  ];

  final words = createPdf(pdfium, font, lines('words'));
  File('$output/words.pdf').writeAsBytesSync(words);

  // Adds a second subset of the same font to a file that already has one.
  final edited = addText(pdfium, words, font, lines('added'));
  File('$output/edited.pdf').writeAsBytesSync(edited);
}
