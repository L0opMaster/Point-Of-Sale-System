import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/config/app_version.dart';
import 'package:frontend_flutter_pos/core/models/device_register_context.dart';
import 'package:frontend_flutter_pos/core/providers/device_register_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/core/services/device_register_service.dart';
import 'package:frontend_flutter_pos/features/pos/screens/_pos_drawer.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations.dart';

/// The drawer footer shows the store and register this device is assigned to and the real app version - not fixed text.
class _Device extends DeviceRegisterNotifier {
  _Device(AsyncValue<DeviceRegisterContext?> initial) : super(DeviceRegisterService(ApiService())) {
    state = initial;
  }
}

Future<void> _pump(WidgetTester tester, AsyncValue<DeviceRegisterContext?> device) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [deviceRegisterProvider.overrideWith((ref) => _Device(device))],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const Scaffold(body: PosDrawerFooter()),
    ),
  ));
  await tester.pump();
}

String _place(WidgetTester t) => t.widget<Text>(find.byKey(const ValueKey('drawer-footer-place'))).data!;

void main() {
  testWidgets('a bound device shows its store and register, and the real version', (tester) async {
    await _pump(
      tester,
      const AsyncValue.data(DeviceRegisterContext(
        deviceKnown: true,
        deviceBound: true,
        registerId: 1,
        registerCode: 'REG1',
        registerName: 'Front',
        storeId: 1,
        storeName: 'Main Store',
      )),
    );
    expect(_place(tester), 'Main Store · REG1');
    expect(find.text('v$kAppVersionName'), findsOneWidget);
    expect(find.text('Kaknnea Store'), findsNothing);
    expect(find.text('v1.0'), findsNothing);
  });

  testWidgets('a device without a register says so', (tester) async {
    await _pump(tester, const AsyncValue.data(DeviceRegisterContext(deviceKnown: true)));
    expect(_place(tester), 'Not assigned');
  });

  testWidgets('before the device context is known it shows a dash, never a guessed store', (tester) async {
    await _pump(tester, const AsyncValue.data(null));
    expect(_place(tester), '—');
  });

  testWidgets('a bound device whose store name is missing shows just the register', (tester) async {
    await _pump(
      tester,
      const AsyncValue.data(DeviceRegisterContext(deviceKnown: true, deviceBound: true, registerId: 2, registerCode: 'REG2')),
    );
    expect(_place(tester), 'REG2');
  });
}
