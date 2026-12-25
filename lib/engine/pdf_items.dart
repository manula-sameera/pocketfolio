import 'dart:ffi';
import 'dart:typed_data';
import 'dart:ui';

import 'package:ffi/ffi.dart';
import 'package:pdfium_dart/pdfium_dart.dart';
import 'package:pdfrx/pdfrx.dart';

import 'page_items.dart';
import 'pdf_pages.dart';
import 'pdf_places.dart';
import 'pdf_save.dart';
import 'text/shaped_font.dart';
import 'text/text_fonts.dart';

/// Writes a copy of [source] to [target] with [items] on its pages. Later items lie over earlier ones.
///
/// Throws `MissingLetter` if the font lacks a letter.
Future<void> writeItems({
  required PageSource source,
  required List<PageItem> items,
  required TextFonts fonts,
  required String target,
}) async {
  final document = await source.open();
  try {
    final signed = await document.useNativeDocumentHandle((address) {
      final pdfium = getPdfium(modulePath: Pdfrx.pdfiumModulePath);
      final handle = FPDF_DOCUMENT.fromAddress(address);
      using((arena) => _ItemWriter(pdfium, handle, arena).write(items, fonts));
      return pdfium.FPDF_GetSignatureCount(handle) > 0;
    });
    await saveDocument(document, target, keepSigned: signed);
  } finally {
    await document.dispose();
  }
}

/// The lines of one [TextItem], ready to write.
typedef _Lines = List<({List<int> codes, Offset start})>;

class _ItemWriter {
  _ItemWriter(this.pdfium, this.document, this.arena);

  final PDFium pdfium;
  final FPDF_DOCUMENT document;
  final Arena arena;

  void write(List<PageItem> items, TextFonts fonts) {
    // A font can be built only when all of its text is known.
    final lines = <TextItem, _Lines>{};
    final loaded = <bool, FPDF_FONT>{};
    try {
      for (final bold in [false, true]) {
        final texts = items.whereType<TextItem>().where((item) => item.bold == bold && item.text.trim().isNotEmpty);
        if (texts.isEmpty) continue;
        final font = ShapedFont(bold ? fonts.bold : fonts.regular);
        try {
          for (final item in texts) {
            lines[item] = [for (final line in item.lines) (codes: font.shape(line.text), start: line.start)];
          }
          loaded[bold] = _load(font);
        } finally {
          font.dispose();
        }
      }
      for (final number in {for (final item in items) item.page}) {
        _onPage(number, (page, toPage) {
          for (final item in items.where((item) => item.page == number)) {
            switch (item) {
              case TextItem(:final cover):
                if (cover != null) _cover(page, toPage, cover);
                for (final line in lines[item] ?? const <({List<int> codes, Offset start})>[]) {
                  _text(page, toPage, loaded[item.bold]!, item, line.codes, line.start);
                }
              case SignatureItem():
                for (final stroke in item.strokes) {
                  _stroke(page, toPage, stroke, item.lineWidth, item.signature.colour);
                }
            }
          }
        });
      }
    } finally {
      loaded.values.forEach(pdfium.FPDFFont_Close);
    }
  }

  FPDF_FONT _load(ShapedFont font) {
    Pointer<Uint8> copy(Uint8List bytes) => arena<Uint8>(bytes.length)..asTypedList(bytes.length).setAll(0, bytes);
    final data = font.buildFont(), map = font.buildCidToGidMap();
    final loaded = pdfium.FPDFText_LoadCidType2Font(
      document,
      copy(data),
      data.length,
      font.toUnicode().toNativeUtf8(allocator: arena).cast(),
      copy(map),
      map.length,
    );
    if (loaded == nullptr) throw const PdfException('PDFium could not load the text font.');
    return loaded;
  }

  void _onPage(int number, void Function(FPDF_PAGE page, Offset Function(Offset) toPage) job) {
    final page = pdfium.FPDF_LoadPage(document, number - 1);
    if (page == nullptr) throw const PdfException('PDFium could not open a page.');
    try {
      job(page, placeFinder(pdfium, page, arena));
      _check(pdfium.FPDFPage_GenerateContent(page));
    } finally {
      pdfium.FPDF_ClosePage(page);
    }
  }

  void _text(
    FPDF_PAGE page,
    Offset Function(Offset) toPage,
    FPDF_FONT font,
    TextItem item,
    List<int> codes,
    Offset start,
  ) {
    // The size is part of the matrix, which also keeps the text upright on turned pages.
    final object = pdfium.FPDFPageObj_CreateTextObj(document, font, 1);
    _place(page, object, () {
      final origin = toPage(start);
      final along = toPage(start + Offset(item.size, 0)) - origin, up = toPage(start - Offset(0, item.size)) - origin;
      final matrix = arena<FS_MATRIX>();
      matrix.ref
        ..a = along.dx
        ..b = along.dy
        ..c = up.dx
        ..d = up.dy
        ..e = origin.dx
        ..f = origin.dy;
      final data = arena<Uint32>(codes.length)..asTypedList(codes.length).setAll(0, codes);
      _check(pdfium.FPDFText_SetCharcodes(object, data, codes.length));
      _check(pdfium.FPDFPageObj_SetMatrix(object, matrix));
      _colour(item.colour, (r, g, b) => pdfium.FPDFPageObj_SetFillColor(object, r, g, b, 255));
    });
  }

  void _cover(FPDF_PAGE page, Offset Function(Offset) toPage, Cover cover) {
    final area = cover.area;
    final path = _path([area.topLeft, area.topRight, area.bottomRight, area.bottomLeft].map(toPage));
    _place(page, path, () {
      _check(pdfium.FPDFPath_Close(path));
      _colour(cover.colour, (r, g, b) => pdfium.FPDFPageObj_SetFillColor(path, r, g, b, 255));
      _check(pdfium.FPDFPath_SetDrawMode(path, FPDF_FILLMODE_WINDING, 0));
    });
  }

  void _stroke(FPDF_PAGE page, Offset Function(Offset) toPage, List<Offset> stroke, double width, Color colour) {
    // A single point makes a dot, for example on an i.
    final path = _path([...stroke, if (stroke.length == 1) stroke.first + const Offset(0.01, 0)].map(toPage));
    _place(page, path, () {
      _colour(colour, (r, g, b) => pdfium.FPDFPageObj_SetStrokeColor(path, r, g, b, 255));
      _check(pdfium.FPDFPageObj_SetStrokeWidth(path, width));
      _check(pdfium.FPDFPageObj_SetLineCap(path, FPDF_LINECAP_ROUND));
      _check(pdfium.FPDFPageObj_SetLineJoin(path, FPDF_LINEJOIN_ROUND));
      _check(pdfium.FPDFPath_SetDrawMode(path, FPDF_FILLMODE_NONE, 1));
    });
  }

  FPDF_PAGEOBJECT _path(Iterable<Offset> points) {
    final path = pdfium.FPDFPageObj_CreateNewPath(points.first.dx, points.first.dy);
    if (path == nullptr) _check(0);
    for (final point in points.skip(1)) {
      pdfium.FPDFPath_LineTo(path, point.dx, point.dy);
    }
    return path;
  }

  /// Puts [object] on the page after [prepare] has set it up.
  void _place(FPDF_PAGE page, FPDF_PAGEOBJECT object, void Function() prepare) {
    if (object == nullptr) _check(0);
    try {
      prepare();
    } on Object {
      pdfium.FPDFPageObj_Destroy(object);
      rethrow;
    }
    // The page owns the object from here, also when this fails.
    _check(pdfium.FPDFPage_InsertObject(page, object));
  }

  void _colour(Color colour, int Function(int r, int g, int b) set) {
    int part(double value) => (value * 255).round();
    _check(set(part(colour.r), part(colour.g), part(colour.b)));
  }

  void _check(int result) {
    if (result == 0) throw const PdfException('PDFium could not change the page.');
  }
}
