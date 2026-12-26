import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../engine/native_library.dart';
import 'line_picture.dart';
import 'onnx_file.dart';

/// Text from one line, with the place of each letter from the left side of the page, in pixels.
///
/// The certainty is from 0 to 1.
typedef LineText = List<({String letter, double x, double certainty})>;

/// Our own small network, which reads one line of Sinhala print. The code that runs it is in `native/ocr/`.
///
/// It is a native object that several isolates can use at the same time.
class LineModel {
  LineModel._(this._address);

  /// The height that lines are scaled to.
  static const height = 48;

  /// The network gives one answer for this many pixels.
  static const _step = 4;

  /// What the answers mean. Answer 0 means nothing new, and answer 1 is the space.
  static const characters =
      ' !"%&\'()*+,-./0123456789:;=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[]abcdefghijklmnopqrstuvwxyzං'
      '\u0D83අආඇඈඉඊඋඌඍඑඒඓඔඕඖකඛගඝඞඟචඡජඣඤඥටඨඩඪණඬතථදධනඳපඵබභමඹයරලවශෂසහළෆ\u0DCA\u0DCF\u0DD0\u0DD1\u0DD2\u0DD3'
      '\u0DD4\u0DD6\u0DD8\u0DD9\u0DDA\u0DDB\u0DDC\u0DDD\u0DDE\u0DF2—•';

  /// Loads an ONNX file. Throws a [FormatException] if it is not a network that can be used here.
  static Future<LineModel> open(String path) async => LineModel._(
    await Isolate.run(() {
      try {
        return _load(OnnxFile(File(path).readAsBytesSync()));
        // ignore: avoid_catching_errors
      } on RangeError {
        throw const FormatException('The model file is damaged');
      }
    }),
  );

  int _address;

  /// For use in other isolates, until [close].
  int get address => _address;

  static int _load(OnnxFile file) => using((arena) {
    final model = _new(height);
    final numbers = <String, int>{};
    Pointer<Float> copy(Float32List values) =>
        arena<Float>(values.length)..asTypedList(values.length).setAll(0, values);
    try {
      for (final (i, step) in file.steps.indexed) {
        final from = step.inputs.isEmpty ? '' : step.inputs.first;
        // Cutting off values below 0 is a part of the step before it.
        final next = i + 1 < file.steps.length ? file.steps[i + 1] : null;
        final positive = next?.kind == 'Relu' && next!.inputs.single == step.output ? 1 : 0;
        switch (step.kind) {
          case 'Constant':
            break;
          case 'Cast' || 'Relu' || 'Squeeze':
            if (step.kind == 'Relu' && file.steps[i - 1].output != from) throw FormatException('Unexpected step $i');
            numbers[step.output] = numbers.isEmpty ? 0 : numbers[from]!;
          case 'Add':
            numbers[step.output] = _sum(model, numbers[step.inputs[0]]!, numbers[step.inputs[1]]!, positive);
          case 'Conv':
            final weights = file.weights[step.inputs[1]]!, biases = file.weights[step.inputs[2]]!;
            final [channels, inputs, rows, columns] = weights.size;
            final [down, right] = step.numbers['strides'] ?? const [1, 1];
            final [top, left, bottom, end] = step.numbers['pads'] ?? const [0, 0, 0, 0];
            final group = step.numbers['group']?.single ?? 1;
            final spread = step.numbers['dilations'] ?? const [1];
            if (top != bottom || left != end || spread.any((step) => step != 1) || biases.values.length != channels) {
              throw FormatException('Step $i is not supported');
            }
            if (group != 1 && (group != channels || inputs != 1)) throw FormatException('Step $i is not supported');
            numbers[step.output] = _filter(
              model,
              numbers.isEmpty ? 0 : numbers[from]!,
              channels,
              inputs,
              rows,
              columns,
              down,
              right,
              top,
              left,
              group == 1 ? 0 : 1,
              positive,
              copy(weights.values),
              copy(biases.values),
            );
          default:
            throw FormatException('Step ${step.kind} is not supported');
        }
        if (numbers[step.output] == -1) throw FormatException('Step $i does not fit');
      }
      if (numbers.isEmpty) throw const FormatException('The file has no network');
      return model.address;
    } on Object catch (error) {
      _close(model);
      // A missing name or a wrong number of sizes.
      if (error is TypeError || error is StateError) throw const FormatException('The network is not complete');
      rethrow;
    }
  });

  /// Reads the line at [area]. [model] is the [address] of a model, and [page] that of the page's grey pixels.
  static LineText read(int model, int page, int pageWidth, int pageHeight, LineArea area) => using((arena) {
    final pixels = Pointer<Uint8>.fromAddress(page).asTypedList(pageWidth * pageHeight);
    final line = cutLine(pixels, pageWidth, pageHeight, area, height: height);
    final picture = arena<Float>(line.pixels.length)..asTypedList(line.pixels.length).setAll(0, line.pixels);
    final room = line.width ~/ _step + 8;
    final best = arena<Int32>(room);
    final sure = arena<Float>(room);
    final count = _read(Pointer.fromAddress(model), picture, line.width, best, sure, room);
    if (count < 0) throw const FormatException('A line could not be read');
    final LineText text = [];
    for (var i = 0; i < count; i++) {
      if (best[i] == 0 || best[i] > characters.length || i > 0 && best[i] == best[i - 1]) continue;
      // The same answer in the next columns is the same letter.
      var certainty = sure[i];
      for (var n = i + 1; n < count && best[n] == best[i]; n++) {
        certainty = max(certainty, sure[n]);
      }
      text.add((letter: characters[best[i] - 1], x: line.left + (i + 0.5) * _step * line.scale, certainty: certainty));
    }
    return text;
  });

  void close() {
    if (_address != 0) _close(Pointer.fromAddress(_address));
    _address = 0;
  }
}

final _library = openNative('pocketfolio_ocr');
final _new = _library.lookupFunction<Pointer<Void> Function(Int32), Pointer<Void> Function(int)>('pf_model_new');
final _filter = _library
    .lookupFunction<
      Int32 Function(
        Pointer<Void> model,
        Int32 from,
        Int32 channels,
        Int32 inputs,
        Int32 rows,
        Int32 columns,
        Int32 stepDown,
        Int32 stepRight,
        Int32 edgeRows,
        Int32 edgeColumns,
        Int32 each,
        Int32 positive,
        Pointer<Float> weights,
        Pointer<Float> biases,
      ),
      int Function(
        Pointer<Void> model,
        int from,
        int channels,
        int inputs,
        int rows,
        int columns,
        int stepDown,
        int stepRight,
        int edgeRows,
        int edgeColumns,
        int each,
        int positive,
        Pointer<Float> weights,
        Pointer<Float> biases,
      )
    >('pf_model_filter');
final _sum = _library
    .lookupFunction<Int32 Function(Pointer<Void>, Int32, Int32, Int32), int Function(Pointer<Void>, int, int, int)>(
      'pf_model_sum',
    );
final _read = _library
    .lookupFunction<
      Int32 Function(Pointer<Void>, Pointer<Float>, Int32, Pointer<Int32>, Pointer<Float>, Int32),
      int Function(Pointer<Void>, Pointer<Float>, int, Pointer<Int32>, Pointer<Float>, int)
    >('pf_model_read');
final _close = _library.lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>('pf_model_close');
