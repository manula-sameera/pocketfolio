import 'dart:io';

import 'package:path/path.dart' as p;

import '../l10n/app_localizations.dart';
import 'library_store.dart';

/// Stores the changed copy of [item] that [write] makes. A user's own file outside the app is never changed: the copy
/// then becomes a new document.
Future<LibraryItem> saveEdited(
  AppLocalizations l10n,
  LibraryStore library,
  LibraryItem item,
  Future<void> Function(String target) write,
) async {
  final folder = await Directory.systemTemp.createTemp('edited');
  try {
    final target = p.join(folder.path, 'edited.pdf');
    await write(target);
    return await library.saveChanges(
      item,
      target,
      newName: '${l10n.editedName(p.basenameWithoutExtension(item.name))}.pdf',
    );
  } finally {
    await folder.delete(recursive: true);
  }
}
