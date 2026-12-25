import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';

/// Asks for the name of a new PDF. Returns it without the ".pdf" ending.
class NameDialog extends StatefulWidget {
  const NameDialog({super.key, required this.name, this.note});

  final String name;

  /// Something the user should know before saving.
  final String? note;

  @override
  State<NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<NameDialog> {
  late final _text = TextEditingController(text: widget.name)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.name.length);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  /// The name without characters that Android or Windows refuse in a file name.
  String get _name {
    final clean = _text.text.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), ' ').trim();
    return clean.toLowerCase().endsWith('.pdf') ? clean.substring(0, clean.length - 4).trim() : clean;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    void submit() {
      if (_name.isNotEmpty) Navigator.pop(context, _name);
    }

    return AlertDialog(
      title: Text(l10n.saveAsPdf),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _text,
            autofocus: true,
            maxLength: 100,
            decoration: InputDecoration(labelText: l10n.documentName),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => submit(),
          ),
          if (widget.note case final note?) Text(note),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.cancel)),
        FilledButton(onPressed: _name.isEmpty ? null : submit, child: Text(l10n.save)),
      ],
    );
  }
}
