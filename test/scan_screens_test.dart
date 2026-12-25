import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pocketfolio/engine/page_finder.dart';
import 'package:pocketfolio/engine/page_image.dart';
import 'package:pocketfolio/engine/scan_engine.dart';
import 'package:pocketfolio/l10n/app_localizations.dart';
import 'package:pocketfolio/scan/camera_screen.dart';
import 'package:pocketfolio/scan/page_preview_screen.dart';
import 'package:pocketfolio/scan/scan_session.dart';
import 'package:pocketfolio/theme.dart';

class FakeEngine extends ScanEngine {
  @override
  Future<FoundPage?> detect(String path) async => null;

  @override
  Future<({int width, int height})> render({
    required String source,
    required String target,
    required PageCorners corners,
    required int quarterTurns,
    required ScanLook look,
  }) async {
    File(source).copySync(target);
    return (width: 30, height: 40);
  }
}

void main() {
  const camera = MethodChannel('pocketfolio/camera');
  late Directory root;
  late ScanSession session;

  setUp(() async {
    root = Directory.systemTemp.createTempSync('pocketfolio');
    session = ScanSession(directory: Directory(p.join(root.path, 'scan')), engine: FakeEngine());
    await session.load();
  });
  tearDown(() => root.deleteSync(recursive: true));

  String picture(String name) {
    final file = File(p.join(root.path, name))..writeAsBytesSync(img.encodePng(img.Image(width: 30, height: 40)));
    return file.path;
  }

  /// Lets the pages and the last save finish, so that the folder can be deleted.
  Future<void> finish(WidgetTester tester) async {
    var saved = false;
    unawaited(session.setLook(ScanLook.grey).then((_) => saved = true));
    for (var i = 0; i < 200 && !(saved && session.ready); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 5));
    }
    expect((saved, session.ready), (true, true));
  }

  Future<void> show(WidgetTester tester, Widget screen, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: screen,
      ),
    );
    await tester.pump();
  }

  for (final size in const [Size(320, 560), Size(412, 850), Size(1000, 700)]) {
    testWidgets('preview changes the style of one page or of all at $size', (tester) async {
      await tester.runAsync(() async {
        await session.addPhoto(picture('a.png'));
        await session.addPhoto(picture('b.png'));
      });
      final [first, second] = session.pages;
      await show(tester, PagePreviewScreen(session: session, first: second), size);
      expect(find.text('Page 2 of 2'), findsOneWidget);
      expect(find.text('Use this style for all pages'), findsNothing);

      await tester.tap(find.text('Black and white'));
      await tester.pump();
      expect(second.edit.look, ScanLook.blackAndWhite);
      expect(first.edit.look, ScanLook.colour);

      await tester.tap(find.text('Use this style for all pages'));
      await tester.pump();
      expect(first.edit.look, ScanLook.blackAndWhite);
      expect(tester.takeException(), isNull);
      await finish(tester);
    });
  }

  for (final size in const [Size(320, 560), Size(412, 850), Size(800, 1280)]) {
    testWidgets('camera takes a steady page once by itself at $size', (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      var photos = 0, wanted = 0;
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, (call) async => 1);
      messenger.setMockMethodCallHandler(camera, (call) async {
        if (call.method == 'nextFrame') wanted++;
        return call.method == 'takePhoto' ? picture('photo${photos++}.png') : null;
      });
      Future<void> send(String method, Object? arguments) => messenger.handlePlatformMessage(
        camera.name,
        camera.codec.encodeMethodCall(MethodCall(method, arguments)),
        (_) {},
      );

      await show(tester, CameraScreen(session: session), size);
      await tester.runAsync(() => send('ready', true));
      await tester.pump();
      expect(find.text('Point the camera at a page'), findsOneWidget);

      // A white page on a dark table.
      const width = 640, height = 480;
      final bytes = Uint8List(width * height)..fillRange(0, width * height, 60);
      for (var y = 60; y < 420; y++) {
        bytes.fillRange(y * width + 80, y * width + 560, 230);
      }
      final frame = {'bytes': bytes, 'width': width, 'height': height, 'rowStride': width, 'rotation': 90};
      Future<void> sendFrames(int count) => tester.runAsync(() async {
        for (var i = 0; i < count; i++) {
          final before = wanted;
          await send('frame', frame);
          for (var wait = 0; wanted == before; wait++) {
            if (wait > 400) fail('No next frame was asked for.');
            await Future<void>.delayed(const Duration(milliseconds: 5));
          }
          await Future<void>.delayed(const Duration(milliseconds: 150));
        }
      });

      await sendFrames(2);
      await tester.pump();
      expect(find.text('Page found. Hold still.'), findsOneWidget);
      await sendFrames(12);
      await tester.pump();
      expect(photos, 1);
      expect(session.pages, hasLength(1));
      expect(session.pages.single.edit.corners.first.distanceTo(const Corner(0.125, 0.125)), lessThan(0.02));
      expect(find.text('Saved. Move to the next page.'), findsOneWidget);
      expect(find.text('Done, 1'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await finish(tester);
      messenger.setMockMethodCallHandler(camera, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
    });
  }
}
