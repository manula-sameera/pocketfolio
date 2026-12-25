import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';
import 'package:pocketfolio/engine/page_items.dart';
import 'package:pocketfolio/engine/pdf_items.dart';
import 'package:pocketfolio/engine/pdf_lines.dart';
import 'package:pocketfolio/engine/pdf_pages.dart';
import 'package:pocketfolio/engine/text/shaper.dart';
import 'package:pocketfolio/engine/text/text_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const source = PageSource('test/data/five-pages.pdf');
  const ink = Color(0xFF1D4FA0);
  late Directory root;
  late TextFonts fonts;

  setUpAll(() async {
    Uint8List read(String weight) => File('assets/fonts/NotoSansSinhala-$weight.ttf').readAsBytesSync();
    fonts = (regular: read('Regular'), bold: read('Bold'));
    final loader = FontLoader(TextItem.fontFamily)
      ..addFont(Future.value(ByteData.sublistView(fonts.regular)))
      ..addFont(Future.value(ByteData.sublistView(fonts.bold)));
    await loader.load();
  });
  setUp(() {
    root = Directory.systemTemp.createTempSync('pocketfolio');
    Pdfrx.cacheDirectoryPath = root.path;
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<PdfDocument> write(List<PageItem> items, [PageSource from = source]) async {
    final target = p.join(root.path, 'new.pdf');
    await writeItems(source: from, items: items, fonts: fonts, target: target);
    return PageSource(target).open();
  }

  Future<Color> colourAt(PdfPage page, Offset place) async {
    final image = (await page.render(
      x: place.dx.round(),
      y: place.dy.round(),
      width: 1,
      height: 1,
      fullWidth: page.width,
      fullHeight: page.height,
    ))!;
    final [blue, green, red, _] = image.pixels.toList();
    image.dispose();
    return Color.fromARGB(255, red, green, blue);
  }

  test('keeps the letters of one Sinhala cluster together', () {
    final shaper = Shaper(fonts.regular);
    addTearDown(shaper.dispose);
    List<String> parts(String text) => [for (final cluster in shaper.shape(text)) cluster.text];
    expect(parts('ශ්‍රී ලංකා'), ['ශ්‍රී', ' ', 'ලං', 'කා']);
    expect(parts('ක්‍ෂේත්‍රය 12 é'), ['ක්‍ෂේ', 'ත්‍ර', 'ය', ' ', '1', '2', ' ', 'é']);
    expect(shaper.shape(''), isEmpty);
    for (final text in ['අ😀', 'a中', 'שלום']) {
      expect(() => shaper.shape(text), throwsA(isA<MissingLetter>()), reason: text);
    }
  });

  test('the two weights stand on the same line', () {
    for (final bold in [false, true]) {
      final item = TextItem(1, place: Offset.zero, width: 500, text: 'ශ්‍රී tea', size: 10, bold: bold);
      expect(item.lines.single.start.dy, closeTo(TextItem.ascent * 10, 0.05));
    }
  });

  test('breaks lines as they are shown', () {
    List<String> lines(String text, double width) => [
      for (final line in TextItem(1, place: Offset.zero, width: width, text: text).lines) line.text,
    ];
    expect(lines('one two three', 500), ['one two three']);
    expect(lines('one two three', 50), ['one two', 'three']);
    expect(lines('one\n\ntwo\n', 500), ['one', 'two']);
    expect(lines('', 500), isEmpty);
  });

  test('new text can be read back at its place, on upright and turned pages', () async {
    // Every way that a page can be turned.
    final turned = p.join(root.path, 'turned.pdf');
    await writePages(
      base: source,
      picks: [for (var i = 0; i < 4; i++) PagePick(source, 1, quarterTurns: i)],
      target: turned,
    );
    final items = [
      for (var page = 1; page <= 4; page++)
        TextItem(
          page,
          place: const Offset(20, 120),
          width: 170,
          text: 'ශ්‍රී ලංකා price £5\nක්‍ෂේත්‍රය',
          size: 10,
          bold: page.isEven,
          colour: ink,
        ),
    ];
    final document = await write(items, PageSource(turned));
    addTearDown(document.dispose);
    for (final item in items) {
      final lines = await readLines(document, item.page);
      for (final (i, text) in item.text.split('\n').indexed) {
        final line = lines.singleWhere((line) => line.text == text);
        expect((line.start - item.lines[i].start).distance, lessThan(0.02));
        expect(line.size, closeTo(10, 0.1));
        expect((line.colour, line.readable), (ink, true));
      }
    }
  });

  test('a cover hides the old text and stays below the new', () async {
    final before = await source.open();
    addTearDown(before.dispose);
    final old = (await readLines(before, 1)).first;
    const paper = Color(0xFFFFEECC);
    final area = old.box.inflate(4);
    final document = await write([
      TextItem(1, place: area.topLeft, width: 300, text: '', cover: (area: area, colour: paper)),
      SignatureItem(
        1,
        area: const Rect.fromLTWH(50, 150, 100, 50),
        signature: Signature.fromDrawing(
          const [
            [Offset(0, 0), Offset(180, 80)],
            [Offset(180, 0)],
          ],
          lineWidth: 20,
          colour: ink,
        )!,
      ),
    ]);
    addTearDown(document.dispose);
    final page = document.pages.first;
    for (var x = area.left + 2; x < area.right - 2; x += 3) {
      expect(await colourAt(page, Offset(x, old.box.center.dy)), paper);
    }
    expect(await colourAt(page, const Offset(100, 175)), ink);
    expect(await colourAt(page, const Offset(145, 155)), ink);
    expect(await colourAt(page, const Offset(100, 155)), const Color(0xFFFFFFFF));
  });
}
