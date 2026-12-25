import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';

import '../downloads/catalog.dart';
import '../downloads/download_store.dart';
import '../engine/pdf_forms.dart';
import '../forms/form_screen.dart';
import '../l10n/app_localizations.dart';
import '../library/library_store.dart';
import '../edit/edit_screen.dart';
import '../edit/sign_sheet.dart';
import '../engine/old_fonts.dart';
import '../engine/page_items.dart';
import '../engine/pdf_pages.dart';
import '../export/export_sheet.dart';
import '../markup/markup_screen.dart';
import '../markup/page_place.dart';
import '../ocr/read_text_screen.dart';
import '../ocr/read_text_sheet.dart';
import '../ocr/reading_job.dart';
import '../ocr/sinhala_reader.dart';
import '../ocr/tesseract_reader.dart';
import '../pages/page_editor_screen.dart';
import '../theme.dart';
import '../widgets/page_number_dialog.dart';
import '../widgets/password_dialog.dart';
import 'search_pattern.dart';

enum _ReaderAction { fillForm, editText, sign, readText, editPages, export }

class ReaderScreen extends StatefulWidget {
  const ReaderScreen({
    super.key,
    required this.item,
    required this.library,
    required this.downloads,
    this.offerForm = true,
  });

  final LibraryItem item;
  final LibraryStore library;
  final DownloadStore downloads;

  /// Whether to point out that the document is a form.
  final bool offerForm;

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  final _controller = PdfViewerController();
  late final _searcher = PdfTextSearcher(_controller)..addListener(_refresh);
  final _searchText = TextEditingController();
  final _searchFocus = FocusNode();
  late final _documentRef = PdfDocumentRefFile(widget.item.path, passwordProvider: _askPassword);
  late final _page = ValueNotifier<int>(widget.item.lastPage);

  PdfDocument? _document;
  Timer? _savePage;
  bool _searching = false;
  bool _oldFont = false;
  bool _form = false;
  bool _formHint = false;
  bool _showPages = true;
  int _passwordAttempts = 0;
  String? _password;

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    if (_savePage?.isActive ?? false) {
      _savePage!.cancel();
      unawaited(widget.library.setLastPage(widget.item.id, _page.value));
    }
    _searcher.dispose();
    _searchText.dispose();
    _searchFocus.dispose();
    _page.dispose();
    super.dispose();
  }

  Future<String?> _askPassword() async {
    if (!mounted) return null;
    final password = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PasswordDialog(name: widget.item.name, wrong: _passwordAttempts > 0),
    );
    _passwordAttempts++;
    _password = password;
    if (password == null && mounted) Navigator.of(context).maybePop();
    return password;
  }

  void _onPageChanged(int? page) {
    if (page == null || _document == null) return;
    _page.value = page;
    _savePage?.cancel();
    _savePage = Timer(const Duration(milliseconds: 600), () => widget.library.setLastPage(widget.item.id, page));
  }

  void _openSearch() {
    setState(() => _searching = true);
    _searchFocus.requestFocus();
  }

  void _closeSearch() {
    _searcher.resetTextSearch();
    _searchText.clear();
    setState(() => _searching = false);
  }

  void _goTo(int page) => unawaited(_controller.goToPage(pageNumber: page));

  Future<void> _askPage(int total) async {
    final page = await showDialog<int>(
      context: context,
      builder: (_) => PageNumberDialog(title: AppLocalizations.of(context).goToPage, total: total),
    );
    if (page != null) _goTo(page);
  }

  Future<void> _pagesSheet(PdfDocument document) async {
    final page = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => FractionallySizedBox(
        heightFactor: 0.85,
        child: _PageGrid(document: document, current: _page.value, onSelected: (page) => Navigator.pop(context, page)),
      ),
    );
    if (page != null) _goTo(page);
  }

  Future<void> _editPages(AppLocalizations l10n) async {
    if (!(_document?.permissions?.allowsDocumentAssembly ?? true)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.pagesProtected)));
      return;
    }
    final saved = await Navigator.of(context).push(
      MaterialPageRoute<LibraryItem>(
        builder: (_) => PageEditorScreen(
          name: widget.item.name,
          source: PageSource(widget.item.path, password: _password),
          library: widget.library,
        ),
      ),
    );
    if (saved != null) await _switchTo(saved);
  }

  Future<void> _markUp(AppLocalizations l10n) async {
    if (!(_document?.permissions?.allowsModifyAnnotations ?? true)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.marksProtected)));
      return;
    }
    final saved = await Navigator.of(context).push(
      MaterialPageRoute<LibraryItem>(
        builder: (_) =>
            MarkupScreen(item: widget.item, library: widget.library, firstPage: _page.value, password: _password),
      ),
    );
    if (saved != null) await _switchTo(saved);
  }

  /// Looks at the first pages only, so that a long document opens just as fast.
  Future<void> _checkFonts(PdfDocument document) async {
    try {
      for (final page in document.pages.take(3)) {
        if (!mounted) return;
        if (await usesOldSinhalaFont(document, page)) {
          if (mounted) setState(() => _oldFont = true);
          return;
        }
      }
    } on Exception {
      // The document was closed, or a page is damaged. The hint is not needed then.
    }
  }

  Future<void> _checkForm(PdfDocument document) async {
    if (await hasForm(document) && mounted) {
      setState(() {
        _form = true;
        _formHint = widget.offerForm;
      });
    }
  }

  Widget _formBanner(AppLocalizations l10n) => MaterialBanner(
    content: Text(l10n.formFound),
    actions: [
      TextButton(onPressed: () => setState(() => _formHint = false), child: Text(l10n.notNow)),
      TextButton(onPressed: () => unawaited(_fillForm(l10n)), child: Text(l10n.fillIn)),
    ],
  );

  Widget _oldFontHint(AppLocalizations l10n) => MaterialBanner(
    content: Text(l10n.oldFontHint),
    actions: [
      TextButton(onPressed: () => setState(() => _oldFont = false), child: Text(l10n.notNow)),
      TextButton(
        onPressed: () {
          setState(() => _oldFont = false);
          unawaited(_readText(l10n));
        },
        child: Text(l10n.readText),
      ),
    ],
  );

  bool get _mayChangeContents {
    const bit = 8;
    final permissions = _document?.permissions;
    return permissions == null || permissions.permissions & bit != 0;
  }

  Future<void> _fillForm(AppLocalizations l10n) async {
    const filling = 1 << 8, annotating = 1 << 5;
    final permissions = _document?.permissions;
    if (permissions != null && permissions.permissions & (filling | annotating) == 0) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.formProtected)));
      return;
    }
    setState(() => _formHint = false);
    final saved = await Navigator.of(context).push(
      MaterialPageRoute<LibraryItem>(
        builder: (_) =>
            FormScreen(item: widget.item, library: widget.library, firstPage: _page.value, password: _password),
      ),
    );
    if (saved != null) await _switchTo(saved);
  }

  Future<void> _edit(AppLocalizations l10n, [Signature? signature]) async {
    if (!_mayChangeContents) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.editProtected)));
      return;
    }
    final saved = await Navigator.of(context).push(
      MaterialPageRoute<LibraryItem>(
        builder: (_) => EditScreen(
          item: widget.item,
          library: widget.library,
          firstPage: _page.value,
          password: _password,
          signature: signature,
        ),
      ),
    );
    if (saved != null) await _switchTo(saved);
  }

  Future<void> _sign(AppLocalizations l10n) async {
    final signature = await showModalBottomSheet<Signature>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => const SignSheet(),
    );
    if (signature != null && mounted) await _edit(l10n, signature);
  }

  Future<void> _readText(AppLocalizations l10n) async {
    if (!(_document?.permissions?.allowsCopying ?? true) || !_mayChangeContents) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.textProtected)));
      return;
    }
    final page = _page.value;
    final choice = await showModalBottomSheet<ReadingChoice>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => ReadTextSheet(downloads: widget.downloads, page: page, pageCount: _document!.pages.length),
    );
    if (choice == null || !mounted) return;
    final model = widget.downloads.path(sinhalaModel);
    final saved = await Navigator.of(context).push(
      MaterialPageRoute<LibraryItem>(
        builder: (_) => ReadTextScreen(
          showTimes: model != null,
          item: widget.item,
          library: widget.library,
          job: ReadingJob(
            source: PageSource(widget.item.path, password: _password),
            openReader: () {
              final folder = widget.downloads.directory.path;
              final languages = [for (final language in choice.languages) language.id];
              return model != null && choice.languages.contains(sinhala)
                  ? SinhalaReader.open(model, folder, languages)
                  : TesseractReader.open(folder, languages);
            },
            onlyPage: choice.allPages ? null : page,
          ),
        ),
      ),
    );
    if (saved != null) await _switchTo(saved);
  }

  /// Shows a new version of the document in place of this one.
  Future<void> _switchTo(LibraryItem item) async {
    if (!mounted) return;
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) =>
            ReaderScreen(item: item, library: widget.library, downloads: widget.downloads, offerForm: false),
      ),
    );
  }

  Future<void> _export(AppLocalizations l10n) async {
    final document = _document;
    if (document == null) return;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => ExportSheet(
        source: PageSource(widget.item.path, password: _password),
        name: p.basenameWithoutExtension(widget.item.name),
        page: _page.value,
        pageCount: document.pages.length,
        mayCopy: document.permissions?.allowsCopying ?? true,
      ),
    );
    if (saved ?? false) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.exported)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = AppColors.of(context);
    final wide = MediaQuery.sizeOf(context).width >= tabletWidth;
    final document = _document;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): _openSearch,
        if (_searching) const SingleActivator(LogicalKeyboardKey.escape): _closeSearch,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: colors.canvas,
          appBar: _searching ? _searchBar(l10n, colors) : _titleBar(l10n, wide),
          body: Row(
            children: [
              if (wide && _showPages && document != null) ...[
                ColoredBox(
                  color: colors.surface,
                  child: SizedBox(
                    width: 156,
                    child: ValueListenableBuilder(
                      valueListenable: _page,
                      builder: (context, page, _) => _PageStrip(document: document, current: page, onSelected: _goTo),
                    ),
                  ),
                ),
                VerticalDivider(color: colors.line),
              ],
              Expanded(
                child: Column(
                  children: [
                    if (_oldFont) _oldFontHint(l10n),
                    if (_formHint) _formBanner(l10n),
                    Expanded(child: _viewer(l10n, colors)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _viewer(AppLocalizations l10n, AppColors colors) {
    return PdfViewer(
      _documentRef,
      controller: _controller,
      initialPageNumber: widget.item.lastPage,
      params: PdfViewerParams(
        backgroundColor: colors.canvas,
        pagePaintCallbacks: [_searcher.pageTextMatchPaintCallback],
        onPageChanged: _onPageChanged,
        onGeneralTap: (context, controller, details) {
          if (details.type == PdfViewerGeneralTapType.tap) {
            unawaited(showNoteAt(context, controller, details.documentPosition));
          }
          // The viewer still handles the tap itself, for example to end a text selection.
          return false;
        },
        onViewerReady: (document, _) {
          setState(() => _document = document);
          unawaited(_checkFonts(document));
          unawaited(_checkForm(document));
        },
        errorBannerBuilder: (context, error, _, _) => ColoredBox(
          color: colors.canvas,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                error is PdfPasswordException ? l10n.lockedTitle : l10n.cannotOpen,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 17),
              ),
            ),
          ),
        ),
        viewerOverlayBuilder: (context, size, _) => [
          PdfViewerScrollThumb(
            controller: _controller,
            thumbSize: const Size(44, 44),
            thumbBuilder: (context, thumbSize, page, controller) => DecoratedBox(
              decoration: BoxDecoration(
                color: colors.surface,
                border: Border.all(color: colors.line),
                borderRadius: const BorderRadius.horizontal(left: Radius.circular(12)),
              ),
              child: Icon(Icons.unfold_more, color: colors.muted),
            ),
          ),
          if (_document case final document?)
            Positioned(
              left: 0,
              right: 0,
              bottom: 20 + MediaQuery.paddingOf(context).bottom,
              child: Center(
                child: ValueListenableBuilder(
                  valueListenable: _page,
                  builder: (context, page, _) => FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: colors.surface,
                      foregroundColor: colors.ink,
                      side: BorderSide(color: colors.line),
                      minimumSize: const Size(64, 44),
                    ),
                    onPressed: () => _askPage(document.pages.length),
                    child: Text(l10n.pagePosition(page, document.pages.length)),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  AppBar _titleBar(AppLocalizations l10n, bool wide) {
    final document = _document;
    return AppBar(
      leading: IconButton(
        tooltip: l10n.back,
        onPressed: () => Navigator.of(context).maybePop(),
        icon: const Icon(Icons.arrow_back),
      ),
      title: Text(widget.item.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
      actions: [
        IconButton(
          tooltip: l10n.pages,
          isSelected: wide && _showPages,
          onPressed: document == null
              ? null
              : () => wide ? setState(() => _showPages = !_showPages) : unawaited(_pagesSheet(document)),
          icon: const Icon(Icons.grid_view_outlined),
        ),
        IconButton(
          tooltip: l10n.searchDocument,
          onPressed: document == null ? null : _openSearch,
          icon: const Icon(Icons.search),
        ),
        IconButton(
          tooltip: l10n.markUp,
          onPressed: document == null ? null : () => unawaited(_markUp(l10n)),
          icon: const Icon(Icons.edit_outlined),
        ),
        PopupMenuButton<_ReaderAction>(
          tooltip: l10n.moreOptions,
          enabled: document != null,
          onSelected: (action) => switch (action) {
            _ReaderAction.fillForm => unawaited(_fillForm(l10n)),
            _ReaderAction.editText => unawaited(_edit(l10n)),
            _ReaderAction.sign => unawaited(_sign(l10n)),
            _ReaderAction.readText => unawaited(_readText(l10n)),
            _ReaderAction.editPages => unawaited(_editPages(l10n)),
            _ReaderAction.export => unawaited(_export(l10n)),
          },
          itemBuilder: (context) => [
            if (_form) PopupMenuItem(value: _ReaderAction.fillForm, child: Text(l10n.fillForm)),
            PopupMenuItem(value: _ReaderAction.editText, child: Text(l10n.editText)),
            PopupMenuItem(value: _ReaderAction.sign, child: Text(l10n.sign)),
            PopupMenuItem(value: _ReaderAction.readText, child: Text(l10n.readText)),
            PopupMenuItem(value: _ReaderAction.editPages, child: Text(l10n.editPages)),
            PopupMenuItem(value: _ReaderAction.export, child: Text(l10n.export)),
          ],
        ),
        const SizedBox(width: 4),
      ],
    );
  }

  AppBar _searchBar(AppLocalizations l10n, AppColors colors) {
    final total = _searcher.matches.length;
    final index = _searcher.currentIndex;
    final status = switch ((_searchText.text.isEmpty, total)) {
      (true, _) => '',
      (_, 0) => _searcher.isSearchComplete ? l10n.noMatches : '',
      _ => l10n.matchPosition((index ?? 0) + 1, total),
    };
    return AppBar(
      leading: IconButton(tooltip: l10n.closeSearch, onPressed: _closeSearch, icon: const Icon(Icons.close)),
      titleSpacing: 0,
      title: TextField(
        controller: _searchText,
        focusNode: _searchFocus,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: l10n.searchDocument,
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
        ),
        onChanged: (text) =>
            text.trim().isEmpty ? _searcher.resetTextSearch() : _searcher.startTextSearch(searchPattern(text)),
        onSubmitted: (_) {
          if (total > 0) unawaited(_searcher.goToNextMatch());
          _searchFocus.requestFocus();
        },
      ),
      actions: [
        Center(
          child: Text(status, style: TextStyle(fontSize: 14, color: colors.muted)),
        ),
        IconButton(
          tooltip: l10n.previousMatch,
          onPressed: total == 0 ? null : () => unawaited(_searcher.goToPrevMatch()),
          icon: const Icon(Icons.keyboard_arrow_up),
        ),
        IconButton(
          tooltip: l10n.nextMatch,
          onPressed: total == 0 ? null : () => unawaited(_searcher.goToNextMatch()),
          icon: const Icon(Icons.keyboard_arrow_down),
        ),
      ],
    );
  }
}

/// One page picture with its number. Pages are drawn only while they are on screen.
class _PageTile extends StatelessWidget {
  const _PageTile({required this.document, required this.page, required this.selected, required this.onSelected});

  final PdfDocument document;
  final int page;
  final bool selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final size = document.pages[page - 1];
    return Semantics(
      button: true,
      selected: selected,
      label: AppLocalizations.of(context).pagePosition(page, document.pages.length),
      excludeSemantics: true,
      child: InkWell(
        onTap: () => onSelected(page),
        child: Column(
          children: [
            Expanded(
              child: AspectRatio(
                aspectRatio: size.width / size.height,
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    border: Border.all(color: selected ? colors.primary : colors.line, width: selected ? 3 : 1),
                  ),
                  child: PdfPageView(
                    document: document,
                    pageNumber: page,
                    maximumDpi: 72,
                    decoration: const BoxDecoration(color: Colors.white),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text('$page', style: TextStyle(fontWeight: selected ? FontWeight.w700 : FontWeight.w500)),
          ],
        ),
      ),
    );
  }
}

class _PageStrip extends StatefulWidget {
  const _PageStrip({required this.document, required this.current, required this.onSelected});

  final PdfDocument document;
  final int current;
  final ValueChanged<int> onSelected;

  @override
  State<_PageStrip> createState() => _PageStripState();
}

class _PageStripState extends State<_PageStrip> {
  static const _extent = 196.0;
  late final _scroll = ScrollController(initialScrollOffset: (widget.current - 1) * _extent);

  @override
  void didUpdateWidget(_PageStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.current == widget.current || !_scroll.hasClients) return;
    final position = _scroll.position;
    final top = (widget.current - 1) * _extent;
    // Follow the reader only when its page has left the strip.
    if (top < position.pixels || top + _extent > position.pixels + position.viewportDimension) {
      _scroll.jumpTo(top.clamp(0.0, position.maxScrollExtent));
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListView.builder(
    controller: _scroll,
    itemExtent: _extent,
    itemCount: widget.document.pages.length,
    itemBuilder: (context, index) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: _PageTile(
        document: widget.document,
        page: index + 1,
        selected: widget.current == index + 1,
        onSelected: widget.onSelected,
      ),
    ),
  );
}

class _PageGrid extends StatelessWidget {
  const _PageGrid({required this.document, required this.current, required this.onSelected});

  final PdfDocument document;
  final int current;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) => GridView.builder(
    padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: 3,
      mainAxisExtent: 184,
      crossAxisSpacing: 14,
      mainAxisSpacing: 16,
    ),
    itemCount: document.pages.length,
    itemBuilder: (context, index) =>
        _PageTile(document: document, page: index + 1, selected: current == index + 1, onSelected: onSelected),
  );
}
