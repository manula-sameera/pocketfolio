import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:pdfium_dart/pdfium_dart.dart';
import 'package:pdfrx/pdfrx.dart';

/// Families from before Unicode. They draw Sinhala, but the letters stored in the file are English ones.
final _oldFamilies = RegExp(
  '^(FM[A-Z][a-z]|DL[A-Z][a-z]|DLKIDURU|Kaputa(?!Unicode)|Matara|AjithNew|AMS[A-Z]|Lankanatha|AKandy|Sandaya|Thibus)',
);

/// True for the name of an old Sinhala font, for example `ABCDEF+FMAbhayax` or `DL-Manel`.
bool isOldSinhalaFont(String name) =>
    _oldFamilies.hasMatch(name.replaceFirst(RegExp(r'^[A-Z]{6}\+'), '').replaceAll(RegExp('[ _-]'), ''));

/// True if [page] shows Sinhala in a font from before Unicode, so that search and copying give meaningless letters.
Future<bool> usesOldSinhalaFont(PdfDocument document, PdfPage page) async {
  final text = (await page.loadStructuredText()).fullText;
  if (text.trim().isEmpty) return false;
  return document.useNativeDocumentHandle((address) {
    final pdfium = getPdfium(modulePath: Pdfrx.pdfiumModulePath);
    final native = pdfium.FPDF_LoadPage(FPDF_DOCUMENT.fromAddress(address), page.pageNumber - 1);
    if (native == nullptr) return false;
    try {
      return using((arena) {
        final seen = <int>{};
        bool check(FPDF_PAGEOBJECT object, int depth) {
          switch (pdfium.FPDFPageObj_GetType(object)) {
            case FPDF_PAGEOBJ_TEXT:
              final font = pdfium.FPDFTextObj_GetFont(object);
              return font != nullptr && seen.add(font.address) && isOldSinhalaFont(fontName(pdfium, font, arena));
            case FPDF_PAGEOBJ_FORM when depth < 5:
              final count = pdfium.FPDFFormObj_CountObjects(object);
              for (var i = 0; i < count; i++) {
                if (check(pdfium.FPDFFormObj_GetObject(object, i), depth + 1)) return true;
              }
          }
          return false;
        }

        final count = pdfium.FPDFPage_CountObjects(native);
        for (var i = 0; i < count; i++) {
          if (check(pdfium.FPDFPage_GetObject(native, i), 0)) return true;
        }
        return false;
      });
    } finally {
      pdfium.FPDF_ClosePage(native);
    }
  });
}

String fontName(PDFium pdfium, FPDF_FONT font, Arena arena) {
  const size = 256;
  final buffer = arena<Char>(size);
  final length = pdfium.FPDFFont_GetBaseFontName(font, buffer, size);
  return length == 0 || length > size ? '' : buffer.cast<Utf8>().toDartString();
}
