import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:pocketfolio/engine/page_finder.dart';
import 'package:pocketfolio/engine/page_image.dart';
import 'package:pocketfolio/engine/scan_engine.dart';
import 'package:pocketfolio/scan/steady_page.dart';

const corners = [Corner(0.15, 0.1), Corner(0.88, 0.16), Corner(0.93, 0.9), Corner(0.08, 0.85)];

/// A sheet of paper on a wooden table, with a shadow from left to right and a black mark near the page's top left.
PageImage photo({int paper = 235, List<int> table = const [130, 90, 55], double light = 1}) {
  const width = 900, height = 1200;
  final image = PageImage(width, height);
  final noise = Random(1);
  final p = [for (final c in corners) Point(c.x * width, c.y * height)];
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      var inside = true;
      for (var i = 0; i < 4; i++) {
        final a = p[i], b = p[(i + 1) % 4];
        if ((b.x - a.x) * (y - a.y) - (b.y - a.y) * (x - a.x) < 0) inside = false;
      }
      final shade = light * (1 - 0.35 * x / width);
      final mark = inside && x > 200 && x < 300 && y > 200 && y < 300;
      final colour = mark
          ? const [25, 25, 25]
          : inside
          ? [paper, paper, paper - 12]
          : table;
      final i = (y * width + x) * 4;
      for (var c = 0; c < 3; c++) {
        image.data[i + c] = (colour[c] * shade + noise.nextInt(9) - 4).round().clamp(0, 255);
      }
      image.data[i + 3] = 255;
    }
  }
  return image;
}

int red(PageImage image, double x, double y) =>
    image.data[((y * image.height).toInt() * image.width + (x * image.width).toInt()) * 4];

void main() {
  test('finds the page within one percent of each corner', () {
    final found = findPage(photo())!;
    for (var i = 0; i < 4; i++) {
      expect(found[i].distanceTo(corners[i]), lessThan(0.012), reason: 'corner $i');
    }
  });

  test('finds the page on a light table and in poor light', () {
    for (final (name, picture) in [
      ('light table', photo(table: const [205, 200, 190])),
      ('dark table', photo(table: const [40, 38, 36])),
      ('poor light', photo(light: 0.3)),
    ]) {
      final found = findPage(picture);
      expect(found, isNotNull, reason: name);
      for (var i = 0; i < 4; i++) {
        expect(found![i].distanceTo(corners[i]), lessThan(0.015), reason: '$name, corner $i');
      }
    }
  });

  test('finds the page in a sideways camera frame', () {
    final upright = photo();
    // The camera's own picture is 1200 wide and must be turned 90 degrees clockwise to stand upright.
    const width = 1200, height = 900, rowStride = 1216;
    final bytes = Uint8List(rowStride * height);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        bytes[y * rowStride + x] = upright.data[(x * 900 + 899 - y) * 4 + 1];
      }
    }
    final found = findPageInPreview(bytes, width: width, height: height, rowStride: rowStride)!;
    expect(found.certain, isTrue);
    final turned = uprightCorners(found.corners, 90);
    for (var i = 0; i < 4; i++) {
      expect(turned[i].distanceTo(corners[i]), lessThan(0.012), reason: 'corner $i');
    }
  });

  test('finds nothing when the picture has no page', () {
    final plain = PageImage(900, 1200)..data.fillRange(0, 900 * 1200 * 4, 200);
    expect(findPage(plain), isNull);
  });

  test('straightens, turns clockwise and removes the shadow', () {
    for (final (turns, x, y) in [(0, 0.13, 0.14), (1, 0.86, 0.13), (2, 0.87, 0.86), (3, 0.14, 0.87)]) {
      final page = straighten(photo(), corners, quarterTurns: turns);
      expect(page.width > page.height, turns.isOdd);
      applyLook(page, ScanLook.colour);
      expect(red(page, x, y), lessThan(60), reason: 'mark after $turns turns');
      expect(red(page, 0.5, 0.5), greaterThan(245), reason: 'middle after $turns turns');
      expect(red(page, 0.95, 0.5), greaterThan(245), reason: 'shaded side after $turns turns');
    }
  });

  test('a large solid shape keeps one even colour', () {
    final page = PageImage(1000, 1400)..data.fillRange(0, 1000 * 1400 * 4, 240);
    for (var y = 500; y < 1000; y++) {
      page.data.fillRange((y * 1000 + 200) * 4, (y * 1000 + 800) * 4, 80);
    }
    applyLook(page, ScanLook.colour);
    expect(red(page, 0.5, 0.53), closeTo(red(page, 0.22, 0.38), 6));
    expect(red(page, 0.1, 0.1), 255);
  });

  test('black and white leaves no grey paper', () {
    final page = straighten(photo(paper: 190), corners);
    applyLook(page, ScanLook.blackAndWhite);
    expect(red(page, 0.5, 0.5), 255);
    expect(red(page, 0.13, 0.14), 0);
  });

  test('evens out the light for reading and keeps faint ink', () {
    // The light falls from 240 to 120 across the page. The marks have 70% of the light around them.
    final page = PageImage(1000, 1400);
    bool isMark(int x, int y) => y % 60 < 4 && x % 200 > 60;
    for (var y = 0, i = 0; y < 1400; y++) {
      for (var x = 0; x < 1000; x++, i += 4) {
        final light = 240 - 0.12 * x;
        page.data.fillRange(i, i + 3, (isMark(x, y) ? light * 0.7 : light).round());
      }
    }
    final out = Uint8List(1000 * 1400);
    evenGrey(page, out);
    for (final x in [100, 500, 900]) {
      expect(out[720 * 1000 + x + 20], closeTo(140, 10), reason: 'ink at $x');
      expect(out[750 * 1000 + x + 20], closeTo(200, 10), reason: 'paper at $x');
    }
  });

  test('refuses corners that fold the page', () {
    expect(isUsable(wholePhoto), isTrue);
    expect(isUsable(const [Corner(1, 0), Corner(0, 0), Corner(1, 1), Corner(0, 1)]), isFalse);
    expect(isUsable(const [Corner(0, 0), Corner(1, 0), Corner(0.2, 0.2), Corner(0, 1)]), isFalse);
  });

  testWidgets('reads photos the right way up and no larger than asked', (tester) async {
    final directory = Directory.systemTemp.createTempSync('pocketfolio');
    addTearDown(() => directory.deleteSync(recursive: true));
    final sideways = img.Image(width: 800, height: 400)..exif.imageIfd.orientation = 6;
    final path = p.join(directory.path, 'photo.jpg');
    File(path).writeAsBytesSync(img.encodeJpg(sideways));
    final ui.Image image = (await tester.runAsync(() => const ScanEngine().decode(path, longestSide: 200)))!;
    expect((image.width, image.height), (100, 200));
    image.dispose();
  });
}
