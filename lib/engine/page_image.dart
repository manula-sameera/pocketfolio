import 'dart:math';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// How a scanned page is cleaned up.
enum ScanLook { original, colour, grey, blackAndWhite }

typedef Corner = Point<double>;

/// Top left, top right, bottom right, bottom left, each from 0 to 1 across the photo.
typedef PageCorners = List<Corner>;

const PageCorners wholePhoto = [Corner(0, 0), Corner(1, 0), Corner(1, 1), Corner(0, 1)];

/// An opaque picture with 4 bytes per pixel: red, green, blue and an unused byte.
class PageImage {
  PageImage(this.width, this.height, [Uint8List? data]) : data = data ?? Uint8List(width * height * 4);

  final int width;
  final int height;
  final Uint8List data;
}

/// Finds a sheet of paper that is lighter than what it lies on. Returns null if there is no clear answer.
PageCorners? findPage(PageImage photo) {
  final step = max(1, (max(photo.width, photo.height) / 320).ceil());
  final width = photo.width ~/ step;
  final height = photo.height ~/ step;
  if (width < 20 || height < 20) return null;

  // Paper is bright in all three colours, while wood, cloth and skin are weak in at least one.
  final level = Uint8List(width * height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      var red = 0, green = 0, blue = 0;
      for (var dy = 0; dy < step; dy++) {
        var i = ((y * step + dy) * photo.width + x * step) * 4;
        for (var dx = 0; dx < step; dx++, i += 4) {
          red += photo.data[i];
          green += photo.data[i + 1];
          blue += photo.data[i + 2];
        }
      }
      level[y * width + x] = min(red, min(green, blue)) ~/ (step * step);
    }
  }
  final threshold = _splitLevel(level);
  final sheet = _largestArea(level, width, height, threshold);
  return sheet == null ? null : _cornersOf(sheet, width, height);
}

/// Otsu's method: the level that best separates dark from light.
int _splitLevel(Uint8List levels) {
  final counts = List.filled(256, 0);
  for (final level in levels) {
    counts[level]++;
  }
  var total = 0.0;
  for (var i = 0; i < 256; i++) {
    total += i * counts[i];
  }
  var below = 0, sumBelow = 0.0, best = 0.0, split = 127;
  for (var i = 0; i < 256; i++) {
    below += counts[i];
    final above = levels.length - below;
    if (below == 0) continue;
    if (above == 0) break;
    sumBelow += i * counts[i];
    final gap = sumBelow / below - (total - sumBelow) / above;
    final score = below * above * gap * gap;
    if (score > best) {
      best = score;
      split = i;
    }
  }
  return split;
}

/// For each row, the first and last pixel of the largest connected light area, or -1 where it has none.
({Int32List left, Int32List right})? _largestArea(Uint8List level, int width, int height, int threshold) {
  final seen = Uint8List(level.length);
  final stack = <int>[];
  var bestSize = 0;
  ({Int32List left, Int32List right})? best;
  for (var start = 0; start < level.length; start++) {
    if (seen[start] != 0 || level[start] <= threshold) continue;
    final left = Int32List(height)..fillRange(0, height, -1);
    final right = Int32List(height)..fillRange(0, height, -1);
    var size = 0;
    seen[start] = 1;
    stack.add(start);
    while (stack.isNotEmpty) {
      final at = stack.removeLast();
      final x = at % width, y = at ~/ width;
      size++;
      if (left[y] < 0 || x < left[y]) left[y] = x;
      if (x > right[y]) right[y] = x;
      void visit(int next) {
        if (seen[next] == 0 && level[next] > threshold) {
          seen[next] = 1;
          stack.add(next);
        }
      }

      if (x > 0) visit(at - 1);
      if (x < width - 1) visit(at + 1);
      if (y > 0) visit(at - width);
      if (y < height - 1) visit(at + width);
    }
    if (size > bestSize) {
      bestSize = size;
      best = (left: left, right: right);
    }
  }
  return best;
}

PageCorners? _cornersOf(({Int32List left, Int32List right}) sheet, int width, int height) {
  var topLeft = const Point(0, 0), topRight = topLeft, bottomRight = topLeft, bottomLeft = topLeft;
  var minSum = 1 << 30, maxSum = -1, minDifference = 1 << 30, maxDifference = -(1 << 30);
  var area = 0;
  for (var y = 0; y < height; y++) {
    if (sheet.left[y] < 0) continue;
    area += sheet.right[y] - sheet.left[y] + 1;
    for (final x in [sheet.left[y], sheet.right[y]]) {
      final point = Point(x, y);
      if (x + y < minSum) (minSum, topLeft) = (x + y, point);
      if (x + y > maxSum) (maxSum, bottomRight) = (x + y, point);
      if (x - y > maxDifference) (maxDifference, topRight) = (x - y, point);
      if (x - y < minDifference) (minDifference, bottomLeft) = (x - y, point);
    }
  }
  final points = [topLeft, topRight, bottomRight, bottomLeft];
  final shapeArea = _area([for (final p in points) Corner(p.x.toDouble(), p.y.toDouble())]);
  final photoArea = width * height;
  // Too small to be the page, all of the photo, or not shaped like a sheet of paper.
  if (shapeArea > photoArea * 0.97) return null;
  if (shapeArea < photoArea * 0.15 || (area - shapeArea).abs() > shapeArea * 0.12) return null;
  final corners = [for (final p in points) Corner(p.x / (width - 1), p.y / (height - 1))];
  return isUsable(corners) ? corners : null;
}

double _area(PageCorners c) {
  var sum = 0.0;
  for (var i = 0; i < 4; i++) {
    final a = c[i], b = c[(i + 1) % 4];
    sum += a.x * b.y - b.x * a.y;
  }
  return sum / 2;
}

/// True if the corners form a shape that can be straightened: no crossed or folded sides, and not tiny.
bool isUsable(PageCorners c) {
  if (_area(c) < 0.01) return false;
  for (var i = 0; i < 4; i++) {
    final a = c[i], b = c[(i + 1) % 4], d = c[(i + 2) % 4];
    if ((b.x - a.x) * (d.y - b.y) - (b.y - a.y) * (d.x - b.x) <= 0.001) return false;
  }
  return true;
}

/// Cuts the page out of [photo], makes it rectangular and turns it by [quarterTurns] clockwise.
PageImage straighten(PageImage photo, PageCorners corners, {int quarterTurns = 0}) {
  final p = [for (final c in corners) Corner(c.x * (photo.width - 1), c.y * (photo.height - 1))];
  final across = max(p[0].distanceTo(p[1]), p[3].distanceTo(p[2]));
  final down = max(p[0].distanceTo(p[3]), p[1].distanceTo(p[2]));
  final width = max(1, across.round() + 1);
  final height = max(1, down.round() + 1);

  // The projection from the unit square to the four corners.
  final dx1 = p[1].x - p[2].x, dy1 = p[1].y - p[2].y;
  final dx2 = p[3].x - p[2].x, dy2 = p[3].y - p[2].y;
  final sx = p[0].x - p[1].x + p[2].x - p[3].x, sy = p[0].y - p[1].y + p[2].y - p[3].y;
  final d = dx1 * dy2 - dx2 * dy1;
  final g = (sx * dy2 - dx2 * sy) / d, h = (dx1 * sy - sx * dy1) / d;
  final a = p[1].x - p[0].x + g * p[1].x, b = p[3].x - p[0].x + h * p[3].x;
  final e = p[1].y - p[0].y + g * p[1].y, f = p[3].y - p[0].y + h * p[3].y;

  final turns = quarterTurns % 4;
  final sideways = turns.isOdd;
  final out = PageImage(sideways ? height : width, sideways ? width : height);
  final source = photo.data;
  final maxX = photo.width - 1.001, maxY = photo.height - 1.001;
  var o = 0;
  for (var oy = 0; oy < out.height; oy++) {
    for (var ox = 0; ox < out.width; ox++, o += 4) {
      final (x, y) = switch (turns) {
        1 => (oy, height - 1 - ox),
        2 => (width - 1 - ox, height - 1 - oy),
        3 => (width - 1 - oy, ox),
        _ => (ox, oy),
      };
      final u = width == 1 ? 0.0 : x / (width - 1), v = height == 1 ? 0.0 : y / (height - 1);
      final w = g * u + h * v + 1;
      final px = ((a * u + b * v + p[0].x) / w).clamp(0.0, max(0.0, maxX));
      final py = ((e * u + f * v + p[0].y) / w).clamp(0.0, max(0.0, maxY));
      final ix = px.toInt(), iy = py.toInt();
      final fx = px - ix, fy = py - iy;
      final i = (iy * photo.width + ix) * 4;
      final right = ix + 1 < photo.width ? 4 : 0, below = iy + 1 < photo.height ? photo.width * 4 : 0;
      for (var c = 0; c < 3; c++) {
        final top = source[i + c] * (1 - fx) + source[i + right + c] * fx;
        final bottom = source[i + below + c] * (1 - fx) + source[i + below + right + c] * fx;
        out.data[o + c] = (top * (1 - fy) + bottom * fy + 0.5).toInt();
      }
      out.data[o + 3] = 255;
    }
  }
  return out;
}

/// Removes shadows and makes the paper white, in place.
void applyLook(PageImage page, ScanLook look) {
  if (look == ScanLook.original) return;
  final paper = _PaperLevels(page);
  final data = page.data;
  final levels = Float64List(3);
  var i = 0;
  for (var y = 0; y < page.height; y++) {
    paper.startRow(y);
    for (var x = 0; x < page.width; x++, i += 4) {
      paper.read(x, levels);
      final red = data[i] / levels[0], green = data[i + 1] / levels[1], blue = data[i + 2] / levels[2];
      if (look == ScanLook.colour) {
        data[i] = _stretch(red, 0.08, 0.92);
        data[i + 1] = _stretch(green, 0.08, 0.92);
        data[i + 2] = _stretch(blue, 0.08, 0.92);
      } else {
        final grey = 0.299 * red + 0.587 * green + 0.114 * blue;
        final value = look == ScanLook.grey ? _stretch(grey, 0.08, 0.92) : _stretch(grey, 0.55, 0.75);
        data[i] = data[i + 1] = data[i + 2] = value;
      }
    }
  }
}

int _stretch(double value, double black, double white) =>
    ((value - black) / (white - black) * 255).round().clamp(0, 255);

/// The brightness of blank paper across a page, measured in blocks and blended between them.
class _PaperLevels {
  _PaperLevels(PageImage page)
    : _size = max(8, max(page.width, page.height) ~/ 48),
      _pageWidth = page.width,
      _pageHeight = page.height {
    _columns = (page.width / _size).ceil();
    _rows = (page.height / _size).ceil();
    var cells = Float64List(_columns * _rows * 3);
    final counts = List.generate(3, (_) => Int32List(256));
    final skip = max(1, _size ~/ 24);
    for (var row = 0; row < _rows; row++) {
      for (var column = 0; column < _columns; column++) {
        for (final count in counts) {
          count.fillRange(0, 256, 0);
        }
        var total = 0;
        for (var y = row * _size; y < min(page.height, (row + 1) * _size); y += skip) {
          for (var x = column * _size; x < min(page.width, (column + 1) * _size); x += skip) {
            final i = (y * page.width + x) * 4;
            counts[0][page.data[i]]++;
            counts[1][page.data[i + 1]]++;
            counts[2][page.data[i + 2]]++;
            total++;
          }
        }
        for (var c = 0; c < 3; c++) {
          var left = total ~/ 5, level = 255;
          while (level > 0 && (left -= counts[c][level]) >= 0) {
            level--;
          }
          cells[(row * _columns + column) * 3 + c] = level.toDouble();
        }
      }
    }
    _fillPictures(cells);
    // A block that is mostly text takes its level from the paper around it.
    cells = _combine(cells, (values) => values.reduce(max));
    cells = _combine(cells, (values) => values.reduce((a, b) => a + b) / values.length);
    for (var i = 0; i < cells.length; i++) {
      cells[i] = max(cells[i], 70);
    }
    _cells = cells;
  }

  final int _size, _pageWidth, _pageHeight;
  late final int _columns, _rows;
  late final Float64List _cells;
  int _above = 0, _below = 0;
  double _down = 0;

  /// Pictures and solid shapes are far darker than the paper beside them, more than a shadow makes it.
  /// They take the paper's level, from their edges inwards, so that they keep their own colours.
  void _fillPictures(Float64List cells) {
    for (var changed = true; changed;) {
      changed = false;
      final brightest = _combine(cells, (values) => values.reduce(max));
      for (var i = 0; i < cells.length; i++) {
        if (cells[i] < brightest[i] * 0.55) {
          cells[i] = brightest[i];
          changed = true;
        }
      }
    }
  }

  Float64List _combine(Float64List cells, double Function(List<double>) join) {
    final out = Float64List(cells.length);
    for (var row = 0; row < _rows; row++) {
      for (var column = 0; column < _columns; column++) {
        for (var c = 0; c < 3; c++) {
          out[(row * _columns + column) * 3 + c] = join([
            for (var y = max(0, row - 1); y <= min(_rows - 1, row + 1); y++)
              for (var x = max(0, column - 1); x <= min(_columns - 1, column + 1); x++)
                cells[(y * _columns + x) * 3 + c],
          ]);
        }
      }
    }
    return out;
  }

  void startRow(int y) {
    assert(y < _pageHeight);
    final at = ((y + 0.5) / _size - 0.5).clamp(0.0, _rows - 1.0);
    _above = at.toInt();
    _below = min(_rows - 1, _above + 1);
    _down = at - _above;
  }

  void read(int x, Float64List into) {
    assert(x < _pageWidth);
    final at = ((x + 0.5) / _size - 0.5).clamp(0.0, _columns - 1.0);
    final left = at.toInt();
    final right = min(_columns - 1, left + 1);
    final across = at - left;
    for (var c = 0; c < 3; c++) {
      final top =
          _cells[(_above * _columns + left) * 3 + c] * (1 - across) +
          _cells[(_above * _columns + right) * 3 + c] * across;
      final bottom =
          _cells[(_below * _columns + left) * 3 + c] * (1 - across) +
          _cells[(_below * _columns + right) * 3 + c] * across;
      into[c] = top * (1 - _down) + bottom * _down;
    }
  }
}

Uint8List encodePageJpeg(PageImage page) => img.encodeJpg(
  img.Image.fromBytes(width: page.width, height: page.height, bytes: page.data.buffer, numChannels: 4),
  quality: 82,
);
