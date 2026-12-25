import 'dart:io';

import 'package:pdfrx/pdfrx.dart';

/// Writes [document] to a new file at [target].
///
/// With [keepSigned], changes are added at the end, which keeps the signed version inside the file. Other files are
/// written afresh, without what was removed.
Future<void> saveDocument(PdfDocument document, String target, {bool keepSigned = false}) async {
  final file = await File(target).open(mode: FileMode.write);
  try {
    await document.saveTo((bytes, _) async {
      await file.writeFrom(bytes);
      return bytes.length;
    }, incremental: keepSigned);
    await file.flush();
  } finally {
    await file.close();
  }
}
