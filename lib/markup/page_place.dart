import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../engine/pdf_marks.dart';
import '../l10n/app_localizations.dart';
import 'mark_dialogs.dart';

/// The page at a place in the viewer's layout, and the same place on that page in points. Null beside the pages.
({PdfPage page, Offset at})? placeOnPage(PdfViewerController controller, Offset position) {
  final layouts = controller.layout.pageLayouts;
  final index = layouts.indexWhere((area) => area.contains(position));
  if (index < 0) return null;
  final page = controller.document.pages[index];
  return (page: page, at: (position - layouts[index].topLeft) * (page.width / layouts[index].width));
}

/// Whether a tap [at] a place means the mark with these [bounds]. Thin marks are hard to hit, so there is some room.
bool hitsMark(Rect bounds, Offset at) => bounds.inflate(6).contains(at);

/// Shows the text of the saved note or commented mark at [position], if there is one.
Future<void> showNoteAt(BuildContext context, PdfViewerController controller, Offset position) async {
  final place = placeOnPage(controller, position);
  if (place == null) return;
  final marks = await readMarks(controller.document, place.page.pageNumber);
  final note = marks.reversed.where((mark) => mark.text.isNotEmpty && hitsMark(mark.bounds, place.at)).firstOrNull;
  if (note == null || !context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (context) => MarkDialog(title: AppLocalizations.of(context).markNote, text: note.text, canChange: false),
  );
}
