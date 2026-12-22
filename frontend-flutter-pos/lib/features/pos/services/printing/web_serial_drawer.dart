import 'web_serial_drawer_stub.dart'
    if (dart.library.js_interop) 'web_serial_drawer_web.dart' as impl;

/// Bridge for Web Serial (`navigator.serial`) thermal printer / USB cash
/// drawer triggers in Chromium browsers running over HTTPS.
abstract final class WebSerialDrawer {
  static bool get isSupported => impl.isWebSerialSupported();

  /// Prompts the browser user to grant permission to a USB/Serial printer or
  /// cash drawer trigger port. Returns `true` if a port was selected.
  static Future<bool> requestPort() => impl.requestWebSerialPort();

  /// Sends [bytes] to an already-authorized serial port if one exists.
  /// Returns `false` if no port has been granted or the API is unsupported.
  static Future<bool> trySendBytes(final List<int> bytes) =>
      impl.trySendWebSerialBytes(bytes);
}
