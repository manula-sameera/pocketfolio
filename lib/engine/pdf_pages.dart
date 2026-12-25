import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:pdfium_dart/pdfium_dart.dart';
import 'package:pdfrx/pdfrx.dart';

/// A PDF that pages are taken from.
class PageSource {
  const PageSource(this.path, {this.password});

  final String path;
  final String? password;

  /// Throws a [PdfPasswordException] if the password is missing or wrong.
  Future<PdfDocument> open() async {
    await pdfrxFlutterInitialize();
    var tries = 0;
    return PdfDocument.openFile(path, passwordProvider: () => tries++ == 0 ? password : null);
  }
}

/// One page of the new document.
@immutable
class PagePick {
  const PagePick(this.source, this.pageNumber, {this.quarterTurns = 0});

  final PageSource source;

  /// Counted from 1.
  final int pageNumber;

  /// Clockwise, added to the turn the page already has.
  final int quarterTurns;

  PagePick turned() => PagePick(source, pageNumber, quarterTurns: (quarterTurns + 1) % 4);
}

/// True if [picks] uses every page of [base], so the new file can keep its bookmarks and password.
bool keepsWholeFile(PageSource base, int basePageCount, List<PagePick> picks) =>
    {
      for (final pick in picks)
        if (identical(pick.source, base)) pick.pageNumber,
    }.length ==
    basePageCount;

/// Writes [picks] to a new file at [target]. The sources are not changed.
///
/// While every page of [base] is used, the result is a changed copy of it and keeps its bookmarks and password.
/// Once a page is left out, the pages go into a fresh file. Deleting them from a copy could leave their content
/// inside the file, because bookmarks and links still point to them.
///
/// This calls PDFium directly. In pdfrx 3.8.2, reordering or removing pages of an open file saves the wrong pages.
Future<void> writePages({required PageSource base, required List<PagePick> picks, required String target}) async {
  if (picks.isEmpty) throw ArgumentError.value(picks, 'picks', 'must not be empty');
  final open = <PageSource, PdfDocument>{};
  PdfDocument? fresh;
  try {
    final original = open[base] = await base.open();
    for (final pick in picks) {
      open[pick.source] ??= await pick.source.open();
    }
    final changeCopy = keepsWholeFile(base, original.pages.length, picks);
    final document = changeCopy ? original : fresh = await PdfDocument.createNew(sourceName: target);
    final handles = <PageSource, int>{
      for (final MapEntry(key: source, value: opened) in open.entries)
        source: await opened.useNativeDocumentHandle((handle) => handle),
    };
    await document.useNativeDocumentHandle(
      (handle) => _arrange(
        document: handle,
        existing: changeCopy ? (base, original.pages.length) : null,
        handles: handles,
        picks: picks,
      ),
    );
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
    await fresh?.dispose();
    for (final document in open.values) {
      await document.dispose();
    }
  }
}

void _arrange({
  required int document,
  required (PageSource, int)? existing,
  required Map<PageSource, int> handles,
  required List<PagePick> picks,
}) => using((arena) {
  final pdfium = getPdfium(modulePath: Pdfrx.pdfiumModulePath);
  final target = FPDF_DOCUMENT.fromAddress(document);
  void check(int result, String step) {
    if (result == 0) throw PdfException('PDFium could not $step.');
  }

  // Where each picked page stands in the document before sorting.
  final places = List.filled(picks.length, 0);
  var count = existing?.$2 ?? 0;
  for (final MapEntry(key: source, value: handle) in handles.entries) {
    final wanted = [
      for (var i = 0; i < picks.length; i++)
        if (identical(picks[i].source, source)) i,
    ];
    if (identical(source, existing?.$1)) {
      for (final i in wanted) {
        places[i] = picks[i].pageNumber - 1;
      }
    } else if (wanted.isNotEmpty) {
      // One call for each file, so that its fonts and images are copied once.
      final numbers = arena<Int>(wanted.length);
      for (var n = 0; n < wanted.length; n++) {
        numbers[n] = picks[wanted[n]].pageNumber - 1;
        places[wanted[n]] = count + n;
      }
      final from = FPDF_DOCUMENT.fromAddress(handle);
      check(pdfium.FPDF_ImportPagesByIndex(target, from, numbers, wanted.length, count), 'copy pages');
      count += wanted.length;
    }
  }

  final order = arena<Int>(places.length);
  for (var i = 0; i < places.length; i++) {
    order[i] = places[i];
  }
  check(pdfium.FPDF_MovePages(target, order, places.length, 0), 'move pages');

  for (var i = 0; i < picks.length; i++) {
    if (picks[i].quarterTurns % 4 == 0) continue;
    final page = pdfium.FPDF_LoadPage(target, i);
    if (page == nullptr) throw const PdfException('PDFium could not open a page.');
    pdfium.FPDFPage_SetRotation(page, (pdfium.FPDFPage_GetRotation(page) + picks[i].quarterTurns) % 4);
    pdfium.FPDF_ClosePage(page);
  }
});
