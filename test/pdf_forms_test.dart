import 'dart:io';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';
import 'package:pocketfolio/engine/field_text.dart';
import 'package:pocketfolio/engine/form_field.dart';
import 'package:pocketfolio/engine/page_items.dart';
import 'package:pocketfolio/engine/pdf_forms.dart';
import 'package:pocketfolio/engine/pdf_pages.dart';
import 'package:pocketfolio/engine/text/shaper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const source = PageSource('test/data/form.pdf');
  final font = File('assets/fonts/NotoSansSinhala-Regular.ttf').readAsBytesSync();
  late Directory root;

  setUpAll(() => (FontLoader(TextItem.fontFamily)..addFont(Future.value(ByteData.sublistView(font)))).load());
  setUp(() {
    root = Directory.systemTemp.createTempSync('pocketfolio');
    Pdfrx.cacheDirectoryPath = root.path;
  });
  tearDown(() => root.deleteSync(recursive: true));

  /// How many pixels in [area] are dark, on the page as people see it.
  Future<int> ink(PageSource source, FormEntry entry) async {
    final document = await source.open();
    try {
      final page = document.pages[entry.page - 1];
      final image = (await page.render(
        x: entry.area.left.round() + 3,
        y: entry.area.top.round() + 3,
        width: entry.area.width.round() - 6,
        height: entry.area.height.round() - 6,
        fullWidth: page.width,
        fullHeight: page.height,
      ))!;
      final pixels = image.pixels;
      var dark = 0;
      for (var i = 0; i < pixels.length; i += 4) {
        if (pixels[i] < 128) dark++;
      }
      image.dispose();
      return dark;
    } finally {
      await document.dispose();
    }
  }

  test('knows which files are forms', () async {
    for (final (path, expected) in [('test/data/form.pdf', true), ('test/data/five-pages.pdf', false)]) {
      final document = await PageSource(path).open();
      expect(await hasForm(document), expected);
      await document.dispose();
    }
    expect(await readForm(const PageSource('test/data/five-pages.pdf')), isEmpty);
  });

  test('reads the places to fill in', () async {
    final entries = await readForm(source);
    expect(entries.map((entry) => entry.name), ['name', 'address', 'member', 'size', 'size', 'district', 'second']);
    final [name, address, member, small, large, district, second] = entries;
    expect((name.label, name.kind, name.size, name.multiline), ('Full name', FieldKind.text, 11, false));
    expect(name.area.topLeft, const Offset(90, 18));
    expect(address.multiline, isTrue);
    expect((member.kind, member.answer.ticked), (FieldKind.checkbox, false));
    expect((small.kind, small.answer.ticked, large.answer.ticked), (FieldKind.radio, true, false));
    expect(district.options, ['Kandy', 'Galle', 'Matara']);
    expect(district.answer.text, 'Kandy');
    expect(second.page, 2);
  });

  test('fills in answers that can be changed again', () async {
    Future<PageSource> fill(PageSource from, Map<int, FieldAnswer> answers, String name) async {
      final entries = await readForm(from);
      final target = p.join(root.path, name);
      await fillForm(
        source: from,
        answers: {for (final MapEntry(:key, :value) in answers.entries) entries[key]: value},
        font: font,
        target: target,
      );
      return PageSource(target);
    }

    FieldAnswer text(String text) => (text: text, ticked: false);
    const tick = (text: '', ticked: true);

    final filled = await fill(source, {
      0: text('Nimal Pérera'),
      1: text('12 ගාලු පාර\nකොළඹ'),
      2: tick,
      4: tick,
      5: text('Galle'),
      6: text('ශ්‍රී ලංකා'),
    }, 'filled.pdf');
    if (Platform.environment['POCKETFOLIO_KEEP'] case final folder?) File(filled.path).copySync('$folder/filled.pdf');
    final after = await readForm(filled);
    expect(
      [for (final entry in after) entry.answer],
      [text('Nimal Pérera'), text('12 ගාලු පාර\nකොළඹ'), tick, noAnswer, tick, text('Galle'), text('ශ්‍රී ලංකා')],
    );
    for (final entry in after) {
      final before = await ink(source, entry);
      expect(
        await ink(filled, entry),
        entry.answer.ticked || entry.name != 'size' ? greaterThan(20) : lessThan(before),
      );
    }

    final again = await fill(filled, {1: noAnswer, 2: noAnswer, 6: text('plain')}, 'again.pdf');
    final last = await readForm(again);
    expect(last[1].answer, noAnswer);
    expect(last[2].answer, noAnswer);
    expect(last[6].answer, text('plain'));
    expect(last[0].answer, text('Nimal Pérera'));
    expect(await ink(again, last[1]), 0);
  });

  test('draws Sinhala answers as they are shown while filling in', () async {
    final entry = (await readForm(source)).last;
    const answer = 'ශ්‍රී ලංකාවේ ක්‍ෂේත්‍ර é';
    final target = p.join(root.path, 'drawn.pdf');
    await fillForm(source: source, answers: {entry: (text: answer, ticked: false)}, font: font, target: target);

    const scale = 6.0;
    final document = await PageSource(target).open();
    addTearDown(document.dispose);
    final page = document.pages.last;
    final area = entry.area.deflate(2);
    final width = (area.width * scale).round(), height = (area.height * scale).round();
    final image = (await page.render(
      x: (area.left * scale).round(),
      y: (area.top * scale).round(),
      width: width,
      height: height,
      fullWidth: page.width * scale,
      fullHeight: page.height * scale,
    ))!;
    final inFile = image.pixels.toList();
    image.dispose();

    final recorder = PictureRecorder();
    final canvas = Canvas(recorder)
      ..drawColor(const Color(0xFFFFFFFF), BlendMode.src)
      ..scale(scale)
      ..translate(-area.left, -area.top);
    fieldText(entry, answer).paint(canvas);
    final shown = await recorder.endRecording().toImage(width, height);
    final onScreen = (await shown.toByteData())!.buffer.asUint8List();
    var both = 0, either = 0;
    for (var i = 0; i < onScreen.length; i += 4) {
      final a = inFile[i + 1] < 128, b = onScreen[i + 1] < 128;
      if (a && b) both++;
      if (a || b) either++;
    }
    expect(either, greaterThan(1000));
    expect(both / either, greaterThan(0.85));
  });

  test('says which letter cannot be written', () async {
    final entry = (await readForm(source)).first;
    final target = p.join(root.path, 'bad.pdf');
    await expectLater(
      fillForm(source: source, answers: {entry: (text: '😀', ticked: false)}, font: font, target: target),
      throwsA(isA<MissingLetter>()),
    );
    expect(File(target).existsSync(), isFalse);
  });
}
