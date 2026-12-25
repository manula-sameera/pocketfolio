import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../theme.dart';
import '../widgets/file_size.dart';
import 'update_store.dart';

/// Asks whether to install the update that [updates] found, and shows the download.
Future<void> showUpdateDialog(BuildContext context, UpdateStore updates) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _UpdateDialog(updates: updates),
);

class _UpdateDialog extends StatelessWidget {
  const _UpdateDialog({required this.updates});

  final UpdateStore updates;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: updates,
    builder: (context, _) {
      final l10n = AppLocalizations.of(context);
      final colors = AppColors.of(context);
      final update = updates.update;
      if (update == null) return const SizedBox.shrink();
      final downloading = updates.status == UpdateStatus.downloading;
      final problem = switch (updates.status) {
        UpdateStatus.downloadFailed => l10n.downloadFailed,
        UpdateStatus.installFailed => l10n.updateInstallFailed,
        _ => null,
      };
      final size = fileSize(l10n, update.bytes);
      return PopScope(
        canPop: !downloading,
        child: AlertDialog(
          title: Text(l10n.updateTitle),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Text(l10n.updateBody(update.version.name, size, updates.currentVersion.name)),
              Text(
                Platform.isWindows ? l10n.updateNoteWindows : l10n.updateNoteAndroid,
                style: TextStyle(color: colors.muted),
              ),
              if (downloading) ...[
                Text(l10n.downloadingSize(size)),
                LinearProgressIndicator(
                  value: updates.progress,
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(3),
                  semanticsLabel: l10n.updateTitle,
                ),
              ],
              if (problem != null) Text(problem, style: TextStyle(color: colors.danger)),
            ],
          ),
          actions: downloading
              ? [TextButton(onPressed: updates.cancelDownload, child: Text(l10n.cancel))]
              : [
                  TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.later)),
                  FilledButton(
                    onPressed: () => unawaited(updates.downloadAndInstall()),
                    child: Text(problem == null ? l10n.updateNow : l10n.tryAgain),
                  ),
                ],
        ),
      );
    },
  );
}
