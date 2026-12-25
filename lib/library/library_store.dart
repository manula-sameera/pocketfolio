import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../engine/pdf_inspector.dart';

@immutable
class LibraryItem {
  const LibraryItem({
    required this.id,
    required this.name,
    required this.path,
    required this.openedAt,
    required this.ownsFile,
    this.onlyCopy = false,
    this.pageCount,
    this.locked = false,
    this.lastPage = 1,
  });

  factory LibraryItem.fromJson(Map<String, dynamic> json) => LibraryItem(
    id: json['id'] as String,
    name: json['name'] as String,
    path: json['path'] as String,
    openedAt: DateTime.parse(json['openedAt'] as String),
    ownsFile: json['ownsFile'] as bool,
    onlyCopy: json['onlyCopy'] as bool? ?? false,
    pageCount: json['pageCount'] as int?,
    locked: json['locked'] as bool? ?? false,
    lastPage: json['lastPage'] as int? ?? 1,
  );

  final String id;
  final String name;
  final String path;
  final DateTime openedAt;

  /// True when [path] is a copy made by the app, which may delete it.
  final bool ownsFile;

  /// True for a document made in the app, such as a scan, which has no original elsewhere.
  final bool onlyCopy;
  final int? pageCount;
  final bool locked;
  final int lastPage;

  LibraryItem copyWith({DateTime? openedAt, int? lastPage}) => LibraryItem(
    id: id,
    name: name,
    path: path,
    openedAt: openedAt ?? this.openedAt,
    ownsFile: ownsFile,
    onlyCopy: onlyCopy,
    pageCount: pageCount,
    locked: locked,
    lastPage: lastPage ?? this.lastPage,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'path': path,
    'openedAt': openedAt.toIso8601String(),
    'ownsFile': ownsFile,
    'onlyCopy': onlyCopy,
    'pageCount': pageCount,
    'locked': locked,
    'lastPage': lastPage,
  };
}

/// The list of recent documents, saved as one JSON file in the app's own folder.
class LibraryStore extends ChangeNotifier {
  LibraryStore({required this.directory, required this.copyFiles, this.inspect = inspectPdf, DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final Directory directory;

  /// Phones hand the app a temporary file, so it must keep its own copy.
  /// Desktop files are opened where they are.
  final bool copyFiles;
  final PdfInspector inspect;
  final DateTime Function() _now;

  List<LibraryItem> _items = [];
  Future<void> _pendingSave = Future.value();

  /// Most recently opened first.
  List<LibraryItem> get items => List.unmodifiable(_items);

  File get _index => File(p.join(directory.path, 'library.json'));
  String _copyPath(String id) => p.join(directory.path, 'files', '$id.pdf');
  String _thumbnailPath(String id) => p.join(directory.path, 'thumbnails', '$id.png');
  File thumbnail(LibraryItem item) => File(_thumbnailPath(item.id));

  Future<void> load() async {
    await Directory(p.join(directory.path, 'files')).create(recursive: true);
    await Directory(p.join(directory.path, 'thumbnails')).create(recursive: true);
    if (await _index.exists()) {
      try {
        final list = jsonDecode(await _index.readAsString()) as List<dynamic>;
        _items = [for (final json in list) LibraryItem.fromJson(json as Map<String, dynamic>)];
        await _deleteLeftovers();
      } on Object {
        // Keep the unreadable list for repair instead of overwriting it.
        await _index.rename('${_index.path}.damaged');
      }
    }
    _sort();
    notifyListeners();
  }

  /// Deletes files of entries that are gone. Windows cannot delete a file while it is still open.
  Future<void> _deleteLeftovers() async {
    final ids = {for (final item in _items) item.id};
    for (final folder in ['files', 'thumbnails']) {
      await for (final file in Directory(p.join(directory.path, folder)).list()) {
        if (!ids.contains(p.basenameWithoutExtension(file.path))) await _tryDelete(File(file.path));
      }
    }
  }

  /// Adds the PDF at [path], or returns the existing entry for the same file.
  Future<LibraryItem> add(String path, {String? name}) async {
    final fileName = name ?? p.basename(path);
    final existing = await _find(path, fileName);
    if (existing != null) return markOpened(existing);

    return _add(path, fileName, keepCopy: copyFiles);
  }

  /// Adds a document made in the app. The library keeps its own copy of the file at [path].
  Future<LibraryItem> addCreated(String path, String name) => _add(path, name, keepCopy: true, onlyCopy: true);

  /// Saves the changed document at [path] over [item] if the app owns that file, or as a new document called [newName].
  Future<LibraryItem> saveChanges(LibraryItem item, String path, {required String newName}) async {
    if (!item.ownsFile) return addCreated(path, newName);
    final changed = await _add(path, item.name, keepCopy: true, onlyCopy: true, lastPage: item.lastPage);
    await remove(item);
    return changed;
  }

  Future<LibraryItem> _add(
    String path,
    String name, {
    required bool keepCopy,
    bool onlyCopy = false,
    int lastPage = 1,
  }) async {
    final id = _now().microsecondsSinceEpoch.toString();
    final target = keepCopy ? _copyPath(id) : p.absolute(path);
    try {
      if (keepCopy) await File(path).copy(target);
      final info = await inspect(target, _thumbnailPath(id));
      final item = LibraryItem(
        id: id,
        name: name,
        path: target,
        openedAt: _now(),
        ownsFile: keepCopy,
        onlyCopy: onlyCopy,
        pageCount: info.pageCount,
        locked: info.locked,
        lastPage: lastPage,
      );
      _items.add(item);
      await _changed();
      return item;
    } on Object {
      if (keepCopy) await _deleteIfPresent(File(target));
      await _deleteIfPresent(File(_thumbnailPath(id)));
      rethrow;
    }
  }

  Future<LibraryItem> markOpened(LibraryItem item) => _update(item.id, (i) => i.copyWith(openedAt: _now()));

  Future<void> setLastPage(String id, int page) async {
    if (_items.any((i) => i.id == id && i.lastPage != page)) await _update(id, (i) => i.copyWith(lastPage: page));
  }

  /// Removes the entry, its picture and the app's own copy. Never deletes a user's original file.
  Future<void> remove(LibraryItem item) async {
    _items.removeWhere((i) => i.id == item.id);
    await _changed();
    if (item.ownsFile) await _tryDelete(File(item.path));
    await _tryDelete(thumbnail(item));
  }

  Future<LibraryItem> _update(String id, LibraryItem Function(LibraryItem) change) async {
    final index = _items.indexWhere((i) => i.id == id);
    final updated = change(_items[index]);
    _items[index] = updated;
    await _changed();
    return updated;
  }

  Future<LibraryItem?> _find(String path, String name) async {
    for (final item in List.of(_items)) {
      if (!copyFiles) {
        if (p.equals(item.path, p.absolute(path))) return item;
      } else if (item.name == name && await _sameContent(File(item.path), File(path))) {
        return item;
      }
    }
    return null;
  }

  Future<void> _changed() {
    _sort();
    notifyListeners();
    final json = jsonEncode([for (final item in _items) item.toJson()]);
    // One write at a time, through a temporary file, so a crash cannot leave half a list.
    return _pendingSave = _pendingSave.catchError((_) {}).then((_) async {
      final temporary = File('${_index.path}.new');
      await temporary.writeAsString(json, flush: true);
      await temporary.rename(_index.path);
    });
  }

  void _sort() => _items.sort((a, b) => b.openedAt.compareTo(a.openedAt));

  /// A file that cannot be deleted now is deleted at the next start.
  static Future<void> _tryDelete(File file) async {
    try {
      await _deleteIfPresent(file);
    } on FileSystemException {
      return;
    }
  }

  static Future<void> _deleteIfPresent(File file) async {
    if (await file.exists()) await file.delete();
  }

  static Future<bool> _sameContent(File a, File b) async {
    if (!await a.exists() || await a.length() != await b.length()) return false;
    final left = await a.open();
    final right = await b.open();
    try {
      const chunk = 1 << 16;
      while (true) {
        final x = await left.read(chunk);
        final y = await right.read(chunk);
        if (!listEquals(x, y)) return false;
        if (x.isEmpty) return true;
      }
    } finally {
      await left.close();
      await right.close();
    }
  }
}
