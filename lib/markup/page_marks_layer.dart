import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../engine/marks.dart';
import '../theme.dart';
import 'mark_edits.dart';

enum MarkupTool { move, highlight, draw, note }

/// Lies over one page. Shows the marks that are not saved yet, and turns finger movements into new ones.
///
/// It reads touches without claiming them, so that two fingers still zoom and move the page below.
class PageMarksLayer extends StatefulWidget {
  const PageMarksLayer({
    super.key,
    required this.page,
    required this.edits,
    required this.tool,
    required this.colour,
    required this.fingers,
    required this.onNote,
  });

  final PdfPage page;
  final MarkEdits edits;
  final MarkupTool tool;
  final Color colour;

  /// The fingers now on any page. All pages share this set, because two fingers can be on two pages.
  final Set<int> fingers;

  /// Called with the place on the page where the user wants a note.
  final ValueChanged<Offset> onNote;

  @override
  State<PageMarksLayer> createState() => _PageMarksLayerState();
}

class _PageMarksLayerState extends State<PageMarksLayer> {
  /// How far a finger may slip, in points on the screen, and still count as a tap.
  static const _slip = 12.0;

  List<Rect>? _letters;
  bool _twoFingers = false;
  List<Offset> _points = const [];
  Offset _start = Offset.zero;
  bool _slipped = false;

  Set<int> get _fingers => widget.fingers;

  @override
  void didUpdateWidget(PageMarksLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tool != widget.tool) _points = const [];
  }

  Future<List<Rect>> _loadLetters() async {
    if (_letters case final letters?) return letters;
    final text = await widget.page.loadStructuredText();
    return _letters = [for (final letter in text.charRects) letter.toRect(page: widget.page)];
  }

  Offset _onPage(Offset local, double scale) =>
      Offset((local.dx / scale).clamp(0.0, widget.page.width), (local.dy / scale).clamp(0.0, widget.page.height));

  void _down(PointerDownEvent event, double scale) {
    _fingers.add(event.pointer);
    if (_fingers.length > 1) {
      // The user wants to zoom or move the page, so what was begun with the first finger is dropped.
      setState(() {
        _twoFingers = true;
        _points = const [];
      });
      return;
    }
    _twoFingers = false;
    _slipped = false;
    _start = event.localPosition;
    if (widget.tool == MarkupTool.highlight) {
      unawaited(
        _loadLetters().then((_) {
          if (mounted) setState(() {});
        }),
      );
    }
    setState(() => _points = [_onPage(event.localPosition, scale)]);
  }

  void _move(PointerMoveEvent event, double scale) {
    if (_twoFingers || _points.isEmpty || !mounted) return;
    if (_fingers.length > 1) {
      setState(() {
        _twoFingers = true;
        _points = const [];
      });
      return;
    }
    if ((event.localPosition - _start).distance > _slip) _slipped = true;
    final point = _onPage(event.localPosition, scale);
    // Closer points make the file larger without making the line better.
    if ((point - _points.last).distance * scale < 1.5) return;
    setState(() => _points = [..._points, point]);
  }

  Future<void> _up(PointerUpEvent event) async {
    final alone = _fingers.length == 1;
    _fingers.remove(event.pointer);
    if (!mounted) return;
    final points = _points;
    if (!alone && points.isNotEmpty) setState(() => _points = const []);
    if (!alone || _twoFingers || points.isEmpty) return;
    final page = widget.page.pageNumber, colour = widget.colour;
    switch (widget.tool) {
      case MarkupTool.move:
        break;
      case MarkupTool.note:
        if (!_slipped) widget.onNote(points.first);
      case MarkupTool.draw:
        // A tap makes a dot, for example on an i.
        final line = points.length > 1 ? points : [points.first, points.first + const Offset(0.1, 0)];
        widget.edits.add(DrawingMark(page, line, colour));
      case MarkupTool.highlight:
        if (_slipped) {
          final areas = highlightAreas(await _loadLetters(), points.first, points.last);
          if (areas.isNotEmpty) widget.edits.add(HighlightMark(page, areas, colour));
        }
    }
    if (mounted && identical(_points, points)) setState(() => _points = const []);
  }

  void _cancel(PointerCancelEvent event) {
    _fingers.remove(event.pointer);
    if (mounted) setState(() => _points = const []);
  }

  Mark? get _unfinished {
    if (_points.length < 2) return null;
    final page = widget.page.pageNumber;
    switch (widget.tool) {
      case MarkupTool.draw:
        return DrawingMark(page, _points, widget.colour);
      case MarkupTool.highlight:
        final letters = _letters;
        if (letters == null || !_slipped) return null;
        final areas = highlightAreas(letters, _points.first, _points.last);
        return areas.isEmpty ? null : HighlightMark(page, areas, widget.colour);
      case MarkupTool.move || MarkupTool.note:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = constraints.maxWidth / widget.page.width;
      final picture = IgnorePointer(
        child: ListenableBuilder(
          listenable: widget.edits,
          builder: (context, _) => ClipRect(
            child: CustomPaint(
              size: Size.infinite,
              painter: MarksPainter(
                marks: [
                  for (final mark in widget.edits.added)
                    if (mark.page == widget.page.pageNumber) mark,
                  ?_unfinished,
                ],
                removed: [
                  for (final mark in widget.edits.removed)
                    if (mark.page == widget.page.pageNumber) mark.bounds,
                ],
                scale: scale,
              ),
            ),
          ),
        ),
      );
      if (widget.tool == MarkupTool.move) return picture;
      return Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (event) => _down(event, scale),
        onPointerMove: (event) => _move(event, scale),
        onPointerUp: _up,
        onPointerCancel: _cancel,
        child: picture,
      );
    },
  );
}

/// Draws marks as they will look in the file. [removed] marks are still in the page's picture, so they are crossed out.
class MarksPainter extends CustomPainter {
  MarksPainter({required this.marks, required this.removed, required this.scale});

  final List<Mark> marks;
  final List<Rect> removed;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(scale);
    for (final mark in marks) {
      switch (mark) {
        case HighlightMark():
          final paint = Paint()
            ..color = mark.colour
            ..blendMode = BlendMode.multiply;
          for (final area in mark.areas) {
            canvas.drawRect(area, paint);
          }
        case DrawingMark():
          final path = Path()..addPolygon(mark.points, false);
          canvas.drawPath(
            path,
            Paint()
              ..color = mark.colour
              ..style = PaintingStyle.stroke
              ..strokeWidth = mark.width
              ..strokeCap = StrokeCap.round
              ..strokeJoin = StrokeJoin.round,
          );
        case NoteMark():
          _paintNote(canvas, mark.bounds);
      }
    }
    const red = Color(0xFFC62828);
    for (final area in removed) {
      final box = area.inflate(2);
      final line = Paint()
        ..color = red
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5;
      canvas
        ..drawRect(box, Paint()..color = red.withValues(alpha: 0.12))
        ..drawRect(box, line)
        ..drawLine(box.topLeft, box.bottomRight, line)
        ..drawLine(box.bottomLeft, box.topRight, line);
    }
  }

  void _paintNote(Canvas canvas, Rect box) {
    const ink = Color(0xFF12211F);
    final sheet = RRect.fromRectAndRadius(box.deflate(1), const Radius.circular(3));
    final line = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas
      ..drawRRect(sheet, Paint()..color = AppColors.highlight)
      ..drawRRect(sheet, line);
    for (final part in const [0.32, 0.5, 0.68]) {
      final y = box.top + box.height * part;
      canvas.drawLine(Offset(box.left + 5, y), Offset(box.right - 5, y), line);
    }
  }

  @override
  bool shouldRepaint(MarksPainter old) => true;
}
