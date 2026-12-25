import 'package:flutter/foundation.dart';

/// A file that the user can add to the app.
@immutable
class DownloadItem {
  const DownloadItem({
    required this.id,
    required this.url,
    required this.bytes,
    required this.sha256,
    this.ending = 'traineddata',
  });

  /// Also the name that Tesseract uses for the language.
  final String id;

  /// Null for a file that is still being tested. It is not offered, but the user can add it from a file.
  final String? url;
  final int bytes;

  /// The fingerprint of the exact file. A file that does not match is never used.
  final String sha256;

  final String ending;

  String get fileName => '$id.$ending';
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

/// Our own model for lines of Sinhala. Not published yet.
const sinhalaModel = DownloadItem(
  id: 'sinhala-reader',
  url: null,
  bytes: 6548459,
  sha256: '86f4b74934b884592a7f50cf174d9788c8cd07b22aaac45954dc53439f5f2983',
  ending: 'onnx',
);

/// Languages that text can be read in.
const readingLanguages = [english, sinhala];
