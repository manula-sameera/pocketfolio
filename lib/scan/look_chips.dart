import 'package:material_ui/material_ui.dart';

import '../engine/page_image.dart';
import '../l10n/app_localizations.dart';

/// The choice of page style.
class LookChips extends StatelessWidget {
  const LookChips({super.key, required this.selected, required this.onSelected});

  /// Null when the pages do not all have the same style.
  final ScanLook? selected;
  final ValueChanged<ScanLook> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (look, name) in [
          (ScanLook.colour, l10n.lookColour),
          (ScanLook.grey, l10n.lookGrey),
          (ScanLook.blackAndWhite, l10n.lookBlackAndWhite),
          (ScanLook.original, l10n.lookOriginal),
        ])
          ChoiceChip(label: Text(name), selected: selected == look, onSelected: (_) => onSelected(look)),
      ],
    );
  }
}
