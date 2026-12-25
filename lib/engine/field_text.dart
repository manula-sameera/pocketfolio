import 'dart:math';

import 'package:flutter/painting.dart';

import 'form_field.dart';
import 'page_items.dart';

/// Lays out [text] in the field, in the font for new text. The screen and the file use the same places.
TextItem fieldText(FormEntry entry, String text, [Color colour = const Color(0xFF000000)]) {
  const edge = 2.0;
  final area = entry.area;
  final room = Size(max(area.width - edge * 2, 1), max(area.height - edge, 1));
  TextItem at(double size) => TextItem(
    entry.page,
    place: area.topLeft,
    // A single line never wraps. It is made smaller until it fits.
    width: entry.multiline ? room.width : double.infinity,
    text: text,
    size: size,
    colour: colour,
  );

  var size = entry.size > 0 ? entry.size : (entry.multiline ? 12.0 : min(room.height / TextItem.lineHeight, 12.0));
  var item = at(size);
  while (size > TextItem.smallest && (item.bounds.width > room.width || item.bounds.height > room.height + edge)) {
    item = at(size = max(size - 0.5, TextItem.smallest));
  }
  final spare = room.width - item.bounds.width;
  return item.moveTo(
    Offset(
      area.left +
          edge +
          switch (entry.alignment) {
            1 => max(spare / 2, 0),
            2 => max(spare, 0),
            _ => 0,
          },
      entry.multiline ? area.top + edge : area.center.dy - item.bounds.height / 2,
    ),
  );
}
