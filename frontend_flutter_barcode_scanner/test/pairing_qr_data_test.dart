import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_barcode_scanner/models/pairing_qr_data.dart';

void main() {
  test('PairingQrData.validate accepts scheme-less host:port server overrides', () {
    const data = PairingQrData(
      type: PairingQrType.phoneScanner,
      server: '192.168.1.50:8081',
      sessionCode: '7KMX4P2R',
    );
    expect(data.validate(), isTrue);
  });
}
