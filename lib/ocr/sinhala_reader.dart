import 'dart:collection';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

import 'package:ffi/ffi.dart';

import 'line_model.dart';
import 'line_picture.dart';
import 'page_text.dart';
import 'tesseract_reader.dart';
import 'text_reader.dart';

/// Tesseract finds the lines, and our own model reads the Sinhala ones again.
///
/// English lines and longer English words keep Tesseract's reading, because the model saw little English. Where the two
/// readings of a line differ a lot, the words are marked as doubtful.
class SinhalaReader implements TextReader {
  SinhalaReader._(this._tesseract, this._model);

  static Future<SinhalaReader> open(String model, String folder, List<String> languages) async {
    final loaded = await LineModel.open(model);
    try {
      return SinhalaReader._(await TesseractReader.open(folder, languages), loaded);
    } on Object {
      loaded.close();
      rethrow;
    }
  }

  final TesseractReader _tesseract;
  final LineModel _model;
  bool _stopped = false;
  Future<void> _last = Future.value();

  /// The part of the time that Tesseract needs, for the progress.
  static const _firstPart = 0.75;

  @override
  Future<List<ReadLine>> read(PagePicture picture, {void Function(double progress)? onProgress}) {
    _stopped = false;
    final work = _readPage(picture, onProgress);
    _last = work.then((_) {}, onError: (_) {});
    return work;
  }

  Future<List<ReadLine>> _readPage(PagePicture picture, void Function(double progress)? onProgress) async {
    final PagePicture(:width, :height, :dotsPerInch) = picture;
    final grey = malloc<Uint8>(width * height);
    try {
      final found = await _tesseract.read(
        picture,
        grey: grey,
        onProgress: onProgress == null ? null : (part) => onProgress(part * _firstPart),
      );
      final cells = [for (final line in found) splitCells(line)];
      final lines = [
        for (final (i, line) in found.indexed)
          ReadLine(cells[i].expand((cell) => cell).toList(), startsParagraph: line.startsParagraph),
      ];
      final pointsPerPixel = 72 / dotsPerInch;
      final areas = lineAreas(cells, pointsPerPixel);
      final result = List<ReadLine>.of(lines);
      // On a page in English, unsure words are still English.
      final english = lines.where(_mostlyLatin).length * 2 > lines.length;
      final waiting = Queue.of([
        for (final (i, line) in lines.indexed)
          if (!(english ? _mostlyLatin(line) : isForeign(line))) i,
      ]);
      final count = waiting.length;
      var done = 0;
      final model = _model.address, page = grey.address;
      Future<void> work() async {
        while (waiting.isNotEmpty && !_stopped) {
          final i = waiting.removeFirst();
          final LineText text = [];
          for (final area in areas[i]) {
            if (text.isNotEmpty) text.add((letter: ' ', x: area.left.toDouble(), certainty: 1));
            text.addAll(await _readLine(model, page, width, height, area));
          }
          result[i] = combine(lines[i], text, pointsPerPixel, areas[i].first.height * 0.12 * pointsPerPixel);
          onProgress?.call(_firstPart + (1 - _firstPart) * ++done / count);
        }
      }

      // The other half of the processors is often slower, or busy with the screen.
      await Future.wait([for (var i = 0; i < (Platform.numberOfProcessors ~/ 2).clamp(1, 4); i++) work()]);
      if (_stopped) throw const ReadingStopped();
      return result;
    } finally {
      malloc.free(grey);
    }
  }

  @override
  void stop() {
    _stopped = true;
    _tesseract.stop();
  }

  @override
  Future<void> close() async {
    stop();
    await _last;
    await _tesseract.close();
    _model.close();
  }
}

/// Outside the class, so that nothing of it is sent to the other isolate.
Future<LineText> _readLine(int model, int page, int width, int height, LineArea area) =>
    Isolate.run(() => LineModel.read(model, page, width, height, area));

/// The words of [line] in groups that are read one by one, such as the cells of a table.
///
/// The model was trained on lines of running text, and reads letters into a wide gap or a drawn rule.
List<List<ReadWord>> splitCells(ReadLine line) {
  final words = line.words.where((word) => !_rule.hasMatch(word.text)).toList();
  if (words.isEmpty) return [line.words];
  final gap = 1.6 * _middle([for (final word in words) word.box.height]);
  final cells = <List<ReadWord>>[];
  var right = 0.0, afterRule = true;
  for (final word in line.words) {
    if (_rule.hasMatch(word.text)) {
      afterRule = true;
      continue;
    }
    if (afterRule || word.box.left - right > gap) {
      cells.add([word]);
      right = word.box.right;
    } else {
      cells.last.add(word);
      right = max(right, word.box.right);
    }
    afterRule = false;
  }
  return cells;
}

/// What Tesseract makes of a line between two cells of a table.
final _rule = RegExp(r'^[|\u0965]+$');

/// Where the [cells] of each line are in the picture, and how much each line slopes.
List<List<LineArea>> lineAreas(List<List<List<ReadWord>>> cells, double pointsPerPixel) {
  final lines = [for (final line in cells) line.expand((cell) => cell).toList()];
  final slopes = [for (final words in lines) _slope(words)];
  // The slope of a line with few words is unsure, so it takes the slope of the page.
  final page = _middle([
    for (final (i, words) in lines.indexed)
      if (words.length >= 4) slopes[i],
  ]);
  return [
    for (final (i, line) in cells.indexed)
      [for (final cell in line) _area(cell, lines[i].length >= 4 ? slopes[i] : page, pointsPerPixel)],
  ];
}

LineArea _area(List<ReadWord> words, double slope, double pointsPerPixel) {
  var box = words.map((word) => word.box).reduce((a, b) => a.expandToInclude(b));
  if (words.length >= 4) {
    // Dirt above or below one word would make the whole line too high, and its letters too small for the model.
    double level(ReadWord word) => slope * (word.box.center.dx - box.center.dx);
    final tops = [for (final word in words) word.box.top - level(word)]..sort();
    final bottoms = [for (final word in words) word.box.bottom - level(word)]..sort();
    final skip = max(1, (words.length * 0.15).floor());
    final room = slope.abs() * box.width / 2;
    final top = tops[skip] - room, bottom = bottoms[bottoms.length - 1 - skip] + room;
    final much = 0.12 * (bottom - top);
    box = Rect.fromLTRB(
      box.left,
      top - box.top > much ? top : box.top,
      box.right,
      box.bottom - bottom > much ? bottom : box.bottom,
    );
  }
  return (
    left: (box.left / pointsPerPixel).round(),
    top: (box.top / pointsPerPixel).round(),
    width: max(1, (box.width / pointsPerPixel).round()),
    height: max(1, (box.height / pointsPerPixel).round()),
    slope: slope,
  );
}

/// The middle one of the slopes between words that are far apart.
double _slope(List<ReadWord> words) => _middle([
  for (final (i, a) in words.indexed)
    for (final b in words.skip(i + 1))
      if (b.box.center - a.box.center case final step when step.dx > 4 * max(a.box.height, b.box.height))
        step.dy / step.dx,
]);

double _middle(List<double> numbers) {
  if (numbers.isEmpty) return 0;
  numbers.sort();
  final half = numbers.length ~/ 2;
  return numbers.length.isOdd ? numbers[half] : (numbers[half - 1] + numbers[half]) / 2;
}

final _latin = RegExp('[A-Za-z]');
final _sinhala = RegExp('[\u0D80-\u0DFF]');

/// Roman numerals are common in Sinhala print, so they do not make a line English.
final _romanNumeral = RegExp(r'^[^A-Za-z]*[IVXivx]+[^A-Za-z]*$');

bool _isEnglish(ReadWord word) =>
    _latin.allMatches(word.text).length >= 2 && !_sinhala.hasMatch(word.text) && !_romanNumeral.hasMatch(word.text);

/// Whether a line is mostly English, which Tesseract reads better.
///
/// Tesseract also takes broken Sinhala for short English words, so one sure and longer word is needed.
bool isForeign(ReadLine line) => _mostlyLatin(line) && line.words.any(_surelyEnglish);

bool _surelyEnglish(ReadWord word) =>
    _isEnglish(word) && _latin.allMatches(word.text).length > 4 && word.certainty >= 90;

bool _mostlyLatin(ReadLine line) {
  final text = line.words.where((word) => !_romanNumeral.hasMatch(word.text)).map((word) => word.text).join();
  return _latin.allMatches(text).length > _sinhala.allMatches(text).length;
}

/// Puts the model's [text] in place of [line], Tesseract's reading of it.
///
/// [space] is what is left free on both sides of a space, in points.
ReadLine combine(ReadLine line, LineText text, double pointsPerPixel, double space) {
  final english = <ReadWord>[];
  for (final (i, word) in line.words.indexed) {
    // Tesseract is often sure of short English words that are not there, so those need a longer one beside them.
    final beside = [if (i > 0) line.words[i - 1], if (i + 1 < line.words.length) line.words[i + 1]];
    if (_surelyEnglish(word) || _isEnglish(word) && word.certainty >= 90 && beside.any(_surelyEnglish)) {
      english.add(word);
    }
  }
  final area = line.box;
  final words = <ReadWord>[];
  var letters = '', left = area.left, first = 0.0, last = 0.0, sure = 1.0;
  void finish(double right) {
    if (letters.isEmpty) return;
    final box = _heightOf(line, Rect.fromLTRB(min(left, first), area.top, max(right, last), area.bottom));
    if (!english.any((word) => word.box.left < box.center.dx && word.box.right > box.center.dx)) {
      words.add(ReadWord(restoreJoiners(letters), box, certainty: (sure * 100).round()));
    }
    letters = '';
  }

  for (final (:letter, :x, :certainty) in text) {
    final at = (x * pointsPerPixel).clamp(area.left, area.right);
    if (letter == ' ') {
      finish(at - space);
      left = at + space;
      continue;
    }
    if (letters.isEmpty) (first, sure) = (at, 1);
    letters += letter;
    sure = min(sure, certainty);
    last = at;
  }
  finish(area.right);
  // Text that the model misses would otherwise be lost without a sign.
  if (words.isEmpty && english.isEmpty) return _doubtful(line, line.text);
  // Tesseract finds the edges of words better.
  final same = words.length + english.length == line.words.length;
  final all = [...words, ...english]..sort((a, b) => a.box.left.compareTo(b.box.left));
  final result = ReadLine([
    for (final (i, word) in all.indexed)
      same ? ReadWord(word.text, line.words[i].box, certainty: word.certainty) : word,
  ], startsParagraph: line.startsParagraph);
  return likeness(line.text, result.text) < 0.5 ? _doubtful(result, line.text) : result;
}

ReadLine _doubtful(ReadLine line, String other) => ReadLine(
  [for (final word in line.words) ReadWord(word.text, word.box, certainty: 0)],
  startsParagraph: line.startsParagraph,
  otherReading: other == line.text ? null : other,
);

/// [box] with the top and bottom of Tesseract's words there, because a line on a photo can slope.
Rect _heightOf(ReadLine line, Rect box) {
  final near = [
    for (final word in line.words)
      if (word.box.left < box.right && word.box.right > box.left) word.box,
  ];
  if (near.isEmpty) return box;
  return Rect.fromLTRB(box.left, near.map((b) => b.top).reduce(min), box.right, near.map((b) => b.bottom).reduce(max));
}

/// Puts back the invisible joiner of the signs in words like "ශ්‍රී" and "විද්‍යාව". The model leaves it out.
///
/// "ර්ය", as in "කාර්ය", has none in modern spelling.
String restoreJoiners(String text) =>
    text.replaceAllMapped(RegExp('(?<!\u0DBB)\u0DCA(?=[\u0DBB\u0DBA])'), (_) => '\u0DCA\u200D');

/// How alike two texts are, from 0 to 1, without spaces and invisible letters.
double likeness(String a, String b) {
  final [first, second] = [
    for (final text in [a, b]) text.replaceAll(RegExp('[\\s\u200B-\u200D]'), ''),
  ];
  final longest = max(first.length, second.length);
  if (longest == 0) return 1;
  // The number of letters to change, add or remove, worked out row by row.
  var row = Uint16List.fromList([for (var i = 0; i <= second.length; i++) i]);
  for (var i = 1; i <= first.length; i++) {
    final next = Uint16List(second.length + 1)..[0] = i;
    for (var n = 1; n <= second.length; n++) {
      next[n] = min(
        min(next[n - 1], row[n]) + 1,
        row[n - 1] + (first.codeUnitAt(i - 1) == second.codeUnitAt(n - 1) ? 0 : 1),
      );
    }
    row = next;
  }
  return 1 - row.last / longest;
}
