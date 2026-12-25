import 'dart:ui';

import 'package:pdfrx/pdfrx.dart';

/// The colour of the paper around [area], for a cover that should not be seen.
///
/// The most common colour in a thin frame around the area is the paper, even where the frame touches other text.
Future<Color> paperColour(PdfPage page, Rect area) async {
  const white = Color(0xFFFFFFFF), edge = 2.0, scale = 2.0;
  final frame = area.inflate(edge).intersect(Offset.zero & Size(page.width, page.height));
  if (frame.isEmpty) return white;
  final width = (frame.width * scale).ceil(), height = (frame.height * scale).ceil();
  final image = await page.render(
    x: (frame.left * scale).floor(),
    y: (frame.top * scale).floor(),
    width: width,
    height: height,
    fullWidth: page.width * scale,
    fullHeight: page.height * scale,
    backgroundColor: 0xffffffff,
  );
  if (image == null) return white;
  try {
    final pixels = image.pixels;
    // Scanned paper is never one colour, so close colours are counted together and then averaged.
    final groups = <int, ({int count, int red, int green, int blue})>{};
    for (var y = 0; y < image.height; y++) {
      final inside = y >= edge * scale && y < image.height - edge * scale;
      for (var x = 0; x < image.width; x++) {
        if (inside && x == edge * scale) x = (image.width - edge * scale).toInt().clamp(x, image.width - 1);
        final at = (y * image.width + x) * 4;
        final blue = pixels[at], green = pixels[at + 1], red = pixels[at + 2];
        final before = groups[(red >> 4) << 8 | (green >> 4) << 4 | blue >> 4];
        groups[(red >> 4) << 8 | (green >> 4) << 4 | blue >> 4] = (
          count: (before?.count ?? 0) + 1,
          red: (before?.red ?? 0) + red,
          green: (before?.green ?? 0) + green,
          blue: (before?.blue ?? 0) + blue,
        );
      }
    }
    final paper = groups.values.reduce((a, b) => b.count > a.count ? b : a);
    return Color.fromARGB(255, paper.red ~/ paper.count, paper.green ~/ paper.count, paper.blue ~/ paper.count);
  } finally {
    image.dispose();
  }
}
