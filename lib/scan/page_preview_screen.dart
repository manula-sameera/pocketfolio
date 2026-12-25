import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../theme.dart';
import 'crop_screen.dart';
import 'look_chips.dart';
import 'scan_session.dart';

/// Shows the pages of a scan one at a time, large enough to read. Swipe to turn the page, pinch to zoom.
class PagePreviewScreen extends StatefulWidget {
  const PagePreviewScreen({super.key, required this.session, required this.first});

  final ScanSession session;
  final ScanPage first;

  @override
  State<PagePreviewScreen> createState() => _PagePreviewScreenState();
}

class _PagePreviewScreenState extends State<PagePreviewScreen> {
  late int _index = widget.session.pages.indexOf(widget.first);
  late final _controller = PageController(initialPage: _index);
  bool _zoomed = false;

  ScanSession get _session => widget.session;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _adjust(ScanPage page) async {
    final corners = await showCropScreen(context, _session, page);
    if (corners != null) await _session.edit(page, page.edit.copyWith(corners: corners));
  }

  Future<void> _delete(ScanPage page) async {
    if (_session.pages.length == 1) Navigator.pop(context);
    await _session.remove(page);
  }

  void _useForAll(ScanPage page) {
    unawaited(_session.setLook(page.edit.look));
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context).appliedToAll)));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _session,
    builder: (context, _) {
      final pages = _session.pages;
      // The last page was deleted and this screen is closing.
      if (pages.isEmpty) return const Scaffold();
      return _scaffold(AppLocalizations.of(context), pages, _index.clamp(0, pages.length - 1));
    },
  );

  Widget _scaffold(AppLocalizations l10n, List<ScanPage> pages, int index) {
    final page = pages[index];
    return Scaffold(
      backgroundColor: AppColors.of(context).canvas,
      appBar: AppBar(
        leading: IconButton(
          tooltip: l10n.back,
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back),
        ),
        title: Text(
          l10n.pagePosition(index + 1, pages.length),
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        actions: [
          IconButton(
            tooltip: l10n.adjustEdges,
            onPressed: () => unawaited(_adjust(page)),
            icon: const Icon(Icons.crop),
          ),
          IconButton(
            tooltip: l10n.rotate,
            onPressed: () =>
                unawaited(_session.edit(page, page.edit.copyWith(quarterTurns: (page.edit.quarterTurns + 1) % 4))),
            icon: const Icon(Icons.rotate_right),
          ),
          IconButton(
            tooltip: l10n.deletePage,
            onPressed: () => unawaited(_delete(page)),
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
      body: PageView.builder(
        controller: _controller,
        // A zoomed page is moved with the same gesture that turns pages.
        physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
        onPageChanged: (index) => setState(() {
          _index = index;
          _zoomed = false;
        }),
        itemCount: pages.length,
        itemBuilder: (context, index) => _LargePage(
          key: ValueKey(pages[index].id),
          page: pages[index],
          failed: l10n.pageFailed,
          onZoom: (zoomed) {
            if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
          },
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              LookChips(
                selected: page.edit.look,
                onSelected: (look) => unawaited(_session.edit(page, page.edit.copyWith(look: look))),
              ),
              if (pages.any((other) => other.edit.look != page.edit.look))
                TextButton(onPressed: () => _useForAll(page), child: Text(l10n.applyToAll)),
            ],
          ),
        ),
      ),
    );
  }
}

class _LargePage extends StatefulWidget {
  const _LargePage({super.key, required this.page, required this.failed, required this.onZoom});

  final ScanPage page;
  final String failed;
  final ValueChanged<bool> onZoom;

  @override
  State<_LargePage> createState() => _LargePageState();
}

class _LargePageState extends State<_LargePage> {
  final _view = TransformationController();

  @override
  void dispose() {
    _view.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final page = widget.page;
    if (page.failed) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(widget.failed, textAlign: TextAlign.center),
        ),
      );
    }
    final result = page.result;
    if (result == null) return const Center(child: CircularProgressIndicator());
    return Stack(
      fit: StackFit.expand,
      children: [
        InteractiveViewer(
          transformationController: _view,
          maxScale: 6,
          onInteractionEnd: (_) => widget.onZoom(_view.value.getMaxScaleOnAxis() > 1.01),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Image.file(File(result.path), fit: BoxFit.contain, gaplessPlayback: true, cacheWidth: 1800),
          ),
        ),
        if (!page.ready) const Center(child: CircularProgressIndicator()),
      ],
    );
  }
}
