import 'dart:ui';

enum FieldKind { text, checkbox, radio, choice }

/// One place in a form that the user can fill in. A field that is shown in several places has one entry for each.
class FormEntry {
  const FormEntry({
    required this.page,
    required this.index,
    required this.kind,
    required this.name,
    required this.label,
    required this.area,
    required this.answer,
    this.options = const [],
    this.multiline = false,
    this.canType = false,
    this.maxLength = 0,
    this.size = 0,
    this.alignment = 0,
  });

  final int page;

  /// Position among the page's annotations.
  final int index;
  final FieldKind kind;

  /// The field's full name in the file. Places with the same name show the same answer.
  final String name;

  /// What the form calls the field, for people. Often the same as [name].
  final String label;

  /// In points from the top left of the page as shown.
  final Rect area;

  /// What the file holds now.
  final FieldAnswer answer;
  final List<String> options;
  final bool multiline;

  /// For a choice: whether other text than the [options] may be typed.
  final bool canType;

  /// 0 means no limit.
  final int maxLength;

  /// Letter size. 0 means that it follows from the room.
  final double size;

  /// 0 for left, 1 for centred, 2 for right.
  final int alignment;
}

/// Text for a text field or choice, or a tick.
typedef FieldAnswer = ({String text, bool ticked});

const FieldAnswer noAnswer = (text: '', ticked: false);
