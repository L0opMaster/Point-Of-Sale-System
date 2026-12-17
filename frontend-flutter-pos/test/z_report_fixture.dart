// Shared fixture: a realistic `GET /api/shifts/{id}/z-report` answer (see z_report_test.dart).

/// A finalized shift that was counted, then approved by a manager: opening 100 + cash sales 80 + repayments 5 +
/// refund -2 + cash in 10 + cash out -5 = the SERVER's expected cash 188; counted 190; variance 2.
Map<String, dynamic> zReportJson({
  String figuresBasis = 'CASHIER_COUNT',
  Map<String, dynamic>? approval,
  bool withApproval = true,
  Map<String, dynamic>? forceClose,
  Map<String, dynamic>? drawer,
  Map<String, dynamic>? sales,
  Map<String, dynamic>? openItems,
  bool withOpenItems = true,
  bool cashReconciled = true,
  String reportNumber = 'Z-2026-000283',
}) =>
    {
      'reportNumber': reportNumber,
      'schemaVersion': 1,
      'finalizedAt': '2026-10-07T11:05:00Z',
      'readOnly': true,
      'currency': 'KHR',
      'figuresBasis': figuresBasis,
      'shift': {
        'shiftId': 123,
        'status': 'CLOSED',
        'storeId': 1,
        'storeName': 'Main Store',
        'registerId': 3,
        'registerCode': 'R01',
        'registerName': 'Front',
        'openedById': 4,
        'openedBy': 'John',
        'openedAt': '2026-10-07T01:00:00Z',
        'countedAt': '2026-10-07T11:00:00Z',
        'closedById': 4,
        'closedBy': 'John',
        'closedAt': '2026-10-07T11:05:00Z',
        'openingCash': 100.0,
        'closingCash': 190.0,
        'expectedCash': 188.0,
        'variance': 2.0,
      },
      if (withApproval)
        'approval': approval ??
            {
              'closePath': 'APPROVED_AFTER_PENDING',
              'varianceThreshold': 1.0,
              'varianceOverThreshold': true,
              'approvedById': 5,
              'approvedBy': 'Manager',
              'approvedAt': '2026-10-07T11:05:00Z',
              'approvalNote': 'Variance reviewed',
            },
      if (forceClose != null) 'forceClose': forceClose,
      if (withOpenItems)
        'openItemsAtClose': openItems ??
            {'heldTickets': 2, 'inProgressTickets': 1, 'outstandingCredit': 50.0},
      'sales': sales ??
          {
            'salesCount': 4,
            'grossSales': 300.0,
            'discounts': 20.0,
            'tax': 10.0,
            'netSales': 290.0,
            'creditSalesCount': 1,
            'creditSales': 50.0,
            'refundedSalesCount': 1,
            'creditReturns': 0,
          },
      'payments': {
        'cash': 80.0,
        'nonCash': 70.0,
        'total': 150.0,
        'byMethod': [
          {'method': 'CASH', 'total': 80.0, 'count': 2},
          {'method': 'KHQR', 'total': 50.0, 'count': 1},
          {'method': 'CARD', 'total': 20.0, 'count': 1},
        ],
      },
      'refunds': {
        'cashRefunds': -2.0,
        'nonCashRefunds': -3.0,
        'totalRefunds': -5.0,
        'byMethod': [
          {'method': 'CARD', 'total': -3.0, 'count': 1},
          {'method': 'CASH', 'total': -2.0, 'count': 1},
        ],
      },
      'repayments': {
        'cashRepayments': 5.0,
        'nonCashRepayments': 25.0,
        'totalRepayments': 30.0,
        'byMethod': [
          {'method': 'CASH', 'total': 5.0, 'count': 1},
          {'method': 'KHQR', 'total': 25.0, 'count': 1},
        ],
      },
      'cashDrawer': drawer ??
          {
            'openingCash': 100.0,
            'cashSales': 80.0,
            'cashRepayments': 5.0,
            'cashRefunds': -2.0,
            'cashIn': 10.0,
            'paidIn': 0.0,
            'cashOut': -5.0,
            'paidOut': 0.0,
            'expectedCash': 188.0,
            'closingCash': 190.0,
            'variance': 2.0,
          },
      'cashReconciled': cashReconciled,
    };

/// A direct close: one moment for count and close, no approval block.
Map<String, dynamic> zReportDirectCloseJson() => zReportJson(
      figuresBasis: 'CLOSE',
      approval: {
        'closePath': 'CASHIER_CLOSE',
        'varianceThreshold': 1.0,
        'varianceOverThreshold': false,
      },
    );

/// The "T2" regression snapshot: stored sales 2 / net 100 / in-progress 1 / outstanding credit 50 / cash payments 50 /
/// expected cash 150 / counted 400 / variance 250. A live recalculation would give different numbers.
Map<String, dynamic> zReportT2Json() => zReportJson(
      sales: {
        'salesCount': 2,
        'grossSales': 100.0,
        'discounts': 0.0,
        'tax': 0.0,
        'netSales': 100.0,
        'creditSalesCount': 0,
        'creditSales': 0.0,
        'refundedSalesCount': 0,
        'creditReturns': 0,
      },
      openItems: {'heldTickets': 0, 'inProgressTickets': 1, 'outstandingCredit': 50.0},
      drawer: {
        'openingCash': 100.0,
        'cashSales': 50.0,
        'cashRepayments': 0.0,
        'cashRefunds': 0.0,
        'cashIn': 0.0,
        'paidIn': 0.0,
        'cashOut': 0.0,
        'paidOut': 0.0,
        'expectedCash': 150.0,
        'closingCash': 400.0,
        'variance': 250.0,
      },
    )..['payments'] = {
        'cash': 50.0,
        'nonCash': 0.0,
        'total': 50.0,
        'byMethod': [
          {'method': 'CASH', 'total': 50.0, 'count': 1},
        ],
      };
