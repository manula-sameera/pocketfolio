import 'dart:typed_data';

import 'page_text.dart';

/// A page to read, as pixels of four bytes: three colours and one that is not used.
class PagePicture {
  const PagePicture(this.pixels, this.width, this.height, {required this.dotsPerInch});

  final Uint8List pixels;
  final int width, height;
  final int dotsPerInch;
}

/// Stops a page that is being read.
class ReadingStopped implements Exception {
  const ReadingStopped();
}

/// Reads text from pictures. [TesseractReader] does it alone, and [SinhalaReader] with our own model.
abstract interface class TextReader {
  /// Word positions are in points, for a page that is `72 / dotsPerInch` times the picture's size.
  ///
  /// Reports progress from 0 to 1. Throws [ReadingStopped] after [stop].
  Future<List<ReadLine>> read(PagePicture picture, {void Function(double progress)? onProgress});

  /// Ends the page that is being read, if any.
  void stop();

  Future<void> close();
}
