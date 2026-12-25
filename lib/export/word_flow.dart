import 'dart:math';
import 'dart:ui';

import '../engine/page_content.dart';
import 'drawing.dart';
import 'export_fonts.dart';
import 'office_package.dart';
import 'page_flow.dart';
import 'page_tables.dart';
import 'word_parts.dart';

/// Writes a Word file with running text, which is easy to change.
class FlowWordWriter {
  FlowWordWriter(String path, this._fonts) : _package = OfficePackage(path);

  final OfficePackage _package;
  final ExportFonts _fonts;
  final _body = StringBuffer();
  final _pictures = <String>[];
  final _lists = _Lists();
  String? _section;

  /// Of the page that is being written.
  var _height = 0.0;
  var _graphics = 0;

  void addPage(PageContent page) {
    final flow = findFlow(page);
    final PageFlow(:size, :area) = flow;
    _height = size.height;
    final margins = (
      left: max(area.left, 0.0),
      right: max(size.width - area.right - 2, 0.0),
      top: max(area.top, 0.0),
      // Text can become a little longer than in the PDF. It should not run over to a new page for that.
      bottom: (size.height - area.bottom).clamp(0.0, 24.0),
    );
    var first = true;
    // Writers disagree on space above the first paragraph of a section, so [lead] is an empty paragraph before it.
    void start(String columns, {double lead = 0}) {
      if (_section case final section?) {
        if (lead > 1) _space(lead);
        _body.write('<w:p><w:pPr>$_tiny$section</w:pPr></w:p>');
      }
      _section =
          '<w:sectPr><w:type w:val="${first ? 'nextPage' : 'continuous'}"/>'
          '<w:pgSz w:w="${twips(size.width)}" w:h="${twips(size.height)}"'
          '${size.width > size.height ? ' w:orient="landscape"' : ''}/>'
          '<w:pgMar w:top="${twips(margins.top)}" w:right="${twips(margins.right)}" w:bottom="${twips(margins.bottom)}" '
          'w:left="${twips(margins.left)}" w:header="0" w:footer="0" w:gutter="0"/>$columns</w:sectPr>';
      first = false;
    }

    if (flow.blocks.isEmpty || flow.blocks.first is! ColumnsBlock) start('');
    // Letters and lines come out a little larger in some writers. If the page is full to its lower edge, the largest gap
    // on it becomes smaller, so that a footer does not move to a page of its own.
    final isFull = size.height - area.bottom < 72;
    var bottom = area.top;
    final spare = isFull ? _spareGap(flow.blocks, bottom) : null;
    for (final (i, block) in flow.blocks.indexed) {
      if (identical(block, spare?.block)) bottom += spare!.size;
      if (block is ColumnsBlock) {
        final parts = block.columns;
        final lead = first ? 0.0 : max(block.area.top - bottom, 0.0);
        start(
          '<w:cols w:num="${parts.length}" w:equalWidth="0">${[for (final (n, part) in parts.indexed) //
          '<w:col w:w="${twips((n + 1 < parts.length ? part.area.width : area.right - part.area.left) + 1)}"'
                '${n + 1 < parts.length ? ' w:space="${twips(max(parts[n + 1].area.left - part.area.right - 1, 1))}"' : ''}/>'].join()}</w:cols>',
          lead: lead,
        );
        for (final (n, part) in parts.indexed) {
          if (n > 0) _body.write('<w:p><w:pPr>$_tiny</w:pPr><w:r><w:br w:type="column"/></w:r></w:p>');
          _blocks(part.blocks, part.area, bottom + lead, isFull: isFull);
        }
        bottom = block.area.bottom;
        if (i + 1 < flow.blocks.length && flow.blocks[i + 1] is! ColumnsBlock) start('');
      } else {
        _blocks([block], area, bottom);
        bottom = block.area.bottom;
      }
    }
  }

  Future<void> close() async {
    _package.addText(
      'word/document.xml',
      '$xmlStart<w:document $wordNames><w:body>$_body<w:p><w:pPr>$_tiny</w:pPr></w:p>${_section ?? ''}</w:body></w:document>',
    );
    writeWordParts(_package, _pictures, _fonts, numbering: _lists.xml);
    await _package.close();
  }

  static const _tiny = '<w:spacing w:before="0" w:after="0" w:line="20" w:lineRule="exact"/>';

  void _space(double height) =>
      _body.write('<w:p><w:pPr>${_tiny.replaceFirst('"20"', '"${twips(height)}"')}</w:pPr></w:p>');

  /// The block below the largest gap, and how much of that gap can go.
  static ({FlowBlock block, double size})? _spareGap(List<FlowBlock> blocks, double from) {
    ({FlowBlock block, double size})? best;
    var bottom = from;
    for (final block in blocks) {
      final gap = block.area.top - bottom;
      if (gap > 20 && gap * 0.5 > (best?.size ?? 0)) best = (block: block, size: gap * 0.5);
      bottom = max(bottom, block.area.bottom);
    }
    return best == null ? null : (block: best.block, size: min(best.size, 36));
  }

  void _blocks(List<FlowBlock> blocks, Rect area, double from, {bool isFull = false}) {
    var bottom = from;
    final spare = isFull ? _spareGap(blocks, from) : null;
    for (final block in blocks) {
      if (identical(block, spare?.block)) bottom += spare!.size;
      final gap = max(block.area.top - bottom, 0.0);
      switch (block) {
        case final Paragraph paragraph:
          _paragraph(paragraph, area, gap);
        case TableBlock(:final table):
          if (gap > 1) _space(gap);
          _table(table, area);
        case PictureBlock() || DrawingBlock():
          _single(block, area, gap);
        case ColumnsBlock(:final columns):
          // Columns inside columns do not exist in Word.
          for (final part in columns) {
            _blocks(part.blocks, part.area, block.area.top);
          }
        default:
          break;
      }
      bottom = block.area.bottom;
    }
  }

  void _paragraph(Paragraph paragraph, Rect area, double gap) {
    final Paragraph(:side, :level, :marker, :lines) = paragraph;
    final runs = [for (final run in paragraph.runs) (run, _fonts.choose(run))];
    final natural = runs.map((run) => run.$2.height * run.$1.style.size).reduce(max);
    final line = paragraph.step == 0 ? 240 : (paragraph.step / natural * 240).round().clamp(180, 720);
    var indent = '';
    if (side == TextSide.left || side == TextSide.full) {
      final start = lines.first.box.left - area.left;
      final left = marker == null ? max(paragraph.indent, 0.0) : start;
      final first = marker == null ? start - left : marker.box.left - lines.first.box.left;
      // Text that is narrower than the page stays so. Letters can be a little wider than in the PDF.
      final right = lines.length < 2 ? 0.0 : area.right - paragraph.area.right - (side == TextSide.full ? 0 : 4);
      indent =
          '<w:ind w:left="${twips(left)}" ${right > 4 ? 'w:right="${twips(right)}" ' : ''}${first < 0 ? 'w:hanging="${twips(-first)}"' : 'w:firstLine="${twips(first)}"'}/>';
    } else if (side == TextSide.right) {
      indent = '<w:ind w:right="${twips(max(area.right - paragraph.area.right, 0))}"/>';
    }
    final alignment = switch (side) {
      TextSide.left => '',
      TextSide.centre => '<w:jc w:val="center"/>',
      TextSide.right => '<w:jc w:val="right"/>',
      TextSide.full => '<w:jc w:val="both"/>',
    };
    final tabs = [for (final tab in paragraph.tabs) '<w:tab w:val="left" w:pos="${twips(tab - area.left)}"/>'].join();
    _body.write(
      '<w:p><w:pPr>${level > 0 ? '<w:pStyle w:val="Heading$level"/>' : ''}'
      '${marker == null ? '' : _lists.numberFor(marker)}'
      '${tabs.isEmpty ? '' : '<w:tabs>$tabs</w:tabs>'}'
      '<w:spacing w:before="${twips(gap)}" w:after="0" w:line="$line" w:lineRule="auto"/>$indent$alignment</w:pPr>',
    );
    for (final float in paragraph.floats) {
      _body.write(_graphic(float, area, paragraph: paragraph));
    }
    for (final (run, font) in runs) {
      _body.write(wordRun(run.text, run.style, font));
    }
    _body.write('</w:p>');
  }

  void _single(FlowBlock block, Rect area, double gap) => _body.write(
    '<w:p><w:pPr><w:spacing w:before="${twips(gap)}" w:after="0"/>'
    '<w:ind w:left="${twips(max(block.area.left - area.left, 0))}"/><w:rPr><w:sz w:val="2"/></w:rPr></w:pPr>'
    '${_graphic(block, area)}</w:p>',
  );

  /// A picture or drawing, in line with the text or beside [paragraph].
  String _graphic(FlowBlock block, Rect area, {Paragraph? paragraph}) {
    final number = ++_graphics;
    // A picture of the whole page has to leave a little room, or Word moves it to a page of its own.
    final scale = min(1.0, (_height - 6) / block.area.height);
    final width = block.area.width * scale, height = block.area.height * scale;
    final content = switch (block) {
      PictureBlock(:final picture) => _picture(picture, Rect.fromLTWH(0, 0, width, height), number),
      DrawingBlock(:final shapes) => _drawing(shapes, block.area),
      _ => throw ArgumentError.value(block),
    };
    final about =
        '<wp:docPr id="$number" name="Picture $number"/><wp:cNvGraphicFramePr/><a:graphic>$content</a:graphic>';
    final size = '<wp:extent cx="${emu(width)}" cy="${emu(height)}"/>';
    if (paragraph == null) {
      return '<w:r><w:rPr><w:sz w:val="2"/></w:rPr><w:drawing>'
          '<wp:inline distT="0" distB="0" distL="0" distR="0">$size$about</wp:inline></w:drawing></w:r>';
    }
    final overText = block.area.left < paragraph.area.right && block.area.right > paragraph.area.left;
    return '<w:r><w:drawing><wp:anchor distT="0" distB="0" distL="0" distR="0" simplePos="0" relativeHeight="$number" '
        'behindDoc="0" locked="0" layoutInCell="1" allowOverlap="1"><wp:simplePos x="0" y="0"/>'
        '<wp:positionH relativeFrom="column"><wp:posOffset>${emu(block.area.left - area.left)}</wp:posOffset></wp:positionH>'
        '<wp:positionV relativeFrom="paragraph"><wp:posOffset>${emu(block.area.top - paragraph.area.top)}</wp:posOffset>'
        '</wp:positionV>$size<wp:effectExtent l="0" t="0" r="0" b="0"/>'
        '${overText ? '<wp:wrapNone/>' : '<wp:wrapSquare wrapText="bothSides"/>'}$about</wp:anchor></w:drawing></w:r>';
  }

  String _drawing(List<ShapeGraphic> shapes, Rect place) {
    final size = 'cx="${emu(place.width)}" cy="${emu(place.height)}"';
    final result = StringBuffer(
      '<a:graphicData uri="http://schemas.microsoft.com/office/word/2010/wordprocessingGroup"><wpg:wgp><wpg:cNvGrpSpPr/>'
      '<wpg:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext $size/><a:chOff x="0" y="0"/><a:chExt $size/></a:xfrm>'
      '</wpg:grpSpPr>',
    );
    for (final (i, shape) in shapes.indexed) {
      final at = shapeArea(shape);
      result.write(
        '<wps:wsp><wps:cNvPr id="${i + 1}" name="Shape ${i + 1}"/><wps:cNvSpPr/>'
        '<wps:spPr>${shapeLook(shape, at, at: at.topLeft - place.topLeft)}</wps:spPr><wps:bodyPr/></wps:wsp>',
      );
    }
    return '$result</wpg:wgp></a:graphicData>';
  }

  String _picture(PictureGraphic picture, Rect shown, int number) {
    final name = 'image${_pictures.length + 1}.${picture.jpeg ? 'jpg' : 'png'}';
    _package.addPicture('word/media/$name', picture.bytes);
    _pictures.add(name);
    return '<a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">'
        '<pic:pic><pic:nvPicPr><pic:cNvPr id="$number" name="$name"/><pic:cNvPicPr/></pic:nvPicPr>'
        '<pic:blipFill><a:blip r:embed="rIdImage${_pictures.length}"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>'
        '<pic:spPr>${shapePlace(shown)}<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic>'
        '</a:graphicData>';
  }

  void _table(PageTable table, Rect area) {
    final PageTable(:columns, :rows) = table;
    _body
      ..write(
        '<w:tbl><w:tblPr><w:tblW w:w="${twips(table.area.width)}" w:type="dxa"/>'
        '<w:tblInd w:w="${twips(table.area.left - area.left)}" w:type="dxa"/><w:tblLayout w:type="fixed"/>'
        '<w:tblCellMar><w:left w:w="0" w:type="dxa"/><w:right w:w="0" w:type="dxa"/></w:tblCellMar></w:tblPr>',
      )
      ..write('<w:tblGrid>')
      ..writeAll([
        for (var c = 0; c + 1 < columns.length; c++) '<w:gridCol w:w="${twips(columns[c + 1] - columns[c])}"/>',
      ])
      ..write('</w:tblGrid>');
    for (var r = 0; r + 1 < rows.length; r++) {
      _body.write(
        '<w:tr><w:trPr><w:cantSplit/><w:trHeight w:val="${twips(rows[r + 1] - rows[r])}" w:hRule="atLeast"/></w:trPr>',
      );
      final here = [
        for (final cell in table.cells)
          if (cell.row <= r && cell.row + cell.rowSpan > r) cell,
      ]..sort((a, b) => a.column.compareTo(b.column));
      for (final cell in here) {
        _cell(cell, first: cell.row == r);
      }
      _body.write('</w:tr>');
    }
    _body.write('</w:tbl>');
  }

  void _cell(TableCell cell, {required bool first}) {
    String border(String side, CellEdge? edge) => edge == null
        ? '<w:$side w:val="nil"/>'
        : '<w:$side w:val="single" w:sz="${(edge.width * 8).round().clamp(2, 96)}" w:space="0" w:color="${hex(edge.colour)}"/>';
    final paragraphs = first ? cellParagraphs(cell) : const <Paragraph>[];
    final box = cell.lines.isEmpty
        ? cell.area
        : cell.lines.map((line) => line.box).reduce((a, b) => a.expandToInclude(b));
    final above = box.top - cell.area.top, below = cell.area.bottom - box.bottom;
    final middle = (above - below).abs() < 4;
    _body.write(
      '<w:tc><w:tcPr><w:tcW w:w="${twips(cell.area.width)}" w:type="dxa"/>'
      '${cell.columnSpan > 1 ? '<w:gridSpan w:val="${cell.columnSpan}"/>' : ''}'
      '${cell.rowSpan > 1 ? (first ? '<w:vMerge w:val="restart"/>' : '<w:vMerge/>') : ''}'
      '<w:tcBorders>${border('top', cell.top)}${border('left', cell.left)}'
      '${border('bottom', cell.bottom)}${border('right', cell.right)}</w:tcBorders>'
      '${cell.fill == null ? '' : '<w:shd w:val="clear" w:color="auto" w:fill="${hex(cell.fill!)}"/>'}'
      '${middle ? '<w:vAlign w:val="center"/>' : ''}</w:tcPr>',
    );
    var bottom = middle ? box.top : cell.area.top;
    for (final paragraph in paragraphs) {
      _paragraph(paragraph, cell.area, max(paragraph.area.top - bottom, 0));
      bottom = paragraph.area.bottom;
    }
    if (paragraphs.isEmpty) _body.write('<w:p><w:pPr>$_tiny</w:pPr></w:p>');
    _body.write('</w:tc>');
  }
}

/// Real lists, so that a new line in Word goes on with the next number.
class _Lists {
  final _formats = <String>[];
  final _starts = <(int, int)>[];
  (int, int)? _last;

  static final _parts = RegExp(r'^(\(?)([0-9]+|[a-zA-Z]+)([.)]+)$');

  /// The place in a list for an item that starts with [marker].
  String numberFor(TextLine marker) {
    final text = marker.text.trim();
    final match = _parts.firstMatch(text);
    var value = 1;
    String format;
    if (match == null) {
      format = 'bullet"/><w:lvlText w:val="${xmlText(text)}';
    } else {
      final [before, number, after] = [match[1]!, match[2]!, match[3]!];
      final letter = number.toLowerCase().codeUnitAt(0) - 0x60;
      value = int.tryParse(number) ?? letter;
      final kind = int.tryParse(number) != null
          ? 'decimal'
          : (number == number.toLowerCase() ? 'lowerLetter' : 'upperLetter');
      if (number.length > 1 && kind != 'decimal') {
        // Roman numbers. The text itself is kept, because one alone does not tell its place.
        format = 'bullet"/><w:lvlText w:val="${xmlText(text)}';
        value = 1;
      } else {
        format = '$kind"/><w:lvlText w:val="$before%1$after';
      }
    }
    final style = marker.runs.first.style;
    format += '"/><w:lvlJc w:val="left"/><w:rPr>${style.bold ? '<w:b/>' : ''}<w:color w:val="${hex(style.colour)}"/>';
    var index = _formats.indexOf(format);
    if (index < 0) {
      index = _formats.length;
      _formats.add(format);
    }
    final bullet = format.startsWith('bullet');
    if (_last case (final lastFormat, final lastValue) when lastFormat == index && (bullet || value == lastValue + 1)) {
      _last = (index, value);
    } else {
      _starts.add((index, value));
      _last = (index, value);
    }
    return '<w:numPr><w:ilvl w:val="0"/><w:numId w:val="${_starts.length}"/></w:numPr>';
  }

  String get xml => [
    for (final (i, format) in _formats.indexed)
      '<w:abstractNum w:abstractNumId="$i"><w:multiLevelType w:val="singleLevel"/>'
          '<w:lvl w:ilvl="0"><w:start w:val="1"/><w:numFmt w:val="$format</w:rPr></w:lvl></w:abstractNum>',
    for (final (i, (format, start)) in _starts.indexed)
      '<w:num w:numId="${i + 1}"><w:abstractNumId w:val="$format"/>'
          '<w:lvlOverride w:ilvl="0"><w:startOverride w:val="$start"/></w:lvlOverride></w:num>',
  ].join();
}
