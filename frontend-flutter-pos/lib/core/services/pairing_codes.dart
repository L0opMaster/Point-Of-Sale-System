import 'api_service.dart';

/// `POST /api/pairing-codes`: a pairing code made by the server for this POS (5 minutes to pair). [kind] is `SCANNER` or
/// `CUSTOMER_DISPLAY`. Only a code issued this way opens the relay, and only this user on this device may open its POS side (with a
/// WebSocket ticket, see `ws_ticket.dart`); the phone / display joins with the code alone, as before.
Future<String> requestPairingCode(final String kind) async {
  final Map<String, dynamic> data = await apiService.post<Map<String, dynamic>>(
    '/api/pairing-codes',
    data: <String, String>{'kind': kind},
  );
  return data['code'] as String;
}
