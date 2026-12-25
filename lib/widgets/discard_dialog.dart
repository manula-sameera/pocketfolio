import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';

/// Asks before unsaved changes are lost. Returns true if they may be.
Future<bool> confirmDiscard(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) {
        final l10n = AppLocalizations.of(context);
        return AlertDialog(
          title: Text(l10n.discardChangesTitle),
          content: Text(l10n.discardChangesBody),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(l10n.keepScanning)),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(l10n.discard)),
          ],
        );
      },
    ) ??
    false;
