import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:pdfium_dart/pdfium_dart.dart';
import 'package:pdfrx/pdfrx.dart';

import '../engine/page_content.dart';
import '../engine/text/shaper.dart';
import '../engine/text/text_fonts.dart';
import '../engine/text/truetype.dart';

/// The font that an exported file uses in place of one from the PDF.
class ExportFont {
  const ExportFont(this.name, {required this.ascent, required this.descent, this.widthOf});

  final String name;

  /// Room above and below the line that the letters stand on, for size 1. Together they are the height of a line.
  final double ascent, descent;

  /// Width of a piece of text at size 1, or null if the font is the same as in the PDF.
  final double Function(String text)? widthOf;

  double get height => ascent + descent;
}

/// Chooses fonts that the reader's computer is likely to have, and knows how wide their letters are.
class ExportFonts {
  ExportFonts._(this._widths, this.sinhalaFonts)
    : _shapers = (regular: Shaper(sinhalaFonts.regular), bold: Shaper(sinhalaFonts.bold)),
      _unitsPerEm = TrueTypeFont(sinhalaFonts.regular).unitsPerEm;

  static const sinhala = 'Noto Sans Sinhala';

  /// Fonts that come with Office or Windows: room above and below the line. Space that a font wants
  /// between lines counts as room above, which is where LibreOffice puts it.
  static const _office = <String, (double, double)>{
    'Arial': (0.938, 0.212),
    'Times New Roman': (0.933, 0.216),
    'Courier New': (0.833, 0.300),
    'Calibri': (0.952, 0.269),
    'Cambria': (0.950, 0.222),
    'Georgia': (0.917, 0.219),
    'Verdana': (1.005, 0.210),
    'Tahoma': (1.000, 0.207),
    'Segoe UI': (1.079, 0.251),
    'Trebuchet MS': (0.939, 0.222),
  };

  /// PDF names that mean the same as one of the fonts above.
  static const _aliases = {
    'helvetica': 'Arial',
    'arialmt': 'Arial',
    'liberationsans': 'Arial',
    'arimo': 'Arial',
    'times': 'Times New Roman',
    'timesroman': 'Times New Roman',
    'timesnewromanps': 'Times New Roman',
    'timesnewromanpsmt': 'Times New Roman',
    'liberationserif': 'Times New Roman',
    'tinos': 'Times New Roman',
    'courier': 'Courier New',
    'couriernewpsmt': 'Courier New',
    'couriernewps': 'Courier New',
    'liberationmono': 'Courier New',
    'cousine': 'Courier New',
    'carlito': 'Calibri',
    'caladea': 'Cambria',
  };

  static final _known = {..._aliases, for (final name in _office.keys) name.toLowerCase().replaceAll(' ', ''): name};
  static final _sinhala = RegExp('[\u0D80-\u0DFF]');

  /// Widths of the first 256 characters at size 1, by font, bold and italic.
  final Map<(String, bool, bool), Float64List> _widths;
  final TextFonts sinhalaFonts;
  final ({Shaper regular, Shaper bold}) _shapers;
  final int _unitsPerEm;
  final _chosen = <(String, bool, bool, bool), ExportFont>{};

  /// Whether text in the font that must travel with the file was asked for, by weight.
  bool usesSinhala = false, usesSinhalaBold = false;

  static Future<ExportFonts> load() async {
    final fonts = await loadTextFonts();
    await pdfrxFlutterInitialize();
    final widths = await PdfrxEntryFunctions.instance.suspendPdfiumWorkerDuringAction(
      () => using((arena) {
        final pdfium = getPdfium(modulePath: Pdfrx.pdfiumModulePath);
        final document = pdfium.FPDF_CreateNewDocument();
        // PDFium has fonts built in that are exactly as wide as these three families.
        const styles = {
          'Arial': ['Helvetica', 'Helvetica-Bold', 'Helvetica-Oblique', 'Helvetica-BoldOblique'],
          'Times New Roman': ['Times-Roman', 'Times-Bold', 'Times-Italic', 'Times-BoldItalic'],
          'Courier New': ['Courier', 'Courier-Bold', 'Courier-Oblique', 'Courier-BoldOblique'],
        };
        final result = <(String, bool, bool), Float64List>{};
        final width = arena<Float>();
        try {
          for (final MapEntry(key: name, value: files) in styles.entries) {
            for (final (i, file) in files.indexed) {
              final font = pdfium.FPDFText_LoadStandardFont(document, file.toNativeUtf8(allocator: arena).cast());
              result[(name, i.isOdd, i > 1)] = Float64List.fromList([
                for (var code = 0; code < 256; code++)
                  pdfium.FPDFFont_GetGlyphWidth(font, code, 1000, width) == 0 ? 0 : width.value / 1000,
              ]);
              pdfium.FPDFFont_Close(font);
            }
          }
        } finally {
          pdfium.FPDF_CloseDocument(document);
        }
        return result;
      }),
    );
    return ExportFonts._(widths, fonts);
  }

  ExportFont choose(TextRun run) {
    final look = run.style;
    if (_sinhala.hasMatch(run.text)) {
      look.bold ? usesSinhalaBold = true : usesSinhala = true;
      final shaper = look.bold ? _shapers.bold : _shapers.regular;
      return ExportFont(
        sinhala,
        ascent: 1.011,
        descent: 0.293,
        widthOf: (text) {
          try {
            return shaper.shape(text).fold(0, (sum, cluster) => sum + cluster.advance) / _unitsPerEm;
          } on MissingLetter {
            return 0;
          }
        },
      );
    }
    return _chosen[(look.font, look.serif, look.bold, look.italic)] ??= _latin(look);
  }

  ExportFont _latin(TextLook look) {
    final plain = look.font
        .replaceFirst(RegExp(r'^[A-Z]{6}\+'), '')
        .replaceFirst(RegExp('[,-].*'), '')
        .replaceAll(RegExp('[ _]'), '')
        .toLowerCase();
    final known = _known[plain];
    final name = known ?? (look.fixed ? 'Courier New' : (look.serif ? 'Times New Roman' : 'Arial'));
    final (ascent, descent) = _office[name]!;
    final widths = _widths[(name, look.bold, look.italic)];
    return ExportFont(
      name,
      ascent: ascent,
      descent: descent,
      widthOf: widths == null ? null : (text) => text.runes.fold(0, (sum, code) => sum + _width(widths, code)),
    );
  }

  static double _width(Float64List widths, int code) {
    const others = {0x2018: 0x27, 0x2019: 0x27, 0x2013: 0x6E, 0x201C: 0x22, 0x201D: 0x22, 0x2022: 0xB7};
    final near = code < 256 ? code : others[code];
    final width = near == null ? 0.0 : widths[near];
    return width > 0 ? width : widths[0x6E];
  }

  void dispose() {
    _shapers.regular.dispose();
    _shapers.bold.dispose();
  }
}

/// A piece of text with the extra room after each of its letters that puts it where the PDF has it.
typedef FittedText = ({String text, double spacing, int stretch});

/// Fits [run] into its place with [font]. [next] is where the following run starts.
///
/// Without [stretches], letters are only moved apart or together, never made wider. Spaces take up what differs between words, as in lines that fill the whole width.
List<FittedText> fitRun(TextRun run, ExportFont font, {double? next, bool stretches = true}) {
  final size = run.style.size;
  final result = <FittedText>[];
  void add(String text, double spacing, int stretch) {
    final step = (spacing * 20).round() / 20;
    if (result.lastOrNull case final last? when last.spacing == step && last.stretch == stretch) {
      result.last = (text: last.text + text, spacing: step, stretch: stretch);
    } else {
      result.add((text: text, spacing: step, stretch: stretch));
    }
  }

  // Where the exported text has come to, which is a little off because Word knows only steps of a twentieth of a point.
  var pen = run.left;
  final letters = run.letters;
  var from = 0;
  while (from < letters.length) {
    final blank = letters[from].text == ' ' || letters[from].text == '\u00A0';
    var to = from + 1;
    while (to < letters.length && (letters[to].text == ' ' || letters[to].text == '\u00A0') == blank) {
      to++;
    }
    final text = [for (final letter in letters.sublist(from, to)) letter.text].join();
    final end = to < letters.length ? letters[to].left : (blank ? next : null) ?? letters[to - 1].right;
    final room = end - pen;
    final natural = (font.widthOf?.call(text) ?? 0) * size;
    if (font.widthOf == null) {
      // The same font as in the PDF needs help only at spaces, whose usual width is about a quarter.
      final usual = blank ? (letters[from].right - letters[from].left) * (to - from) : room;
      add(text, blank ? (room - usual) / (to - from) : 0, 100);
      pen = end;
    } else if (natural <= 0) {
      add(text, 0, 100);
      pen = end;
    } else {
      // Room goes between whole letters, not inside a Sinhala cluster.
      final count = text.characters.length;
      final wide = room / natural;
      // Very different fonts are stretched, because loose or tight letters look worse.
      final stretch = stretches && !blank && (wide > 1.08 || wide < 0.94) ? (wide * 100).round().clamp(50, 200) : 100;
      final base = natural * stretch / 100;
      final spacing = ((room - base) / count * 20).round() / 20;
      // Tiny differences are left for the next space, so that words stay whole.
      final used = blank || spacing.abs() * count > size * 0.04 ? spacing : 0.0;
      add(text, used, stretch);
      pen += base + used * count;
    }
    from = to;
  }
  return result;
}
