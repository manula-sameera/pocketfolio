import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../engine/page_image.dart';
import '../engine/scan_engine.dart';
import '../l10n/app_localizations.dart';
import '../theme.dart';
import 'scan_session.dart';

/// Lets the user move the corners of [page]. Returns null if they cancel.
Future<PageCorners?> showCropScreen(BuildContext context, ScanSession session, ScanPage page) =>
    Navigator.of(context).push(
      MaterialPageRoute<PageCorners>(
        builder: (_) =>
            CropScreen(engine: session.engine, photoPath: session.photoPath(page), corners: page.edit.corners),
      ),
    );

/// Lets the user move the four corners of the page. Returns the new corners, or null if nothing should change.
class CropScreen extends StatefulWidget {
  const CropScreen({super.key, required this.engine, required this.photoPath, required this.corners});

  final ScanEngine engine;
  final String photoPath;
  final PageCorners corners;

  @override
  State<CropScreen> createState() => _CropScreenState();
}

class _CropScreenState extends State<CropScreen> {
  static const _handle = 48.0;

  ui.Image? _photo;
  late PageCorners _corners = widget.corners;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final photo = await widget.engine.decode(widget.photoPath, longestSide: 1600);
    if (mounted) {
      setState(() => _photo = photo);
    } else {
      photo.dispose();
    }
  }

  @override
  void dispose() {
    _photo?.dispose();
    super.dispose();
  }

  Future<void> _find() async {
    final message = AppLocalizations.of(context).pageNotFound;
    final found = await widget.engine.detect(widget.photoPath);
    if (!mounted) return;
    if (found != null) {
      setState(() => _corners = found.corners);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  void _drag(int index, Offset change, Size area) {
    final old = _corners[index];
    final moved = Corner(
      (old.x + change.dx / area.width).clamp(0.0, 1.0),
      (old.y + change.dy / area.height).clamp(0.0, 1.0),
    );
    final corners = [..._corners]..[index] = moved;
    // Stop at positions that would fold the page over itself.
    if (isUsable(corners)) setState(() => _corners = corners);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = AppColors.of(context);
    final photo = _photo;
    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        leading: IconButton(
          tooltip: l10n.cancel,
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.close),
        ),
        title: Text(l10n.adjustEdges, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: Text(l10n.adjustEdgesHint, textAlign: TextAlign.center),
            ),
            Expanded(
              child: photo == null
                  ? const Center(child: CircularProgressIndicator())
                  : LayoutBuilder(builder: (context, constraints) => _editor(photo, constraints.biggest)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  OutlinedButton(onPressed: _find, child: Text(l10n.findPage)),
                  OutlinedButton(
                    onPressed: () => setState(() => _corners = wholePhoto),
                    child: Text(l10n.useWholePhoto),
                  ),
                  FilledButton(onPressed: () => Navigator.pop(context, _corners), child: Text(l10n.done)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _editor(ui.Image photo, Size space) {
    const margin = _handle / 2;
    final scale = min((space.width - _handle) / photo.width, (space.height - _handle) / photo.height);
    final area = Size(photo.width * scale, photo.height * scale);
    return Center(
      child: SizedBox(
        width: area.width + _handle,
        height: area.height + _handle,
        child: Stack(
          children: [
            Positioned(
              left: margin,
              top: margin,
              width: area.width,
              height: area.height,
              child: RawImage(image: photo, fit: BoxFit.fill, filterQuality: FilterQuality.medium),
            ),
            Positioned.fill(child: CustomPaint(painter: _EdgePainter(_corners, margin))),
            for (var i = 0; i < 4; i++)
              Positioned(
                left: _corners[i].x * area.width,
                top: _corners[i].y * area.height,
                width: _handle,
                height: _handle,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanUpdate: (details) => _drag(i, details.delta, area),
                  child: Center(
                    child: Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        border: Border.all(color: AppColors.highlight, width: 5),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _EdgePainter extends CustomPainter {
  _EdgePainter(this.corners, this.margin);

  final PageCorners corners;
  final double margin;

  @override
  void paint(Canvas canvas, Size size) {
    final area = Rect.fromLTRB(margin, margin, size.width - margin, size.height - margin);
    final page = Path()
      ..addPolygon([for (final c in corners) Offset(area.left + c.x * area.width, area.top + c.y * area.height)], true);
    canvas
      ..drawPath(
        Path.combine(PathOperation.difference, Path()..addRect(area), page),
        Paint()..color = const Color(0x80000000),
      )
      ..drawPath(
        page,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = AppColors.highlight,
      );
  }

  @override
  bool shouldRepaint(_EdgePainter old) => old.corners != corners || old.margin != margin;
}
