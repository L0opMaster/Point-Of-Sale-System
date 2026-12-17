import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/features/pos/services/credit_collection_service.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/credit_collection_dialog.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Stands in for the backend: Sale A owes 100,000 and Sale B owes 200,000.
/// The allocation (oldest first) is the backend's; the dialog only shows it.
class _FakeCollections implements CreditCollectionService {
  final List<String> calls = [];
  static const owed = 300000.0;

  @override
  Future<CollectionPreview> preview(int customerId, double amount) async {
    calls.add('preview $amount');
    if (amount > owed) {
      return CollectionPreview(
        valid: false,
        message: 'too much',
        outstandingBefore: owed,
        outstandingAfter: 0,
        amountUnallocated: amount - owed,
        allocations: const [],
      );
    }
    final a = amount < 100000 ? amount : 100000.0;
    final b = amount - a;
    return CollectionPreview(
      valid: true,
      outstandingBefore: owed,
      outstandingAfter: owed - amount,
      allocations: [
        CollectionAllocation(
          targetType: 'SALE',
          invoiceNumber: 'INV-A',
          outstandingBefore: 100000,
          allocatedAmount: a,
          outstandingAfter: 100000 - a,
        ),
        if (b > 0)
          CollectionAllocation(
            targetType: 'SALE',
            invoiceNumber: 'INV-B',
            outstandingBefore: 200000,
            allocatedAmount: b,
            outstandingAfter: 200000 - b,
          ),
      ],
    );
  }

  @override
  Future<CollectionResult> collect(
    int customerId, {
    required double amount,
    required String paymentMethod,
    required String idempotencyKey,
    String? notes,
  }) async {
    calls.add('collect $amount $paymentMethod $idempotencyKey');
    return CollectionResult(
      paymentId: 1,
      amountCollected: amount,
      outstandingAfter: owed - amount,
    );
  }
}

Future<(_FakeCollections, AppLocalizations)> _open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(800, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final fake = _FakeCollections();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [creditCollectionServiceProvider.overrideWithValue(fake)],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showCreditCollectionDialog(
                context,
                customerId: 7,
                outstanding: _FakeCollections.owed,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return (fake, AppLocalizations.of(tester.element(find.byType(AlertDialog))));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
      '150,000 against two open sales settles the first and part of the second',
      (
    tester,
  ) async {
    final (fake, _) = await _open(tester);

    await tester.enterText(
        find.byKey(const ValueKey('collection-amount')), '150000');
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('allocation-INV-A')), findsOneWidget);
    expect(find.byKey(const ValueKey('allocation-INV-B')), findsOneWidget);
    expect(find.textContaining('100,000'), findsWidgets); // A, fully paid
    expect(find.textContaining('50,000'), findsWidgets); // B part
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('collection-after'))).data,
      contains('150,000'),
    ); // AR left
    expect(fake.calls.where((c) => c.startsWith('collect')), isEmpty);
  });

  testWidgets('Collect sends one payment with an idempotency key',
      (tester) async {
    final (fake, _) = await _open(tester);
    await tester.enterText(
        find.byKey(const ValueKey('collection-amount')), '150000');
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('collection-confirm')));
    await tester.pumpAndSettle();

    final collects = fake.calls.where((c) => c.startsWith('collect')).toList();
    expect(collects, hasLength(1));
    expect(collects.single, contains('150000.0 CASH pos-'));
    expect(find.byType(AlertDialog), findsNothing); // closed on success
  });

  testWidgets('more than the customer owes is refused and cannot be submitted',
      (
    tester,
  ) async {
    final (fake, _) = await _open(tester);

    await tester.enterText(
        find.byKey(const ValueKey('collection-amount')), '350000');
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('collection-invalid')), findsOneWidget);
    final confirm = tester
        .widget<FilledButton>(find.byKey(const ValueKey('collection-confirm')));
    expect(confirm.onPressed, isNull);
    expect(fake.calls.where((c) => c.startsWith('collect')), isEmpty);
  });

  testWidgets('nothing can be collected before an amount is entered',
      (tester) async {
    await _open(tester);
    final confirm = tester
        .widget<FilledButton>(find.byKey(const ValueKey('collection-confirm')));
    expect(confirm.onPressed, isNull);
  });
}
