import 'package:flutter/foundation.dart';

import '../engine/form_field.dart';

/// The answers given since the form was opened. Nothing is written until the user saves.
class FormAnswers extends ChangeNotifier {
  FormAnswers(this.entries);

  final List<FormEntry> entries;
  final _history = <Map<FormEntry, FieldAnswer>>[];
  Map<FormEntry, FieldAnswer> _given = const {};
  Object? _step;

  bool get canUndo => _history.isNotEmpty;
  bool get changed => _given.isNotEmpty;

  /// Only the answers that differ from the file.
  Map<FormEntry, FieldAnswer> get given => _given;
  FieldAnswer of(FormEntry entry) => _given[entry] ?? entry.answer;

  /// Changes with the same [step], such as the letters of one answer, are undone together.
  void setText(FormEntry entry, String text, {Object? step}) => _change({
    for (final other in entries)
      if (other.name == entry.name) other: (text: text, ticked: false),
  }, step);

  /// Ticks or clears a box. A round button can only be chosen, which clears the others of its group.
  void tick(FormEntry entry) {
    if (entry.kind == FieldKind.radio) {
      if (of(entry).ticked) return;
      _change({
        for (final other in entries)
          if (other.name == entry.name) other: (text: '', ticked: identical(other, entry)),
      }, null);
    } else {
      _change({entry: (text: '', ticked: !of(entry).ticked)}, null);
    }
  }

  void undo() {
    if (_history.isEmpty) return;
    _given = _history.removeLast();
    _step = null;
    notifyListeners();
  }

  /// The next change is undone on its own.
  void endStep() => _step = null;

  void _change(Map<FormEntry, FieldAnswer> answers, Object? step) {
    if (step == null || step != _step) _history.add(_given);
    _step = step;
    _given = {
      for (final MapEntry(:key, :value) in {..._given, ...answers}.entries)
        if (value != key.answer) key: value,
    };
    notifyListeners();
  }
}
