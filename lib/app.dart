import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'downloads/download_store.dart';
import 'downloads/downloads_screen.dart';
import 'l10n/app_localizations.dart';
import 'library/library_screen.dart';
import 'library/library_store.dart';
import 'reader/reader_screen.dart';
import 'scan/photo_source.dart';
import 'scan/scan_screen.dart';
import 'scan/scan_session.dart';
import 'settings/settings_screen.dart';
import 'settings/settings_store.dart';
import 'theme.dart';
import 'updates/update_dialog.dart';
import 'updates/update_store.dart';

class PocketFolioApp extends StatelessWidget {
  const PocketFolioApp({
    super.key,
    required this.library,
    required this.scan,
    required this.downloads,
    required this.settings,
    required this.updates,
    this.initialFile,
  });

  final LibraryStore library;
  final ScanSession scan;
  final DownloadStore downloads;
  final SettingsStore settings;
  final UpdateStore updates;

  /// A PDF given on the command line, for example by "Open with" on Windows.
  final String? initialFile;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: settings,
    builder: (context, _) => MaterialApp(
      onGenerateTitle: (context) => AppLocalizations.of(context).appName,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: settings.themeMode,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: HomeShell(
        library: library,
        scan: scan,
        downloads: downloads,
        settings: settings,
        updates: updates,
        initialFile: initialFile,
      ),
    ),
  );
}

class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.library,
    required this.scan,
    required this.downloads,
    required this.settings,
    required this.updates,
    this.initialFile,
  });

  final LibraryStore library;
  final ScanSession scan;
  final DownloadStore downloads;
  final SettingsStore settings;
  final UpdateStore updates;
  final String? initialFile;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;
  bool _picking = false;

  /// An update was found by itself and the user has not been asked about it yet.
  bool _updateToOffer = false;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(_lookForUpdate()));
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_lookForUpdate()));
    if (widget.initialFile case final path?) {
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_addAndOpen(path)));
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_resumeScan()));
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _lookForUpdate() async {
    if (await widget.updates.checkOnOpen()) _updateToOffer = true;
    _offerUpdate();
  }

  /// Asks only on the main screen, so a document or a scan is never interrupted.
  void _offerUpdate() {
    if (!_updateToOffer || !mounted || ModalRoute.of(context)?.isCurrent != true) return;
    _updateToOffer = false;
    unawaited(showUpdateDialog(context, widget.updates));
  }

  /// Reopens a scan that was cut off, including a photo taken while Android had closed the app.
  Future<void> _resumeScan() async {
    final photos = await lostPhotos();
    if (mounted && (photos.isNotEmpty || widget.scan.pages.isNotEmpty)) await _scan(photos: photos);
  }

  Future<void> _scan({List<String> photos = const []}) async {
    final item = await Navigator.of(context).push(
      MaterialPageRoute<LibraryItem>(
        builder: (_) => ScanScreen(session: widget.scan, library: widget.library, initialPhotos: photos),
      ),
    );
    if (item != null && mounted) return _show(item);
    _offerUpdate();
  }

  void _message(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _pickFile() async {
    if (_picking) return;
    _picking = true;
    try {
      final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['pdf']);
      final path = file?.path;
      if (path == null) return;
      await _addAndOpen(path, name: file!.name);
      // The library has its own copy now, so the picker's temporary copy is not needed.
      if (widget.library.copyFiles) await FilePicker.clearTemporaryFiles();
    } finally {
      _picking = false;
    }
  }

  Future<void> _addAndOpen(String path, {String? name}) async {
    final l10n = AppLocalizations.of(context);
    try {
      final item = await widget.library.add(path, name: name);
      if (mounted) await _show(item);
    } on Exception {
      if (mounted) _message(l10n.cannotOpen);
    }
  }

  Future<void> _openItem(LibraryItem item) async {
    final l10n = AppLocalizations.of(context);
    if (!await File(item.path).exists()) {
      if (mounted) _message(l10n.fileMissing);
      return;
    }
    final opened = await widget.library.markOpened(item);
    if (mounted) await _show(opened);
  }

  Future<void> _show(LibraryItem item) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ReaderScreen(item: item, library: widget.library, downloads: widget.downloads),
      ),
    );
    _offerUpdate();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final wide = MediaQuery.sizeOf(context).width >= tabletWidth;
    final body = switch (_tab) {
      0 => LibraryScreen(library: widget.library, onOpenFile: _pickFile, onScan: _scan, onOpenItem: _openItem),
      1 => DownloadsScreen(downloads: widget.downloads),
      _ => SettingsScreen(settings: widget.settings, updates: widget.updates),
    };
    void select(int tab) => setState(() => _tab = tab);
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.keyO, control: true): _pickFile},
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: wide
              ? Row(
                  children: [
                    NavigationRail(
                      labelType: NavigationRailLabelType.all,
                      selectedIndex: _tab,
                      onDestinationSelected: select,
                      destinations: [
                        NavigationRailDestination(
                          icon: const Icon(Icons.collections_bookmark_outlined),
                          label: Text(l10n.library),
                        ),
                        NavigationRailDestination(
                          icon: const Icon(Icons.download_outlined),
                          label: Text(l10n.downloads),
                        ),
                        NavigationRailDestination(icon: const Icon(Icons.tune), label: Text(l10n.settings)),
                      ],
                    ),
                    const VerticalDivider(),
                    Expanded(child: body),
                  ],
                )
              : body,
          bottomNavigationBar: wide
              ? null
              : NavigationBar(
                  selectedIndex: _tab,
                  onDestinationSelected: select,
                  destinations: [
                    NavigationDestination(icon: const Icon(Icons.collections_bookmark_outlined), label: l10n.library),
                    NavigationDestination(icon: const Icon(Icons.download_outlined), label: l10n.downloads),
                    NavigationDestination(icon: const Icon(Icons.tune), label: l10n.settings),
                  ],
                ),
        ),
      ),
    );
  }
}
