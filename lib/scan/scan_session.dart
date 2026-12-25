import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../engine/page_image.dart';
import '../engine/scan_engine.dart';

/// What the user chose for one page.
@immutable
class PageEdit {
  const PageEdit({required this.corners, this.quarterTurns = 0, this.look = ScanLook.colour});

  factory PageEdit.fromJson(Map<String, dynamic> json) => PageEdit(
    corners: [
      for (final c in json['corners'] as List<dynamic>)
        Corner(((c as List<dynamic>)[0] as num).toDouble(), (c[1] as num).toDouble()),
    ],
    quarterTurns: json['quarterTurns'] as int,
    look: ScanLook.values.byName(json['look'] as String),
  );

  final PageCorners corners;
  final int quarterTurns;
  final ScanLook look;

  PageEdit copyWith({PageCorners? corners, int? quarterTurns, ScanLook? look}) => PageEdit(
    corners: corners ?? this.corners,
    quarterTurns: quarterTurns ?? this.quarterTurns,
    look: look ?? this.look,
  );

  Map<String, dynamic> toJson() => {
    'corners': [
      for (final c in corners) [c.x, c.y],
    ],
    'quarterTurns': quarterTurns,
    'look': look.name,
  };
}

class ScanPage {
  ScanPage._(this.id, this.edit);

  final String id;
  PageEdit edit;

  /// The finished picture, and the edit it was made from.
  ({String path, int width, int height})? result;
  PageEdit? _resultEdit;
  PageEdit? _failedEdit;

  bool get ready => result != null && identical(edit, _resultEdit);
  bool get failed => identical(edit, _failedEdit);
}

/// The scan in progress. It is saved after each change, because Android may close the app while the camera is open.
class ScanSession extends ChangeNotifier {
  ScanSession({required this.directory, this.engine = const ScanEngine()});

  final Directory directory;
  final ScanEngine engine;

  final List<ScanPage> _pages = [];
  Future<void>? _rendering;
  Future<void> _pendingSave = Future.value();
  int _nextId = 0;
  ScanLook _look = ScanLook.colour;

  List<ScanPage> get pages => List.unmodifiable(_pages);
  ScanLook get look => _look;
  bool get ready => _pages.isNotEmpty && _pages.every((page) => page.ready);

  File get _index => File(p.join(directory.path, 'session.json'));
  String photoPath(ScanPage page) => p.join(directory.path, '${page.id}.photo');

  Future<void> load() async {
    await directory.create(recursive: true);
    // Finished pictures are made again from the photos.
    await for (final file in directory.list()) {
      if (file.path.endsWith('.jpg')) await file.delete();
    }
    if (!await _index.exists()) return;
    try {
      final json = jsonDecode(await _index.readAsString()) as Map<String, dynamic>;
      _nextId = json['nextId'] as int;
      _look = ScanLook.values.byName(json['look'] as String);
      for (final entry in json['pages'] as List<dynamic>) {
        final map = entry as Map<String, dynamic>;
        final page = ScanPage._(map['id'] as String, PageEdit.fromJson(map));
        if (await File(photoPath(page)).exists()) _pages.add(page);
      }
    } on Object {
      // The photos stay in the folder, and a later scan does not reuse their names.
      _pages.clear();
      _nextId = DateTime.now().millisecondsSinceEpoch;
    }
    _render();
  }

  /// Adds a photo as the last page and finds its edges. Throws if it is not a picture that can be read.
  ///
  /// [seen] is where the camera view showed the page. It is used when the photo itself gives no certain answer.
  Future<ScanPage> addPhoto(String path, {PageCorners? seen}) async {
    final page = ScanPage._('page-${_nextId++}', PageEdit(corners: wholePhoto, look: _look));
    final photo = await File(path).copy(photoPath(page));
    try {
      final found = await engine.detect(photo.path);
      final corners = found == null || !found.certain ? seen ?? found?.corners : found.corners;
      if (corners != null) page.edit = page.edit.copyWith(corners: corners);
    } on Object {
      await photo.delete();
      rethrow;
    }
    _pages.add(page);
    await _changed();
    return page;
  }

  Future<void> edit(ScanPage page, PageEdit edit) {
    page.edit = edit;
    return _changed();
  }

  Future<void> setLook(ScanLook look) {
    _look = look;
    for (final page in _pages) {
      if (page.edit.look != look) page.edit = page.edit.copyWith(look: look);
    }
    return _changed();
  }

  Future<void> move(ScanPage page, int to) {
    _pages
      ..remove(page)
      ..insert(to.clamp(0, _pages.length), page);
    return _changed();
  }

  Future<void> remove(ScanPage page) async {
    _pages.remove(page);
    await _changed();
    await _deleteFiles(page);
  }

  /// Throws the scan away.
  Future<void> clear() async {
    final old = List.of(_pages);
    _pages.clear();
    await _changed();
    for (final page in old) {
      await _deleteFiles(page);
    }
  }

  /// Writes all pages to a new PDF in the session folder. The caller moves it and then calls [clear].
  Future<File> writePdf() async {
    while (_rendering != null) {
      await _rendering;
    }
    if (!ready) throw StateError('A page is missing or could not be made');
    final file = File(p.join(directory.path, 'scan.pdf'));
    await engine.writePdf([for (final page in _pages) page.result!], file.path);
    return file;
  }

  Future<void> _changed() {
    notifyListeners();
    _render();
    final json = jsonEncode({
      'nextId': _nextId,
      'look': _look.name,
      'pages': [
        for (final page in _pages) {'id': page.id, ...page.edit.toJson()},
      ],
    });
    return _pendingSave = _pendingSave.catchError((_) {}).then((_) async {
      final temporary = File('${_index.path}.new');
      await temporary.writeAsString(json, flush: true);
      await temporary.rename(_index.path);
    });
  }

  void _render() {
    _rendering ??= _renderAll().whenComplete(() {
      _rendering = null;
      if (_nextToRender != null) _render();
    });
  }

  ScanPage? get _nextToRender => _pages.where((page) => !page.ready && !page.failed).firstOrNull;

  /// Makes finished pictures one page at a time, to keep memory use low.
  Future<void> _renderAll() async {
    // Let the caller finish its change first.
    await Future<void>.delayed(Duration.zero);
    while (true) {
      final page = _nextToRender;
      if (page == null) return;
      final edit = page.edit;
      final target = p.join(directory.path, '${page.id}-${DateTime.now().microsecondsSinceEpoch}.jpg');
      final ({int width, int height}) size;
      try {
        size = await engine.render(
          source: photoPath(page),
          target: target,
          corners: edit.corners,
          quarterTurns: edit.quarterTurns,
          look: edit.look,
        );
      } on Object {
        // Removing a page while it is being made ends here too.
        page._failedEdit = edit;
        await _deleteIfPresent(target);
        notifyListeners();
        continue;
      }
      final old = page.result;
      page
        ..result = (path: target, width: size.width, height: size.height)
        .._resultEdit = edit;
      if (old != null) await _deleteIfPresent(old.path);
      if (!_pages.contains(page)) await _deleteFiles(page);
      notifyListeners();
    }
  }

  Future<void> _deleteFiles(ScanPage page) async {
    await _deleteIfPresent(photoPath(page));
    if (page.result case final result?) await _deleteIfPresent(result.path);
  }

  static Future<void> _deleteIfPresent(String path) async {
    final file = File(path);
    if (await file.exists()) await file.delete();
  }
}
