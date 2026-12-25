import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pocketfolio/engine/pdf_inspector.dart';
import 'package:pocketfolio/library/library_store.dart';

void main() {
  late Directory root;
  late DateTime clock;

  Future<PdfInfo> inspect(String path, String thumbnail) async {
    if (p.basename(path).contains('bad') || await File(path).readAsString() == 'bad') throw const FormatException();
    await File(thumbnail).writeAsString('picture');
    return const PdfInfo(pageCount: 3);
  }

  LibraryStore store({required bool copyFiles}) => LibraryStore(
    directory: Directory(p.join(root.path, 'app')),
    copyFiles: copyFiles,
    inspect: inspect,
    now: () => clock = clock.add(const Duration(minutes: 1)),
  );

  Future<File> source(String name, String content) => File(p.join(root.path, name)).writeAsString(content);

  setUp(() async {
    root = await Directory.systemTemp.createTemp('pocketfolio');
    clock = DateTime(2026, 12, 25);
  });
  tearDown(() => root.delete(recursive: true));

  test('keeps a copy, the order and the last page after a restart', () async {
    final first = store(copyFiles: true);
    await first.load();
    final a = await first.add((await source('a.pdf', 'a')).path);
    await first.add((await source('b.pdf', 'b')).path);
    await first.setLastPage(a.id, 2);
    await first.markOpened(first.items.last);
    await File(p.join(root.path, 'a.pdf')).delete();

    final second = store(copyFiles: true);
    await second.load();
    expect(second.items.map((i) => i.name), ['a.pdf', 'b.pdf']);
    expect(second.items.first.lastPage, 2);
    expect(await File(second.items.first.path).readAsString(), 'a');
  });

  test('opening the same file again does not add it twice', () async {
    for (final copy in [true, false]) {
      final library = LibraryStore(
        directory: Directory(p.join(root.path, 'app-$copy')),
        copyFiles: copy,
        inspect: inspect,
        now: () => clock = clock.add(const Duration(minutes: 1)),
      );
      await library.load();
      final file = await source('same.pdf', 'same');
      await library.add(file.path);
      await library.add(file.path);
      expect(library.items, hasLength(1));
    }
  });

  test('two different files with one name are both kept', () async {
    final library = store(copyFiles: true);
    await library.load();
    final file = await source('report.pdf', 'one');
    await library.add(file.path);
    await file.writeAsString('two');
    await library.add(file.path);
    expect(library.items, hasLength(2));
  });

  test('a file that cannot be read leaves nothing behind', () async {
    final library = store(copyFiles: true);
    await library.load();
    await expectLater(library.add((await source('x.pdf', 'bad')).path), throwsFormatException);
    expect(library.items, isEmpty);
    expect(Directory(p.join(root.path, 'app', 'files')).listSync(), isEmpty);
  });

  test('removing deletes the app copy but never an original', () async {
    final file = await source('mine.pdf', 'mine');
    final copying = store(copyFiles: true);
    await copying.load();
    final copy = await copying.add(file.path);
    await copying.remove(copy);
    expect(File(copy.path).existsSync(), isFalse);
    expect(file.existsSync(), isTrue);

    final linking = store(copyFiles: false);
    await linking.load();
    await linking.remove(await linking.add(file.path));
    expect(file.existsSync(), isTrue);
  });

  test('a document made in the app is copied on desktop too, and marked as the only copy', () async {
    final library = store(copyFiles: false);
    await library.load();
    final file = await source('scan.pdf', 'scan');
    await library.addCreated(file.path, 'My scan.pdf');
    await file.delete();
    final reopened = store(copyFiles: false);
    await reopened.load();
    final item = reopened.items.single;
    expect((item.name, item.onlyCopy, item.ownsFile), ('My scan.pdf', true, true));
    expect(await File(item.path).readAsString(), 'scan');
  });

  test('saving changes replaces the copy of the app, but never a file of the user', () async {
    final marked = await source('marked.pdf', 'marked');
    final phone = store(copyFiles: true);
    await phone.load();
    final copy = await phone.add((await source('a.pdf', 'a')).path);
    final changed = await phone.saveChanges(copy.copyWith(lastPage: 2), marked.path, newName: 'a edited.pdf');
    expect(phone.items, [changed]);
    expect((changed.name, changed.lastPage), ('a.pdf', 2));
    expect(await File(changed.path).readAsString(), 'marked');
    expect(await File(copy.path).exists(), isFalse);

    final desktop = store(copyFiles: false);
    await desktop.load();
    final original = await desktop.add((await source('b.pdf', 'b')).path);
    await desktop.saveChanges(original, marked.path, newName: 'b edited.pdf');
    expect(desktop.items.map((item) => item.name), containsAll(['b.pdf', 'b edited.pdf']));
    expect(await File(original.path).readAsString(), 'b');
  });

  test('a damaged list is set aside', () async {
    final app = await Directory(p.join(root.path, 'app')).create();
    await File(p.join(app.path, 'library.json')).writeAsString('{not json');
    final library = store(copyFiles: true);
    await library.load();
    expect(library.items, isEmpty);
    expect(File(p.join(app.path, 'library.json.damaged')).existsSync(), isTrue);
  });
}
