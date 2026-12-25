import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/page_items.dart';
import '../l10n/app_localizations.dart';
import '../theme.dart';

/// Changes the words and the look of the selected text.
class TextPanel extends StatelessWidget {
  const TextPanel({
    super.key,
    required this.item,
    required this.text,
    required this.focus,
    required this.missing,
    required this.onChange,
    required this.onDelete,
  });

  final TextItem item;
  final TextEditingController text;
  final FocusNode focus;

  /// A letter that the font lacks.
  final String? missing;

  /// Changes with the same step are undone together.
  final void Function(TextItem item, {Object? step}) onChange;
  final VoidCallback onDelete;

  static const _colours = [Color(0xFF1B2523), Color(0xFF0B5D57), Color(0xFF1D4FA0), Color(0xFFA3271B)];

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = AppColors.of(context);
    final names = [l10n.colourBlack, l10n.colourGreen, l10n.colourBlue, l10n.colourRed];
    void resize(double by) {
      final size = (item.size + by).clamp(TextItem.smallest, TextItem.largest).roundToDouble();
      // Grows from the line that the letters stand on, so that it stays level with its neighbours.
      final place = item.place + Offset(0, (item.size - size) * TextItem.ascent);
      onChange(
        item.copyWith(size: size, place: place, fitsCover: false),
        step: 'size',
      );
    }

    final size = item.size.toStringAsFixed(item.size == item.size.roundToDouble() ? 0 : 1);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                controller: text,
                focusNode: focus,
                minLines: 1,
                maxLines: 3,
                keyboardType: TextInputType.multiline,
                // A tab has no fixed width in a PDF.
                inputFormatters: [FilteringTextInputFormatter.deny('\t', replacementString: ' ')],
                decoration: InputDecoration(
                  hintText: l10n.typeText,
                  isDense: true,
                  border: const OutlineInputBorder(),
                  errorText: missing == null ? null : l10n.missingLetter(missing!),
                  errorMaxLines: 2,
                ),
                onChanged: (value) => onChange(item.copyWith(text: value), step: 'text'),
              ),
            ),
            IconButton(tooltip: l10n.delete, onPressed: onDelete, icon: const Icon(Icons.delete_outline)),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: l10n.smallerText,
                  onPressed: item.size <= TextItem.smallest ? null : () => resize(-1),
                  icon: const Icon(Icons.remove),
                ),
                Semantics(
                  label: l10n.textSize(size),
                  excludeSemantics: true,
                  child: SizedBox(
                    width: 36,
                    child: Text(size, textAlign: TextAlign.center, maxLines: 1, style: const TextStyle(fontSize: 15.5)),
                  ),
                ),
                IconButton(
                  tooltip: l10n.largerText,
                  onPressed: item.size >= TextItem.largest ? null : () => resize(1),
                  icon: const Icon(Icons.add),
                ),
                IconButton(
                  tooltip: l10n.boldText,
                  isSelected: item.bold,
                  style: IconButton.styleFrom(backgroundColor: item.bold ? colors.tint : null),
                  onPressed: () => onChange(item.copyWith(bold: !item.bold)),
                  icon: const Icon(Icons.format_bold),
                ),
              ],
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (i, colour) in _colours.indexed)
                  Semantics(
                    selected: colour == item.colour,
                    child: IconButton(
                      tooltip: names[i],
                      visualDensity: VisualDensity.compact,
                      onPressed: () => onChange(item.copyWith(colour: colour)),
                      icon: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colour,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: colour == item.colour ? colors.primary : colors.line,
                            width: colour == item.colour ? 4 : 1,
                            strokeAlign: BorderSide.strokeAlignOutside,
                          ),
                        ),
                        child: const SizedBox.square(dimension: 26),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}
