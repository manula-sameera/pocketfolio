import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_localizations.dart';
import '../updates/update_store.dart';

const developerPage = 'https://github.com/manula-sameera';

/// Who makes the app, with links that open in the browser.
class DeveloperSection extends StatelessWidget {
  const DeveloperSection({super.key});

  Future<void> _open(BuildContext context, String address) async {
    final messenger = ScaffoldMessenger.of(context);
    final failed = AppLocalizations.of(context).linkFailed(address);
    var opened = false;
    try {
      opened = await launchUrl(Uri.parse(address), mode: LaunchMode.externalApplication);
    } on PlatformException {
      // Reported below, like a device without a browser.
    }
    if (!opened) messenger.showSnackBar(SnackBar(content: Text(failed)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    Widget link(String title, String address) => ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: Text(address.replaceFirst('https://', '')),
      trailing: const Icon(Icons.open_in_new),
      onTap: () => unawaited(_open(context, address)),
    );
    return Column(
      children: [link(l10n.developerName, developerPage), const Divider(), link(l10n.sourceCode, appRepository)],
    );
  }
}
