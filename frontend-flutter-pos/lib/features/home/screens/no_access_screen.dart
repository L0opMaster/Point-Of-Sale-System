import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/navigation/register_navigation.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../pos/screens/drawer_shell.dart';
import '../app_landing.dart';

/// Shown instead of a page the user may not open, and as the landing page of a user who may open nothing at all. Inside the drawer shell
/// the menu stays available; it offers the user's own start page when they have one, and Logout.
class NoAccessScreen extends ConsumerWidget {
  const NoAccessScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final landing = ref.watch(landingRouteProvider);
    final hasStart = landing != AppLanding.noAccess;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.noAccessTitle)),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.lock_outline, size: 56, color: PosTheme.textHintOf(context)),
                  const SizedBox(height: 16),
                  Text(l10n.noAccessTitle, textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 8),
                  Text(
                    hasStart ? l10n.noAccessBody : l10n.noAccessNothingBody,
                    key: const ValueKey('no-access-body'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: PosTheme.textSecondaryOf(context)),
                  ),
                  const SizedBox(height: 24),
                  if (hasStart)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: FilledButton.icon(
                        key: const ValueKey('no-access-go-start'),
                        icon: const Icon(Icons.home_outlined),
                        label: Text(l10n.noAccessGoToStart),
                        onPressed: () => _goTo(context, landing),
                      ),
                    ),
                  TextButton.icon(
                    key: const ValueKey('no-access-logout'),
                    icon: const Icon(Icons.logout_rounded),
                    label: Text(l10n.authLogout),
                    style: TextButton.styleFrom(foregroundColor: PosTheme.errorRed),
                    onPressed: () async {
                      final navigator = Navigator.of(context);
                      await ref.read(authProvider.notifier).logout();
                      if (!navigator.mounted) return;
                      navigator.pushNamedAndRemoveUntil('/login', (route) => false);
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static void _goTo(BuildContext context, String route) {
    final navigator = Navigator.of(context);
    if (route == RegisterNavigation.registerRoute) {
      RegisterNavigation.backToRegister(navigator);
      return;
    }
    final shell = DrawerShellScope.maybeOf(context);
    if (shell != null) {
      shell.show(route);
    } else {
      navigator.pushNamed(route);
    }
  }
}
