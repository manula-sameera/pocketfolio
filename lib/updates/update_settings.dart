import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../settings/settings_store.dart';
import 'update_dialog.dart';
import 'update_store.dart';

/// The part of the settings screen about updates.
class UpdateSettings extends StatelessWidget {
  const UpdateSettings({super.key, required this.settings, required this.updates});

  final SettingsStore settings;
  final UpdateStore updates;

  Future<void> _check(BuildContext context) async {
    if (updates.update == null && !await updates.check()) return;
    if (context.mounted) await showUpdateDialog(context, updates);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([settings, updates]),
    builder: (context, _) {
      final l10n = AppLocalizations.of(context);
      final status = switch (updates.status) {
        UpdateStatus.checking => l10n.checkingForUpdates,
        UpdateStatus.upToDate => l10n.upToDate,
        UpdateStatus.checkFailed => l10n.updateCheckFailed,
        _ => updates.update == null ? null : l10n.updateFound(updates.update!.version.name),
      };
      return Column(
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.automaticUpdates),
            subtitle: Text(l10n.automaticUpdatesBody),
            value: settings.automaticUpdates,
            onChanged: (value) => unawaited(settings.setAutomaticUpdates(value)),
          ),
          const Divider(),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.checkForUpdates),
            subtitle: status == null ? null : Text(status),
            trailing: const Icon(Icons.chevron_right),
            enabled: updates.status != UpdateStatus.checking,
            onTap: () => unawaited(_check(context)),
          ),
        ],
      );
    },
  );
}
