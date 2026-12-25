import 'dart:async';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/page_finder.dart';
import '../engine/page_image.dart';
import '../l10n/app_localizations.dart';
import '../theme.dart';
import 'photo_source.dart';
import 'scan_session.dart';
import 'steady_page.dart';

const _channel = MethodChannel('pocketfolio/camera');

/// Asks for the camera permission if needed. Returns true if the camera may be used.
Future<bool> requestCamera() async => await _channel.invokeMethod<bool>('requestPermission') ?? false;

/// Looks for the page away from the main thread. It is outside the screen's state, which can't be sent along.
Future<FoundPage?> _find(Map<Object?, Object?> frame) {
  final bytes = frame['bytes']! as Uint8List;
  final width = frame['width']! as int, height = frame['height']! as int, rowStride = frame['rowStride']! as int;
  return Isolate.run(() => findPageInPreview(bytes, width: width, height: height, rowStride: rowStride));
}

/// The live camera. Each photo is added to the scan, and the user stays here until all pages are taken.
class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key, required this.session});

  final ScanSession session;

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> {
  final _steady = SteadyPage();
  final _clock = Stopwatch()..start();
  PageCorners? _corners;
  CameraAdvice _advice = CameraAdvice.searching;
  bool _automatic = true;
  bool _ready = false;
  bool _hasTorch = false;
  bool _torch = false;
  bool _taking = false;

  @override
  void initState() {
    super.initState();
    unawaited(SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]));
    _channel.setMethodCallHandler(_onCall);
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    unawaited(SystemChrome.setPreferredOrientations([]));
    super.dispose();
  }

  void _message(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _onCall(MethodCall call) async {
    if (!mounted) return;
    switch (call.method) {
      case 'ready':
        setState(() {
          _ready = true;
          _hasTorch = call.arguments == true;
        });
        _nextFrame();
      case 'failed':
        _message(AppLocalizations.of(context).cameraUnavailable);
      case 'frame':
        // Not awaited, so that the camera is not held up.
        unawaited(_onFrame(call.arguments as Map<Object?, Object?>));
    }
  }

  void _nextFrame() => unawaited(_channel.invokeMethod<void>('nextFrame'));

  Future<void> _onFrame(Map<Object?, Object?> frame) async {
    final rotation = frame['rotation']! as int;
    final seen = await _find(frame);
    if (!mounted) return;
    // A photo being taken asks for the next frame when it is done.
    if (_taking) return;
    final found = seen == null ? null : (corners: uprightCorners(seen.corners, rotation), certain: seen.certain);
    final (:advice, :take) = _steady.add(found, _clock.elapsed);
    setState(() {
      _corners = found?.corners;
      _advice = advice;
    });
    if (take && _automatic) {
      await _take();
    } else {
      _nextFrame();
    }
  }

  Future<void> _take() async {
    if (_taking || !_ready) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _taking = true);
    final seen = _corners;
    try {
      final path = await _channel.invokeMethod<String>('takePhoto');
      unawaited(HapticFeedback.mediumImpact());
      try {
        await widget.session.addPhoto(path!, seen: seen);
      } finally {
        await discardTemporary(path!);
      }
      _steady.photoTaken(seen);
    } on Exception {
      _message(l10n.cameraUnavailable);
    } finally {
      if (mounted) {
        setState(() => _taking = false);
        _nextFrame();
      }
    }
  }

  Future<void> _toggleTorch() async {
    setState(() => _torch = !_torch);
    await _channel.invokeMethod<void>('setTorch', _torch);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return PopScope(
      // Leaving in the middle of a photo would lose it.
      canPop: !_taking,
      child: Theme(
        data: buildTheme(Brightness.dark),
        child: Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            shape: const Border(),
            leading: IconButton(
              tooltip: l10n.back,
              onPressed: _taking ? null : () => Navigator.pop(context),
              icon: const Icon(Icons.arrow_back),
            ),
            title: Text(l10n.camera, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
            actions: [
              if (_hasTorch)
                IconButton(
                  tooltip: l10n.torch,
                  isSelected: _torch,
                  onPressed: _toggleTorch,
                  icon: Icon(_torch ? Icons.flash_on : Icons.flash_off),
                ),
            ],
          ),
          body: SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: 3 / 4,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          const AndroidView(viewType: 'pocketfolio/camera_view'),
                          CustomPaint(painter: _OutlinePainter(_corners, sure: _advice == CameraAdvice.hold)),
                          Align(alignment: const Alignment(0, 0.92), child: _advicePill(l10n)),
                          if (_taking) const ColoredBox(color: Color(0x66000000)),
                          if (_taking || !_ready) const Center(child: CircularProgressIndicator()),
                        ],
                      ),
                    ),
                  ),
                ),
                _controls(l10n),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _advicePill(AppLocalizations l10n) => Semantics(
    liveRegion: true,
    child: DecoratedBox(
      decoration: BoxDecoration(color: const Color(0xCC191919), borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Text(
          switch (_advice) {
            CameraAdvice.searching => l10n.cameraSearching,
            CameraAdvice.next => l10n.cameraNext,
            CameraAdvice.hold when _automatic => l10n.cameraHold,
            _ => l10n.cameraUnsure,
          },
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
    ),
  );

  Widget _controls(AppLocalizations l10n) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
    child: Column(
      children: [
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(value: true, label: Text(l10n.automatic)),
            ButtonSegment(value: false, label: Text(l10n.manual)),
          ],
          selected: {_automatic},
          onSelectionChanged: (value) => setState(() => _automatic = value.single),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            const Spacer(),
            Semantics(
              button: true,
              label: l10n.takePhoto,
              child: InkResponse(
                radius: 44,
                onTap: _taking || !_ready ? null : _take,
                child: Container(
                  width: 72,
                  height: 72,
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 3),
                  ),
                  child: const DecoratedBox(
                    decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white),
                  ),
                ),
              ),
            ),
            Expanded(
              child: ListenableBuilder(
                listenable: widget.session,
                builder: (context, _) => widget.session.pages.isEmpty
                    ? const SizedBox()
                    : Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton(
                          onPressed: _taking ? null : () => Navigator.pop(context),
                          child: Text(l10n.doneCount(widget.session.pages.length)),
                        ),
                      ),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

class _OutlinePainter extends CustomPainter {
  _OutlinePainter(this.corners, {required this.sure});

  final PageCorners? corners;
  final bool sure;

  @override
  void paint(Canvas canvas, Size size) {
    final corners = this.corners;
    if (corners == null) return;
    final page = Path()..addPolygon([for (final c in corners) Offset(c.x * size.width, c.y * size.height)], true);
    if (sure) canvas.drawPath(page, Paint()..color = AppColors.highlight.withValues(alpha: 0.18));
    canvas.drawPath(
      page,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = sure ? 4 : 2
        ..color = AppColors.highlight.withValues(alpha: sure ? 1 : 0.6),
    );
  }

  @override
  bool shouldRepaint(_OutlinePainter old) => old.corners != corners || old.sure != sure;
}
