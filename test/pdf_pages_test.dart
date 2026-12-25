import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';
import 'package:pocketfolio/engine/pdf_pages.dart';

const apples = PageSource('test/data/five-pages.pdf');
const lemons = PageSource('test/data/locked.pdf', password: 'secret');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late String target;
  setUp(() {
    root = Directory.systemTemp.createTempSync('pocketfolio');
    Pdfrx.cacheDirectoryPath = root.path;
    target = p.join(root.path, 'new.pdf');
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<List<String>> read({String? password}) async {
    final document = await PageSource(target, password: password).open();
    final pages = [
      for (final page in document.pages) '${(await page.loadText())!.fullText.trim()}/${page.rotation.index}',
    ];
    await document.dispose();
    return pages;
  }

  PagePick apple(int page, [int turns = 0]) => PagePick(apples, page, quarterTurns: turns);

  test('reorders, turns and removes pages', () async {
    await writePages(base: apples, picks: [apple(5), apple(1, 1), apple(3, 2)], target: target);
    expect(await read(), ['apple5/0', 'apple1/1', 'apple3/2']);
  });

  test('keeps only the first pages', () async {
    await writePages(base: apples, picks: [apple(1), apple(2)], target: target);
    expect(await read(), ['apple1/0', 'apple2/0']);
  });

  test('removed pages are not left inside the file', () async {
    // Every page has a link to page 5, and bookmarks point to all pages.
    await writePages(base: apples, picks: [apple(2)], target: target);
    expect(await read(), ['apple2/0']);
    final content = latin1.decode(File(target).readAsBytesSync());
    expect(RegExp(r'/Type\s*/Page\b').allMatches(content), hasLength(1));
    expect('stream\r\n'.allMatches(content).length, lessThanOrEqualTo(2), reason: 'one page has one content stream');
  });

  test('joins pages from another file, including a locked one', () async {
    await writePages(
      base: apples,
      picks: [apple(1), const PagePick(lemons, 2), const PagePick(lemons, 1, quarterTurns: 3), apple(2)],
      target: target,
    );
    expect(await read(), ['apple1/0', 'lemon2/0', 'lemon1/3', 'apple2/0']);
  });

  test('a locked file stays locked while all its pages are used', () async {
    const lemon = [PagePick(lemons, 3), PagePick(lemons, 1), PagePick(lemons, 2)];
    await writePages(base: lemons, picks: lemon, target: target);
    await expectLater(PageSource(target).open(), throwsA(isA<PdfPasswordException>()));
    expect(await read(password: 'secret'), ['lemon3/0', 'lemon1/0', 'lemon2/0']);

    // The editor warns the user about this case.
    await writePages(base: lemons, picks: lemon.sublist(0, 2), target: target);
    expect(await read(), ['lemon3/0', 'lemon1/0']);
  });

  test('keeps bookmarks', () async {
    await writePages(base: apples, picks: [apple(2), apple(1), apple(3), apple(4), apple(5)], target: target);
    final document = await PageSource(target).open();
    final outline = await document.loadOutline();
    expect(outline.map((node) => '${node.title}>${node.dest?.pageNumber}'), [
      'Mark 1>2',
      'Mark 2>1',
      'Mark 3>3',
      'Mark 4>4',
      'Mark 5>5',
    ]);
    await document.dispose();
  });

  test('reads whether a file allows its pages to be changed', () async {
    final document = await const PageSource('test/data/no-changes.pdf').open();
    expect(document.permissions?.allowsDocumentAssembly, isFalse);
    await document.dispose();
  });
}
