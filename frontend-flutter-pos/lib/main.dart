import 'dart:async';
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_routes.dart';
import 'core/config/app_config.dart';
import 'core/config/pos_theme.dart';
import 'core/models/auth_models.dart';
import 'core/navigation/app_navigation_keys.dart';
import 'core/providers/auth_provider.dart';
import 'core/providers/connectivity_provider.dart';
import 'core/providers/device_register_provider.dart';
import 'core/utils/permissions.dart';
import 'core/utils/pos_access.dart';
import 'core/sync/bootstrap_sync_service.dart';
import 'core/sync/outbox_sync_worker.dart';
import 'core/providers/language_provider.dart';
import 'core/providers/main_color_provider.dart';
import 'core/providers/me_provider.dart';
import 'core/services/approval_coordinator.dart';
import 'core/widgets/approval_dialog.dart';
import 'core/providers/store_theme_provider.dart';
import 'core/providers/theme_provider.dart';
import 'core/services/api_service.dart';
import 'core/services/offline_pin_store.dart';
import 'core/startup/startup_bootstrap.dart';
import 'core/utils/khmer_text_scaler.dart';
import 'features/auth/screens/login_screen.dart';
import 'features/home/widgets/route_guard.dart';
import 'features/pos/providers/catalog_refresh_provider.dart';
import 'features/pos/providers/order_notifications_provider.dart';
import 'features/pos/providers/qr_order_events_provider.dart';
import 'features/pos/screens/offline_sync_screen.dart';
import 'features/pos/screens/pos_screen.dart';
import 'features/pos/services/printing/khmer_pdf_font.dart';
import 'features/pos/widgets/device_binding_gate.dart';
import 'l10n/generated/app_localizations.dart';

Future<void> main() async {
  final log = StartupLog.openNextToExe();
  log.info('=== KAKNNEA POS startup session ===');
  log.info('executable: ${kIsWeb ? 'web' : Platform.resolvedExecutable}');
  log.info('os: ${kIsWeb ? 'web' : Platform.operatingSystemVersion}');
  // Every error, even one nobody caught, goes to startup_log.txt (and the app keeps running).
  await runZonedGuarded<Future<void>>(() async {
    try {
      log.step('initializing Flutter engine binding');
      WidgetsFlutterBinding.ensureInitialized();
      FlutterError.onError = (final FlutterErrorDetails d) {
        log.error('Flutter error', d.exception, d.stack);
        FlutterError.presentError(d);
      };
      PlatformDispatcher.instance.onError = (final Object e, final StackTrace s) {
        log.error('uncaught error', e, s);
        return true;
      };
      log.step('engine binding ready');
      await StartupBootstrap.step<void>(log, 'AppConfig', AppConfig.initialize);
      // A settings file damaged by a power cut is moved aside first, so reading it cannot stop the app.
      await StartupBootstrap.step<void>(log, 'checking the settings file', () => StartupBootstrap.repairPreferences(log));
      // OFFLINE: pre-warm the SharedPreferences singleton so the reads at startup (session check, cart, table) are instant. If it fails
      // the app still opens; the screens then read it again on demand.
      await StartupBootstrap.step<void>(log, 'loading SharedPreferences', SharedPreferences.getInstance);
      unawaited(_prewarmPrinting());
      log.step('all pre-frame steps completed');
      runApp(const ProviderScope(child: PosApp()));
      log.step('runApp() called, waiting for first frame');
      WidgetsBinding.instance.addPostFrameCallback((_) => log.step('first frame rendered'));
    } catch (e, s) {
      log.error('startup failed', e, s);
      runApp(StartupBootstrap.errorApp(e, log));
    }
  }, (final Object e, final StackTrace s) => log.error('uncaught async error', e, s));
}

Future<void> _prewarmPrinting() async {
  try {
    await KhmerPdfFont.loadTheme();
    await CapabilityProfile.load();
  } catch (_) {
    // Printing must still work on demand even if this prewarm fails —
    // loadTheme()/load() simply run again the first time a real print
    // needs them.
  }
}

class PosApp extends ConsumerStatefulWidget {
  const PosApp({super.key});

  @override
  ConsumerState<PosApp> createState() => _PosAppState();
}

class _PosAppState extends ConsumerState<PosApp> {
  @override
  void initState() {
    super.initState();
    // Wire global ApiService & ApprovalCoordinator callbacks once at mount (not on every build()).
    ApiService.onUnauthorized = () {
      final isOffline = ref.read(authProvider.notifier).isOfflineSession;
      final forcedRevoke = ref.read(sessionEndedNoticeProvider) || ref.read(deviceRevokedProvider);
      if (isOffline && !forcedRevoke) {
        ref.read(connectivityStatusProvider.notifier).updateQueueCounts(reauthRequired: true);
        return;
      }
      ref.read(authProvider.notifier).logout();
      appNavigatorKey.currentState?.popUntil((final Route<dynamic> r) => r.isFirst);
    };
    ApiService.onDeferredUnauthorized = () {
      ref.read(connectivityStatusProvider.notifier).updateQueueCounts(reauthRequired: true);
    };
    ApiService.onSessionRevoked = () {
      ref.read(sessionEndedNoticeProvider.notifier).state = true;
      appNavigatorKey.currentState?.popUntil((final Route<dynamic> r) => r.isFirst);
    };
    ApiService.onDeviceTerminated = () {
      ref.read(deviceRevokedProvider.notifier).state = true;
      unawaited(OfflinePinStore.instance.clearAll());
      appNavigatorKey.currentState?.popUntil((final Route<dynamic> r) => r.isFirst);
    };
    ApiService.onForbidden = () => ref.read(permissionSyncProvider).refreshNow();
    ApprovalCoordinator.prompt = showApprovalDialogOnRoot;
    ApiService.onRegisterMismatch =
        () => ref.read(deviceRegisterProvider.notifier).refresh();
  }

  @override
  void dispose() {
    ApiService.onUnauthorized = null;
    ApiService.onDeferredUnauthorized = null;
    ApiService.onSessionRevoked = null;
    ApiService.onDeviceTerminated = null;
    ApiService.onForbidden = null;
    ApiService.onRegisterMismatch = null;
    ApprovalCoordinator.prompt = null;
    super.dispose();
  }

  @override
  Widget build(final BuildContext context) {
    final authState = ref.watch(authProvider);

    // Which register this POS device is bound to: loaded once after login or
    // session restore, kept alive for the whole session (read, not watched, so
    // the app root does not rebuild when it changes).
    ref.read(deviceRegisterProvider);

    // Settings > Main Color: PosTheme.primaryGreen/Dark/Light are computed
    // getters (see pos_theme.dart), not consts — every existing call site
    // across the app reading them picks up this value with no other wiring
    // needed. Applying it here, right before theme construction, on every
    // build (this widget already rebuilds on provider change via the
    // ref.watch below) keeps PosTheme's mutable field and the provider's
    // persisted state in sync with a single, one-directional write.
    // The store's own colour (store_theme_provider.dart) wins over the device's choice when the store has set one.
    PosTheme.applyMainColor(ref.watch(effectiveMainColorProvider));
    final isKhmer = ref.watch(appLanguageProvider).isKhmer;

    return MaterialApp(
      title: 'KAKNNEA POS',
      navigatorKey: appNavigatorKey,
      scaffoldMessengerKey: appScaffoldMessengerKey,
      debugShowCheckedModeBanner: false,
      theme: PosTheme.lightTheme,
      darkTheme: PosTheme.darkTheme,
      themeMode: ref.watch(themeModeProvider).value,
      locale: ref.watch(appLanguageProvider).toLocale(),
      // Khmer text ~2-3px larger app-wide (see khmer_text_scaler.dart) —
      // applied on top of the platform's existing text-scale setting, and
      // scoped to the Flutter widget tree only, so it can never reach
      // receipt/PDF/thermal print output (a completely separate
      // package:pdf rendering path with its own literal font sizes).
      builder: (context, child) => _PosSessionKeepAlive(
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: khmerAwareTextScaler(
              MediaQuery.of(context).textScaler,
              isKhmer: isKhmer,
            ),
          ),
          child: child!,
        ),
      ),
      supportedLocales: const [Locale('en'), Locale('km')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routes: <String, WidgetBuilder>{
        '/login': (context) => const LoginScreen(),
        '/offline-sync': (context) =>
            const RouteGuard(route: '/offline-sync', child: OfflineSyncScreen()),
        // The cart and the shift controls stay closed to a device that is not bound to a register (see DeviceBindingGate). A manager opens
        // it over the Dashboard; who may not use the Register at all gets "No access".
        '/pos': (final BuildContext context) =>
            const RouteGuard(route: '/pos', child: DeviceBindingGate(child: PosScreen())),
      },
      // Every other page opens inside DrawerShell, which gives it the drawer; a page the user may not open (DrawerPermissions.canOpen)
      // opens on "No access" instead.
      onGenerateRoute: (final RouteSettings settings) =>
          generateShellRoute(settings, ref.read(currentUserProvider)),
      // Signed in: the landing page - the Register for staff, the Dashboard for managers and owners (see LandingRoot).
      home: authState.maybeWhen(
        data: (final User? user) => user != null ? const LandingRoot() : const LoginScreen(),
        orElse: () => const LoginScreen(),
      ),
    );
  }
}

/// Keeps background live feeds & permission sync alive without rebuilding the root MaterialApp.
class _PosSessionKeepAlive extends ConsumerWidget {
  const _PosSessionKeepAlive({required this.child});
  final Widget child;

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    ref.watch(permissionSyncLifecycleProvider);
    ref.watch(qrOrderEventsProvider);
    ref.watch(orderNotificationsProvider);
    ref.watch(catalogRefreshProvider);
    final worker = ref.watch(outboxSyncWorkerProvider);
    ref.listen<AsyncValue<User?>>(authProvider, (final prev, final next) {
      final user = next.valueOrNull;
      final canBootstrap = !kIsWeb &&
          user != null &&
          Permissions.hasAny(
            user,
            const <String>[
              PosAccess.registerView,
              PosAccess.registerSell,
              PosAccess.registerPay,
            ],
          );
      if (canBootstrap && prev?.valueOrNull?.id != user.id && !ref.read(authProvider.notifier).isOfflineSession) {
        ref.read(connectivityStatusProvider.notifier).updateQueueCounts(reauthRequired: false);
        unawaited(
          worker.drainNow().then((_) => ref.read(bootstrapSyncServiceProvider).syncNow()),
        );
      } else if (!kIsWeb && user != null && !ref.read(authProvider.notifier).isOfflineSession && prev?.valueOrNull == null) {
        ref.read(connectivityStatusProvider.notifier).updateQueueCounts(reauthRequired: false);
      }
    });
    return child;
  }
}
