import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'catalog.dart';

/// Optional files, kept in the app's own folder. This is the only part of the app that uses the internet.
class DownloadStore extends ChangeNotifier {
  DownloadStore({required this.directory, this.items = const [...readingLanguages, sinhalaModel]});

  final Directory directory;
  final List<DownloadItem> items;

  final Set<DownloadItem> _ready = {};
  final Map<DownloadItem, _Running> _running = {};
  final Set<DownloadItem> _failed = {};

  bool isReady(DownloadItem item) => _ready.contains(item);
  bool hasFailed(DownloadItem item) => _failed.contains(item);

  /// From 0 to 1 while [item] is downloading, otherwise null.
  double? progress(DownloadItem item) => _running[item]?.progress;

  /// The path of a file that is ready, otherwise null.
  String? path(DownloadItem item) => isReady(item) ? _file(item).path : null;

  File _file(DownloadItem item) => File(p.join(directory.path, item.fileName));

  Future<void> load() async {
    await directory.create(recursive: true);
    await for (final file in directory.list()) {
      if (file.path.endsWith('.part')) await file.delete();
    }
    for (final item in items) {
      // The fingerprint was checked before the file got its name.
      final file = _file(item);
      if (await file.exists() && await file.length() == item.bytes) _ready.add(item);
    }
  }

  /// Returns true once the file is on the device and checked. A second call waits for the same download.
  Future<bool> download(DownloadItem item) {
    if (item.url == null) return Future.value(isReady(item));
    if (_ready.contains(item)) return Future.value(true);
    if (_running[item] case final running?) return running.done;
    final running = _running[item] = _Running();
    _failed.remove(item);
    notifyListeners();
    return running.done = _download(item, running).whenComplete(() {
      _running.remove(item);
      notifyListeners();
    });
  }

  Future<bool> _download(DownloadItem item, _Running running) async {
    final part = File('${_file(item).path}.part');
    final client = running.client;
    try {
      final request = await client.getUrl(Uri.parse(item.url!));
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) throw HttpException('Status ${response.statusCode}');
      final out = part.openWrite();
      var received = 0;
      try {
        await out.addStream(
          response.timeout(const Duration(seconds: 30)).map((bytes) {
            received += bytes.length;
            if (received > item.bytes) throw const HttpException('The file is too long');
            final percent = received * 100 ~/ item.bytes;
            if (percent != (running.progress * 100).round()) {
              running.progress = percent / 100;
              notifyListeners();
            }
            return bytes;
          }),
        );
      } finally {
        await out.close();
      }
      if (!await _matches(part, item)) throw const HttpException('The file is not the expected one');
      await _keep(part, item);
      return true;
    } on Exception {
      if (!running.cancelled) _failed.add(item);
      if (await part.exists()) await part.delete();
      return false;
    } finally {
      client.close(force: true);
    }
  }

  void cancel(DownloadItem item) => _running[item]?.cancel();

  /// Adds a file that the user already has. Returns the item, or null if the file is none of them.
  Future<DownloadItem?> addFile(String path) async {
    final file = File(path);
    final length = await file.length();
    for (final item in items.where((item) => item.bytes == length)) {
      if (!await _matches(file, item)) continue;
      if (!_ready.contains(item)) {
        await _keep(await file.copy('${_file(item).path}.added.part'), item);
        notifyListeners();
      }
      return item;
    }
    return null;
  }

  Future<void> delete(DownloadItem item) async {
    _ready.remove(item);
    notifyListeners();
    final file = _file(item);
    if (await file.exists()) await file.delete();
  }

  Future<void> _keep(File checked, DownloadItem item) async {
    await checked.rename(_file(item).path);
    _ready.add(item);
    _failed.remove(item);
  }

  static Future<bool> _matches(File file, DownloadItem item) async =>
      await file.length() == item.bytes && '${await sha256.bind(file.openRead()).first}' == item.sha256;
}

class _Running {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  double progress = 0;
  bool cancelled = false;
  late Future<bool> done;

  void cancel() {
    cancelled = true;
    client.close(force: true);
  }
}
