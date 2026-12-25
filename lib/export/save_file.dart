import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;

const _types = {
  '.docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  '.xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  '.html': 'text/html',
  '.md': 'text/markdown',
  '.zip': 'application/zip',
  '.jpg': 'image/jpeg',
  '.png': 'image/png',
  '.pdf': 'application/pdf',
};

/// Lets the user choose where to save [file] as [name], without its ending. False if they chose nothing.
Future<bool> saveFile(File file, String name) async {
  final ending = p.extension(file.path);
  final fileName = '$name$ending', type = _types[ending]!;
  if (FilePicker.supportsSaveFileFromStream) {
    final data = file.openRead().map(Uint8List.fromList);
    return await FilePicker.saveFileFromStream(fileName: fileName, data: data, mimeType: type) != null;
  }
  // Windows and Linux can only save a file that is whole in memory.
  return await FilePicker.saveFile(fileName: fileName, bytes: await file.readAsBytes(), mimeType: type) != null;
}
