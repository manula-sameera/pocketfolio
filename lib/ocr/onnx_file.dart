import 'dart:convert';
import 'dart:typed_data';

/// A step of a network. [numbers] holds settings such as `strides`.
class OnnxStep {
  const OnnxStep(this.kind, this.inputs, this.output, this.numbers);

  final String kind;
  final List<String> inputs;
  final String output;
  final Map<String, List<int>> numbers;
}

/// Weights with their size in each direction.
typedef OnnxWeights = ({List<int> size, Float32List values});

/// The parts of an ONNX file that a simple network needs. Throws a [FormatException] or [RangeError] if it is damaged.
///
/// The format is described at https://github.com/onnx/onnx/blob/main/onnx/onnx.proto. It is a Protocol Buffers file:
/// a list of numbered fields, of which some hold such a list themselves.
class OnnxFile {
  OnnxFile._(this.steps, this.weights);

  factory OnnxFile(Uint8List bytes) {
    final steps = <OnnxStep>[];
    final weights = <String, OnnxWeights>{};
    for (final (graph, value, _) in _fields(bytes)) {
      if (graph != 7) continue;
      for (final (field, value, _) in _fields(value!)) {
        if (field == 1) steps.add(_step(value!));
        if (field == 5) {
          final (name, found) = _weights(value!);
          weights[name] = found;
        }
      }
    }
    return OnnxFile._(steps, weights);
  }

  final List<OnnxStep> steps;
  final Map<String, OnnxWeights> weights;

  static OnnxStep _step(Uint8List bytes) {
    var kind = '', output = '';
    final inputs = <String>[];
    final numbers = <String, List<int>>{};
    for (final (field, value, _) in _fields(bytes)) {
      switch (field) {
        case 1:
          inputs.add(utf8.decode(value!));
        case 2:
          output = utf8.decode(value!);
        case 4:
          kind = utf8.decode(value!);
        case 5:
          var name = '';
          final found = <int>[];
          for (final (field, value, number) in _fields(value!)) {
            if (field == 1) name = utf8.decode(value!);
            if (field == 3 || field == 8) found.addAll(value == null ? [number] : _numbers(value));
          }
          numbers[name] = found;
      }
    }
    return OnnxStep(kind, inputs, output, numbers);
  }

  static (String, OnnxWeights) _weights(Uint8List bytes) {
    var name = '', type = 0;
    final size = <int>[];
    var raw = Uint8List(0);
    for (final (field, value, number) in _fields(bytes)) {
      switch (field) {
        case 1:
          size.addAll(value == null ? [number] : _numbers(value));
        case 2:
          type = number;
        case 8:
          name = utf8.decode(value!);
        case 9:
          raw = value!;
      }
    }
    const float = 1, halfFloat = 10;
    final count = size.fold(1, (all, part) => all * part);
    final data = ByteData.sublistView(raw);
    final width = switch (type) {
      float => 4,
      halfFloat => 2,
      _ => throw FormatException('Weights of an unknown type: $type'),
    };
    if (raw.length != count * width) throw const FormatException('Weights with a wrong size');
    final values = Float32List(count);
    for (var i = 0; i < count; i++) {
      values[i] = type == float ? data.getFloat32(i * 4, Endian.little) : _half(data.getUint16(i * 2, Endian.little));
    }
    return (name, (size: size, values: values));
  }

  /// A number with 1 bit for the sign, 5 for the power of 2 and 10 for the fraction.
  static double _half(int bits) {
    final power = bits >> 10 & 0x1F, fraction = bits & 0x3FF;
    final size = power == 0 ? fraction / (1 << 24) : (1024 + fraction) * (1 << power) / (1 << 25);
    return bits & 0x8000 == 0 ? size : -size;
  }

  static List<int> _numbers(Uint8List bytes) {
    final numbers = <int>[];
    for (var at = 0; at < bytes.length;) {
      final (number, next) = _number(bytes, at);
      numbers.add(number);
      at = next;
    }
    return numbers;
  }

  static (int, int) _number(Uint8List bytes, int at) {
    var number = 0;
    for (var shift = 0; shift < 64; shift += 7) {
      final byte = bytes[at++];
      number |= (byte & 0x7F) << shift;
      if (byte < 0x80) return (number, at);
    }
    throw const FormatException('A number without an end');
  }

  /// Each field's number, with its bytes or its value.
  static Iterable<(int, Uint8List?, int)> _fields(Uint8List bytes) sync* {
    for (var at = 0; at < bytes.length;) {
      final (key, start) = _number(bytes, at);
      switch (key & 7) {
        case 0:
          final (number, next) = _number(bytes, start);
          at = next;
          yield (key >> 3, null, number);
        case 2:
          final (length, from) = _number(bytes, start);
          at = from + length;
          yield (key >> 3, Uint8List.sublistView(bytes, from, at), 0);
        case 1:
          at = start + 8;
        case 5:
          at = start + 4;
        default:
          throw const FormatException('Not an ONNX file');
      }
    }
  }
}
