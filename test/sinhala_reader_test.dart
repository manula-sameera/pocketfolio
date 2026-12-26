import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:ffi/ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:pocketfolio/ocr/line_model.dart';
import 'package:pocketfolio/ocr/line_picture.dart';
import 'package:pocketfolio/ocr/onnx_file.dart';
import 'package:pocketfolio/ocr/page_text.dart';
import 'package:pocketfolio/ocr/sinhala_reader.dart';
import 'package:pocketfolio/ocr/text_reader.dart';

/// The parts of a Protocol Buffers file.
List<int> _number(int value) => [for (; value > 0x7F; value >>= 7) value & 0x7F | 0x80, value];
List<int> _field(int number, Object value) => switch (value) {
  final int value => [..._number(number << 3), ..._number(value)],
  final String value => _field(number, utf8.encode(value)),
  final List<int> value => [..._number(number << 3 | 2), ..._number(value.length), ...value],
  _ => throw ArgumentError(),
};
List<int> _step(String kind, List<String> inputs, String output, [Map<String, List<int>> numbers = const {}]) =>
    _field(1, [
      for (final input in inputs) ..._field(1, input),
      ..._field(2, output),
      ..._field(4, kind),
      for (final MapEntry(:key, :value) in numbers.entries)
        ..._field(5, [..._field(1, key), for (final number in value) ..._field(8, number)]),
    ]);
List<int> _weights(String name, List<int> size, List<double> values) => _field(5, [
  for (final part in size) ..._field(1, part),
  ..._field(2, 1),
  ..._field(8, name),
  ..._field(9, Float32List.fromList(values).buffer.asUint8List()),
]);

/// Answers 1 for four columns that are mostly black, and 0 for paper.
Uint8List _darkness({int inputs = 1}) => Uint8List.fromList(
  _field(7, [
    ..._step(
      'Conv',
      ['line', 'w', 'b'],
      'sum',
      {
        'strides': [48, 4],
        'pads': [0, 0, 0, 0],
        'group': [1],
      },
    ),
    ..._step('Relu', ['sum'], 'scores'),
    ..._weights('w', [2, inputs, 48, 4], [for (var i = 0; i < 2 * inputs * 192; i++) i < 192 * inputs ? 1 : -1]),
    ..._weights('b', [2], [0, 192]),
  ]),
);

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('pocketfolio'));
  tearDown(() => root.deleteSync(recursive: true));
  final libraries = Platform.environment['POCKETFOLIO_LIBRARIES'];

  test('a line is cut with space around it, and continues beyond the page', () {
    const width = 100, height = 60;
    final page = Uint8List(width * height)..fillRange(0, width * height, 255);
    for (var y = 20; y < 40; y++) {
      page.fillRange(y * width, y * width + 50, 0);
    }
    final line = cutLine(page, width, height, (left: 0, top: 20, width: 50, height: 20, slope: 0), height: 48);
    // 8 pixels beside and 6 above, so 66 x 32 pixels become 99 x 48.
    expect((line.width, line.left), (99, -8));
    expect(line.scale, closeTo(2 / 3, 1e-9));
    double at(int x, int y) => line.pixels[y * line.width + x];
    expect([at(0, 24), at(40, 24), at(95, 24), at(40, 2)], [0, 0, 1, 1]);
  });

  test('a sloping line is levelled', () {
    const width = 400, height = 200, slope = 0.1;
    final page = Uint8List(width * height)..fillRange(0, width * height, 255);
    for (var x = 50; x < 350; x++) {
      for (var y = 0; y < 10; y++) {
        page[(80 + slope * (x - 50)).round() * width + y * width + x] = 0;
      }
    }
    final line = cutLine(page, width, height, (left: 50, top: 80, width: 300, height: 40, slope: slope), height: 48);
    int middle(int x) {
      final dark = [
        for (var y = 0; y < 48; y++)
          if (line.pixels[y * line.width + x] < 0.5) y,
      ];
      return dark[dark.length ~/ 2];
    }

    expect((middle(line.width ~/ 5) - middle(line.width * 4 ~/ 5)).abs(), lessThanOrEqualTo(2));
  });

  test('a damaged model file gives a clear error', () {
    expect(OnnxFile(_darkness()).steps.map((step) => step.kind), ['Conv', 'Relu']);
    expect(() => OnnxFile(Uint8List.sublistView(_darkness(), 0, 300)), throwsA(anyOf(isFormatException, isRangeError)));
  });

  test('a small model runs', skip: libraries == null, () async {
    final file = File(p.join(root.path, 'model.onnx'))..writeAsBytesSync(_darkness());
    final model = await LineModel.open(file.path);
    const width = 200, height = 48;
    final page = malloc<Uint8>(width * height);
    final pixels = page.asTypedList(width * height)..fillRange(0, width * height, 255);
    for (var y = 0; y < height; y++) {
      pixels
        ..fillRange(y * width + 40, y * width + 60, 0)
        ..fillRange(y * width + 120, y * width + 160, 0);
    }
    final text = LineModel.read(model.address, page.address, width, height, (
      left: 20,
      top: 0,
      width: 160,
      height: 48,
      slope: 0,
    ));
    expect(text.map((letter) => letter.letter), [' ', ' ']);
    expect(text.first.x, closeTo(42, 8));
    expect(text.last.x, closeTo(122, 8));
    expect(text.map((letter) => letter.certainty), everyElement(inInclusiveRange(0.5, 1)));
    malloc.free(page);
    model.close();

    // More inputs than the picture has.
    file.writeAsBytesSync(_darkness(inputs: 2));
    await expectLater(LineModel.open(file.path), throwsFormatException);
  });

  group('two readings of a line', () {
    ReadWord word(String text, double left, double right, [int certainty = 96]) =>
        ReadWord(text, Rect.fromLTRB(left, 10, right, 20), certainty: certainty);
    LineText letters(String text, double start, double step, [double certainty = 1]) => [
      for (final (i, letter) in text.split('').indexed) (letter: letter, x: start + i * step, certainty: certainty),
    ];

    test('the model replaces the text, and words keep their places', () {
      final line = ReadLine([word('ලංකා', 0, 40, 30), word('ව', 50, 60)], startsParagraph: true);
      final read = combine(line, letters('ලංකා ව', 5, 10), 1, 1);
      expect((read.text, read.startsParagraph, read.otherReading), ('ලංකා ව', true, null));
      expect(read.words.map((word) => word.box), line.words.map((word) => word.box));
      expect(read.words.any((word) => word.doubtful), isFalse);
    });

    test('words that Tesseract split otherwise get their place from the letters', () {
      final read = combine(ReadLine([word('ලංකාව', 0, 60)]), letters('ලංකා ව', 5, 10), 1, 1);
      expect(read.words.map((word) => word.text), ['ලංකා', 'ව']);
      expect(read.words.first.box, const Rect.fromLTRB(0, 10, 44, 20));
      expect(read.words.last.box, const Rect.fromLTRB(46, 10, 60, 20));
    });

    test('English words stay, unless Tesseract is not sure', () {
      final line = ReadLine([word('ලංකා', 0, 40), word('Rainfall', 50, 90), word('OW', 100, 120, 82)]);
      final read = combine(line, letters('ලංකා IV හුන්', 5, 10), 1, 1);
      expect(read.words.map((word) => word.text).take(2), ['ලංකා', 'Rainfall']);
      expect(read.text, isNot(contains('OW')));
      expect(isForeign(line), isTrue);
      expect(isForeign(ReadLine([word('XVI', 0, 10), word('ලංකා', 20, 40)])), isFalse);
    });

    test('short English words need a sure and longer one beside them', () {
      final alone = ReadLine([word('ලංකා', 0, 40), word('Act', 50, 80)]);
      expect(combine(alone, letters('ලංකා වන', 5, 10), 1, 1).text, 'ලංකා වන');
      final beside = ReadLine([word('ලංකා', 0, 40), word('Finance', 50, 75), word('Act', 80, 110)]);
      expect(combine(beside, letters('ලංකා වන වන', 5, 10), 1, 1).text, 'ලංකා Finance Act');
      expect(isForeign(ReadLine([word('BO', 0, 20), word('RAW', 30, 60)])), isFalse);
    });

    test('words that the model is unsure of are marked', () {
      ReadWord read(double certainty) =>
          combine(ReadLine([word('කල', 0, 25)]), letters('කළ', 5, 10, certainty), 1, 1).words.single;
      expect((read(0.5).text, read(0.5).doubtful), ('කළ', true));
      expect(read(0.9).doubtful, isFalse);
    });

    test('very different or empty readings are marked', () {
      final line = ReadLine([word('ලංකාවේ තේ', 0, 60)]);
      final different = combine(line, letters('මහනුවර', 5, 10), 1, 1);
      expect((different.text, different.otherReading, different.words.single.doubtful), ('මහනුවර', 'ලංකාවේ තේ', true));
      final empty = combine(line, const [], 1, 1);
      expect((empty.text, empty.otherReading, empty.words.single.doubtful), ('ලංකාවේ තේ', null, true));
    });

    test('invisible joiners come back', () {
      expect(restoreJoiners('ශ්රී විද්යාව කාර්ය'), 'ශ්‍රී විද්‍යාව කාර්ය');
    });

    test('cells of a table are read one by one', () {
      final line = ReadLine([
        word('ලංකා', 0, 40),
        word('ව', 45, 60),
        word('|', 62, 63),
        word('තේ', 65, 80),
        word('කල', 120, 140),
      ]);
      expect(splitCells(line).map((cell) => cell.map((word) => word.text).join(' ')), ['ලංකා ව', 'තේ', 'කල']);
      final onlyRule = ReadLine([word('|', 0, 1)]);
      expect(splitCells(onlyRule).single, onlyRule.words);
    });

    test('dirt above one word does not make the line higher', () {
      List<ReadWord> words(double firstTop) => [
        ReadWord('අ', Rect.fromLTRB(0, firstTop, 10, 20)),
        for (var i = 1; i < 6; i++) ReadWord('අ', Rect.fromLTRB(i * 15, 10, i * 15 + 10, 20)),
      ];
      LineArea area(double firstTop) => lineAreas([
        [words(firstTop)],
      ], 1).single.single;
      expect((area(2).top, area(2).height), (10, 10));
      // A small difference is normal between letters.
      expect((area(9).top, area(9).height), (9, 11));
    });

    test('likeness ignores spaces and invisible letters', () {
      expect(likeness('ශ්‍රී ලංකා', 'ශ්රීලංකා'), 1);
      expect(likeness('abcd', 'abxd'), 0.75);
      expect(likeness('', ''), 1);
      expect(likeness('', 'ab'), 0);
    });
  });

  // The model is not published. These variables name its file and the folder with the pages to compare with.
  final model = Platform.environment['POCKETFOLIO_SINHALA_MODEL'];
  final check = Platform.environment['POCKETFOLIO_SINHALA_CHECK'];
  final languages = Platform.environment['POCKETFOLIO_LANGUAGES'];
  test(
    'reads the reference pages like the tool that trained the model',
    skip: model == null || check == null,
    () async {
      final loaded = await LineModel.open(model!);
      final reader = await SinhalaReader.open(model, languages!, ['sin', 'eng']);
      for (final file in Directory(check!).listSync().whereType<File>().where((file) => file.path.endsWith('.json'))) {
        final page = img.decodePng(File(p.setExtension(file.path, '.png')).readAsBytesSync())!;
        final colours = page.convert(numChannels: 4).getBytes(order: img.ChannelOrder.rgba);
        final grey = malloc<Uint8>(page.width * page.height);
        for (var i = 0; i < page.width * page.height; i++) {
          grey[i] = colours[i * 4];
        }
        final lines = (jsonDecode(file.readAsStringSync()) as List).cast<Map<String, dynamic>>();
        for (final line in lines) {
          final [left, top, width, height] = (line['box'] as List).cast<int>();
          final area = (left: left, top: top, width: width, height: height, slope: (line['slope'] as num).toDouble());
          final text = LineModel.read(loaded.address, grey.address, page.width, page.height, area);
          expect(text.map((letter) => letter.letter).join(), line['reader']);
        }
        malloc.free(grey);
        final read = await reader.read(PagePicture(colours, page.width, page.height, dotsPerInch: 300));
        expect(
          likeness(read.map((line) => line.text).join(), lines.map((line) => line['reader']).join()),
          greaterThan(0.94),
          reason: file.path,
        );
      }
      loaded.close();
      await reader.close();
    },
  );
}
