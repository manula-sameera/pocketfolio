import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;

HttpClient newDownloadClient() => HttpClient()..connectionTimeout = const Duration(seconds: 20);

Future<bool> matchesFile(File file, {required int bytes, required String sha256}) async =>
    await file.length() == bytes && '${await crypto.sha256.bind(file.openRead()).first}' == sha256;

/// Downloads [url] to [to] and checks its size and fingerprint. On any problem it deletes the file and throws.
Future<void> downloadChecked({
  required HttpClient client,
  required Uri url,
  required File to,
  required int bytes,
  required String sha256,
  required void Function(double progress) onProgress,
}) async {
  try {
    final response = await (await client.getUrl(url)).close();
    if (response.statusCode != HttpStatus.ok) throw HttpException('Status ${response.statusCode}');
    final out = to.openWrite();
    var received = 0, shown = 0;
    try {
      await out.addStream(
        response.timeout(const Duration(seconds: 30)).map((chunk) {
          received += chunk.length;
          if (received > bytes) throw const HttpException('The file is too long');
          final percent = received * 100 ~/ bytes;
          if (percent != shown) {
            shown = percent;
            onProgress(percent / 100);
          }
          return chunk;
        }),
      );
    } finally {
      await out.close();
    }
    if (!await matchesFile(to, bytes: bytes, sha256: sha256)) {
      throw const HttpException('The file is not the expected one');
    }
  } on Exception {
    if (await to.exists()) await to.delete();
    rethrow;
  }
}
