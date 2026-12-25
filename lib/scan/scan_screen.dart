import 'dart:async';
import 'dart:io';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/page_image.dart';
import '../l10n/app_localizations.dart';
import '../library/library_store.dart';
import '../theme.dart';
import 'crop_screen.dart';
import 'photo_source.dart' as photos;
import 'scan_session.dart';

enum _PageAction { adjust, rotate, earlier, later, delete }

/// Collects pages and saves them as one PDF. Returns the new library entry.
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key, required this.session, required this.library, this.initialPhotos = const []});

  final ScanSession session;
  final LibraryStore library;
  final List<String> initialPhotos;

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  bool _busy = false;

  ScanSession get _session => widget.session;

  @override
  void initState() {
    super.initState();
    if (widget.initialPhotos.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_run(() => _add(widget.initialPhotos))));
    }
  }

  void _message(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  /// Runs one job at a time and shows progress until it ends.
  Future<void> _run(Future<void> Function() job) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await job();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _takePhoto() async {
    final l10n = AppLocalizations.of(context);
    final String? path;
    try {
      path = await photos.takePhoto();
    } on Exception {
      return _message(l10n.cameraUnavailable);
    }
    if (path == null) return;
    final added = await _add([path]);
    if (added.isNotEmpty && mounted) await _adjust(added.single);
  }

  Future<void> _chooseImages() async => _add(await photos.chooseImages());

  Future<List<ScanPage>> _add(List<String> paths) async {
    final l10n = AppLocalizations.of(context);
    final added = <ScanPage>[];
    for (final path in paths) {
      try {
        added.add(await _session.addPhoto(path));
      } on Exception {
        _message(l10n.imageUnreadable);
      }
      await photos.discardTemporary(path);
    }
    return added;
  }

  Future<void> _adjust(ScanPage page) async {
    final corners = await Navigator.of(context).push(
      MaterialPageRoute<PageCorners>(
        builder: (_) =>
            CropScreen(engine: _session.engine, photoPath: _session.photoPath(page), corners: page.edit.corners),
      ),
    );
    if (corners != null) await _session.edit(page, page.edit.copyWith(corners: corners));
  }

  Future<void> _act(ScanPage page, _PageAction action) async {
    final index = _session.pages.indexOf(page);
    switch (action) {
      case _PageAction.adjust:
        await _adjust(page);
      case _PageAction.rotate:
        await _session.edit(page, page.edit.copyWith(quarterTurns: (page.edit.quarterTurns + 1) % 4));
      case _PageAction.earlier:
        await _session.move(page, index - 1);
      case _PageAction.later:
        await _session.move(page, index + 1);
      case _PageAction.delete:
        await _session.remove(page);
    }
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    final date = DateFormat('yyyy-MM-dd HH.mm').format(DateTime.now());
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(name: l10n.scanName(date)),
    );
    if (name == null) return;
    final LibraryItem item;
    try {
      final file = await _session.writePdf();
      item = await widget.library.addCreated(file.path, '$name.pdf');
      await file.delete();
    } on Object {
      return _message(l10n.scanSaveFailed);
    }
    await _session.clear();
    if (mounted) Navigator.pop(context, item);
  }

  Future<void> _leave() async {
    final l10n = AppLocalizations.of(context);
    if (_session.pages.isNotEmpty) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(l10n.discardScanTitle),
          content: Text(l10n.discardScanBody),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(l10n.keepScanning)),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(l10n.discard)),
          ],
        ),
      );
      if (discard != true) return;
      await _session.clear();
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) unawaited(_leave());
      },
      child: ListenableBuilder(
        listenable: _session,
        builder: (context, _) {
          final pages = _session.pages;
          return Scaffold(
            appBar: AppBar(
              leading: IconButton(
                tooltip: l10n.back,
                onPressed: _busy ? null : _leave,
                icon: const Icon(Icons.arrow_back),
              ),
              title: Text(l10n.newScan, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
              actions: [
                if (pages.isNotEmpty) ...[
                  FilledButton(
                    onPressed: _busy || !_session.ready ? null : () => _run(_save),
                    child: Text(l10n.saveAsPdf),
                  ),
                  const SizedBox(width: 12),
                ],
              ],
              bottom: PreferredSize(
                preferredSize: const Size.fromHeight(3),
                child: _busy ? const LinearProgressIndicator(minHeight: 3) : const SizedBox(height: 3),
              ),
            ),
            body: AbsorbPointer(absorbing: _busy, child: pages.isEmpty ? _empty(l10n) : _grid(l10n, pages)),
            bottomNavigationBar: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    if (photos.hasCamera)
                      FilledButton.icon(
                        onPressed: _busy ? null : () => _run(_takePhoto),
                        icon: const Icon(Icons.photo_camera_outlined),
                        label: Text(l10n.takePhoto),
                      ),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : () => _run(_chooseImages),
                      icon: const Icon(Icons.photo_library_outlined),
                      label: Text(l10n.chooseImages),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _empty(AppLocalizations l10n) {
    final colors = AppColors.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          children: [
            Icon(Icons.document_scanner_outlined, size: 72, color: colors.primary),
            const SizedBox(height: 20),
            Text(
              l10n.scanEmptyTitle,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              photos.hasCamera ? l10n.scanEmptyCamera : l10n.scanEmptyImages,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, color: colors.muted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _grid(AppLocalizations l10n, List<ScanPage> pages) => CustomScrollView(
    slivers: [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
        sliver: SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.pageLook, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (look, name) in [
                    (ScanLook.colour, l10n.lookColour),
                    (ScanLook.grey, l10n.lookGrey),
                    (ScanLook.blackAndWhite, l10n.lookBlackAndWhite),
                    (ScanLook.original, l10n.lookOriginal),
                  ])
                    ChoiceChip(
                      label: Text(name),
                      selected: _session.look == look,
                      onSelected: (_) => unawaited(_session.setLook(look)),
                    ),
                ],
              ),
              if (pages.length > 1) ...[const SizedBox(height: 8), Text(l10n.dragPagesHint)],
            ],
          ),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        sliver: SliverGrid.builder(
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 240,
            mainAxisExtent: 280,
            crossAxisSpacing: 16,
            mainAxisSpacing: 12,
          ),
          itemCount: pages.length,
          itemBuilder: (context, index) => _tile(l10n, pages, index),
        ),
      ),
    ],
  );

  Widget _tile(AppLocalizations l10n, List<ScanPage> pages, int index) {
    final page = pages[index];
    final colors = AppColors.of(context);
    final result = page.result;
    final picture = Center(
      child: page.failed
          ? Padding(
              padding: const EdgeInsets.all(8),
              child: Text(l10n.pageFailed, style: TextStyle(color: colors.danger)),
            )
          : result == null
          ? const CircularProgressIndicator()
          : Opacity(
              opacity: page.ready ? 1 : 0.4,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(border: Border.all(color: colors.line)),
                child: Image.file(File(result.path), cacheWidth: 480, fit: BoxFit.contain, gaplessPlayback: true),
              ),
            ),
    );
    return DragTarget<ScanPage>(
      onWillAcceptWithDetails: (details) => details.data != page,
      onAcceptWithDetails: (details) => unawaited(_session.move(details.data, index)),
      builder: (context, incoming, _) => DecoratedBox(
        decoration: BoxDecoration(
          color: incoming.isEmpty ? null : colors.tint,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                child: LongPressDraggable<ScanPage>(
                  data: page,
                  feedback: SizedBox(
                    width: 130,
                    height: 180,
                    child: Material(color: Colors.transparent, child: picture),
                  ),
                  childWhenDragging: Opacity(opacity: 0.3, child: picture),
                  child: InkWell(onTap: () => _act(page, _PageAction.adjust), child: picture),
                ),
              ),
            ),
            Row(
              children: [
                const SizedBox(width: 48),
                Expanded(
                  child: Text(
                    '${index + 1}',
                    textAlign: TextAlign.center,
                    semanticsLabel: l10n.pagePosition(index + 1, pages.length),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                PopupMenuButton<_PageAction>(
                  tooltip: l10n.moreOptions,
                  onSelected: (action) => unawaited(_act(page, action)),
                  itemBuilder: (context) => [
                    PopupMenuItem(value: _PageAction.adjust, child: Text(l10n.adjustEdges)),
                    PopupMenuItem(value: _PageAction.rotate, child: Text(l10n.rotate)),
                    if (index > 0) PopupMenuItem(value: _PageAction.earlier, child: Text(l10n.moveEarlier)),
                    if (index < pages.length - 1) PopupMenuItem(value: _PageAction.later, child: Text(l10n.moveLater)),
                    PopupMenuItem(value: _PageAction.delete, child: Text(l10n.deletePage)),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.name});

  final String name;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _text = TextEditingController(text: widget.name)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.name.length);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  /// The name without characters that Android or Windows refuse in a file name.
  String get _name {
    final clean = _text.text.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), ' ').trim();
    return clean.toLowerCase().endsWith('.pdf') ? clean.substring(0, clean.length - 4).trim() : clean;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    void submit() {
      if (_name.isNotEmpty) Navigator.pop(context, _name);
    }

    return AlertDialog(
      title: Text(l10n.saveAsPdf),
      content: TextField(
        controller: _text,
        autofocus: true,
        maxLength: 100,
        decoration: InputDecoration(labelText: l10n.documentName),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => submit(),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.cancel)),
        FilledButton(onPressed: _name.isEmpty ? null : submit, child: Text(l10n.save)),
      ],
    );
  }
}
