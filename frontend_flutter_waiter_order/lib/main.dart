import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/config/waiter_theme.dart';
import 'core/models/auth_models.dart';
import 'core/providers/auth_provider.dart';
import 'core/providers/device_status_provider.dart';
import 'core/providers/language_provider.dart';
import 'core/providers/main_color_provider.dart';
import 'core/services/api_service.dart';
import 'l10n/generated/app_localizations.dart';
import 'features/auth/screens/login_screen.dart';
import 'features/device/screens/device_gate_screens.dart';
import 'features/waiter/screens/waiter_home_screen.dart';

void main() {
  runApp(const ProviderScope(child: WaiterOrderApp()));
}

class WaiterOrderApp extends ConsumerWidget {
  const WaiterOrderApp({super.key});

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    // Settings > Main Color: WaiterTheme.primaryGreen is a computed getter
    // (see waiter_theme.dart), not a const — applying it here, right before
    // theme construction, keeps it in sync with the persisted preference
    // shared with the POS/Kitchen Display apps.
    final Color seed = ref.watch(mainColorProvider);
    WaiterTheme.applyMainColor(seed);

    return MaterialApp(
      navigatorKey: _waiterNavigatorKey,
      title: 'KAKNNEA Waiter',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.system,
      theme: WaiterTheme.lightTheme,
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

/// Routes to the login screen or the waiter home screen based on
/// `authProvider` — same gate pattern as the POS/Kitchen Display apps'
/// root widget. Every other screen (table selection, product/category
/// browsing, cart, order tickets) is reached by pushing from
/// `WaiterHomeScreen`.
class _AuthGate extends ConsumerStatefulWidget {
  const _AuthGate();

  @override
  ConsumerState<_AuthGate> createState() => _AuthGateState();
}

final GlobalKey<NavigatorState> _waiterNavigatorKey = GlobalKey<NavigatorState>();

class _AuthGateState extends ConsumerState<_AuthGate> {
  bool _sessionChecked = false;

  @override
  void initState() {
    super.initState();
    ApiService.onUnauthorized = () {
      ref.read(authProvider.notifier).logout();
      _waiterNavigatorKey.currentState?.popUntil((final Route<dynamic> r) => r.isFirst);
    };
    ApiService.onDeviceTerminated = () {
      ref.read(deviceRevokedProvider.notifier).state = true;
      _waiterNavigatorKey.currentState?.popUntil((final Route<dynamic> r) => r.isFirst);
    };
    ApiService.onDeviceUnassigned = () {
      ref.invalidate(deviceAssignmentProvider);
      _waiterNavigatorKey.currentState?.popUntil((final Route<dynamic> r) => r.isFirst);
    };
    ApiService.onModuleDisabled = () {
      unawaited(ref.read(authProvider.notifier).refreshMe());
    };
    ApiService.resolveStoreId = () {
      return ref.read(deviceAssignmentProvider).valueOrNull?.storeId;
    };
  }

  @override
  void dispose() {
    ApiService.onUnauthorized = null;
    ApiService.onDeviceTerminated = null;
    ApiService.onDeviceUnassigned = null;
    ApiService.onModuleDisabled = null;
    ApiService.resolveStoreId = null;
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
        ? const _DeviceGate(child: WaiterHomeScreen())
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
