import 'package:flutter/painting.dart';

/// Something new that is written into a page. Places are in points from the top left of the page as shown.
sealed class PageItem {
  const PageItem(this.page);

  final int page;
  Rect get bounds;
  PageItem moveTo(Offset place);
}

/// A plain box that hides what is below it. The hidden part stays in the file.
typedef Cover = ({Rect area, Color colour});

/// New text, with a [cover] if it replaces something.
class TextItem extends PageItem {
  TextItem(
    super.page, {
    required this.place,
    required this.width,
    required this.text,
    this.size = 12,
    this.bold = false,
    this.colour = const Color(0xFF1B2523),
    this.cover,
    this.fitsCover = false,
  });

  static const fontFamily = 'Noto Sans Sinhala';

  /// Distance from the top of a line of size 1 to the line that its letters stand on. Both weights of the font share it.
  static const ascent = 1.011;
  static const lineHeight = 1.304;

  /// The sizes to choose from, in points.
  static const smallest = 4.0, largest = 144.0;

  final Offset place;

  /// Longer lines continue below.
  final double width;
  final String text;
  final double size;
  final bool bold;
  final Color colour;
  final Cover? cover;

  /// True while the size and place follow the cover, for text whose first size is not known, as on a scan.
  final bool fitsCover;

  /// Flutter puts lines on whole points, which would show on a large page. So the text is laid out larger than it is.
  static const _fine = 32.0;

  late final TextPainter _painter = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        inherit: false,
        fontFamily: fontFamily,
        fontSize: size * _fine,
        fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
        color: colour,
        textBaseline: TextBaseline.alphabetic,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: width * _fine);

  @override
  Rect get bounds => place & _painter.size / _fine;

  /// Draws the text. The file gets the same lines at the same places.
  void paint(Canvas canvas) {
    canvas
      ..save()
      ..translate(place.dx, place.dy)
      ..scale(1 / _fine);
    _painter.paint(canvas, Offset.zero);
    canvas.restore();
  }

  /// Each line with the place where its first letter stands.
  List<({String text, Offset start})> get lines {
    final result = <({String text, Offset start})>[];
    var from = 0;
    for (final line in _painter.computeLineMetrics()) {
      final end = _painter.getLineBoundary(TextPosition(offset: from)).end;
      final part = text.substring(from, end).trimRight();
      if (part.isNotEmpty) result.add((text: part, start: place + Offset(line.left, line.baseline) / _fine));
      from = end < text.length && text[end] == '\n' ? end + 1 : end;
      if (from >= text.length) break;
    }
    return result;
  }

  @override
  TextItem moveTo(Offset place) => copyWith(place: place, fitsCover: false);

  TextItem withCover(Rect area, Color colour) {
    final changed = copyWith(cover: (area: area, colour: colour));
    if (!fitsCover) return changed;
    // Letters with signs above and below fill about three quarters of a box drawn around them.
    final size = (area.height * 0.75).clamp(smallest, largest).roundToDouble();
    return changed.copyWith(size: size, place: Offset(area.left, area.center.dy - size * lineHeight / 2));
  }

  TextItem copyWith({
    Offset? place,
    double? width,
    String? text,
    double? size,
    bool? bold,
    Color? colour,
    Cover? cover,
    bool? fitsCover,
  }) => TextItem(
    page,
    place: place ?? this.place,
    width: width ?? this.width,
    text: text ?? this.text,
    size: size ?? this.size,
    bold: bold ?? this.bold,
    colour: colour ?? this.colour,
    cover: cover ?? this.cover,
    fitsCover: fitsCover ?? this.fitsCover,
  );
}

/// A drawn signature.
class SignatureItem extends PageItem {
  const SignatureItem(super.page, {required this.area, required this.signature});

  final Rect area;
  final Signature signature;

  @override
  Rect get bounds => area;

  @override
  SignatureItem moveTo(Offset place) => SignatureItem(page, area: place & area.size, signature: signature);

  SignatureItem resize(double width) =>
      SignatureItem(page, area: area.topLeft & Size(width, width / signature.shape), signature: signature);

  double get lineWidth => signature.lineWidth * area.width;

  /// The lines as they lie on the page.
  Iterable<List<Offset>> get strokes =>
      signature.strokes.map((stroke) => [for (final point in stroke) area.topLeft + point * area.width]);
}

/// The lines of a signature, measured in its own width: the left edge is 0 and the right edge is 1.
class Signature {
  const Signature(this.strokes, {required this.shape, required this.lineWidth, required this.colour});

  /// Null if nothing was drawn.
  static Signature? fromDrawing(List<List<Offset>> strokes, {required double lineWidth, required Color colour}) {
    final points = strokes.expand((stroke) => stroke);
    if (points.isEmpty) return null;
    final box = points
        .map((point) => Rect.fromCircle(center: point, radius: lineWidth / 2))
        .reduce((a, b) => a.expandToInclude(b));
    return Signature(
      [
        for (final stroke in strokes) [for (final point in stroke) (point - box.topLeft) / box.width],
      ],
      shape: box.width / box.height,
      lineWidth: lineWidth / box.width,
      colour: colour,
    );
  }

  final List<List<Offset>> strokes;

  /// Width divided by height.
  final double shape;
  final double lineWidth;
  final Color colour;
}
