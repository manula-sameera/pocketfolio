import 'dart:math';
import 'dart:ui';

import 'package:flutter/foundation.dart';

/// A word read from a page. [box] is in points from the page's top left corner, as the page is shown.
@immutable
class ReadWord {
  const ReadWord(this.text, this.box, {this.certainty = 100});

  final String text;
  final Rect box;

  /// From 0 to 100, as the engine judges itself.
  final int certainty;

  bool get doubtful => certainty < 70;
}

@immutable
class ReadLine {
  const ReadLine(this.words, {this.startsParagraph = false, this.otherReading});

  final List<ReadWord> words;
  final bool startsParagraph;

  /// What a second reader made of this line, if that is very different.
  final String? otherReading;

  String get text => words.map((word) => word.text).join(' ');
  Rect get box => words.map((word) => word.box).reduce((a, b) => a.expandToInclude(b));

  /// The line after the user corrected it. Words that did not change keep their places.
  ReadLine corrected(String text) {
    final parts = text.split(RegExp(r'\s+')).where((part) => part.isNotEmpty).toList();
    if (listEquals(parts, [for (final word in words) word.text])) {
      return ReadLine([for (final word in words) ReadWord(word.text, word.box)], startsParagraph: startsParagraph);
    }
    if (parts.length == words.length) {
      return ReadLine([
        for (final (i, part) in parts.indexed) ReadWord(part, words[i].box),
      ], startsParagraph: startsParagraph);
    }
    // Words were joined, split, added or removed, so the new ones share the line by their length.
    final area = box;
    final total = parts.fold(0, (sum, part) => sum + part.length) + max(0, parts.length - 1);
    var at = 0;
    return ReadLine([
      for (final part in parts)
        ReadWord(part, () {
          final left = area.left + area.width * at / total;
          at += part.length + 1;
          return Rect.fromLTRB(left, area.top, left + area.width * part.length / total, area.bottom);
        }()),
    ], startsParagraph: startsParagraph);
  }
}

/// The text of one page. [number] counts from 1.
@immutable
class PageText {
  const PageText(this.number, this.lines, {this.time});

  final int number;
  final List<ReadLine> lines;

  /// How long it took to read.
  final Duration? time;

  /// The text to copy, with an empty line between paragraphs.
  String get text {
    final out = StringBuffer();
    for (final (i, line) in lines.indexed) {
      if (i > 0) out.write(line.startsParagraph ? '\n\n' : '\n');
      out.write(line.text);
    }
    return out.toString();
  }
}
