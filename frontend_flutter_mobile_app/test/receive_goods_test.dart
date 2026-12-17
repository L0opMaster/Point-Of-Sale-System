import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/services/api_service.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/models/inventory_models.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/screens/receive_goods_dialog.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/services/inventory_service.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

PurchaseOrder _approvedOrder() => PurchaseOrder(
  id: 1,
  referenceNumber: 'PO-TEST-1',
  supplierId: 1,
  storeId: 1,
  status: 'APPROVED',
  lines: [
    PurchaseOrderLine(
      id: 11,
      productId: 280,
      productNameEn: 'Test Cola 330ml',
      quantity: 30,
      receivedQuantity: 0,
      unitCost: 1400,
    ),
    // Already fully delivered: nothing left to receive on this one.
    PurchaseOrderLine(
      id: 12,
      productId: 281,
      productNameEn: 'Already Delivered',
      quantity: 10,
      receivedQuantity: 10,
      unitCost: 500,
    ),
  ],
);

/// Opens the dialog from a button on a phone-sized screen (360 wide).
Future<ReceiveGoodsResult? Function()> _open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(360, 740);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  ReceiveGoodsResult? result;
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async =>
              result = await showReceiveGoodsDialog(context, _approvedOrder()),
          child: const Text('open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return () => result;
}

/// Records what the app POSTs and answers like the backend does.
class _CapturingAdapter implements HttpClientAdapter {
  final List<RequestOptions> seen = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    seen.add(options);
    return ResponseBody.fromString(
      jsonEncode({'id': 1, 'referenceNumber': 'GRN-2026-00001'}),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  testWidgets(
    'pre-fills what is still open and receives it all (phone width)',
    (tester) async {
      final result = await _open(tester);

      // Line 1 starts at what is still open (30); line 2 is already delivered.
      TextField field(int i) =>
          tester.widget<TextField>(find.byKey(ValueKey('receive-qty-$i')));
      expect(field(0).controller!.text, '30');
      expect(field(1).controller!.text, '0');
      expect(field(1).enabled, isFalse);

      await tester.tap(find.text('Receive'));
      await tester.pumpAndSettle();

      // Only the line with a quantity is posted, tied to its PO line.
      expect(result()!.lines.map((l) => l.toJson()), [
        {
          'productId': 280,
          'purchaseOrderLineId': 11,
          'quantity': 30.0,
          'unitCost': 1400.0,
        },
      ]);
    },
  );

  testWidgets('partial delivery works; over-receiving and zero are blocked', (
    tester,
  ) async {
    final result = await _open(tester);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ReceiveGoodsDialog)),
    );

    // 31 of 30 open: refused, dialog stays open, nothing returned.
    await tester.enterText(find.byKey(const ValueKey('receive-qty-0')), '31');
    await tester.tap(find.text('Receive'));
    await tester.pumpAndSettle();
    expect(find.text(l10n.receiveGoodsTooMany), findsOneWidget);
    expect(find.byType(ReceiveGoodsDialog), findsOneWidget);
    expect(result(), isNull);

    // Nothing entered at all: refused too.
    await tester.enterText(find.byKey(const ValueKey('receive-qty-0')), '0');
    await tester.tap(find.text('Receive'));
    await tester.pumpAndSettle();
    expect(find.text(l10n.receiveGoodsNothingToReceive), findsOneWidget);

    // 20 of 30 (the supplier delivered part of it) + a note.
    await tester.enterText(find.byKey(const ValueKey('receive-qty-0')), '20');
    await tester.enterText(find.byType(TextField).last, 'Truck 1');
    await tester.tap(find.text('Receive'));
    await tester.pumpAndSettle();
    expect(result()!.lines.single.quantity, 20);
    expect(result()!.notes, 'Truck 1');
  });

  test('receiveGoods posts the goods receipt the backend expects', () async {
    // The API client reads the saved login token from preferences.
    SharedPreferences.setMockInitialValues({});
    final adapter = _CapturingAdapter();
    apiService.useHttpAdapter(adapter);

    final reference = await ApiInventoryService(apiService).receiveGoods(
      purchaseOrderId: 1,
      storeId: 1,
      notes: '  Truck 1  ',
      lines: const [
        GoodsReceiptLineInput(
          purchaseOrderLineId: 11,
          productId: 280,
          quantity: 20,
          unitCost: 1400,
        ),
      ],
    );

    expect(reference, 'GRN-2026-00001');
    final request = adapter.seen.single;
    expect(request.method, 'POST');
    expect(request.path, '/api/goods-receipts');
    expect(request.data, {
      'purchaseOrderId': 1,
      'storeId': 1,
      'notes': 'Truck 1',
      'lines': [
        {
          'productId': 280,
          'purchaseOrderLineId': 11,
          'quantity': 20.0,
          'unitCost': 1400.0,
        },
      ],
    });
  });
}
