import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

class PdfiumException implements Exception {
  PdfiumException(this.message);

  final String message;

  @override
  String toString() => 'PdfiumException: $message';
}

final class FsMatrix extends Struct {
  @Float()
  external double a, b, c, d, e, f;
}

final class _FileWrite extends Struct {
  @Int()
  external int version;

  external Pointer<
    NativeFunction<
      Int Function(Pointer<_FileWrite>, Pointer<Void>, UnsignedLong)
    >
  >
  writeBlock;
}

typedef Handle = Pointer<Void>;

/// The few PDFium functions this prototype needs.
///
/// The app will use the same functions from `pdfium_dart`, which pdfrx
/// installs. They are repeated here so that the prototype can load any PDFium
/// file, without downloading one while it builds.
class Pdfium {
  Pdfium.open(String path) : _lib = DynamicLibrary.open(path) {
    _lib.lookupFunction<Void Function(), void Function()>('FPDF_InitLibrary')();
  }

  final DynamicLibrary _lib;

  late final newDocument = _lib
      .lookupFunction<Handle Function(), Handle Function()>(
        'FPDF_CreateNewDocument',
      );
  late final loadDocument = _lib
      .lookupFunction<
        Handle Function(Pointer<Void>, Size, Pointer<Utf8>),
        Handle Function(Pointer<Void>, int, Pointer<Utf8>)
      >('FPDF_LoadMemDocument64');
  late final closeDocument = _lib
      .lookupFunction<Void Function(Handle), void Function(Handle)>(
        'FPDF_CloseDocument',
      );
  late final newPage = _lib
      .lookupFunction<
        Handle Function(Handle, Int, Double, Double),
        Handle Function(Handle, int, double, double)
      >('FPDFPage_New');
  late final loadPage = _lib
      .lookupFunction<
        Handle Function(Handle, Int),
        Handle Function(Handle, int)
      >('FPDF_LoadPage');
  late final closePage = _lib
      .lookupFunction<Void Function(Handle), void Function(Handle)>(
        'FPDF_ClosePage',
      );
  late final generateContent = _lib
      .lookupFunction<Int Function(Handle), int Function(Handle)>(
        'FPDFPage_GenerateContent',
      );
  late final insertObject = _lib
      .lookupFunction<
        Void Function(Handle, Handle),
        void Function(Handle, Handle)
      >('FPDFPage_InsertObject');
  late final _loadCidType2Font = _lib
      .lookupFunction<
        Handle Function(
          Handle,
          Pointer<Uint8>,
          Uint32,
          Pointer<Utf8>,
          Pointer<Uint8>,
          Uint32,
        ),
        Handle Function(
          Handle,
          Pointer<Uint8>,
          int,
          Pointer<Utf8>,
          Pointer<Uint8>,
          int,
        )
      >('FPDFText_LoadCidType2Font');
  late final closeFont = _lib
      .lookupFunction<Void Function(Handle), void Function(Handle)>(
        'FPDFFont_Close',
      );
  late final createTextObject = _lib
      .lookupFunction<
        Handle Function(Handle, Handle, Float),
        Handle Function(Handle, Handle, double)
      >('FPDFPageObj_CreateTextObj');
  late final _setCharcodes = _lib
      .lookupFunction<
        Int Function(Handle, Pointer<Uint32>, Size),
        int Function(Handle, Pointer<Uint32>, int)
      >('FPDFText_SetCharcodes');
  late final _setMatrix = _lib
      .lookupFunction<
        Int Function(Handle, Pointer<FsMatrix>),
        int Function(Handle, Pointer<FsMatrix>)
      >('FPDFPageObj_SetMatrix');
  late final _saveAsCopy = _lib
      .lookupFunction<
        Int Function(Handle, Pointer<_FileWrite>, UnsignedLong),
        int Function(Handle, Pointer<_FileWrite>, int)
      >('FPDF_SaveAsCopy');

  static Handle check(Handle handle, String action) {
    if (handle == nullptr) throw PdfiumException('Could not $action');
    return handle;
  }

  static void checkResult(int result, String action) {
    if (result == 0) throw PdfiumException('Could not $action');
  }

  Handle loadFont(
    Handle document,
    Uint8List font,
    String toUnicode,
    Uint8List cidToGid,
  ) => using((arena) {
    return check(
      _loadCidType2Font(
        document,
        copyBytes(font, arena),
        font.length,
        toUnicode.toNativeUtf8(allocator: arena),
        copyBytes(cidToGid, arena),
        cidToGid.length,
      ),
      'load the font',
    );
  });

  void setCodes(Handle object, List<int> codes) => using((arena) {
    final data = arena<Uint32>(codes.length);
    data.asTypedList(codes.length).setAll(0, codes);
    checkResult(_setCharcodes(object, data, codes.length), 'set the text');
  });

  void moveTo(Handle object, double x, double y) => using((arena) {
    final matrix = arena<FsMatrix>();
    matrix.ref
      ..a = 1
      ..d = 1
      ..e = x
      ..f = y;
    checkResult(_setMatrix(object, matrix), 'place the text');
  });

  Uint8List save(Handle document) {
    final output = BytesBuilder();
    final callback =
        NativeCallable<
          Int Function(Pointer<_FileWrite>, Pointer<Void>, UnsignedLong)
        >.isolateLocal((
          Pointer<_FileWrite> self,
          Pointer<Void> data,
          int size,
        ) {
          output.add(data.cast<Uint8>().asTypedList(size));
          return 1;
        }, exceptionalReturn: 0);
    try {
      return using((arena) {
        final writer = arena<_FileWrite>();
        writer.ref
          ..version = 1
          ..writeBlock = callback.nativeFunction;
        checkResult(_saveAsCopy(document, writer, 0), 'save the PDF');
        return output.toBytes();
      });
    } finally {
      callback.close();
    }
  }

  static Pointer<Uint8> copyBytes(Uint8List bytes, Allocator allocator) {
    final data = allocator<Uint8>(bytes.length);
    data.asTypedList(bytes.length).setAll(0, bytes);
    return data;
  }
}
