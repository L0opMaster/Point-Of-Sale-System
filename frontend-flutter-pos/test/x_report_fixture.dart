// Shared fixture: a realistic `GET /api/shifts/x-report/current` answer (see x_report_test.dart / x_report_print_test.dart).

/// A realistic answer of `GET /api/shifts/x-report/current` (the shape the Phase 2E backend returns): opening 100,
/// cash sales 55, cash repayment 25, cash refund -15, cash in 10, paid out -4 -> the SERVER's expected cash 171.
Map<String, dynamic> xReportJson({double expected = 171, Map<String, dynamic>? drawer}) => {
      'generatedAt': '2026-10-07T03:15:00Z',
      'readOnly': true,
      'activeShift': true,
      'shift': {
        'shiftId': 3991,
        'status': 'OPEN',
        'storeId': 1,
        'storeName': 'Main Store',
        'registerId': 3059,
        'registerCode': 'LIVE3-B1',
        'registerName': 'B1',
        'openedById': 4,
        'openedBy': 'Manager User',
        'openedAt': '2026-10-07T02:00:00Z',
        'closedBy': null,
        'closedAt': null,
      },
      'sales': {
        'salesCount': 3,
        'grossSales': 150.0,
        'discounts': 5.0,
        'tax': 4.5,
        'netSales': 149.5,
        'creditSalesCount': 1,
        'creditSales': 55.0,
        'refundedSalesCount': 1,
        'creditReturns': 0,
      },
      'payments': {
        'cash': 55.0,
        'nonCash': 35.0,
        'total': 90.0,
        'byMethod': [
          {'method': 'CASH', 'total': 55.0, 'count': 1},
          {'method': 'KHQR', 'total': 35.0, 'count': 1},
        ],
      },
      'refunds': {
        'cashRefunds': -15.0,
        'nonCashRefunds': -10.0,
        'totalRefunds': -25.0,
        'byMethod': [
          {'method': 'CARD', 'total': -10.0, 'count': 1},
          {'method': 'CASH', 'total': -15.0, 'count': 1},
        ],
      },
      'repayments': {
        'cashRepayments': 25.0,
        'nonCashRepayments': 0.0,
        'totalRepayments': 25.0,
        'byMethod': [
          {'method': 'CASH', 'total': 25.0, 'count': 1},
        ],
      },
      'cashDrawer': drawer ??
          {
            'openingCash': 100.0,
            'cashSales': 55.0,
            'cashRepayments': 25.0,
            'cashRefunds': -15.0,
            'cashIn': 10.0,
            'paidIn': 0.0,
            'cashOut': 0.0,
            'paidOut': -4.0,
            'expectedCash': expected,
            'closingCash': null,
            'variance': null,
          },
    };

