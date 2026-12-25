import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';

/// Asks for the text of a new note.
class NoteDialog extends StatefulWidget {
  const NoteDialog({super.key});

  @override
  State<NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<NoteDialog> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = _text.text.trim();
    return AlertDialog(
      title: Text(l10n.markNote),
      content: TextField(
        controller: _text,
        autofocus: true,
        minLines: 3,
        maxLines: 8,
        maxLength: 2000,
        decoration: InputDecoration(hintText: l10n.noteText),
        onChanged: (_) => setState(() {}),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.cancel)),
        FilledButton(onPressed: text.isEmpty ? null : () => Navigator.pop(context, text), child: Text(l10n.addNote)),
      ],
    );
  }
}

/// Shows a mark's text. Returns true if the user wants to delete it, or to keep one that was going to be deleted.
class MarkDialog extends StatelessWidget {
  const MarkDialog({super.key, required this.title, required this.text, this.removed = false, this.canChange = true});

  final String title;
  final String text;
  final bool removed;
  final bool canChange;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final body = [if (text.isNotEmpty) text, if (removed) l10n.markRemoved].join('\n\n');
    return AlertDialog(
      title: Text(title),
      content: body.isEmpty ? null : SingleChildScrollView(child: SelectableText(body)),
      actions: [
        if (canChange)
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(removed ? l10n.keepMark : l10n.delete)),
        FilledButton(onPressed: () => Navigator.pop(context), child: Text(l10n.close)),
      ],
    );
  }
}
