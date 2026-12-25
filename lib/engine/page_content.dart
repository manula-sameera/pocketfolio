import 'dart:typed_data';
import 'dart:ui';

/// Everything on one page, taken apart for exporting. Places are in points from the top left of the page as shown.
class PageContent {
  const PageContent({required this.number, required this.size, required this.graphics, required this.lines});

  final int number;
  final Size size;

  /// In the order in which they are drawn. All text lies above them.
  final List<PageGraphic> graphics;
  final List<TextLine> lines;

  /// Whether the page is a picture with hidden text over it. Some programs also hide a line on a normal page, which is
  /// not for reading.
  bool get isScan => lines.where((line) => line.invisible).length * 2 > lines.length;

  /// The text that a reader of the page would want.
  List<TextLine> get wantedLines => [
    for (final line in lines)
      if (line.invisible == isScan) line,
  ];
}

/// A line of text, or the part of one up to a wide gap, as between columns.
class TextLine {
  TextLine(this.runs, {required this.box, required this.start, required this.baseline, required this.invisible});

  final List<TextRun> runs;
  final Rect box;

  /// Where the first letter stands, from the left and from the top.
  final double start;
  final double baseline;

  /// True for text that was read from a scan and lies unseen over the picture.
  final bool invisible;

  late final String text = runs.map((run) => run.text).join();
  double get size => runs.map((run) => run.style.size).reduce((a, b) => a > b ? a : b);
}

/// Part of a line in one style.
class TextRun {
  TextRun(this.letters, this.style);

  final List<Letter> letters;
  final TextLook style;

  late final String text = letters.map((letter) => letter.text).join();
  double get left => letters.first.left;
  double get right => letters.last.right;
}

typedef Letter = ({String text, double left, double right});

/// [rise] is how far the letters stand above the line, as in 10².
typedef TextLook = ({
  String font,
  bool serif,
  bool fixed,
  double size,
  bool bold,
  bool italic,
  Color colour,
  double rise,
});

TextLook changedLook(TextLook look, {double? size, Color? colour, double? rise}) => (
  font: look.font,
  serif: look.serif,
  fixed: look.fixed,
  size: size ?? look.size,
  bold: look.bold,
  italic: look.italic,
  colour: colour ?? look.colour,
  rise: rise ?? look.rise,
);

sealed class PageGraphic {
  const PageGraphic(this.area);

  final Rect area;
}

/// Lines and curves in one colour.
class ShapeGraphic extends PageGraphic {
  const ShapeGraphic(
    super.area, {
    required this.steps,
    this.fill,
    this.stroke,
    this.lineWidth = 0,
    this.dashes = const [],
    this.evenOdd = false,
  });

  final List<ShapeStep> steps;
  final Color? fill;
  final Color? stroke;
  final double lineWidth;

  /// Lengths of the strokes and the gaps in turn. Empty for a whole line.
  final List<double> dashes;

  /// Whether a form inside another one is a hole in it.
  final bool evenOdd;

  /// The width of the border if this is a box with a box cut out of it, or null.
  double? get borderWidth {
    if (!evenOdd || fill == null || steps.any((step) => step.kind == StepKind.curve)) return null;
    final parts = <List<Offset>>[];
    for (final step in steps) {
      if (step.kind == StepKind.move) parts.add([]);
      if (parts.isNotEmpty) parts.last.addAll(step.points);
    }
    if (parts case [final outer, final inner] when _isBox(outer) && _isBox(inner)) {
      final a = _around(outer), b = _around(inner);
      final width = (a.left - b.left).abs();
      final even = [
        a.top - b.top,
        a.right - b.right,
        a.bottom - b.bottom,
      ].every((gap) => (gap.abs() - width).abs() < 0.5);
      return even && width < 6 ? width : null;
    }
    return null;
  }

  static Rect _around(List<Offset> points) =>
      points.map((point) => Rect.fromPoints(point, point)).reduce((a, b) => a.expandToInclude(b));

  static bool _isBox(List<Offset> points) {
    if (points.length < 4 || points.length > 5) return false;
    final area = _around(points);
    bool near(double a, double b) => (a - b).abs() < 0.1;
    return points.every(
      (point) =>
          (near(point.dx, area.left) || near(point.dx, area.right)) &&
          (near(point.dy, area.top) || near(point.dy, area.bottom)),
    );
  }

  /// True for an upright box, which is also how most programs draw the lines and backgrounds of tables.
  bool get isBox =>
      !steps.any((step) => step.kind == StepKind.curve) && _isBox([for (final step in steps) ...step.points]);
}

enum StepKind { move, line, curve, close }

/// One point for a move or a line, three for a curve, none for a close.
typedef ShapeStep = ({StepKind kind, List<Offset> points});

class PictureGraphic extends PageGraphic {
  const PictureGraphic(super.area, {required this.bytes, required this.jpeg, this.hasText = false});

  final Uint8List bytes;

  /// Otherwise a PNG.
  final bool jpeg;

  /// Whether it shows text that could not be read, so that the page is not complete without it.
  final bool hasText;
}
