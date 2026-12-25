import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:pdfrx/pdfrx.dart';

import '../engine/old_fonts.dart';
import '../engine/pdf_pages.dart';
import 'page_text.dart';
import 'text_reader.dart';

/// Reads the text of a document, one page at a time.
class ReadingJob extends ChangeNotifier {
  ReadingJob({required this.source, required this.openReader, this.onlyPage});

  final PageSource source;
  final Future<TextReader> Function() openReader;

  /// The one page to read, or null for all.
  final int? onlyPage;

  final List<PageText> _pages = [];
  PdfDocument? _document;
  TextReader? _reader;
  bool _stopped = false, _disposed = false;
  int _total = 0, _current = 0, _withText = 0;
  double _part = 0;
  Object? _error;
  bool _running = true;

  /// Pages with text found so far.
  List<PageText> get pages => List.unmodifiable(_pages);
  PdfDocument? get document => _document;
  bool get running => _running;
  Object? get error => _error;

  /// How many pages this job looks at, and which one of them it is reading, counted from 1.
  int get total => _total;
  int get current => _current;

  /// Pages left alone because they already have text.
  int get withText => _withText;
  double get progress => _total == 0 ? 0 : (_current - 1 + _part) / _total;

  Future<void> run() async {
    try {
      final document = _document = await source.open();
      final reader = _reader = await openReader();
      final numbers = onlyPage == null ? [for (var i = 1; i <= document.pages.length; i++) i] : [onlyPage!];
      _total = numbers.length;
      for (final (i, number) in numbers.indexed) {
        if (_stopped) break;
        _current = i + 1;
        _part = 0;
        _changed();
        await _read(document, document.pages[number - 1], reader);
      }
    } on ReadingStopped {
      // The pages read so far are kept.
    } on Object catch (error) {
      _error = error;
    }
    await _reader?.close();
    _running = false;
    if (_disposed) {
      await _document?.dispose();
    } else {
      _changed();
    }
  }

  Future<void> _read(PdfDocument document, PdfPage page, TextReader reader) async {
    final present = (await page.loadStructuredText()).fullText;
    // Text in an old Sinhala font is only a row of English letters, so such a page is read from its picture.
    if (present.trim().isNotEmpty && !await usesOldSinhalaFont(document, page)) {
      _withText++;
      return;
    }
    final dotsPerInch = readingResolution(page.width, page.height);
    final image = await page.render(
      fullWidth: page.width * dotsPerInch / 72,
      fullHeight: page.height * dotsPerInch / 72,
      backgroundColor: 0xffffffff,
      annotationRenderingMode: PdfAnnotationRenderingMode.none,
    );
    if (image == null) throw StateError('Page ${page.pageNumber} could not be drawn');
    final List<ReadLine> lines;
    final watch = Stopwatch()..start();
    try {
      if (_stopped) return;
      lines = await reader.read(
        PagePicture(image.pixels, image.width, image.height, dotsPerInch: dotsPerInch),
        onProgress: (part) {
          _part = part;
          _changed();
        },
      );
    } finally {
      image.dispose();
    }
    if (lines.isNotEmpty) _pages.add(PageText(page.pageNumber, lines, time: watch.elapsed));
  }

  /// Ends the work after what is read so far.
  void stop() {
    _stopped = true;
    _reader?.stop();
  }

  /// Replaces one line with the user's correction. A line without words is removed.
  void correct(PageText page, int line, String text) {
    final index = _pages.indexOf(page);
    final fixed = page.lines[line].corrected(text);
    _pages[index] = PageText(page.number, [
      for (final (i, old) in page.lines.indexed)
        if (i != line) old else if (fixed.words.isNotEmpty) fixed,
    ], time: page.time);
    _changed();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    stop();
    if (!_running) unawaited(_document?.dispose());
    super.dispose();
  }
}

/// 300 dots per inch, which Tesseract expects, or less for a page so large that it would need too much memory.
int readingResolution(double width, double height) {
  const mostPixels = 12000000;
  return min(300, (sqrt(mostPixels / (width * height)) * 72).floor()).clamp(1, 300);
}
