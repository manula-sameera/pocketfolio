import 'dart:math';

import 'page_text.dart';

/// Puts text in side by side columns in reading order: all of the left column, then the right one.
///
/// Tesseract is told that a page is one column, because its own search for columns loses list numbers. So a line of
/// the left column arrives joined with the line beside it. Tables look similar, but their cells have few words. They
/// are left as rows.
List<ReadLine> separateColumns(List<ReadLine> lines) {
  final result = <ReadLine>[];
  var i = 0;
  while (i < lines.length) {
    final run = _columnsAt(lines, i);
    if (run == null) {
      result.add(lines[i++]);
      continue;
    }
    final (:end, :middle) = run;
    final left = <ReadLine>[], right = <ReadLine>[];
    for (final line in lines.sublist(i, end)) {
      for (final (side, words) in [
        (
          left,
          [
            for (final word in line.words)
              if (word.box.center.dx < middle) word,
          ],
        ),
        (
          right,
          [
            for (final word in line.words)
              if (word.box.center.dx >= middle) word,
          ],
        ),
      ]) {
        if (words.isNotEmpty) side.add(ReadLine(words, startsParagraph: side.isEmpty || line.startsParagraph));
      }
    }
    result
      ..addAll(left)
      // The right side may hold more columns.
      ..addAll(separateColumns(right));
    i = end;
  }
  return result;
}

/// The end of the lines that share an empty strip with line [start], and the middle of that strip.
({int end, double middle})? _columnsAt(List<ReadLine> lines, int start) {
  final first = lines[start].box;
  var strip = _widestGap(lines[start]);
  if (strip == null || strip.width < first.height * 2) return null;
  var left = 0, right = 0, both = 0;
  double? step;
  var end = start;
  while (end < lines.length) {
    final box = lines[end].box;
    if (end > start) {
      final distance = box.top - lines[end - 1].box.top;
      // A larger space down the page ends the columns.
      if (distance <= 0 || distance > (step ??= max(distance, first.height)) * 1.7) break;
    }
    final shared = _narrowed(strip!, lines[end]);
    if (shared == null || shared.width < first.height * 1.2) break;
    strip = shared;
    final before = lines[end].words.where((word) => word.box.center.dx < shared.left).length;
    left += before;
    right += lines[end].words.length - before;
    if (before > 0 && before < lines[end].words.length) both++;
    end++;
  }
  if (both < 3 || left < both * 3 || right < both * 3) return null;
  return (end: end, middle: (strip!.left + strip.right) / 2);
}

typedef _Strip = ({double left, double right});

extension on _Strip {
  double get width => right - left;
}

_Strip? _widestGap(ReadLine line) {
  _Strip? widest;
  for (var i = 1; i < line.words.length; i++) {
    final gap = (left: line.words[i - 1].box.right, right: line.words[i].box.left);
    if (widest == null || gap.width > widest.width) widest = gap;
  }
  return widest;
}

/// The part of [strip] that is empty in [line] too, or null if the line crosses it.
_Strip? _narrowed(_Strip strip, ReadLine line) {
  var (:left, :right) = strip;
  final middle = (left + right) / 2;
  for (final word in line.words) {
    if (word.box.right <= middle) {
      left = max(left, word.box.right);
    } else if (word.box.left >= middle) {
      right = min(right, word.box.left);
    } else {
      return null;
    }
  }
  return (left: left, right: right);
}
