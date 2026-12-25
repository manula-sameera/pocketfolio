import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:pocketfolio/engine/marks.dart';
import 'package:pocketfolio/engine/pdf_pages.dart';
import 'package:pocketfolio/markup/mark_edits.dart';
import 'package:pocketfolio/markup/page_marks_layer.dart';

void main() {
  const drawing = DrawingMark(1, [Offset(1, 1), Offset(5, 5)], Colors.black);
  const note = NoteMark(2, Offset(10, 10), 'text');
  const saved = SavedMark(page: 1, index: 0, kind: SavedMarkKind.note, bounds: Rect.zero, text: '');

  test('undo goes back one change at a time', () {
    final edits = MarkEdits()
      ..add(drawing)
      ..add(note)
      ..removeSaved(saved)
      ..removeNew(drawing);
    expect(edits.added, [note]);
    expect(edits.removed, {saved});
    edits.undo();
    expect(edits.added, [drawing, note]);
    edits
      ..restore(saved)
      ..undo();
    expect(edits.removed, {saved});
    edits
      ..undo()
      ..undo()
      ..undo();
    expect((edits.changed, edits.canUndo), (false, false));
    edits.undo();
  });

  group('a page under the finger', () {
    late Directory root;
    late MarkEdits edits;
    late List<Offset> notes;
    late PdfDocument document;

    setUp(() {
      root = Directory.systemTemp.createTempSync('pocketfolio');
      Pdfrx.cacheDirectoryPath = root.path;
      edits = MarkEdits();
      notes = [];
    });
    tearDown(() => root.deleteSync(recursive: true));

    /// Shows page 1 at half its size.
    Future<Offset> show(WidgetTester tester, MarkupTool tool) async {
      document = (await tester.runAsync(() => const PageSource('test/data/five-pages.pdf').open()))!;
      final page = document.pages.first;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: SizedBox(
              width: page.width / 2,
              height: page.height / 2,
              child: PageMarksLayer(
                page: page,
                edits: edits,
                tool: tool,
                colour: Colors.red,
                fingers: <int>{},
                onNote: notes.add,
              ),
            ),
          ),
        ),
      );
      return tester.getTopLeft(find.byType(PageMarksLayer));
    }

    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() => document.dispose());
    }

    testWidgets('draws where it moves', (tester) async {
      final corner = await show(tester, MarkupTool.draw);
      final finger = await tester.startGesture(corner + const Offset(10, 20));
      await finger.moveTo(corner + const Offset(30, 40));
      await tester.pump();
      await finger.up();
      final mark = edits.added.single as DrawingMark;
      expect(mark.page, 1);
      expect(mark.points, const [Offset(20, 40), Offset(60, 80)]);
      await close(tester);
    });

    testWidgets('leaves no mark when a second finger joins', (tester) async {
      for (final tool in [MarkupTool.draw, MarkupTool.highlight, MarkupTool.note]) {
        final corner = await show(tester, tool);
        final first = await tester.startGesture(corner + const Offset(10, 20));
        await first.moveTo(corner + const Offset(30, 40));
        final second = await tester.startGesture(corner + const Offset(60, 80));
        await first.moveTo(corner + const Offset(20, 30));
        await first.up();
        await second.moveTo(corner + const Offset(90, 90));
        await second.up();
        await tester.pump();
        expect(edits.changed, isFalse, reason: tool.name);
        expect(notes, isEmpty);
        await close(tester);
      }
    });

    testWidgets('highlights the text it crosses, not a box', (tester) async {
      final corner = await show(tester, MarkupTool.highlight);
      final word = (await tester.runAsync(() async {
        final text = await document.pages.first.loadStructuredText();
        final start = text.fullText.indexOf('apple');
        return [for (final rect in text.charRects.skip(start).take(5)) rect.toRect(page: document.pages.first)];
      }))!;
      final whole = word.reduce((a, b) => a.expandToInclude(b));
      final finger = await tester.startGesture(corner + word.first.center / 2);
      await finger.moveTo(corner + word.last.center / 2);
      await finger.up();
      for (var i = 0; i < 50 && !edits.changed; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }
      expect((edits.added.single as HighlightMark).areas, [whole]);
      await close(tester);
    });

    testWidgets('asks for a note where it taps, not where it drags', (tester) async {
      final corner = await show(tester, MarkupTool.note);
      await tester.dragFrom(corner + const Offset(10, 10), const Offset(60, 60));
      expect(notes, isEmpty);
      await tester.tapAt(corner + const Offset(50, 60));
      expect(notes, [const Offset(100, 120)]);
      await close(tester);
    });
  });
}
