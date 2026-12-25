import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';

/// Asks for the password of a locked PDF.
class PasswordDialog extends StatefulWidget {
  const PasswordDialog({super.key, required this.name, required this.wrong});

  final String name;
  final bool wrong;

  @override
  State<PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<PasswordDialog> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    void submit() => Navigator.pop(context, _text.text);
    return AlertDialog(
      title: Text(l10n.lockedTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.lockedBody(widget.name)),
          const SizedBox(height: 16),
          TextField(
            controller: _text,
            autofocus: true,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: l10n.password,
              errorText: widget.wrong ? l10n.wrongPassword : null,
              errorMaxLines: 3,
            ),
            onSubmitted: (_) => submit(),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.cancel)),
        FilledButton(onPressed: submit, child: Text(l10n.openFile)),
      ],
    );
  }
}
