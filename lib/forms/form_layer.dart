import 'package:material_ui/material_ui.dart';

import '../engine/field_text.dart';
import '../engine/form_field.dart';
import 'form_answers.dart';

/// Shows where one page can be filled in, and the answers that are not saved yet.
class FormPainter extends CustomPainter {
  FormPainter({required this.answers, required this.page, required this.pageWidth, required this.selected})
    : super(repaint: answers);

  final FormAnswers answers;
  final int page;
  final double pageWidth;
  final FormEntry? selected;

  // The same in both themes, because pages are always light.
  static const _tint = Color(0xFFEDF4F2), _line = Color(0xFF8FA09C), _chosen = Color(0xFF0B5D57);
  static const _ink = Color(0xFF12211F);

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / pageWidth;
    canvas
      ..clipRect(Offset.zero & size)
      ..scale(scale);
    for (final entry in answers.entries) {
      if (entry.page != page) continue;
      final round = entry.kind == FieldKind.radio;
      void shape(Paint paint) => round
          ? canvas.drawOval(entry.area, paint)
          : canvas.drawRRect(RRect.fromRectAndRadius(entry.area, const Radius.circular(1.5)), paint);

      if (answers.given[entry] case final answer?) {
        shape(Paint()..color = _tint);
        if (answer.ticked) {
          round ? _dot(canvas, entry.area) : _tick(canvas, entry.area);
        } else if (answer.text.isNotEmpty) {
          canvas
            ..save()
            ..clipRect(entry.area);
          fieldText(entry, answer.text, _ink).paint(canvas);
          canvas.restore();
        }
      }
      final chosen = identical(entry, selected);
      shape(
        Paint()
          ..color = chosen ? _chosen : _line
          ..style = PaintingStyle.stroke
          ..strokeWidth = (chosen ? 2.5 : 1) / scale,
      );
    }
  }

  void _dot(Canvas canvas, Rect area) =>
      canvas.drawCircle(area.center, area.shortestSide * 0.25, Paint()..color = _ink);

  void _tick(Canvas canvas, Rect area) {
    final box = Rect.fromCenter(center: area.center, width: area.shortestSide, height: area.shortestSide);
    Offset at(double x, double y) => box.topLeft + Offset(box.width * x, box.height * y);
    canvas.drawPath(
      Path()..addPolygon([at(0.22, 0.52), at(0.42, 0.72), at(0.8, 0.3)], false),
      Paint()
        ..color = _ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = box.width * 0.12
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(FormPainter old) => true;
}
