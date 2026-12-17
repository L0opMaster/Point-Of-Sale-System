import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/auth_models.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/providers/me_provider.dart';
import '../../core/utils/dashboard_access.dart';
import '../../core/utils/pos_access.dart';

/// Which kind of user is signed in, as far as where the app opens and what the Dashboard shows - the same rules as the POS app
/// (`frontend-flutter-pos/lib/features/home/app_landing.dart`). Decided from permissions and the server's all-stores flag only; no role
/// name is consulted.
enum AppTier {
  /// May use every store (`allStoresAccess` of `GET /api/auth/me`) and holds a management view: the Global / Store Dashboard, with
  /// "All stores" in the store switcher.
  topManagement,

  /// Holds a management view but is locked to their own store(s): the Store Dashboard.
  branchManager,

  /// Holds no management view but may use the Register: lands on the Register.
  staff,

  /// Neither (or signed out).
  none,
}

class AppLanding {
  const AppLanding._();

  /// The Home tab (the Dashboard).
  static const String home = '/home';

  /// The Register tab.
  static const String register = '/pos';

  /// The More tab: every other area, and Logout. It is where someone with neither of the two above lands (a settings-only
  /// administrator), and it is always there.
  static const String more = '/more';

  static AppTier tierOf(final User? user, {required final bool allStoresAccess}) {
    if (user == null) return AppTier.none;
    if (DashboardAccess.canOpen(user)) return allStoresAccess ? AppTier.topManagement : AppTier.branchManager;
    if (PosAccess.canOpenRegister(user)) return AppTier.staff;
    return AppTier.none;
  }

  /// Managers and owners land on the Dashboard, staff on the Register, anyone else on More.
  static String landingRoute(final AppTier tier) => switch (tier) {
        AppTier.topManagement || AppTier.branchManager => home,
        AppTier.staff => register,
        AppTier.none => more,
      };
}

/// The signed-in user's tier; follows permission and store-access changes.
final Provider<AppTier> appTierProvider = Provider<AppTier>(
  (final Ref ref) => AppLanding.tierOf(
    ref.watch(currentUserProvider),
    allStoresAccess: ref.watch(storePolicyProvider.select((p) => p.allStoresAccess)),
  ),
);

/// The tab the signed-in user lands on (`/home`, `/pos` or `/more`).
final Provider<String> landingRouteProvider = Provider<String>(
  (final Ref ref) => AppLanding.landingRoute(ref.watch(appTierProvider)),
);
