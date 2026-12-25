import 'dart:math';
import 'dart:ui';

import '../engine/page_content.dart';

/// A table on a page, as rows and columns with their places in points.
class PageTable {
  PageTable({required this.columns, required this.rows, required this.cells});

  /// The edges of the columns and rows: one more than there are of them.
  final List<double> columns, rows;
  final List<TableCell> cells;

  late final Rect area = Rect.fromLTRB(columns.first, rows.first, columns.last, rows.last);
}

typedef CellEdge = ({Color colour, double width});

class TableCell {
  TableCell({
    required this.row,
    required this.column,
    required this.rowSpan,
    required this.columnSpan,
    required this.area,
    this.fill,
    this.left,
    this.top,
    this.right,
    this.bottom,
  });

  final int row, column, rowSpan, columnSpan;
  final Rect area;
  final Color? fill;
  final CellEdge? left, top, right, bottom;
  final lines = <TextLine>[];

  /// The lines from top to bottom, with those next to each other in one row.
  List<List<TextLine>> get rowsOfText => rowsOf(lines);
}

/// Groups lines that stand next to each other.
List<List<TextLine>> rowsOf(List<TextLine> lines) {
  final sorted = [...lines]..sort((a, b) => a.baseline.compareTo(b.baseline));
  final rows = <List<TextLine>>[];
  for (final line in sorted) {
    final last = rows.lastOrNull?.first;
    if (last != null && (line.baseline - last.baseline).abs() < min(line.size, last.size) * 0.4) {
      rows.last.add(line);
    } else {
      rows.add([line]);
    }
  }
  for (final row in rows) {
    row.sort((a, b) => a.box.left.compareTo(b.box.left));
  }
  return rows;
}

/// Finds the tables of [page]: first those with drawn lines or backgrounds, then those that only line up their text.
///
/// The shapes that make up a table are added to [used].
List<PageTable> findTables(PageContent page, {Set<PageGraphic>? used}) {
  final tables = _ruledTables(page, used ?? {});
  final free = <TextLine>[];
  tables.sort((a, b) => (a.area.width * a.area.height).compareTo(b.area.width * b.area.height));
  for (final line in page.lines) {
    final cell = _cellAt(tables, line);
    cell == null ? free.add(line) : cell.lines.add(line);
  }
  return [...tables.where((table) => table.cells.any((cell) => cell.lines.isNotEmpty)), ..._alignedTables(free, page)]
    ..sort((a, b) => a.area.top.compareTo(b.area.top));
}

TableCell? _cellAt(List<PageTable> tables, TextLine line) {
  final at = Offset(line.box.center.dx, line.baseline - line.size * 0.3);
  for (final table in tables) {
    if (!table.area.contains(at)) continue;
    for (final cell in table.cells) {
      if (cell.area.contains(at)) return cell;
    }
  }
  return null;
}

// Tables with lines

/// Part of a drawn line, or the edge of a filled box, which has no [look]. [at] is across it, [from] and [to] along it.
class _Edge {
  _Edge(this.at, this.from, this.to, this.look, this.source);

  final double at, from, to;
  final CellEdge? look;
  final PageGraphic source;

  bool covers(double place, double from, double to) =>
      (at - place).abs() < _near && this.from <= from + _near && this.to >= to - _near;
}

const _near = 2.5;

List<PageTable> _ruledTables(PageContent page, Set<PageGraphic> used) {
  final across = <_Edge>[], down = <_Edge>[];
  final fills = <ShapeGraphic>[];
  for (final shape in page.graphics.whereType<ShapeGraphic>()) {
    final area = shape.area;
    // A background of the whole page is not part of a table.
    if (area.width > page.size.width * 0.97 && area.height > page.size.height * 0.9) continue;
    void box(Rect box, CellEdge? look) {
      across
        ..add(_Edge(box.top, box.left, box.right, look, shape))
        ..add(_Edge(box.bottom, box.left, box.right, look, shape));
      down
        ..add(_Edge(box.left, box.top, box.bottom, look, shape))
        ..add(_Edge(box.right, box.top, box.bottom, look, shape));
    }

    if (shape.fill case final fill? when shape.stroke == null) {
      if (shape.borderWidth case final width?) {
        box(area.deflate(width / 2), (colour: fill, width: width));
        continue;
      }
      // Many programs draw a line as a thin filled box.
      if (area.height < 3 && area.width > area.height) {
        across.add(_Edge(area.center.dy, area.left, area.right, (colour: fill, width: area.height), shape));
      } else if (area.width < 3) {
        down.add(_Edge(area.center.dx, area.top, area.bottom, (colour: fill, width: area.width), shape));
      } else if (shape.isBox) {
        fills.add(shape);
        box(area, null);
      }
      continue;
    }
    final stroke = shape.stroke;
    if (stroke == null) continue;
    final look = (colour: stroke, width: shape.lineWidth);
    if (shape.isBox) {
      if (shape.fill != null) fills.add(shape);
      box(area, look);
      continue;
    }
    // One shape can hold many lines.
    if (shape.steps.any((step) => step.kind == StepKind.curve)) continue;
    Offset? last;
    for (final step in shape.steps) {
      final at = step.points.lastOrNull;
      if (step.kind == StepKind.line && last != null && at != null) {
        if ((at.dy - last.dy).abs() < 0.5) {
          across.add(_Edge(at.dy, min(at.dx, last.dx), max(at.dx, last.dx), look, shape));
        } else if ((at.dx - last.dx).abs() < 0.5) {
          down.add(_Edge(at.dx, min(at.dy, last.dy), max(at.dy, last.dy), look, shape));
        }
      }
      last = at ?? last;
    }
  }

  final tables = <PageTable>[];
  for (final group in _groups(across, down)) {
    final columns = _places(group.down.map((edge) => edge.at)), rows = _places(group.across.map((edge) => edge.at));
    if (columns.length < 2 || rows.length < 2 || columns.length * rows.length > 20000) continue;
    final table = _grid(columns, rows, group.across, group.down, fills);
    if (table.cells.length < 2 && !_isFrame(table.area, page)) continue;
    tables.add(table);
    used.addAll([...group.across, ...group.down].map((edge) => edge.source));
  }
  return tables;
}

/// Whether [box] frames whole lines of text, unlike a highlighted word or the border of a page.
bool _isFrame(Rect box, PageContent page) {
  if (box.height > page.size.height * 0.6) return false;
  final inside = [
    for (final line in page.lines)
      if (box.inflate(1).contains(line.box.center)) line,
  ];
  return inside.isNotEmpty &&
      inside.every((line) => box.left <= line.box.left + 1 && box.right >= line.box.right - 1) &&
      !page.lines.any(
        (line) =>
            !inside.contains(line) &&
            inside.any((other) => (other.baseline - line.baseline).abs() < 1) &&
            line.box.left < box.right + line.size &&
            line.box.right > box.left - line.size,
      );
}

/// Edges that touch each other, directly or through others.
List<({List<_Edge> across, List<_Edge> down})> _groups(List<_Edge> across, List<_Edge> down) {
  final parent = List.generate(across.length + down.length, (i) => i);
  int root(int i) {
    while (parent[i] != i) {
      i = parent[i] = parent[parent[i]];
    }
    return i;
  }

  for (final (i, flat) in across.indexed) {
    for (final (n, upright) in down.indexed) {
      if (upright.at > flat.from - _near &&
          upright.at < flat.to + _near &&
          flat.at > upright.from - _near &&
          flat.at < upright.to + _near) {
        parent[root(i)] = root(across.length + n);
      }
    }
  }
  final groups = <int, ({List<_Edge> across, List<_Edge> down})>{};
  for (final (i, edge) in across.indexed) {
    groups.putIfAbsent(root(i), () => (across: [], down: [])).across.add(edge);
  }
  for (final (i, edge) in down.indexed) {
    groups.putIfAbsent(root(across.length + i), () => (across: [], down: [])).down.add(edge);
  }
  return groups.values.toList();
}

/// Sorted places, with those that are nearly the same as one.
List<double> _places(Iterable<double> all) {
  final sorted = all.toList()..sort();
  final result = <List<double>>[];
  for (final place in sorted) {
    if (result.isNotEmpty && place - result.last.first < _near) {
      result.last.add(place);
    } else {
      result.add([place]);
    }
  }
  return [for (final near in result) near.reduce((a, b) => a + b) / near.length];
}

PageTable _grid(
  List<double> columns,
  List<double> rows,
  List<_Edge> across,
  List<_Edge> down,
  List<ShapeGraphic> fills,
) {
  final wide = columns.length - 1, high = rows.length - 1;

  /// The edge at [place] that runs along the whole of [from] to [to], the drawn one first. Null if there is a gap.
  _Edge? edge(List<_Edge> edges, double place, double from, double to) {
    _Edge? found;
    for (final edge in edges) {
      if (edge.covers(place, from, to) && (found == null || edge.look != null)) found = edge;
    }
    return found;
  }

  final walls = [
    for (final x in columns) [for (var r = 0; r < high; r++) edge(down, x, rows[r], rows[r + 1])],
  ];
  final floors = [
    for (final y in rows) [for (var c = 0; c < wide; c++) edge(across, y, columns[c], columns[c + 1])],
  ];
  final taken = List.generate(high, (_) => List.filled(wide, false));
  final cells = <TableCell>[];
  for (var r = 0; r < high; r++) {
    for (var c = 0; c < wide; c++) {
      if (taken[r][c]) continue;
      var right = c + 1;
      while (right < wide && walls[right][r] == null && !taken[r][right]) {
        right++;
      }
      var bottom = r + 1;
      while (bottom < high &&
          [for (var i = c; i < right; i++) i].every((i) => floors[bottom][i] == null && !taken[bottom][i]) &&
          [for (var i = c + 1; i < right; i++) i].every((i) => walls[i][bottom] == null)) {
        bottom++;
      }
      for (var y = r; y < bottom; y++) {
        taken[y].fillRange(c, right, true);
      }
      final area = Rect.fromLTRB(columns[c], rows[r], columns[right], rows[bottom]);
      Color? fill;
      for (final shape in fills) {
        if (shape.area.contains(area.center)) fill = shape.fill;
      }
      cells.add(
        TableCell(
          row: r,
          column: c,
          rowSpan: bottom - r,
          columnSpan: right - c,
          area: area,
          fill: fill,
          left: walls[c][r]?.look,
          right: walls[right][r]?.look,
          top: floors[r][c]?.look,
          bottom: floors[bottom][c]?.look,
        ),
      );
    }
  }
  return PageTable(columns: columns, rows: rows, cells: cells);
}

// Tables without lines

/// Rows of text whose parts stand below each other in at least two columns.
List<PageTable> _alignedTables(List<TextLine> lines, PageContent page) {
  final rows = rowsOf(lines);
  final tables = <PageTable>[];
  var from = 0;
  while (from < rows.length) {
    var to = from;
    final columns = <Rect>[];
    while (to < rows.length && rows[to].length >= 2) {
      final row = rows[to];
      if (to > from) {
        final step = row.first.baseline - rows[to - 1].first.baseline;
        if (step > row.first.size * 3.5) break;
      }
      final next = _joinColumns(columns, row);
      if (next == null) break;
      columns
        ..clear()
        ..addAll(next);
      to++;
    }
    final found = rows.sublist(from, to);
    if (found.length >= 3 && columns.length >= 2 && !_isProse(found, page)) {
      tables.add(_textTable(found, columns));
      for (final row in found) {
        row.forEach(lines.remove);
      }
      from = to;
    } else {
      from = max(to, from + 1);
    }
  }
  return tables;
}

/// Adds the parts of [row] to the columns they stand in. Null if a part would touch two columns.
List<Rect>? _joinColumns(List<Rect> columns, List<TextLine> row) {
  final result = [...columns];
  for (final line in row) {
    final box = line.box;
    final touched = [
      for (final column in result)
        if (box.left < column.right + 4 && box.right > column.left - 4) column,
    ];
    if (touched.length > 1) return null;
    if (touched case [final column]) {
      result[result.indexOf(column)] = column.expandToInclude(box);
    } else {
      result.add(box);
    }
  }
  return result..sort((a, b) => a.left.compareTo(b.left));
}

/// Columns of a newspaper line up too, but they hold sentences that fill the width.
bool _isProse(List<List<TextLine>> rows, PageContent page) {
  final parts = rows.expand((row) => row).toList();
  final words = parts.map((line) => ' '.allMatches(line.text).length + 1).reduce((a, b) => a + b) / parts.length;
  final perRow = parts.length / rows.length;
  return words > 4 && perRow < 3.5 || words > 7;
}

PageTable _textTable(List<List<TextLine>> found, List<Rect> columns) {
  final edges = [
    columns.first.left - 2,
    for (var i = 1; i < columns.length; i++) (columns[i - 1].right + columns[i].left) / 2,
    columns.last.right + 2,
  ];
  double topOf(List<TextLine> row) => row.map((line) => line.box.top).reduce(min);
  double bottomOf(List<TextLine> row) => row.map((line) => line.box.bottom).reduce(max);
  final rows = [
    topOf(found.first),
    for (var i = 1; i < found.length; i++) (bottomOf(found[i - 1]) + topOf(found[i])) / 2,
    bottomOf(found.last),
  ];
  return PageTable(
    columns: edges,
    rows: rows,
    cells: [
      for (var r = 0; r < found.length; r++)
        for (var c = 0; c < columns.length; c++)
          TableCell(
              row: r,
              column: c,
              rowSpan: 1,
              columnSpan: 1,
              area: Rect.fromLTRB(edges[c], rows[r], edges[c + 1], rows[r + 1]),
            )
            ..lines.addAll(
              found[r].where((line) => line.box.center.dx >= edges[c] && line.box.center.dx < edges[c + 1]),
            ),
    ],
  );
}
