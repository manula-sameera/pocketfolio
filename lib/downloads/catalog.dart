import 'package:flutter/foundation.dart';

/// A file that the user can add to the app.
@immutable
class DownloadItem {
  const DownloadItem({required this.id, required this.url, required this.bytes, required this.sha256});

  /// Also the name that Tesseract uses for the language.
  final String id;
  final String url;
  final int bytes;

  /// The fingerprint of the exact file. A file that does not match is never used.
  final String sha256;

  String get fileName => '$id.traineddata';
}

/// The `downloads` branch of the app's own repository, at a fixed commit.
const _tesseractFiles =
    'https://raw.githubusercontent.com/manula-sameera/pocketfolio/7761e1206764c79325720d33bdbae58416bebd90/tesseract-fast';

const english = DownloadItem(
  id: 'eng',
  url: '$_tesseractFiles/eng.traineddata',
  bytes: 4113088,
  sha256: '7d4322bd2a7749724879683fc3912cb542f19906c83bcc1a52132556427170b2',
);

const sinhala = DownloadItem(
  id: 'sin',
  url: '$_tesseractFiles/sin.traineddata',
  bytes: 1727413,
  sha256: 'bc75c6df2375a30c9f7e759fa7d4b58ae3ecf9ce72668a702d01acb13e551422',
);

/// Languages that text can be read in.
const readingLanguages = [english, sinhala];
