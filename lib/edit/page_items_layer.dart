import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../engine/page_items.dart';
import 'item_edits.dart';

/// Lies over one page. Shows what is not saved yet, and lets the selected item be moved and resized.
class PageItemsLayer extends StatelessWidget {
  const PageItemsLayer({super.key, required this.page, required this.edits, this.onCoverResized});

  final PdfPage page;
  final ItemEdits edits;

  /// Called when the finger leaves a corner of a cover.
  final VoidCallback? onCoverResized;

  static const _smallest = 6.0;

  /// How large a corner is for the finger, in points on the screen.
  static const _touch = 40.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = constraints.maxWidth / page.width;
      return ListenableBuilder(
        listenable: edits,
        builder: (context, _) {
          final selected = edits.selected?.page == page.pageNumber ? edits.selected : null;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: ClipRect(
                    child: CustomPaint(
                      painter: ItemsPainter(
                        items: [
                          for (final item in edits.items)
                            if (item.page == page.pageNumber) item,
                        ],
                        selected: selected,
                        scale: scale,
                      ),
                    ),
                  ),
                ),
              ),
              if (selected != null) ..._handles(selected, scale),
            ],
          );
        },
      );
    },
  );

  List<Widget> _handles(PageItem selected, double scale) {
    final size = Size(page.width, page.height);
    final cover = selected is TextItem ? selected.cover : null;
    return [
      _Drag(
        key: const ValueKey('body'),
        area: _scaled(outlineOf(selected).inflate(6 / scale), scale),
        onMove: (total, step) {
          final start = step.item.bounds.topLeft + total / scale;
          // Part of the item always stays on the page.
          final place = Offset(
            start.dx.clamp(12 - step.item.bounds.width, size.width - 12),
            start.dy.clamp(12 - step.item.bounds.height, size.height - 12),
          );
          edits.change(step.item.moveTo(place), step: step);
        },
        item: () => edits.selected!,
      ),
      if (cover != null)
        for (final (right, bottom) in const [(false, false), (true, false), (false, true), (true, true)])
          _Drag(
            key: ValueKey('cover $right $bottom'),
            area: _corner(cover.area, right, bottom, scale),
            handle: true,
            onMove: (total, step) {
              final item = step.item as TextItem;
              final area = item.cover!.area, by = total / scale;
              final left = right ? area.left : (area.left + by.dx).clamp(0.0, area.right - _smallest);
              final top = bottom ? area.top : (area.top + by.dy).clamp(0.0, area.bottom - _smallest);
              final changed = Rect.fromLTRB(
                left,
                top,
                right ? (area.right + by.dx).clamp(area.left + _smallest, size.width) : area.right,
                bottom ? (area.bottom + by.dy).clamp(area.top + _smallest, size.height) : area.bottom,
              );
              edits.change(item.withCover(changed, item.cover!.colour), step: step);
            },
            onEnd: onCoverResized,
            item: () => edits.selected!,
          )
      else
        _Drag(
          key: const ValueKey('width'),
          area: _corner(outlineOf(selected), true, true, scale),
          handle: true,
          onMove: (total, step) {
            switch (step.item) {
              case final TextItem item:
                // The first move starts from what is seen, which may be narrower than the longest line allowed.
                final width = item.bounds.width + total.dx / scale;
                edits.change(item.copyWith(width: width.clamp(item.size * 2, size.width)), step: step);
              case final SignatureItem item:
                edits.change(item.resize((item.area.width + total.dx / scale).clamp(20.0, size.width)), step: step);
            }
          },
          item: () => edits.selected!,
        ),
    ];
  }

  static Rect _scaled(Rect area, double scale) =>
      Rect.fromLTRB(area.left * scale, area.top * scale, area.right * scale, area.bottom * scale);

  static Rect _corner(Rect area, bool right, bool bottom, double scale) => Rect.fromCenter(
    center: Offset(right ? area.right : area.left, bottom ? area.bottom : area.top) * scale,
    width: _touch,
    height: _touch,
  );
}

/// The place of [item], with some room for text that is still empty.
Rect outlineOf(PageItem item) =>
    item is TextItem && item.text.isEmpty ? item.place & Size(item.size * 4, item.size * 1.3) : item.bounds;

/// One movement of a finger, with the item as it was at the start.
class DragStep {
  DragStep(this.item);

  final PageItem item;
}

class _Drag extends StatefulWidget {
  const _Drag({
    super.key,
    required this.area,
    required this.onMove,
    required this.item,
    this.onEnd,
    this.handle = false,
  });

  final Rect area;
  final void Function(Offset total, DragStep step) onMove;
  final PageItem Function() item;
  final VoidCallback? onEnd;
  final bool handle;

  @override
  State<_Drag> createState() => _DragState();
}

class _DragState extends State<_Drag> {
  Offset _from = Offset.zero;
  DragStep? _step;

  @override
  Widget build(BuildContext context) => Positioned.fromRect(
    rect: widget.area,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanDown: (details) => _from = details.globalPosition,
      onPanStart: (_) => _step = DragStep(widget.item()),
      onPanUpdate: (details) {
        if (_step case final step?) widget.onMove(details.globalPosition - _from, step);
      },
      onPanEnd: (_) {
        _step = null;
        widget.onEnd?.call();
      },
      child: widget.handle
          ? const Center(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  border: Border.fromBorderSide(BorderSide(color: ItemsPainter.outline, width: 2)),
                ),
                child: SizedBox.square(dimension: 14),
              ),
            )
          : null,
    ),
  );
}

/// Draws items as they will look in the file, in the same order.
class ItemsPainter extends CustomPainter {
  ItemsPainter({required this.items, required this.selected, required this.scale});

  /// The app's green in both themes, because pages are always light.
  static const outline = Color(0xFF0B5D57);

  final List<PageItem> items;
  final PageItem? selected;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(scale);
    for (final item in items) {
      switch (item) {
        case TextItem(:final cover):
          if (cover != null) canvas.drawRect(cover.area, Paint()..color = cover.colour);
          item.paint(canvas);
        case SignatureItem():
          paintStrokes(canvas, item.strokes, item.lineWidth, item.signature.colour);
      }
    }
    final chosen = selected;
    if (chosen == null) return;
    final line = Paint()
      ..color = outline
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5 / scale;
    if (chosen is TextItem && chosen.cover != null) canvas.drawRect(chosen.cover!.area, line);
    line
      ..strokeWidth = 1 / scale
      ..color = outline.withValues(alpha: 0.5);
    canvas.drawRect(outlineOf(chosen), line);
  }

  @override
  bool shouldRepaint(ItemsPainter old) => true;
}

void paintStrokes(Canvas canvas, Iterable<List<Offset>> strokes, double width, Color colour) {
  final paint = Paint()
    ..color = colour
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  for (final stroke in strokes) {
    final points = stroke.length == 1 ? [stroke.first, stroke.first + const Offset(0.01, 0)] : stroke;
    canvas.drawPath(Path()..addPolygon(points, false), paint);
  }
}
