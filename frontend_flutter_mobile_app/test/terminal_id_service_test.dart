import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frontend_flutter_mobile_app/core/services/terminal_id_service.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    TerminalIdService.resetMemoryForTesting();
  });

  test('the mobile app identifies itself as a MOBILE- device and keeps the same id', () async {
    final first = await TerminalIdService.getOrCreate();
    expect(first, startsWith('MOBILE-'));
    expect(first.length, greaterThan('MOBILE-'.length + 20));

    TerminalIdService.resetMemoryForTesting(); // a fresh launch reads the saved one
    expect(await TerminalIdService.getOrCreate(), first);
  });
}
