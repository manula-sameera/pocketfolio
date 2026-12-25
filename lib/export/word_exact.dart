import 'dart:math';
import 'dart:ui';

import '../engine/page_content.dart';
import 'drawing.dart';
import 'export_fonts.dart';
import 'office_package.dart';
import 'word_parts.dart';

/// Writes a Word file in which everything stands where the PDF has it: each block of text in a box of its own.
class ExactWordWriter {
  ExactWordWriter(String path, this._fonts) : _package = OfficePackage(path);

  final OfficePackage _package;
  final ExportFonts _fonts;
  final _body = StringBuffer();
  final _pictures = <String>[];
  var _shapes = 0;
  Size? _size;

  void addPage(PageContent page) {
    if (_size case final size?) _body.write('<w:p><w:pPr>${_section(size)}</w:pPr></w:p>');
    _size = page.size;
    // Everything hangs on one tiny paragraph, so that the page can never run over to the next.
    _body.write('<w:p><w:pPr><w:spacing w:before="0" w:after="0" w:line="20" w:lineRule="exact"/></w:pPr>');
    for (final graphic in page.graphics) {
      switch (graphic) {
        case PictureGraphic():
          _picture(graphic);
        case ShapeGraphic():
          _shape(graphic);
      }
    }
    final seen = [
      for (final line in page.lines)
        if (!line.invisible) line,
    ];
    for (final block in _blocks(seen)) {
      _text(block, page.size);
    }
    _body.write('</w:p>');
  }

  Future<void> close() async {
    final size = _size ?? const Size(595, 842);
    _package.addText(
      'word/document.xml',
      '$xmlStart<w:document $wordNames><w:body>$_body${_section(size)}</w:body></w:document>',
    );
    writeWordParts(_package, _pictures, _fonts);
    await _package.close();
  }

  static String _section(Size size) {
    final wide = size.width > size.height;
    return '<w:sectPr><w:type w:val="nextPage"/>'
        '<w:pgSz w:w="${twips(size.width)}" w:h="${twips(size.height)}"${wide ? ' w:orient="landscape"' : ''}/>'
        '<w:pgMar w:top="0" w:right="0" w:bottom="0" w:left="0" w:header="0" w:footer="0" w:gutter="0"/></w:sectPr>';
  }

  // Blocks

  /// Lines below each other that belong together: the same start, size and distance.
  static List<List<TextLine>> _blocks(List<TextLine> lines) {
    final blocks = <List<TextLine>>[];
    for (final line in lines) {
      final block = blocks.lastOrNull;
      final last = block?.last;
      if (last != null) {
        final step = line.baseline - last.baseline;
        final sameStep = block!.length < 2 || (step - (last.baseline - block[block.length - 2].baseline)).abs() < 0.6;
        if ((line.box.left - last.box.left).abs() < 0.6 &&
            (line.size - last.size).abs() < 0.3 &&
            step > line.size * 0.9 &&
            step < line.size * 2.2 &&
            sameStep) {
          block.add(line);
          continue;
        }
      }
      blocks.add([line]);
    }
    return blocks;
  }

  void _text(List<TextLine> lines, Size page) {
    final paragraphs = StringBuffer();
    // The first paragraph starts at the top of the box, and each next one where the last one ends.
    double? bottom, top;
    var right = 0.0;
    for (final line in lines) {
      final runs = [for (final run in line.runs) (run, _fonts.choose(run))];
      final above = runs.map((run) => run.$2.ascent * run.$1.style.size + run.$1.style.rise).reduce(max);
      final below = runs.map((run) => run.$2.descent * run.$1.style.size - run.$1.style.rise).reduce(max);
      final gap = bottom == null ? 0.0 : line.baseline - above - bottom;
      top ??= line.baseline - above;
      // Lines that are closer than the font's own height need a fixed height.
      final fixed = gap < -0.05 ? above + below + gap : null;
      final spacing = fixed == null
          ? 'w:before="${twips(max(gap, 0))}" w:after="0" w:line="240" w:lineRule="auto"'
          : 'w:before="0" w:after="0" w:line="${max(twips(fixed), 1)}" w:lineRule="exact"';
      // Counted in whole steps, so that rounding does not add up over a long block.
      bottom = (bottom ?? top) + (fixed == null ? twips(max(gap, 0)) / 20 + above + below : max(twips(fixed), 1) / 20);
      right = max(right, line.box.right);
      paragraphs.write('<w:p><w:pPr><w:spacing $spacing/><w:ind w:left="0" w:right="0"/></w:pPr>');
      for (final (i, (run, font)) in runs.indexed) {
        for (final part in fitRun(run, font, next: i + 1 < runs.length ? runs[i + 1].$1.left : null)) {
          paragraphs.write(wordRun(part.text, run.style, font, spacing: part.spacing, stretch: part.stretch));
        }
      }
      paragraphs.write('</w:p>');
    }
    final left = lines.map((line) => line.box.left).reduce(min);
    // A little room, because the other program may measure letters differently. Text never wraps.
    final area = Rect.fromLTRB(left, top!, right + 4 + (right - left) * 0.05, bottom! + lines.last.size);
    _anchor(
      area,
      'http://schemas.microsoft.com/office/word/2010/wordprocessingShape',
      '<wps:wsp><wps:cNvSpPr txBox="1"/><wps:spPr>${shapePlace(area)}'
          '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom><a:noFill/><a:ln><a:noFill/></a:ln></wps:spPr>'
          '<wps:txbx><w:txbxContent>$paragraphs</w:txbxContent></wps:txbx>'
          '<wps:bodyPr wrap="none" lIns="0" tIns="0" rIns="0" bIns="0" anchor="t"><a:noAutofit/></wps:bodyPr></wps:wsp>',
      name: 'Text',
    );
  }

  // Pictures and shapes

  void _picture(PictureGraphic picture) {
    final name = 'image${_pictures.length + 1}.${picture.jpeg ? 'jpg' : 'png'}';
    _package.addPicture('word/media/$name', picture.bytes);
    _pictures.add(name);
    final number = _pictures.length;
    _anchor(
      picture.area,
      'http://schemas.openxmlformats.org/drawingml/2006/picture',
      '<pic:pic><pic:nvPicPr><pic:cNvPr id="$number" name="$name"/><pic:cNvPicPr/></pic:nvPicPr>'
          '<pic:blipFill><a:blip r:embed="rIdImage$number"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>'
          '<pic:spPr>${shapePlace(picture.area)}<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic>',
      name: 'Picture',
    );
  }

  void _shape(ShapeGraphic shape) {
    final area = shapeArea(shape);
    _anchor(
      area,
      'http://schemas.microsoft.com/office/word/2010/wordprocessingShape',
      '<wps:wsp><wps:cNvSpPr/><wps:spPr>${shapeLook(shape, area)}</wps:spPr><wps:bodyPr/></wps:wsp>',
      name: 'Shape',
    );
  }

  void _anchor(Rect area, String kind, String content, {required String name}) {
    final number = ++_shapes;
    _body.write(
      '<w:r><w:drawing><wp:anchor distT="0" distB="0" distL="0" distR="0" simplePos="0" relativeHeight="$number" '
      'behindDoc="0" locked="0" layoutInCell="1" allowOverlap="1"><wp:simplePos x="0" y="0"/>'
      '<wp:positionH relativeFrom="page"><wp:posOffset>${emu(area.left)}</wp:posOffset></wp:positionH>'
      '<wp:positionV relativeFrom="page"><wp:posOffset>${emu(area.top)}</wp:posOffset></wp:positionV>'
      '<wp:extent cx="${emu(area.width)}" cy="${emu(area.height)}"/><wp:effectExtent l="0" t="0" r="0" b="0"/>'
      '<wp:wrapNone/><wp:docPr id="$number" name="$name $number"/><wp:cNvGraphicFramePr/>'
      '<a:graphic><a:graphicData uri="$kind">$content</a:graphicData></a:graphic></wp:anchor></w:drawing></w:r>',
    );
  }
}
