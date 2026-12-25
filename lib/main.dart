import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'downloads/download_store.dart';
import 'library/library_store.dart';
import 'scan/scan_session.dart';
import 'settings/settings_store.dart';
import 'updates/app_version.dart';
import 'updates/update_installer.dart';
import 'updates/update_store.dart';

Future<void> main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Hanken Grotesk',
    ], await rootBundle.loadString('assets/licenses/HankenGrotesk-OFL.txt'));
    yield LicenseEntryWithLineBreaks([
      'Noto Sans Sinhala',
    ], await rootBundle.loadString('assets/licenses/NotoSansSinhala-OFL.txt'));
    yield LicenseEntryWithLineBreaks(['HarfBuzz'], await rootBundle.loadString('assets/licenses/HarfBuzz-OldMIT.txt'));
    yield LicenseEntryWithLineBreaks([
      'Tesseract OCR',
      'Tesseract language data',
    ], await rootBundle.loadString('assets/licenses/Tesseract-Apache-2.0.txt'));
    yield LicenseEntryWithLineBreaks([
      'Leptonica',
    ], await rootBundle.loadString('assets/licenses/Leptonica-BSD-2-Clause.txt'));
    if (Platform.isAndroid) {
      yield LicenseEntryWithLineBreaks([
        'AndroidX CameraX',
      ], await rootBundle.loadString('assets/licenses/AndroidX-Apache-2.0.txt'));
      yield LicenseEntryWithLineBreaks([
        'libyuv',
      ], await rootBundle.loadString('assets/licenses/libyuv-BSD-3-Clause.txt'));
    }
  });
  final directory = await getApplicationSupportDirectory();
  final library = LibraryStore(directory: directory, copyFiles: Platform.isAndroid || Platform.isIOS);
  await library.load();
  final scan = ScanSession(directory: Directory(p.join(directory.path, 'scan')));
  await scan.load();
  final downloads = DownloadStore(directory: Directory(p.join(directory.path, 'downloads')));
  await downloads.load();
  final settings = SettingsStore(await SharedPreferences.getInstance());
  final updates = UpdateStore(
    directory: Directory(p.join(directory.path, 'updates')),
    currentVersion: AppVersion.fromPubspec(await rootBundle.loadString('pubspec.yaml')),
    settings: settings,
    target: currentUpdateTarget(),
    install: installUpdate,
  );
  await updates.load();
  final pdf = arguments.where((argument) => argument.toLowerCase().endsWith('.pdf')).firstOrNull;
  runApp(
    PocketFolioApp(
      library: library,
      scan: scan,
      downloads: downloads,
      settings: settings,
      updates: updates,
      initialFile: pdf,
    ),
  );
}
