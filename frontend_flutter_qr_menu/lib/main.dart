import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

import 'core/providers/language_provider.dart';
import 'l10n/generated/app_localizations.dart';
import 'router/app_router.dart';

void main() {
  // Without this, go_router falls back to hash URLs (`/#/table/:token`) on
  // web — the plain `{menuBaseUrl}/table/{qrToken}` URL encoded into every
  // table's QR code (see table_qr_screen.dart in the POS app) would 404.
  usePathUrlStrategy();
  runApp(const ProviderScope(child: QrMenuApp()));
}

/// Root widget for the customer-facing QR table-ordering web app. Opened
/// directly from a scanned QR code URL (`/table/:token`) — see
/// `router/app_router.dart` for the full route table.
class QrMenuApp extends ConsumerWidget {
  const QrMenuApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(goRouterProvider);
    final language = ref.watch(appLanguageProvider);

    return MaterialApp.router(
      title: 'QR Menu',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.system,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF009CBD),
        fontFamilyFallback: const ['NotoSansKhmer'],
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorSchemeSeed: const Color(0xFF009CBD),
        brightness: Brightness.dark,
        fontFamilyFallback: const ['NotoSansKhmer'],
        useMaterial3: true,
      ),
      locale: language.toLocale(),
      supportedLocales: const [Locale('en'), Locale('km')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: router,
    );
  }
}
