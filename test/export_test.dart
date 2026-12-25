import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';
import 'package:pocketfolio/engine/page_content.dart';
import 'package:pocketfolio/engine/page_items.dart';
import 'package:pocketfolio/engine/page_reader.dart';
import 'package:pocketfolio/engine/pdf_items.dart';
import 'package:pocketfolio/engine/pdf_pages.dart';
import 'package:pocketfolio/engine/pdf_text_layer.dart';
import 'package:pocketfolio/engine/text/text_fonts.dart';
import 'package:pocketfolio/export/excel.dart';
import 'package:pocketfolio/export/export_job.dart';
import 'package:pocketfolio/export/export_sheet.dart';
import 'package:pocketfolio/export/page_flow.dart';
import 'package:pocketfolio/export/page_tables.dart';
import 'package:pocketfolio/export/save_file.dart';
import 'package:pocketfolio/l10n/app_localizations.dart';
import 'package:pocketfolio/ocr/page_text.dart';
import 'package:pocketfolio/theme.dart';
import 'package:xml/xml.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const report = PageSource('test/data/report.pdf');
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('pocketfolio');
    Pdfrx.cacheDirectoryPath = root.path;
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<PageContent> read(PageSource source, int page) async {
    final reader = await PageReader.open(source);
    try {
      return await reader.read(page);
    } finally {
      await reader.close();
    }
  }

  Future<File?> export(
    ExportFormat format, {
    PageSource source = report,
    List<int> pages = const [1, 2],
    ExportLayout layout = ExportLayout.exact,
    bool png = false,
    void Function(ExportJob job)? onStart,
  }) {
    final job = ExportJob(
      ExportRequest(
        source: source,
        name: 'report',
        pages: pages,
        pageCount: 2,
        format: format,
        layout: layout,
        png: png,
        pageName: (number) => 'Page $number',
      ),
    );
    addTearDown(job.dispose);
    onStart?.call(job);
    return job.run(root);
  }

  Archive unzip(File file) => ZipDecoder().decodeBytes(file.readAsBytesSync());
  XmlDocument part(Archive archive, String name) =>
      XmlDocument.parse(utf8.decode(archive.findFile(name)!.readBytes()!));
  String textOf(XmlNode node) => node.findAllElements('w:t').map((text) => text.innerText).join();

  /// Every part must be valid XML, and every file it links to must be there.
  void checkPackage(Archive archive) {
    for (final file in archive.files.where((file) => RegExp(r'\.(xml|rels)$').hasMatch(file.name))) {
      final document = part(archive, file.name);
      if (!file.name.endsWith('.rels')) continue;
      final folder = p.url.dirname(p.url.dirname(file.name));
      for (final link in document.findAllElements('Relationship')) {
        final target = p.url.normalize(p.url.join(folder, link.getAttribute('Target')));
        expect(archive.findFile(target), isNotNull, reason: '$target from ${file.name}');
      }
    }
  }

  /// Puts Sinhala text on the first page.
  Future<PageSource> withSinhala(String text) async {
    Uint8List font(String weight) => File('assets/fonts/NotoSansSinhala-$weight.ttf').readAsBytesSync();
    final TextFonts fonts = (regular: font('Regular'), bold: font('Bold'));
    final loader = FontLoader(TextItem.fontFamily)..addFont(Future.value(ByteData.sublistView(fonts.regular)));
    await loader.load();
    final target = p.join(root.path, 'sinhala.pdf');
    await writeItems(
      source: report,
      items: [TextItem(1, place: const Offset(40, 350), width: 300, text: text, size: 14)],
      fonts: fonts,
      target: target,
    );
    return PageSource(target);
  }

  group('reading a page', () {
    test('finds lines with their place, look and raised letters', () async {
      final page = await read(report, 1);
      expect(page.size, const Size(420, 595));
      final title = page.lines.first;
      expect((title.text, title.size, title.runs.single.style.bold), ('Tea report', 20, true));
      expect(title.start, closeTo(40, 0.1));
      expect(title.baseline, closeTo(55, 0.1));
      expect(page.lines[1].runs.single.style.serif, isTrue);
      final power = page.lines.singleWhere((line) => line.text == '102');
      expect(power.runs.map((run) => (run.text, run.style.size)), [('10', 11), ('2', 7)]);
      expect(power.runs.last.style.rise, closeTo(4, 0.1));
      final circle = page.graphics.whereType<ShapeGraphic>().last;
      expect((circle.fill, circle.isBox), (const Color(0xFFF5B82E), false));
      expect(circle.area.center.dx, closeTo(320, 0.1));
    });

    test('keeps turned text as a picture', () async {
      final page = await read(report, 2);
      expect(page.lines.any((line) => line.text.contains('Turned')), isFalse);
      final picture = page.graphics.single as PictureGraphic;
      expect((picture.hasText, picture.area.contains(const Offset(210, 285))), (true, true));
    });

    test('tells text on the page from hidden text and no text', () async {
      expect(await findTextKind(report, [1, 2]), TextKind.visible);
      const form = PageSource('test/data/form.pdf');
      expect(await findTextKind(form, [2]), TextKind.none);
      final target = p.join(root.path, 'read.pdf');
      await writeTextLayer(
        source: form,
        pages: const [
          PageText(2, [
            ReadLine([
              ReadWord('hidden', Rect.fromLTRB(20, 200, 60, 212)),
              ReadWord('words', Rect.fromLTRB(64, 200, 100, 212)),
            ]),
          ]),
        ],
        font: File('assets/fonts/Invisible.ttf').readAsBytesSync(),
        target: target,
      );
      final scan = PageSource(target);
      expect(await findTextKind(scan, [2]), TextKind.hidden);
      // The page looks the same without the words, but they are what can be edited.
      for (final (layout, expected) in [(ExportLayout.exact, false), (ExportLayout.easy, true)]) {
        final archive = unzip((await export(ExportFormat.word, source: scan, pages: [2], layout: layout))!);
        expect(textOf(part(archive, 'word/document.xml')).contains('hidden words'), expected);
      }
    });

    test('keeps Sinhala whole and in order', () async {
      const text = 'ශ්‍රී ලංකාවේ ක්‍ෂේත්‍රය සහ කෝපි';
      final page = await read(await withSinhala(text), 1);
      expect(page.lines.map((line) => line.text), contains(text));
    });
  });

  group('finding the structure', () {
    test('a table with drawn lines keeps cells, spans, colours and borders', () async {
      final table = findTables(await read(report, 1)).single;
      String cell(int row, int column) =>
          table.cells.singleWhere((cell) => cell.row == row && cell.column == column).lines.map((l) => l.text).join();
      expect((table.rows.length - 1, table.columns.length - 1), (4, 3));
      expect([for (var c = 0; c < 3; c++) cell(1, c)], ['High', '1,200', '45%']);
      final wide = table.cells.singleWhere((cell) => cell.row == 3 && cell.column == 0);
      expect((wide.columnSpan, wide.lines.single.text), (2, 'All of the island'));
      final first = table.cells.first;
      expect((first.fill, first.top!.colour), (const Color(0xFFDCEBE8), const Color(0xFF0B5D57)));
      expect(cellSide(table.cells.singleWhere((cell) => cell.row == 1 && cell.column == 1)), TextSide.right);
    });

    test('text that only lines up is a table too', () {
      TextLine line(String text, double left, double y) {
        const look = (
          font: 'Helvetica',
          serif: false,
          fixed: false,
          size: 10.0,
          bold: false,
          italic: false,
          colour: Colors.black,
          rise: 0.0,
        );
        return TextLine(
          [
            TextRun([
              for (final (i, letter) in text.split('').indexed)
                (text: letter, left: left + i * 5, right: left + i * 5 + 5),
            ], look),
          ],
          box: Rect.fromLTWH(left, y - 8, text.length * 5, 10),
          start: left,
          baseline: y,
          invisible: false,
        );
      }

      final page = PageContent(
        number: 1,
        size: const Size(400, 600),
        graphics: const [],
        lines: [
          for (var row = 0; row < 4; row++) ...[
            line('Name $row', 40, 100 + row * 15),
            line('$row.50', 200, 100 + row * 15),
          ],
          line('A line of text below the table that is much longer', 40, 220),
        ],
      );
      final table = findTables(page).single;
      expect((table.rows.length - 1, table.columns.length - 1), (4, 2));
    });

    test('a diagram with its labels is one picture, but a table or a lone shape is not', () async {
      expect(findFigures(await read(report, 1)), isEmpty);
      final reader = await PageReader.open(report);
      final first = await reader.read(1);
      final circle = first.graphics.whereType<ShapeGraphic>().last;
      ShapeGraphic moved(double x) => ShapeGraphic(
        circle.area.shift(Offset(x, -30)),
        steps: circle.steps,
        fill: null,
        stroke: Colors.black,
        lineWidth: 1,
        dashes: const [],
        evenOdd: false,
      );
      final label = first.lines.singleWhere((line) => line.text == '102');
      final page = PageContent(
        number: 1,
        size: first.size,
        graphics: [for (var i = 0; i < 3; i++) moved(-260.0 + i * 43)],
        lines: [label, first.lines.first],
      );
      final area = findFigures(page).single;
      expect(area.contains(label.box.center), isTrue);
      final joined = await reader.withPictures(page, [area]);
      expect(joined.lines, [first.lines.first]);
      expect((joined.graphics.single as PictureGraphic).hasText, isTrue);
      await reader.close();
    });

    test('a hidden line does not make a page a scan', () async {
      final page = await read(report, 1);
      final last = page.lines.last;
      final hidden = TextLine(last.runs, box: last.box, start: last.start, baseline: last.baseline, invisible: true);
      PageContent withLines(List<TextLine> lines) =>
          PageContent(number: 1, size: page.size, graphics: page.graphics, lines: lines);
      final normal = withLines([...page.lines, hidden]);
      expect((normal.isScan, normal.wantedLines.length), (false, page.lines.length));
      final scan = withLines([hidden]);
      expect(scan.isScan, isTrue);
      expect(scan.wantedLines, [hidden]);
    });

    test('columns below a part as wide as the page are found', () async {
      final page = await read(report, 2);
      final line = page.lines.first;
      final wide = [
        for (var i = 0; i < 14; i++)
          TextLine(
            line.runs,
            box: Rect.fromLTRB(40, -200.0 + i * 13, 380, -190.0 + i * 13),
            start: 40,
            baseline: -192.0 + i * 13,
            invisible: false,
          ),
      ];
      final flow = findFlow(
        PageContent(number: 2, size: page.size, graphics: const [], lines: [...wide, ...page.lines]),
      );
      expect(flow.blocks.last, isA<ColumnsBlock>());
      expect(flow.blocks.first, isA<Paragraph>());
    });

    test('paragraphs, headings, lists and columns are found', () async {
      final first = findFlow(await read(report, 1)).blocks;
      final paragraphs = first.whereType<Paragraph>().toList();
      expect((paragraphs[0].text, paragraphs[0].level), ('Tea report', 1));
      expect(paragraphs[1].text, startsWith('Tea is grown at three heights on the island. Each one gives the leaf'));
      expect(paragraphs[1].text, endsWith('the high kind.'));
      expect(
        [
          for (final paragraph in paragraphs)
            if (paragraph.marker != null) (paragraph.marker!.text, paragraph.text),
        ],
        [('•', 'First point'), ('•', 'Second point'), ('1.', 'Step one'), ('2.', 'Step two')],
      );
      expect(first.whereType<TableBlock>(), hasLength(1));

      final columns = findFlow(await read(report, 2)).blocks.whereType<ColumnsBlock>().single.columns;
      expect(columns, hasLength(2));
      final right = columns.last.blocks.whereType<Paragraph>().map((paragraph) => paragraph.text).join(' ');
      expect((right.contains('Left'), right.startsWith('Right column, line 1 ')), (false, true));
    });
  });

  test('only certain numbers become numbers, and they keep their look', () {
    expect(readNumber('1,250.50'), ('1250.50', '#,##0.00;-#,##0.00'));
    expect(readNumber('45%')!.$1, '0.45');
    expect(readNumber('7.5%'), ('0.075', '0.0%;-0.0%'));
    expect(readNumber('(300.50)'), ('-300.50', '0.00;(0.00)'));
    expect(readNumber('-12')!.$1, '-12');
    expect(readNumber('Rs. 1,200'), ('1200', '"Rs. "#,##0;-"Rs. "#,##0'));
    for (final text in ['007', '2026-12-25', '0771234567', '12 34', '1,20', '12345678901234567', 'A1', '(5', '']) {
      expect(readNumber(text), isNull, reason: text);
    }
  });

  group('Word', () {
    test('exact layout puts every line where the PDF has it', () async {
      final archive = unzip((await export(ExportFormat.word))!);
      checkPackage(archive);
      final document = part(archive, 'word/document.xml');
      final size = document.findAllElements('w:pgSz').first;
      expect((size.getAttribute('w:w'), size.getAttribute('w:h')), ('8400', '11900'));
      final title = document.findAllElements('wp:anchor').firstWhere((anchor) => textOf(anchor) == 'Tea report');
      final [left, top] = [
        for (final offset in title.findAllElements('wp:posOffset')) int.parse(offset.innerText) / 12700,
      ];
      expect(left, closeTo(40, 1));
      // The font leaves this much room above the line.
      expect(top + 20 * 0.938, closeTo(55, 0.1));
      expect(textOf(document), contains('Right column, line 10 of the text'));
      expect(archive.findFile('word/fonts/font1.odttf'), isNull);
    });

    test('easy layout has real headings, lists, tables and columns', () async {
      final archive = unzip((await export(ExportFormat.word, layout: ExportLayout.easy))!);
      checkPackage(archive);
      final document = part(archive, 'word/document.xml');
      final heading = document
          .findAllElements('w:p')
          .firstWhere((paragraph) => paragraph.findAllElements('w:pStyle').isNotEmpty);
      expect(textOf(heading), 'Tea report');
      expect(document.findAllElements('w:numId').map((id) => id.getAttribute('w:val')), ['1', '1', '2', '2']);
      final table = document.findAllElements('w:tbl').single;
      expect(table.findAllElements('w:tr'), hasLength(4));
      expect(table.findAllElements('w:gridSpan').single.getAttribute('w:val'), '2');
      expect([for (final columns in document.findAllElements('w:cols')) columns.getAttribute('w:num')], ['2']);
    });

    test('Sinhala text travels with its font', () async {
      const text = 'ශ්‍රී ලංකාවේ ක්‍ෂේත්‍රය';
      final source = await withSinhala(text);
      for (final layout in ExportLayout.values) {
        final archive = unzip((await export(ExportFormat.word, source: source, layout: layout))!);
        checkPackage(archive);
        expect(textOf(part(archive, 'word/document.xml')), contains(text));
        final key = part(archive, 'word/fontTable.xml').findAllElements('w:embedRegular').single;
        final digits = key.getAttribute('w:fontKey')!.replaceAll(RegExp('[{}-]'), '');
        final mask = [for (var i = 30; i >= 0; i -= 2) int.parse(digits.substring(i, i + 2), radix: 16)];
        final font = archive.findFile('word/fonts/font1.odttf')!.readBytes()!;
        for (var i = 0; i < 32; i++) {
          font[i] ^= mask[i % 16];
        }
        expect(font, File('assets/fonts/NotoSansSinhala-Regular.ttf').readAsBytesSync());
      }
    });
  });

  test('Excel keeps cells, numbers, widths and merged cells', () async {
    final archive = unzip((await export(ExportFormat.excel))!);
    checkPackage(archive);
    final names = part(archive, 'xl/workbook.xml').findAllElements('sheet').map((sheet) => sheet.getAttribute('name'));
    expect(names, ['Page 1', 'Page 2']);
    final sheet = part(archive, 'xl/worksheets/sheet1.xml');
    XmlElement withText(String text) => sheet.findAllElements('c').firstWhere((cell) => cell.innerText == text);
    expect(withText('1200').getAttribute('t'), isNull);
    expect(withText('0.45').getAttribute('t'), isNull);
    expect(withText('-300.50').getAttribute('t'), isNull);
    expect(withText('007').getAttribute('t'), 'inlineStr');
    final row = RegExp(r'\d+').firstMatch(withText('All of the island').getAttribute('r')!)![0];
    expect(sheet.findAllElements('mergeCell').map((cell) => cell.getAttribute('ref')), ['A$row:B$row']);
    final widths = [
      for (final column in sheet.findAllElements('col')) double.parse(column.getAttribute('width')!) * 8 * 72 / 96,
    ];
    expect(widths[0], closeTo(120, 0.1));
    expect(widths[1], closeTo(90, 0.1));
  });

  test('a web page holds everything in one file', () async {
    final exact = (await export(ExportFormat.html))!.readAsStringSync();
    expect(RegExp('<section').allMatches(exact), hasLength(2));
    expect(exact, contains('data:image/png;base64,'));
    expect(exact, isNot(contains('http://localhost')));
    final easy = (await export(ExportFormat.html, layout: ExportLayout.easy))!.readAsStringSync();
    expect(RegExp('<(h1|ul|ol|table|li)>').allMatches(easy).map((match) => match[1]), [
      'h1', 'ul', 'li', 'li', 'ol', 'li', 'li', 'table', //
    ]);
    expect(easy, contains('colspan="2"'));
  });

  test('Markdown is plain text, with pictures beside it', () async {
    final archive = unzip((await export(ExportFormat.markdown))!);
    final text = utf8.decode(archive.findFile('report.md')!.readBytes()!);
    expect(text, startsWith('# Tea report\n\nTea is grown'));
    expect(text, contains('- First point\n- Second point\n'));
    expect(text, contains('1. Step one\n2. Step two\n'));
    expect(text, contains('| Region | Area | Yield |\n| --- | --- | --- |\n| High | 1,200 | 45% |\n'));
    for (final match in RegExp(r'!\[\]\((.+?)\)').allMatches(text)) {
      expect(archive.findFile(match[1]!), isNotNull);
    }
  });

  test('images are one file for a page and a zip for more', () async {
    final single = (await export(ExportFormat.images, pages: [2]))!;
    expect(p.extension(single.path), '.jpg');
    final picture = img.decodeJpg(single.readAsBytesSync())!;
    expect(picture.width, closeTo(420 * 200 / 72, 1));
    expect(picture.height, closeTo(595 * 200 / 72, 1));
    final archive = unzip((await export(ExportFormat.images, png: true))!);
    expect(archive.files.map((file) => file.name), ['report-1.png', 'report-2.png']);
    final page = img.decodePng(archive.files.first.readBytes()!)!;
    // The yellow circle, so red and blue are in the right order.
    final pixel = page.getPixel((320 * 200 / 72).round(), (355 * 200 / 72).round());
    expect((pixel.r, pixel.g, pixel.b), (0xF5, 0xB8, 0x2E));
  });

  test('a PDF of some pages is new, and of all pages the same file', () async {
    final whole = (await export(ExportFormat.pdf))!;
    expect(whole.readAsBytesSync(), File(report.path).readAsBytesSync());
    final some = await PageSource((await export(ExportFormat.pdf, pages: [2]))!.path).open();
    expect(some.pages, hasLength(1));
    await some.dispose();
  });

  test('stopping leaves nothing to save', () async {
    for (final format in ExportFormat.values.where((format) => format != ExportFormat.pdf)) {
      final file = await export(format, onStart: (job) => job.addListener(job.stop));
      expect(file, isNull, reason: format.name);
    }
  });

  test('files are saved in the way the device supports', () async {
    final before = FilePickerPlatform.instance;
    addTearDown(() => FilePickerPlatform.instance = before);
    final file = File(p.join(root.path, 'made.docx'))..writeAsStringSync('content');
    for (final streams in [true, false]) {
      final picker = _Picker(streams);
      FilePickerPlatform.instance = picker;
      expect(await saveFile(file, 'My report'), isTrue);
      expect((picker.name, utf8.decode(picker.bytes!)), ('My report.docx', 'content'));
      picker.answer = null;
      expect(await saveFile(file, 'My report'), isFalse);
    }
  });

  test('page numbers are read as people write them', () {
    expect(parsePages('1-3, 5', 9), [1, 2, 3, 5]);
    expect(parsePages('5;2 – 3,2', 9), [2, 3, 5]);
    for (final text in ['', '0', '10', '3-1', 'a', '1-', '1 2']) {
      expect(parsePages(text, 9), isNull, reason: text);
    }
  });

  group('the export sheet', () {
    Future<void> show(WidgetTester tester, Size size, {bool mayCopy = true, TextKind text = TextKind.visible}) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ExportSheet(
              source: report,
              name: 'report',
              page: 2,
              pageCount: 4,
              mayCopy: mayCopy,
              findText: (_, _) async => text,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    for (final size in [const Size(320, 640), const Size(900, 700)]) {
      testWidgets('fits at $size and follows the format', (tester) async {
        await show(tester, size);
        expect(find.text('Export Word file'), findsOneWidget);
        expect(find.text('Easy to edit'), findsOneWidget);
        await tester.tap(find.text('Excel'));
        await tester.pump();
        expect(find.text('Export Excel file'), findsOneWidget);
        expect(find.text('Easy to edit'), findsNothing);
        await tester.tap(find.text('Images'));
        await tester.pump();
        expect(find.text('PNG'), findsOneWidget);
      });
    }

    testWidgets('waits for page numbers that exist', (tester) async {
      await show(tester, const Size(400, 900));
      await tester.tap(find.text('Some'));
      await tester.pumpAndSettle();
      FilledButton button() => tester.widget(find.bySubtype<FilledButton>());
      expect(button().onPressed, isNull);
      await tester.enterText(find.byType(TextField), '3-9');
      await tester.pump();
      expect(find.textContaining('from 1 to 4'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '1, 3-4');
      await tester.pump();
      expect(button().onPressed, isNotNull);
    });

    testWidgets('explains scans', (tester) async {
      await show(tester, const Size(400, 900), text: TextKind.hidden);
      expect(find.textContaining('stay pictures'), findsOneWidget);
      await tester.tap(find.text('Easy to edit'));
      await tester.pump();
      expect(find.textContaining('stay pictures'), findsNothing);
    });

    testWidgets('offers only the whole PDF if copying is not allowed', (tester) async {
      await show(tester, const Size(400, 900), mayCopy: false);
      expect(find.text('Export PDF'), findsOneWidget);
      await tester.tap(find.text('Word'));
      await tester.pump();
      expect(find.text('Export Word file'), findsNothing);
    });
  });
}

/// A device that can save from a stream, like Android, or only from memory, like Windows.
class _Picker extends FilePickerPlatform {
  _Picker(this.supportsSaveFileFromStream);

  @override
  final bool supportsSaveFileFromStream;
  Uri? answer = Uri.file('/saved');
  String? name;
  Uint8List? bytes;

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileSaving,
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    expect(supportsSaveFileFromStream, isFalse);
    name = fileName;
    this.bytes = bytes;
    return answer;
  }

  @override
  Future<Uri?> saveFileFromStream({
    required String fileName,
    required Stream<Uint8List> data,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    Function(FilePickerStatus)? onFileSaving,
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    expect(supportsSaveFileFromStream, isTrue);
    name = fileName;
    bytes = Uint8List.fromList([await for (final chunk in data) ...chunk]);
    return answer;
  }
}
