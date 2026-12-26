import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../downloads/checked_download.dart';
import '../settings/settings_store.dart';
import 'app_version.dart';

const appRepository = 'https://github.com/manula-sameera/pocketfolio';
const appReleases = '$appRepository/releases';

@immutable
class AppUpdate {
  const AppUpdate({required this.version, required this.url, required this.bytes, required this.sha256});

  /// Reads `update.json`. Files are always taken from this app's own releases.
  factory AppUpdate.fromJson(Map<String, dynamic> json, String target, {String releases = appReleases}) {
    final version = AppVersion.parse(json['version'] as String);
    final file = (json['files'] as Map<String, dynamic>)[target] as Map<String, dynamic>;
    final name = Uri.encodeComponent(file['name'] as String);
    return AppUpdate(
      version: version,
      url: Uri.parse('$releases/download/v${version.name}/$name'),
      bytes: file['bytes'] as int,
      sha256: file['sha256'] as String,
    );
  }

  final AppVersion version;
  final Uri url;
  final int bytes;
  final String sha256;
}

enum UpdateStatus { idle, checking, upToDate, checkFailed, available, downloading, downloadFailed, installFailed }

/// Looks for a newer release of the app, downloads it and starts its installation.
class UpdateStore extends ChangeNotifier {
  UpdateStore({
    required this.directory,
    required this.currentVersion,
    required this.settings,
    required this.target,
    required this.install,
    this.releases = appReleases,
    this.now = DateTime.now,
  });

  static const _pauseBetweenChecks = Duration(minutes: 10);

  final Directory directory;
  final AppVersion currentVersion;
  final SettingsStore settings;

  /// The kind of build that is running. Null where the app cannot update itself.
  final String? target;
  final Future<void> Function(File file) install;
  final String releases;
  final DateTime Function() now;

  UpdateStatus _status = UpdateStatus.idle;
  AppUpdate? _update;

  /// When GitHub last answered since the app was started.
  DateTime? _lastAnswer;
  double _progress = 0;
  HttpClient? _download;

  bool get supported => target != null;
  UpdateStatus get status => _status;
  AppUpdate? get update => _update;
  double get progress => _progress;

  File _file(AppVersion version) =>
      File(p.join(directory.path, '${version.name}${target!.startsWith('windows') ? '.exe' : '.apk'}'));

  void _set(UpdateStatus status) {
    _status = status;
    notifyListeners();
  }

  /// Deletes updates that are installed by now, and downloads that were cut off.
  Future<void> load() async {
    if (!supported) return;
    await directory.create(recursive: true);
    await for (final file in directory.list()) {
      try {
        if (AppVersion.parse(p.basenameWithoutExtension(file.path)) > currentVersion) continue;
        await file.delete();
      } on FormatException {
        await file.delete();
      } on FileSystemException {
        // Windows may still be using the installer that has just run. It is deleted next time.
      }
    }
  }

  /// Checks when the app is started or comes back to the screen, if the user allows it.
  /// True if there is an update that was not found before.
  ///
  /// Android often keeps the app running after the user leaves it, so opening it again is not always a new start.
  /// File pickers and permission questions also bring it back, so there is a short pause between checks.
  Future<bool> checkOnOpen() async {
    if (!supported || !settings.automaticUpdates || _update != null) return false;
    // A last answer in the future means that the clock was changed.
    if (_lastAnswer case final last? when !last.isAfter(now()) && now().difference(last) < _pauseBetweenChecks) {
      return false;
    }
    final found = await check();
    // Being offline is normal, so an automatic check does not report it.
    if (_status == UpdateStatus.checkFailed) _set(UpdateStatus.idle);
    return found;
  }

  /// True if there is an update.
  Future<bool> check() async {
    if (_status == UpdateStatus.checking || _status == UpdateStatus.downloading) return false;
    _set(UpdateStatus.checking);
    final client = newDownloadClient();
    try {
      final text = await _read(client).timeout(const Duration(seconds: 30));
      final latest = AppUpdate.fromJson(jsonDecode(text) as Map<String, dynamic>, target!, releases: releases);
      _lastAnswer = now();
      final newer = latest.version > currentVersion;
      _update = newer ? latest : null;
      _set(newer ? UpdateStatus.available : UpdateStatus.upToDate);
      return newer;
    } on Object catch (error) {
      // A TypeError means that the file does not have the expected contents.
      if (error is! Exception && error is! TypeError) rethrow;
      _update = null;
      _set(UpdateStatus.checkFailed);
      return false;
    } finally {
      client.close(force: true);
    }
  }

  Future<String> _read(HttpClient client) async {
    // Every release has this small file. GitHub sends this address to the newest one.
    final feed = Uri.parse('$releases/latest/download/update.json');
    final response = await (await client.getUrl(feed)).close();
    if (response.statusCode != HttpStatus.ok) throw HttpException('Status ${response.statusCode}');
    return utf8.decodeStream(response);
  }

  /// Downloads the update if it is not here yet, and starts installing it.
  Future<void> downloadAndInstall() async {
    final update = _update;
    if (update == null || _status == UpdateStatus.downloading) return;
    final file = _file(update.version);
    final client = _download = newDownloadClient();
    _progress = 0;
    _set(UpdateStatus.downloading);
    try {
      if (!await file.exists() || !await matchesFile(file, bytes: update.bytes, sha256: update.sha256)) {
        if (_download == null) return _set(UpdateStatus.available);
        final part = File('${file.path}.part');
        await downloadChecked(
          client: client,
          url: update.url,
          to: part,
          bytes: update.bytes,
          sha256: update.sha256,
          onProgress: (progress) {
            _progress = progress;
            notifyListeners();
          },
        );
        await part.rename(file.path);
      }
    } on Exception {
      _set(_download == null ? UpdateStatus.available : UpdateStatus.downloadFailed);
      return;
    } finally {
      client.close(force: true);
    }
    if (_download == null) return _set(UpdateStatus.available);
    _download = null;
    try {
      await install(file);
      // On Android the user may still say no, so the update can be started again.
      _set(UpdateStatus.available);
    } on Exception {
      _set(UpdateStatus.installFailed);
    }
  }

  void cancelDownload() {
    final client = _download;
    _download = null;
    client?.close(force: true);
  }
}
