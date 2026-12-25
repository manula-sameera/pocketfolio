import 'dart:math';
import 'dart:ui';

import '../engine/page_content.dart';

/// Points in the unit that Office uses for drawings.
int emu(double points) => (points * 12700).round();

/// Points in the unit that Word uses for text.
int twips(double points) => (points * 20).round();

/// Six letters and digits for a colour, as Office files want it.
String hex(Color colour) => (colour.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();

/// Where [shape] is drawn. Office does not show a filled box without any height or width, which some programs use for thin
/// lines.
Rect shapeArea(ShapeGraphic shape) {
  final area = shape.area;
  if (shape.fill == null) return area;
  return Rect.fromLTWH(area.left, area.top, max(area.width, 0.25), max(area.height, 0.25));
}

String shapePlace(Rect area, {Offset at = Offset.zero}) =>
    '<a:xfrm><a:off x="${emu(at.dx)}" y="${emu(at.dy)}"/><a:ext cx="${emu(area.width)}" cy="${emu(area.height)}"/></a:xfrm>';

/// Place, form and colours of [shape] in Office's drawing language, which Word and Excel share.
String shapeLook(ShapeGraphic shape, Rect area, {Offset at = Offset.zero}) {
  String point(Offset at) => '<a:pt x="${emu(at.dx - area.left)}" y="${emu(at.dy - area.top)}"/>';
  final path = StringBuffer();
  for (final (:kind, :points) in shape.steps) {
    path.write(switch (kind) {
      StepKind.move => '<a:moveTo>${point(points.single)}</a:moveTo>',
      StepKind.line => '<a:lnTo>${point(points.single)}</a:lnTo>',
      StepKind.curve => '<a:cubicBezTo>${points.map(point).join()}</a:cubicBezTo>',
      StepKind.close => '<a:close/>',
    });
  }
  final width = emu(area.width), height = emu(area.height);
  final geometry = shape.isBox
      ? '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom>'
      : '<a:custGeom><a:avLst/><a:gdLst/><a:ahLst/><a:cxnLst/><a:rect l="0" t="0" r="r" b="b"/><a:pathLst>'
            '<a:path w="$width" h="$height"${shape.fill == null ? ' fill="none"' : ''}>$path</a:path>'
            '</a:pathLst></a:custGeom>';
  final fill = shape.fill == null ? '<a:noFill/>' : _solid(shape.fill!);
  final line = shape.stroke == null
      ? '<a:ln><a:noFill/></a:ln>'
      : '<a:ln w="${max(emu(shape.lineWidth), 3175)}">${_solid(shape.stroke!)}'
            '${_dashes(shape)}<a:miter lim="800000"/></a:ln>';
  return '${shapePlace(area, at: at)}$geometry$fill$line';
}

/// Office gives dashes as thousandths of a percent of the line's width.
String _dashes(ShapeGraphic shape) {
  final ShapeGraphic(:dashes, :lineWidth) = shape;
  if (dashes.isEmpty) return '';
  final turns = dashes.length.isOdd ? [...dashes, ...dashes] : dashes;
  int part(double length) => (length / max(lineWidth, 0.25) * 100000).round();
  return '<a:custDash>${[for (var i = 0; i < turns.length; i += 2) '<a:ds d="${part(turns[i])}" sp="${part(turns[i + 1])}"/>'].join()}</a:custDash>';
}

String _solid(Color colour) => '<a:solidFill><a:srgbClr val="${hex(colour)}"/></a:solidFill>';
