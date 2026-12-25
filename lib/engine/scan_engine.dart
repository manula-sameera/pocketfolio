import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:pdfrx/pdfrx.dart';

import 'page_finder.dart';
import 'page_image.dart';

/// Longest side of a page kept for the PDF. This is about 275 dots per inch on A4.
const _workingSize = 3200;

/// What the scan screens need from the image and PDF code. Tests replace it.
class ScanEngine {
  const ScanEngine();

  /// Reads a photo at a size the phone can handle, turned the right way up.
  Future<ui.Image> decode(String path, {int longestSide = _workingSize}) async {
    final buffer = await ui.ImmutableBuffer.fromFilePath(path);
    final codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (width, height) {
        final scale = min(1.0, longestSide / max(width, height));
        return ui.TargetImageSize(width: max(1, (width * scale).round()), height: max(1, (height * scale).round()));
      },
    );
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  /// The page's corners, or null when no page stands out.
  Future<FoundPage?> detect(String path) async {
    final photo = await _pixels(path, 960);
    return Isolate.run(() => findPageWithDoubt(photo));
  }

  /// Writes the finished page to [target] as a JPEG and returns its size in pixels.
  Future<({int width, int height})> render({
    required String source,
    required String target,
    required PageCorners corners,
    required int quarterTurns,
    required ScanLook look,
  }) async {
    final photo = await _pixels(source, _workingSize);
    return Isolate.run(() {
      final page = straighten(photo, corners, quarterTurns: quarterTurns);
      applyLook(page, look);
      File(target).writeAsBytesSync(encodePageJpeg(page), flush: true);
      return (width: page.width, height: page.height);
    });
  }

  /// Puts each JPEG on its own page, with the longest side as long as A4.
  Future<void> writePdf(List<({String path, int width, int height})> pages, String target) async {
    await pdfrxFlutterInitialize();
    final sources = <PdfDocument>[];
    final document = await PdfDocument.createNew(sourceName: target);
    try {
      for (final page in pages) {
        final scale = 842 / max(page.width, page.height);
        sources.add(
          await PdfDocument.createFromJpegData(
            await File(page.path).readAsBytes(),
            width: page.width * scale,
            height: page.height * scale,
            sourceName: page.path,
          ),
        );
      }
      document.pages = [for (final source in sources) source.pages.single];
      final file = await File(target).open(mode: FileMode.write);
      try {
        await document.saveTo((bytes, _) async {
          await file.writeFrom(bytes);
          return bytes.length;
        });
        await file.flush();
      } finally {
        await file.close();
      }
    } finally {
      await document.dispose();
      for (final source in sources) {
        await source.dispose();
      }
    }
  }

  Future<PageImage> _pixels(String path, int longestSide) async {
    final image = await decode(path, longestSide: longestSide);
    try {
      // Clear parts of a picture become white, like paper.
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder)
        ..drawColor(const ui.Color(0xFFFFFFFF), ui.BlendMode.src)
        ..drawImage(image, ui.Offset.zero, ui.Paint());
      final picture = recorder.endRecording();
      final flat = await picture.toImage(image.width, image.height);
      picture.dispose();
      try {
        final bytes = await flat.toByteData();
        return PageImage(flat.width, flat.height, Uint8List.sublistView(bytes!));
      } finally {
        flat.dispose();
      }
    } finally {
      image.dispose();
    }
  }
}
