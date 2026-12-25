import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../engine/page_content.dart';
import 'html.dart';
import 'office_package.dart';
import 'page_flow.dart';
import 'page_tables.dart';

/// Writes Markdown: a single text file, or a zip file with the pictures beside it if there are any.
class MarkdownWriter {
  /// [path] has no ending yet. [name] is the name of the text file inside a zip.
  MarkdownWriter(this._path, this._name);

  final String _path, _name;
  final _text = StringBuffer();
  OfficePackage? _zip;
  var _pictures = 0;

  void addPage(PageContent page) => _blocks(findFlow(page).blocks);

  /// Returns the file that was written.
  Future<File> close() async {
    final text = '${_text.toString().trim()}\n';
    final zip = _zip;
    if (zip == null) return File('$_path.md').writeAsString(text);
    zip.addText('$_name.md', text);
    await zip.close();
    return File('$_path.zip');
  }

  void _blocks(List<FlowBlock> blocks) {
    var inList = false;
    for (final block in blocks) {
      if (block is Paragraph && block.marker != null) {
        final number = RegExp(r'^\(?(\d+)[.)]$').firstMatch(block.marker!.text.trim())?[1];
        _text.write('${number == null ? '-' : '$number.'} ${_runs(block.runs)}\n');
        inList = true;
        if (block.floats.isNotEmpty) _text.write('\n');
        block.floats.forEach(_graphic);
        continue;
      }
      if (inList) _text.write('\n');
      inList = false;
      switch (block) {
        case final Paragraph paragraph:
          final heading = paragraph.level > 0;
          _text.write('${heading ? '${'#' * paragraph.level} ' : ''}${_runs(paragraph.runs, plain: heading)}\n\n');
          paragraph.floats.forEach(_graphic);
        case TableBlock(:final table):
          _table(table);
        case ColumnsBlock(:final columns):
          for (final column in columns) {
            _blocks(column.blocks);
          }
        default:
          _graphic(block);
      }
    }
    if (inList) _text.write('\n');
  }

  void _graphic(FlowBlock block) {
    switch (block) {
      case PictureBlock(:final picture):
        _picture(picture.jpeg ? 'jpg' : 'png', picture.bytes);
      // Single lines and small signs are only decoration.
      case DrawingBlock(:final shapes, :final area) when area.width > 20 && area.height > 20:
        _picture('svg', utf8.encode(drawingSvg(shapes, area)));
      default:
        break;
    }
  }

  void _picture(String ending, Uint8List bytes) {
    final name = 'images/picture-${++_pictures}.$ending';
    (_zip ??= OfficePackage('$_path.zip')).addPicture(name, bytes);
    _text.write('![]($name)\n\n');
  }

  void _table(PageTable table) {
    if (table.cells.length == 1) {
      for (final paragraph in cellParagraphs(table.cells.single)) {
        _text.write('> ${_runs(paragraph.runs)}\n');
      }
      _text.write('\n');
      return;
    }
    final wide = table.columns.length - 1;
    for (var r = 0; r + 1 < table.rows.length; r++) {
      final row = List.filled(wide, '');
      for (final cell in table.cells.where((cell) => cell.row == r)) {
        row[cell.column] = cellParagraphs(cell)
            .map((paragraph) => _runs(paragraph.runs, plain: r == 0).replaceAll('|', r'\|'))
            .join('<br>');
      }
      _text.write('| ${row.join(' | ')} |\n');
      // Markdown always takes the first row as the heading.
      if (r == 0) _text.write('|${' --- |' * wide}\n');
    }
    _text.write('\n');
  }

  static final _special = RegExp(r'[\\`*_\[\]<>]');
  static final _lineStart = RegExp(r'^(\s*)([#+-]|\d+[.)])(?=\s)');

  static String _runs(List<TextRun> runs, {bool plain = false}) {
    // Neighbours can differ in ways that Markdown cannot show, such as colour.
    final parts = <(String, String)>[];
    for (final run in runs) {
      final sign = plain ? '' : '${run.style.bold ? '**' : ''}${run.style.italic ? '*' : ''}';
      final text = run.text.replaceAll('\t', '    ').replaceAllMapped(_special, (match) => '\\${match[0]}');
      if (parts.lastOrNull case (final last, final before) when last == sign) {
        parts.last = (sign, before + text);
      } else {
        parts.add((sign, text));
      }
    }
    final joined = [
      for (final (sign, text) in parts)
        if (sign.isEmpty || text.trim().isEmpty)
          text
        else
          // The signs only work right beside the words.
          '${text.substring(0, text.length - text.trimLeft().length)}$sign${text.trim()}'
              '${sign.split('').reversed.join()}${text.substring(text.trimRight().length)}',
    ].join();
    return joined.trim().replaceFirstMapped(_lineStart, (match) => '${match[1]}\\${match[2]}');
  }
}
