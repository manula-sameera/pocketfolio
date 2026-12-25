import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../engine/page_reader.dart';
import '../engine/pdf_pages.dart';
import '../l10n/app_localizations.dart';
import '../theme.dart';
import 'export_job.dart';
import 'save_file.dart';

/// Page numbers from text such as "1-3, 5", in order and without repeats. Null if it is not right.
List<int>? parsePages(String text, int count) {
  final pages = <int>{};
  for (final part in text.split(RegExp('[,;]'))) {
    if (part.trim().isEmpty) continue;
    final match = RegExp(r'^\s*(\d+)\s*(?:[-–]\s*(\d+)\s*)?$').firstMatch(part);
    if (match == null) return null;
    final from = int.tryParse(match[1]!) ?? 0, to = int.tryParse(match[2] ?? match[1]!) ?? 0;
    if (from < 1 || to < from || to > count) return null;
    pages.addAll([for (var page = from; page <= to; page++) page]);
  }
  return pages.isEmpty ? null : (pages.toList()..sort());
}

enum _Pages { all, one, some }

/// Asks for a format, makes the file and lets the user choose where to save it. Closes with true once it is saved.
class ExportSheet extends StatefulWidget {
  const ExportSheet({
    super.key,
    required this.source,
    required this.name,
    required this.page,
    required this.pageCount,
    required this.mayCopy,
    this.findText = findTextKind,
  });

  final PageSource source;

  /// The document's name without an ending.
  final String name;

  /// The page on screen.
  final int page;
  final int pageCount;

  /// False if the owner of the document does not allow copying.
  final bool mayCopy;
  final Future<TextKind> Function(PageSource source, List<int> pages) findText;

  @override
  State<ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends State<ExportSheet> {
  late ExportFormat _format = widget.mayCopy ? ExportFormat.word : ExportFormat.pdf;
  ExportLayout _layout = ExportLayout.exact;
  bool _png = false;
  _Pages _pages = _Pages.all;
  final _some = TextEditingController();
  TextKind _text = TextKind.visible;
  ExportJob? _job;
  bool _failed = false;

  List<int>? get _numbers => switch (_pages) {
    _Pages.all => [for (var page = 1; page <= widget.pageCount; page++) page],
    _Pages.one => [widget.page],
    _Pages.some => parsePages(_some.text, widget.pageCount),
  };

  @override
  void initState() {
    super.initState();
    if (widget.mayCopy) unawaited(_look());
  }

  @override
  void dispose() {
    _some.dispose();
    _job?.dispose();
    super.dispose();
  }

  /// Finds out whether the chosen pages have text at all.
  Future<void> _look() async {
    final pages = _numbers;
    if (pages == null) return;
    final found = await widget.findText(widget.source, pages.take(5).toList());
    if (mounted) setState(() => _text = found);
  }

  void _choosePages(_Pages pages) {
    setState(() => _pages = pages);
    unawaited(_look());
  }

  Future<void> _start(AppLocalizations l10n) async {
    final job = ExportJob(
      ExportRequest(
        source: widget.source,
        name: widget.name,
        pages: _numbers!,
        pageCount: widget.pageCount,
        format: _format,
        layout: _layout,
        png: _png,
        pageName: l10n.pageNumber,
      ),
    );
    setState(() {
      _job = job;
      _failed = false;
    });
    var saved = false, failed = false;
    final folder = await Directory.systemTemp.createTemp('export');
    try {
      final file = await job.run(folder);
      if (file != null && mounted) {
        saved = await saveFile(file, widget.name);
      }
    } on Object {
      failed = true;
    } finally {
      await folder.delete(recursive: true);
    }
    if (!mounted) return;
    if (saved) {
      Navigator.pop(context, true);
      return;
    }
    job.dispose();
    setState(() {
      _job = null;
      _failed = failed;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = AppColors.of(context);
    final busy = _job != null;
    final numbers = _numbers;
    final hint = _hint(l10n);
    return PopScope(
      canPop: !busy,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 28 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            Text(l10n.export, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            _formats(l10n),
            if (_format == ExportFormat.word || _format == ExportFormat.html)
              _choices(l10n.layout, [
                (
                  l10n.exactLayout,
                  l10n.exactLayoutHint,
                  _layout == ExportLayout.exact,
                  () => _layout = ExportLayout.exact,
                ),
                (l10n.easyLayout, l10n.easyLayoutHint, _layout == ExportLayout.easy, () => _layout = ExportLayout.easy),
              ]),
            if (_format == ExportFormat.images)
              _choices(l10n.imageKind, [
                ('JPEG', l10n.jpegHint, !_png, () => _png = false),
                ('PNG', l10n.pngHint, _png, () => _png = true),
              ]),
            if (widget.mayCopy && widget.pageCount > 1) _pageChoice(l10n),
            if (hint != null) Text(hint, style: TextStyle(fontSize: 14.5, color: colors.muted)),
            if (_failed) Text(l10n.exportFailed, style: TextStyle(color: colors.danger)),
            if (_job case final job?)
              _progress(l10n, job)
            else
              FilledButton.icon(
                onPressed: numbers == null ? null : () => unawaited(_start(l10n)),
                icon: const Icon(Icons.ios_share),
                label: Text(switch (_format) {
                  ExportFormat.word => l10n.exportWord,
                  ExportFormat.excel => l10n.exportExcel,
                  ExportFormat.images => l10n.exportImages,
                  ExportFormat.html => l10n.exportHtml,
                  ExportFormat.markdown => l10n.exportMarkdown,
                  ExportFormat.pdf => l10n.exportPdf,
                }),
              ),
          ],
        ),
      ),
    );
  }

  String? _hint(AppLocalizations l10n) {
    if (!widget.mayCopy) return l10n.exportProtected;
    if (_format == ExportFormat.images || _format == ExportFormat.pdf) return null;
    if (_text == TextKind.none) return l10n.noTextToExport;
    final exact = _layout == ExportLayout.exact && (_format == ExportFormat.word || _format == ExportFormat.html);
    if (_text == TextKind.hidden && exact) return l10n.scanStaysPicture;
    return switch (_format) {
      ExportFormat.excel => l10n.excelHint,
      ExportFormat.markdown => l10n.markdownHint,
      _ => null,
    };
  }

  Widget _formats(AppLocalizations l10n) {
    final items = [
      (ExportFormat.word, l10n.formatWord, Icons.description_outlined),
      (ExportFormat.excel, l10n.formatExcel, Icons.table_chart_outlined),
      (ExportFormat.images, l10n.formatImages, Icons.image_outlined),
      (ExportFormat.html, l10n.formatHtml, Icons.language),
      (ExportFormat.markdown, l10n.formatMarkdown, Icons.notes),
      (ExportFormat.pdf, l10n.formatPdf, Icons.picture_as_pdf_outlined),
    ];
    return Column(
      spacing: 10,
      children: [
        for (final row in [items.sublist(0, 3), items.sublist(3)])
          Row(
            spacing: 10,
            children: [
              for (final (format, name, icon) in row)
                Expanded(
                  child: _Choice(
                    chosen: _format == format,
                    onTap: _job != null || !widget.mayCopy && format != ExportFormat.pdf
                        ? null
                        : () => setState(() => _format = format),
                    child: Column(
                      spacing: 6,
                      children: [
                        Icon(icon),
                        FittedBox(
                          child: Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Widget _heading(String text) => Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600));

  Widget _choices(String title, List<(String, String, bool, VoidCallback)> choices) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 10,
    children: [
      _heading(title),
      for (final (name, about, chosen, choose) in choices)
        _Choice(
          chosen: chosen,
          onTap: _job != null ? null : () => setState(choose),
          child: Row(
            spacing: 12,
            children: [
              Icon(chosen ? Icons.radio_button_checked : Icons.radio_button_unchecked),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(about, style: TextStyle(fontSize: 14, color: AppColors.of(context).muted)),
                  ],
                ),
              ),
            ],
          ),
        ),
    ],
  );

  Widget _pageChoice(AppLocalizations l10n) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 10,
    children: [
      _heading(l10n.pages),
      SegmentedButton<_Pages>(
        showSelectedIcon: false,
        style: const ButtonStyle(minimumSize: WidgetStatePropertyAll(Size(0, 48))),
        segments: [
          ButtonSegment(value: _Pages.all, label: Text(l10n.allPages)),
          ButtonSegment(value: _Pages.one, label: Text(l10n.pageNumber(widget.page))),
          ButtonSegment(value: _Pages.some, label: Text(l10n.somePages)),
        ],
        selected: {_pages},
        onSelectionChanged: _job != null ? null : (value) => _choosePages(value.single),
      ),
      if (_pages == _Pages.some)
        TextField(
          controller: _some,
          enabled: _job == null,
          autofocus: true,
          keyboardType: TextInputType.datetime,
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            hintText: l10n.somePagesHint,
            errorText: _some.text.trim().isEmpty || _numbers != null ? null : l10n.somePagesWrong(widget.pageCount),
          ),
          onChanged: (_) => _choosePages(_Pages.some),
        ),
    ],
  );

  Widget _progress(AppLocalizations l10n, ExportJob job) => ListenableBuilder(
    listenable: job,
    builder: (context, _) {
      final total = job.request.pages.length;
      return Row(
        spacing: 12,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Text(job.done < total ? l10n.exportingPage(job.done + 1, total) : l10n.preparing),
                LinearProgressIndicator(
                  value: job.done < total ? job.done / total : null,
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(3),
                ),
              ],
            ),
          ),
          TextButton(onPressed: job.stop, child: Text(l10n.stop)),
        ],
      );
    },
  );
}

/// A box that can be chosen.
class _Choice extends StatelessWidget {
  const _Choice({required this.chosen, required this.onTap, required this.child});

  final bool chosen;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Semantics(
      button: true,
      selected: chosen,
      child: Opacity(
        opacity: onTap == null && !chosen ? 0.45 : 1,
        child: Material(
          color: chosen ? colors.tint : colors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: chosen ? colors.primary : colors.line, width: chosen ? 2 : 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12), child: child),
          ),
        ),
      ),
    );
  }
}
