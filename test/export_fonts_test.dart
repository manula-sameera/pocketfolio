import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:pocketfolio/export/export_fonts.dart';

// Alone in its file, because each file runs in a process of its own and PDFium must not have been started before.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('fonts load before any PDF is open', () async {
    Pdfrx.cacheDirectoryPath = '.dart_tool/pdfrx';
    final fonts = await ExportFonts.load();
    fonts.dispose();
  });
}
