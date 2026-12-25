import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../downloads/catalog.dart';
import '../downloads/download_store.dart';
import '../downloads/downloads_screen.dart';
import '../l10n/app_localizations.dart';
import '../theme.dart';
import '../widgets/file_size.dart';

typedef ReadingChoice = ({List<DownloadItem> languages, bool allPages});

/// Asks what to read, and downloads the missing languages first.
class ReadTextSheet extends StatefulWidget {
  const ReadTextSheet({super.key, required this.downloads, required this.page, required this.pageCount});

  final DownloadStore downloads;

  /// The page on screen.
  final int page;
  final int pageCount;

  @override
  State<ReadTextSheet> createState() => _ReadTextSheetState();
}

class _ReadTextSheetState extends State<ReadTextSheet> {
  // Both languages, because many Sinhala pages have English words and numbers too.
  late final Set<DownloadItem> _chosen = widget.downloads.items.toSet();
  bool _allPages = true;
  bool _waiting = false;

  /// The files being fetched. They stay in the total when they are ready.
  List<DownloadItem> _fetching = const [];
  bool _failed = false;

  List<DownloadItem> get _missing => [
    for (final item in widget.downloads.items)
      if (_chosen.contains(item) && !widget.downloads.isReady(item)) item,
  ];

  double _part(DownloadItem item) => widget.downloads.isReady(item) ? 1 : widget.downloads.progress(item) ?? 0;

  Future<void> _start() async {
    // Sinhala first, so that a mixed page is read as Sinhala with English words.
    final languages = [
      for (final item in widget.downloads.items.reversed)
        if (_chosen.contains(item)) item,
    ];
    final missing = _missing;
    if (missing.isNotEmpty) {
      setState(() {
        _waiting = true;
        _fetching = missing;
        _failed = false;
      });
      final results = await Future.wait([for (final item in missing) widget.downloads.download(item)]);
      if (!mounted) return;
      setState(() => _waiting = false);
      if (results.contains(false)) {
        setState(() => _failed = true);
        return;
      }
    }
    Navigator.pop<ReadingChoice>(context, (languages: languages, allPages: _allPages));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = AppColors.of(context);
    Widget heading(String text) => Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600));
    return ListenableBuilder(
      listenable: widget.downloads,
      builder: (context, _) {
        final missing = _waiting ? _fetching : _missing;
        final size = missing.fold(0, (sum, item) => sum + item.bytes);
        final progress = size == 0 ? null : missing.fold(0.0, (sum, item) => sum + _part(item) * item.bytes) / size;
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            spacing: 16,
            children: [
              Text(
                l10n.readTextOn(_allPages ? widget.pageCount : 1),
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
              ),
              if (widget.pageCount > 1)
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(minimumSize: WidgetStatePropertyAll(Size(0, 48))),
                  segments: [
                    ButtonSegment(value: true, label: Text(l10n.allPages)),
                    ButtonSegment(value: false, label: Text(l10n.onlyPage(widget.page))),
                  ],
                  selected: {_allPages},
                  onSelectionChanged: _waiting ? null : (value) => setState(() => _allPages = value.single),
                ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  heading(l10n.languagesOnPage),
                  Text(l10n.languagesHint, style: TextStyle(fontSize: 14.5, color: colors.muted)),
                ],
              ),
              Row(
                spacing: 10,
                children: [
                  for (final item in widget.downloads.items)
                    Expanded(
                      child: CheckboxListTile(
                        value: _chosen.contains(item),
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: BorderSide(
                            color: _chosen.contains(item) ? colors.primary : colors.line,
                            width: _chosen.contains(item) ? 2 : 1,
                          ),
                        ),
                        title: Text(downloadName(l10n, item), style: const TextStyle(fontWeight: FontWeight.w600)),
                        onChanged: _waiting
                            ? null
                            : (on) => setState(() => on! ? _chosen.add(item) : _chosen.remove(item)),
                      ),
                    ),
                ],
              ),
              Text(
                missing.isEmpty ? l10n.readingIsPrivate : l10n.downloadOnce(fileSize(l10n, size)),
                style: TextStyle(fontSize: 14.5, color: colors.muted),
              ),
              if (_failed) Text(l10n.downloadFailed, style: TextStyle(color: colors.danger)),
              if (_waiting) ...[
                LinearProgressIndicator(value: progress, minHeight: 6, borderRadius: BorderRadius.circular(3)),
                OutlinedButton(
                  onPressed: () {
                    missing.forEach(widget.downloads.cancel);
                    Navigator.pop(context);
                  },
                  child: Text(l10n.cancel),
                ),
              ] else
                FilledButton.icon(
                  onPressed: _chosen.isEmpty ? null : () => unawaited(_start()),
                  icon: Icon(missing.isEmpty ? Icons.text_snippet_outlined : Icons.download_outlined),
                  label: Text(missing.isEmpty ? l10n.readText : l10n.downloadAndRead),
                ),
            ],
          ),
        );
      },
    );
  }
}
