import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/models/auth_models.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/providers/store_context_provider.dart';
import '../../core/utils/dashboard_access.dart';
import '../../core/utils/pos_access.dart';
import '../../core/utils/register_access.dart';
import '../pos/screens/drawer_permissions.dart';
import '../pos/screens/drawer_registry.dart';

/// Which kind of user is signed in, as far as where the app opens and what the Dashboard shows. Decided from permissions and the server's
/// all-stores flag only; no role name is consulted.
enum AppTier {
  /// May use every store (`allStoresAccess` of `GET /api/auth/me`) and holds a management view: the Global / Store Dashboard with the
  /// store switcher.
  topManagement,

  /// Holds a management view but is locked to one store: the Store Dashboard of that store.
  branchManager,

  /// Holds no management view but may use the Register: lands on the Register.
  staff,

  /// Neither (or signed out).
  none,
}

class AppLanding {
  const AppLanding._();

  static const String home = '/home';
  static const String register = '/pos';
  static const String noAccess = '/no-access';

  static AppTier tierOf(final User? user, {required final bool allStoresAccess}) {
    if (user == null) return AppTier.none;
    if (DashboardAccess.canOpen(user)) return allStoresAccess ? AppTier.topManagement : AppTier.branchManager;
    if (PosAccess.canOpenRegister(user)) return AppTier.staff;
    return AppTier.none;
  }

  /// Where [user] lands after signing in: managers and owners on the Dashboard, staff on the Register. Anyone else lands on the first
  /// page of the drawer they may open (a settings-only administrator, say), and on "No access" when there is none.
  static String landingRoute(final User? user, final AppTier tier) {
    switch (tier) {
      case AppTier.topManagement:
      case AppTier.branchManager:
        return home;
      case AppTier.staff:
        return register;
      case AppTier.none:
        if (user == null) return noAccess;
        for (final String route in DrawerRegistry.routes) {
          if (!DrawerPermissions.everyone.contains(route) &&
              DrawerPermissions.canOpen(
                user,
                route,
                showPosDeviceControls: user.showPosDeviceControls ?? true,
              )) {
            return '/$route';
          }
        }
        return noAccess;
    }
  }
}

/// The signed-in user's tier; follows permission and store-access changes.
final Provider<AppTier> appTierProvider = Provider<AppTier>(
  (final Ref ref) => AppLanding.tierOf(ref.watch(currentUserProvider), allStoresAccess: ref.watch(canSwitchStoreProvider)),
);

/// The route the signed-in user lands on (`/home`, `/pos`, another page they may open, or `/no-access`).
final Provider<String> landingRouteProvider = Provider<String>(
  (final Ref ref) => AppLanding.landingRoute(ref.watch(currentUserProvider), ref.watch(appTierProvider)),
);

/// May a user open a page? The page's drawer rule ([DrawerPermissions.canOpen]), plus one exception: the device setup pages. Settings and
/// the device gate link to them for whoever may see or bind registers, which is wider than their drawer entry (`SHIFTS_REGISTERS_VIEW`), and
/// a manager whose device is not bound yet must always be able to bind it.
class RouteAccess {
  const RouteAccess._();

  static const Set<String> _setupRoutes = <String>{'register-device', 'stores-registers', 'devices'};

  /// [route] with or without the leading slash.
  static bool canOpen(
    final User? user,
    final String route, {
    final bool showPosDeviceControls = true,
  }) {
    final String name = route.startsWith('/') ? route.substring(1) : route;
    if (name == 'offline-sync') {
      return DrawerPermissions.canOpen(user, 'pos', showPosDeviceControls: showPosDeviceControls);
    }
    if (DrawerPermissions.canOpen(user, name, showPosDeviceControls: showPosDeviceControls)) return true;
    if (!_setupRoutes.contains(name)) return false;
    final bool hasAccess = RegisterAccess.canViewRegisters(user) ||
        (name == 'register-device' && RegisterAccess.canSelfRegisterDevice(user));
    if (!hasAccess) return false;
    final bool terminalsEnabled = showPosDeviceControls && (user?.hasModule(ModuleKeys.selfServiceTerminals) ?? false);
    if (name == 'stores-registers') {
      return terminalsEnabled || (user?.hasModule(ModuleKeys.selfServiceBranches) ?? false);
    }
    return terminalsEnabled;
  }
}
