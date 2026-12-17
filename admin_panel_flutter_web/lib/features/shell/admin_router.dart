import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import 'nav_registry.dart';
import 'nav_state.dart';

/// Maps between browser URLs (`/<route>`) and [NavRegistry] route names.
///
/// Unknown paths and `/` resolve to `''` (meaning "the signed-in user's landing page").
class AdminRouteInformationParser extends RouteInformationParser<String> {
  const AdminRouteInformationParser();

  @override
  Future<String> parseRouteInformation(final RouteInformation routeInformation) {
    final String raw = routeInformation.uri.path.replaceAll(RegExp('^/+|/+\$'), '');
    if (raw.isEmpty) return SynchronousFuture<String>('');
    return SynchronousFuture<String>(NavRegistry.entryOf(raw) != null ? raw : '');
  }

  @override
  RouteInformation restoreRouteInformation(final String configuration) =>
      RouteInformation(uri: Uri(path: configuration.isEmpty ? '/' : '/$configuration'));
}

/// Keeps Flutter's browser URL & history stack in sync with [currentRouteProvider]:
/// - Clicking sidebar links, dashboard tiles, or forms updates the browser URL (`/#/<route>`) and pushes history.
/// - Browser Back / Forward updates [currentRouteProvider].
/// - Page reload (`F5`) restores the requested URL once the saved session finishes loading (subject to the user's permissions).
class AdminRouterDelegate extends RouterDelegate<String>
    with ChangeNotifier, PopNavigatorRouterDelegateMixin<String> {
  AdminRouterDelegate({required this.ref, required this.rootChild}) {
    _routeSub = ref.listenManual<String?>(currentRouteProvider, (_, _) => notifyListeners());
    _sessionSub = ref.listenManual<AsyncValue<AdminUser?>>(sessionProvider, (_, next) {
      final AdminUser? user = next.valueOrNull;
      if (user != null && _pendingUrlRoute.isNotEmpty) {
        final String target = _pendingUrlRoute;
        _pendingUrlRoute = '';
        if (NavRegistry.entryOf(target)?.visibleTo(user) ?? false) {
          // Apply the deep-linked / reloaded route right after session restoration.
          Future<void>.microtask(() {
            if (_disposed) return;
            ref.read(currentRouteProvider.notifier).state = target;
          });
        }
      } else if (!next.isLoading && user == null) {
        _pendingUrlRoute = '';
      }
      notifyListeners();
    });
  }

  final WidgetRef ref;
  final Widget rootChild;

  @override
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  late final ProviderSubscription<String?> _routeSub;
  late final ProviderSubscription<AsyncValue<AdminUser?>> _sessionSub;
  String _pendingUrlRoute = '';
  bool _disposed = false;

  @override
  String get currentConfiguration {
    final AsyncValue<AdminUser?> session = ref.read(sessionProvider);
    if (session.isLoading) return _pendingUrlRoute;
    final AdminUser? user = session.valueOrNull;
    if (user == null) return '';
    final String? requested = ref.read(currentRouteProvider);
    if (requested != null && (NavRegistry.entryOf(requested)?.visibleTo(user) ?? false)) {
      return requested;
    }
    return NavRegistry.landingFor(user) ?? '';
  }

  @override
  Future<void> setNewRoutePath(final String configuration) {
    final AsyncValue<AdminUser?> session = ref.read(sessionProvider);
    final AdminUser? user = session.valueOrNull;
    if (session.isLoading || user == null) {
      _pendingUrlRoute = configuration;
      return SynchronousFuture<void>(null);
    }
    final String? target = configuration.isNotEmpty && (NavRegistry.entryOf(configuration)?.visibleTo(user) ?? false)
        ? configuration
        : NavRegistry.landingFor(user);
    if (ref.read(currentRouteProvider) != target) {
      ref.read(currentRouteProvider.notifier).state = target;
    }
    return SynchronousFuture<void>(null);
  }

  @override
  Widget build(final BuildContext context) => Navigator(
        key: navigatorKey,
        pages: [
          MaterialPage<void>(key: const ValueKey('admin-root-page'), child: rootChild),
        ],
        onDidRemovePage: (_) {},
      );

  @override
  void dispose() {
    _disposed = true;
    _routeSub.close();
    _sessionSub.close();
    super.dispose();
  }
}
