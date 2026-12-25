import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';

import '../engine/pdf_text_layer.dart';
import '../l10n/app_localizations.dart';
import '../library/library_store.dart';
import '../theme.dart';
import '../widgets/discard_dialog.dart';
import 'page_text.dart';
import 'reading_job.dart';

/// Shows text as it is read, lets the user correct it, and saves it in the PDF. Returns the new [LibraryItem].
class ReadTextScreen extends StatefulWidget {
  const ReadTextScreen({
    super.key,
    required this.item,
    required this.library,
    required this.job,
    this.showTimes = false,
  });

  final LibraryItem item;
  final LibraryStore library;

  /// Started and ended by this screen.
  final ReadingJob job;

  /// Whether to say how long each page took. Only while a new model is tested.
  final bool showTimes;

  @override
  State<ReadTextScreen> createState() => _ReadTextScreenState();
}

class _ReadTextScreenState extends State<ReadTextScreen> {
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    unawaited(widget.job.run());
  }

  @override
  void dispose() {
    widget.job.dispose();
    super.dispose();
  }

  void _message(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _copy(AppLocalizations l10n) async {
    await Clipboard.setData(ClipboardData(text: widget.job.pages.map((page) => page.text).join('\n\n')));
    if (mounted) _message(l10n.textCopied);
  }

  Future<void> _correct(PageText page, int line) async {
    final text = await showDialog<String>(
      context: context,
      builder: (_) => _LineDialog(page: widget.job.document!.pages[page.number - 1], line: page.lines[line]),
    );
    if (text != null) widget.job.correct(page, line, text);
  }

  Future<void> _save(AppLocalizations l10n) async {
    setState(() => _saving = true);
    final folder = await Directory.systemTemp.createTemp('pocketfolio');
    try {
      final target = p.join(folder.path, 'text.pdf');
      await writeTextLayer(
        source: widget.job.source,
        pages: widget.job.pages,
        font: (await rootBundle.load('assets/fonts/Invisible.ttf')).buffer.asUint8List(),
        target: target,
      );
      final saved = await widget.library.saveChanges(
        widget.item,
        target,
        newName: l10n.searchableName(p.basenameWithoutExtension(widget.item.name)),
      );
      if (mounted) Navigator.pop(context, saved);
    } on Exception {
      if (mounted) {
        setState(() => _saving = false);
        _message(l10n.textSaveFailed);
      }
    } finally {
      await folder.delete(recursive: true);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: widget.job, builder: (context, _) => _page());

  Widget _page() {
    final l10n = AppLocalizations.of(context);
    final job = widget.job;
    final usable = !job.running && job.pages.isNotEmpty && !_saving;
    return PopScope(
      canPop: !_saving && !job.running && job.pages.isEmpty,
      onPopInvokedWithResult: (popped, _) async {
        if (popped || _saving) return;
        if (await confirmDiscard(context) && mounted) Navigator.pop(context);
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: l10n.back,
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back),
          ),
          title: Text(l10n.readText, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
          actions: [
            IconButton(
              tooltip: l10n.copyText,
              onPressed: usable ? () => unawaited(_copy(l10n)) : null,
              icon: const Icon(Icons.copy_outlined),
            ),
            const SizedBox(width: 4),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (job.running) _progress(l10n),
                  Expanded(child: job.pages.isEmpty ? _empty(l10n) : _text(l10n)),
                  if (!job.running && job.pages.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                      child: FilledButton.icon(
                        onPressed: usable ? () => unawaited(_save(l10n)) : null,
                        icon: _saving
                            ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
                            : const Icon(Icons.check),
                        label: Text(l10n.saveTextInPdf),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _progress(AppLocalizations l10n) {
    final job = widget.job;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 8, 12),
      child: Row(
        spacing: 12,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Text(job.total == 0 ? l10n.preparing : l10n.readingPage(job.current, job.total)),
                LinearProgressIndicator(
                  value: job.total == 0 ? null : job.progress,
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(3),
                ),
              ],
            ),
          ),
          TextButton(onPressed: job.stop, child: Text(l10n.stop)),
        ],
      ),
    );
  }

  Widget _empty(AppLocalizations l10n) {
    final job = widget.job;
    if (job.running) return const SizedBox();
    final message = job.error != null
        ? l10n.readingFailed
        : job.withText > 0
        ? l10n.pagesHaveText
        : l10n.noTextFound;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Text(message, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17)),
      ),
    );
  }

  Widget _text(AppLocalizations l10n) {
    final colors = AppColors.of(context);
    final job = widget.job;
    final notes = [
      if (job.error != null) l10n.readingFailed,
      if (job.withText > 0) l10n.pagesSkipped(job.withText),
      if (!job.running) l10n.tapToCorrect,
    ];
    return CustomScrollView(
      slivers: [
        if (notes.isNotEmpty)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            sliver: SliverToBoxAdapter(
              child: Text(notes.join(' '), style: TextStyle(fontSize: 14.5, color: colors.muted)),
            ),
          ),
        for (final page in job.pages) ...[
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
            sliver: SliverToBoxAdapter(
              child: Text(
                [
                  l10n.pageNumber(page.number),
                  if (page.time case final time? when widget.showTimes) l10n.seconds(time.inMilliseconds / 1000),
                ].join('  ·  '),
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: colors.primary),
              ),
            ),
          ),
          SliverList.builder(
            itemCount: page.lines.length,
            itemBuilder: (context, index) {
              final line = page.lines[index];
              return InkWell(
                onTap: job.running || _saving ? null : () => unawaited(_correct(page, index)),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(20, line.startsParagraph && index > 0 ? 18 : 6, 20, 6),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        for (final (i, word) in line.words.indexed) ...[
                          if (i > 0) const TextSpan(text: ' '),
                          TextSpan(
                            text: word.text,
                            style: word.doubtful
                                ? TextStyle(
                                    decoration: TextDecoration.underline,
                                    decorationStyle: TextDecorationStyle.wavy,
                                    decorationColor: colors.danger,
                                  )
                                : null,
                          ),
                        ],
                      ],
                    ),
                    style: const TextStyle(fontSize: 17, height: 1.5),
                  ),
                ),
              );
            },
          ),
        ],
      ],
    );
  }
}

/// Shows the line as it looks on the page, above a box to correct its text.
class _LineDialog extends StatefulWidget {
  const _LineDialog({required this.page, required this.line});

  final PdfPage page;
  final ReadLine line;

  @override
  State<_LineDialog> createState() => _LineDialogState();
}

class _LineDialogState extends State<_LineDialog> {
  late final _text = TextEditingController(text: widget.line.text);
  ui.Image? _picture;

  @override
  void initState() {
    super.initState();
    unawaited(_draw());
  }

  Future<void> _draw() async {
    const scale = 2.5;
    final page = widget.page;
    final area = widget.line.box.inflate(6).intersect(Offset.zero & Size(page.width, page.height));
    final pixels = await page.render(
      x: (area.left * scale).round(),
      y: (area.top * scale).round(),
      width: (area.width * scale).round(),
      height: (area.height * scale).round(),
      fullWidth: page.width * scale,
      fullHeight: page.height * scale,
      backgroundColor: 0xffffffff,
    );
    if (pixels == null) return;
    final picture = await pixels.createImage();
    pixels.dispose();
    if (mounted) {
      setState(() => _picture = picture);
    } else {
      picture.dispose();
    }
  }

  @override
  void dispose() {
    _picture?.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.correctLine),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 40, maxHeight: 120),
                child: RawImage(image: _picture, fit: BoxFit.contain),
              ),
              TextField(
                controller: _text,
                autofocus: true,
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.done,
                onSubmitted: (text) => Navigator.pop(context, text),
              ),
              if (widget.line.otherReading case final other?)
                InkWell(
                  onTap: () => _text.text = other,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(l10n.otherReading, style: TextStyle(fontSize: 14.5, color: AppColors.of(context).muted)),
                        Text(other, style: const TextStyle(fontSize: 16)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.cancel)),
        FilledButton(onPressed: () => Navigator.pop(context, _text.text), child: Text(l10n.done)),
      ],
    );
  }
}
