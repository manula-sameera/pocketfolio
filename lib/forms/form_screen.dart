import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../engine/form_field.dart';
import '../engine/pdf_forms.dart';
import '../engine/pdf_pages.dart';
import '../engine/text/shaper.dart';
import '../engine/text/text_fonts.dart';
import '../l10n/app_localizations.dart';
import '../library/library_store.dart';
import '../library/save_edited.dart';
import '../markup/page_place.dart';
import '../theme.dart';
import '../widgets/discard_dialog.dart';
import 'form_answers.dart';
import 'form_layer.dart';

/// Fills in a form. Closes with the saved document, or null if nothing was saved.
class FormScreen extends StatefulWidget {
  const FormScreen({super.key, required this.item, required this.library, required this.firstPage, this.password});

  final LibraryItem item;
  final LibraryStore library;
  final int firstPage;
  final String? password;

  @override
  State<FormScreen> createState() => _FormScreenState();
}

class _FormScreenState extends State<FormScreen> with WidgetsBindingObserver {
  final _controller = PdfViewerController();
  final _text = TextEditingController();
  final _textFocus = FocusNode();
  late final _source = PageSource(widget.item.path, password: widget.password);
  late final _documentRef = PdfDocumentRefFile(widget.item.path, passwordProvider: () => widget.password);
  late int _page = widget.firstPage;
  FormAnswers? _answers;
  TextFonts? _fonts;
  Shaper? _shaper;
  Timer? _settled;
  FormEntry? _selected;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _settled?.cancel();
    _shaper?.dispose();
    _answers?.dispose();
    _text.dispose();
    _textFocus.dispose();
    super.dispose();
  }

  /// The keyboard has opened or closed, or the window has a new size.
  @override
  void didChangeMetrics() => _showSoon();

  Future<void> _load() async {
    try {
      final fonts = await loadTextFonts();
      final entries = await readForm(_source);
      if (!mounted) return;
      setState(() {
        _fonts = fonts;
        _shaper = Shaper(fonts.regular);
        _answers = FormAnswers(entries)..addListener(_onAnswers);
      });
    } on Exception {
      if (mounted) _message(AppLocalizations.of(context).formFailed);
    }
  }

  void _message(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  /// Keeps the text field the same as the selected answer, also after an undo.
  void _onAnswers() {
    setState(() {});
    final entry = _selected;
    if (entry == null) return;
    final text = _answers!.of(entry).text;
    if (text != _text.text) {
      _text.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
  }

  void _select(FormEntry? entry) {
    _answers!.endStep();
    setState(() => _selected = entry);
    _onAnswers();
    if (entry != null && _types(entry)) {
      _textFocus.requestFocus();
      _text.selection = TextSelection(baseOffset: 0, extentOffset: _text.text.length);
    } else {
      _textFocus.unfocus();
    }
    _showSoon();
  }

  static bool _types(FormEntry entry) => entry.kind == FieldKind.text || entry.canType;

  void _step(int by) {
    final entries = _answers!.entries;
    final now = _selected == null ? (by > 0 ? -1 : 0) : entries.indexOf(_selected!);
    _select(entries[(now + by) % entries.length]);
  }

  void _showSoon() {
    _settled?.cancel();
    _settled = Timer(const Duration(milliseconds: 350), () {
      final entry = _selected;
      if (!mounted || entry == null) return;
      showOnPage(_controller, entry.page, entry.area, textSize: entry.area.height.clamp(6, 11).toDouble());
    });
  }

  bool _onTap(PdfViewerGeneralTapHandlerDetails details) {
    final answers = _answers;
    if (details.type != PdfViewerGeneralTapType.tap || _busy || answers == null) return false;
    final place = placeOnPage(_controller, details.documentPosition);
    if (place == null) return true;
    final onPage = answers.entries.where((entry) => entry.page == place.page.pageNumber);
    // Boxes can be tiny and close together, so the nearest one counts.
    double distance(FormEntry entry) {
      final area = entry.area;
      return (place.at - Offset(place.at.dx.clamp(area.left, area.right), place.at.dy.clamp(area.top, area.bottom)))
          .distance;
    }

    final near = onPage.where((entry) => distance(entry) < 8).toList()
      ..sort((a, b) => distance(a).compareTo(distance(b)));
    final hit = near.firstOrNull;
    if (hit != null && (hit.kind == FieldKind.checkbox || hit.kind == FieldKind.radio)) answers.tick(hit);
    _select(hit);
    return true;
  }

  bool get _canSave =>
      !_busy &&
      (_answers?.changed ?? false) &&
      _answers!.given.values.every((answer) => _shaper!.missing(answer.text) == null);

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    _textFocus.unfocus();
    setState(() => _busy = true);
    try {
      final saved = await saveEdited(
        l10n,
        widget.library,
        widget.item.copyWith(lastPage: _page),
        (target) => fillForm(
          source: _source,
          answers: {
            // Choosing one round button already clears the others.
            for (final MapEntry(key: entry, value: answer) in _answers!.given.entries)
              if (entry.kind != FieldKind.radio || answer.ticked) entry: answer,
          },
          font: _fonts!.regular,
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
    if ((_answers?.changed ?? false) && !await confirmDiscard(context)) return;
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
        appBar: _appBar(l10n),
        body: AbsorbPointer(
          absorbing: _busy,
          child: Column(
            children: [
              Expanded(child: _viewer()),
              if (_answers case final answers?) _panel(l10n, answers),
            ],
          ),
        ),
      ),
    );
  }

  AppBar _appBar(AppLocalizations l10n) => AppBar(
    leading: IconButton(tooltip: l10n.close, onPressed: _busy ? null : _leave, icon: const Icon(Icons.close)),
    title: Text(l10n.fillForm, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
    actions: [
      IconButton(
        tooltip: l10n.undo,
        onPressed: _busy || !(_answers?.canUndo ?? false) ? null : _answers!.undo,
        icon: const Icon(Icons.undo),
      ),
      const SizedBox(width: 4),
      FilledButton(onPressed: _canSave ? _save : null, child: Text(l10n.save)),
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
      // Otherwise the viewer takes the keyboard back from the field that a tap has just opened.
      keyHandlerParams: const PdfViewerKeyHandlerParams(canRequestFocus: false),
      textSelectionParams: const PdfTextSelectionParams(enabled: false),
      onPageChanged: (page) => _page = page ?? _page,
      onGeneralTap: (_, _, details) => _onTap(details),
      pageOverlaysBuilder: (context, _, page) => [
        if (_answers case final answers?)
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: FormPainter(
                  answers: answers,
                  page: page.pageNumber,
                  pageWidth: page.width,
                  selected: _selected,
                ),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _panel(AppLocalizations l10n, FormAnswers answers) {
    final colors = AppColors.of(context);
    final entry = _selected;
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
              child: answers.entries.isEmpty
                  ? Text(l10n.noFields, style: muted)
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (entry != null) ...[
                          Padding(padding: const EdgeInsets.only(bottom: 10), child: _editor(l10n, answers, entry)),
                        ],
                        Row(
                          children: [
                            Expanded(
                              child: entry == null
                                  ? Text(l10n.formHint, style: muted)
                                  : Text(
                                      l10n.fieldNumber(answers.entries.indexOf(entry) + 1, answers.entries.length),
                                      style: muted,
                                    ),
                            ),
                            const SizedBox(width: 12),
                            OutlinedButton(
                              onPressed: entry == null ? null : () => _step(-1),
                              child: Text(l10n.previous),
                            ),
                            const SizedBox(width: 8),
                            FilledButton(onPressed: () => _step(1), child: Text(l10n.next)),
                          ],
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _editor(AppLocalizations l10n, FormAnswers answers, FormEntry entry) {
    final answer = answers.of(entry);
    if (entry.kind == FieldKind.checkbox || entry.kind == FieldKind.radio) {
      return CheckboxListTile(
        value: answer.ticked,
        onChanged: (_) => answers.tick(entry),
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: Text(entry.label, maxLines: 2, overflow: TextOverflow.ellipsis),
      );
    }
    if (!_types(entry)) {
      return DropdownButtonFormField<String>(
        key: ValueKey((entry, answer.text)),
        initialValue: entry.options.contains(answer.text) ? answer.text : null,
        isExpanded: true,
        decoration: InputDecoration(labelText: entry.label, isDense: true, border: const OutlineInputBorder()),
        items: [
          for (final option in {...entry.options})
            DropdownMenuItem(
              value: option,
              child: Text(option, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (option) => answers.setText(entry, option!),
      );
    }
    final missing = _shaper!.missing(answer.text);
    return TextField(
      controller: _text,
      focusNode: _textFocus,
      minLines: 1,
      maxLines: entry.multiline ? 3 : 1,
      inputFormatters: [
        // The form counts a Sinhala letter and its signs separately.
        if (entry.maxLength > 0)
          TextInputFormatter.withFunction((old, now) => now.text.length > entry.maxLength ? old : now),
      ],
      keyboardType: entry.multiline ? TextInputType.multiline : TextInputType.text,
      textInputAction: entry.multiline ? TextInputAction.newline : TextInputAction.next,
      onSubmitted: (_) => _step(1),
      decoration: InputDecoration(
        labelText: entry.label,
        isDense: true,
        border: const OutlineInputBorder(),
        errorText: missing == null ? null : l10n.missingLetter(missing),
        errorMaxLines: 2,
        suffixIcon: entry.options.isEmpty
            ? null
            : PopupMenuButton<String>(
                tooltip: l10n.showOptions,
                icon: const Icon(Icons.arrow_drop_down),
                onSelected: (option) => answers.setText(entry, option),
                itemBuilder: (_) => [
                  for (final option in entry.options) PopupMenuItem(value: option, child: Text(option)),
                ],
              ),
      ),
      onChanged: (text) => answers.setText(entry, text.replaceAll('\t', ' '), step: entry),
    );
  }
}
