import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';
import 'package:pocketfolio/engine/pdf_pages.dart';
import 'package:pocketfolio/engine/pdf_text_layer.dart';
import 'package:pocketfolio/engine/scan_engine.dart';
import 'package:pocketfolio/ocr/page_text.dart';
import 'package:pocketfolio/ocr/reading_job.dart';
import 'package:pocketfolio/ocr/tesseract_reader.dart';
import 'package:pocketfolio/ocr/text_reader.dart';
import 'package:pocketfolio/reader/search_pattern.dart';

const words = [
  ReadWord('ශ්‍රී', Rect.fromLTRB(60, 100, 100, 120)),
  ReadWord('ලංකා', Rect.fromLTRB(106, 104, 160, 120)),
  ReadWord('tea', Rect.fromLTRB(170, 104, 200, 118)),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('turns the engine table into lines without invisible joiners', () {
    const table =
        '0\t0\t0\t10\t20\t110\t40\t91\tඅද\u200C\n'
        '0\t0\t0\t120\t20\t200\t40\t30\tday\n'
        '0\t0\t1\t10\t50\t60\t70\t80\tnext\n'
        '0\t1\t2\t10\t90\t60\t99\t80\t \n'
        '1\t2\t3\t10\t120\t60\t140\t80\tnew\n';
    final lines = parseWords(table, 0.5);
    expect(lines.map((line) => line.text), ['අද day', 'next', 'new']);
    expect(lines.map((line) => line.startsParagraph), [true, false, true]);
    expect(lines.first.words.first.box, const Rect.fromLTRB(5, 10, 55, 20));
    expect(lines.first.words.map((word) => word.doubtful), [false, true]);
    expect(PageText(1, lines).text, 'අද day\nnext\n\nnew');
  });

  group('a corrected line', () {
    const line = ReadLine(words, startsParagraph: true);
    test('keeps the places of its words', () {
      final fixed = line.corrected('ශ්‍රී  ලංකා sea');
      expect(fixed.text, 'ශ්‍රී ලංකා sea');
      expect(fixed.words.map((word) => word.box), words.map((word) => word.box));
      expect(fixed.startsParagraph, isTrue);
    });
    test('shares the line when the number of words changes', () {
      final fixed = line.corrected('one three');
      expect(fixed.words.first.box.left, 60);
      expect(fixed.words.last.box.right, closeTo(200, 0.01));
      expect(fixed.words.first.box.right, lessThan(fixed.words.last.box.left));
      expect(line.corrected(' ').words, isEmpty);
    });
  });

  group('in a PDF', () {
    late Directory root;
    setUp(() {
      root = Directory.systemTemp.createTempSync('pocketfolio');
      Pdfrx.cacheDirectoryPath = root.path;
    });
    tearDown(() => root.deleteSync(recursive: true));

    test('hidden text can be found where the words are, also on turned pages', () async {
      const file = PageSource('test/data/five-pages.pdf');
      for (final turns in [0, 1, 2, 3]) {
        final turned = p.join(root.path, 'turned$turns.pdf'), target = p.join(root.path, 'text$turns.pdf');
        await writePages(
          base: file,
          picks: [for (var page = 1; page <= 5; page++) PagePick(file, page, quarterTurns: turns)],
          target: turned,
        );
        await writeTextLayer(
          source: PageSource(turned),
          pages: const [
            PageText(2, [ReadLine(words)]),
          ],
          font: File('assets/fonts/Invisible.ttf').readAsBytesSync(),
          target: target,
        );
        final document = await PageSource(target).open();
        final page = document.pages[1];
        final text = await page.loadStructuredText();
        final start = text.fullText.indexOf('ශ්‍රී ලංකා tea');
        expect(start, isNonNegative, reason: '${text.fullText} after $turns turns');
        final first = text.charRects[start].toRect(page: page);
        expect((first.center - const Offset(80, 110)).distance, lessThan(14), reason: '$first after $turns turns');
        expect(document.pages.length, 5);
        await document.dispose();
      }
    });

    // Needs the built engine and the language files. The workflow sets these.
    final languages = Platform.environment['POCKETFOLIO_LANGUAGES'];
    test('reads two columns in English and Sinhala from a picture', skip: languages == null, () async {
      final scan = p.join(root.path, 'scan.pdf');
      await const ScanEngine().writePdf([(path: 'test/data/two-languages.jpg', width: 1240, height: 1754)], scan);
      final job = ReadingJob(
        source: PageSource(scan),
        openReader: () => TesseractReader.open(languages!, ['sin', 'eng']),
      );
      addTearDown(job.dispose);
      await job.run();
      expect(job.error, isNull);
      final text = job.pages.single.text;
      printOnFailure(text);
      for (final part in [
        'ශ්‍රී ලංකාවේ තේ වගාව',
        'the leaf a different colour',
        'ප්‍රධාන කර්මාන්තයකි.',
        '4. Rainfall in district 4 was 231 mm.',
      ]) {
        expect(text, contains(part));
      }
    });
    test('a language file that is missing is reported', skip: languages == null, () async {
      expect(TesseractReader.open(root.path, ['sin']), throwsA(isA<FileSystemException>()));
    });
    test('a page that is being read can be stopped', skip: languages == null, () async {
      final reader = await TesseractReader.open(languages!, ['eng']);
      final noise = Random(1);
      final pixels = Uint8List.fromList(List.generate(1500 * 1500 * 4, (_) => noise.nextInt(256)));
      final reading = reader.read(PagePicture(pixels, 1500, 1500, dotsPerInch: 300));
      reader.stop();
      await expectLater(reading, throwsA(isA<ReadingStopped>()));
      await reader.close();
    });
  });

  test('a huge page is read at a lower resolution', () {
    expect(readingResolution(595, 842), 300);
    expect(readingResolution(2384, 3370), lessThan(100));
  });

  test('search ignores invisible joiners, letter case and line breaks', () {
    bool finds(String text, String page) => searchPattern(text).hasMatch(page);
    expect(finds('ශ්‍රී ලංකා', 'xශ්රී\nලංකාව'), isTrue);
    expect(finds('ශ්රී', 'ශ්‍රී'), isTrue);
    expect(finds('TEA (2)', 'tea  (2)'), isTrue);
    expect(finds('a.b', 'axb'), isFalse);
  });
}
