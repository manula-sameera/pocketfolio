import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';

import '../engine/page_content.dart';
import '../engine/page_reader.dart';
import '../engine/pdf_pages.dart';
import 'excel.dart';
import 'export_fonts.dart';
import 'html.dart';
import 'markdown.dart';
import 'page_flow.dart';
import 'office_package.dart';
import 'word_exact.dart';
import 'word_flow.dart';

enum ExportFormat { word, excel, images, html, markdown, pdf }

/// How a Word or HTML file is built.
enum ExportLayout { exact, easy }

/// What the user wants to export, and how.
@immutable
class ExportRequest {
  const ExportRequest({
    required this.source,
    required this.name,
    required this.pages,
    required this.pageCount,
    required this.format,
    this.layout = ExportLayout.exact,
    this.png = false,
    required this.pageName,
  });

  final PageSource source;

  /// The document's name without an ending.
  final String name;

  /// Counted from 1.
  final List<int> pages;

  /// How many pages the document has.
  final int pageCount;
  final ExportFormat format;
  final ExportLayout layout;

  /// For pictures: PNG in place of JPEG.
  final bool png;

  /// The name for a page, as on the sheets of an Excel file.
  final String Function(int number) pageName;
}

/// Writes one exported file, page by page.
class ExportJob extends ChangeNotifier {
  ExportJob(this.request);

  final ExportRequest request;
  var _done = 0;
  var _stopped = false;
  var _disposed = false;

  /// How many pages are finished.
  int get done => _done;

  void stop() => _stopped = true;

  /// Writes the file into [folder] and returns it, or null if the user stopped the work.
  Future<File?> run(Directory folder) async {
    final base = p.join(folder.path, 'export');
    return switch (request.format) {
      ExportFormat.pdf => _pdf('$base.pdf'),
      ExportFormat.images => _images(base),
      _ => _document(base),
    };
  }

  /// False if the work was stopped.
  Future<bool> _eachPage(Future<void> Function(int number) write) async {
    for (final number in request.pages) {
      if (_stopped) return false;
      await write(number);
      _done++;
      if (!_disposed) notifyListeners();
      // Lets the screen draw in between.
      await Future<void>.delayed(Duration.zero);
    }
    return !_stopped;
  }

  Future<File?> _document(String base) async {
    final ExportRequest(:source, :format, :layout, :name, :pageName) = request;
    final fonts = await ExportFonts.load();
    final exact = layout == ExportLayout.exact;
    try {
      final reader = await PageReader.open(source);
      Future<PageContent> read(int number) async {
        final found = await reader.read(number);
        if (exact && (format == ExportFormat.word || format == ExportFormat.html)) return found;
        final page = PageContent(number: number, size: found.size, graphics: found.graphics, lines: found.wantedLines);
        // Cells of a sheet keep their place, so labels stay on their diagrams there.
        return format == ExportFormat.excel ? page : reader.withPictures(page, findFigures(page));
      }

      try {
        switch (format) {
          case ExportFormat.word when exact:
            final writer = ExactWordWriter('$base.docx', fonts);
            final whole = await _eachPage((number) async => writer.addPage(await read(number)));
            await writer.close();
            return whole ? File('$base.docx') : null;
          case ExportFormat.word:
            final writer = FlowWordWriter('$base.docx', fonts);
            final whole = await _eachPage((number) async => writer.addPage(await read(number)));
            await writer.close();
            return whole ? File('$base.docx') : null;
          case ExportFormat.excel:
            final writer = ExcelWriter('$base.xlsx', fonts, pageName);
            final whole = await _eachPage((number) async => writer.addPage(await read(number)));
            await writer.close();
            return whole ? File('$base.xlsx') : null;
          case ExportFormat.html:
            final writer = HtmlWriter('$base.html', fonts, title: name, exact: exact);
            final whole = await _eachPage((number) async => writer.addPage(await read(number)));
            await writer.close();
            return whole ? File('$base.html') : null;
          default:
            final writer = MarkdownWriter(base, name);
            final whole = await _eachPage((number) async => writer.addPage(await read(number)));
            final file = await writer.close();
            return whole ? file : null;
        }
      } finally {
        await reader.close();
      }
    } finally {
      fonts.dispose();
    }
  }

  Future<File?> _pdf(String path) async {
    final ExportRequest(:source, :pages, :pageCount) = request;
    if (pages.length == pageCount) {
      // The whole document stays exactly as it is, with its signatures and password.
      await File(source.path).copy(path);
      _done = pageCount;
      return File(path);
    }
    await writePages(base: source, picks: [for (final page in pages) PagePick(source, page)], target: path);
    _done = pages.length;
    return _stopped ? null : File(path);
  }

  Future<File?> _images(String base) async {
    final ExportRequest(:source, :pages, :png, :name) = request;
    final ending = png ? 'png' : 'jpg';
    final document = await source.open();
    final single = pages.length == 1;
    final zip = single ? null : OfficePackage('$base.zip');
    var whole = false;
    try {
      final digits = '${pages.last}'.length;
      whole = await _eachPage((number) async {
        final bytes = await _picture(document.pages[number - 1], png: png);
        if (zip == null) {
          await File('$base.$ending').writeAsBytes(bytes);
        } else {
          zip.addPicture('$name-${'$number'.padLeft(digits, '0')}.$ending', bytes);
        }
      });
    } finally {
      await zip?.close();
      await document.dispose();
    }
    return whole ? File(single ? '$base.$ending' : '$base.zip') : null;
  }

  static Future<Uint8List> _picture(PdfPage page, {required bool png}) async {
    // 200 dots for each inch, and less for posters, which would not fit into a phone's memory.
    final scale = min(200 / 72, 5000 / max(page.width, page.height));
    final image = await page.render(
      fullWidth: page.width * scale,
      fullHeight: page.height * scale,
      backgroundColor: 0xffffffff,
      annotationRenderingMode: PdfAnnotationRenderingMode.annotationAndForms,
    );
    if (image == null) throw StateError('Page ${page.pageNumber} could not be drawn');
    final width = image.width, height = image.height;
    final pixels = Uint8List.fromList(image.pixels);
    image.dispose();
    return Isolate.run(() {
      final picture = img.Image.fromBytes(
        width: width,
        height: height,
        bytes: pixels.buffer,
        numChannels: 4,
        order: img.ChannelOrder.bgra,
      );
      return png ? img.encodePng(picture.convert(numChannels: 3), level: 4) : img.encodeJpg(picture, quality: 90);
    });
  }

  @override
  void dispose() {
    _disposed = true;
    stop();
    super.dispose();
  }
}
