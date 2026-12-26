import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../theme.dart';
import '../updates/update_settings.dart';
import '../updates/update_store.dart';
import 'developer_section.dart';
import 'settings_store.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.settings, required this.updates});

  final SettingsStore settings;
  final UpdateStore updates;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = AppColors.of(context);
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 8),
      child: Text(
        text,
        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: colors.primary),
      ),
    );
    return SafeArea(
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
            children: [
              Text(l10n.settings, style: const TextStyle(fontSize: 27, fontWeight: FontWeight.w700)),
              heading(l10n.appearance),
              ListenableBuilder(
                listenable: settings,
                builder: (context, _) => SegmentedButton<ThemeMode>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(minimumSize: WidgetStatePropertyAll(Size(0, 48))),
                  segments: [
                    ButtonSegment(value: ThemeMode.system, label: Text(l10n.themeAutomatic)),
                    ButtonSegment(value: ThemeMode.light, label: Text(l10n.themeLight)),
                    ButtonSegment(value: ThemeMode.dark, label: Text(l10n.themeDark)),
                  ],
                  selected: {settings.themeMode},
                  onSelectionChanged: (value) => settings.setThemeMode(value.single),
                ),
              ),
              if (updates.supported) ...[heading(l10n.updates), UpdateSettings(settings: settings, updates: updates)],
              heading(l10n.privacy),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.privacyTitle),
                subtitle: Text(l10n.privacyBody),
              ),
              heading(l10n.about),
              ListTile(contentPadding: EdgeInsets.zero, title: Text(l10n.version(updates.currentVersion.name))),
              const Divider(),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.licences),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: l10n.appName,
                  applicationVersion: updates.currentVersion.name,
                ),
              ),
              heading(l10n.aboutDeveloper),
              const DeveloperSection(),
            ],
          ),
        ),
      ),
    );
  }
}
