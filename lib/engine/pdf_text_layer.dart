import 'dart:ffi';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:ffi/ffi.dart';
import 'package:pdfium_dart/pdfium_dart.dart';
import 'package:pdfrx/pdfrx.dart';

import '../ocr/page_text.dart';
import 'pdf_pages.dart';

/// Writes a copy of [source] to [target] with [pages] laid over the pictures as invisible text.
///
/// The pages look the same, and the text can be searched, selected and copied. [font] is the empty font from
/// `assets/fonts/Invisible.ttf`. Its one glyph is half as wide as it is high.
Future<void> writeTextLayer({
  required PageSource source,
  required List<PageText> pages,
  required Uint8List font,
  required String target,
}) async {
  final document = await source.open();
  try {
    final signed = await document.useNativeDocumentHandle((address) {
      final pdfium = getPdfium(modulePath: Pdfrx.pdfiumModulePath);
      final handle = FPDF_DOCUMENT.fromAddress(address);
      using((arena) => _TextLayer(pdfium, handle, arena, font, pages).write());
      return pdfium.FPDF_GetSignatureCount(handle) > 0;
    });
    final file = await File(target).open(mode: FileMode.write);
    try {
      // Adding to the end keeps the signed version inside the file.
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

class _TextLayer {
  _TextLayer(this.pdfium, this.document, this.arena, this.fontData, this.pages);

  final PDFium pdfium;
  final FPDF_DOCUMENT document;
  final Arena arena;
  final Uint8List fontData;
  final List<PageText> pages;

  /// The code for each letter with its signs. Code 0 is kept for missing letters.
  ///
  /// A Sinhala letter and its vowel signs share one code, so no viewer can change their order.
  final Map<String, int> _codes = {};

  void write() {
    for (final page in pages) {
      for (final line in page.lines) {
        for (final word in line.words) {
          for (final letter in word.text.characters) {
            _codes[letter] ??= _codes.length + 1;
          }
        }
      }
    }
    if (_codes.isEmpty) return;
    _codes[' '] ??= _codes.length + 1;
    final font = _loadFont();
    try {
      for (final page in pages) {
        if (page.lines.isNotEmpty) _writePage(page, font);
      }
    } finally {
      pdfium.FPDFFont_Close(font);
    }
  }

  FPDF_FONT _loadFont() {
    final data = arena<Uint8>(fontData.length)..asTypedList(fontData.length).setAll(0, fontData);
    // Every code shows glyph 1, the empty one.
    final glyphs = arena<Uint8>((_codes.length + 1) * 2);
    for (var code = 1; code <= _codes.length; code++) {
      glyphs[code * 2 + 1] = 1;
    }
    final font = pdfium.FPDFText_LoadCidType2Font(
      document,
      data,
      fontData.length,
      _toUnicode().toNativeUtf8(allocator: arena).cast(),
      glyphs,
      (_codes.length + 1) * 2,
    );
    if (font == nullptr) throw const PdfException('PDFium could not load the text font.');
    return font;
  }

  /// The PDF table that turns codes back into text.
  String _toUnicode() {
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
    final entries = _codes.entries.toList();
    // The format allows at most 100 entries in one block.
    for (var start = 0; start < entries.length; start += 100) {
      final block = entries.sublist(start, min(start + 100, entries.length));
      out.writeln('${block.length} beginbfchar');
      for (final MapEntry(key: text, value: code) in block) {
        out.writeln('<${hex(code)}> <${text.codeUnits.map(hex).join()}>');
      }
      out.writeln('endbfchar');
    }
    out.write('endcmap\nCMapName currentdict /CMap defineresource pop\nend\nend\n');
    return out.toString();
  }

  void _writePage(PageText text, FPDF_FONT font) {
    final page = pdfium.FPDF_LoadPage(document, text.number - 1);
    if (page == nullptr) throw const PdfException('PDFium could not open a page.');
    try {
      final toPage = _placeFinder(page);
      // PDFium starts a new line at every object when text runs down the unturned page, so there each line must be one
      // object. Its words are then a little off their places.
      final wholeLines = pdfium.FPDFPage_GetRotation(page) == 3;
      for (final line in text.lines) {
        final (:height, :middleAt) = _shape(line);
        if (wholeLines) {
          final box = line.box;
          _writeWord(page, font, toPage, line.text, box.left, box.right, middleAt(box.center.dx), height);
          continue;
        }
        for (final (i, word) in line.words.indexed) {
          _writeWord(
            page,
            font,
            toPage,
            word.text,
            word.box.left,
            word.box.right,
            middleAt(word.box.center.dx),
            height,
          );
          // Viewers need a real space to copy and find several words together.
          if (i + 1 < line.words.length) {
            final right = max(line.words[i + 1].box.left, word.box.right + height * 0.1);
            _writeWord(page, font, toPage, ' ', word.box.right, right, middleAt(word.box.right), height);
          }
        }
      }
      if (pdfium.FPDFPage_GenerateContent(page) == 0) throw const PdfException('PDFium could not add the text.');
    } finally {
      pdfium.FPDF_ClosePage(page);
    }
  }

  /// One height for the whole line, and a straight middle that follows its slope. Viewers would otherwise take words of
  /// different heights for different lines.
  ({double height, double Function(double x) middleAt}) _shape(ReadLine line) {
    final boxes = [for (final word in line.words) word.box];
    final heights = [for (final box in boxes) box.height]..sort();
    final x = boxes.fold(0.0, (sum, box) => sum + box.center.dx) / boxes.length;
    final y = boxes.fold(0.0, (sum, box) => sum + box.center.dy) / boxes.length;
    var across = 0.0, along = 0.0;
    for (final box in boxes) {
      across += (box.center.dx - x) * (box.center.dy - y);
      along += (box.center.dx - x) * (box.center.dx - x);
    }
    // With few words, the slope would come from tall and low letters only.
    final slope = boxes.length < 4 || along == 0 ? 0.0 : (across / along).clamp(-0.2, 0.2);
    return (height: heights[heights.length ~/ 2], middleAt: (at) => y + (at - x) * slope);
  }

  void _writeWord(
    FPDF_PAGE page,
    FPDF_FONT font,
    Offset Function(Offset) toPage,
    String text,
    double left,
    double right,
    double middle,
    double height,
  ) {
    final codes = [for (final letter in text.characters) _codes[letter]!];
    final object = pdfium.FPDFPageObj_CreateTextObj(document, font, 1);
    if (object == nullptr) throw const PdfException('PDFium could not add the text.');
    final data = arena<Uint32>(codes.length)..asTypedList(codes.length).setAll(0, codes);
    // The font's own units: 1 high and half as wide for each letter. The baseline is a little above the bottom.
    final baseline = middle + height * 0.3;
    final origin = toPage(Offset(left, baseline));
    final along = (toPage(Offset(right, baseline)) - origin) / (codes.length * 0.5);
    final up = toPage(Offset(left, baseline - height)) - origin;
    final matrix = arena<FS_MATRIX>();
    matrix.ref
      ..a = along.dx
      ..b = along.dy
      ..c = up.dx
      ..d = up.dy
      ..e = origin.dx
      ..f = origin.dy;
    if (pdfium.FPDFText_SetCharcodes(object, data, codes.length) == 0 ||
        pdfium.FPDFTextObj_SetTextRenderMode(object, FPDF_TEXT_RENDERMODE.FPDF_TEXTRENDERMODE_INVISIBLE) == 0 ||
        pdfium.FPDFPageObj_SetMatrix(object, matrix) == 0) {
      pdfium.FPDFPageObj_Destroy(object);
      throw const PdfException('PDFium could not add the text.');
    }
    // The page owns the object from here, also when this fails.
    if (pdfium.FPDFPage_InsertObject(page, object) == 0) throw const PdfException('PDFium could not add the text.');
  }

  /// Turns a place on the page as shown into the page's own coordinates, which may be turned or start elsewhere.
  Offset Function(Offset) _placeFinder(FPDF_PAGE page) {
    final width = pdfium.FPDF_GetPageWidthF(page), height = pdfium.FPDF_GetPageHeightF(page);
    final x = arena<Double>(), y = arena<Double>();
    // PDFium takes whole numbers, so three far corners are enough to work out every place between them.
    Offset corner(int left, int top) {
      if (pdfium.FPDF_DeviceToPage(page, 0, 0, 10000, 10000, 0, left, top, x, y) == 0) {
        throw const PdfException('PDFium could not place the text.');
      }
      return Offset(x.value, y.value);
    }

    final start = corner(0, 0);
    final acrossPage = (corner(10000, 0) - start) / width, downPage = (corner(0, 10000) - start) / height;
    return (place) => start + acrossPage * place.dx + downPage * place.dy;
  }
}
