import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:ffi/ffi.dart';
import 'package:pdfium_dart/pdfium_dart.dart';
import 'package:pdfrx/pdfrx.dart';

import 'field_text.dart';
import 'form_field.dart';
import 'pdf_pages.dart';
import 'pdf_places.dart';
import 'text/shaper.dart';
import 'text/truetype.dart';

/// True if [document] has form fields that can be filled in.
Future<bool> hasForm(PdfDocument document) => document.useNativeDocumentHandle((address) {
  // Newer forms made only with XFA have no fields that PDFium can read.
  const standard = 1, xfaWithFields = 3;
  final type = getPdfium(modulePath: Pdfrx.pdfiumModulePath).FPDF_GetFormType(FPDF_DOCUMENT.fromAddress(address));
  return type == standard || type == xfaWithFields;
});

/// The places to fill in, page by page, in the order that the form gives them. Locked fields are left out.
Future<List<FormEntry>> readForm(PageSource source) => _withForm(source, (form) => form.read());

/// Writes a copy of [source] to [target] with [answers] filled in. The form can still be changed afterwards.
///
/// [font] draws the letters that the form's own font lacks, such as Sinhala. Throws [MissingLetter] if it lacks one too.
Future<void> fillForm({
  required PageSource source,
  required Map<FormEntry, FieldAnswer> answers,
  required Uint8List font,
  required String target,
}) => _withForm(source, (form) {
  form
    ..fill(answers, font)
    ..save(target);
});

/// Opens the file apart from the viewer, because filling needs a form of its own.
Future<T> _withForm<T>(PageSource source, T Function(_Form) job) async {
  // Checks the password and gives a clear error for a damaged file.
  await (await source.open()).dispose();
  return PdfrxEntryFunctions.instance.suspendPdfiumWorkerDuringAction(
    () => using((arena) {
      final pdfium = getPdfium(modulePath: Pdfrx.pdfiumModulePath);
      final document = pdfium.FPDF_LoadDocument(
        source.path.toNativeUtf8(allocator: arena).cast(),
        source.password == null ? nullptr : source.password!.toNativeUtf8(allocator: arena).cast(),
      );
      if (document == nullptr) throw const PdfException('PDFium could not open the form.');
      final info = arena<FPDF_FORMFILLINFO>()..ref.version = 1;
      final handle = pdfium.FPDFDOC_InitFormFillEnvironment(document, info);
      try {
        if (handle == nullptr) throw const PdfException('PDFium could not open the form.');
        return job(_Form(pdfium, document, handle, arena));
      } finally {
        if (handle != nullptr) pdfium.FPDFDOC_ExitFormFillEnvironment(handle);
        pdfium.FPDF_CloseDocument(document);
      }
    }),
  );
}

class _Form {
  _Form(this.pdfium, this.document, this.handle, this.arena);

  final PDFium pdfium;
  final FPDF_DOCUMENT document;
  final FPDF_FORMHANDLE handle;
  final Arena arena;

  static const _normal = 0;

  void _check(int result) {
    if (result == 0) throw const PdfException('PDFium could not fill in the form.');
  }

  T _onPage<T>(int index, T Function(FPDF_PAGE page) job) {
    final page = pdfium.FPDF_LoadPage(document, index);
    if (page == nullptr) throw const PdfException('PDFium could not open a page.');
    pdfium.FORM_OnAfterLoadPage(page, handle);
    try {
      return job(page);
    } finally {
      pdfium
        ..FORM_OnBeforeClosePage(page, handle)
        ..FPDF_ClosePage(page);
    }
  }

  String _string(int Function(Pointer<FPDF_WCHAR> buffer, int length) read) {
    final length = read(nullptr, 0);
    if (length <= 2) return '';
    final buffer = arena<Uint8>(length);
    read(buffer.cast(), length);
    return buffer.cast<Utf16>().toDartString();
  }

  List<FormEntry> read() => [
    for (var page = 0; page < pdfium.FPDF_GetPageCount(document); page++) ..._onPage(page, (at) => _readPage(at, page)),
  ];

  List<FormEntry> _readPage(FPDF_PAGE page, int number) {
    final entries = <FormEntry>[];
    final count = pdfium.FPDFPage_GetAnnotCount(page);
    if (count == 0) return entries;
    final width = pdfium.FPDF_GetPageWidthF(page), height = pdfium.FPDF_GetPageHeightF(page);
    final left = arena<Int>(), top = arena<Int>();
    Offset shown(double x, double y) {
      const fine = 100;
      pdfium.FPDF_PageToDevice(page, 0, 0, (width * fine).round(), (height * fine).round(), 0, x, y, left, top);
      return Offset(left.value / fine, top.value / fine);
    }

    for (var i = 0; i < count; i++) {
      final annotation = pdfium.FPDFPage_GetAnnot(page, i);
      if (annotation == nullptr) continue;
      try {
        final entry = _readEntry(annotation, number, i, shown);
        if (entry != null) entries.add(entry);
      } finally {
        pdfium.FPDFPage_CloseAnnot(annotation);
      }
    }
    return entries;
  }

  FormEntry? _readEntry(FPDF_ANNOTATION annotation, int page, int index, Offset Function(double, double) shown) {
    final kind = switch (pdfium.FPDFAnnot_GetFormFieldType(handle, annotation)) {
      FPDF_FORMFIELD_TEXTFIELD => FieldKind.text,
      FPDF_FORMFIELD_CHECKBOX => FieldKind.checkbox,
      FPDF_FORMFIELD_RADIOBUTTON => FieldKind.radio,
      FPDF_FORMFIELD_COMBOBOX || FPDF_FORMFIELD_LISTBOX => FieldKind.choice,
      _ => null,
    };
    if (kind == null) return null;
    // Flags from the PDF format. A password or file field makes no sense on paper-like forms.
    const hidden = 1 << 1, noView = 1 << 5, lockedAnnotation = 1 << 6;
    const readOnly = 1, multiline = 1 << 12, password = 1 << 13, typed = 1 << 18, file = 1 << 20;
    final flags = pdfium.FPDFAnnot_GetFormFieldFlags(handle, annotation);
    if (pdfium.FPDFAnnot_GetFlags(annotation) & (hidden | noView | lockedAnnotation) != 0 || flags & readOnly != 0) {
      return null;
    }
    if (kind == FieldKind.text && flags & (password | file) != 0) return null;
    final rect = arena<FS_RECTF>();
    if (pdfium.FPDFAnnot_GetRect(annotation, rect) == 0) return null;
    final area = Rect.fromPoints(shown(rect.ref.left, rect.ref.top), shown(rect.ref.right, rect.ref.bottom));
    if (area.width < 1 || area.height < 1) return null;

    double number(String key) {
      final value = arena<Float>();
      final found = pdfium.FPDFAnnot_GetNumberValue(annotation, key.toNativeUtf8(allocator: arena).cast(), value);
      return found == 0 ? 0 : value.value;
    }

    final size = arena<Float>();
    final hasSize = kind == FieldKind.text || kind == FieldKind.choice;
    final name = _string((buffer, length) => pdfium.FPDFAnnot_GetFormFieldName(handle, annotation, buffer, length));
    final label = _string(
      (buffer, length) => pdfium.FPDFAnnot_GetFormFieldAlternateName(handle, annotation, buffer, length),
    );
    return FormEntry(
      page: page + 1,
      index: index,
      kind: kind,
      name: name,
      label: label.isEmpty ? name : label,
      area: area,
      answer: (
        text: hasSize
            ? _string((buffer, length) => pdfium.FPDFAnnot_GetFormFieldValue(handle, annotation, buffer, length))
                  .replaceAll(RegExp('\r\n?'), '\n')
            : '',
        ticked: !hasSize && pdfium.FPDFAnnot_IsChecked(handle, annotation) != 0,
      ),
      options: [
        if (kind == FieldKind.choice)
          for (var i = 0; i < pdfium.FPDFAnnot_GetOptionCount(handle, annotation); i++)
            _string((buffer, length) => pdfium.FPDFAnnot_GetOptionLabel(handle, annotation, i, buffer, length)),
      ],
      multiline: kind == FieldKind.text && flags & multiline != 0,
      canType: kind == FieldKind.choice && flags & typed != 0,
      maxLength: kind == FieldKind.text ? number('MaxLen').round() : 0,
      size: hasSize && pdfium.FPDFAnnot_GetFontSize(handle, annotation, size) != 0 ? size.value : 0,
      alignment: number('Q').round(),
    );
  }

  void fill(Map<FormEntry, FieldAnswer> answers, Uint8List fontData) {
    _Outlines? outlines;
    try {
      for (final page in {for (final entry in answers.keys) entry.page}) {
        _onPage(page - 1, (at) {
          for (final MapEntry(key: entry, value: answer) in answers.entries) {
            if (entry.page != page) continue;
            _withAnnotation(at, entry.index, (annotation) {
              switch (entry.kind) {
                case FieldKind.checkbox || FieldKind.radio:
                  _tick(at, annotation, answer.ticked);
                case FieldKind.choice when entry.options.contains(answer.text):
                  _check(pdfium.FORM_SetFocusedAnnot(handle, annotation));
                  _check(pdfium.FORM_SetIndexSelected(handle, at, entry.options.indexOf(answer.text), 1));
                case FieldKind.choice || FieldKind.text:
                  _type(at, annotation, answer.text);
              }
              pdfium.FORM_ForceToKillFocus(handle);
            });
          }
        });
      }
      // The form's own font has no Sinhala, so these answers get a drawing of their letters. The field still holds the
      // text. This comes last, because PDFium redraws every place of a field when one changes.
      final drawn = {
        for (final MapEntry(key: entry, value: answer) in answers.entries)
          if (_needsDrawing(answer.text)) entry: answer.text,
      };
      if (drawn.isEmpty) return;
      outlines = _Outlines(fontData);
      for (final page in {for (final entry in drawn.keys) entry.page}) {
        _onPage(page - 1, (at) {
          final toPage = placeFinder(pdfium, at, arena);
          for (final MapEntry(key: entry, value: text) in drawn.entries) {
            if (entry.page != page) continue;
            _withAnnotation(at, entry.index, (annotation) => _draw(at, annotation, entry, text, outlines!, toPage));
          }
        });
      }
    } finally {
      outlines?.dispose();
    }
  }

  void _withAnnotation(FPDF_PAGE page, int index, void Function(FPDF_ANNOTATION) job) {
    final annotation = pdfium.FPDFPage_GetAnnot(page, index);
    if (annotation == nullptr) throw const PdfException('PDFium could not find a form field.');
    try {
      job(annotation);
    } finally {
      pdfium.FPDFPage_CloseAnnot(annotation);
    }
  }

  void _tick(FPDF_PAGE page, FPDF_ANNOTATION annotation, bool ticked) {
    if ((pdfium.FPDFAnnot_IsChecked(handle, annotation) != 0) == ticked) return;
    final rect = arena<FS_RECTF>();
    _check(pdfium.FPDFAnnot_GetRect(annotation, rect));
    final x = (rect.ref.left + rect.ref.right) / 2, y = (rect.ref.top + rect.ref.bottom) / 2;
    pdfium
      ..FORM_OnMouseMove(handle, page, 0, x, y)
      ..FORM_OnLButtonDown(handle, page, 0, x, y)
      ..FORM_OnLButtonUp(handle, page, 0, x, y);
  }

  void _type(FPDF_PAGE page, FPDF_ANNOTATION annotation, String text) {
    _check(pdfium.FORM_SetFocusedAnnot(handle, annotation));
    pdfium
      ..FORM_SelectAllText(handle, page)
      ..FORM_ReplaceSelection(handle, page, text.replaceAll('\n', '\r\n').toNativeUtf16(allocator: arena).cast());
  }

  static bool _needsDrawing(String text) => text.codeUnits.any((unit) => unit > 0xFF || unit >= 0x7F && unit < 0xA0);

  void _draw(
    FPDF_PAGE page,
    FPDF_ANNOTATION annotation,
    FormEntry entry,
    String text,
    _Outlines outlines,
    Offset Function(Offset) toPage,
  ) {
    final rect = arena<FS_RECTF>();
    _check(pdfium.FPDFAnnot_GetRect(annotation, rect));
    final FS_RECTF(:left, :right, :top, :bottom) = rect.ref;
    final red = arena<UnsignedInt>(), green = arena<UnsignedInt>(), blue = arena<UnsignedInt>();
    pdfium.FPDFAnnot_GetFontColor(handle, annotation, red, green, blue);

    // PDFium has just drawn the field's background and border, followed by the text between two marks.
    final before = _string((buffer, length) => pdfium.FPDFAnnot_GetAP(annotation, _normal, buffer, length));
    final cut = before.indexOf('/Tx BMC');
    final frame = cut < 0 ? '' : before.substring(0, cut);
    final place = switch (pdfium.FPDFPage_GetRotation(page)) {
      1 => '0 1 -1 0 $right $bottom',
      2 => '-1 0 0 -1 $right $top',
      3 => '0 -1 1 0 $left $top',
      _ => '1 0 0 1 $left $bottom',
    };
    final out = StringBuffer('q $place cm\n$frame\nQ\n/Tx BMC\nq\n')
      ..write('$left $bottom ${right - left} ${top - bottom} re W n\n')
      ..write('${red.value / 255} ${green.value / 255} ${blue.value / 255} rg\n');
    final item = fieldText(entry, text);
    for (final line in item.lines) {
      outlines.write(out, line.text, line.start, item.size, toPage);
    }
    out.write('Q\nEMC\n');
    _check(pdfium.FPDFAnnot_SetAP(annotation, _normal, '$out'.toNativeUtf16(allocator: arena).cast()));
  }

  void save(String target) {
    final file = File(target).openSync(mode: FileMode.write);
    Object? failure;
    int write(Pointer<FPDF_FILEWRITE> _, Pointer<Void> data, int size) {
      try {
        file.writeFromSync(data.cast<Uint8>().asTypedList(size));
        return 1;
      } on Object catch (error) {
        failure = error;
        return 0;
      }
    }

    final callback = NativeCallable<Int Function(Pointer<FPDF_FILEWRITE>, Pointer<Void>, UnsignedLong)>.isolateLocal(
      write,
      exceptionalReturn: 0,
    );
    try {
      final writer = arena<FPDF_FILEWRITE>();
      writer.ref
        ..version = 1
        ..WriteBlock = callback.nativeFunction;
      const addAtEnd = 1, writeAfresh = 2;
      final saved = pdfium.FPDF_SaveAsCopy(
        document,
        writer,
        pdfium.FPDF_GetSignatureCount(document) > 0 ? addAtEnd : writeAfresh,
      );
      if (failure case final failure?) throw failure;
      _check(saved);
      file.flushSync();
    } finally {
      callback.close();
      file.closeSync();
    }
  }
}

/// Writes letters as shapes, for places that cannot have a font of their own.
class _Outlines {
  _Outlines(Uint8List data) : _font = TrueTypeFont(data), _shaper = Shaper(data);

  final TrueTypeFont _font;
  final Shaper _shaper;
  final _shapes = <int, List<List<List<Offset>>>>{};

  void write(StringBuffer out, String text, Offset start, double size, Offset Function(Offset) toPage) {
    final scale = size / _font.unitsPerEm;
    var pen = 0;
    for (final cluster in _shaper.shape(text)) {
      for (final part in cluster.glyphs) {
        final origin = Offset((pen + part.dx).toDouble(), part.dy.toDouble());
        final curves = _shapes[part.glyph] ??= _font.outline(part.glyph);
        for (final curve in curves) {
          for (final (i, step) in curve.indexed) {
            for (final point in step) {
              final at = (origin + point) * scale;
              final place = toPage(start + Offset(at.dx, -at.dy));
              out.write('${place.dx.toStringAsFixed(3)} ${place.dy.toStringAsFixed(3)} ');
            }
            out.writeln(i == 0 ? 'm' : (step.length == 1 ? 'l' : 'c'));
          }
          out.writeln('h');
        }
        if (curves.isNotEmpty) out.writeln('f');
      }
      pen += cluster.advance;
    }
  }

  void dispose() => _shaper.dispose();
}
