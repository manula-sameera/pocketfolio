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

/// Brings [box], a place on a page in points, into view. Text of [textSize] is also made large enough to work with.
void showOnPage(PdfViewerController controller, int page, Rect box, {double? textSize}) {
  if (!controller.isReady) return;
  final layout = controller.layout.pageLayouts[page - 1];
  final scale = layout.width / controller.document.pages[page - 1].width;
  final place = layout.topLeft + box.topLeft * scale;
  const readable = 16.0;
  final size = textSize == null ? readable : textSize * scale;
  final zoom = controller.currentZoom;
  if (size * zoom < readable * 0.75) {
    final closer = (readable / size).clamp(zoom, controller.maxScale);
    final view = controller.viewSize / closer;
    // Text starts near the left, because it grows to the right.
    final centre = place + Offset(view.width * 0.42, box.height * scale / 2);
    unawaited(controller.goTo(controller.calcMatrixFor(centre, zoom: closer)));
    return;
  }
  final seen = controller.visibleRect;
  // What is too large to fit is shown from its beginning.
  final area =
      place &
      Size((box.width * scale).clamp(1.0, seen.width * 0.8), (box.height * scale).clamp(1.0, seen.height * 0.8));
  unawaited(controller.ensureVisible(area, margin: 8));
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
