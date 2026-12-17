import 'package:flutter/widgets.dart';

/// Getting back to the Register (the POS screen) from anywhere.
///
/// The Register is not always the app's first page any more: a cashier lands on it (`/pos` is the root), but a manager or owner lands on
/// the Dashboard and opens the Register on top of it (a route named `/pos`). "Back to the register" (after a sale, after resuming a held
/// ticket, from the drawer) therefore pops down to whichever of the two exists, and opens the Register when neither does.
class RegisterNavigation {
  const RegisterNavigation._();

  static const String registerRoute = '/pos';

  /// What the app's first page shows (`/pos`, `/home`, `/no-access`), kept up to date by the landing page. Null means the first page is the
  /// Register, as it was before landing pages existed (and as widget tests that pump a POS scaffold as `home` expect).
  static String? rootRoute;

  static bool get registerIsRoot => rootRoute == null || rootRoute == registerRoute;

  /// True for the route that shows the Register: one pushed as `/pos`, or the first page when that is the Register.
  static bool isRegister(final Route<dynamic> route) =>
      route.settings.name == registerRoute || (route.isFirst && registerIsRoot);

  /// Pops down to the Register, or (when it is not open at all) back to the first page and opens it there. Returns the route that
  /// shows the Register when it was already open, else null.
  static Route<dynamic>? backToRegister(final NavigatorState navigator) {
    Route<dynamic>? register;
    navigator.popUntil((final Route<dynamic> r) {
      if (isRegister(r)) {
        register = r;
        return true;
      }
      return r.isFirst;
    });
    if (register == null) navigator.pushNamed(registerRoute);
    return register;
  }
}
