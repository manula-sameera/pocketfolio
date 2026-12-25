import 'dart:ui';

import 'package:flutter/foundation.dart';

/// Something the user adds to a page. Positions are in points from the page's top left corner, as it is shown.
@immutable
sealed class Mark {
  const Mark(this.page);

  /// Counted from 1.
  final int page;

  Rect get bounds;
}

class HighlightMark extends Mark {
  const HighlightMark(super.page, this.areas, this.colour);

  /// One area for each line of text.
  final List<Rect> areas;
  final Color colour;

  @override
  Rect get bounds => areas.reduce((a, b) => a.expandToInclude(b));
}

class DrawingMark extends Mark {
  const DrawingMark(super.page, this.points, this.colour, {this.width = 2});

  final List<Offset> points;
  final Color colour;
  final double width;

  @override
  Rect get bounds {
    var box = Rect.fromPoints(points.first, points.first);
    for (final point in points) {
      box = box.expandToInclude(Rect.fromPoints(point, point));
    }
    return box.inflate(width);
  }
}

class NoteMark extends Mark {
  const NoteMark(super.page, this.at, this.text);

  static const size = 20.0;

  final Offset at;
  final String text;

  @override
  Rect get bounds => at & const Size.square(size);
}

enum SavedMarkKind { note, highlight, drawing, other }

/// A mark that is already in the file, made by this app or another one.
@immutable
class SavedMark {
  const SavedMark({
    required this.page,
    required this.index,
    required this.kind,
    required this.bounds,
    required this.text,
  });

  final int page;

  /// Its place in the page's list of annotations.
  final int index;
  final SavedMarkKind kind;
  final Rect bounds;
  final String text;
}

/// The areas to highlight when a finger moves from [from] to [to] over text with these letter positions.
///
/// Follows the text from the letter nearest the start to the one nearest the end, with one area for each line.
/// On a page without text, such as a scan, the result is the rectangle between the two points.
List<Rect> highlightAreas(List<Rect> letters, Offset from, Offset to) {
  final start = _nearest(letters, from), end = _nearest(letters, to);
  if (start == null || end == null) {
    final area = Rect.fromPoints(from, to);
    return area.width < 3 || area.height < 3 ? const [] : [area];
  }
  final lines = <Rect>[];
  for (var i = start < end ? start : end; i <= (start < end ? end : start); i++) {
    final letter = letters[i];
    if (letter.isEmpty) continue;
    if (lines.isNotEmpty) {
      final line = lines.last;
      final shared =
          (line.bottom < letter.bottom ? line.bottom : letter.bottom) - (line.top > letter.top ? line.top : letter.top);
      final smaller = line.height < letter.height ? line.height : letter.height;
      // A letter on the same line that is not far away, such as in the next column of a table.
      final gap = letter.left > line.right ? letter.left - line.right : line.left - letter.right;
      if (shared > smaller * 0.5 && gap < line.height * 3) {
        lines.last = line.expandToInclude(letter);
        continue;
      }
    }
    lines.add(letter);
  }
  return lines;
}

int? _nearest(List<Rect> letters, Offset point) {
  int? best;
  var least = double.infinity;
  for (var i = 0; i < letters.length; i++) {
    final letter = letters[i];
    if (letter.isEmpty) continue;
    final dx = _outside(point.dx, letter.left, letter.right), dy = _outside(point.dy, letter.top, letter.bottom);
    // The line matters more than the distance along it.
    final distance = dx + dy * 8;
    if (distance < least) (least, best) = (distance, i);
  }
  return best;
}

double _outside(double value, double low, double high) => value < low
    ? low - value
    : value > high
    ? value - high
    : 0;
