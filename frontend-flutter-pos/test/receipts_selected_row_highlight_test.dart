// Tapping a ticket in the Receipts screen's Ticket-tab list should mark
// that row as the active one — a PosTheme.primaryGreen border, no fill (a
// translucent fill on a Material 3 Card compounds with the Card's own
// automatic elevation-based surface tint instead of rendering as the flat
// color it's given, which read as a muddy/dull tint) — instead of every
// row looking identical regardless of which one is shown on the right.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/config/pos_theme.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/screens/receipts_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/sale_service.dart';

import 'test_l10n_helper.dart';

class _FakeSaleService extends SaleService {
  _FakeSaleService() : super(ApiService());

  final List<SaleResponse> allSales = [
    SaleResponse(
        id: 1,
        invoiceNumber: 'SR-1',
        status: 'PAID',
        grandTotal: 10,
        paidAmount: 10),
    SaleResponse(
        id: 2,
        invoiceNumber: 'SR-2',
        status: 'PAID',
        grandTotal: 20,
        paidAmount: 20),
  ];

  @override
  Future<List<SaleResponse>> getActiveShiftSales({
    String status = 'PAID',
    int? page,
    int? size,
  }) async =>
      allSales;

  @override
  Future<List<SaleResponse>> listSales({String? query, String? status, DateTime? dateFrom, DateTime? dateTo}) async =>
      allSales;

  @override
  Future<Map<String, dynamic>> getReceipt(int saleId) async => {
        'saleId': saleId,
        'status': allSales.firstWhere((s) => s.id == saleId).status,
      };
}

/// The Card ancestor of the row displaying [text] — same lookup shape as
/// tapping the row (find its label, walk up to the Card that draws its
/// border/fill).
Card _cardFor(WidgetTester tester, String text) => tester.widget<Card>(
      find.ancestor(of: find.text(text), matching: find.byType(Card)).first,
    );

bool _hasMainColorBorder(Card card) {
  final shape = card.shape as RoundedRectangleBorder;
  return shape.side.color == PosTheme.primaryGreen && shape.side.width == 2;
}

/// No row ever gets a fill — the selected state is border-only (a
/// translucent fill compounded with the Card's own Material 3 surface
/// tint instead of rendering flat — see the file-level doc comment).
bool _hasNoFill(Card card) => card.color == null;

InkWell _inkWellFor(WidgetTester tester, String text) => tester.widget<InkWell>(
      find.ancestor(of: find.text(text), matching: find.byType(InkWell)).first,
    );

void main() {
  Widget buildScreen(_FakeSaleService service) => ProviderScope(
        overrides: [saleServiceProvider.overrideWithValue(service)],
        child: MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: const ReceiptsScreen(),
        ),
      );

  testWidgets(
      'the tapped ticket gets the main-color selected border, no fill; the '
      'other one gets neither', (tester) async {
    final service = _FakeSaleService();
    await tester.pumpWidget(buildScreen(service));
    await tester.pumpAndSettle();

    // Neither row is selected before anything is tapped — and no row ever
    // gets a fill.
    expect(_hasMainColorBorder(_cardFor(tester, 'SR-1')), isFalse);
    expect(_hasMainColorBorder(_cardFor(tester, 'SR-2')), isFalse);
    expect(_hasNoFill(_cardFor(tester, 'SR-1')), isTrue);
    expect(_hasNoFill(_cardFor(tester, 'SR-2')), isTrue);

    await tester.tap(find.text('SR-1'));
    await tester.pumpAndSettle();

    expect(_hasMainColorBorder(_cardFor(tester, 'SR-1')), isTrue);
    expect(_hasMainColorBorder(_cardFor(tester, 'SR-2')), isFalse);
    // Selection never adds a fill — only the border changes.
    expect(_hasNoFill(_cardFor(tester, 'SR-1')), isTrue);
    expect(_hasNoFill(_cardFor(tester, 'SR-2')), isTrue);

    // Tapping the other ticket moves the highlight, not adds to it.
    await tester.tap(find.text('SR-2'));
    await tester.pumpAndSettle();

    expect(_hasMainColorBorder(_cardFor(tester, 'SR-1')), isFalse);
    expect(_hasMainColorBorder(_cardFor(tester, 'SR-2')), isTrue);
  });

  testWidgets(
      "the row's InkWell doesn't fall back to Flutter's default grey "
      'press/hover/focus tint (it should muddy the selected fill above into '
      'grey instead of a clean main-color tint), and never grabs keyboard '
      'focus on tap (which drew a stray outline around the row)',
      (tester) async {
    final service = _FakeSaleService();
    await tester.pumpWidget(buildScreen(service));
    await tester.pumpAndSettle();

    final ink = _inkWellFor(tester, 'SR-1');
    expect(ink.canRequestFocus, isFalse);
    // The default is null (falls back to Material's plain grey); this must
    // be overridden to resolve to a tint of PosTheme.primaryGreen instead.
    expect(ink.overlayColor, isNotNull);
    final hoveredColor = ink.overlayColor!.resolve({WidgetState.hovered});
    expect(hoveredColor, isNotNull);
    expect(hoveredColor!.r, closeTo(PosTheme.primaryGreen.r, 0.01),
        reason: 'hover tint should be derived from the main color, not grey');
    expect(hoveredColor.g, closeTo(PosTheme.primaryGreen.g, 0.01));
    expect(hoveredColor.b, closeTo(PosTheme.primaryGreen.b, 0.01));
  });
}
