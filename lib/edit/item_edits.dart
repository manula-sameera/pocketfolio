import 'package:flutter/foundation.dart';

import '../engine/page_items.dart';

/// What was put on the pages since the document was opened for editing. Nothing is written until the user saves.
class ItemEdits extends ChangeNotifier {
  final _history = <({List<PageItem> items, int? selected})>[];
  List<PageItem> _items = const [];
  int? _selected;

  /// The newest item as it was added. If it is left like that, nothing was changed and it goes away again.
  PageItem? _untouched;
  Object? _step;

  List<PageItem> get items => _items;
  PageItem? get selected => _selected == null ? null : _items[_selected!];
  bool get canUndo => _history.isNotEmpty;
  bool get changed => _items.any((item) => !identical(item, _untouched));

  /// The items to write into the file.
  List<PageItem> get finished => [
    for (final item in _items)
      if (!identical(item, _untouched)) item,
  ];

  /// Adds and selects [item]. With [keep], it stays even if the user does not change it.
  void add(PageItem item, {bool keep = false}) {
    select(null);
    _remember();
    _items = [..._items, item];
    _selected = _items.length - 1;
    _untouched = keep ? null : item;
    notifyListeners();
  }

  void select(PageItem? item) {
    if (_untouched case final untouched? when !identical(item, untouched)) {
      if (_items.contains(untouched)) {
        _items = [..._items]..remove(untouched);
        _history.removeLast();
      }
      _untouched = null;
    }
    final index = item == null ? -1 : _items.indexOf(item);
    _selected = index < 0 ? null : index;
    _step = null;
    notifyListeners();
  }

  /// Replaces the selected item. Changes with the same [step], such as one drag, are undone together.
  void change(PageItem item, {Object? step}) {
    final index = _selected;
    if (index == null) return;
    if (step == null || step != _step) _remember();
    _step = step;
    _items = [..._items]..[index] = item;
    notifyListeners();
  }

  /// Replaces the selected item as part of the change before.
  void adjust(PageItem item) {
    final index = _selected;
    if (index == null) return;
    _items = [..._items]..[index] = item;
    notifyListeners();
  }

  void removeSelected() {
    final index = _selected;
    if (index == null) return;
    if (identical(_items[index], _untouched)) return select(null);
    _remember();
    _items = [..._items]..removeAt(index);
    _selected = null;
    _step = null;
    notifyListeners();
  }

  void undo() {
    if (_history.isEmpty) return;
    final before = _history.removeLast();
    _items = before.items;
    _selected = before.selected;
    _step = null;
    if (!_items.contains(_untouched)) _untouched = null;
    notifyListeners();
  }

  void _remember() => _history.add((items: _items, selected: _selected));
}
