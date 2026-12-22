import 'printer_transport.dart';

/// Web stub for [NetworkPrinterTransport] — raw TCP sockets are unavailable
/// in browsers.
class NetworkPrinterTransport extends PrinterTransport {
  NetworkPrinterTransport(this.host, {this.port = 9100});

  final String host;
  final int port;

  @override
  bool get isConnected => false;

  @override
  Future<void> connect() async {
    throw UnsupportedError(
      'Direct network thermal printing is not supported in Web browsers. '
      'Use PDF / Driver printer instead.',
    );
  }

  @override
  Future<void> write(List<int> bytes) async {
    throw UnsupportedError(
      'Direct network thermal printing is not supported in Web browsers.',
    );
  }

  @override
  Future<void> disconnect() async {}
}
