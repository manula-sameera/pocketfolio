import 'dart:math';
import 'dart:ui';

import '../engine/page_content.dart';
import 'page_tables.dart';

/// A page as a normal document: paragraphs, tables and pictures in reading order.
class PageFlow {
  const PageFlow(this.size, this.area, this.blocks);

  final Size size;

  /// Where the content stands. What is around it are the margins.
  final Rect area;
  final List<FlowBlock> blocks;
}

sealed class FlowBlock {
  const FlowBlock(this.area);

  final Rect area;
}

enum TextSide { left, centre, right, full }

class Paragraph extends FlowBlock {
  Paragraph(
    super.area,
    this.lines, {
    required this.side,
    this.level = 0,
    this.marker,
    this.indent = 0,
    this.step = 0,
    this.behind = _white,
    this.tabs = const [],
  });

  final List<TextLine> lines;
  final TextSide side;

  /// 1 to 3 for a heading, 0 for normal text.
  final int level;

  /// The sign or number of a list item, which is not in [lines].
  final TextLine? marker;

  /// From the left of the column.
  final double indent;

  /// From one line to the next, or 0 for a single line.
  final double step;

  /// Where the parts of a single line start that has wide gaps, each marked with a tab in the text. From the left of the
  /// page.
  final List<double> tabs;

  /// Pictures and drawings beside or over the text.
  final floats = <FlowBlock>[];

  /// What the text stands on, which is not always what it stood on in the PDF.
  final Color behind;

  /// The text of all lines as one, without the hyphens that only split a word.
  late final List<TextRun> runs = joinLines(lines, behind);
  late final String text = runs.map((run) => run.text).join();
}

class TableBlock extends FlowBlock {
  TableBlock(this.table) : super(table.area);

  final PageTable table;
}

class PictureBlock extends FlowBlock {
  PictureBlock(this.picture) : super(picture.area);

  final PictureGraphic picture;
}

/// Lines and shapes that belong together, such as a logo, a chart or a signature.
class DrawingBlock extends FlowBlock {
  const DrawingBlock(super.area, this.shapes);

  final List<ShapeGraphic> shapes;
}

/// Text side by side, as in a newspaper.
class ColumnsBlock extends FlowBlock {
  ColumnsBlock(super.area, this.columns);

  final List<({Rect area, List<FlowBlock> blocks})> columns;
}

/// [look], but black or white if it could not be seen on [behind], such as white text whose dark picture is left out.
TextLook visibleOn(Color behind, TextLook look) {
  final light = behind.computeLuminance();
  if ((look.colour.computeLuminance() - light).abs() > 0.15) return look;
  return changedLook(look, colour: light > 0.4 ? const Color(0xFF000000) : _white);
}

const _white = Color(0xFFFFFFFF);

/// Joins lines into running text. The places of the letters lose their meaning.
List<TextRun> joinLines(List<TextLine> lines, Color behind) {
  final runs = <TextRun>[];
  for (final line in lines) {
    if (runs.isNotEmpty) {
      final last = runs.last.letters;
      final end = last.last;
      if (end.text == '\u00AD') {
        last.removeLast();
      } else if (end.text != '-' && end.text != ' ' && !end.text.endsWith('\u200D')) {
        last.add((text: ' ', left: end.right, right: end.right));
      }
    }
    for (final run in line.runs) {
      final style = visibleOn(behind, run.style);
      if (runs.isNotEmpty && runs.last.style == style) {
        runs.last.letters.addAll(run.letters);
      } else {
        runs.add(TextRun([...run.letters], style));
      }
    }
  }
  return runs;
}

PageFlow findFlow(PageContent page) {
  final used = <PageGraphic>{};
  final tables = findTables(page, used: used);
  final inTables = {
    for (final table in tables)
      for (final cell in table.cells) ...cell.lines,
  };
  final items = <FlowBlock>[
    for (final table in tables) TableBlock(table),
    ...looseGraphics(page, used),
    for (final line in _withMarkers([
      for (final line in page.lines)
        if (!inTables.contains(line)) line,
    ]))
      _LineItem(line.$1, line.$2),
  ];
  if (items.isEmpty) return PageFlow(page.size, Offset.zero & page.size, const []);
  final area = _around(items);
  return PageFlow(page.size, area, _arrange(items, area, _bodySize(page.lines)));
}

/// The pictures and drawings of [page] that can stand with its text, without the shapes in [used].
List<FlowBlock> looseGraphics(PageContent page, Set<PageGraphic> used) {
  // The picture of a scanned page is not needed once its text was read.
  if (page.isScan) return const [];
  return [
    for (final picture in page.graphics.whereType<PictureGraphic>())
      if (page.lines.isEmpty || picture.hasText || !_isBackground(picture, page)) PictureBlock(picture),
    ..._drawings(page, used),
  ];
}

/// Text cannot flow over a picture that lies behind it.
bool _isBackground(PictureGraphic picture, PageContent page) {
  final share = picture.area.width * picture.area.height / (page.size.width * page.size.height);
  return share > 0.6 || page.lines.where((line) => picture.area.contains(line.box.center)).length > 3;
}

/// The shapes that are not part of a table, in groups that touch.
List<DrawingBlock> _drawings(PageContent page, Set<PageGraphic> used) {
  final groups = <(Rect, List<ShapeGraphic>)>[];
  for (final shape in page.graphics.whereType<ShapeGraphic>()) {
    if (used.contains(shape)) continue;
    final area = shape.area.inflate(max(shape.lineWidth / 2, 0.25));
    if (area.width > page.size.width * 0.9 && area.height > page.size.height * 0.6) continue;
    // Lines under or through words, and backgrounds behind them, would only be in the way.
    if (page.lines.any(
      (line) => area.height < 2
          ? (area.center.dy - line.baseline).abs() < line.size * 0.4 &&
                area.left < line.box.right &&
                area.right > line.box.left
          : shape.fill != null && area.contains(line.box.center),
    )) {
      continue;
    }
    var around = area;
    final together = <ShapeGraphic>[];
    groups.removeWhere((group) {
      final touches = group.$1.inflate(4).overlaps(area);
      if (touches) {
        around = around.expandToInclude(group.$1);
        together.addAll(group.$2);
      }
      return touches;
    });
    groups.add((around, together..add(shape)));
  }
  return [for (final (area, shapes) in groups) DrawingBlock(area, shapes)];
}

/// A line that has not been put into a paragraph yet.
class _LineItem extends FlowBlock {
  _LineItem(this.line, this.marker, {this.tabs = const []})
    : super(marker == null ? line.box : line.box.expandToInclude(marker.box));

  final TextLine line;
  final TextLine? marker;
  final List<double> tabs;

  /// This line and the one to its right as one, with a tab between them.
  _LineItem joinedWith(_LineItem next) {
    final from = line.runs.last, to = next.marker ?? next.line;
    TextRun gap(double left, double right) => TextRun([(text: '\t', left: left, right: right)], from.style);
    return _LineItem(
      TextLine(
        [
          ...line.runs,
          gap(from.right, to.box.left),
          if (next.marker case final marker?) ...[...marker.runs, gap(marker.box.right, next.line.box.left)],
          ...next.line.runs,
        ],
        box: line.box.expandToInclude(next.area),
        start: line.start,
        baseline: line.baseline,
        invisible: line.invisible,
      ),
      marker,
      tabs: [...tabs, to.box.left, if (next.marker != null) next.line.box.left],
    );
  }
}

Rect _around(List<FlowBlock> items) => items.map((item) => item.area).reduce((a, b) => a.expandToInclude(b));

/// The size that most letters have.
double _bodySize(List<TextLine> lines) {
  final counts = <double, int>{};
  for (final line in lines) {
    for (final run in line.runs) {
      final size = (run.style.size * 2).round() / 2;
      counts[size] = (counts[size] ?? 0) + run.letters.length;
    }
  }
  if (counts.isEmpty) return 11;
  return counts.entries.reduce((a, b) => b.value > a.value ? b : a).key;
}

// Lists

final _marker = RegExp(r'^([•▪◦‣●○■□–-]|\(?(\d{1,3}|[a-zA-Z]|[ivx]{1,4})[.)])$');
final _markerStart = RegExp(r'^([•▪◦‣●○■□]|\(?(\d{1,2}|[a-z])[.)])\s+(?=\S)');

/// Joins the sign or number of a list item, which often stands alone, with the text to its right.
List<(TextLine, TextLine?)> _withMarkers(List<TextLine> lines) {
  final result = <(TextLine, TextLine?)>[];
  final left = [...lines];
  while (left.isNotEmpty) {
    final line = left.removeAt(0);
    if (_marker.hasMatch(line.text.trim())) {
      final text = left
          .where(
            (other) =>
                (other.baseline - line.baseline).abs() < line.size * 0.3 &&
                other.box.left > line.box.left &&
                other.box.left - line.box.right < line.size * 4,
          )
          .fold<TextLine?>(null, (best, other) => best == null || other.box.left < best.box.left ? other : best);
      if (text != null) {
        left.remove(text);
        result.add((text, line));
        continue;
      }
    }
    result.add(_splitMarker(line) ?? (line, null));
  }
  return result;
}

(TextLine, TextLine?)? _splitMarker(TextLine line) {
  final match = _markerStart.firstMatch(line.text);
  if (match == null) return null;
  // Counted in characters, because a letter can hold several.
  var count = 0;
  final before = <TextRun>[], after = <TextRun>[];
  for (final run in line.runs) {
    final first = <Letter>[], rest = <Letter>[];
    for (final letter in run.letters) {
      (count < match.end ? first : rest).add(letter);
      count += letter.text.length;
    }
    while (first.isNotEmpty && first.last.text.trim().isEmpty) {
      first.removeLast();
    }
    if (first.isNotEmpty) before.add(TextRun(first, run.style));
    if (rest.isNotEmpty) after.add(TextRun(rest, run.style));
  }
  if (before.isEmpty || after.isEmpty) return null;
  TextLine part(List<TextRun> runs) => TextLine(
    runs,
    box: Rect.fromLTRB(runs.first.left, line.box.top, runs.last.right, line.box.bottom),
    start: runs.first.left,
    baseline: line.baseline,
    invisible: line.invisible,
  );
  return (part(after), part(before));
}

// Columns

List<FlowBlock> _arrange(List<FlowBlock> items, Rect area, double body) {
  final gutter = _gutter(items);
  if (gutter == null) {
    // Columns can also start below a part that is as wide as the page, or end above one.
    if (_bands(items) case (final above, final below)?) {
      return [..._arrange(above, area, body), ..._arrange(below, area, body)];
    }
    return _paragraphs(items, area, body);
  }

  // Whatever crosses the gutter, such as a heading, stands above, between or below the columns.
  final crossing = items.where((item) => item.area.left < gutter && item.area.right > gutter).toList()
    ..sort((a, b) => a.area.top.compareTo(b.area.top));
  final others = [
    for (final item in items)
      if (!crossing.contains(item)) item,
  ];
  final result = <FlowBlock>[];
  void columns(List<FlowBlock> band) {
    if (band.isEmpty) return;
    final left = [
      for (final item in band)
        if (item.area.right <= gutter) item,
    ];
    final right = [
      for (final item in band)
        if (item.area.right > gutter) item,
    ];
    if (left.isEmpty || right.isEmpty || band.length < 4) {
      result.addAll(_paragraphs(band, area, body));
      return;
    }
    List<({Rect area, List<FlowBlock> blocks})> split(List<FlowBlock> side) {
      final area = _around(side);
      final blocks = _arrange(side, area, body);
      return blocks.length == 1 && blocks.single is ColumnsBlock
          ? (blocks.single as ColumnsBlock).columns
          : [(area: area, blocks: blocks)];
    }

    result.add(ColumnsBlock(_around(band), [...split(left), ...split(right)]));
  }

  var waiting = <FlowBlock>[];
  for (final item in crossing) {
    final above = [
      for (final other in others)
        if (other.area.center.dy < item.area.center.dy) other,
    ];
    if (above.isNotEmpty) {
      result.addAll(_paragraphs(waiting, area, body));
      waiting = [];
      columns(above);
      others.removeWhere(above.contains);
    }
    waiting.add(item);
  }
  result.addAll(_paragraphs(waiting, area, body));
  columns(others);
  return result;
}

/// The items above and below a clear gap, if there are columns on one side of it only.
(List<FlowBlock>, List<FlowBlock>)? _bands(List<FlowBlock> items) {
  if (items.length < 12) return null;
  final sorted = [...items]..sort((a, b) => a.area.top.compareTo(b.area.top));
  var bottom = sorted.first.area.bottom;
  for (var i = 1; i < sorted.length; i++) {
    if (sorted[i].area.top > bottom + 6) {
      final above = sorted.sublist(0, i), below = sorted.sublist(i);
      if (_gutter(above) != null || _gutter(below) != null) return (above, below);
    }
    bottom = max(bottom, sorted[i].area.bottom);
  }
  return null;
}

/// The middle of a gap that runs down between two columns, or null if there is none.
double? _gutter(List<FlowBlock> items) {
  if (items.length < 8) return null;
  double? best;
  var most = 0;
  final edges = {for (final item in items) item.area.left.roundToDouble()}.toList()..sort();
  for (final edge in edges) {
    final left = items.where((item) => item.area.right <= edge - 6).toList();
    final right = items.where((item) => item.area.left >= edge - 1).toList();
    if (left.length < 4 || right.length < 4) continue;
    final crossing = items.length - left.length - right.length;
    final a = _around(left), b = _around(right);
    final together = min(a.bottom, b.bottom) - max(a.top, b.top);
    // Both columns must be there for most of their height, and hold more than short labels.
    if (together < min(a.height, b.height) * 0.6 || crossing > min(left.length, right.length)) continue;
    if (a.width < 90 || b.width < 90) continue;
    final score = min(left.length, right.length) - crossing;
    if (score > most) {
      most = score;
      best = (a.right + b.left) / 2 > edge - 1 ? edge - 1 : max(a.right, edge - 40) / 2 + edge / 2;
    }
  }
  return best;
}

// Paragraphs

List<FlowBlock> _paragraphs(List<FlowBlock> items, Rect area, double body) {
  // What stands side by side is read from left to right.
  final sorted = [...items]..sort((a, b) => a.area.top.compareTo(b.area.top));
  for (var i = 1; i < sorted.length; i++) {
    for (var n = i; n > 0; n--) {
      final a = sorted[n - 1], b = sorted[n];
      final shared = min(a.area.bottom, b.area.bottom) - max(a.area.top, b.area.top);
      if (shared < min(a.area.height, b.area.height) * 0.5 || a.area.left < b.area.right - 1) break;
      sorted[n - 1] = b;
      sorted[n] = a;
    }
  }
  final result = <FlowBlock>[];
  final open = <_LineItem>[];
  void finish() {
    if (open.isNotEmpty) result.add(_paragraph(open, area, body));
    open.clear();
  }

  final floats = {
    for (final item in sorted)
      if ((item is PictureBlock && !item.picture.hasText || item is DrawingBlock) &&
          sorted.any((line) => line is _LineItem && _isBeside(item, line)))
        item
      // A small picture in the margin, beside a wide one. It needs some text on the page to be anchored to.
      else if (item is PictureBlock &&
          sorted.any((other) => other is _LineItem) &&
          sorted.any((other) => other.area.width > item.area.width * 3 && _isBeside(item, other)))
        item,
  };
  sorted.removeWhere(floats.contains);
  for (var i = 1; i < sorted.length; i++) {
    if ((sorted[i - 1], sorted[i]) case (final _LineItem a, final _LineItem b)
        when (a.line.baseline - b.line.baseline).abs() < a.line.size * 0.3 && b.area.left > a.area.right) {
      sorted[i - 1] = a.joinedWith(b);
      sorted.removeAt(i--);
    }
  }
  for (final item in sorted) {
    if (item is! _LineItem) {
      finish();
      result.add(item);
      continue;
    }
    if (open.isNotEmpty && !_continues(open, item, area, _rightEdge(sorted, item, area))) finish();
    open.add(item);
  }
  finish();
  double distance(FlowBlock float, Paragraph paragraph) =>
      max(paragraph.area.top - float.area.top, float.area.top - paragraph.area.bottom);
  for (final float in floats) {
    result.whereType<Paragraph>().reduce((a, b) => distance(float, b) < distance(float, a) ? b : a).floats.add(float);
  }
  return result;
}

/// Diagrams: groups of drawn shapes and pictures with short labels among them, and pictures that lie on others. In a flowing document the labels would
/// drift away from the shapes, so each diagram should be one picture.
List<Rect> findFigures(PageContent page) {
  if (page.isScan) return const [];
  // A page without readable text has nothing to edit, so it only has to look right.
  if (page.lines.isEmpty && page.graphics.length > 1) {
    final all = page.graphics.map((graphic) => graphic.area).reduce((a, b) => a.expandToInclude(b));
    return [all.inflate(1).intersect(Offset.zero & page.size)];
  }
  final used = <PageGraphic>{};
  findTables(page, used: used);
  final groups = <(Rect, int, bool)>[];
  for (final graphic in page.graphics) {
    if (used.contains(graphic) || graphic is PictureGraphic && _isBackground(graphic, page)) continue;
    final area = graphic.area.inflate(0.25);
    final isLine = area.shortestSide < 2;
    // Long lines separate parts of the page.
    if (isLine && area.longestSide > 150 || area.width * area.height > page.size.width * page.size.height * 0.5) {
      continue;
    }
    var around = area, count = isLine || graphic is ShapeGraphic && graphic.isBox ? 0 : 1, stacked = false;
    // Joining makes the group larger, so it can reach groups that it did not reach before.
    for (var before = -1; before != groups.length;) {
      before = groups.length;
      groups.removeWhere((group) {
        final touches = group.$1.inflate(6).overlaps(around);
        if (touches) {
          around = around.expandToInclude(group.$1);
          count += group.$2;
          final shared = group.$1.intersect(area);
          stacked = stacked || group.$3 || graphic is PictureGraphic && shared.width > 4 && shared.height > 4;
        }
        return touches;
      });
    }
    groups.add((around, count, stacked));
  }
  return [
    for (final (area, count, stacked) in groups)
      if ((count >= 3 || stacked) && area.width * area.height < page.size.width * page.size.height * 0.6)
        if ([
              for (final line in page.lines)
                if (area.contains(line.box.center)) line,
            ]
            case final labels
            when (stacked || labels.isNotEmpty) &&
                labels.fold(0, (sum, line) => sum + line.text.length) <= labels.length * 25)
          labels.fold(area, (all, line) => all.expandToInclude(line.box)).inflate(1).intersect(Offset.zero & page.size),
  ];
}

/// Whether more than the edge of [item] is at the height of [line].
bool _isBeside(FlowBlock item, FlowBlock line) {
  final shared = min(item.area.bottom, line.area.bottom) - max(item.area.top, line.area.top);
  return shared > min(item.area.height, line.area.height) * 0.4;
}

/// Where lines like [item] end. That is less than the width of the page if the text around them is narrower.
double _rightEdge(List<FlowBlock> all, _LineItem item, Rect area) {
  final at = all.indexOf(item);
  var right = item.line.box.right;
  for (final direction in const [-1, 1]) {
    var last = item.line;
    for (var i = at + direction; i >= 0 && i < all.length; i += direction) {
      final next = all[i];
      if (next is! _LineItem) break;
      final line = next.line;
      if ((line.size - last.size).abs() > 0.6 ||
          (line.baseline - last.baseline).abs() > last.size * 1.9 ||
          (line.box.left - last.box.left).abs() > last.size * 3.5) {
        break;
      }
      right = max(right, line.box.right);
      last = line;
    }
  }
  return right - area.left < area.width * 0.6 ? max(right, area.right) : right;
}

bool _continues(List<_LineItem> open, _LineItem next, Rect area, double right) {
  final last = open.last.line, line = next.line;
  final size = last.size;
  if (next.marker != null || next.tabs.isNotEmpty || open.last.tabs.isNotEmpty) return false;
  if ((line.size - size).abs() > 0.6) return false;
  final step = line.baseline - last.baseline;
  if (step < size * 0.8 || step > size * 1.9) return false;
  if (open.length > 1 && (step - (last.baseline - open[open.length - 2].line.baseline)).abs() > size * 0.25) {
    return false;
  }
  // Bold lines are often small headings.
  if (line.runs.first.style.bold != last.runs.last.style.bold && last.box.right < right - size * 4) return false;
  final centred = (last.box.center.dx - line.box.center.dx).abs() < 2;
  if (!centred && (line.box.left - open.last.line.box.left).abs() > size * 3.5) return false;
  // The first word of this line would have fitted in the last one, so a new paragraph was started on purpose.
  final first = line.text.split(' ').first.length;
  final word = line.box.width / max(line.text.length, 1) * (first + 1);
  if (last.box.right + word < right - size * 1.5) return centred && last.box.left > area.left + size * 2;
  return true;
}

Paragraph _paragraph(List<_LineItem> open, Rect area, double body) {
  final lines = [for (final item in open) item.line];
  final marker = open.first.marker;
  final size = lines.map((line) => line.size).reduce(max);
  final box = open.map((item) => item.area).reduce((a, b) => a.expandToInclude(b));
  return Paragraph(
    box,
    lines,
    marker: marker,
    tabs: open.first.tabs,
    side: marker != null || open.first.tabs.isNotEmpty ? TextSide.left : sideOf(lines, area),
    level: marker != null || lines.length > 2 || size < body * 1.15
        ? 0
        : (size >= body * 1.8 ? 1 : (size >= body * 1.35 ? 2 : 3)),
    indent: max(0, (lines.length > 1 ? lines[1] : lines.first).box.left - area.left),
    step: lines.length < 2 ? 0 : (lines.last.baseline - lines.first.baseline) / (lines.length - 1),
  );
}

/// The paragraphs in [cell].
List<Paragraph> cellParagraphs(TableCell cell) {
  if (cell.lines.isEmpty) return const [];
  final items = [
    for (final row in cell.rowsOfText)
      for (final line in row) _LineItem(line, null),
  ];
  final area = _around(items);
  final side = cellSide(cell);
  return [
    for (final paragraph in _paragraphs(items, area, double.infinity).cast<Paragraph>())
      Paragraph(paragraph.area, paragraph.lines, side: side, step: paragraph.step, behind: cell.fill ?? _white),
  ];
}

/// Where the text in [cell] is aligned to, going by the room on both sides of it.
TextSide cellSide(TableCell cell) {
  if (cell.lines.isEmpty) return TextSide.left;
  final box = cell.lines.map((line) => line.box).reduce((a, b) => a.expandToInclude(b));
  final left = box.left - cell.area.left, right = cell.area.right - box.right;
  if (left < 7 && !(right < left && right < 3)) return TextSide.left;
  if ((left - right).abs() < 5) return TextSide.centre;
  return right < left * 0.5 && right < 12 ? TextSide.right : TextSide.left;
}

/// Where the lines are aligned to in [area].
TextSide sideOf(List<TextLine> lines, Rect area) {
  bool all(bool Function(TextLine line) test) => lines.every(test);
  final near = max(lines.first.size * 0.25, 2.0);
  final left = lines.map((line) => line.box.left).reduce(min), right = lines.map((line) => line.box.right).reduce(max);
  final evenLeft = all((line) => line.box.left - left < near);
  if (lines.length > 2 &&
      lines.skip(1).every((line) => line.box.left - left < near) &&
      lines.take(lines.length - 1).every((line) => right - line.box.right < 1)) {
    return TextSide.full;
  }
  if (evenLeft && left - area.left < near) return TextSide.left;
  if (all((line) => ((line.box.left - area.left) - (area.right - line.box.right)).abs() < near * 2)) {
    return TextSide.centre;
  }
  if (all((line) => area.right - line.box.right < near)) return TextSide.right;
  return TextSide.left;
}
