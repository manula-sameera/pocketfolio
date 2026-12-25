import 'package:flutter/foundation.dart';

import '../engine/pdf_pages.dart';

/// One place in the edited document. Each has its own identity, because a file can be added twice.
class PageEntry {
  PageEntry(this.pick);

  final PagePick pick;
}

/// The pages of the edited document, the selection and the steps that can be undone.
class PageList extends ChangeNotifier {
  List<PageEntry> _entries = const [];
  final _history = <List<PageEntry>>[];
  Set<PageEntry> _selected = {};

  List<PageEntry> get entries => _entries;
  Set<PageEntry> get selected => _selected;
  bool get changed => _history.isNotEmpty;
  List<PagePick> get picks => [for (final entry in _entries) entry.pick];

  /// In page order, not in the order they were tapped.
  List<PagePick> get selectedPicks => [
    for (final entry in _entries)
      if (_selected.contains(entry)) entry.pick,
  ];

  void start(PageSource source, int pageCount) {
    _entries = _all(source, pageCount);
    notifyListeners();
  }

  void add(PageSource source, int pageCount) => _change([..._entries, ..._all(source, pageCount)]);

  void toggle(PageEntry entry) {
    _selected = _selected.contains(entry) ? _selected.difference({entry}) : {..._selected, entry};
    notifyListeners();
  }

  void selectAll() {
    _selected = _entries.toSet();
    notifyListeners();
  }

  void clearSelection() {
    _selected = {};
    notifyListeners();
  }

  void turnSelected() {
    final turned = {for (final entry in _selected) entry: PageEntry(entry.pick.turned())};
    _selected = turned.values.toSet();
    _change([for (final entry in _entries) turned[entry] ?? entry]);
  }

  void removeSelected() {
    final removed = _selected;
    _selected = {};
    _change([
      for (final entry in _entries)
        if (!removed.contains(entry)) entry,
    ]);
  }

  /// Puts [entry] at [index] of the new order.
  void move(PageEntry entry, int index) => _place([entry], index);

  /// Puts the selected pages together, with the first of them at [index] of the new order.
  void moveSelectedTo(int index) => _place([
    for (final entry in _entries)
      if (_selected.contains(entry)) entry,
  ], index);

  void _place(List<PageEntry> moved, int index) {
    final rest = [
      for (final entry in _entries)
        if (!moved.contains(entry)) entry,
    ];
    final next = [...rest]..insertAll(index.clamp(0, rest.length), moved);
    if (!listEquals(next, _entries)) _change(next);
  }

  void undo() {
    _entries = _history.removeLast();
    _selected = {};
    notifyListeners();
  }

  void _change(List<PageEntry> next) {
    _history.add(_entries);
    _entries = next;
    notifyListeners();
  }

  static List<PageEntry> _all(PageSource source, int pageCount) => [
    for (var page = 1; page <= pageCount; page++) PageEntry(PagePick(source, page)),
  ];
}
