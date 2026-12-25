import 'dart:ffi';
import 'dart:ui';

import 'package:pdfium_dart/pdfium_dart.dart';
import 'package:pdfrx/pdfrx.dart';

/// Turns a place on the page as shown, in points from the top left, into the page's own coordinates. Those may be turned
/// or start elsewhere.
Offset Function(Offset) placeFinder(PDFium pdfium, FPDF_PAGE page, Allocator allocator) {
  final (:start, :across, :down) = _axes(pdfium, page, allocator);
  return (place) => start + across * place.dx + down * place.dy;
}

/// The other way round: from the page's own coordinates to the place as shown.
Offset Function(double x, double y) shownFinder(PDFium pdfium, FPDF_PAGE page, Allocator allocator) {
  final (:start, :across, :down) = _axes(pdfium, page, allocator);
  final whole = across.dx * down.dy - across.dy * down.dx;
  return (x, y) {
    final from = Offset(x, y) - start;
    return Offset((from.dx * down.dy - from.dy * down.dx) / whole, (from.dy * across.dx - from.dx * across.dy) / whole);
  };
}

({Offset start, Offset across, Offset down}) _axes(PDFium pdfium, FPDF_PAGE page, Allocator allocator) {
  final width = pdfium.FPDF_GetPageWidthF(page), height = pdfium.FPDF_GetPageHeightF(page);
  final x = allocator<Double>(), y = allocator<Double>();
  // PDFium takes whole numbers, so three far corners are enough to work out every place between them.
  Offset corner(int left, int top) {
    if (pdfium.FPDF_DeviceToPage(page, 0, 0, 10000, 10000, 0, left, top, x, y) == 0) {
      throw const PdfException('PDFium could not find a place on the page.');
    }
    return Offset(x.value, y.value);
  }

  final start = corner(0, 0);
  return (start: start, across: (corner(10000, 0) - start) / width, down: (corner(0, 10000) - start) / height);
}
