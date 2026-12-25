import 'dart:math';
import 'dart:typed_data';

/// A line on a page, in pixels. [slope] says how far it falls for each pixel to the right.
typedef LineArea = ({int left, int top, int width, int height, double slope});

/// Cuts a line from a grey page, with some space around it, and scales it to [height].
///
/// The model learned from lines that were cut in exactly this way, so a change here makes it read worse. A line that
/// rises or falls by more than a fifth of its height is levelled first. Black is 0 and paper 1 in the result.
/// A place x in it is at `left + x * scale` on the page.
({Float32List pixels, int width, int left, double scale}) cutLine(
  Uint8List page,
  int pageWidth,
  int pageHeight,
  LineArea area, {
  required int height,
}) {
  var (:left, :top, width: lineWidth, height: lineHeight, :slope) = area;
  final drop = slope * lineWidth;
  final level = drop.abs() > 0.2 * lineHeight;
  // Levelled pixels come from a part of the page that is five lines high.
  var start = 0, rows = pageHeight;
  if (level) {
    start = max(0, top - 2 * lineHeight);
    rows = 5 * lineHeight;
    final smaller = max(lineHeight ~/ 3, (lineHeight - drop.abs()).round());
    top = top - start + (lineHeight - smaller) ~/ 2;
    lineHeight = smaller;
  }
  final above = (lineHeight * 0.28).round(), beside = (lineHeight * 0.4).round();
  final cutWidth = lineWidth + 2 * beside, cutHeight = lineHeight + 2 * above;
  final cut = Uint8List(cutWidth * cutHeight);
  final middle = left + lineWidth / 2;
  // Outside the page the pixels at its edge go on.
  for (var x = 0; x < cutWidth; x++) {
    final fromX = (left - beside + x).clamp(0, pageWidth - 1);
    for (var y = 0; y < cutHeight; y++) {
      final fromY = (top - above + y).clamp(0, rows - 1);
      if (!level) {
        cut[y * cutWidth + x] = page[fromY * pageWidth + fromX];
        continue;
      }
      final exact = fromY + slope * (fromX - middle) + start;
      final upper = exact.floor();
      final part = exact - upper;
      final a = page[upper.clamp(0, pageHeight - 1) * pageWidth + fromX];
      final b = page[(upper + 1).clamp(0, pageHeight - 1) * pageWidth + fromX];
      cut[y * cutWidth + x] = (a * (1 - part) + b * part).round();
    }
  }

  final width = max(16, (cutWidth * height / cutHeight).round());
  final across = _weights(cutWidth, width, smaller: height < cutHeight);
  final down = _weights(cutHeight, height, smaller: height < cutHeight);
  final narrow = Float32List(width * cutHeight);
  for (var y = 0; y < cutHeight; y++) {
    for (var x = 0; x < width; x++) {
      var sum = 0.0;
      for (final (from, weight) in across[x]) {
        sum += cut[y * cutWidth + from] * weight;
      }
      narrow[y * width + x] = sum;
    }
  }
  final pixels = Float32List(width * height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      var sum = 0.0;
      for (final (from, weight) in down[y]) {
        sum += narrow[from * width + x] * weight;
      }
      pixels[y * width + x] = sum.round().clamp(0, 255) / 255;
    }
  }
  return (pixels: pixels, width: width, left: left - beside, scale: cutWidth / width);
}

/// For each new pixel, the old pixels that it is made of. The same as OpenCV: the average when a picture becomes
/// [smaller], otherwise a smooth curve through four pixels.
List<List<(int, double)>> _weights(int from, int to, {required bool smaller}) {
  final scale = from / to;
  if (smaller) {
    return List.generate(to, (i) {
      final start = i * scale, end = min(start + scale, from.toDouble());
      return [
        for (var n = start.floor(); n < end && n < from; n++)
          if (min(end, n + 1.0) - max(start, n.toDouble()) case final share when share > 1e-6)
            (n, share / (end - start)),
      ];
    });
  }
  return List.generate(to, (i) {
    final at = (i + 0.5) * scale - 0.5;
    final first = at.floor();
    double weight(double distance) {
      const a = -0.75;
      final x = distance.abs();
      return x <= 1
          ? ((a + 2) * x - (a + 3)) * x * x + 1
          : x < 2
          ? ((a * x - 5 * a) * x + 8 * a) * x - 4 * a
          : 0;
    }

    return [for (var n = first - 1; n <= first + 2; n++) (n.clamp(0, from - 1), weight(at - n))];
  });
}
