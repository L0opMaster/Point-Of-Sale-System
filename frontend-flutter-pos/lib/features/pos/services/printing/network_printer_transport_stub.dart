import 'printer_transport.dart';

/// Web stub for raw TCP thermal printing — unsupported on Flutter Web.
class NetworkPrinterTransport extends PrinterTransport {
  NetworkPrinterTransport(this.host, {this.port = 9100});

  final String host;
  final int port;

  @override
  bool get isConnected => false;

  @override
  Future<void> connect() async {
    throw UnsupportedError('Network TCP printing is not supported on Flutter Web');
  }

  @override
  Future<void> write(List<int> bytes) async {
    throw UnsupportedError('Network TCP printing is not supported on Flutter Web');
  }

  @override
  Future<void> disconnect() async {}
}
