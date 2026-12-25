import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pocketfolio/app.dart';
import 'package:pocketfolio/downloads/download_store.dart';
import 'package:pocketfolio/library/library_store.dart';
import 'package:pocketfolio/scan/scan_session.dart';
import 'package:pocketfolio/settings/settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('pocketfolio'));
  tearDown(() => root.deleteSync(recursive: true));

  Future<void> start(WidgetTester tester, Size size, List<String> names) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final items = [
      for (final name in names)
        LibraryItem(
          id: name,
          name: name,
          path: p.join(root.path, name),
          openedAt: DateTime.now(),
          ownsFile: true,
          pageCount: 4,
        ).toJson(),
    ];
    File(p.join(root.path, 'library.json')).writeAsStringSync(jsonEncode(items));
    final library = LibraryStore(directory: root, copyFiles: true);
    final scan = ScanSession(directory: Directory(p.join(root.path, 'scan')));
    final downloads = DownloadStore(directory: Directory(p.join(root.path, 'downloads')));
    final settings = await tester.runAsync(() async {
      await library.load();
      await scan.load();
      await downloads.load();
      return SettingsStore(await SharedPreferences.getInstance());
    });
    await tester.pumpWidget(PocketFolioApp(library: library, scan: scan, downloads: downloads, settings: settings!));
    await tester.pumpAndSettle();
  }

  for (final width in [320.0, 360.0, 800.0, 1366.0]) {
    testWidgets('empty library and settings fit at $width wide', (tester) async {
      await start(tester, Size(width, 700), []);
      expect(find.text('No documents yet'), findsOneWidget);
      await tester.tap(find.text('Downloads'));
      await tester.pumpAndSettle();
      expect(find.text('Download'), findsNWidgets(2));
      expect(find.text('1.7 MB'), findsOneWidget);
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Appearance'), findsOneWidget);
    });

    testWidgets('file list fits and filters at $width wide', (tester) async {
      await start(tester, Size(width, 700), ['Lease agreement with a very long name for a phone.pdf', 'Invoice.pdf']);
      expect(find.text('Invoice.pdf'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'LEASE');
      await tester.pumpAndSettle();
      expect(find.text('Invoice.pdf'), findsNothing);
      expect(find.textContaining('Lease'), findsOneWidget);
    });
  }

  testWidgets('dark theme uses the chosen background', (tester) async {
    await start(tester, const Size(360, 700), []);
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    final context = tester.element(find.text('Appearance'));
    expect(Theme.of(context).scaffoldBackgroundColor, const Color(0xFF191919));
  });

  for (final width in [320.0, 1366.0]) {
    testWidgets('empty scan fits at $width wide', (tester) async {
      await start(tester, Size(width, 700), []);
      await tester.tap(find.text('Scan'));
      await tester.pumpAndSettle();
      expect(find.text('Add your first page'), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('No documents yet'), findsOneWidget);
    });
  }

  testWidgets('removing a file asks first', (tester) async {
    await start(tester, const Size(360, 700), ['Invoice.pdf']);
    await tester.tap(find.byTooltip('More options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove from library'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Invoice.pdf'), findsOneWidget);
  });
}
