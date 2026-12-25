import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'library/library_store.dart';
import 'settings/settings_store.dart';

Future<void> main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Hanken Grotesk',
    ], await rootBundle.loadString('assets/licenses/HankenGrotesk-OFL.txt'));
  });
  final library = LibraryStore(
    directory: await getApplicationSupportDirectory(),
    copyFiles: Platform.isAndroid || Platform.isIOS,
  );
  await library.load();
  final settings = SettingsStore(await SharedPreferences.getInstance());
  final pdf = arguments.where((argument) => argument.toLowerCase().endsWith('.pdf')).firstOrNull;
  runApp(PocketFolioApp(library: library, settings: settings, initialFile: pdf));
}
