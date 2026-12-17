import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/models/auth_models.dart';
import 'core/providers/auth_provider.dart';
import 'core/providers/device_status_provider.dart';
import 'core/providers/language_provider.dart';
import 'core/providers/main_color_provider.dart';
import 'core/services/api_service.dart';
import 'l10n/generated/app_localizations.dart';
import 'features/auth/screens/login_screen.dart';
import 'features/device/screens/device_gate_screens.dart';
import 'features/kitchen/screens/kitchen_display_screen.dart';

void main() {
  runApp(const ProviderScope(child: KitchenDisplayApp()));
}

class KitchenDisplayApp extends ConsumerWidget {
  const KitchenDisplayApp({super.key});

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    final Color seed = ref.watch(mainColorProvider);
    return MaterialApp(
      navigatorKey: _kitchenNavigatorKey,
      title: 'Kitchen Display',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.system,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: seed),
        useMaterial3: true,
        // Khmer script falls back to this bundled font wherever the
        // default font lacks the glyphs — same font used by the printed
        // ticket's rendering path (see kitchen_ticket_pdf_service.dart),
        // so screen and paper stay visually consistent.
        fontFamilyFallback: const ['NotoSansKhmer'],
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: seed,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
        fontFamilyFallback: const ['NotoSansKhmer'],
      ),
      locale: ref.watch(appLanguageProvider).toLocale(),
      supportedLocales: const [Locale('en'), Locale('km')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const _AuthGate(),
    );
  }
}

/// Routes to the login screen or the kitchen display based on `authProvider`
/// — same gate pattern as the POS/mobile apps' root widget, minus routing
/// (this app has no other screens yet).
class _AuthGate extends ConsumerStatefulWidget {
  const _AuthGate();

  @override
  ConsumerState<_AuthGate> createState() => _AuthGateState();
}

final GlobalKey<NavigatorState> _kitchenNavigatorKey = GlobalKey<NavigatorState>();

class _AuthGateState extends ConsumerState<_AuthGate> {
  bool _sessionChecked = false;

  @override
  void initState() {
    super.initState();
    ApiService.onUnauthorized = () {
      ref.read(authProvider.notifier).logout();
      _kitchenNavigatorKey.currentState?.popUntil((final Route<dynamic> r) => r.isFirst);
    };
    ApiService.onDeviceTerminated = () {
      ref.read(deviceRevokedProvider.notifier).state = true;
      _kitchenNavigatorKey.currentState?.popUntil((final Route<dynamic> r) => r.isFirst);
    };
  }

  @override
  void dispose() {
    ApiService.onUnauthorized = null;
    ApiService.onDeviceTerminated = null;
    super.dispose();
  }

  @override
  Widget build(final BuildContext context) {
    final authState = ref.watch(authProvider);

    // A successful sign-in ends the "Device Revoked" notice.
    ref.listen<AsyncValue<User?>>(authProvider, (final previous, final next) {
      if (next.valueOrNull != null) {
        ref.read(deviceRevokedProvider.notifier).state = false;
      }
    });

    if (!authState.isLoading) _sessionChecked = true;
    if (authState.isLoading && !_sessionChecked) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    final user = authState.valueOrNull;
    return user != null
        ? const _DeviceGate(child: KitchenDisplayScreen())
        : const LoginScreen();
  }
}

/// Keeps the app closed until a manager has put this device in a branch. A waiter phone or a kitchen screen holds no register, so the
/// store assigned to it is what says which branch's tables and tickets it may use; until then nothing store-bound opens (and no live
/// connection starts, because the screens behind the gate are not built). If the assignment cannot be read the app stays closed too.
class _DeviceGate extends ConsumerWidget {
  const _DeviceGate({required this.child});

  final Widget child;

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    return ref.watch(deviceAssignmentProvider).when(
          data: (final DeviceAssignment device) => device.assigned
              ? child
              : AwaitingAssignmentScreen(terminalId: device.terminalId),
          loading: () => const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          ),
          error: (final _, final _) =>
              const DeviceCheckFailedScreen(),
        );
  }
}
