import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/features/pos/services/customer_display_relay.dart';
import 'package:frontend_flutter_pos/features/pos/services/qr_order_events_client.dart';
import 'package:frontend_flutter_pos/features/pos/services/scanner_relay_role.dart';

void main() {
  test('the live feed URL carries a single-use ticket, never the bearer token', () {
    final Uri uri = buildQrOrderEventsWebSocketUri(
      serverBaseUrl: 'https://pos.example.com',
      ticket: 'abc123',
    );
    expect(uri.scheme, 'wss');
    expect(uri.path, '/ws/qr-orders');
    expect(uri.queryParameters, <String, String>{'ticket': 'abc123'});
  });

  test('the POS side of a relay adds its ticket; the phone / display side does not', () {
    final Uri pos = buildScannerWebSocketUri(
      serverBaseUrl: 'http://10.0.0.2:8080',
      sessionCode: 'abcd2345',
      role: ScannerRelayRole.pos,
      ticket: 't-1',
    );
    expect(pos.queryParameters, <String, String>{'session': 'ABCD2345', 'role': 'pos', 'ticket': 't-1'});

    final Uri display = buildCustomerDisplayWebSocketUri(
      serverBaseUrl: 'http://10.0.0.2:8080',
      sessionCode: 'ABCD2345',
      role: CustomerDisplayRole.pos,
    );
    expect(display.queryParameters.containsKey('ticket'), isFalse);
  });
}
