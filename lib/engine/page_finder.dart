import 'dart:math';
import 'dart:typed_data';

import 'page_image.dart';

/// Finds the four sides of a sheet of paper in a photo.
///
/// It looks for straight edges, tries the likely sets of four, and keeps the set whose sides have the most
/// real edge along them. It does not need the paper to be lighter than the table.
PageCorners? findPage(PageImage photo) => findPageWithDoubt(photo)?.corners;

/// What was found, and whether it is certain enough to take a photo without asking.
typedef FoundPage = ({PageCorners corners, bool certain});

FoundPage? findPageWithDoubt(PageImage photo) {
  final step = max(1, (max(photo.width, photo.height) / _workingSize).round());
  final width = photo.width ~/ step, height = photo.height ~/ step;
  final planes = List.generate(3, (_) => Float32List(width * height));
  final scale = 1 / (step * step);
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
      final at = y * width + x;
      planes[0][at] = red * scale;
      planes[1][at] = green * scale;
      planes[2][at] = blue * scale;
    }
  }
  return _PageFinder(width, height, planes).find();
}

/// The same for a camera preview, which gives brightness only. [rowStride] is the length of a row in [bytes].
FoundPage? findPageInPreview(Uint8List bytes, {required int width, required int height, required int rowStride}) {
  final step = max(1, (max(width, height) / _workingSize).round());
  final w = width ~/ step, h = height ~/ step;
  final plane = Float32List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var sum = 0;
      for (var dy = 0; dy < step; dy++) {
        final row = (y * step + dy) * rowStride + x * step;
        for (var dx = 0; dx < step; dx++) {
          sum += bytes[row + dx];
        }
      }
      plane[y * w + x] = sum / (step * step);
    }
  }
  return _PageFinder(w, h, [plane]).find();
}

const _workingSize = 320;

/// The points where `x * cos(angle) + y * sin(angle) == distance`, measured from the middle of the picture.
class _Line {
  const _Line(this.angle, this.distance, this.votes, {this.border = false});

  final double angle, distance, votes;

  /// The edge of the photo itself, for pages that are partly outside it.
  final bool border;

  Corner? cross(_Line other) {
    final c1 = cos(angle), s1 = sin(angle), c2 = cos(other.angle), s2 = sin(other.angle);
    final d = c1 * s2 - c2 * s1;
    if (d.abs() < 0.2) return null;
    return Corner((distance * s2 - other.distance * s1) / d, (c1 * other.distance - c2 * distance) / d);
  }
}

class _PageFinder {
  _PageFinder(this.width, this.height, this.planes);

  final int width, height;
  final List<Float32List> planes;

  /// The strength and direction of the change at each point.
  late final Float32List _gx = Float32List(width * height), _gy = Float32List(width * height);

  static const _angles = 180;
  static const _weakest = 3.0;

  FoundPage? find() {
    if (width < 40 || height < 40) return null;
    _evenLight();
    _measureChanges();
    final (upright, level) = _lines();
    var best = 0.0;
    List<_Line>? found;
    for (var a = 0; a < upright.length; a++) {
      for (var b = a + 1; b < upright.length; b++) {
        for (var c = 0; c < level.length; c++) {
          for (var d = c + 1; d < level.length; d++) {
            final sides = [upright[a], upright[b], level[c], level[d]];
            if (sides.where((side) => side.border).length > 2) continue;
            final corners = _corners(sides);
            if (corners == null) continue;
            final score = _score(corners, sides, best);
            if (score > best) (best, found) = (score, sides);
          }
        }
      }
    }
    if (found == null || best < 0.62) return null;
    final corners = _refine(_corners(found)!);
    final result = [
      for (final corner in corners)
        Corner(((corner.x + width / 2) / width).clamp(0.0, 1.0), ((corner.y + height / 2) / height).clamp(0.0, 1.0)),
    ];
    return isUsable(result) ? (corners: result, certain: _isCertain(corners)) : null;
  }

  /// Makes a dim photo as bright as a normal one, so that the same limits work for both.
  void _evenLight() {
    final counts = Int32List(256);
    for (final plane in planes) {
      for (final value in plane) {
        counts[value.toInt()]++;
      }
    }
    var left = width * height * planes.length ~/ 20, bright = 255;
    while (bright > 40 && (left -= counts[bright]) >= 0) {
      bright--;
    }
    final gain = 230 / bright;
    if (gain <= 1) return;
    for (final plane in planes) {
      for (var i = 0; i < plane.length; i++) {
        plane[i] *= gain;
      }
    }
  }

  /// All four sides are in view, light paper lies on something darker, and no side runs on past the corners.
  bool _isCertain(List<Corner> corners) {
    for (var i = 0; i < 4; i++) {
      final a = corners[i], b = corners[(i + 1) % 4];
      if (_onBorder(a, b)) return false;
      final (light, _) = _sides(a, b, 0.03, 0.97);
      if (light < 0.6 || _beyond(a, b) > 0.6) return false;
    }
    return true;
  }

  void _measureChanges() {
    final smooth = Float32List(width * height), half = Float32List(width * height);
    for (final plane in planes) {
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          final i = y * width + x;
          final left = plane[x > 0 ? i - 1 : i], right = plane[x < width - 1 ? i + 1 : i];
          half[i] = (left + 2 * plane[i] + right) / 4;
        }
      }
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          final i = y * width + x;
          smooth[i] = (half[y > 0 ? i - width : i] + 2 * half[i] + half[y < height - 1 ? i + width : i]) / 4;
        }
      }
      for (var y = 1; y < height - 1; y++) {
        for (var x = 1; x < width - 1; x++) {
          final i = y * width + x;
          final a = smooth[i - width - 1], b = smooth[i - width], c = smooth[i - width + 1];
          final d = smooth[i - 1], e = smooth[i + 1];
          final f = smooth[i + width - 1], g = smooth[i + width], h = smooth[i + width + 1];
          final gx = (c + 2 * e + h - a - 2 * d - f) / 4, gy = (f + 2 * g + h - a - 2 * b - c) / 4;
          if (gx * gx + gy * gy > _gx[i] * _gx[i] + _gy[i] * _gy[i]) {
            _gx[i] = gx;
            _gy[i] = gy;
          }
        }
      }
    }
  }

  /// The strongest straight lines, split into upright and level ones.
  (List<_Line>, List<_Line>) _lines() {
    final reach = (sqrt(width * width + height * height) / 2).ceil() + 1;
    final columns = reach * 2 + 1;
    final votes = Float32List(_angles * columns);
    final cosines = [for (var a = 0; a < _angles; a++) cos(a * pi / _angles)];
    final sines = [for (var a = 0; a < _angles; a++) sin(a * pi / _angles)];
    for (var y = 1; y < height - 1; y++) {
      for (var x = 1; x < width - 1; x++) {
        final i = y * width + x;
        final gx = _gx[i], gy = _gy[i];
        final strength = sqrt(gx * gx + gy * gy);
        if (strength < _weakest) continue;
        // Keep only the top of each edge, so that wide edges do not count more than sharp ones.
        final sx = (gx / strength).round(), sy = (gy / strength).round();
        if (_strength(i + sy * width + sx) > strength || _strength(i - sy * width - sx) >= strength) continue;
        final angle = (atan2(gy, gx) * _angles / pi).round();
        // Strong edges, such as black text, must not drown the faint edge of white paper on a light table.
        final weight = min(strength, 16.0) + 8;
        for (var turn = -3; turn <= 3; turn++) {
          final a = (angle + turn) % _angles;
          final distance = (x - width / 2) * cosines[a] + (y - height / 2) * sines[a];
          votes[a * columns + distance.round() + reach] += weight;
        }
      }
    }
    List<_Line> strongest(bool upright) {
      final candidates = <_Line>[];
      for (var a = 0; a < _angles; a++) {
        if ((a <= 45 || a >= 135) != upright) continue;
        for (var d = 1; d < columns - 1; d++) {
          final value = votes[a * columns + d];
          if (value < min(width, height) * 3) continue;
          if (value < votes[a * columns + d - 1] || value < votes[a * columns + d + 1]) continue;
          candidates.add(_Line(a * pi / _angles, (d - reach).toDouble(), value));
        }
      }
      candidates.sort((a, b) => b.votes.compareTo(a.votes));
      final kept = <_Line>[];
      for (final line in candidates) {
        if (kept.length == 14) break;
        if (kept.every((other) => !_alike(line, other))) kept.add(line);
      }
      final half = (upright ? width : height) / 2 - 1;
      final angle = upright ? 0.0 : pi / 2;
      return [...kept, _Line(angle, -half, 0, border: true), _Line(angle, half, 0, border: true)];
    }

    return (strongest(true), strongest(false));
  }

  bool _alike(_Line a, _Line b) {
    var turn = (a.angle - b.angle).abs();
    var distance = b.distance;
    if (turn > pi / 2) {
      turn = pi - turn;
      distance = -distance;
    }
    return turn < 0.09 && (a.distance - distance).abs() < 6;
  }

  double _strength(int i) => sqrt(_gx[i] * _gx[i] + _gy[i] * _gy[i]);

  /// Corners in order from the top left, or null if these lines cannot be the sides of a page.
  /// The first two lines are upright and the last two are level.
  List<Corner>? _corners(List<_Line> sides) {
    double xAtMiddle(_Line line) => line.distance / cos(line.angle);
    double yAtMiddle(_Line line) => line.distance / sin(line.angle);
    var [left, right, top, bottom] = sides;
    if (xAtMiddle(left) > xAtMiddle(right)) (left, right) = (right, left);
    if (yAtMiddle(top) > yAtMiddle(bottom)) (top, bottom) = (bottom, top);
    final corners = <Corner>[];
    for (final (a, b) in [(left, top), (right, top), (right, bottom), (left, bottom)]) {
      final corner = a.cross(b);
      if (corner == null || corner.x.abs() > width * 0.52 || corner.y.abs() > height * 0.52) return null;
      corners.add(corner);
    }
    final lengths = [for (var i = 0; i < 4; i++) corners[i].distanceTo(corners[(i + 1) % 4])];
    // The far side of a page looks shorter, but not by this much.
    if (min(lengths[0], lengths[2]) < max(lengths[0], lengths[2]) * 0.55) return null;
    if (min(lengths[1], lengths[3]) < max(lengths[1], lengths[3]) * 0.55) return null;
    final across = lengths[0] + lengths[2], down = lengths[1] + lengths[3];
    if (max(across, down) > min(across, down) * 2.6) return null;
    if (_area(corners) < width * height * 0.12) return null;
    for (var i = 0; i < 4; i++) {
      final a = corners[i], b = corners[(i + 1) % 4], c = corners[(i + 2) % 4];
      final bend = ((b.x - a.x) * (c.x - b.x) + (b.y - a.y) * (c.y - b.y)) / (lengths[i] * lengths[(i + 1) % 4]);
      if (bend.abs() > 0.5) return null;
    }
    return corners;
  }

  double _area(List<Corner> c) {
    var sum = 0.0;
    for (var i = 0; i < 4; i++) {
      final a = c[i], b = c[(i + 1) % 4];
      sum += a.x * b.y - b.x * a.y;
    }
    return sum / 2;
  }

  /// From 0 to a little over 1. Gives up early when the result cannot beat [toBeat].
  double _score(List<Corner> corners, List<_Line> sides, double toBeat) {
    final size = sqrt(_area(corners) / (width * height));
    var total = 0.0, least = 1.0, clear = 0.0;
    for (var i = 0; i < 4; i++) {
      final a = corners[i], b = corners[(i + 1) % 4];
      final double support;
      if (_onBorder(a, b)) {
        support = 0.6;
      } else {
        // An edge that carries on past the corners belongs to the table or the floor.
        support = _support(a, b, 0.03, 0.97) - 0.25 * _beyond(a, b);
        clear += _clearness(a, b) / 4;
      }
      total += support;
      least = min(least, support);
      final limit = (total + 3 - i) / 4 * 0.5 + least * 0.4 + size * 0.2 + (clear + (3 - i) / 4) * _clearWeight;
      if (limit <= toBeat || least < 0.3) return 0;
    }
    return total / 4 * 0.5 + least * 0.4 + size * 0.2 + clear * _clearWeight;
  }

  static const _clearWeight = 0.2;

  /// How strong the edge from [a] to [b] is, from 0 to 1. Beside a page, wood grain is a much weaker line.
  double _clearness(Corner a, Corner b) {
    final length = a.distanceTo(b);
    final nx = (b.y - a.y) / length, ny = -(b.x - a.x) / length;
    var sum = 0.0;
    for (var s = 0; s < 16; s++) {
      final t = 0.05 + 0.9 * (s + 0.5) / 16;
      sum += min(_changeAcross(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, nx, ny).$1.abs(), 32);
    }
    return sum / (16 * 32);
  }

  bool _onBorder(Corner a, Corner b) =>
      (a.x.abs() > width / 2 - 2.5 && b.x.abs() > width / 2 - 2.5 && a.x * b.x > 0) ||
      (a.y.abs() > height / 2 - 2.5 && b.y.abs() > height / 2 - 2.5 && a.y * b.y > 0);

  double _beyond(Corner a, Corner b) => (_support(a, b, -0.14, -0.04) + _support(a, b, 1.04, 1.14)) / 2;

  /// The share of the way from [a] to [b] that lies on an edge, mostly with the same side light.
  /// The light side may change, because a dark heading can reach the edge of light paper.
  double _support(Corner a, Corner b, double from, double to) {
    final (light, dark) = _sides(a, b, from, to);
    return max(light, dark * 0.9) + min(light, dark) * 0.75;
  }

  /// The shares where the inside is lighter, and where the outside is.
  (double, double) _sides(Corner a, Corner b, double from, double to) {
    final length = a.distanceTo(b);
    final nx = (b.y - a.y) / length, ny = -(b.x - a.x) / length;
    final count = max(6, (length * (to - from) / 4).round());
    var inside = 0, outside = 0;
    for (var s = 0; s < count; s++) {
      final t = from + (to - from) * (s + 0.5) / count;
      final change = _changeAcross(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, nx, ny).$1;
      if (change < -_weakest) inside++;
      if (change > _weakest) outside++;
    }
    return (inside / count, outside / count);
  }

  /// The strongest change along (nx, ny) within two points of a place, and how far away it is.
  (double, double) _changeAcross(double x, double y, double nx, double ny) {
    var best = 0.0, offset = 0.0;
    for (var o = -2; o <= 2; o++) {
      final px = (x + nx * o + width / 2).round(), py = (y + ny * o + height / 2).round();
      if (px < 1 || py < 1 || px >= width - 1 || py >= height - 1) continue;
      final i = py * width + px;
      final change = _gx[i] * nx + _gy[i] * ny;
      // Text beside the edge changes in all directions. A side changes mostly across.
      if (change.abs() < _strength(i) * 0.8) continue;
      if (change.abs() > best.abs()) (best, offset) = (change, o.toDouble());
    }
    return (best, offset);
  }

  /// Fits each side again to the edge points found beside it.
  List<Corner> _refine(List<Corner> corners) {
    final lines = <_Line>[];
    for (var i = 0; i < 4; i++) {
      final a = corners[i], b = corners[(i + 1) % 4];
      final length = a.distanceTo(b);
      final nx = (b.y - a.y) / length, ny = -(b.x - a.x) / length;
      // A straight line through (place along the side, distance from it).
      var n = 0, st = 0.0, so = 0.0, stt = 0.0, sto = 0.0;
      if (!_onBorder(a, b)) {
        for (var t = 0.04; t < 0.96; t += 2 / length) {
          final (change, offset) = _changeAcross(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, nx, ny);
          if (change == 0) continue;
          n++;
          st += t;
          so += offset;
          stt += t * t;
          sto += t * offset;
        }
      }
      final spread = n * stt - st * st;
      final slope = n > 8 && spread > 0 ? (n * sto - st * so) / spread : 0.0;
      final start = n > 8 ? (so - slope * st) / n : 0.0;
      final p = Corner(a.x + nx * start, a.y + ny * start);
      final q = Corner(b.x + nx * (start + slope), b.y + ny * (start + slope));
      final angle = atan2(-(q.x - p.x), q.y - p.y);
      lines.add(_Line(angle, p.x * cos(angle) + p.y * sin(angle), 0));
    }
    return [for (var i = 0; i < 4; i++) lines[(i + 3) % 4].cross(lines[i]) ?? corners[i]];
  }
}
