import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

import '../engine/page_image.dart';
import 'columns.dart';
import 'page_text.dart';
import 'text_reader.dart';

/// Tesseract, through the small library in `native/ocr/`.
///
/// The work runs away from the main thread. The engine is a native object that any isolate can use, one at a time.
class TesseractReader implements TextReader {
  TesseractReader._(this._engine);

  /// Loads `<language>.traineddata` for each of [languages] from [folder]. Throws a [FileSystemException] if that fails.
  static Future<TesseractReader> open(String folder, List<String> languages) async {
    final names = languages.join('+');
    final engine = await Isolate.run(
      () => using((arena) {
        return _open(folder.toNativeUtf8(allocator: arena), names.toNativeUtf8(allocator: arena)).address;
      }),
    );
    if (engine == 0) throw FileSystemException('The language files could not be used: $names', folder);
    return TesseractReader._(engine);
  }

  int _engine;

  /// Progress, then whether to stop. The engine reads and writes these while it works.
  final Pointer<Int32> _watch = calloc<Int32>(2);
  Future<void> _last = Future.value();

  @override
  Future<List<ReadLine>> read(PagePicture picture, {void Function(double progress)? onProgress}) async {
    if (_engine == 0) throw StateError('The reader is closed.');
    _watch[0] = 0;
    _watch[1] = 0;
    final work = _read(_engine, _watch.address, picture);
    _last = work.then((_) {}, onError: (_) {});
    final timer = onProgress == null
        ? null
        : Timer.periodic(const Duration(milliseconds: 250), (_) => onProgress(_watch[0] / 100));
    try {
      final table = await work;
      if (_watch[1] != 0) throw const ReadingStopped();
      if (table == null) throw const FormatException('The page could not be read.');
      return separateColumns(parseWords(table, 72 / picture.dotsPerInch));
    } finally {
      timer?.cancel();
    }
  }

  @override
  void stop() {
    // The memory is gone once the reader is closed.
    if (_engine != 0) _watch[1] = 1;
  }

  @override
  Future<void> close() async {
    if (_engine == 0) return;
    stop();
    final engine = Pointer<Void>.fromAddress(_engine);
    _engine = 0;
    await _last;
    _close(engine);
    calloc.free(_watch);
  }
}

/// Outside the class, so that nothing of it is sent to the other isolate.
Future<String?> _read(int engine, int watch, PagePicture picture) {
  final PagePicture(:pixels, :width, :height, :dotsPerInch) = picture;
  return Isolate.run(() {
    final grey = malloc<Uint8>(width * height);
    try {
      // Shadows and uneven light on photographs hide a part of the text from Tesseract.
      final page = PageImage(width, height, pixels);
      applyLook(page, ScanLook.grey);
      final out = grey.asTypedList(width * height);
      for (var i = 0, from = 0; i < out.length; i++, from += 4) {
        out[i] = page.data[from];
      }
      final progress = Pointer<Int32>.fromAddress(watch);
      const oneColumnOfMixedSizes = 4;
      final text = _readPage(
        Pointer.fromAddress(engine),
        grey,
        width,
        height,
        dotsPerInch,
        oneColumnOfMixedSizes,
        progress,
        progress + 1,
      );
      if (text == nullptr) return null;
      try {
        return text.toDartString();
      } finally {
        _freeText(text);
      }
    } finally {
      malloc.free(grey);
    }
  });
}

/// Turns the engine's table, described in `pocketfolio_ocr.h`, into lines of words.
List<ReadLine> parseWords(String table, double pointsPerPixel) {
  final lines = <ReadLine>[];
  var words = <ReadWord>[];
  int? line, paragraph, lastParagraph;
  void finish() {
    if (words.isEmpty) return;
    lines.add(ReadLine(words, startsParagraph: paragraph != lastParagraph));
    lastParagraph = paragraph;
    words = [];
  }

  for (final row in table.split('\n')) {
    final cells = row.split('\t');
    if (cells.length < 9) continue;
    // Tesseract adds invisible joiners after some Sinhala words, which would break search and copying.
    final text = cells.sublist(8).join(' ').replaceAll('\u200C', '').trim();
    if (text.isEmpty) continue;
    final numbers = [for (final cell in cells.take(8)) int.parse(cell)];
    if (numbers[2] != line) finish();
    paragraph = numbers[1];
    line = numbers[2];
    final box = Rect.fromLTRB(
      numbers[3] * pointsPerPixel,
      numbers[4] * pointsPerPixel,
      numbers[5] * pointsPerPixel,
      numbers[6] * pointsPerPixel,
    );
    if (!box.isEmpty) words.add(ReadWord(text, box, certainty: numbers[7]));
  }
  finish();
  return lines;
}

final _library = DynamicLibrary.open(ocrLibraryPath);

/// Where the engine is. Tests set `POCKETFOLIO_OCR_LIBRARY`, because they do not run inside the built app.
String get ocrLibraryPath {
  if (Platform.environment['POCKETFOLIO_OCR_LIBRARY'] case final path?) return path;
  if (Platform.isAndroid) return 'libpocketfolio_ocr.so';
  final folder = p.dirname(Platform.resolvedExecutable);
  return Platform.isWindows ? p.join(folder, 'pocketfolio_ocr.dll') : p.join(folder, 'lib', 'libpocketfolio_ocr.so');
}

final _open = _library.lookupFunction<_Open, _Open>('pf_ocr_open');
final _readPage = _library.lookupFunction<_ReadNative, _ReadDart>('pf_ocr_read');
final _freeText = _library.lookupFunction<Void Function(Pointer<Utf8>), void Function(Pointer<Utf8>)>(
  'pf_ocr_free_text',
);
final _close = _library.lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>('pf_ocr_close');

typedef _Open = Pointer<Void> Function(Pointer<Utf8> folder, Pointer<Utf8> languages);
typedef _ReadNative = Pointer<Utf8> Function(
  Pointer<Void> engine,
  Pointer<Uint8> pixels,
  Int32 width,
  Int32 height,
  Int32 dotsPerInch,
  Int32 layout,
  Pointer<Int32> progress,
  Pointer<Int32> cancel,
);
typedef _ReadDart = Pointer<Utf8> Function(
  Pointer<Void> engine,
  Pointer<Uint8> pixels,
  int width,
  int height,
  int dotsPerInch,
  int layout,
  Pointer<Int32> progress,
  Pointer<Int32> cancel,
);
