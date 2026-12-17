// The Notifications, Customer Display and Phone scanner dialogs follow the
// configurable main color through their header: the bar is the main color, and
// the title icons (bell + refresh, TV, phone) take the header's text color. An
// icon with a fixed color would stay green or black with a blue main color, and
// the main color itself would disappear against the bar.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend_flutter_pos/core/config/pos_theme.dart';
import 'package:frontend_flutter_pos/core/widgets/dialog_header.dart';
import 'package:frontend_flutter_pos/features/pos/providers/order_notifications_provider.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/order_notifications_button.dart';

import 'test_l10n_helper.dart';

const _orange = Color(0xFFFF9800);

class _SeededNotifier extends OrderNotificationsNotifier {
  _SeededNotifier(super.ref)
      : super(eventsOverride: const Stream.empty()) {
    state = const OrderNotificationsState();
  }
}

Color? _iconColor(WidgetTester tester, IconData icon) {
  final finder = find.descendant(of: find.byType(DialogHeader), matching: find.byIcon(icon));
  return tester.widget<Icon>(finder).color ?? IconTheme.of(tester.element(finder)).color;
}

Color? _barColor(WidgetTester tester) => tester
    .widget<Container>(find.descendant(of: find.byType(DialogHeader), matching: find.byType(Container)).first)
    .color;

void main() {
  tearDown(() => PosTheme.applyMainColor(const Color(0xFF009688)));

  group('Notifications dialog', () {
    Future<void> openDialog(WidgetTester tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          orderNotificationsProvider
              .overrideWith((ref) => _SeededNotifier(ref)),
        ],
        child: MaterialApp(
          theme: PosTheme.lightTheme,
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: Scaffold(
            appBar: AppBar(actions: const [OrderNotificationsButton()]),
          ),
        ),
      ));
      await tester.tap(find.byIcon(Icons.notifications_none));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
    }

    testWidgets('the bar is the main color, and the bell and refresh read on it',
        (tester) async {
      PosTheme.applyMainColor(_orange);
      await openDialog(tester);

      final Color onBar = PosTheme.onPrimaryOf(_orange);
      expect(_barColor(tester), _orange);
      expect(_iconColor(tester, Icons.notifications_none), onBar);
      expect(_iconColor(tester, Icons.refresh), onBar);
    });

    testWidgets('and follow it when it changes', (tester) async {
      const blue = Color(0xFF007BFF);
      PosTheme.applyMainColor(blue);
      await openDialog(tester);

      expect(_barColor(tester), blue);
      expect(_iconColor(tester, Icons.refresh), PosTheme.onPrimaryOf(blue));
    });
  });

  // Opening the Customer Display / Phone scanner dialogs starts a live
  // WebSocket session through a relay client the widget creates itself (no
  // seam to fake it), so they can't be pumped in a widget test. Their title
  // icons are guarded at the source instead: handed to the header as plain
  // icons, which take its color, never built with a color of their own.
  group('Customer Display and Phone scanner dialogs (source guard)', () {
    void headerIcon(String path, String icon) {
      final source = File(path).readAsStringSync();
      expect(source, contains('HeaderedAlertDialog('));
      expect(source, contains('icon: Icons.$icon,'), reason: path);
      expect(source, isNot(contains('Icons.$icon, color')), reason: path);
    }

    test('the TV icon is the header\'s', () => headerIcon(
        'lib/features/pos/widgets/customer_display_status_button.dart', 'tv'));

    test('the phone icon is the header\'s', () => headerIcon(
        'lib/features/pos/widgets/phone_scanner_receiver_button.dart',
        'phone_android'));
  });
}
