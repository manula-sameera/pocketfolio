import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../theme.dart';
import 'library_store.dart';

enum _ItemAction { remove }

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({
    super.key,
    required this.library,
    required this.onOpenFile,
    required this.onScan,
    required this.onOpenItem,
  });

  final LibraryStore library;
  final VoidCallback onOpenFile;
  final VoidCallback onScan;
  final ValueChanged<LibraryItem> onOpenItem;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  String _query = '';

  Future<void> _remove(LibraryItem item) async {
    final l10n = AppLocalizations.of(context);
    if (item.ownsFile) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(l10n.removeCopyTitle(item.name)),
          content: Text(item.onlyCopy ? l10n.removeOnlyCopyBody : l10n.removeCopyBody),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(l10n.cancel)),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(l10n.remove)),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    await widget.library.remove(item);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SafeArea(
      child: ListenableBuilder(
        listenable: widget.library,
        builder: (context, _) {
          final all = widget.library.items;
          if (all.isEmpty) return _EmptyLibrary(onOpenFile: widget.onOpenFile, onScan: widget.onScan);
          final query = _query.toLowerCase();
          final items = [
            for (final item in all)
              if (item.name.toLowerCase().contains(query)) item,
          ];
          return LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= tabletWidth;
              final roomy = constraints.maxWidth >= 900;
              final side = wide ? 32.0 : 20.0;
              final title = Text(
                l10n.appName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 27, fontWeight: FontWeight.w700),
              );
              final search = TextField(
                onChanged: (value) => setState(() => _query = value),
                decoration: InputDecoration(hintText: l10n.searchFiles, prefixIcon: const Icon(Icons.search)),
              );
              final open = FilledButton.icon(
                onPressed: widget.onOpenFile,
                icon: const Icon(Icons.folder_open_outlined),
                label: Text(l10n.openFile),
              );
              final scan = OutlinedButton.icon(
                onPressed: widget.onScan,
                icon: const Icon(Icons.document_scanner_outlined),
                label: Text(l10n.scan),
              );
              return CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(side, 24, side, 0),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (wide) ...[
                            Row(
                              children: [
                                Expanded(child: title),
                                if (roomy) SizedBox(width: 320, child: search),
                                const SizedBox(width: 12),
                                scan,
                                const SizedBox(width: 12),
                                open,
                              ],
                            ),
                            if (!roomy) ...[const SizedBox(height: 16), search],
                          ] else ...[
                            title,
                            const SizedBox(height: 14),
                            search,
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(child: open),
                                const SizedBox(width: 12),
                                Expanded(child: scan),
                              ],
                            ),
                          ],
                          const SizedBox(height: 24),
                          Text(l10n.recent, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 8),
                          if (items.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 24),
                              child: Text(l10n.noMatchingFiles),
                            ),
                        ],
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(side, 0, side, 24),
                    sliver: wide
                        ? SliverGrid.builder(
                            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 280,
                              mainAxisExtent: 320,
                              crossAxisSpacing: 20,
                              mainAxisSpacing: 20,
                            ),
                            itemCount: items.length,
                            itemBuilder: (context, index) => _card(items[index]),
                          )
                        : SliverList.separated(
                            itemCount: items.length,
                            separatorBuilder: (_, _) => const Divider(),
                            itemBuilder: (context, index) => _row(items[index]),
                          ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _menu(LibraryItem item) {
    final l10n = AppLocalizations.of(context);
    return PopupMenuButton<_ItemAction>(
      tooltip: l10n.moreOptions,
      onSelected: (_) => _remove(item),
      itemBuilder: (context) => [PopupMenuItem(value: _ItemAction.remove, child: Text(l10n.removeFromLibrary))],
    );
  }

  Widget _row(LibraryItem item) => InkWell(
    onTap: () => widget.onOpenItem(item),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          SizedBox(
            width: 48,
            height: 68,
            child: _Thumbnail(library: widget.library, item: item),
          ),
          const SizedBox(width: 14),
          Expanded(child: _Details(item: item)),
          _menu(item),
        ],
      ),
    ),
  );

  Widget _card(LibraryItem item) => InkWell(
    borderRadius: BorderRadius.circular(14),
    onTap: () => widget.onOpenItem(item),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: DecoratedBox(
            decoration: BoxDecoration(color: AppColors.of(context).tint, borderRadius: BorderRadius.circular(14)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: _Thumbnail(library: widget.library, item: item),
            ),
          ),
        ),
        Row(
          children: [
            Expanded(child: _Details(item: item)),
            _menu(item),
          ],
        ),
      ],
    ),
  );
}

class _Details extends StatelessWidget {
  const _Details({required this.item});

  final LibraryItem item;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final muted = TextStyle(fontSize: 14, color: AppColors.of(context).muted);
    final pages = item.pageCount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          item.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 2),
        Text(pages == null ? l10n.lockedFile : l10n.pageCount(pages), style: muted, maxLines: 1),
        Text(_dateLabel(context, l10n), style: muted, maxLines: 1),
      ],
    );
  }

  String _dateLabel(BuildContext context, AppLocalizations l10n) {
    final now = DateTime.now();
    final opened = item.openedAt;
    final days = DateTime.utc(
      now.year,
      now.month,
      now.day,
    ).difference(DateTime.utc(opened.year, opened.month, opened.day)).inDays;
    return switch (days) {
      0 => l10n.today,
      1 => l10n.yesterday,
      _ => DateFormat.yMMMd(Localizations.localeOf(context).toString()).format(opened),
    };
  }
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.library, required this.item});

  final LibraryStore library;
  final LibraryItem item;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    Widget placeholder() => AspectRatio(
      aspectRatio: 1 / 1.414,
      child: ColoredBox(
        color: Colors.white,
        child: Icon(item.locked ? Icons.lock_outline : Icons.picture_as_pdf_outlined, color: AppColors.light.muted),
      ),
    );
    return Center(
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(border: Border.all(color: colors.line)),
        child: item.locked
            ? placeholder()
            : Image.file(
                library.thumbnail(item),
                fit: BoxFit.contain,
                excludeFromSemantics: true,
                errorBuilder: (_, _, _) => placeholder(),
              ),
      ),
    );
  }
}

class _EmptyLibrary extends StatelessWidget {
  const _EmptyLibrary({required this.onOpenFile, required this.onScan});

  final VoidCallback onOpenFile;
  final VoidCallback onScan;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = AppColors.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(Icons.description_outlined, size: 72, color: colors.primary),
              const SizedBox(height: 20),
              Text(
                l10n.emptyTitle,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Text(
                l10n.emptyBody,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16, color: colors.muted),
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: onOpenFile,
                icon: const Icon(Icons.folder_open_outlined),
                label: Text(l10n.openFile),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: onScan,
                icon: const Icon(Icons.document_scanner_outlined),
                label: Text(l10n.scan),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
