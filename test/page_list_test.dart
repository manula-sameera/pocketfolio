import 'package:flutter_test/flutter_test.dart';
import 'package:pocketfolio/engine/pdf_pages.dart';
import 'package:pocketfolio/pages/page_list.dart';

void main() {
  const a = PageSource('a.pdf'), b = PageSource('b.pdf');
  late PageList pages;
  setUp(() => pages = PageList()..start(a, 5));

  List<String> shown() => [
    for (final pick in pages.picks) '${pick.source.path[0]}${pick.pageNumber}${"r" * pick.quarterTurns}',
  ];

  test('moves one page forwards and backwards', () {
    pages.move(pages.entries[0], 3);
    expect(shown(), ['a2', 'a3', 'a4', 'a1', 'a5']);
    pages.move(pages.entries[4], 0);
    expect(shown(), ['a5', 'a2', 'a3', 'a4', 'a1']);
  });

  test('moves a selection together, in page order', () {
    pages
      ..toggle(pages.entries[4])
      ..toggle(pages.entries[1])
      ..moveSelectedTo(0);
    expect(shown(), ['a2', 'a5', 'a1', 'a3', 'a4']);
    pages.moveSelectedTo(4);
    expect(shown(), ['a1', 'a3', 'a4', 'a2', 'a5']);
  });

  test('turning keeps the selection, so it can be turned again', () {
    pages
      ..toggle(pages.entries[2])
      ..turnSelected()
      ..turnSelected();
    expect(shown()[2], 'a3rr');
    expect(pages.selectedPicks.single.pageNumber, 3);
  });

  test('undo goes back one step at a time', () {
    pages
      ..add(b, 1)
      ..toggle(pages.entries[0])
      ..removeSelected();
    expect(shown(), ['a2', 'a3', 'a4', 'a5', 'b1']);
    pages.undo();
    expect(shown(), ['a1', 'a2', 'a3', 'a4', 'a5', 'b1']);
    pages.undo();
    expect(shown(), ['a1', 'a2', 'a3', 'a4', 'a5']);
    expect(pages.changed, isFalse);
  });

  test('moving a page to where it already is changes nothing', () {
    pages.move(pages.entries[2], 2);
    expect(pages.changed, isFalse);
  });

  test('knows when the whole first file is still used', () {
    pages.add(b, 2);
    expect(keepsWholeFile(a, 5, pages.picks), isTrue);
    pages
      ..toggle(pages.entries[3])
      ..removeSelected();
    expect(keepsWholeFile(a, 5, pages.picks), isFalse);
  });
}
