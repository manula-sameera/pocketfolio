import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../engine/page_colour.dart';
import '../engine/page_items.dart';
import '../engine/pdf_items.dart';
import '../engine/pdf_lines.dart';
import '../engine/pdf_pages.dart';
import '../engine/text/shaper.dart';
import '../engine/text/text_fonts.dart';
import '../l10n/app_localizations.dart';
import '../library/library_store.dart';
import '../library/save_edited.dart';
import '../markup/page_place.dart';
import '../theme.dart';
import '../widgets/discard_dialog.dart';
import 'item_edits.dart';
import 'page_items_layer.dart';
import 'text_panel.dart';

/// Puts new text and signatures on pages, and covers old text. Closes with the saved document, or null if nothing was
/// saved.
class EditScreen extends StatefulWidget {
  const EditScreen({
    super.key,
    required this.item,
    required this.library,
    required this.firstPage,
    this.password,
    this.signature,
  });

  final LibraryItem item;
  final LibraryStore library;
  final int firstPage;
  final String? password;

  /// When given, the screen places this signature instead of editing text.
  final Signature? signature;

  @override
  State<EditScreen> createState() => _EditScreenState();
}

class _EditScreenState extends State<EditScreen> with WidgetsBindingObserver {
  final _controller = PdfViewerController();
  final _edits = ItemEdits();
  final _text = TextEditingController();
  final _textFocus = FocusNode();
  final _lines = <int, Future<List<PageLine>>>{};
  late final _documentRef = PdfDocumentRefFile(widget.item.path, passwordProvider: () => widget.password);
  late int _page = widget.firstPage;
  late final bool _signing = widget.signature != null;
  TextFonts? _fonts;
  Shaper? _shaper;
  Timer? _settled;
  PageItem? _shownItem;
  bool _replace = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _edits.addListener(_onEdits);
    unawaited(_loadFonts());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _settled?.cancel();
    _shaper?.dispose();
    _edits.dispose();
    _text.dispose();
    _textFocus.dispose();
    super.dispose();
  }

  /// The keyboard has opened or closed, or the window has a new size.
  @override
  void didChangeMetrics() {
    _settled?.cancel();
    _settled = Timer(const Duration(milliseconds: 350), _showSelected);
  }

  Future<void> _loadFonts() async {
    final fonts = await loadTextFonts();
    if (!mounted) return;
    setState(() {
      _fonts = fonts;
      _shaper = Shaper(fonts.regular);
    });
  }

  void _message(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  /// Keeps the text field the same as the selected item, also after an undo.
  void _onEdits() {
    final item = _edits.selected;
    if (item is TextItem && item.text != _text.text) {
      _text.value = TextEditingValue(
        text: item.text,
        selection: TextSelection.collapsed(offset: item.text.length),
      );
    }
    if (item == null && _shownItem != null) _textFocus.unfocus();
    _shownItem = item;
  }

  String? _missing(String text) => _shaper?.missing(text);

  bool get _canSave =>
      _fonts != null &&
      _edits.changed &&
      _edits.finished.every((item) => item is! TextItem || _missing(item.text) == null);

  void _showSelected() {
    final item = _edits.selected;
    if (!mounted || item == null) return;
    showOnPage(_controller, item.page, outlineOf(item), textSize: item is TextItem ? item.size : null);
  }

  bool _onTap(PdfViewerGeneralTapHandlerDetails details) {
    if (details.type != PdfViewerGeneralTapType.tap || _busy) return false;
    final place = placeOnPage(_controller, details.documentPosition);
    if (place == null) {
      _edits.select(null);
      return true;
    }
    final hit = _edits.items.reversed
        .where(
          (item) =>
              item.page == place.page.pageNumber &&
              (outlineOf(item).inflate(4).contains(place.at) ||
                  item is TextItem && (item.cover?.area.contains(place.at) ?? false)),
        )
        .firstOrNull;
    if (hit != null) {
      if (!identical(hit, _edits.selected)) _edits.select(hit);
      if (hit is TextItem) _textFocus.requestFocus();
    } else if (_edits.selected != null) {
      _edits.select(null);
    } else if (!_signing) {
      unawaited(_startText(place.page, place.at));
    }
    return true;
  }

  Future<void> _startText(PdfPage page, Offset at) async {
    if (!_replace) {
      // Ordinary print on A4, and the same share of the page on other sizes, such as photos.
      final size = (page.width / 50).clamp(8.0, 36.0).roundToDouble();
      // The finger points at the middle of the first line.
      final top = (at.dy - size * TextItem.lineHeight / 2).clamp(0.0, page.height - size * TextItem.lineHeight);
      _addText(
        TextItem(page.pageNumber, place: Offset(at.dx, top), width: _roomFrom(page, at.dx), text: '', size: size),
      );
      return;
    }
    final lines = await (_lines[page.pageNumber] ??= readLines(_controller.document, page.pageNumber));
    final line = lines.where((line) => line.box.inflate(3).contains(at)).firstOrNull;
    // Without text, as on a scan, a box is put where the finger is, for the user to fit.
    final area = line == null
        ? Rect.fromCenter(
            center: at,
            width: page.width * 0.35,
            height: page.width * 0.03,
          ).intersect(Offset.zero & Size(page.width, page.height))
        : line.box.inflate(1);
    final colour = await paperColour(page, area);
    if (!mounted || _edits.selected != null) return;
    if (line == null) {
      _addText(
        TextItem(
          page.pageNumber,
          place: area.topLeft,
          width: _roomFrom(page, area.left),
          text: '',
          fitsCover: true,
        ).withCover(area, colour),
      );
      return;
    }
    final readable = line.readable && _missing(line.text) == null;
    final size = line.size.clamp(TextItem.smallest, TextItem.largest);
    _addText(
      TextItem(
        page.pageNumber,
        place: line.start - Offset(0, size * TextItem.ascent),
        width: _roomFrom(page, line.start.dx),
        text: readable ? line.text : '',
        size: size,
        bold: line.bold,
        colour: line.colour,
        cover: (area: area, colour: colour),
      ),
    );
  }

  /// New lines start only near the right edge of the page.
  double _roomFrom(PdfPage page, double left) => (page.width - left - 12).clamp(48.0, page.width);

  void _addText(TextItem item) {
    _edits.add(item);
    _textFocus.requestFocus();
    _settled?.cancel();
    _settled = Timer(const Duration(milliseconds: 350), _showSelected);
  }

  Future<void> _matchPaper() async {
    final item = _edits.selected;
    if (item is! TextItem || item.cover == null) return;
    final area = item.cover!.area;
    final colour = await paperColour(_controller.document.pages[item.page - 1], area);
    final now = _edits.selected;
    if (!mounted || now is! TextItem || now.cover?.area != area || now.cover!.colour == colour) return;
    // Belongs to the movement of the corner that has just ended.
    _edits.adjust(now.copyWith(cover: (area: area, colour: colour)));
  }

  /// Puts the signature in the middle of what is seen of the page.
  void _placeSignature(Signature signature) {
    final page = _controller.document.pages[_page - 1];
    final layout = _controller.layout.pageLayouts[_page - 1];
    final scale = page.width / layout.width;
    final seen = _controller.visibleRect.intersect(layout);
    final middle = seen.isEmpty ? Offset(page.width, page.height) / 2 : (seen.center - layout.topLeft) * scale;
    // About as wide as a signature on paper.
    var size = Size(page.width * 0.3, page.width * 0.3 / signature.shape);
    if (size.height > page.height * 0.2) size = Size(page.height * 0.2 * signature.shape, page.height * 0.2);
    final area = Rect.fromCenter(center: middle, width: size.width, height: size.height);
    _edits.add(SignatureItem(_page, area: area, signature: signature), keep: true);
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    _edits.select(null);
    setState(() => _busy = true);
    try {
      final saved = await saveEdited(
        l10n,
        widget.library,
        widget.item.copyWith(lastPage: _page),
        (target) => writeItems(
          source: PageSource(widget.item.path, password: widget.password),
          items: _edits.finished,
          fonts: _fonts!,
          target: target,
        ),
      );
      if (!widget.item.ownsFile) _message(l10n.savedToLibrary(saved.name));
      if (mounted) Navigator.pop(context, saved);
    } on Exception {
      _message(l10n.changesFailed);
    } finally {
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
        body: AbsorbPointer(
          absorbing: _busy,
          child: Column(
            children: [
              Expanded(child: _viewer()),
              ListenableBuilder(listenable: _edits, builder: (context, _) => _panel(l10n)),
            ],
          ),
        ),
      ),
    );
  }

  AppBar _appBar(AppLocalizations l10n) => AppBar(
    leading: IconButton(tooltip: l10n.close, onPressed: _busy ? null : _leave, icon: const Icon(Icons.close)),
    title: Text(
      _signing ? l10n.sign : l10n.editText,
      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
    ),
    actions: [
      IconButton(
        tooltip: l10n.undo,
        onPressed: _busy || !_edits.canUndo ? null : _edits.undo,
        icon: const Icon(Icons.undo),
      ),
      const SizedBox(width: 4),
      FilledButton(onPressed: _busy || !_canSave ? null : _save, child: Text(l10n.save)),
      const SizedBox(width: 12),
    ],
    bottom: PreferredSize(
      preferredSize: const Size.fromHeight(3),
      child: _busy ? const LinearProgressIndicator(minHeight: 3) : const SizedBox(height: 3),
    ),
  );

  Widget _viewer() => PdfViewer(
    _documentRef,
    controller: _controller,
    initialPageNumber: widget.firstPage,
    params: PdfViewerParams(
      backgroundColor: AppColors.of(context).canvas,
      // Otherwise the viewer takes the keyboard back from the text that a tap has just opened.
      keyHandlerParams: const PdfViewerKeyHandlerParams(canRequestFocus: false),
      textSelectionParams: const PdfTextSelectionParams(enabled: false),
      onPageChanged: (page) => _page = page ?? _page,
      onViewerReady: (_, _) {
        if (widget.signature case final signature? when _edits.items.isEmpty) _placeSignature(signature);
      },
      onGeneralTap: (_, _, details) => _onTap(details),
      pageOverlaysBuilder: (context, _, page) => [
        Positioned.fill(
          child: PageItemsLayer(page: page, edits: _edits, onCoverResized: () => unawaited(_matchPaper())),
        ),
      ],
    ),
  );

  Widget _panel(AppLocalizations l10n) {
    final colors = AppColors.of(context);
    final item = _edits.selected;
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    final muted = TextStyle(fontSize: 14, color: colors.muted);
    return Material(
      color: colors.surface,
      child: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!_signing && item == null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: SegmentedButton<bool>(
                        showSelectedIcon: false,
                        segments: [
                          ButtonSegment(value: true, label: Text(l10n.coverAndReplace)),
                          ButtonSegment(value: false, label: Text(l10n.newText)),
                        ],
                        selected: {_replace},
                        onSelectionChanged: (choice) => setState(() => _replace = choice.single),
                      ),
                    ),
                  switch (item) {
                    final TextItem item => TextPanel(
                      item: item,
                      text: _text,
                      focus: _textFocus,
                      missing: _missing(item.text),
                      onChange: _edits.change,
                      onDelete: _edits.removeSelected,
                    ),
                    SignatureItem() => Row(
                      children: [
                        Expanded(child: Text(l10n.signatureMoveHint, style: muted)),
                        IconButton(
                          tooltip: l10n.delete,
                          onPressed: _edits.removeSelected,
                          icon: const Icon(Icons.delete_outline),
                        ),
                      ],
                    ),
                    null => Text(
                      _signing
                          ? l10n.signatureSelectHint
                          : _replace
                          ? l10n.replaceHint
                          : l10n.newTextHint,
                      style: muted,
                    ),
                  },
                  if (item is TextItem && item.cover != null && !typing)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(l10n.oldTextStays, style: muted),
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
