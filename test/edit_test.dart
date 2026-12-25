import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:pocketfolio/edit/item_edits.dart';
import 'package:pocketfolio/edit/page_items_layer.dart';
import 'package:pocketfolio/edit/sign_sheet.dart';
import 'package:pocketfolio/edit/text_panel.dart';
import 'package:pocketfolio/engine/form_field.dart';
import 'package:pocketfolio/engine/page_items.dart';
import 'package:pocketfolio/engine/pdf_pages.dart';
import 'package:pocketfolio/forms/form_answers.dart';
import 'package:pocketfolio/l10n/app_localizations.dart';
import 'package:pocketfolio/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TextItem text(String text) => TextItem(1, place: const Offset(20, 20), width: 100, text: text);
  const cover = (area: Rect.fromLTRB(20, 20, 80, 40), colour: Colors.white);

  group('edits', () {
    test('an item that was only opened goes away again', () {
      final edits = ItemEdits()..add(text('old'));
      expect((edits.changed, edits.canUndo), (false, true));
      expect(edits.finished, isEmpty);
      edits.select(null);
      expect((edits.items.length, edits.canUndo), (0, false));
    });

    test('one drag or one stretch of typing is one undo', () {
      final edits = ItemEdits()..add(text(''));
      for (final value in ['a', 'ab', 'abc']) {
        edits.change((edits.selected! as TextItem).copyWith(text: value), step: 'text');
      }
      edits.change((edits.selected! as TextItem).copyWith(bold: true));
      edits.undo();
      expect((edits.selected! as TextItem).bold, isFalse);
      expect((edits.selected! as TextItem).text, 'abc');
      edits.undo();
      expect((edits.selected! as TextItem).text, '');
      edits.undo();
      expect((edits.items.length, edits.canUndo, edits.changed), (0, false, false));
    });

    test('a changed item stays, and removing it can be undone', () {
      final edits = ItemEdits()..add(text(''));
      final item = text('new');
      edits
        ..change(item)
        ..select(null);
      expect(edits.finished, [item]);
      edits
        ..select(item)
        ..removeSelected();
      expect(edits.changed, isFalse);
      edits.undo();
      expect(edits.selected, item);
    });
  });

  test('text follows its cover until it is moved', () {
    final item = TextItem(1, place: Offset.zero, width: 100, text: 'a', fitsCover: true);
    final fitted = item.withCover(const Rect.fromLTWH(10, 50, 80, 40), Colors.white);
    expect((fitted.size, fitted.place.dx), (30, 10));
    expect(fitted.place.dy + 30 * TextItem.lineHeight / 2, closeTo(70, 0.01));
    final moved = fitted.moveTo(const Offset(5, 5)).withCover(cover.area, Colors.white);
    expect((moved.size, moved.place), (30, const Offset(5, 5)));
  });

  test('answers with one name change together', () {
    FormEntry entry(int index, FieldKind kind, String name, [FieldAnswer answer = noAnswer]) => FormEntry(
      page: 1,
      index: index,
      kind: kind,
      name: name,
      label: name,
      area: const Rect.fromLTWH(0, 0, 10, 10),
      answer: answer,
    );
    final first = entry(0, FieldKind.text, 'name'), second = entry(1, FieldKind.text, 'name');
    final small = entry(2, FieldKind.radio, 'size', (text: '', ticked: true)),
        large = entry(3, FieldKind.radio, 'size');
    final answers = FormAnswers([first, second, small, large])
      ..setText(first, 'N', step: first)
      ..setText(first, 'Ni', step: first)
      ..tick(large);
    expect(answers.of(second).text, 'Ni');
    expect((answers.of(small).ticked, answers.of(large).ticked), (false, true));
    answers
      ..undo()
      ..undo();
    expect((answers.changed, answers.canUndo), (false, false));
    answers.tick(small);
    expect(answers.changed, isFalse);
  });

  test('a signature is kept as it was drawn', () {
    final signature = Signature.fromDrawing(
      const [
        [Offset(10, 10), Offset(110, 60)],
      ],
      lineWidth: 4,
      colour: Colors.black,
    )!;
    final kept = decodeSignature(encodeSignature(signature), Colors.black)!;
    expect(kept.strokes, signature.strokes);
    expect((kept.shape, kept.lineWidth), (signature.shape, signature.lineWidth));
    expect(decodeSignature('{"shape":1}', Colors.black), isNull);
    expect(Signature.fromDrawing(const [], lineWidth: 1, colour: Colors.black), isNull);
  });

  testWidgets('the finger moves text, covers and widths on the page', (tester) async {
    Pdfrx.cacheDirectoryPath = Directory.systemTemp.path;
    final document = (await tester.runAsync(() => const PageSource('test/data/five-pages.pdf').open()))!;
    final page = document.pages.first;
    final edits = ItemEdits();
    // Page 1 at twice its size.
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: page.width * 2,
            height: page.height * 2,
            child: PageItemsLayer(page: page, edits: edits),
          ),
        ),
      ),
    );
    edits.add(text('word').copyWith(cover: cover));
    await tester.pump();
    TextItem now() => edits.selected! as TextItem;

    await tester.dragFrom(const Offset(160, 80), const Offset(40, 20));
    await tester.pump();
    expect(now().cover!.area, const Rect.fromLTRB(20, 20, 100, 50));
    await tester.dragFrom(now().bounds.center * 2, const Offset(60, 100));
    await tester.pump();
    expect(now().place, const Offset(50, 70));
    expect(now().cover!.area, const Rect.fromLTRB(20, 20, 100, 50));
    edits.undo();
    expect(now().place, const Offset(20, 20));

    edits.add(text('one two three'));
    await tester.pump();
    final before = now().bounds;
    await tester.dragFrom(before.bottomRight * 2, const Offset(-60, 0));
    await tester.pump();
    expect(now().width, closeTo(before.width - 30, 0.1));
    expect(now().lines.length, greaterThan(1));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(document.dispose);
  });

  Future<void> show(WidgetTester tester, Widget child, double width) async {
    tester.view.physicalSize = Size(width, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(body: child),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final width in [320.0, 800.0]) {
    testWidgets('the text options fit at $width wide and change the text', (tester) async {
      var item = text('word');
      final controller = TextEditingController(text: 'word'), focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      await show(
        tester,
        TextPanel(
          item: item,
          text: controller,
          focus: focus,
          missing: '😀',
          onChange: (changed, {step}) => item = changed,
          onDelete: () {},
        ),
        width,
      );
      expect(find.textContaining('😀'), findsOneWidget);
      await tester.tap(find.byTooltip('Larger text'));
      expect(item.size, 13);
      // The letters still stand on the same line.
      expect(item.place.dy + 13 * TextItem.ascent, closeTo(20 + 12 * TextItem.ascent, 0.001));
      await tester.tap(find.byTooltip('Bold'));
      expect(item.bold, isTrue);
      await tester.tap(find.byTooltip('Red'));
      expect(item.colour, const Color(0xFFA3271B));
    });
  }

  testWidgets('a signature is drawn, kept and cleared', (tester) async {
    SharedPreferences.setMockInitialValues({});
    Signature? result;
    Widget opener() => Builder(
      builder: (context) => TextButton(
        onPressed: () async => result = await showModalBottomSheet<Signature>(
          context: context,
          isScrollControlled: true,
          builder: (_) => const SignSheet(),
        ),
        child: const Text('open'),
      ),
    );
    await show(tester, opener(), 320);
    Future<void> open() async {
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    await open();
    final pad = tester.getRect(find.bySemanticsLabel('Draw your signature here'));
    await tester.dragFrom(pad.center, const Offset(-60, 30));
    await tester.pump();
    await tester.tap(find.text('Place on page'));
    await tester.pumpAndSettle();
    expect(result!.strokes.single.length, greaterThan(1));

    // The next time, the kept one is there. Without the tick it is forgotten.
    final first = result;
    await open();
    await tester.tap(find.byType(Checkbox));
    await tester.tap(find.text('Place on page'));
    await tester.pumpAndSettle();
    expect(result!.shape, first!.shape);
    await open();
    expect(find.text('Clear'), findsNothing);
  });
}
