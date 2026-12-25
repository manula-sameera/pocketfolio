import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pocketfolio/engine/page_finder.dart';
import 'package:pocketfolio/engine/page_image.dart';
import 'package:pocketfolio/engine/scan_engine.dart';
import 'package:pocketfolio/scan/scan_session.dart';

const found = [Corner(0.1, 0.1), Corner(0.9, 0.1), Corner(0.9, 0.9), Corner(0.1, 0.9)];

class FakeEngine extends ScanEngine {
  final looks = <ScanLook>[];
  List<String> written = [];

  @override
  Future<FoundPage?> detect(String path) async {
    final text = await File(path).readAsString();
    if (text == 'bad') throw const FormatException();
    return text == 'plain' ? null : (corners: found, certain: text != 'doubtful');
  }

  @override
  Future<({int width, int height})> render({
    required String source,
    required String target,
    required PageCorners corners,
    required int quarterTurns,
    required ScanLook look,
  }) async {
    looks.add(look);
    final text = await File(source).readAsString();
    if (text == 'unmakeable') throw const FormatException();
    await File(target).writeAsString(text);
    return (width: 10, height: 20);
  }

  @override
  Future<void> writePdf(List<({String path, int width, int height})> pages, String target) async {
    written = [for (final page in pages) await File(page.path).readAsString()];
    await File(target).writeAsString('pdf');
  }
}

void main() {
  late Directory root;
  late FakeEngine engine;

  Future<ScanSession> open() async {
    final session = ScanSession(directory: Directory(p.join(root.path, 'scan')), engine: engine);
    await session.load();
    return session;
  }

  Future<ScanPage> add(ScanSession session, String text) async =>
      session.addPhoto((await File(p.join(root.path, '$text.jpg')).writeAsString(text)).path);

  setUp(() async {
    root = await Directory.systemTemp.createTemp('pocketfolio');
    engine = FakeEngine();
  });
  tearDown(() => root.delete(recursive: true));

  test('uses found edges, or the whole photo', () async {
    final session = await open();
    expect((await add(session, 'page')).edit.corners, found);
    expect((await add(session, 'plain')).edit.corners, wholePhoto);
    await session.writePdf();
  });

  test('trusts the camera view when the photo gives no certain answer', () async {
    final session = await open();
    const seen = [Corner(0.2, 0.2), Corner(0.8, 0.2), Corner(0.8, 0.8), Corner(0.2, 0.8)];
    Future<PageCorners> addSeen(String text) async {
      final file = await File(p.join(root.path, text)).writeAsString(text);
      return (await session.addPhoto(file.path, seen: seen)).edit.corners;
    }

    expect(await addSeen('page'), found);
    expect(await addSeen('doubtful'), seen);
    expect(await addSeen('plain'), seen);
    expect((await add(session, 'doubtful')).edit.corners, found);
    await session.writePdf();
  });

  test('saves pages in the order the user chose', () async {
    final session = await open();
    await add(session, 'a');
    await add(session, 'b');
    final c = await add(session, 'c');
    await session.move(c, 0);
    await session.writePdf();
    expect(engine.written, ['c', 'a', 'b']);
  });

  test('comes back with its pages and edits after the app is closed', () async {
    final first = await open();
    final a = await add(first, 'a');
    await add(first, 'b');
    await first.edit(a, a.edit.copyWith(quarterTurns: 3));
    await first.setLook(ScanLook.grey);
    await first.writePdf();

    final second = await open();
    expect(second.pages.map((page) => page.edit.quarterTurns), [3, 0]);
    expect(second.look, ScanLook.grey);
    await add(second, 'c');
    await second.writePdf();
    expect(engine.written, ['a', 'b', 'c']);
  });

  test('the last of several quick changes wins', () async {
    final session = await open();
    final page = await add(session, 'a');
    unawaited(session.setLook(ScanLook.grey));
    final saved = session.setLook(ScanLook.blackAndWhite);
    await session.writePdf();
    await saved;
    expect(page.ready, isTrue);
    expect(engine.looks.last, ScanLook.blackAndWhite);
  });

  test('refuses files that are not pictures, and to save without a failed page', () async {
    final session = await open();
    await expectLater(add(session, 'bad'), throwsFormatException);
    expect(session.pages, isEmpty);
    final page = await add(session, 'unmakeable');
    await expectLater(session.writePdf(), throwsStateError);
    expect(page.failed, isTrue);
  });

  test('clearing leaves no photos or pages on the phone', () async {
    final session = await open();
    await add(session, 'a');
    await session.remove(await add(session, 'b'));
    await session.writePdf().then((file) => file.delete());
    await session.clear();
    expect(session.directory.listSync().map((f) => p.basename(f.path)), ['session.json']);
  });
}
