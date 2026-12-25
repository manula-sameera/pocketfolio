import 'dart:ffi';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Opens one of the app's own libraries from `native/`.
///
/// Tests set `POCKETFOLIO_LIBRARIES` to the folder with the built files, because they do not run inside the built app.
DynamicLibrary openNative(String name) {
  final file = Platform.isWindows ? '$name.dll' : 'lib$name.so';
  if (Platform.environment['POCKETFOLIO_LIBRARIES'] case final folder?) {
    return DynamicLibrary.open(p.join(folder, file));
  }
  if (Platform.isAndroid) return DynamicLibrary.open(file);
  final folder = p.dirname(Platform.resolvedExecutable);
  return DynamicLibrary.open(Platform.isWindows ? p.join(folder, file) : p.join(folder, 'lib', file));
}
