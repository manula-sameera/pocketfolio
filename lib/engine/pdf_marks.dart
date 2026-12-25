import 'dart:ffi';
import 'dart:io';
import 'dart:ui';

import 'package:ffi/ffi.dart';
import 'package:pdfium_dart/pdfium_dart.dart';
import 'package:pdfrx/pdfrx.dart';

import 'marks.dart';
import 'pdf_pages.dart';

// Annotation types and flags from PDFium's fpdf_annot.h.
const _text = 1, _link = 2, _highlight = 9, _ink = 15, _popup = 16, _widget = 20;
const _printed = 4;

/// Page positions are passed to PDFium as whole numbers, so points are made finer first.
const _fine = 100;

/// Reads the marks on one page. Links and form fields are left out.
Future<List<SavedMark>> readMarks(PdfDocument document, int page) => document.useNativeDocumentHandle(
  (handle) => _onPage(FPDF_DOCUMENT.fromAddress(handle), page, (tools) {
    final marks = <SavedMark>[];
    final count = tools.pdfium.FPDFPage_GetAnnotCount(tools.page);
    for (var i = 0; i < count; i++) {
      final annotation = tools.pdfium.FPDFPage_GetAnnot(tools.page, i);
      if (annotation == nullptr) continue;
      final type = tools.pdfium.FPDFAnnot_GetSubtype(annotation);
      if (type > 0 && type != _link && type != _popup && type < _widget) {
        marks.add(
          SavedMark(
            page: page,
            index: i,
            kind: switch (type) {
              _text => SavedMarkKind.note,
              _highlight => SavedMarkKind.highlight,
              _ink => SavedMarkKind.drawing,
              _ => SavedMarkKind.other,
            },
            bounds: tools.boundsOf(annotation),
            text: tools.contentsOf(annotation),
          ),
        );
      }
      tools.pdfium.FPDFPage_CloseAnnot(annotation);
    }
    return marks;
  }),
);

/// Writes a copy of [source] to [target] with marks added and removed.
Future<void> writeMarks({
  required PageSource source,
  required List<Mark> added,
  required List<SavedMark> removed,
  required String target,
}) async {
  final document = await source.open();
  try {
    final signed = await document.useNativeDocumentHandle((address) {
      final handle = FPDF_DOCUMENT.fromAddress(address);
      for (final page in {for (final mark in added) mark.page, for (final mark in removed) mark.page}) {
        _onPage(handle, page, (tools) {
          final indexes = [
            for (final mark in removed)
              if (mark.page == page) mark.index,
          ];
          tools.remove(indexes);
          for (final mark in added) {
            if (mark.page == page) tools.add(mark);
          }
          tools.draw();
        });
      }
      return getPdfium(modulePath: Pdfrx.pdfiumModulePath).FPDF_GetSignatureCount(handle) > 0;
    });
    final file = await File(target).open(mode: FileMode.write);
    try {
      // Adding to the end keeps a signed version readable. Other files are written afresh, without the removed marks.
      await document.saveTo((bytes, _) async {
        await file.writeFrom(bytes);
        return bytes.length;
      }, incremental: signed);
      await file.flush();
    } finally {
      await file.close();
    }
  } finally {
    await document.dispose();
  }
}

T _onPage<T>(FPDF_DOCUMENT document, int number, T Function(_PageTools) job) => using((arena) {
  final pdfium = getPdfium(modulePath: Pdfrx.pdfiumModulePath);
  final page = pdfium.FPDF_LoadPage(document, number - 1);
  if (page == nullptr) throw const PdfException('PDFium could not open a page.');
  try {
    return job(_PageTools(pdfium, page, arena));
  } finally {
    pdfium.FPDF_ClosePage(page);
  }
});

class _PageTools {
  _PageTools(this.pdfium, this.page, this.arena)
    : _width = (pdfium.FPDF_GetPageWidthF(page) * _fine).round(),
      _height = (pdfium.FPDF_GetPageHeightF(page) * _fine).round();

  final PDFium pdfium;
  final FPDF_PAGE page;
  final Arena arena;
  final int _width, _height;

  late final _x = arena<Double>(), _y = arena<Double>();
  late final _left = arena<Int>(), _top = arena<Int>();

  void _check(int result) {
    if (result == 0) throw const PdfException('PDFium could not add a mark.');
  }

  /// From a place on the page as shown to the page's own coordinates, which may be turned or start elsewhere.
  Offset _toPage(Offset point) {
    final x = (point.dx * _fine).round(), y = (point.dy * _fine).round();
    _check(pdfium.FPDF_DeviceToPage(page, 0, 0, _width, _height, 0, x, y, _x, _y));
    return Offset(_x.value, _y.value);
  }

  Offset _fromPage(double x, double y) {
    pdfium.FPDF_PageToDevice(page, 0, 0, _width, _height, 0, x, y, _left, _top);
    return Offset(_left.value / _fine, _top.value / _fine);
  }

  Rect boundsOf(FPDF_ANNOTATION annotation) {
    final rect = arena<FS_RECTF>();
    if (pdfium.FPDFAnnot_GetRect(annotation, rect) == 0) return Rect.zero;
    return Rect.fromPoints(_fromPage(rect.ref.left, rect.ref.top), _fromPage(rect.ref.right, rect.ref.bottom));
  }

  Pointer<Char> _key(String key) => key.toNativeUtf8(allocator: arena).cast();

  String contentsOf(FPDF_ANNOTATION annotation) {
    final key = _key('Contents');
    final bytes = pdfium.FPDFAnnot_GetStringValue(annotation, key, nullptr, 0);
    if (bytes <= 2) return '';
    final buffer = arena<Uint8>(bytes);
    pdfium.FPDFAnnot_GetStringValue(annotation, key, buffer.cast(), bytes);
    return buffer.cast<Utf16>().toDartString();
  }

  /// Removes marks by index, with the pop-up windows that belong to them.
  void remove(List<int> indexes) {
    final all = {...indexes};
    for (final index in indexes) {
      final annotation = pdfium.FPDFPage_GetAnnot(page, index);
      if (annotation == nullptr) continue;
      final popup = pdfium.FPDFAnnot_GetLinkedAnnot(annotation, _key('Popup'));
      if (popup != nullptr) {
        final place = pdfium.FPDFPage_GetAnnotIndex(page, popup);
        if (place >= 0) all.add(place);
        pdfium.FPDFPage_CloseAnnot(popup);
      }
      pdfium.FPDFPage_CloseAnnot(annotation);
    }
    for (final index in all.toList()..sort((a, b) => b - a)) {
      _check(pdfium.FPDFPage_RemoveAnnot(page, index));
    }
  }

  void add(Mark mark) {
    final annotation = pdfium.FPDFPage_CreateAnnot(page, switch (mark) {
      HighlightMark() => _highlight,
      DrawingMark() => _ink,
      NoteMark() => _text,
    });
    if (annotation == nullptr) throw const PdfException('PDFium could not add a mark.');
    try {
      final a = _toPage(mark.bounds.topLeft), b = _toPage(mark.bounds.bottomRight);
      final box = Rect.fromPoints(a, b);
      final rect = arena<FS_RECTF>();
      // In a PDF, up is larger, so the box's "bottom" is the page's top.
      rect.ref
        ..left = box.left
        ..right = box.right
        ..top = box.bottom
        ..bottom = box.top;
      _check(pdfium.FPDFAnnot_SetRect(annotation, rect));
      _check(pdfium.FPDFAnnot_SetFlags(annotation, _printed));
      switch (mark) {
        case HighlightMark():
          _colour(annotation, mark.colour);
          for (final area in mark.areas) {
            final corners = [area.topLeft, area.topRight, area.bottomLeft, area.bottomRight].map(_toPage).toList();
            final quad = arena<FS_QUADPOINTSF>();
            quad.ref
              ..x1 = corners[0].dx
              ..y1 = corners[0].dy
              ..x2 = corners[1].dx
              ..y2 = corners[1].dy
              ..x3 = corners[2].dx
              ..y3 = corners[2].dy
              ..x4 = corners[3].dx
              ..y4 = corners[3].dy;
            _check(pdfium.FPDFAnnot_AppendAttachmentPoints(annotation, quad));
          }
        case DrawingMark():
          _colour(annotation, mark.colour);
          _check(pdfium.FPDFAnnot_SetBorder(annotation, 0, 0, mark.width));
          final points = arena<FS_POINTF>(mark.points.length);
          for (final (i, point) in mark.points.map(_toPage).indexed) {
            points[i]
              ..x = point.dx
              ..y = point.dy;
          }
          if (pdfium.FPDFAnnot_AddInkStroke(annotation, points, mark.points.length) < 0) _check(0);
        case NoteMark():
          _colour(annotation, const Color(0xFFF5B82E));
          _string(annotation, 'Contents', mark.text);
          _string(annotation, 'Name', 'Note');
      }
      _string(annotation, 'M', _now());
    } finally {
      pdfium.FPDFPage_CloseAnnot(annotation);
    }
  }

  void _colour(FPDF_ANNOTATION annotation, Color colour) {
    int part(double value) => (value * 255).round();
    final (red, green, blue) = (part(colour.r), part(colour.g), part(colour.b));
    _check(pdfium.FPDFAnnot_SetColor(annotation, FPDFANNOT_COLORTYPE.FPDFANNOT_COLORTYPE_Color, red, green, blue, 255));
  }

  void _string(FPDF_ANNOTATION annotation, String key, String value) =>
      _check(pdfium.FPDFAnnot_SetStringValue(annotation, _key(key), value.toNativeUtf16(allocator: arena).cast()));

  /// Drawing the page once makes PDFium store each mark's appearance, for viewers that do not draw marks themselves.
  void draw() {
    final bitmap = pdfium.FPDFBitmap_Create(8, 8, 0);
    if (bitmap == nullptr) return;
    const withMarks = 1;
    pdfium
      ..FPDF_RenderPageBitmap(bitmap, page, 0, 0, 8, 8, 0, withMarks)
      ..FPDFBitmap_Destroy(bitmap);
  }

  static String _now() {
    final now = DateTime.now().toUtc().toIso8601String().replaceAll(RegExp('[^0-9]'), '');
    return 'D:${now.substring(0, 14)}Z';
  }
}
