import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/me_provider.dart';
import '../../../core/providers/store_context_provider.dart';
import '../app_landing.dart';
import '../screens/no_access_screen.dart';

/// Shows [child] only to a user who may open [route] (see [RouteAccess]) AND when the active store's type enables
/// that module (see [activeStoreFeaturesProvider]); everyone else gets [NoAccessScreen] in its place.
class RouteGuard extends ConsumerWidget {
  const RouteGuard({super.key, required this.route, required this.child});

  final String route;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    // signed out: do not render protected content while navigating back to login
    if (user == null) return const SizedBox.shrink();
    final features = ref.watch(activeStoreFeaturesProvider);
    final showDeviceControls = ref.watch(deviceControlPolicyProvider.select((p) => p.showPosDeviceControls));
    final allowed = RouteAccess.canOpen(user, route, showPosDeviceControls: showDeviceControls) &&
        features.allowsRoute(route);
    return allowed ? child : NoAccessScreen(key: ValueKey('no-access:$route'));
  }
}
