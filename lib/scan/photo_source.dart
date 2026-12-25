import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';

/// Only phones have a camera app that the scanner can open.
bool get hasCamera => Platform.isAndroid || Platform.isIOS;

/// Opens the phone's camera app. Returns null if no photo was taken.
Future<String?> takePhoto() async => (await ImagePicker().pickImage(source: ImageSource.camera))?.path;

Future<List<String>> chooseImages() async {
  if (hasCamera) return [for (final image in await ImagePicker().pickMultiImage()) image.path];
  final files = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: ['jpg', 'jpeg', 'png', 'webp', 'bmp'],
  );
  return [for (final file in files) ?file.path];
}

/// Photos taken while Android had closed the app to free memory.
Future<List<String>> lostPhotos() async {
  if (!Platform.isAndroid) return const [];
  final lost = await ImagePicker().retrieveLostData();
  return [for (final photo in lost.files ?? const <XFile>[]) photo.path];
}

/// On phones the pickers hand over temporary copies, which are no longer needed once a page is added.
Future<void> discardTemporary(String path) async {
  if (hasCamera) await File(path).delete();
}
