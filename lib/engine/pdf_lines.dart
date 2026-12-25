import 'dart:ffi';
import 'dart:ui';

import 'package:ffi/ffi.dart';
import 'package:pdfium_dart/pdfium_dart.dart';
import 'package:pdfrx/pdfrx.dart';

import 'old_fonts.dart';
import 'page_reader.dart';

/// A line of text that is already on a page. Places are in points from the top left of the page as shown.
class PageLine {
  const PageLine({
    required this.text,
    required this.box,
    required this.start,
    required this.size,
    required this.bold,
    required this.colour,
    required this.readable,
  });

  final String text;
  final Rect box;

  /// Where the first letter stands.
  final Offset start;
  final double size;
  final bool bold;
  final Color colour;

  /// False when the font is an old one, whose letters come out as other letters.
  final bool readable;
}

/// Finds the upright lines of text on one page. A wide gap, as between columns, starts a new line.
Future<List<PageLine>> readLines(PdfDocument document, int number) => document.useNativeDocumentHandle(
  (address) => using((arena) {
    final pdfium = getPdfium(modulePath: Pdfrx.pdfiumModulePath);
    final page = pdfium.FPDF_LoadPage(FPDF_DOCUMENT.fromAddress(address), number - 1);
    if (page == nullptr) return const [];
    final text = pdfium.FPDFText_LoadPage(page);
    try {
      if (text == nullptr) return const [];
      return [
        for (final line in LineReader(pdfium, page, text, arena).read())
          PageLine(
            text: line.text,
            box: line.box,
            start: Offset(line.start, line.baseline),
            size: line.runs.first.style.size,
            bold: line.runs.first.style.bold,
            colour: line.runs.first.style.colour,
            readable: line.runs.every((run) => !isOldSinhalaFont(run.style.font)),
          ),
      ];
    } finally {
      if (text != nullptr) pdfium.FPDFText_ClosePage(text);
      pdfium.FPDF_ClosePage(page);
    }
  }),
);
