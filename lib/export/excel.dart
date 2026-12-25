import 'dart:math';
import 'dart:ui';

import '../engine/page_content.dart';
import 'drawing.dart';
import 'export_fonts.dart';
import 'office_package.dart';
import 'page_flow.dart';
import 'page_tables.dart';

/// Writes an Excel file with a sheet for each page. The rows and columns follow the tables, and text around them stands
/// where the PDF has it.
class ExcelWriter {
  /// [pageName] gives the name of a sheet.
  ExcelWriter(String path, this._fonts, this._pageName) : _package = OfficePackage(path);

  final OfficePackage _package;
  final ExportFonts _fonts;
  final String Function(int number) _pageName;
  final _styles = _Styles();
  final _names = <String>[];

  /// The last cell of each sheet. Without it, text that runs into an empty column would make the printed page smaller.
  final _ends = <String>[];
  final _withDrawing = <int>[];
  var _pictures = 0;

  void addPage(PageContent page) {
    _names.add(_pageName(page.number));
    final number = _names.length;
    final used = <PageGraphic>{};
    final tables = findTables(page, used: used);
    final graphics = looseGraphics(page, used);
    final inTables = {
      for (final table in tables)
        for (final cell in table.cells) ...cell.lines,
    };
    final free = [
      for (final row in rowsOf([
        for (final line in page.lines)
          if (!inTables.contains(line)) line,
      ]))
        for (final line in row) line,
    ];
    final columns = _columns(tables, free, graphics, page.size);
    final rows = _rows(tables, free, graphics, page.size);

    _ends.add('\$${_letters(max(columns.length - 2, 0))}\$${max(rows.length - 1, 1)}');

    final cells = <int, Map<int, String>>{};
    final merges = <String>[];
    for (final table in tables) {
      for (final cell in table.cells) {
        _tableCell(cell, columns, rows, cells, merges);
      }
    }
    for (final line in free) {
      final row = _startIndex(rows, line.box.top), column = _lastBefore(columns, line.box.left + 1);
      final place = cells.putIfAbsent(row, () => {});
      // Something may stand there already, when two lines are very close.
      final at = _firstFree(place, column);
      final room = columns.length > at + 1 ? columns[at + 1] - columns[at] : 0;
      final style = (
        font: _styles.font(visibleOn(_white, line.runs.first.style), _nameOf(line.runs.first)),
        fill: 0,
        border: 0,
        side: 'left',
        height: 'top',
        wrap: false,
        // One step is about three spaces.
        indent: max(0, ((line.box.left - (at < columns.length ? columns[at] : line.box.left)) / 6.75).round()),
      );
      place[at] = _content(row, at, [line], style, numbers: line.box.width < room);
    }

    final drawing = graphics.isNotEmpty;
    final Size(:width, :height) = page.size;
    double inches(double points) => max(points, 0) / 72;
    final sheet = StringBuffer(
      '$xmlStart<worksheet xmlns="$_main" xmlns:r="$_office">'
      '<sheetPr><pageSetUpPr fitToPage="1"/></sheetPr>'
      '<sheetViews><sheetView showGridLines="0" workbookViewId="0"/></sheetViews>'
      '<sheetFormatPr defaultRowHeight="15"/><cols>',
    );
    for (var c = 0; c + 1 < columns.length; c++) {
      // Excel counts widths in digits of the usual font, which are 8 pixels wide.
      final wide = (columns[c + 1] - columns[c]) * 96 / 72 / 8;
      sheet.write('<col min="${c + 1}" max="${c + 1}" width="${wide.toStringAsFixed(3)}" customWidth="1"/>');
    }
    sheet.write('</cols><sheetData>');
    for (var r = 0; r + 1 < rows.length; r++) {
      sheet.write('<row r="${r + 1}" ht="${(rows[r + 1] - rows[r]).toStringAsFixed(2)}" customHeight="1">');
      final here = cells[r] ?? const {};
      for (final c in here.keys.toList()..sort()) {
        sheet.write(here[c]);
      }
      sheet.write('</row>');
    }
    sheet.write('</sheetData>');
    if (merges.isNotEmpty) {
      sheet.write(
        '<mergeCells count="${merges.length}">${merges.map((area) => '<mergeCell ref="$area"/>').join()}</mergeCells>',
      );
    }
    // Some room is left, so that a sheet that comes out a little larger is not made smaller to fit the paper.
    sheet.write(
      '<pageMargins left="${inches(columns.first)}" right="${inches(min(width - columns.last, columns.first) - 12)}" '
      'top="${inches(rows.first)}" bottom="${inches(min(height - rows.last, 36) - 12)}" header="0" footer="0"/>'
      '<pageSetup${_paper(page.size)} orientation="${width > height ? 'landscape' : 'portrait'}"/>'
      '${drawing ? '<drawing r:id="rId1"/>' : ''}</worksheet>',
    );
    _package.addText('xl/worksheets/sheet$number.xml', '$sheet');
    if (drawing) _drawing(number, graphics, columns, rows);
  }

  Future<void> close() async {
    final areas = [
      for (final (i, name) in _names.indexed)
        '<definedName name="_xlnm.Print_Area" localSheetId="$i">'
            '${xmlText("'${name.replaceAll("'", "''")}'!\$A\$1:${_ends[i]}")}</definedName>',
    ].join();
    String part(String name, String type) =>
        '<Override PartName="/xl/$name.xml" ContentType="application/vnd.openxmlformats-officedocument.$type+xml"/>';
    _package
      ..addText('xl/styles.xml', _styles.xml)
      ..addText(
        'xl/workbook.xml',
        '$xmlStart<workbook xmlns="$_main" xmlns:r="$_office"><sheets>${[for (final (i, name) in _names.indexed) //
        '<sheet name="${xmlText(name)}" sheetId="${i + 1}" r:id="rId${i + 1}"/>'].join()}</sheets><definedNames>$areas</definedNames></workbook>',
      )
      ..addText(
        'xl/_rels/workbook.xml.rels',
        '$xmlStart<Relationships xmlns="$_links">${[for (var i = 1; i <= _names.length; i++) //
        '<Relationship Id="rId$i" Type="$_office/worksheet" Target="worksheets/sheet$i.xml"/>'].join()}<Relationship Id="rIdStyles" Type="$_office/styles" Target="styles.xml"/></Relationships>',
      )
      ..addText(
        '_rels/.rels',
        '$xmlStart<Relationships xmlns="$_links">'
            '<Relationship Id="rId1" Type="$_office/officeDocument" Target="xl/workbook.xml"/></Relationships>',
      )
      ..addText(
        '[Content_Types].xml',
        '$xmlStart<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
            '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
            '<Default Extension="xml" ContentType="application/xml"/>'
            '<Default Extension="png" ContentType="image/png"/><Default Extension="jpg" ContentType="image/jpeg"/>'
            '${part('workbook', 'spreadsheetml.sheet.main')}${part('styles', 'spreadsheetml.styles')}'
            '${[for (var i = 1; i <= _names.length; i++) part('worksheets/sheet$i', 'spreadsheetml.worksheet')].join()}'
            '${[for (final i in _withDrawing) part('drawings/drawing$i', 'drawing')].join()}</Types>',
      );
    await _package.close();
  }

  static const _white = Color(0xFFFFFFFF);
  static const _main = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
  static const _office = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  static const _links = 'http://schemas.openxmlformats.org/package/2006/relationships';

  /// Excel files cannot carry fonts. Windows and Office have this one for Sinhala.
  String _nameOf(TextRun run) {
    final name = _fonts.choose(run).name;
    return name == ExportFonts.sinhala ? 'Nirmala UI' : name;
  }

  // The grid

  static const _near = 3.0;

  /// The left edges of the columns and the right edge of the last one.
  static List<double> _columns(List<PageTable> tables, List<TextLine> free, List<FlowBlock> graphics, Size page) {
    final edges = <double>[];
    void add(double edge) {
      if (!edges.any((other) => (other - edge).abs() < _near)) edges.add(edge);
    }

    for (final table in tables) {
      table.columns.forEach(add);
    }
    final starts = <double, int>{};
    for (final line in free) {
      final start = starts.keys.where((start) => (start - line.box.left).abs() < _near).firstOrNull ?? line.box.left;
      starts[start] = (starts[start] ?? 0) + 1;
    }
    for (final MapEntry(key: start, value: count) in starts.entries) {
      // A column of its own would cut through a table. A single line gets an indent instead.
      if (tables.any((table) => table.area.left < start && table.area.right > start)) continue;
      if (count > 1 || edges.every((edge) => edge > start)) add(start);
    }
    for (final graphic in graphics) {
      if (edges.every((edge) => edge > graphic.area.left)) add(max(graphic.area.left, 0));
    }
    edges.sort();
    if (edges.isEmpty) edges.add(36);
    // With a little room, because letters can be wider than in the PDF.
    final right = [
      if (edges.length < 2) edges.last + 48,
      for (final line in free) line.box.right + 10,
      for (final graphic in graphics) graphic.area.right,
    ].fold(0.0, max);
    if (right > edges.last) edges.add(min(right, max(page.width, edges.last + 24)));
    return edges;
  }

  static List<double> _rows(List<PageTable> tables, List<TextLine> free, List<FlowBlock> graphics, Size page) {
    final edges = <double>[];
    for (final table in tables) {
      for (final edge in table.rows) {
        if (!edges.any((other) => (other - edge).abs() < _near)) edges.add(edge);
      }
    }
    for (final line in free) {
      if (!edges.any((other) => (other - line.box.top).abs() < _near)) edges.add(line.box.top);
    }
    final all = [for (final line in free) line.box, for (final graphic in graphics) graphic.area];
    if (all.isNotEmpty) {
      final top = max(all.map((box) => box.top).reduce(min), 0.0), bottom = all.map((box) => box.bottom).reduce(max);
      if (edges.every((edge) => edge > top + _near)) edges.add(top);
      if (edges.every((edge) => edge < bottom)) edges.add(bottom);
    }
    if (edges.length < 2) edges.addAll([if (edges.isEmpty) 36, (edges.firstOrNull ?? 36) + 15]);
    edges.sort();
    // Excel's rows can be at most 409 points high.
    for (var i = 1; i < edges.length; i++) {
      if (edges[i] - edges[i - 1] > 400) edges.insert(i, edges[i - 1] + 400);
    }
    return edges;
  }

  static int _startIndex(List<double> edges, double place) {
    var best = 0;
    for (var i = 1; i < edges.length; i++) {
      if ((edges[i] - place).abs() < (edges[best] - place).abs()) best = i;
    }
    return best;
  }

  static int _lastBefore(List<double> edges, double place) => max(edges.lastIndexWhere((edge) => edge <= place), 0);

  static int _firstFree(Map<int, String> row, int column) {
    var free = column;
    while (row.containsKey(free)) {
      free++;
    }
    return free;
  }

  static String _letters(int column) {
    var name = '';
    for (var left = column + 1; left > 0; left = (left - 1) ~/ 26) {
      name = String.fromCharCode(0x41 + (left - 1) % 26) + name;
    }
    return name;
  }

  void _tableCell(
    TableCell cell,
    List<double> columns,
    List<double> rows,
    Map<int, Map<int, String>> cells,
    List<String> merges,
  ) {
    final left = _startIndex(columns, cell.area.left), right = max(_startIndex(columns, cell.area.right), left + 1);
    final top = _startIndex(rows, cell.area.top), bottom = max(_startIndex(rows, cell.area.bottom), top + 1);
    final text = cell.rowsOfText;
    final first = cell.lines.firstOrNull?.runs.first;
    final box = cell.lines.isEmpty
        ? cell.area
        : cell.lines.map((line) => line.box).reduce((a, b) => a.expandToInclude(b));
    final above = box.top - cell.area.top, below = cell.area.bottom - box.bottom;
    final side = cellSide(cell);
    final style = (
      font: first == null ? 0 : _styles.font(visibleOn(cell.fill ?? _white, first.style), _nameOf(first)),
      fill: _styles.fill(cell.fill),
      border: _styles.border(cell),
      side: side == TextSide.centre ? 'center' : (side == TextSide.right ? 'right' : 'left'),
      height: (above - below).abs() < 4 ? 'center' : (above < below ? 'top' : 'bottom'),
      wrap: text.length > 1,
      indent: side == TextSide.left ? max(0, ((box.left - cell.area.left - 3) / 6.75).round()) : 0,
    );
    for (var r = top; r < bottom; r++) {
      for (var c = left; c < right; c++) {
        final place = cells.putIfAbsent(r, () => {});
        if (place.containsKey(c)) continue;
        place[c] = r == top && c == left && text.isNotEmpty
            ? _content(r, c, [for (final row in text) _joined(row)], style, behind: cell.fill ?? _white)
            : '<c r="${_letters(c)}${r + 1}" s="${_styles.cell(style, null)}"/>';
      }
    }
    if (bottom - top > 1 || right - left > 1) {
      merges.add('${_letters(left)}${top + 1}:${_letters(right - 1)}$bottom');
    }
  }

  static TextLine _joined(List<TextLine> row) => row.reduce(
    (a, b) => TextLine(
      [
        ...a.runs,
        TextRun([(text: ' ', left: a.box.right, right: b.box.left)], a.runs.last.style),
        ...b.runs,
      ],
      box: a.box.expandToInclude(b.box),
      start: a.start,
      baseline: a.baseline,
      invisible: a.invisible,
    ),
  );

  String _content(
    int row,
    int column,
    List<TextLine> lines,
    _CellLook look, {
    bool numbers = true,
    Color behind = _white,
  }) {
    final place = '${_letters(column)}${row + 1}';
    if (lines case [final line] when numbers) {
      if (readNumber(line.text) case (final value, final format)?) {
        return '<c r="$place" s="${_styles.cell(look, format)}"><v>$value</v></c>';
      }
    }
    final style = _styles.cell(look, null);
    final runs = [
      for (final (i, line) in lines.indexed)
        for (final (n, run) in line.runs.indexed) (run, i > 0 && n == 0 ? '\n${run.text}' : run.text),
    ];
    final plain = runs.every((run) => run.$1.style == runs.first.$1.style && _nameOf(run.$1) == _nameOf(runs.first.$1));
    final text = plain
        ? '<t xml:space="preserve">${xmlText(runs.map((run) => run.$2).join())}</t>'
        : [
            for (final (run, text) in runs)
              '<r><rPr>${_Styles.fontParts(visibleOn(behind, run.style), _nameOf(run), inText: true)}</rPr>'
                  '<t xml:space="preserve">${xmlText(text)}</t></r>',
          ].join();
    return '<c r="$place" s="$style" t="inlineStr"><is>$text</is></c>';
  }

  // Pictures

  void _drawing(int sheet, List<FlowBlock> graphics, List<double> columns, List<double> rows) {
    _withDrawing.add(sheet);
    final links = <String>[];
    final result = StringBuffer(
      '$xmlStart<xdr:wsDr xmlns:xdr="http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing" '
      'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="$_office">',
    );
    var id = 1;
    void anchor(Rect area, String content) {
      final column = min(_lastBefore(columns, area.left), max(columns.length - 2, 0));
      final row = min(_lastBefore(rows, area.top), max(rows.length - 2, 0));
      result.write(
        '<xdr:oneCellAnchor><xdr:from><xdr:col>$column</xdr:col><xdr:colOff>${emu(max(area.left - columns[column], 0))}'
        '</xdr:colOff><xdr:row>$row</xdr:row><xdr:rowOff>${emu(max(area.top - rows[row], 0))}</xdr:rowOff></xdr:from>'
        '<xdr:ext cx="${emu(area.width)}" cy="${emu(area.height)}"/>$content<xdr:clientData/></xdr:oneCellAnchor>',
      );
    }

    for (final block in graphics) {
      switch (block) {
        case PictureBlock(:final picture):
          final name = 'image${++_pictures}.${picture.jpeg ? 'jpg' : 'png'}';
          _package.addPicture('xl/media/$name', picture.bytes);
          links.add(name);
          id++;
          anchor(
            picture.area,
            '<xdr:pic><xdr:nvPicPr><xdr:cNvPr id="$id" name="Picture $id"/><xdr:cNvPicPr/></xdr:nvPicPr>'
            '<xdr:blipFill><a:blip r:embed="rId${links.length}"/><a:stretch><a:fillRect/></a:stretch></xdr:blipFill>'
            '<xdr:spPr>${shapePlace(picture.area)}<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></xdr:spPr></xdr:pic>',
          );
        case DrawingBlock(:final shapes):
          for (final shape in shapes) {
            id++;
            final area = shapeArea(shape);
            anchor(
              area,
              '<xdr:sp macro="" textlink=""><xdr:nvSpPr><xdr:cNvPr id="$id" name="Shape $id"/><xdr:cNvSpPr/></xdr:nvSpPr>'
              '<xdr:spPr>${shapeLook(shape, area)}</xdr:spPr></xdr:sp>',
            );
          }
        default:
          break;
      }
    }
    _package
      ..addText('xl/drawings/drawing$sheet.xml', '$result</xdr:wsDr>')
      ..addText(
        'xl/worksheets/_rels/sheet$sheet.xml.rels',
        '$xmlStart<Relationships xmlns="$_links">'
            '<Relationship Id="rId1" Type="$_office/drawing" Target="../drawings/drawing$sheet.xml"/></Relationships>',
      )
      ..addText(
        'xl/drawings/_rels/drawing$sheet.xml.rels',
        '$xmlStart<Relationships xmlns="$_links">${[for (final (i, name) in links.indexed) //
        '<Relationship Id="rId${i + 1}" Type="$_office/image" Target="../media/$name"/>'].join()}</Relationships>',
      );
  }

  /// Excel's number for a paper size.
  static String _paper(Size size) {
    const papers = {9: Size(595, 842), 1: Size(612, 792), 5: Size(612, 1008), 8: Size(842, 1191), 11: Size(420, 595)};
    for (final MapEntry(key: number, value: paper) in papers.entries) {
      if ((size.shortestSide - paper.width).abs() < 4 && (size.longestSide - paper.height).abs() < 4) {
        return ' paperSize="$number"';
      }
    }
    return '';
  }
}

final _number = RegExp(r'^([(-]?)(Rs\.? ?|LKR ?|[$€£₹] ?|රු\.? ?)?(-?)(\d{1,3}(?:,\d{3})+|\d+)(\.\d+)?( ?%)?(\)?)$');

/// The value and Excel format for text that is a number, so that Excel can count with it and still shows the same.
///
/// Null for anything that is not certainly one: dates, phone numbers and codes that start with a zero.
(String, String)? readNumber(String text) {
  final match = _number.firstMatch(text.trim().replaceAll('\u2212', '-'));
  if (match == null) return null;
  final [open, currency, sign, whole, part, percent, close] = [for (var i = 1; i <= 7; i++) match[i] ?? ''];
  final digits = whole.replaceAll(',', '');
  if ((open == '(') != (close == ')') || open == '-' && sign == '-') return null;
  if (digits.length > 1 && digits.startsWith('0') || digits.length + part.length > 15) return null;
  if (!whole.contains(',') && digits.length > 8) return null;
  final negative = open.isNotEmpty || sign.isNotEmpty;
  var value = '$digits$part';
  if (percent.isNotEmpty) {
    // Moved as text, because dividing would bring in tiny errors.
    final all = digits.padLeft(3, '0');
    value =
        '${all.substring(0, all.length - 2)}.${all.substring(all.length - 2)}${part.isEmpty ? '' : part.substring(1)}';
  }
  final places = part.isEmpty ? '' : '.${'0' * (part.length - 1)}';
  final money = currency.isEmpty ? '' : '"$currency"';
  final shown =
      '${whole.contains(',') ? '#,##0' : '0'}$places'
      '${percent.isEmpty ? '' : (percent.startsWith(' ') ? '" "%' : '%')}';
  final below = open == '(' ? '($money$shown)' : (sign == '-' ? '$money-$shown' : '-$money$shown');
  return (negative ? '-$value' : value, '$money$shown;$below');
}

typedef _CellLook = ({int font, int fill, int border, String side, String height, bool wrap, int indent});

/// Excel keeps each different look once, and cells name it by its number.
class _Styles {
  final _fonts = <String>['<sz val="12"/><name val="Calibri"/>'];
  final _fills = <String>['<patternFill patternType="none"/>', '<patternFill patternType="gray125"/>'];
  final _borders = <String>['<left/><right/><top/><bottom/><diagonal/>'];
  final _formats = <String>[];
  final _cells = <String>['<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'];

  static int _indexOf(List<String> all, String wanted) {
    final index = all.indexOf(wanted);
    if (index >= 0) return index;
    all.add(wanted);
    return all.length - 1;
  }

  int font(TextLook look, String name) => _indexOf(_fonts, fontParts(look, name));

  static String fontParts(TextLook look, String name, {bool inText = false}) =>
      '${look.bold ? '<b/>' : ''}${look.italic ? '<i/>' : ''}<sz val="${(look.size * 2).round() / 2}"/>'
      '<color rgb="FF${hex(look.colour)}"/><${inText ? 'rFont' : 'name'} val="${xmlText(name)}"/>';

  int fill(Color? colour) => colour == null
      ? 0
      : _indexOf(_fills, '<patternFill patternType="solid"><fgColor rgb="FF${hex(colour)}"/></patternFill>');

  int border(TableCell cell) {
    String side(String name, CellEdge? edge) {
      if (edge == null) return '<$name/>';
      final style = edge.width < 1.3 ? 'thin' : (edge.width < 2.3 ? 'medium' : 'thick');
      return '<$name style="$style"><color rgb="FF${hex(edge.colour)}"/></$name>';
    }

    return _indexOf(
      _borders,
      '${side('left', cell.left)}${side('right', cell.right)}${side('top', cell.top)}${side('bottom', cell.bottom)}<diagonal/>',
    );
  }

  int cell(_CellLook look, String? format) {
    // Numbers below 164 are Excel's own formats.
    final number = format == null ? 0 : 164 + _indexOf(_formats, format);
    return _indexOf(
      _cells,
      '<xf numFmtId="$number" fontId="${look.font}" fillId="${look.fill}" borderId="${look.border}" xfId="0" '
      'applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1">'
      '<alignment horizontal="${look.side}" vertical="${look.height}"${look.wrap ? ' wrapText="1"' : ''}'
      '${look.indent > 0 ? ' indent="${look.indent}"' : ''}/></xf>',
    );
  }

  String get xml {
    String list(String name, String item, List<String> all) =>
        '<$name count="${all.length}">${all.map((one) => '<$item>$one</$item>').join()}</$name>';
    final formats = [
      for (final (i, format) in _formats.indexed) '<numFmt numFmtId="${164 + i}" formatCode="${xmlText(format)}"/>',
    ];
    return '$xmlStart<styleSheet xmlns="${ExcelWriter._main}">'
        '${formats.isEmpty ? '' : '<numFmts count="${formats.length}">${formats.join()}</numFmts>'}'
        '${list('fonts', 'font', _fonts)}${list('fills', 'fill', _fills)}${list('borders', 'border', _borders)}'
        '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
        '<cellXfs count="${_cells.length}">${_cells.join()}</cellXfs>'
        '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>';
  }
}
