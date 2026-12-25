import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../theme.dart';
import '../widgets/file_size.dart';
import 'catalog.dart';
import 'download_store.dart';

String downloadName(AppLocalizations l10n, DownloadItem item) => switch (item) {
  sinhala => l10n.sinhala,
  sinhalaModel => l10n.sinhalaModel,
  _ => l10n.english,
};

class DownloadsScreen extends StatelessWidget {
  const DownloadsScreen({super.key, required this.downloads});

  final DownloadStore downloads;

  Future<void> _addFile(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    String message;
    try {
      final path = (await FilePicker.pickFile())?.path;
      if (path == null) return;
      final item = await downloads.addFile(path);
      message = item == null ? l10n.unknownFile : l10n.fileAdded(downloadName(l10n, item));
    } on Exception {
      message = l10n.unknownFile;
    }
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _delete(BuildContext context, DownloadItem item) async {
    final l10n = AppLocalizations.of(context);
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.deleteDownloadTitle(downloadName(l10n, item))),
        content: Text(l10n.deleteDownloadBody),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(l10n.cancel)),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(l10n.delete)),
        ],
      ),
    );
    if (sure ?? false) await downloads.delete(item);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = AppColors.of(context);
    return SafeArea(
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListenableBuilder(
            listenable: downloads,
            builder: (context, _) => ListView(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
              children: [
                Text(l10n.downloads, style: const TextStyle(fontSize: 27, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text(l10n.downloadsIntro, style: TextStyle(fontSize: 15, color: colors.muted)),
                const SizedBox(height: 24),
                Text(l10n.readingText, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                for (final item in downloads.items.where((item) => item.url != null || downloads.isReady(item))) ...[
                  _DownloadRow(downloads: downloads, item: item, onDelete: () => unawaited(_delete(context, item))),
                  const Divider(),
                ],
                const SizedBox(height: 22),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: () => unawaited(_addFile(context)),
                    icon: const Icon(Icons.folder_open_outlined),
                    label: Text(l10n.addFromFile),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DownloadRow extends StatelessWidget {
  const _DownloadRow({required this.downloads, required this.item, required this.onDelete});

  final DownloadStore downloads;
  final DownloadItem item;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = AppColors.of(context);
    final name = downloadName(l10n, item), size = fileSize(l10n, item.bytes);
    final progress = downloads.progress(item);
    final ready = downloads.isReady(item);
    final status = progress != null
        ? l10n.downloadingSize(size)
        : ready
        ? l10n.readySize(size)
        : downloads.hasFailed(item)
        ? l10n.downloadFailed
        : size;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        spacing: 12,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                Text(
                  status,
                  style: TextStyle(
                    fontSize: 14.5,
                    color: progress == null && downloads.hasFailed(item) ? colors.danger : colors.muted,
                  ),
                ),
                if (progress != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 6,
                      borderRadius: BorderRadius.circular(3),
                      semanticsLabel: name,
                    ),
                  ),
              ],
            ),
          ),
          if (progress != null)
            TextButton(onPressed: () => downloads.cancel(item), child: Text(l10n.cancel))
          else if (ready)
            IconButton(
              tooltip: l10n.deleteNamed(name),
              onPressed: onDelete,
              icon: Icon(Icons.delete_outline, color: colors.muted),
            )
          else
            OutlinedButton(
              onPressed: () => unawaited(downloads.download(item)),
              child: Text(downloads.hasFailed(item) ? l10n.tryAgain : l10n.download),
            ),
        ],
      ),
    );
  }
}
