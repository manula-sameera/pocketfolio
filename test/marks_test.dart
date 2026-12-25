import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';
import 'package:pocketfolio/engine/marks.dart';
import 'package:pocketfolio/engine/pdf_marks.dart';
import 'package:pocketfolio/engine/pdf_pages.dart';

const yellow = Color(0xFFFFD84D), red = Color(0xFFC62828);

/// Two lines of ten letters, 10 wide and 12 high, with a space at place 5 of each line.
final letters = [
  for (var line = 0; line < 2; line++)
    for (var i = 0; i < 10; i++) i == 5 ? Rect.zero : Rect.fromLTWH(20 + i * 10, 50 + line * 20, 10, 12),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('highlight areas', () {
    test('follow part of one line, in both directions', () {
      const area = Rect.fromLTRB(40, 50, 90, 62);
      expect(highlightAreas(letters, const Offset(45, 55), const Offset(85, 57)), [area]);
      expect(highlightAreas(letters, const Offset(85, 57), const Offset(45, 55)), [area]);
    });

    test('run over two lines', () {
      expect(highlightAreas(letters, const Offset(95, 55), const Offset(35, 75)), const [
        Rect.fromLTRB(90, 50, 120, 62),
        Rect.fromLTRB(20, 70, 40, 82),
      ]);
    });

    test('are a rectangle on a page without text', () {
      expect(highlightAreas(const [], const Offset(50, 60), const Offset(10, 20)), [
        const Rect.fromLTRB(10, 20, 50, 60),
      ]);
      expect(highlightAreas(const [], const Offset(50, 60), const Offset(51, 60)), isEmpty);
    });
  });

  group('marks in a file', () {
    late Directory root;
    var files = 0;
    setUp(() {
      root = Directory.systemTemp.createTempSync('pocketfolio');
      Pdfrx.cacheDirectoryPath = root.path;
    });
    tearDown(() => root.deleteSync(recursive: true));

    Future<PageSource> write(PageSource source, List<Mark> added, [List<SavedMark> removed = const []]) async {
      final target = p.join(root.path, '${files++}.pdf');
      await writeMarks(source: source, added: added, removed: removed, target: target);
      return PageSource(target, password: source.password);
    }

    Future<List<SavedMark>> read(PageSource source, int page) async {
      final document = await source.open();
      final marks = await readMarks(document, page);
      await document.dispose();
      return marks;
    }

    const highlight = HighlightMark(1, [Rect.fromLTRB(20, 30, 90, 55)], yellow);
    const drawing = DrawingMark(1, [Offset(20, 100), Offset(60, 140), Offset(100, 100)], red);
    const note = NoteMark(1, Offset(150, 20), 'ශ්‍රී ලංකා, a note');

    void near(Rect actual, Rect expected, {double within = 0.05}) {
      for (final (a, b) in [
        (actual.left, expected.left),
        (actual.top, expected.top),
        (actual.right, expected.right),
        (actual.bottom, expected.bottom),
      ]) {
        expect(a, closeTo(b, within));
      }
    }

    test('come back where they were put, with their text', () async {
      final marks = await read(
        await write(const PageSource('test/data/five-pages.pdf'), [highlight, drawing, note]),
        1,
      );
      expect(marks.map((mark) => mark.kind), [SavedMarkKind.highlight, SavedMarkKind.drawing, SavedMarkKind.note]);
      near(marks[0].bounds, highlight.bounds);
      // PDFium leaves room for the line's width.
      near(marks[1].bounds, drawing.bounds, within: 1.1);
      near(marks[2].bounds, note.bounds);
      expect(marks[2].text, note.text);
    });

    test('are in the right place on a turned page', () async {
      const apples = PageSource('test/data/five-pages.pdf');
      for (final turns in [1, 2, 3]) {
        final turned = p.join(root.path, 'turned$turns.pdf');
        await writePages(
          base: apples,
          picks: [for (var page = 1; page <= 5; page++) PagePick(apples, page, quarterTurns: turns)],
          target: turned,
        );
        near((await read(await write(PageSource(turned), [highlight]), 1)).single.bounds, highlight.bounds);
      }
    });

    test('can be removed one at a time, and links stay', () async {
      final marked = await write(const PageSource('test/data/five-pages.pdf'), [highlight, drawing, note]);
      final marks = await read(marked, 1);
      final left = await write(marked, const [], [marks[0], marks[2]]);
      expect((await read(left, 1)).map((mark) => mark.kind), [SavedMarkKind.drawing]);
      final document = await left.open();
      expect(await document.pages.first.loadLinks(), isNotEmpty);
      await document.dispose();
    });

    test('can be added to a locked file, which stays locked', () async {
      final marked = await write(const PageSource('test/data/locked.pdf', password: 'secret'), [note]);
      expect((await read(marked, 1)).single.text, note.text);
      await expectLater(PageSource(marked.path).open(), throwsA(isA<PdfPasswordException>()));
    });
  });
}
