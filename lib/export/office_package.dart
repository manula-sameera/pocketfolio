import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';

/// A Word, Excel or zip file that is written part by part, so that pictures do not pile up in memory.
class OfficePackage {
  OfficePackage(String path) : _zip = ZipFileEncoder()..create(path);

  final ZipFileEncoder _zip;

  void addText(String name, String text) => _add(name, utf8.encode(text), compress: true);

  /// Pictures are compressed already.
  void addPicture(String name, Uint8List bytes) => _add(name, bytes, compress: false);

  void addBytes(String name, Uint8List bytes) => _add(name, bytes, compress: true);

  void _add(String name, Uint8List bytes, {required bool compress}) => _zip.addArchiveFile(
    ArchiveFile.bytes(name, bytes)..compression = compress ? CompressionType.deflate : CompressionType.none,
  );

  Future<void> close() => _zip.close();
}

const xmlStart = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n';

/// Text that can stand in XML. Control characters are not allowed there at all.
String xmlText(String text) => text
    .replaceAll(RegExp('[\u0000-\u0008\u000B\u000C\u000E-\u001F\uFFFE\uFFFF]'), '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');
