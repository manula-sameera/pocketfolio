import 'package:flutter/services.dart';

/// The two weights of the font for new text.
typedef TextFonts = ({Uint8List regular, Uint8List bold});

Future<TextFonts> loadTextFonts() async {
  Future<Uint8List> load(String weight) async =>
      Uint8List.sublistView(await rootBundle.load('assets/fonts/NotoSansSinhala-$weight.ttf'));
  return (regular: await load('Regular'), bold: await load('Bold'));
}
