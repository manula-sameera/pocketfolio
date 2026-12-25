import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pocketfolio/downloads/catalog.dart';
import 'package:pocketfolio/downloads/download_store.dart';

void main() {
  late Directory root;
  late HttpServer server;
  late DownloadItem item;
  late List<int> served;
  final content = List.generate(100000, (i) => i % 251);

  setUp(() async {
    root = Directory.systemTemp.createTempSync('pocketfolio');
    served = content;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      if (request.uri.path == '/slow') {
        request.response
          ..bufferOutput = false
          ..add(content.sublist(0, 1000));
        await request.response.flush();
        return;
      }
      request.response.add(served);
      await request.response.close();
    });
    item = DownloadItem(
      id: 'eng',
      url: 'http://127.0.0.1:${server.port}/file',
      bytes: content.length,
      sha256: '${sha256.convert(content)}',
    );
  });
  tearDown(() async {
    await server.close(force: true);
    root.deleteSync(recursive: true);
  });

  Future<DownloadStore> open(DownloadItem item) async {
    final store = DownloadStore(directory: root, items: [item]);
    await store.load();
    return store;
  }

  test('downloads, keeps and deletes a file', () async {
    final store = await open(item);
    expect(store.isReady(item), isFalse);
    expect(await Future.wait([store.download(item), store.download(item)]), [true, true]);
    expect(store.isReady(item), isTrue);
    expect(File(p.join(root.path, 'eng.traineddata')).readAsBytesSync(), content);
    expect((await open(item)).isReady(item), isTrue);
    await store.delete(item);
    expect(root.listSync(), isEmpty);
  });

  test('never keeps a file that is not the expected one', () async {
    final store = await open(item);
    for (final wrong in [
      [...content.sublist(1), 7],
      content.sublist(1),
      [...content, 7],
    ]) {
      served = wrong;
      expect(await store.download(item), isFalse);
      expect(store.hasFailed(item), isTrue);
      expect(root.listSync(), isEmpty);
    }
    served = content;
    expect(await store.download(item), isTrue);
    expect(store.hasFailed(item), isFalse);
  });

  test('a cancelled download leaves nothing behind', () async {
    final slow = DownloadItem(
      id: 'eng',
      url: 'http://127.0.0.1:${server.port}/slow',
      bytes: content.length,
      sha256: item.sha256,
    );
    final store = await open(slow);
    final done = store.download(slow);
    while (store.progress(slow) == 0) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    store.cancel(slow);
    expect(await done, isFalse);
    expect(store.hasFailed(slow), isFalse);
    expect(store.progress(slow), isNull);
    expect(root.listSync(), isEmpty);
  });

  test('takes a file that the user already has, whatever its name', () async {
    final store = await open(item);
    final outside = Directory.systemTemp.createTempSync('pocketfolio');
    addTearDown(() => outside.deleteSync(recursive: true));
    final good = File(p.join(outside.path, 'renamed.bin'))..writeAsBytesSync(content);
    final bad = File(p.join(outside.path, 'eng.traineddata'))..writeAsBytesSync([...content.sublist(1), 7]);
    expect(await store.addFile(bad.path), isNull);
    expect(store.isReady(item), isFalse);
    expect(await store.addFile(good.path), item);
    expect(store.isReady(item), isTrue);
    expect(good.existsSync(), isTrue);
  });
}
