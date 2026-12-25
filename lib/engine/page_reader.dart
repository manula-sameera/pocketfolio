import 'dart:ffi' hide Size;
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

import 'package:ffi/ffi.dart';
import 'package:image/image.dart' as img;
import 'package:pdfium_dart/pdfium_dart.dart';
import 'package:pdfrx/pdfrx.dart';

import 'old_fonts.dart';
import 'page_content.dart';
import 'pdf_pages.dart';
import 'pdf_places.dart';

/// Takes pages apart for exporting. Works on a document of its own, which is never saved.
class PageReader {
  PageReader._(this._pdfium, this._document, this._memory);

  final PDFium _pdfium;
  final FPDF_DOCUMENT _document;
  final Arena _memory;

  static Future<PageReader> open(PageSource source) async {
    // Checks the password and gives a clear error for a damaged file.
    await (await source.open()).dispose();
    return PdfrxEntryFunctions.instance.suspendPdfiumWorkerDuringAction(() {
      final pdfium = getPdfium(modulePath: Pdfrx.pdfiumModulePath);
      final memory = Arena();
      final document = pdfium.FPDF_LoadDocument(
        source.path.toNativeUtf8(allocator: memory).cast(),
        source.password == null ? nullptr : source.password!.toNativeUtf8(allocator: memory).cast(),
      );
      if (document == nullptr) {
        memory.releaseAll();
        throw const PdfException('PDFium could not open the document.');
      }
      return PageReader._(pdfium, document, memory);
    });
  }

  Future<void> close() => PdfrxEntryFunctions.instance.suspendPdfiumWorkerDuringAction(() {
    _pdfium.FPDF_CloseDocument(_document);
    _memory.releaseAll();
  });

  Future<PageContent> read(int number) async {
    final found = await PdfrxEntryFunctions.instance.suspendPdfiumWorkerDuringAction(
      () => using((arena) {
        _flatten(number);
        final page = _pdfium.FPDF_LoadPage(_document, number - 1);
        if (page == nullptr) throw const PdfException('PDFium could not open a page.');
        final text = _pdfium.FPDFText_LoadPage(page);
        try {
          return _PageTaker(_pdfium, _document, page, text, arena).take(number);
        } finally {
          if (text != nullptr) _pdfium.FPDFText_ClosePage(text);
          _pdfium.FPDF_ClosePage(page);
        }
      }),
    );
    return PageContent(
      number: number,
      size: found.size,
      lines: found.lines,
      graphics: [
        for (final graphic in found.graphics)
          ?switch (graphic) {
            _Done(:final graphic) => graphic,
            final _Pixels pixels => await pixels.encode(),
          },
      ],
    );
  }

  /// The same page with each of [areas] as one picture, together with the text in it.
  Future<PageContent> withPictures(PageContent content, List<Rect> areas) async {
    if (areas.isEmpty) return content;
    final drawn = await PdfrxEntryFunctions.instance.suspendPdfiumWorkerDuringAction(
      () => using((arena) {
        final page = _pdfium.FPDF_LoadPage(_document, content.number - 1);
        if (page == nullptr) throw const PdfException('PDFium could not open a page.');
        try {
          final taker = _PageTaker(_pdfium, _document, page, nullptr, arena);
          return [for (final area in areas) taker.render(area, _PageTaker._scale, hasText: true)];
        } finally {
          _pdfium.FPDF_ClosePage(page);
        }
      }),
    );
    bool isFree(Rect box) => !areas.any((area) => area.contains(box.center));
    return PageContent(
      number: content.number,
      size: content.size,
      lines: [
        for (final line in content.lines)
          if (isFree(line.box)) line,
      ],
      graphics: [
        for (final graphic in content.graphics)
          // Backgrounds and frames are larger than the diagram on them.
          if (isFree(graphic.area) ||
              !areas.any((area) => area.inflate(1).expandToInclude(graphic.area) == area.inflate(1)))
            graphic,
        for (final pixels in drawn) ?await pixels.encode(),
      ],
    );
  }

  /// Makes marks and form answers part of the page, so that they are exported too.
  void _flatten(int number) {
    final page = _pdfium.FPDF_LoadPage(_document, number - 1);
    if (page == nullptr) throw const PdfException('PDFium could not open a page.');
    const asShown = 0;
    if (_pdfium.FPDFPage_GetAnnotCount(page) > 0) _pdfium.FPDFPage_Flatten(page, asShown);
    _pdfium.FPDF_ClosePage(page);
  }
}

/// What kind of text pages have. Hidden text was read from a scan and lies unseen over its picture.
enum TextKind { none, hidden, visible }

/// The best kind of text on [pages].
Future<TextKind> findTextKind(PageSource source, List<int> pages) async {
  final document = await source.open();
  try {
    return await document.useNativeDocumentHandle((address) {
      final pdfium = getPdfium(modulePath: Pdfrx.pdfiumModulePath);
      var hidden = false;
      for (final number in pages) {
        final page = pdfium.FPDF_LoadPage(FPDF_DOCUMENT.fromAddress(address), number - 1);
        if (page == nullptr) continue;
        final text = pdfium.FPDFText_LoadPage(page);
        try {
          final count = text == nullptr ? 0 : pdfium.FPDFText_CountChars(text);
          for (var i = 0; i < count; i++) {
            if (pdfium.FPDFText_IsGenerated(text, i) == 1 || pdfium.FPDFText_GetUnicode(text, i) <= 0x20) continue;
            final object = pdfium.FPDFText_GetTextObject(text, i);
            if (object == nullptr ||
                pdfium.FPDFTextObj_GetTextRenderMode(object) != FPDF_TEXT_RENDERMODE.FPDF_TEXTRENDERMODE_INVISIBLE) {
              return TextKind.visible;
            }
            hidden = true;
          }
        } finally {
          if (text != nullptr) pdfium.FPDFText_ClosePage(text);
          pdfium.FPDF_ClosePage(page);
        }
      }
      return hidden ? TextKind.hidden : TextKind.none;
    });
  } finally {
    await document.dispose();
  }
}

/// Finds the lines of text on a page.
class LineReader {
  LineReader(this.pdfium, this.page, this.text, this.arena, {this.walls = const []})
    : _shown = shownFinder(pdfium, page, arena);

  final PDFium pdfium;
  final FPDF_PAGE page;
  final FPDF_TEXTPAGE text;
  final Arena arena;

  /// Upright lines, as between the columns of a table. Text on both sides of one is never a single line.
  final List<Rect> walls;
  final Offset Function(double x, double y) _shown;

  late final _rect = arena<FS_RECTF>();
  late final _matrix = arena<FS_MATRIX>();
  late final _x = arena<Double>(), _y = arena<Double>();
  late final _parts = [for (var i = 0; i < 4; i++) arena<UnsignedInt>()];
  final _names = <int, ({String name, bool serif, bool fixed, bool bold, bool italic})>{};

  /// Reads the letters that [wanted] accepts by the address of their text object. A wide gap, as between columns, starts
  /// a new line.
  List<TextLine> read({bool Function(int object, Offset centre)? wanted}) {
    final lines = <TextLine>[];
    var pieces = <List<_Found>>[];
    void finish() {
      final letters = <_Found>[];
      for (final piece in pieces) {
        // Also where the PDF has no space, but leaves room for one.
        if (letters.isNotEmpty &&
            !letters.last.blank &&
            !piece.first.blank &&
            piece.first.box.left - letters.last.box.right > piece.first.look.size * 0.18) {
          letters.add(_space(letters.last, piece.first));
        }
        letters.addAll(piece);
      }
      if (_line(letters) case final line?) lines.add(line);
      pieces = [];
    }

    // All letters of one text object that follow each other.
    var piece = <_Found>[];
    int? open;
    void add() {
      final letters = piece;
      piece = [];
      // Spaces of their own can come in any order. The gaps between the words tell where they belong.
      if (letters.every((letter) => letter.blank)) return;
      final box = _around(letters);
      if (pieces.isNotEmpty) {
        final last = _around(pieces.last);
        // Not the height of the boxes, because those of Sinhala letters can be much smaller.
        final height = max(pieces.last.last.look.size, letters.first.look.size);
        final line = letters.first.start.dy;
        final gap = box.left - last.right;
        final fits =
            gap < height * 1.5 &&
            gap > -height * 2 &&
            (line - pieces.last.last.start.dy).abs() < height * 0.6 &&
            !walls.any(
              (wall) =>
                  wall.top < line - 1 &&
                  wall.bottom > line - 1 &&
                  wall.left > last.right - 2 &&
                  wall.right < box.left + 2,
            );
        if (!fits) {
          finish();
        } else if (_isRepeated(letters, box, pieces)) {
          return;
        }
      }
      pieces.add(letters);
    }

    final count = pdfium.FPDFText_CountChars(text);
    for (var i = 0; i < count; i++) {
      var code = pdfium.FPDFText_GetUnicode(text, i);
      // PDFium marks a hyphen at the end of a line this way.
      if (pdfium.FPDFText_IsHyphen(text, i) == 1) code = 0x2D;
      // PDFium's own spaces and line ends go by the order in the file. What counts here is the place on the page.
      if (code < 0x20 ||
          code == 0xFFFE ||
          pdfium.FPDFText_IsGenerated(text, i) == 1 ||
          pdfium.FPDFText_GetLooseCharBox(text, i, _rect) == 0) {
        continue;
      }
      final rect = _rect.ref;
      final box = Rect.fromPoints(_shown(rect.left, rect.top), _shown(rect.right, rect.bottom));
      final object = pdfium.FPDFText_GetTextObject(text, i);
      if (wanted != null && !wanted(object.address, box.center)) continue;
      final look = _look(i);
      if (look == null) continue;
      final before = piece.lastOrNull;
      if (object.address != open ||
          before != null &&
              box != before.box &&
              ((box.left - before.box.right).abs() > look.size * 0.18 || before.look != look)) {
        add();
        open = object.address;
      }
      final seen =
          object == nullptr ||
          pdfium.FPDFTextObj_GetTextRenderMode(object) != FPDF_TEXT_RENDERMODE.FPDF_TEXTRENDERMODE_INVISIBLE;
      pdfium.FPDFText_GetCharOrigin(text, i, _x, _y);
      piece.add((code: _signs[code] ?? code, box: box, look: look, start: _shown(_x.value, _y.value), seen: seen));
    }
    add();
    finish();
    return lines;
  }

  /// Signs from the Symbol and Wingdings fonts, which other fonts have in another place.
  static const _signs = {
    0xF0B7: 0x2022,
    0xF0A7: 0x25AA,
    0xF0A8: 0x25FB,
    0xF0FC: 0x2713,
    0xF0D8: 0x27A2,
    0xF076: 0x2756,
    0xF0E0: 0x2192,
  };

  static Rect _around(List<_Found> letters) =>
      letters.map((letter) => letter.box).reduce((a, b) => a.expandToInclude(b));

  static _Found _space(_Found before, _Found after) => (
    code: 0x20,
    box: Rect.fromLTRB(before.box.right, before.box.top, after.box.left, before.box.bottom),
    look: before.look,
    start: before.start,
    seen: before.seen,
  );

  /// A PDF can give the text for several shapes at once. PDFium then sometimes reports it again for each of them.
  static bool _isRepeated(List<_Found> letters, Rect box, List<List<_Found>> pieces) {
    if (letters.length < 2) return false;
    final before = [
      for (final piece in pieces.sublist(max(pieces.length - 4, 0)))
        for (final letter in piece)
          if (!letter.blank) letter,
    ];
    for (var from = 0; from + letters.length <= before.length; from++) {
      final same = before.sublist(from, from + letters.length);
      if (Iterable<int>.generate(letters.length).every((i) => same[i].code == letters[i].code) &&
          box.center.dx > same.first.box.left &&
          box.center.dx < same.last.box.right + letters.first.look.size * 0.3) {
        return true;
      }
    }
    return false;
  }

  /// Null for text that does not stand upright on the page as shown.
  TextLook? _look(int index) {
    if (pdfium.FPDFText_GetMatrix(text, index, _matrix) == 0) return null;
    final m = _matrix.ref;
    final zero = _shown(0, 0);
    // How one unit along and one unit up lie on the page as shown.
    final along = _shown(m.a, m.b) - zero, up = _shown(m.c, m.d) - zero;
    if (along.dx <= 0 || along.dy.abs() > along.dx * 0.05 || up.dy >= 0) return null;
    final [red, green, blue, alpha] = _parts;
    pdfium.FPDFText_GetFillColor(text, index, red, green, blue, alpha);
    final font = _font(index);
    return (
      font: font.name,
      serif: font.serif,
      fixed: font.fixed,
      size: (pdfium.FPDFText_GetFontSize(text, index) * up.distance * 100).round() / 100,
      bold: font.bold,
      // Some programs slant ordinary letters instead of using an italic font.
      italic: font.italic || up.dx > up.distance * 0.1,
      colour: Color.fromARGB(255, red.value, green.value, blue.value),
      rise: 0,
    );
  }

  static final _serifNames = RegExp(
    'times|serif|roman|nimbusrom|georgia|garamond|palatino|minion|cambria|century|bookman|antiqua|caslon|baskerville|'
    r'\bcm(r|bx|ti|sl)\d',
  );
  static final _plainNames = RegExp(r'roman$|regular|italic|oblique|(^|\+)(helvetica|courier|arial)$');
  static final _fixedNames = RegExp(r'courier|mono|nimbusmon|consolas|typewriter|\bcmtt\d');

  ({String name, bool serif, bool fixed, bool bold, bool italic}) _font(int index) {
    final object = pdfium.FPDFText_GetTextObject(text, index);
    final font = object == nullptr ? nullptr.cast<fpdf_font_t__>() : pdfium.FPDFTextObj_GetFont(object);
    return _names[font.address] ??= () {
      final flags = arena<Int>();
      final length = pdfium.FPDFText_GetFontInfo(text, index, nullptr, 0, flags);
      var name = '';
      if (length > 1) {
        final buffer = arena<Uint8>(length);
        pdfium.FPDFText_GetFontInfo(text, index, buffer.cast(), length, flags);
        name = String.fromCharCodes(buffer.asTypedList(length - 1));
      }
      // Flags from the PDF format.
      const fixed = 1, serif = 1 << 1, italic = 1 << 6, forceBold = 1 << 18;
      final lower = name.toLowerCase();
      return (
        name: name,
        // Many programs leave out the flags, so well-known names count too.
        serif: flags.value & serif != 0 || !lower.contains('sans') && _serifNames.hasMatch(lower),
        fixed: flags.value & fixed != 0 || _fixedNames.hasMatch(lower),
        bold:
            flags.value & forceBold != 0 ||
            // A guess from the thickness of lines, which some files give wrongly. A clear name is better.
            pdfium.FPDFText_GetFontWeight(text, index) >= 600 && !_plainNames.hasMatch(lower) ||
            RegExp('bold|black|heavy|-medi').hasMatch(lower),
        italic: flags.value & italic != 0 || lower.contains('italic') || lower.contains('oblique'),
      );
    }();
  }

  TextLine? _line(List<_Found> letters) {
    final start = letters.indexWhere((letter) => !letter.blank);
    if (start < 0) return null;
    final used = letters.sublist(start, letters.lastIndexWhere((letter) => !letter.blank) + 1);
    final Offset(dy: baseline) = _main(used).start;
    final runs = <TextRun>[];
    for (final (i, letter) in used.indexed) {
      final last = runs.lastOrNull;
      final rise = baseline - letter.start.dy;
      // Less than this comes from rounding in the PDF.
      final look = rise.abs() < letter.look.size * 0.08 ? letter.look : changedLook(letter.look, rise: rise);
      final part = (text: String.fromCharCode(letter.code), left: letter.box.left, right: letter.box.right);
      // A space takes the style of the word before it, so that it does not split the line.
      if (last != null && (look == last.style || letter.blank)) {
        // A cluster comes as several letters in one place. They belong together.
        final before = last.letters.last;
        if (i > 0 && part.left == before.left && part.right == before.right && !letter.blank) {
          last.letters.last = (text: before.text + part.text, left: part.left, right: part.right);
        } else {
          last.letters.add(part);
        }
      } else {
        runs.add(TextRun([part], look));
      }
    }
    final size = _main(used).look.size;
    final box = _around(used);
    return TextLine(
      runs,
      box: Rect.fromLTRB(
        box.left,
        min(box.top, baseline - size * 0.8),
        box.right,
        max(box.bottom, baseline + size * 0.2),
      ),
      start: used.first.start.dx,
      baseline: baseline,
      invisible: used.every((letter) => !letter.seen),
    );
  }
}

/// The letter that tells where the line stands: the first of the largest ones.
_Found _main(List<_Found> letters) => letters.reduce((a, b) => !b.blank && b.look.size > a.look.size * 1.1 ? b : a);

typedef _Found = ({int code, Rect box, TextLook look, Offset start, bool seen});

extension on _Found {
  bool get blank => code == 0x20 || code == 0xA0;
}

/// Something that is drawn on the page by itself, also when it is part of a group.
class _Leaf {
  _Leaf(this.object, this.type, this.group, this.bounds);

  final FPDF_PAGEOBJECT object;
  final int type;

  /// From the object's own coordinates to the page's.
  final _Turn group;
  final Rect bounds;
  bool hasText = false;
}

/// The six numbers of a PDF matrix.
typedef _Turn = ({double a, double b, double c, double d, double e, double f});

class _PageTaker {
  _PageTaker(this.pdfium, this.document, this.page, this.text, this.arena)
    : shown = shownFinder(pdfium, page, arena),
      size = Size(pdfium.FPDF_GetPageWidthF(page), pdfium.FPDF_GetPageHeightF(page));

  final PDFium pdfium;
  final FPDF_DOCUMENT document;
  final FPDF_PAGE page;
  final FPDF_TEXTPAGE text;
  final Arena arena;
  final Offset Function(double x, double y) shown;
  final Size size;
  final _leaves = <_Leaf>[];

  /// More shapes than this are a map or a chart, and become one picture.
  static const _mostShapes = 400;
  static const _mostPictures = 24;

  /// Pixels for each point in pictures of the page: 200 for each inch.
  static const _scale = 200 / 72;

  ({Size size, List<_Taken> graphics, List<TextLine> lines}) take(int number) {
    const still = (a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 0.0, f: 0.0);
    for (var i = 0; i < pdfium.FPDFPage_CountObjects(page); i++) {
      _collect(pdfium.FPDFPage_GetObject(page, i), still, 0);
    }
    final order = {for (final (i, leaf) in _leaves.indexed) leaf.object.address: i};
    final covers = [
      for (final (i, leaf) in _leaves.indexed)
        if (leaf.type != FPDF_PAGEOBJ_TEXT && _hides(leaf)) (i, leaf.bounds),
    ];
    final kept = <int>{};
    final lines = text == nullptr
        ? <TextLine>[]
        : LineReader(pdfium, page, text, arena, walls: _walls()).read(
            wanted: (object, centre) {
              final index = order[object];
              if (index != null && covers.any((cover) => cover.$1 > index && cover.$2.contains(centre))) return false;
              if (object != 0 && !_isReadable(object)) return false;
              kept.add(object);
              return true;
            },
          );
    for (final leaf in _leaves) {
      leaf.hasText =
          leaf.type == FPDF_PAGEOBJ_TEXT &&
          (kept.contains(leaf.object.address) ? _upright(leaf) : _isPartOfCluster(leaf, lines));
    }
    return (size: size, graphics: _graphics(), lines: lines);
  }

  /// Sinhala letters are often drawn from several shapes, of which only the first carries the text.
  bool _isPartOfCluster(_Leaf leaf, List<TextLine> lines) =>
      _isReadable(leaf.object.address) &&
      lines.any(
        (line) =>
            line.box.inflate(line.size * 0.3).contains(leaf.bounds.center) &&
            line.text.runes.any((code) => code >= 0x0900 && code < 0x0E00),
      );

  List<Rect> _walls() {
    final walls = <Rect>[];
    for (final leaf in _leaves) {
      if (leaf.type != FPDF_PAGEOBJ_PATH || walls.length > _mostShapes) continue;
      final shape = _shape(leaf);
      if (shape == null || shape.area.height < 5) continue;
      final Rect(:left, :right, :top, :bottom, :width) = shape.area;
      if (width < 3) {
        walls.add(shape.area);
      } else if (shape.isBox) {
        walls.addAll([Rect.fromLTRB(left, top, left, bottom), Rect.fromLTRB(right, top, right, bottom)]);
      }
    }
    return walls;
  }

  void _collect(FPDF_PAGEOBJECT object, _Turn group, int depth) {
    if (object == nullptr) return;
    final type = pdfium.FPDFPageObj_GetType(object);
    if (type == FPDF_PAGEOBJ_FORM && depth < 8) {
      final inner = _join(_matrixOf(object), group);
      for (var i = 0; i < pdfium.FPDFFormObj_CountObjects(object); i++) {
        _collect(pdfium.FPDFFormObj_GetObject(object, i), inner, depth + 1);
      }
      return;
    }
    final left = arena<Float>(), bottom = arena<Float>(), right = arena<Float>(), top = arena<Float>();
    if (pdfium.FPDFPageObj_GetBounds(object, left, bottom, right, top) == 0) {
      // Colour that runs over the page has no bounds of its own.
      if (type == FPDF_PAGEOBJ_SHADING) _leaves.add(_Leaf(object, type, group, Offset.zero & size));
      return;
    }
    final corners = [
      for (final (x, y) in [
        (left.value, bottom.value),
        (right.value, bottom.value),
        (right.value, top.value),
        (left.value, top.value),
      ])
        _place(group, x, y),
    ];
    final bounds = Rect.fromPoints(corners[0], corners[2]).expandToInclude(Rect.fromPoints(corners[1], corners[3]));
    _leaves.add(_Leaf(object, type, group, bounds));
  }

  _Turn _matrixOf(FPDF_PAGEOBJECT object) {
    final matrix = arena<FS_MATRIX>();
    pdfium.FPDFPageObj_GetMatrix(object, matrix);
    final FS_MATRIX(:a, :b, :c, :d, :e, :f) = matrix.ref;
    return (a: a, b: b, c: c, d: d, e: e, f: f);
  }

  static _Turn _join(_Turn first, _Turn then) => (
    a: first.a * then.a + first.b * then.c,
    b: first.a * then.b + first.b * then.d,
    c: first.c * then.a + first.d * then.c,
    d: first.c * then.b + first.d * then.d,
    e: first.e * then.a + first.f * then.c + then.e,
    f: first.e * then.b + first.f * then.d + then.f,
  );

  Offset _place(_Turn turn, double x, double y) =>
      shown(x * turn.a + y * turn.c + turn.e, x * turn.b + y * turn.d + turn.f);

  final _readable = <int, bool>{};

  /// Whether the text of [object] can be used. Otherwise it is only right as a picture.
  bool _isReadable(int object) => _readable[object] ??= () {
    final font = pdfium.FPDFTextObj_GetFont(FPDF_PAGEOBJECT.fromAddress(object));
    return font == nullptr || !_badFonts.contains(font.address) && !isOldSinhalaFont(fontName(pdfium, font, arena));
  }();

  /// Fonts that do not say which letters they show. Their text would come out as other letters, or none.
  late final Set<int> _badFonts = () {
    final all = <int, int>{}, bad = <int, int>{};
    final count = text == nullptr ? 0 : pdfium.FPDFText_CountChars(text);
    for (var i = 0; i < count; i++) {
      if (pdfium.FPDFText_IsGenerated(text, i) == 1) continue;
      final object = pdfium.FPDFText_GetTextObject(text, i);
      if (object == nullptr) continue;
      final font = pdfium.FPDFTextObj_GetFont(object).address;
      final code = pdfium.FPDFText_GetUnicode(text, i);
      all[font] = (all[font] ?? 0) + 1;
      final wrong =
          pdfium.FPDFText_HasUnicodeMapError(text, i) == 1 ||
          code < 0x20 && code != 9 && code != 10 && code != 13 && pdfium.FPDFText_IsHyphen(text, i) != 1 ||
          code >= 0x7F && code < 0xA0 ||
          code == 0xFFFD ||
          code == 0xFFFE ||
          // Writing from right to left is not supported yet.
          code >= 0x0590 && code < 0x0900 ||
          code >= 0xFB1D && code < 0xFE00 ||
          code >= 0xFE70 && code < 0xFEFF;
      if (wrong) bad[font] = (bad[font] ?? 0) + 1;
    }
    final found = {
      for (final MapEntry(key: font, value: wrong) in bad.entries)
        if (wrong > all[font]! * 0.03) font,
    };
    int letters(Iterable<int> fonts) => fonts.fold(0, (sum, font) => sum + all[font]!);
    // A few readable words alone would only be loose pieces of the page.
    return letters(found) > letters(all.keys) * 0.8 ? all.keys.toSet() : found;
  }();

  bool _upright(_Leaf leaf) {
    final turn = _join(_matrixOf(leaf.object), leaf.group);
    final zero = shown(0, 0);
    final along = shown(turn.a, turn.b) - zero, up = shown(turn.c, turn.d) - zero;
    return along.dx > 0 && along.dy.abs() <= along.dx * 0.05 && up.dy < 0;
  }

  /// Whether nothing below [leaf] can be seen through it.
  bool _hides(_Leaf leaf) {
    if (pdfium.FPDFPageObj_HasTransparency(leaf.object) != 0) return false;
    if (leaf.type == FPDF_PAGEOBJ_IMAGE) return true;
    if (leaf.type != FPDF_PAGEOBJ_PATH) return false;
    final shape = _shape(leaf);
    return shape != null && shape.fill != null && shape.isBox;
  }

  List<_Taken> _graphics() {
    final drawn = [
      for (final leaf in _leaves)
        if (leaf.type == FPDF_PAGEOBJ_TEXT
            ? !leaf.hasText && _seen(leaf)
            : leaf.bounds.overlaps(Offset.zero & size) || leaf.bounds.width == 0 || leaf.bounds.height == 0)
          leaf,
    ];
    final shapes = {
      for (final leaf in drawn)
        if (leaf.type == FPDF_PAGEOBJ_PATH) leaf: _shape(leaf),
    };
    final result = <_Taken>[];
    // Neighbours that are not simple shapes share one picture, unless each is a picture already.
    final waiting = <_Leaf>[];
    void draw() {
      if (waiting.isEmpty) return;
      if (_draw(waiting) case final picture?) result.add(picture);
      waiting.clear();
    }

    if (shapes.values.nonNulls.length > _mostShapes || drawn.length - shapes.values.nonNulls.length > _mostPictures) {
      // Those that are close together share a picture, so that it does not cover the whole page.
      final groups = <(Rect, List<_Leaf>)>[];
      for (final leaf in drawn.length > 2000 ? const <_Leaf>[] : drawn) {
        var around = leaf.bounds;
        final together = [leaf];
        for (var before = -1; before != groups.length;) {
          before = groups.length;
          groups.removeWhere((group) {
            final touches = group.$1.inflate(6).overlaps(around.inflate(0.1));
            if (touches) {
              around = around.expandToInclude(group.$1);
              together.addAll(group.$2);
            }
            return touches;
          });
        }
        groups.add((around, together));
      }
      for (final group in groups.isEmpty || groups.length > _mostPictures ? [(Rect.zero, drawn)] : groups) {
        waiting.addAll(group.$2);
        draw();
      }
      return result;
    }
    for (final leaf in drawn) {
      if (shapes[leaf] case final shape?) {
        draw();
        result.add(_Done(shape));
      } else if (leaf.type == FPDF_PAGEOBJ_IMAGE) {
        draw();
        if (_photo(leaf) case final photo?) {
          result.add(_Done(photo));
        } else {
          waiting.add(leaf);
          draw();
        }
      } else if (leaf.type != FPDF_PAGEOBJ_PATH || _paints(leaf)) {
        waiting.add(leaf);
      }
    }
    draw();
    return result;
  }

  bool _seen(_Leaf leaf) =>
      pdfium.FPDFTextObj_GetTextRenderMode(leaf.object) != FPDF_TEXT_RENDERMODE.FPDF_TEXTRENDERMODE_INVISIBLE;

  bool _paints(_Leaf leaf) {
    final fill = arena<Int>(), stroke = arena<FPDF_BOOL>();
    pdfium.FPDFPath_GetDrawMode(leaf.object, fill, stroke);
    return fill.value != FPDF_FILLMODE_NONE || stroke.value != 0;
  }

  /// Null for a path that paints nothing or needs more than one plain colour.
  ShapeGraphic? _shape(_Leaf leaf) {
    final object = leaf.object;
    if (pdfium.FPDFPageObj_HasTransparency(object) != 0 || _isClipped(leaf)) return null;
    final fillMode = arena<Int>(), strokes = arena<FPDF_BOOL>();
    if (pdfium.FPDFPath_GetDrawMode(object, fillMode, strokes) == 0) return null;
    final red = arena<UnsignedInt>(), green = arena<UnsignedInt>(), blue = arena<UnsignedInt>();
    final alpha = arena<UnsignedInt>();
    Color? colour(int found) => found == 0 ? null : Color.fromARGB(255, red.value, green.value, blue.value);
    final fill = fillMode.value == FPDF_FILLMODE_NONE
        ? null
        : colour(pdfium.FPDFPageObj_GetFillColor(object, red, green, blue, alpha));
    final stroke = strokes.value == 0
        ? null
        : colour(pdfium.FPDFPageObj_GetStrokeColor(object, red, green, blue, alpha));
    if (fill == null && stroke == null) return null;

    final count = pdfium.FPDFPath_CountSegments(object);
    if (count <= 0 || count > 1000) return null;
    final turn = _join(_matrixOf(object), leaf.group);
    final steps = <ShapeStep>[];
    final x = arena<Float>(), y = arena<Float>();
    var curve = <Offset>[];
    for (var i = 0; i < count; i++) {
      final segment = pdfium.FPDFPath_GetPathSegment(object, i);
      if (pdfium.FPDFPathSegment_GetPoint(segment, x, y) == 0) return null;
      final at = _place(turn, x.value, y.value);
      switch (pdfium.FPDFPathSegment_GetType(segment)) {
        case FPDF_SEGMENT_MOVETO:
          steps.add((kind: StepKind.move, points: [at]));
        case FPDF_SEGMENT_LINETO:
          steps.add((kind: StepKind.line, points: [at]));
        case FPDF_SEGMENT_BEZIERTO:
          curve.add(at);
          if (curve.length == 3) {
            steps.add((kind: StepKind.curve, points: curve));
            curve = [];
          }
        default:
          return null;
      }
      if (pdfium.FPDFPathSegment_GetClose(segment) != 0) steps.add((kind: StepKind.close, points: const []));
    }
    final points = [for (final step in steps) ...step.points];
    if (points.isEmpty) return null;
    var area = Rect.fromPoints(points.first, points.first);
    for (final point in points) {
      area = area.expandToInclude(Rect.fromPoints(point, point));
    }
    final width = arena<Float>();
    pdfium.FPDFPageObj_GetStrokeWidth(object, width);
    final scale = sqrt((turn.a * turn.d - turn.b * turn.c).abs());
    if (fill != null && !_isPlain(leaf, fill)) return null;
    return ShapeGraphic(
      area,
      steps: steps,
      fill: fill,
      stroke: stroke,
      lineWidth: width.value * scale,
      dashes: _dashes(object, scale),
      evenOdd: fillMode.value == FPDF_FILLMODE_ALTERNATE,
    );
  }

  List<double> _dashes(FPDF_PAGEOBJECT object, double scale) {
    final count = pdfium.FPDFPageObj_GetDashCount(object);
    if (count <= 0) return const [];
    final dashes = arena<Float>(count);
    pdfium.FPDFPageObj_GetDashArray(object, dashes, count);
    return [for (var i = 0; i < count; i++) dashes[i] * scale];
  }

  /// Whether a part of [leaf] on the page is cut off.
  bool _isClipped(_Leaf leaf) {
    final clip = pdfium.FPDFPageObj_GetClipPath(leaf.object);
    if (clip == nullptr) return false;
    final x = arena<Float>(), y = arena<Float>();
    final needed = leaf.bounds.intersect(Offset.zero & size);
    for (var i = 0; i < pdfium.FPDFClipPath_CountPaths(clip); i++) {
      final points = <Offset>[];
      for (var n = 0; n < pdfium.FPDFClipPath_CountPathSegments(clip, i); n++) {
        final segment = pdfium.FPDFClipPath_GetPathSegment(clip, i, n);
        if (pdfium.FPDFPathSegment_GetType(segment) == FPDF_SEGMENT_BEZIERTO) return true;
        if (pdfium.FPDFPathSegment_GetPoint(segment, x, y) != 0) points.add(_place(leaf.group, x.value, y.value));
      }
      if (points.isEmpty) continue;
      var area = Rect.fromPoints(points.first, points.first);
      for (final point in points) {
        area = area.expandToInclude(Rect.fromPoints(point, point));
      }
      // Only a box is easy to compare with. Lines on its edge count as inside.
      final isBox = points.every(
        (point) =>
            ((point.dx - area.left).abs() < 0.1 || (point.dx - area.right).abs() < 0.1) &&
            ((point.dy - area.top).abs() < 0.1 || (point.dy - area.bottom).abs() < 0.1),
      );
      final room = area.inflate(1);
      if (!isBox ||
          room.left > needed.left ||
          room.top > needed.top ||
          room.right < needed.right ||
          room.bottom < needed.bottom) {
        return true;
      }
    }
    return false;
  }

  /// The JPEG file inside the PDF, when it can be used as it is.
  PictureGraphic? _photo(_Leaf leaf) {
    final object = leaf.object;
    if (pdfium.FPDFPageObj_HasTransparency(object) != 0 || _isClipped(leaf)) return null;
    if (pdfium.FPDFImageObj_GetImageFilterCount(object) != 1) return null;
    final name = arena<Uint8>(32);
    final length = pdfium.FPDFImageObj_GetImageFilter(object, 0, name.cast(), 32);
    if (length <= 1 || length > 32 || name.cast<Utf8>().toDartString() != 'DCTDecode') return null;
    final turn = _join(_matrixOf(object), leaf.group);
    final zero = shown(0, 0);
    final along = shown(turn.a, turn.b) - zero, up = shown(turn.c, turn.d) - zero;
    if (along.dx <= 0 || along.dy.abs() > 0.01 || up.dy >= 0 || up.dx.abs() > 0.01) return null;
    final size = pdfium.FPDFImageObj_GetImageDataRaw(object, nullptr, 0);
    if (size == 0) return null;
    final data = malloc<Uint8>(size);
    try {
      pdfium.FPDFImageObj_GetImageDataRaw(object, data.cast(), size);
      final bytes = Uint8List.fromList(data.asTypedList(size));
      return _isPlainJpeg(bytes) ? PictureGraphic(leaf.bounds, bytes: bytes, jpeg: true) : null;
    } finally {
      malloc.free(data);
    }
  }

  /// JPEGs with four colours are for printing. Few programs show them well.
  static bool _isPlainJpeg(Uint8List bytes) {
    var at = 2;
    while (at + 9 < bytes.length && bytes[at] == 0xFF) {
      final marker = bytes[at + 1];
      if (marker >= 0xC0 && marker <= 0xCF && marker != 0xC4 && marker != 0xC8 && marker != 0xCC) {
        return bytes[at + 9] == 1 || bytes[at + 9] == 3;
      }
      at += 2 + (bytes[at + 2] << 8 | bytes[at + 3]);
    }
    return false;
  }

  /// Whether [leaf] really has the colour [fill]. PDFium does not say when it is a pattern or a gradient, so a tiny
  /// picture of a larger shape has to tell.
  bool _isPlain(_Leaf leaf, Color fill) {
    final area = leaf.bounds.intersect(Offset.zero & size);
    if (area.isEmpty || area.width < 8 || area.height < 8) return true;
    final drawn = _draw([leaf], fixedScale: 24 / area.longestSide);
    if (drawn == null) return true;
    final wanted = fill.toARGB32();
    final bytes = drawn.bytes;
    for (var i = 0; i < bytes.length; i += 4) {
      if (bytes[i + 3] < 255) continue;
      for (var part = 0; part < 3; part++) {
        // The outline of a shape can have another colour, but only a pattern has several inside.
        if ((bytes[i + part] - (wanted >> (8 * part) & 0xFF)).abs() > 12) {
          return _hasOutline(leaf);
        }
      }
    }
    return true;
  }

  bool _hasOutline(_Leaf leaf) {
    final fill = arena<Int>(), stroke = arena<FPDF_BOOL>();
    pdfium.FPDFPath_GetDrawMode(leaf.object, fill, stroke);
    return stroke.value != 0;
  }

  /// Draws only [leaves], on nothing.
  _Pixels? _draw(List<_Leaf> leaves, {double? fixedScale}) {
    final wanted = leaves.toSet();
    final area = leaves
        .map((leaf) => leaf.bounds.inflate(1))
        .reduce((a, b) => a.expandToInclude(b))
        .intersect(Offset.zero & size);
    if (area.isEmpty) return null;
    var scale = fixedScale ?? _scale;
    if (leaves case [_Leaf(type: FPDF_PAGEOBJ_IMAGE, :final object, :final bounds)] when bounds.width > 0) {
      // Keeps the detail of a picture, but not more than a page can show.
      final width = arena<UnsignedInt>(), height = arena<UnsignedInt>();
      if (pdfium.FPDFImageObj_GetImagePixelSize(object, width, height) != 0) {
        scale = (width.value / bounds.width).clamp(1.0, 300 / 72);
      }
    }
    final hidden = [
      for (final leaf in _leaves)
        if (!wanted.contains(leaf)) leaf.object,
    ];
    for (final object in hidden) {
      pdfium.FPDFPageObj_SetIsActive(object, 0);
    }
    try {
      return render(area, scale, hasText: leaves.any((leaf) => leaf.type == FPDF_PAGEOBJ_TEXT));
    } finally {
      for (final object in hidden) {
        pdfium.FPDFPageObj_SetIsActive(object, 1);
      }
    }
  }

  _Pixels render(Rect area, double scale, {required bool hasText}) {
    final width = max((area.width * scale).round(), 1), height = max((area.height * scale).round(), 1);
    final bitmap = pdfium.FPDFBitmap_Create(width, height, 1);
    try {
      if (bitmap == nullptr) throw const PdfException('PDFium could not draw a page.');
      pdfium
        ..FPDFBitmap_FillRect(bitmap, 0, 0, width, height, 0)
        ..FPDF_RenderPageBitmap(
          bitmap,
          page,
          (-area.left * scale).round(),
          (-area.top * scale).round(),
          (size.width * scale).round(),
          (size.height * scale).round(),
          0,
          0,
        );
      final stride = pdfium.FPDFBitmap_GetStride(bitmap);
      final pixels = pdfium.FPDFBitmap_GetBuffer(bitmap).cast<Uint8>().asTypedList(stride * height);
      return _Pixels(area, Uint8List.fromList(pixels), width, height, stride, hasText: hasText);
    } finally {
      if (bitmap != nullptr) pdfium.FPDFBitmap_Destroy(bitmap);
    }
  }
}

sealed class _Taken {}

class _Done extends _Taken {
  _Done(this.graphic);

  final PageGraphic graphic;
}

/// A drawn picture that is not a file yet.
class _Pixels extends _Taken {
  _Pixels(this.area, this.bytes, this.width, this.height, this.stride, {required this.hasText});

  final Rect area;

  /// Blue, green, red and opacity.
  final Uint8List bytes;
  final int width, height, stride;
  final bool hasText;

  static Future<Uint8List> _jpeg(Uint8List bytes, int width, int height, int stride) => Isolate.run(
    () => img.encodeJpg(
      img.Image.fromBytes(
        width: width,
        height: height,
        bytes: bytes.buffer,
        rowStride: stride,
        numChannels: 4,
        order: img.ChannelOrder.bgra,
      ),
      quality: 88,
    ),
  );

  /// Null if there is nothing to see.
  Future<PictureGraphic?> encode() async {
    var solid = true, empty = true;
    for (var i = 3; (solid || empty) && i < bytes.length; i += 4) {
      solid = solid && bytes[i] == 255;
      empty = empty && bytes[i] == 0;
    }
    if (empty) return null;
    if (solid && width * height > 200000) {
      return PictureGraphic(area, bytes: await _jpeg(bytes, width, height, stride), jpeg: true, hasText: hasText);
    }
    final buffer = await ImmutableBuffer.fromUint8List(bytes);
    final descriptor = ImageDescriptor.raw(
      buffer,
      width: width,
      height: height,
      rowBytes: stride,
      pixelFormat: PixelFormat.bgra8888,
    );
    final codec = await descriptor.instantiateCodec();
    final image = (await codec.getNextFrame()).image;
    final png = (await image.toByteData(format: ImageByteFormat.png))!;
    image.dispose();
    codec.dispose();
    descriptor.dispose();
    buffer.dispose();
    return PictureGraphic(area, bytes: Uint8List.sublistView(png), jpeg: false, hasText: hasText);
  }
}
