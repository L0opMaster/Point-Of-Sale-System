import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/session_provider.dart';
import 'nav_registry.dart';

/// The page the shell shows (a [NavRegistry] route). It starts on the user's landing page and starts over for each signed-in user - a
/// refresh of the same user's permissions (`/me`) keeps the page (and an open form) where it is; the shell drops a page they lost.
final StateProvider<String?> currentRouteProvider = StateProvider<String?>((ref) {
  ref.watch(currentUserProvider.select((u) => u?.id));
  return NavRegistry.landingFor(ref.read(currentUserProvider));
});

/// What the open form edits (an employee, a role): set together with [currentRouteProvider] by [openForm]; null = a new one.
final StateProvider<Object?> formTargetProvider = StateProvider<Object?>((ref) {
  ref.watch(currentUserProvider.select((u) => u?.id));
  return null;
});

/// Opens the form [route] (a [NavRegistry.formPages] route) for [target], or for a new one.
void openForm(final WidgetRef ref, final String route, [final Object? target]) {
  ref.read(formTargetProvider.notifier).state = target;
  ref.read(currentRouteProvider.notifier).state = route;
}
