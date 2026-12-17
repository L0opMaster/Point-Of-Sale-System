import 'fixtures/role_permissions.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/config/pos_theme.dart';
import 'package:frontend_flutter_pos/core/providers/connectivity_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/core/widgets/hover_builder.dart';
import 'package:frontend_flutter_pos/features/pos/models/cash_event_model.dart';
import 'package:frontend_flutter_pos/features/pos/models/shift_model.dart';
import 'package:frontend_flutter_pos/features/pos/screens/shift_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/cash_event_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/shift_service.dart';

import 'test_l10n_helper.dart';

class _FakeShiftService extends ShiftService {
  _FakeShiftService() : super(ApiService());

  Shift? current;

  @override
  Future<Shift?> getCurrentShift() async => current;

  @override
  Future<Shift> openShift(double openingCash) async {
    final shift = Shift(
      id: 7,
      status: 'OPEN',
      startTime: DateTime.now(),
      openingFloat: openingCash,
    );
    current = shift;
    return shift;
  }

  @override
  Future<Shift> closeShift(int shiftId, double closingCash) async {
    final closed = Shift(
      id: shiftId,
      status: 'CLOSED',
      startTime: current?.startTime ?? DateTime.now(),
      openingFloat: current?.openingFloat ?? 0,
      closedAt: DateTime.now(),
      closingCash: closingCash,
      expectedCash: closingCash,
      variance: 0,
    );
    // Mirrors the real /api/shifts/current, which only ever returns OPEN
    // shifts — a fresh reload after this would see no active shift.
    current = null;
    return closed;
  }

  @override
  Future<Map<String, dynamic>> getClosePrecheck(int shiftId) async => const {};

  @override
  Future<List<Shift>> getShiftHistory() async => const [];
}

class _FakeCashEventService extends CashEventService {
  @override
  Future<List<CashEvent>> fetchByShift(int shiftId) async => [];

  @override
  Future<CashEvent> createForShift({
    required int shiftId,
    required CashEventType type,
    required double amount,
    String? reason,
  }) =>
      throw UnimplementedError();
}

/// Serves [count] cash events (newest first, "Event 0" .. "Event N-1") one
/// page at a time, like the real backend, and records which pages were asked
/// for.
class _PagedCashEventService extends CashEventService {
  _PagedCashEventService(int count)
      : events = List.generate(
          count,
          (i) => CashEvent(
            id: '$i',
            type: CashEventType.saleCash,
            amount: 1000.0 + i,
            reason: 'Event $i',
            createdAt: DateTime(2026, 9, 21, 12).subtract(Duration(minutes: i)),
          ),
        );

  final List<CashEvent> events;
  final List<int> pagesRequested = [];

  /// When set, every page after the first waits for this to complete — lets
  /// a test look at the screen while the next page is still loading.
  Completer<void>? holdLaterPages;

  @override
  Future<List<CashEvent>> fetchByShift(int shiftId) async => events;

  @override
  Future<List<CashEvent>> fetchPageByShift(
    int shiftId, {
    int page = 0,
    int size = 20,
  }) async {
    pagesRequested.add(page);
    if (page > 0) await holdLaterPages?.future;
    return events.skip(page * size).take(size).toList();
  }

  @override
  Future<CashEvent> createForShift({
    required int shiftId,
    required CashEventType type,
    required double amount,
    String? reason,
  }) =>
      throw UnimplementedError();
}

/// [cashEvents] defaults to no events; [shiftOpen] starts the screen with
/// shift #7 already open (otherwise it shows "No open shift").
Widget _buildScreen({CashEventService? cashEvents, bool shiftOpen = false}) =>
    ProviderScope(
      overrides: [
        currentUserProvider.overrideWithValue(const User(id: 1, email: 'manager@k', fullName: 'Manager', roles: ['MANAGER'], permissions: kManagerPermissions)),
        shiftServiceProvider.overrideWithValue(
          _FakeShiftService()
            ..current = shiftOpen
                ? Shift(
                    id: 7,
                    status: 'OPEN',
                    startTime: DateTime(2026, 9, 21, 9),
                    openingFloat: 0,
                  )
                : null,
        ),
        cashEventServiceProvider
            .overrideWithValue(cashEvents ?? _FakeCashEventService()),
      ],
      child: const MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: ShiftScreen(),
      ),
    );

void main() {
  testWidgets(
      'Open Shift then Close Shift updates the screen immediately, '
      'with no navigation or reload', (tester) async {
    await tester.pumpWidget(_buildScreen());
    await tester.pumpAndSettle();

    expect(find.text('No open shift'), findsOneWidget);
    expect(find.text('Close Shift'), findsNothing);

    // Open a shift.
    await tester.tap(find.widgetWithText(ElevatedButton, 'Open Shift'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Open'));
    await tester.pumpAndSettle();

    expect(find.text('No open shift'), findsNothing);
    expect(find.text('Shift #7'), findsOneWidget);
    expect(find.widgetWithText(ElevatedButton, 'Close Shift'), findsOneWidget);

    // Close it — this is the bug this test guards: the screen used to keep
    // showing the active-shift card (with live Cash In/Out/Close buttons)
    // until the screen was reopened, because it branched on
    // `currentShift == null` instead of `isShiftOpen`.
    await tester.tap(find.widgetWithText(ElevatedButton, 'Close Shift'));
    await tester.pumpAndSettle();
    // The count is never defaulted any more: the cashier must type it.
    expect(tester.widget<TextField>(find.byKey(const ValueKey('close-shift-count'))).controller!.text, isEmpty);
    expect(tester.widget<ElevatedButton>(find.byKey(const ValueKey('close-shift-submit'))).onPressed, isNull);
    await tester.enterText(find.byKey(const ValueKey('close-shift-count')), '0');
    await tester.pumpAndSettle(const Duration(milliseconds: 500));
    // Two "Close Shift" buttons are now on screen: the one that opened the
    // dialog (underneath) and the dialog's own confirm button (on top).
    await tester.tap(find.widgetWithText(ElevatedButton, 'Close Shift').last);
    await tester.pumpAndSettle();

    expect(find.text('No open shift'), findsOneWidget);
    expect(find.text('Shift #7'), findsNothing);
    expect(find.widgetWithText(ElevatedButton, 'Close Shift'), findsNothing);
  });
  group('cash events list', () {
    const orange = Color(0xFFFF9800);
    setUp(() => PosTheme.applyMainColor(orange));
    tearDown(() => PosTheme.applyMainColor(const Color(0xFF009688)));

    Future<TestGesture> mouse(WidgetTester tester) async {
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);
      return gesture;
    }

    testWidgets(
        'pages like the POS catalog: a first page, then the next one as the '
        'list is scrolled to the bottom, until a short page ends it',
        (tester) async {
      final service = _PagedCashEventService(45);
      await tester.pumpWidget(_buildScreen(cashEvents: service, shiftOpen: true));
      await tester.pumpAndSettle();

      // Only the first page was fetched, and only its rows are on screen.
      expect(service.pagesRequested, [0]);
      expect(find.text('Event 0'), findsOneWidget);
      expect(find.text('Event 30'), findsNothing);

      // Scroll to the bottom repeatedly; each arrival extends the list.
      for (var i = 0; i < 15; i++) {
        await tester.drag(find.byType(ListView), const Offset(0, -700));
        await tester.pumpAndSettle();
      }

      // Pages 1 and 2 arrived (the 5-row page 2 was short), and nothing
      // beyond it was requested.
      expect(service.pagesRequested, [0, 1, 2]);
      expect(find.text('Event 44'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets(
        'scrolling to the bottom shows a spinner while the next page loads, '
        'then the new rows', (tester) async {
      final service = _PagedCashEventService(45)
        ..holdLaterPages = Completer<void>();
      await tester.pumpWidget(_buildScreen(cashEvents: service, shiftOpen: true));
      await tester.pumpAndSettle();
      expect(service.pagesRequested, [0]);

      // Stop at the end of page 0 — the request for page 1 goes out and
      // stays pending.
      await tester.dragUntilVisible(
        find.text('Event 19'),
        find.byType(ListView),
        const Offset(0, -300),
      );
      await tester.drag(find.byType(ListView), const Offset(0, -700));
      await tester.pump();
      await tester.pump();

      expect(service.pagesRequested, [0, 1]);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Event 20'), findsNothing);

      // The page arrives: its rows are appended below.
      service.holdLaterPages!.complete();
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(find.text('Event 20'), findsOneWidget);
    });

    testWidgets(
        'a screen tall enough to show a whole page keeps loading pages by '
        'itself — there is nothing to scroll to trigger the next one',
        (tester) async {
      tester.view.physicalSize = const Size(1000, 8000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final service = _PagedCashEventService(45);
      await tester.pumpWidget(_buildScreen(cashEvents: service, shiftOpen: true));
      await tester.pumpAndSettle();

      expect(service.pagesRequested, [0, 1, 2]);
      expect(find.text('Event 44'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('a shift with no events shows the empty message, no spinner',
        (tester) async {
      final service = _PagedCashEventService(0);
      await tester.pumpWidget(_buildScreen(cashEvents: service, shiftOpen: true));
      await tester.pumpAndSettle();

      expect(service.pagesRequested, [0]);
      expect(find.text('No cash events yet'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('a row is highlighted in the main color while hovered',
        (tester) async {
      await tester.pumpWidget(_buildScreen(
          cashEvents: _PagedCashEventService(3), shiftOpen: true));
      await tester.pumpAndSettle();

      Color? rowColor(String reason) => (tester
              .widget<AnimatedContainer>(find
                  .descendant(
                    of: find.ancestor(
                        of: find.text(reason),
                        matching: find.byType(HoverBuilder)),
                    matching: find.byType(AnimatedContainer),
                  )
                  // The highlight is the Stack's first child; the row's own
                  // CircleAvatar builds another AnimatedContainer after it.
                  .first)
              .decoration! as BoxDecoration)
          .color;

      expect(rowColor('Event 1'), Colors.transparent);

      final gesture = await mouse(tester);
      await gesture.moveTo(tester.getCenter(find.text('Event 1')));
      await tester.pumpAndSettle();

      expect(rowColor('Event 1'), orange.withValues(alpha: 0.08));
      // Only the hovered row.
      expect(rowColor('Event 0'), Colors.transparent);

      await gesture.moveTo(const Offset(1, 1));
      await tester.pumpAndSettle();
      expect(rowColor('Event 1'), Colors.transparent);
    });

    testWidgets(
        'Cash In / Cash Out get a main-color border on hover; Close Shift '
        '(already a solid main-color fill) darkens instead', (tester) async {
      await tester.pumpWidget(_buildScreen(shiftOpen: true));
      await tester.pumpAndSettle();

      // `.icon` constructors build private subclasses that `find.byType`
      // (exact runtime type) can't match — hence the predicates.
      Finder button<T extends Widget>(String label) => find.ancestor(
            of: find.text(label),
            matching: find.byWidgetPredicate((w) => w is T),
          );
      Color drawnBorder(Finder button) {
        final material = tester.widget<Material>(
          find.descendant(of: button, matching: find.byType(Material)).first,
        );
        return (material.shape! as OutlinedBorder).side.color;
      }

      final cashIn = button<OutlinedButton>('Cash In');
      final cashOut = button<OutlinedButton>('Cash Out');
      expect(drawnBorder(cashIn), isNot(orange));

      final gesture = await mouse(tester);
      await gesture.moveTo(tester.getCenter(cashIn));
      await tester.pumpAndSettle();
      expect(drawnBorder(cashIn), orange);
      expect(drawnBorder(cashOut), isNot(orange)); // only the hovered one

      await gesture.moveTo(tester.getCenter(cashOut));
      await tester.pumpAndSettle();
      expect(drawnBorder(cashOut), orange);
      expect(drawnBorder(cashIn), isNot(orange));

      final close = tester.widget<ElevatedButton>(
        button<ElevatedButton>('Close Shift'),
      );
      expect(close.style!.overlayColor!.resolve({WidgetState.hovered}),
          Colors.black.withValues(alpha: 0.10));
    });

    testWidgets('shows unsynced offline warning banner in Close Shift dialog when conflicts exist', (tester) async {
      final conn = ConnectivityStatusNotifier(
        healthProbe: () async => true,
        startMonitoring: false,
      )..updateQueueCounts(pendingCount: 0, conflictCount: 2);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(const User(
              id: 1,
              email: 'manager@k',
              fullName: 'Manager',
              roles: ['MANAGER'],
              permissions: kManagerPermissions,
            )),
            shiftServiceProvider.overrideWithValue(
              _FakeShiftService()
                ..current = Shift(
                  id: 7,
                  status: 'OPEN',
                  startTime: DateTime(2026, 9, 21, 9),
                  openingFloat: 0,
                ),
            ),
            cashEventServiceProvider.overrideWithValue(_FakeCashEventService()),
            connectivityStatusProvider.overrideWith((_) => conn),
          ],
          child: const MaterialApp(
            localizationsDelegates: testLocalizationsDelegates,
            supportedLocales: testSupportedLocales,
            home: ShiftScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('close-shift')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('close-shift-offline-warning')), findsOneWidget);
      expect(find.textContaining('2 conflict'), findsOneWidget);
    });
  });
}
