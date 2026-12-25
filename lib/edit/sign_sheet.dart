import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../engine/page_items.dart';
import '../l10n/app_localizations.dart';
import '../theme.dart';
import 'page_items_layer.dart';

/// Lets the user draw a signature. Closes with it, or null.
class SignSheet extends StatefulWidget {
  const SignSheet({super.key});

  @override
  State<SignSheet> createState() => _SignSheetState();
}

class _SignSheetState extends State<SignSheet> {
  static const _key = 'signature';
  static const _ink = Color(0xFF1B2A6B);
  static const _lineWidth = 3.2;

  List<List<Offset>> _strokes = [];
  Signature? _kept;
  bool _keep = true;
  int? _finger;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final kept = decodeSignature((await SharedPreferences.getInstance()).getString(_key), _ink);
    if (mounted && kept != null && _strokes.isEmpty) setState(() => _kept = kept);
  }

  Future<void> _done() async {
    final signature = _kept ?? Signature.fromDrawing(_strokes, lineWidth: _lineWidth, colour: _ink)!;
    final preferences = await SharedPreferences.getInstance();
    await (_keep ? preferences.setString(_key, encodeSignature(signature)) : preferences.remove(_key));
    if (mounted) Navigator.pop(context, signature);
  }

  void _down(PointerDownEvent event) {
    if (_finger != null || _kept != null) return;
    _finger = event.pointer;
    setState(
      () => _strokes = [
        ..._strokes,
        [event.localPosition],
      ],
    );
  }

  void _move(PointerMoveEvent event, Size size) {
    if (event.pointer != _finger) return;
    final at = Offset(event.localPosition.dx.clamp(0, size.width), event.localPosition.dy.clamp(0, size.height));
    if ((at - _strokes.last.last).distance >= 1.5) setState(() => _strokes.last.add(at));
  }

  void _up(PointerEvent event) {
    if (event.pointer == _finger) _finger = null;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = AppColors.of(context);
    final empty = _strokes.isEmpty && _kept == null;
    return SafeArea(
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(l10n.sign, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                SizedBox(
                  height: 196,
                  child: DecoratedBox(
                    // White in both themes, like the page that it goes on.
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: colors.line),
                    ),
                    child: Stack(
                      children: [
                        Positioned.fill(child: _pad(l10n)),
                        if (!empty) _clear(l10n),
                      ],
                    ),
                  ),
                ),
                CheckboxListTile(
                  value: _keep,
                  onChanged: (value) => setState(() => _keep = value!),
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                  title: Text(l10n.keepSignature),
                ),
                Text(l10n.signatureHint, style: TextStyle(fontSize: 14.5, color: colors.muted)),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: empty ? null : _done,
                  icon: const Icon(Icons.draw_outlined),
                  label: Text(l10n.placeOnPage),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _pad(AppLocalizations l10n) => LayoutBuilder(
    builder: (context, constraints) => Semantics(
      label: l10n.signatureBox,
      // Claims the finger, so that the sheet does not move or close while the user draws.
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragStart: (_) {},
        onHorizontalDragStart: (_) {},
        child: Listener(
          onPointerDown: _down,
          onPointerMove: (event) => _move(event, constraints.biggest),
          onPointerUp: _up,
          onPointerCancel: _up,
          child: CustomPaint(size: Size.infinite, painter: _PadPainter(_strokes, _kept, _lineWidth, _ink)),
        ),
      ),
    ),
  );

  Widget _clear(AppLocalizations l10n) => Positioned(
    right: 6,
    top: 4,
    child: TextButton(
      style: TextButton.styleFrom(foregroundColor: ItemsPainter.outline),
      onPressed: () => setState(() {
        _strokes = [];
        _kept = null;
      }),
      child: Text(l10n.clearDrawing),
    ),
  );
}

class _PadPainter extends CustomPainter {
  _PadPainter(this.strokes, this.kept, this.width, this.colour);

  final List<List<Offset>> strokes;
  final Signature? kept;
  final double width;
  final Color colour;

  @override
  void paint(Canvas canvas, Size size) {
    if (kept case final kept?) {
      final room = Size(size.width - 48, size.height - 56);
      final fitted = room.width / room.height > kept.shape
          ? Size(room.height * kept.shape, room.height)
          : Size(room.width, room.width / kept.shape);
      final item = SignatureItem(1, area: Alignment.center.inscribe(fitted, Offset.zero & size), signature: kept);
      paintStrokes(canvas, item.strokes, item.lineWidth, kept.colour);
    }
    paintStrokes(canvas, strokes, width, colour);
  }

  @override
  bool shouldRepaint(_PadPainter old) => true;
}

String encodeSignature(Signature signature) => jsonEncode({
  'shape': signature.shape,
  'lineWidth': signature.lineWidth,
  'strokes': [
    for (final stroke in signature.strokes)
      [
        for (final point in stroke) ...[point.dx, point.dy],
      ],
  ],
});

/// Null if [text] is not a kept signature.
Signature? decodeSignature(String? text, Color colour) {
  if (text == null) return null;
  try {
    final json = jsonDecode(text) as Map<String, Object?>;
    return Signature(
      [
        for (final stroke in json['strokes']! as List)
          [
            for (var i = 0; i + 1 < (stroke as List).length; i += 2)
              Offset((stroke[i] as num).toDouble(), (stroke[i + 1] as num).toDouble()),
          ],
      ],
      shape: (json['shape']! as num).toDouble(),
      lineWidth: (json['lineWidth']! as num).toDouble(),
      colour: colour,
    );
  } on Object {
    return null;
  }
}
