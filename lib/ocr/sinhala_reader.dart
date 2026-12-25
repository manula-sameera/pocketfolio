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
/// The model knows no English, so English words keep Tesseract's reading. Where the two readings of a line differ a
/// lot, the words are marked as doubtful.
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
      final lines = await _tesseract.read(
        picture,
        grey: grey,
        onProgress: onProgress == null ? null : (part) => onProgress(part * _firstPart),
      );
      final pointsPerPixel = 72 / dotsPerInch;
      final areas = lineAreas(lines, pointsPerPixel);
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
          final area = areas[i];
          final text = await _readLine(model, page, width, height, area);
          result[i] = combine(lines[i], text, pointsPerPixel, area.height * 0.12 * pointsPerPixel);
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

/// Where [lines] are in the picture, and how much each one slopes.
List<LineArea> lineAreas(List<ReadLine> lines, double pointsPerPixel) {
  final slopes = [for (final line in lines) _slope(line.words)];
  // The slope of a line with few words is unsure, so it takes the slope of the page.
  final page = _middle([
    for (final (i, line) in lines.indexed)
      if (line.words.length >= 4) slopes[i],
  ]);
  return [
    for (final (i, line) in lines.indexed)
      if (line.box case final box)
        (
          left: (box.left / pointsPerPixel).round(),
          top: (box.top / pointsPerPixel).round(),
          width: max(1, (box.width / pointsPerPixel).round()),
          height: max(1, (box.height / pointsPerPixel).round()),
          slope: line.words.length >= 4 ? slopes[i] : page,
        ),
  ];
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

/// Roman numerals are the only Latin letters that the model knows.
final _romanNumeral = RegExp(r'^[^A-Za-z]*[IVXivx]+[^A-Za-z]*$');

bool _isEnglish(ReadWord word) =>
    _latin.allMatches(word.text).length >= 2 && !_sinhala.hasMatch(word.text) && !_romanNumeral.hasMatch(word.text);

/// Whether a line is mostly English, which the model cannot read.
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
  var letters = '', left = area.left, first = 0.0, last = 0.0;
  void finish(double right) {
    if (letters.isEmpty) return;
    final box = _heightOf(line, Rect.fromLTRB(min(left, first), area.top, max(right, last), area.bottom));
    if (!english.any((word) => word.box.left < box.center.dx && word.box.right > box.center.dx)) {
      words.add(ReadWord(restoreJoiners(letters), box));
    }
    letters = '';
  }

  for (final (:letter, :x) in text) {
    final at = (x * pointsPerPixel).clamp(area.left, area.right);
    if (letter == ' ') {
      finish(at - space);
      left = at + space;
      continue;
    }
    if (letters.isEmpty) first = at;
    letters += letter;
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
