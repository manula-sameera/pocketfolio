import 'dart:typed_data';

import '../engine/page_content.dart';
import 'drawing.dart';
import 'export_fonts.dart';
import 'office_package.dart';

/// Text in one style. [spacing] is in points after each letter, [stretch] in percent.
String wordRun(String text, TextLook look, ExportFont font, {double spacing = 0, int stretch = 100, double? size}) {
  final half = ((size ?? look.size) * 2).round().clamp(2, 3276);
  final name = xmlText(font.name);
  return '<w:r><w:rPr>'
      '<w:rFonts w:ascii="$name" w:hAnsi="$name" w:cs="$name" w:eastAsia="$name"/>'
      '${look.bold ? '<w:b/><w:bCs/>' : ''}${look.italic ? '<w:i/><w:iCs/>' : ''}'
      '<w:color w:val="${hex(look.colour)}"/>'
      '${spacing != 0 ? '<w:spacing w:val="${(spacing * 20).round()}"/>' : ''}'
      '${stretch != 100 ? '<w:w w:val="$stretch"/>' : ''}'
      '${look.rise != 0 ? '<w:position w:val="${(look.rise * 2).round()}"/>' : ''}'
      '<w:sz w:val="$half"/><w:szCs w:val="$half"/>'
      '${font.name == ExportFonts.sinhala ? '<w:lang w:bidi="si-LK"/>' : ''}'
      '</w:rPr><w:t xml:space="preserve">${xmlText(text).replaceAll('\t', '</w:t><w:tab/><w:t xml:space="preserve">')}</w:t></w:r>';
}

const wordNames =
    'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
    'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
    'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" '
    'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
    'xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture" '
    'xmlns:wps="http://schemas.microsoft.com/office/word/2010/wordprocessingShape" '
    'xmlns:wpg="http://schemas.microsoft.com/office/word/2010/wordprocessingGroup"';

String _styles() {
  String heading(int level, int size) =>
      '<w:style w:type="paragraph" w:styleId="Heading$level"><w:name w:val="heading $level"/><w:basedOn w:val="Normal"/>'
      '<w:next w:val="Normal"/><w:qFormat/><w:pPr><w:keepNext/><w:outlineLvl w:val="${level - 1}"/></w:pPr>'
      '<w:rPr><w:sz w:val="${size * 2}"/></w:rPr></w:style>';
  return '$xmlStart<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
      '<w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="Arial" w:hAnsi="Arial" w:cs="Arial"/><w:sz w:val="20"/>'
      '</w:rPr></w:rPrDefault><w:pPrDefault><w:pPr><w:spacing w:before="0" w:after="0" w:line="240" w:lineRule="auto"/>'
      '</w:pPr></w:pPrDefault></w:docDefaults>'
      '<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:qFormat/></w:style>'
      '${heading(1, 20)}${heading(2, 16)}${heading(3, 13)}</w:styles>';
}

const _settings =
    '$xmlStart<w:settings xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
    '<w:embedTrueTypeFonts/><w:compat><w:compatSetting w:name="compatibilityMode" '
    'w:uri="http://schemas.microsoft.com/office/word" w:val="15"/></w:compat></w:settings>';

/// The parts that every Word file needs around its text, with the Sinhala font if the text uses it.
void writeWordParts(OfficePackage package, List<String> pictures, ExportFonts fonts, {String numbering = ''}) {
  const office = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  const package2006 = 'http://schemas.openxmlformats.org/package/2006';
  final embedded = <({String part, String key, String tag})>[];
  void embed(Uint8List font, String part, String tag, String key) {
    package.addBytes('word/fonts/$part', _obfuscate(font, key));
    embedded.add((part: part, key: key, tag: tag));
  }

  if (fonts.usesSinhala) {
    embed(fonts.sinhalaFonts.regular, 'font1.odttf', 'embedRegular', '7B1D2C5E-3F40-4A61-9C52-6E0D8A1F2B31');
  }
  if (fonts.usesSinhalaBold) {
    embed(fonts.sinhalaFonts.bold, 'font2.odttf', 'embedBold', '7B1D2C5E-3F40-4A61-9C52-6E0D8A1F2B32');
  }
  package
    ..addText('word/styles.xml', _styles())
    ..addText('word/settings.xml', _settings)
    ..addText(
      'word/numbering.xml',
      '$xmlStart<w:numbering xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">$numbering</w:numbering>',
    )
    ..addText(
      '[Content_Types].xml',
      '$xmlStart<Types xmlns="$package2006/content-types">'
          '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
          '<Default Extension="xml" ContentType="application/xml"/>'
          '<Default Extension="png" ContentType="image/png"/><Default Extension="jpg" ContentType="image/jpeg"/>'
          '<Default Extension="odttf" ContentType="application/vnd.openxmlformats-officedocument.obfuscatedFont"/>'
          '${[
            for (final (part, type) in const [('document', 'document.main'), ('styles', 'styles'), ('settings', 'settings'), ('fontTable', 'fontTable'), ('numbering', 'numbering')]) //
            '<Override PartName="/word/$part.xml" '
                  'ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.$type+xml"/>',
          ].join()}</Types>',
    )
    ..addText(
      '_rels/.rels',
      '$xmlStart<Relationships xmlns="$package2006/relationships">'
          '<Relationship Id="rId1" Type="$office/officeDocument" Target="word/document.xml"/></Relationships>',
    )
    ..addText(
      'word/_rels/document.xml.rels',
      '$xmlStart<Relationships xmlns="$package2006/relationships">'
          '<Relationship Id="rId1" Type="$office/styles" Target="styles.xml"/>'
          '<Relationship Id="rId2" Type="$office/settings" Target="settings.xml"/>'
          '<Relationship Id="rId3" Type="$office/fontTable" Target="fontTable.xml"/>'
          '<Relationship Id="rId4" Type="$office/numbering" Target="numbering.xml"/>'
          '${[for (final (i, name) in pictures.indexed) '<Relationship Id="rIdImage${i + 1}" Type="$office/image" Target="media/$name"/>'].join()}'
          '</Relationships>',
    )
    ..addText(
      'word/fontTable.xml',
      '$xmlStart<w:fonts xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="$office">'
          '${embedded.isEmpty ? '' : '<w:font w:name="${ExportFonts.sinhala}"><w:charset w:val="00"/><w:family w:val="swiss"/>'
                    '<w:pitch w:val="variable"/>${[for (final (i, font) in embedded.indexed) '<w:${font.tag} r:id="rId${i + 1}" w:fontKey="{${font.key}}"/>'].join()}</w:font>'}'
          '</w:fonts>',
    )
    ..addText(
      'word/_rels/fontTable.xml.rels',
      '$xmlStart<Relationships xmlns="$package2006/relationships">'
          '${[for (final (i, font) in embedded.indexed) '<Relationship Id="rId${i + 1}" Type="$office/font" Target="fonts/${font.part}"/>'].join()}'
          '</Relationships>',
    );
}

/// Word wants the first 32 bytes of a font inside a file mixed with the font's key, read from the back.
Uint8List _obfuscate(Uint8List font, String key) {
  final digits = key.replaceAll('-', '');
  final result = Uint8List.fromList(font);
  for (var i = 0; i < 32; i++) {
    final at = 30 - (i % 16) * 2;
    result[i] ^= int.parse(digits.substring(at, at + 2), radix: 16);
  }
  return result;
}
