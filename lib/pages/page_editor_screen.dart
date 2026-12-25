import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';

import '../engine/pdf_pages.dart';
import '../l10n/app_localizations.dart';
import '../library/library_store.dart';
import '../theme.dart';
import '../widgets/name_dialog.dart';
import '../widgets/page_number_dialog.dart';
import '../widgets/password_dialog.dart';
import 'page_list.dart';

/// Reorders, turns, removes, adds and splits off pages. Changes are always saved as a new PDF.
/// Returns the library entry of the edited document.
class PageEditorScreen extends StatefulWidget {
  const PageEditorScreen({super.key, required this.name, required this.source, required this.library});

  final String name;
  final PageSource source;
  final LibraryStore library;

  @override
  State<PageEditorScreen> createState() => _PageEditorScreenState();
}

class _PageEditorScreenState extends State<PageEditorScreen> {
  final _pages = PageList();
  final _documents = <PageSource, PdfDocument>{};
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    unawaited(_openFirst());
  }

  @override
  void dispose() {
    _pages.dispose();
    for (final document in _documents.values) {
      unawaited(document.dispose());
    }
    super.dispose();
  }

  void _message(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _run(Future<void> Function() job) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await job();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openFirst() async {
    try {
      final document = await widget.source.open();
      if (!mounted) return unawaited(document.dispose());
      _documents[widget.source] = document;
      _pages.start(widget.source, document.pages.length);
    } on Exception {
      if (mounted) _message(AppLocalizations.of(context).cannotOpen);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addPdf() async {
    final l10n = AppLocalizations.of(context);
    final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['pdf']);
    final path = file?.path;
    if (path == null) return;
    String? password;
    while (mounted) {
      final source = PageSource(path, password: password);
      try {
        final document = await source.open();
        if (!mounted || !(document.permissions?.allowsDocumentAssembly ?? true)) {
          _message(l10n.pagesProtected);
          return unawaited(document.dispose());
        }
        _documents[source] = document;
        _pages.add(source, document.pages.length);
        return;
      } on PdfPasswordException {
        if (!mounted) return;
        password = await showDialog<String>(
          context: context,
          builder: (_) => PasswordDialog(name: file!.name, wrong: password != null),
        );
        if (password == null) return;
      } on Exception {
        return _message(l10n.cannotOpen);
      }
    }
  }

  /// Saves [picks] to the library. Returns null if the user cancels or saving fails.
  Future<LibraryItem?> _save(List<PagePick> picks, String suggestedName) async {
    final l10n = AppLocalizations.of(context);
    final whole = keepsWholeFile(widget.source, _documents[widget.source]!.pages.length, picks);
    final locked = picks.any((pick) => pick.source.password != null);
    final keepsPassword = whole && widget.source.password != null;
    final name = await showDialog<String>(
      context: context,
      builder: (_) =>
          NameDialog(name: suggestedName, note: locked && !keepsPassword ? l10n.passwordDropped : l10n.originalKept),
    );
    if (name == null) return null;
    final folder = await Directory.systemTemp.createTemp('pages');
    try {
      final target = p.join(folder.path, 'new.pdf');
      await writePages(base: widget.source, picks: picks, target: target);
      return await widget.library.addCreated(target, '$name.pdf');
    } on Exception {
      _message(l10n.scanSaveFailed);
      return null;
    } finally {
      await folder.delete(recursive: true);
    }
  }

  String get _baseName => p.basenameWithoutExtension(widget.name);

  Future<void> _saveAll() async {
    final item = await _save(_pages.picks, AppLocalizations.of(context).editedName(_baseName));
    if (item != null && mounted) Navigator.pop(context, item);
  }

  Future<void> _saveSelected() async {
    final l10n = AppLocalizations.of(context);
    final item = await _save(_pages.selectedPicks, l10n.pagesName(_baseName));
    if (item == null) return;
    _pages.clearSelection();
    _message(l10n.savedToLibrary(item.name));
  }

  Future<void> _moveSelected() async {
    final page = await showDialog<int>(
      context: context,
      builder: (_) => PageNumberDialog(title: AppLocalizations.of(context).moveToTitle, total: _pages.entries.length),
    );
    if (page != null) _pages.moveSelectedTo(page - 1);
  }

  Future<void> _leave() async {
    final l10n = AppLocalizations.of(context);
    if (_pages.changed) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(l10n.discardChangesTitle),
          content: Text(l10n.discardChangesBody),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(l10n.keepScanning)),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(l10n.discard)),
          ],
        ),
      );
      if (discard != true) return;
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (didPop || _busy) return;
      _pages.selected.isEmpty ? unawaited(_leave()) : _pages.clearSelection();
    },
    child: ListenableBuilder(listenable: _pages, builder: (context, _) => _scaffold(AppLocalizations.of(context))),
  );

  Widget _scaffold(AppLocalizations l10n) {
    final selected = _pages.selected.length;
    final selecting = selected > 0;
    return Scaffold(
      appBar: AppBar(
        leading: selecting
            ? IconButton(
                tooltip: l10n.clearSelection,
                onPressed: _busy ? null : _pages.clearSelection,
                icon: const Icon(Icons.close),
              )
            : IconButton(tooltip: l10n.back, onPressed: _busy ? null : _leave, icon: const Icon(Icons.arrow_back)),
        title: Text(
          selecting ? l10n.pagesSelected(selected) : l10n.editPages,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        actions: [
          if (selecting)
            IconButton(
              tooltip: l10n.selectAll,
              onPressed: _busy ? null : _pages.selectAll,
              icon: const Icon(Icons.select_all),
            )
          else ...[
            IconButton(
              tooltip: l10n.undo,
              onPressed: _busy || !_pages.changed ? null : _pages.undo,
              icon: const Icon(Icons.undo),
            ),
            FilledButton(onPressed: _busy || !_pages.changed ? null : () => _run(_saveAll), child: Text(l10n.save)),
          ],
          const SizedBox(width: 12),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(3),
          child: _busy ? const LinearProgressIndicator(minHeight: 3) : const SizedBox(height: 3),
        ),
      ),
      body: AbsorbPointer(absorbing: _busy, child: _grid(l10n)),
      bottomNavigationBar: _documents.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: selecting
                      ? [
                          _button(Icons.rotate_right, l10n.rotate, _pages.turnSelected),
                          _button(Icons.swap_vert, l10n.moveTo, () => _run(_moveSelected)),
                          _button(
                            Icons.delete_outline,
                            l10n.delete,
                            selected == _pages.entries.length ? null : _pages.removeSelected,
                          ),
                          _button(Icons.note_add_outlined, l10n.saveSelected, () => _run(_saveSelected)),
                        ]
                      : [_button(Icons.add, l10n.addPdf, () => _run(_addPdf))],
                ),
              ),
            ),
    );
  }

  Widget _button(IconData icon, String label, VoidCallback? onPressed) =>
      OutlinedButton.icon(onPressed: _busy ? null : onPressed, icon: Icon(icon), label: Text(label));

  Widget _grid(AppLocalizations l10n) {
    final entries = _pages.entries;
    if (entries.isEmpty) return const SizedBox();
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
          sliver: SliverToBoxAdapter(child: Text(l10n.editPagesHint)),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 160,
              mainAxisExtent: 200,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
            ),
            itemCount: entries.length,
            itemBuilder: (context, index) => _tile(l10n, entries, index),
          ),
        ),
      ],
    );
  }

  Widget _tile(AppLocalizations l10n, List<PageEntry> entries, int index) {
    final colors = AppColors.of(context);
    final entry = entries[index];
    final selected = _pages.selected.contains(entry);
    final document = _documents[entry.pick.source]!;
    final page = document.pages[entry.pick.pageNumber - 1];
    final picture = Center(
      child: RotatedBox(
        quarterTurns: entry.pick.quarterTurns,
        child: AspectRatio(
          aspectRatio: page.width / page.height,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: Border.all(color: selected ? colors.primary : colors.line, width: selected ? 3 : 1),
            ),
            child: PdfPageView(
              document: document,
              pageNumber: entry.pick.pageNumber,
              maximumDpi: 72,
              decoration: const BoxDecoration(color: Colors.white),
            ),
          ),
        ),
      ),
    );
    return DragTarget<PageEntry>(
      onWillAcceptWithDetails: (details) => details.data != entry,
      onAcceptWithDetails: (details) => _pages.move(details.data, index),
      builder: (context, incoming, _) => Semantics(
        button: true,
        selected: selected,
        label: l10n.pagePosition(index + 1, entries.length),
        excludeSemantics: true,
        onTap: () => _pages.toggle(entry),
        child: LongPressDraggable<PageEntry>(
          data: entry,
          feedback: SizedBox(width: 120, height: 160, child: picture),
          childWhenDragging: Opacity(opacity: 0.3, child: picture),
          child: Material(
            color: selected || incoming.isNotEmpty ? colors.tint : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => _pages.toggle(entry),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                child: Column(
                  children: [
                    Expanded(child: picture),
                    const SizedBox(height: 4),
                    Text('${index + 1}', style: TextStyle(fontWeight: selected ? FontWeight.w700 : FontWeight.w500)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
