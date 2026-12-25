import 'package:flutter/foundation.dart';

import '../engine/marks.dart';

/// The marks added and removed since the document was opened for marking. Nothing is written until the user saves.
class MarkEdits extends ChangeNotifier {
  final _history = <({List<Mark> added, Set<SavedMark> removed})>[];
  List<Mark> _added = const [];
  Set<SavedMark> _removed = const {};

  List<Mark> get added => _added;
  Set<SavedMark> get removed => _removed;
  bool get changed => _added.isNotEmpty || _removed.isNotEmpty;
  bool get canUndo => _history.isNotEmpty;

  void add(Mark mark) => _change([..._added, mark], _removed);
  void removeNew(Mark mark) => _change([..._added]..remove(mark), _removed);
  void removeSaved(SavedMark mark) => _change(_added, {..._removed, mark});
  void restore(SavedMark mark) => _change(_added, {..._removed}..remove(mark));

  void undo() {
    if (_history.isEmpty) return;
    final before = _history.removeLast();
    _added = before.added;
    _removed = before.removed;
    notifyListeners();
  }

  void _change(List<Mark> added, Set<SavedMark> removed) {
    _history.add((added: _added, removed: _removed));
    _added = added;
    _removed = removed;
    notifyListeners();
  }
}
