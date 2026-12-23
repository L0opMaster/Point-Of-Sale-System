import 'dart:typed_data';

/// Non-web stub: web downloads are handled only when running in a browser.
Future<bool> downloadFileOnWeb(
  String filename,
  Uint8List bytes, {
  String mimeType =
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
}) async =>
    false;
