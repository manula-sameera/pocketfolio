import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pocketfolio/settings/settings_store.dart';
import 'package:pocketfolio/updates/app_version.dart';
import 'package:pocketfolio/updates/update_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory root;
  late HttpServer server;
  late SettingsStore settings;
  late Map<String, Object?> feed;
  late List<int> served;
  late int feedStatus;
  late bool stall;
  final requests = <String>[];
  final installed = <String>[];
  final content = List.generate(100000, (i) => i % 251);

  setUp(() async {
    root = Directory.systemTemp.createTempSync('pocketfolio');
    SharedPreferences.setMockInitialValues({});
    settings = SettingsStore(await SharedPreferences.getInstance());
    requests.clear();
    installed.clear();
    served = content;
    feedStatus = 200;
    stall = false;
    feed = {
      'version': '0.2.0',
      'files': {
        'windows-x64': {'name': 'setup.exe', 'bytes': content.length, 'sha256': '${sha256.convert(content)}'},
      },
    };
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      requests.add(request.uri.path);
      if (request.uri.path.endsWith('update.json')) {
        request.response
          ..statusCode = feedStatus
          ..write(jsonEncode(feed));
      } else {
        if (stall) return;
        request.response.add(served);
      }
      await request.response.close();
    });
  });
  tearDown(() async {
    await server.close(force: true);
    root.deleteSync(recursive: true);
  });

  UpdateStore open({
    String version = '0.1.2+3',
    String? target = 'windows-x64',
    DateTime Function() now = DateTime.now,
  }) => UpdateStore(
    directory: Directory(p.join(root.path, 'updates')),
    currentVersion: AppVersion.parse(version),
    settings: settings,
    target: target,
    install: (file) async => installed.add(p.basename(file.path)),
    releases: 'http://127.0.0.1:${server.port}',
    now: now,
  );

  test('compares versions by number', () {
    AppVersion v(String text) => AppVersion.parse(text);
    expect(v('0.10.0') > v('0.9.9'), isTrue);
    expect(v('1.0.0') > v('0.99.99'), isTrue);
    expect(v('0.1.2+9') > v('0.1.2+3'), isFalse);
    expect(() => v('1.0'), throwsFormatException);
    final own = AppVersion.fromPubspec(File('pubspec.yaml').readAsStringSync());
    expect(own > v('0.0.1'), isTrue);
    expect(own.build, greaterThan(0));
  });

  test('takes files only from the app\'s own releases', () {
    final files = feed['files']! as Map<String, dynamic>;
    (files['windows-x64'] as Map<String, dynamic>)['name'] = '../../other/x.exe';
    final update = AppUpdate.fromJson(feed, 'windows-x64');
    expect(
      '${update.url}',
      'https://github.com/manula-sameera/pocketfolio/releases/download/v0.2.0/..%2F..%2Fother%2Fx.exe',
    );
  });

  test('finds a newer version, and none when it is the same or older', () async {
    final updates = open();
    expect(await updates.check(), isTrue);
    expect(updates.status, UpdateStatus.available);
    expect(updates.update!.version.name, '0.2.0');
    for (final version in ['0.2.0+9', '0.3.0+1']) {
      final newest = open(version: version);
      expect(await newest.check(), isFalse);
      expect(newest.status, UpdateStatus.upToDate);
    }
  });

  test('checks at every start, and again after a pause', () async {
    expect(await open(version: '0.2.0').checkOnOpen(), isFalse);
    var now = DateTime(2026);
    final updates = open(version: '0.2.0', now: () => now);
    expect(await updates.checkOnOpen(), isFalse);
    expect(requests, hasLength(2));
    now = now.add(const Duration(minutes: 9));
    await updates.checkOnOpen();
    expect(requests, hasLength(2));
    now = now.add(const Duration(minutes: 1));
    feed['version'] = '0.3.0';
    expect(await updates.checkOnOpen(), isTrue);
    // The user has been asked about it, so it is not offered again until the next start.
    now = now.add(const Duration(days: 1));
    expect(await updates.checkOnOpen(), isFalse);
    expect(requests, hasLength(3));
  });

  test('checks by itself only when allowed', () async {
    expect(await open(target: null).checkOnOpen(), isFalse);
    await settings.setAutomaticUpdates(false);
    expect(await open().checkOnOpen(), isFalse);
    expect(requests, isEmpty);
  });

  test('a failed check is shown only when the user asked, and is tried again', () async {
    feedStatus = 404;
    final updates = open();
    expect(await updates.checkOnOpen(), isFalse);
    expect(updates.status, UpdateStatus.idle);
    expect(await updates.checkOnOpen(), isFalse);
    expect(requests, hasLength(2));
    expect(await updates.check(), isFalse);
    expect(updates.status, UpdateStatus.checkFailed);
    feedStatus = 200;
    feed.remove('files');
    expect(await updates.check(), isFalse);
    expect(updates.status, UpdateStatus.checkFailed);
  });

  for (final wrong in ['changed', 'short', 'long']) {
    test('never installs a $wrong file', () async {
      served = switch (wrong) {
        'changed' => [...content.sublist(1), 7],
        'short' => content.sublist(1),
        _ => [...content, 7],
      };
      final updates = await _checked(open());
      await updates.downloadAndInstall();
      expect(requests.last, '/download/v0.2.0/setup.exe');
      expect(updates.status, UpdateStatus.downloadFailed);
      expect(installed, isEmpty);
      expect(updates.directory.listSync(), isEmpty);
    });
  }

  test('downloads once, installs, and cleans up after the update', () async {
    final updates = await _checked(open());
    await updates.downloadAndInstall();
    expect(installed, ['0.2.0.exe']);
    expect(updates.status, UpdateStatus.available);
    await updates.downloadAndInstall();
    expect(installed, hasLength(2));
    expect(requests.where((path) => path.endsWith('setup.exe')), hasLength(1));

    File(p.join(updates.directory.path, '0.2.0.exe.part')).writeAsStringSync('cut off');
    await open().load();
    expect([for (final file in updates.directory.listSync()) p.basename(file.path)], ['0.2.0.exe']);
    await open(version: '0.2.0+4').load();
    expect(updates.directory.listSync(), isEmpty);
  });

  test('cancelling a download goes back to the question', () async {
    stall = true;
    final updates = await _checked(open());
    final done = updates.downloadAndInstall();
    updates.cancelDownload();
    await done;
    expect(updates.status, UpdateStatus.available);
    final started = updates.downloadAndInstall();
    while (!requests.last.endsWith('setup.exe')) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    updates.cancelDownload();
    await started;
    expect(updates.status, UpdateStatus.available);
    expect(installed, isEmpty);
  });
}

Future<UpdateStore> _checked(UpdateStore updates) async {
  await updates.load();
  expect(await updates.check(), isTrue);
  return updates;
}
