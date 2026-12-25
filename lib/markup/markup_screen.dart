import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';

import '../engine/marks.dart';
import '../engine/pdf_marks.dart';
import '../engine/pdf_pages.dart';
import '../l10n/app_localizations.dart';
import '../library/library_store.dart';
import '../theme.dart';
import '../widgets/discard_dialog.dart';
import 'mark_dialogs.dart';
import 'mark_edits.dart';
import 'page_marks_layer.dart';
import 'page_place.dart';

/// Adds highlights, drawings and notes to a document. Closes with the saved document, or null if nothing was saved.
class MarkupScreen extends StatefulWidget {
  const MarkupScreen({super.key, required this.item, required this.library, required this.firstPage, this.password});

  final LibraryItem item;
  final LibraryStore library;
  final int firstPage;
  final String? password;

  @override
  State<MarkupScreen> createState() => _MarkupScreenState();
}

class _MarkupScreenState extends State<MarkupScreen> {
  final _controller = PdfViewerController();
  final _edits = MarkEdits();
  final _fingers = <int>{};
  late final _documentRef = PdfDocumentRefFile(widget.item.path, passwordProvider: () => widget.password);
  late int _page = widget.firstPage;
  MarkupTool _tool = MarkupTool.highlight;
  Color _highlightColour = _highlightColours.first;
  Color _drawColour = _drawColours.first;
  bool _busy = false;

  static const _highlightColours = [Color(0xFFFFE066), Color(0xFFA8E6A1), Color(0xFFFFB3C7), Color(0xFFA9D6FF)];
  static const _drawColours = [Color(0xFF12211F), Color(0xFFC62828), Color(0xFF1565C0), Color(0xFF2E7D32)];

  @override
  void dispose() {
    _edits.dispose();
    super.dispose();
  }

  void _message(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _addNote(PdfPage page, Offset at) async {
    final text = await showDialog<String>(context: context, builder: (_) => const NoteDialog());
    if (text == null || !mounted) return;
    // The whole note stays on the page.
    final place = Offset(at.dx.clamp(0.0, page.width - NoteMark.size), at.dy.clamp(0.0, page.height - NoteMark.size));
    _edits.add(NoteMark(page.pageNumber, place, text));
  }

  bool _onTap(PdfViewerGeneralTapHandlerDetails details) {
    if (_tool != MarkupTool.move || details.type != PdfViewerGeneralTapType.tap) return false;
    final place = placeOnPage(_controller, details.documentPosition);
    if (place == null) return false;
    unawaited(_openMarkAt(place.page.pageNumber, place.at));
    return true;
  }

  Future<void> _openMarkAt(int page, Offset place) async {
    final l10n = AppLocalizations.of(context);
    for (final mark in _edits.added.reversed) {
      if (mark.page != page || !hitsMark(mark.bounds, place)) continue;
      final (title, text) = switch (mark) {
        NoteMark(:final text) => (l10n.markNote, text),
        HighlightMark() => (l10n.markHighlight, ''),
        DrawingMark() => (l10n.markDrawing, ''),
      };
      if (await _show(MarkDialog(title: title, text: text))) _edits.removeNew(mark);
      return;
    }
    final saved = await readMarks(_controller.document, page);
    if (!mounted) return;
    for (final mark in saved.reversed) {
      if (!hitsMark(mark.bounds, place)) continue;
      final title = switch (mark.kind) {
        SavedMarkKind.note => l10n.markNote,
        SavedMarkKind.highlight => l10n.markHighlight,
        SavedMarkKind.drawing => l10n.markDrawing,
        SavedMarkKind.other => l10n.markOther,
      };
      final before = _edits.removed.where((other) => other.page == page && other.index == mark.index).firstOrNull;
      if (await _show(MarkDialog(title: title, text: mark.text, removed: before != null))) {
        before == null ? _edits.removeSaved(mark) : _edits.restore(before);
      }
      return;
    }
  }

  Future<bool> _show(Widget dialog) async =>
      await showDialog<bool>(context: context, builder: (_) => dialog) == true && mounted;

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    setState(() => _busy = true);
    final folder = await Directory.systemTemp.createTemp('marks');
    try {
      final target = p.join(folder.path, 'marked.pdf');
      await writeMarks(
        source: PageSource(widget.item.path, password: widget.password),
        added: _edits.added,
        removed: _edits.removed.toList(),
        target: target,
      );
      final saved = await widget.library.saveChanges(
        widget.item.copyWith(lastPage: _page),
        target,
        newName: '${l10n.editedName(p.basenameWithoutExtension(widget.item.name))}.pdf',
      );
      if (!widget.item.ownsFile) _message(l10n.savedToLibrary(saved.name));
      if (mounted) Navigator.pop(context, saved);
    } on Exception {
      _message(l10n.marksFailed);
    } finally {
      await folder.delete(recursive: true);
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _leave() async {
    if (_edits.changed && !await confirmDiscard(context)) return;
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
      child: Scaffold(
        backgroundColor: AppColors.of(context).canvas,
        appBar: PreferredSize(
          preferredSize: const Size.fromHeight(kToolbarHeight + 3),
          child: ListenableBuilder(listenable: _edits, builder: (context, _) => _appBar(l10n)),
        ),
        body: AbsorbPointer(absorbing: _busy, child: _viewer()),
        bottomNavigationBar: AbsorbPointer(absorbing: _busy, child: _tools(l10n)),
      ),
    );
  }

  AppBar _appBar(AppLocalizations l10n) => AppBar(
    leading: IconButton(tooltip: l10n.close, onPressed: _busy ? null : _leave, icon: const Icon(Icons.close)),
    title: Text(l10n.markUpTitle, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
    actions: [
      IconButton(
        tooltip: l10n.undo,
        onPressed: _busy || !_edits.canUndo ? null : _edits.undo,
        icon: const Icon(Icons.undo),
      ),
      const SizedBox(width: 4),
      FilledButton(onPressed: _busy || !_edits.changed ? null : _save, child: Text(l10n.save)),
      const SizedBox(width: 12),
    ],
    bottom: PreferredSize(
      preferredSize: const Size.fromHeight(3),
      child: _busy ? const LinearProgressIndicator(minHeight: 3) : const SizedBox(height: 3),
    ),
  );

  Widget _viewer() {
    final colors = AppColors.of(context);
    return PdfViewer(
      _documentRef,
      controller: _controller,
      initialPageNumber: widget.firstPage,
      params: PdfViewerParams(
        backgroundColor: colors.canvas,
        // One finger marks the page, so only two fingers may move it.
        panEnabled: _tool == MarkupTool.move,
        // Otherwise the viewer takes the keyboard back from the note that a tap has just opened.
        keyHandlerParams: PdfViewerKeyHandlerParams(canRequestFocus: _tool == MarkupTool.move),
        textSelectionParams: const PdfTextSelectionParams(enabled: false),
        onPageChanged: (page) => _page = page ?? _page,
        onGeneralTap: (_, _, details) => _onTap(details),
        pageOverlaysBuilder: (context, _, page) => [
          Positioned.fill(
            child: PageMarksLayer(
              page: page,
              edits: _edits,
              tool: _tool,
              colour: _tool == MarkupTool.draw ? _drawColour : _highlightColour,
              fingers: _fingers,
              onNote: (at) => unawaited(_addNote(page, at)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tools(AppLocalizations l10n) {
    final colors = AppColors.of(context);
    return Material(
      color: colors.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                switch (_tool) {
                  MarkupTool.move => l10n.toolMoveHint,
                  MarkupTool.highlight => l10n.toolHighlightHint,
                  MarkupTool.draw => l10n.toolDrawHint,
                  MarkupTool.note => l10n.toolNoteHint,
                },
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: colors.muted),
              ),
              // Keeps its height without colours, so that the page does not jump when the tool changes.
              SizedBox(
                height: 48,
                child: switch (_tool) {
                  MarkupTool.highlight => _colours(
                    _highlightColours,
                    [l10n.colourYellow, l10n.colourGreen, l10n.colourPink, l10n.colourBlue],
                    _highlightColour,
                    (colour) => _highlightColour = colour,
                  ),
                  MarkupTool.draw => _colours(
                    _drawColours,
                    [l10n.colourBlack, l10n.colourRed, l10n.colourBlue, l10n.colourGreen],
                    _drawColour,
                    (colour) => _drawColour = colour,
                  ),
                  _ => null,
                },
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final (tool, icon, name) in [
                    (MarkupTool.move, Icons.pan_tool_outlined, l10n.toolMove),
                    (MarkupTool.highlight, Icons.border_color_outlined, l10n.toolHighlight),
                    (MarkupTool.draw, Icons.draw_outlined, l10n.toolDraw),
                    (MarkupTool.note, Icons.sticky_note_2_outlined, l10n.toolNote),
                  ])
                    Flexible(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 120),
                        child: _ToolButton(
                          icon: icon,
                          name: name,
                          selected: _tool == tool,
                          onTap: () => setState(() => _tool = tool),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _colours(List<Color> colours, List<String> names, Color selected, ValueChanged<Color> choose) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      for (final (i, colour) in colours.indexed)
        Semantics(
          selected: colour == selected,
          child: IconButton(
            tooltip: names[i],
            onPressed: () => setState(() => choose(colour)),
            icon: Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: colour,
                shape: BoxShape.circle,
                border: Border.all(
                  color: colour == selected ? AppColors.of(context).primary : AppColors.of(context).line,
                  width: colour == selected ? 4 : 1,
                  strokeAlign: BorderSide.strokeAlignOutside,
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({required this.icon, required this.name, required this.selected, required this.onTap});

  final IconData icon;
  final String name;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final colour = selected ? colors.primary : colors.muted;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? colors.tint : colors.surface,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: SizedBox(
              width: double.infinity,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, color: colour),
                  const SizedBox(height: 2),
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: colour),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
