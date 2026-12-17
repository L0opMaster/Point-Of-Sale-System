import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/auth/session_provider.dart';
import 'core/l10n/locale_provider.dart';
import 'core/stores/store_theme.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/login_screen.dart';
import 'features/shell/admin_router.dart';
import 'features/shell/web_shell.dart';
import 'l10n/generated/app_localizations.dart';

void main() => runApp(const ProviderScope(child: AdminPanelApp()));

/// KAKNNEA back-office admin panel (Flutter Web), the successor of the retired Angular panel.
class AdminPanelApp extends ConsumerStatefulWidget {
  const AdminPanelApp({super.key});

  @override
  ConsumerState<AdminPanelApp> createState() => _AdminPanelAppState();
}

class _AdminPanelAppState extends ConsumerState<AdminPanelApp> {
  static const AdminRouteInformationParser _parser = AdminRouteInformationParser();
  late final AdminRouterDelegate _delegate = AdminRouterDelegate(ref: ref, rootChild: const AuthGate());

  @override
  void dispose() {
    _delegate.dispose();
    super.dispose();
  }

  @override
  Widget build(final BuildContext context) => MaterialApp.router(
        title: 'KAKNNEA Admin',
        debugShowCheckedModeBanner: false,
        locale: ref.watch(adminLocaleProvider),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('km')],
        theme: appTheme(ref.watch(themeColorProvider)),
        routeInformationParser: _parser,
        routerDelegate: _delegate,
      );
}

/// The saved session is read first (a page reload keeps the user signed in), then the sign-in page or the shell.
class AuthGate extends ConsumerWidget {
  const AuthGate({super.key});

  @override
  Widget build(final BuildContext context, final WidgetRef ref) => ref.watch(sessionProvider).when(
        loading: () => const Scaffold(body: Center(child: CircularProgressIndicator(key: ValueKey('session-restoring')))),
        error: (_, _) => const LoginScreen(),
        data: (user) => user == null ? const LoginScreen() : const WebShell(),
      );
}
