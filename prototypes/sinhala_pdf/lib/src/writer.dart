import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'pdfium.dart';
import 'shaped_font.dart';

/// A line of text. [x] and [y] are in points from the bottom left of the page,
/// and [y] is the baseline.
class TextLine {
  const TextLine(this.text, {required this.x, required this.y, this.size = 18});

  final String text;
  final double x;
  final double y;
  final double size;
}

/// Creates a one-page A4 PDF.
Uint8List createPdf(Pdfium pdfium, Uint8List font, List<TextLine> lines) {
  final document = Pdfium.check(pdfium.newDocument(), 'create a PDF');
  try {
    final page = Pdfium.check(
      pdfium.newPage(document, 0, 595, 842),
      'create a page',
    );
    _write(pdfium, document, page, font, lines);
    return pdfium.save(document);
  } finally {
    pdfium.closeDocument(document);
  }
}

/// Adds lines to a page of an existing PDF.
Uint8List addText(
  Pdfium pdfium,
  Uint8List pdf,
  Uint8List font,
  List<TextLine> lines, {
  int pageIndex = 0,
}) => using((arena) {
  // PDFium reads from this memory until the document is closed.
  final document = Pdfium.check(
    pdfium.loadDocument(
      Pdfium.copyBytes(pdf, arena).cast(),
      pdf.length,
      nullptr,
    ),
    'open the PDF',
  );
  try {
    final page = Pdfium.check(
      pdfium.loadPage(document, pageIndex),
      'open the page',
    );
    _write(pdfium, document, page, font, lines);
    return pdfium.save(document);
  } finally {
    pdfium.closeDocument(document);
  }
});

/// Writes the lines, then closes [page].
void _write(
  Pdfium pdfium,
  Handle document,
  Handle page,
  Uint8List fontBytes,
  List<TextLine> lines,
) {
  final font = ShapedFont(fontBytes);
  Handle? pdfFont;
  try {
    final shaped = [for (final line in lines) font.shape(line.text)];
    final loaded = pdfFont = pdfium.loadFont(
      document,
      font.buildFont(),
      font.buildToUnicode(),
      font.buildCidToGidMap(),
    );
    for (final (i, line) in lines.indexed) {
      if (shaped[i].codes.isEmpty) continue;
      final object = Pdfium.check(
        pdfium.createTextObject(document, loaded, line.size),
        'create text',
      );
      pdfium
        ..setCodes(object, shaped[i].codes)
        ..moveTo(object, line.x, line.y)
        ..insertObject(page, object);
    }
    Pdfium.checkResult(pdfium.generateContent(page), 'write the page');
  } finally {
    if (pdfFont != null) pdfium.closeFont(pdfFont);
    pdfium.closePage(page);
    font.dispose();
  }
}
