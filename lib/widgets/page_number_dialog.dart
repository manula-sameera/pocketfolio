import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';

/// Asks for a page number from 1 to [total].
class PageNumberDialog extends StatefulWidget {
  const PageNumberDialog({super.key, required this.title, required this.total});

  final String title;
  final int total;

  @override
  State<PageNumberDialog> createState() => _PageNumberDialogState();
}

class _PageNumberDialogState extends State<PageNumberDialog> {
  int? _page;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    void submit() => Navigator.pop(context, _page);
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(hintText: l10n.pageNumberHint(widget.total)),
        onChanged: (text) {
          final page = int.tryParse(text);
          setState(() => _page = page != null && page >= 1 && page <= widget.total ? page : null);
        },
        onSubmitted: (_) {
          if (_page != null) submit();
        },
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.cancel)),
        FilledButton(onPressed: _page == null ? null : submit, child: Text(l10n.go)),
      ],
    );
  }
}
