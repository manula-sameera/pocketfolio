import 'dart:io';
import 'dart:ui' as ui;

import 'package:pdfrx/pdfrx.dart';

/// Basic facts about a PDF, read when it is added to the library.
class PdfInfo {
  const PdfInfo({this.pageCount, this.locked = false});

  /// Null when the file is locked.
  final int? pageCount;
  final bool locked;
}

/// Reads a PDF and writes a small picture of its first page to [thumbnailPath].
typedef PdfInspector = Future<PdfInfo> Function(String path, String thumbnailPath);

const _thumbnailWidth = 360;

/// The real [PdfInspector]. Throws a [PdfException] if the file is not a usable PDF.
Future<PdfInfo> inspectPdf(String path, String thumbnailPath) async {
  await pdfrxFlutterInitialize();
  final PdfDocument document;
  try {
    // Progressive loading reads only the first page, so large files stay cheap.
    document = await PdfDocument.openFile(path, useProgressiveLoading: true);
  } on PdfPasswordException {
    return const PdfInfo(locked: true);
  }
  try {
    final page = document.pages.first;
    final height = _thumbnailWidth * page.height / page.width;
    final image = await page.renderForDisplay(
      fullWidth: _thumbnailWidth.toDouble(),
      fullHeight: height,
      backgroundColor: 0xFFFFFFFF,
    );
    if (image != null) {
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        if (bytes != null) await File(thumbnailPath).writeAsBytes(bytes.buffer.asUint8List());
      } finally {
        image.dispose();
      }
    }
    return PdfInfo(pageCount: document.pages.length);
  } finally {
    await document.dispose();
  }
}
