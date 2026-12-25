import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui';

import '../engine/page_content.dart';
import 'drawing.dart';
import 'export_fonts.dart';
import 'office_package.dart';
import 'page_flow.dart';
import 'page_tables.dart';

/// Writes one HTML file that holds everything, also its pictures.
class HtmlWriter {
  /// With [exact], everything stands where the PDF has it. Otherwise the text flows with the width of the window.
  HtmlWriter(String path, this._fonts, {required String title, required this.exact}) : _file = File(path).openWrite() {
    _file.write(
      '<!DOCTYPE html>\n<html>\n<head>\n<meta charset="utf-8">\n'
      '<meta name="viewport" content="width=device-width, initial-scale=1">\n<title>${xmlText(title)}</title>\n'
      '<style>\n${exact ? _exactLook : _flowLook}</style>\n</head>\n<body>\n',
    );
  }

  static const _exactLook =
      'body{margin:0;background:#e4e6e9}\n'
      '.page{position:relative;margin:16px auto;background:#fff;overflow:hidden;box-shadow:0 1px 4px #0003}\n'
      '.page svg{position:absolute;left:0;top:0}\n'
      '.page span{position:absolute;white-space:pre}\n.page span span{position:static}\n'
      '@media print{body{background:none}.page{margin:0;box-shadow:none;break-after:page}}\n';
  static const _flowLook =
      'body{max-width:48em;margin:2em auto;padding:0 1em;line-height:1.4}\n'
      'h1,h2,h3,p{margin:.6em 0}\nimg,svg{max-width:100%;height:auto}\n'
      'table{border-collapse:collapse;margin:1em 0}\ntd{padding:.15em .4em}\n'
      '.columns{display:flex;flex-wrap:wrap;gap:2em}\n.columns>div{flex:1 1 16em}\n'
      'section+section{border-top:1px solid #ccc;margin-top:2em;padding-top:1em}\n';

  final IOSink _file;
  final ExportFonts _fonts;
  final bool exact;

  Future<void> addPage(PageContent page) async {
    exact ? _exact(page) : _flow(page);
    await _file.flush();
  }

  Future<void> close() async {
    String font(List<int> bytes, int weight) =>
        '@font-face{font-family:"${ExportFonts.sinhala}";font-weight:$weight;'
        'src:url(data:font/ttf;base64,${base64Encode(bytes)})}\n';
    final fonts = [
      if (_fonts.usesSinhala) font(_fonts.sinhalaFonts.regular, 400),
      if (_fonts.usesSinhalaBold) font(_fonts.sinhalaFonts.bold, 700),
    ];
    if (fonts.isNotEmpty) _file.write('<style>\n${fonts.join()}</style>\n');
    _file.write('</body>\n</html>\n');
    await _file.close();
  }

  // As in the PDF

  void _exact(PageContent page) {
    final Size(:width, :height) = page.size;
    _file.write(
      '<section class="page" style="width:${_short(width)}pt;height:${_short(height)}pt">\n'
      '${drawingSvg(page.graphics, Offset.zero & page.size)}\n',
    );
    for (final line in page.lines) {
      if (line.invisible) continue;
      for (final wide in line.runs) {
        final font = _fonts.choose(wide);
        final run = _narrowed(wide, font);
        final TextRun(:style, :left) = run;
        _file.write(
          '<span style="left:${_short(left)}pt;top:${_short(line.baseline - style.rise - font.ascent * style.size)}pt;'
          '${_look(style, font.name)};line-height:${_short(font.height)}">',
        );
        for (final part in fitRun(run, font, stretches: false)) {
          final text = xmlText(part.text);
          _file.write(part.spacing == 0 ? text : '<span style="letter-spacing:${_short(part.spacing)}pt">$text</span>');
        }
        _file.write('</span>\n');
      }
    }
    _file.write('</section>\n');
  }

  /// A web page cannot make letters narrower, so text that would be too wide becomes a little smaller.
  static TextRun _narrowed(TextRun run, ExportFont font) {
    final natural = (font.widthOf?.call(run.text) ?? 0) * run.style.size;
    final scale = natural <= 0 ? 1.0 : (run.right - run.left) / natural;
    if (scale > 0.97) return run;
    return TextRun(run.letters, changedLook(run.style, size: run.style.size * max(scale, 0.7)));
  }

  // As running text

  void _flow(PageContent page) {
    _file.write('<section>\n');
    _blocks(findFlow(page).blocks);
    _file.write('</section>\n');
  }

  void _blocks(List<FlowBlock> blocks) {
    String? list;
    void endList() {
      if (list != null) _file.write('</$list>\n');
      list = null;
    }

    for (final block in blocks) {
      if (block is Paragraph && block.marker != null) {
        final marker = block.marker!.text.trim();
        final number = RegExp(r'^\(?(\d+)[.)]$').firstMatch(marker)?[1];
        final wanted = number == null ? 'ul' : 'ol';
        if (list != wanted) {
          endList();
          list = wanted;
          _file.write(number == null || number == '1' ? '<$wanted>\n' : '<$wanted start="$number">\n');
        }
        // A letter or a sign that is not a simple dot is kept as it is.
        final own = number == null && marker != '•' ? ' style="list-style-type:\'${xmlText(marker)} \'"' : '';
        _file.write('<li$own>${_runs(block.runs)}</li>\n');
        block.floats.forEach(_graphic);
        continue;
      }
      endList();
      switch (block) {
        case final Paragraph paragraph:
          final tag = paragraph.level > 0 ? 'h${paragraph.level}' : 'p';
          _file.write('<$tag${_side(paragraph.side)}>${_runs(paragraph.runs)}</$tag>\n');
          paragraph.floats.forEach(_graphic);
        case TableBlock(:final table):
          _table(table);
        case ColumnsBlock(:final columns):
          _file.write('<div class="columns">\n');
          for (final column in columns) {
            _file.write('<div>\n');
            _blocks(column.blocks);
            _file.write('</div>\n');
          }
          _file.write('</div>\n');
        default:
          _graphic(block);
      }
    }
    endList();
  }

  void _graphic(FlowBlock block) {
    if (block is PictureBlock) {
      _file.write(
        '<p><img alt="" style="width:${_short(block.area.width)}pt" src="${pictureData(block.picture)}"></p>\n',
      );
    } else if (block is DrawingBlock) {
      _file.write('<p>${drawingSvg(block.shapes, block.area)}</p>\n');
    }
  }

  void _table(PageTable table) {
    _file.write('<table>\n');
    for (var r = 0; r + 1 < table.rows.length; r++) {
      _file.write('<tr>');
      for (final cell in table.cells.where((cell) => cell.row == r)) {
        String border(String side, CellEdge? edge) =>
            edge == null ? '' : 'border-$side:${_short(max(edge.width, 0.5))}pt solid #${hex(edge.colour)};';
        final style = [
          border('left', cell.left),
          border('top', cell.top),
          border('right', cell.right),
          border('bottom', cell.bottom),
          if (cell.fill case final fill?) 'background:#${hex(fill)};',
          'width:${_short(cell.area.width)}pt;',
          switch (cellSide(cell)) {
            TextSide.right => 'text-align:right',
            TextSide.centre => 'text-align:center',
            _ => '',
          },
        ].join();
        _file.write(
          '<td style="$style"${cell.rowSpan > 1 ? ' rowspan="${cell.rowSpan}"' : ''}'
          '${cell.columnSpan > 1 ? ' colspan="${cell.columnSpan}"' : ''}>'
          '${cellParagraphs(cell).map((paragraph) => _runs(paragraph.runs)).join('<br>')}</td>',
        );
      }
      _file.write('</tr>\n');
    }
    _file.write('</table>\n');
  }

  static String _side(TextSide side) => switch (side) {
    TextSide.left => '',
    TextSide.centre => ' style="text-align:center"',
    TextSide.right => ' style="text-align:right"',
    TextSide.full => ' style="text-align:justify"',
  };

  String _runs(List<TextRun> runs) => [
    for (final run in runs)
      '<span style="${_look(run.style, _fonts.choose(run).name)}'
          '${run.style.rise == 0 ? '' : ';position:relative;top:${_short(-run.style.rise)}pt'}">'
          '${xmlText(run.text).replaceAll('\t', '&emsp;')}</span>',
  ].join();

  static String _look(TextLook look, String font) {
    final others = look.fixed ? 'monospace' : (look.serif ? 'serif' : 'sans-serif');
    // The metric twins that Linux and Android browsers may have in place of the Office fonts.
    final twin = switch (font) {
      'Arial' => "'Liberation Sans',Arimo,",
      'Times New Roman' => "'Liberation Serif',Tinos,",
      'Courier New' => "'Liberation Mono',Cousine,",
      'Calibri' => 'Carlito,',
      'Cambria' => 'Caladea,',
      _ => '',
    };
    return "font:${look.italic ? 'italic ' : ''}${look.bold ? 'bold ' : ''}${_short(look.size)}pt '$font',$twin$others;"
        'color:#${hex(look.colour)}';
  }
}

String _short(double value) => value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

/// [picture] as text that can stand in place of a file name.
String pictureData(PictureGraphic picture) =>
    'data:image/${picture.jpeg ? 'jpeg' : 'png'};base64,${base64Encode(picture.bytes)}';

/// The part of a page inside [area] as an SVG drawing.
String drawingSvg(List<PageGraphic> graphics, Rect area) {
  final result = StringBuffer(
    '<svg xmlns="http://www.w3.org/2000/svg" width="${_short(area.width)}pt" height="${_short(area.height)}pt" '
    'viewBox="${_short(area.left)} ${_short(area.top)} ${_short(area.width)} ${_short(area.height)}">',
  );
  for (final graphic in graphics) {
    switch (graphic) {
      case PictureGraphic(:final area):
        result.write(
          '<image x="${_short(area.left)}" y="${_short(area.top)}" width="${_short(area.width)}" '
          'height="${_short(area.height)}" preserveAspectRatio="none" href="${pictureData(graphic)}"/>',
        );
      case ShapeGraphic(:final steps, :final fill, :final stroke, :final lineWidth, :final dashes, :final evenOdd):
        final path = [
          for (final (:kind, :points) in steps)
            '${switch (kind) {
              StepKind.move => 'M',
              StepKind.line => 'L',
              StepKind.curve => 'C',
              StepKind.close => 'Z',
            }}${points.map((point) => '${_short(point.dx)} ${_short(point.dy)}').join(' ')}',
        ].join();
        result.write(
          '<path d="$path" fill="${fill == null ? 'none' : '#${hex(fill)}'}"${evenOdd ? ' fill-rule="evenodd"' : ''}'
          '${stroke == null ? '' : ' stroke="#${hex(stroke)}" stroke-width="${_short(max(lineWidth, 0.25))}"'}'
          '${dashes.isEmpty ? '' : ' stroke-dasharray="${dashes.map(_short).join(' ')}"'}/>',
        );
    }
  }
  return '$result</svg>';
}
