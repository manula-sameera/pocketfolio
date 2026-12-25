import 'dart:ffi';
import 'dart:math';
import 'dart:ui';

import 'package:ffi/ffi.dart';
import 'package:pdfium_dart/pdfium_dart.dart';
import 'package:pdfrx/pdfrx.dart';

import 'old_fonts.dart';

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
      return text == nullptr ? const [] : _LineFinder(pdfium, page, text, arena).find();
    } finally {
      if (text != nullptr) pdfium.FPDFText_ClosePage(text);
      pdfium.FPDF_ClosePage(page);
    }
  }),
);

class _LineFinder {
  _LineFinder(this.pdfium, this.page, this.text, this.arena)
    : _width = (pdfium.FPDF_GetPageWidthF(page) * _fine).round(),
      _height = (pdfium.FPDF_GetPageHeightF(page) * _fine).round();

  /// PDFium gives places as whole numbers, so they are made finer first.
  static const _fine = 100;

  final PDFium pdfium;
  final FPDF_PAGE page;
  final FPDF_TEXTPAGE text;
  final Arena arena;
  final int _width, _height;

  late final _left = arena<Int>(), _top = arena<Int>();
  late final _x = arena<Double>(), _y = arena<Double>();
  late final _rect = arena<FS_RECTF>();

  Offset _shown(double x, double y) {
    pdfium.FPDF_PageToDevice(page, 0, 0, _width, _height, 0, x, y, _left, _top);
    return Offset(_left.value / _fine, _top.value / _fine);
  }

  List<PageLine> find() {
    final lines = <PageLine>[];
    var letters = <_Letter>[];
    void finish() {
      if (_line(letters) case final line?) lines.add(line);
      letters = [];
    }

    final count = pdfium.FPDFText_CountChars(text);
    for (var i = 0; i < count; i++) {
      final code = pdfium.FPDFText_GetUnicode(text, i);
      if (code == 0x0D || code == 0x0A) {
        finish();
        continue;
      }
      if (code == 0 || pdfium.FPDFText_GetLooseCharBox(text, i, _rect) == 0) continue;
      final rect = _rect.ref;
      final box = Rect.fromPoints(_shown(rect.left, rect.top), _shown(rect.right, rect.bottom));
      final before = letters.lastOrNull;
      if (before != null) {
        final height = max(before.box.height, box.height);
        final gap = box.left - before.box.right;
        if (gap > height * 1.5 || gap < -height * 2 || (box.center.dy - before.box.center.dy).abs() > height * 0.6) {
          finish();
        }
      }
      letters.add((index: i, code: code, box: box));
    }
    finish();
    return lines;
  }

  PageLine? _line(List<_Letter> letters) {
    bool blank(_Letter letter) => letter.code == 0x20 || letter.code == 0xA0;
    final start = letters.indexWhere((letter) => !blank(letter));
    if (start < 0) return null;
    final used = letters.sublist(start, letters.lastIndexWhere((letter) => !blank(letter)) + 1);
    final first = used.first.index;

    final matrix = arena<FS_MATRIX>();
    if (pdfium.FPDFText_GetMatrix(text, first, matrix) == 0) return null;
    final m = matrix.ref;
    final zero = _shown(0, 0);
    // How one unit along and one unit up lie on the page as shown.
    final along = _shown(m.a * 100, m.b * 100) - zero, up = _shown(m.c * 100, m.d * 100) - zero;
    if (along.dx <= 0 || along.dy.abs() > along.dx * 0.05 || up.dy >= 0) return null;

    final red = arena<UnsignedInt>(), green = arena<UnsignedInt>(), blue = arena<UnsignedInt>();
    final alpha = arena<UnsignedInt>();
    pdfium.FPDFText_GetFillColor(text, first, red, green, blue, alpha);
    pdfium.FPDFText_GetCharOrigin(text, first, _x, _y);
    final font = _font(first);
    return PageLine(
      text: String.fromCharCodes([for (final letter in used) letter.code]),
      box: used.map((letter) => letter.box).reduce((a, b) => a.expandToInclude(b)),
      start: _shown(_x.value, _y.value),
      size: pdfium.FPDFText_GetFontSize(text, first) * up.distance / 100,
      bold: pdfium.FPDFText_GetFontWeight(text, first) >= 600 || font.toLowerCase().contains('bold'),
      colour: Color.fromARGB(255, red.value, green.value, blue.value),
      readable: !isOldSinhalaFont(font),
    );
  }

  String _font(int index) {
    final flags = arena<Int>();
    final length = pdfium.FPDFText_GetFontInfo(text, index, nullptr, 0, flags);
    if (length <= 1) return '';
    final name = arena<Uint8>(length);
    pdfium.FPDFText_GetFontInfo(text, index, name.cast(), length, flags);
    return String.fromCharCodes(name.asTypedList(length - 1));
  }
}

typedef _Letter = ({int index, int code, Rect box});
