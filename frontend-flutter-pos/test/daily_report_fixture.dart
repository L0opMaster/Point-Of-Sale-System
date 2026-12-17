// Daily Report response fixtures shaped exactly like the backend's `GET /api/reports/daily` (checked against the live
// endpoint in Phase 2G-5 verification). Shared by the screen and the printing tests.

Map<String, dynamic> dailyTotalsJson({
  double sales = 1000,
  double refundsCash = -10,
  double crCash = 10,
  int lateCount = 0,
  String crSource = 'LIVE',
  String crPrecision = 'EXACT',
}) =>
    {
      'sales': {
        'salesCount': 3,
        'subtotal': 1100,
        'discounts': 100,
        'charges': 0,
        'tax': 90,
        'totalSales': sales,
        'salesBeforeTax': 910,
        'creditSalesCount': 1,
        'creditSales': 400,
        'completedAfterShiftClose': lateCount > 0,
        'lateCompletionCount': lateCount,
        'lateCompletionTotal': lateCount > 0 ? 120 : 0,
      },
      'payments': {
        'cash': 500,
        'nonCash': 300,
        'total': 800,
        'byMethod': [
          {'method': 'CASH', 'total': 500, 'count': 2},
          {'method': 'KHQR', 'total': 300, 'count': 1},
        ],
      },
      'refunds': {
        'cash': refundsCash,
        'nonCash': 0,
        'total': refundsCash,
        'byMethod': [
          {'method': 'CASH', 'total': refundsCash, 'count': 1},
        ],
      },
      'repayments': {
        'cash': 60,
        'nonCash': 5,
        'total': 65,
        'byMethod': [
          {'method': 'CASH', 'total': 60, 'count': 1},
          {'method': 'CARD', 'total': 5, 'count': 1},
        ],
      },
      'creditReturns': {
        'count': 1,
        'returnedAmount': 50,
        'returnedTax': 4,
        'cashRefunded': crCash,
        'cashRefundAccounting': {'includedInRefunds': true, 'additionalCashOutflow': false, 'note': 'x'},
        'bySource': [
          {
            'source': crSource,
            'datePrecision': crPrecision,
            'count': 1,
            'returnedAmount': 50,
            'returnedTax': 4,
            'cashRefunded': crCash,
          }
        ],
      },
      'cashMovement': {
        'saleCash': 500,
        'cashRepayments': 60,
        'cashRefunds': refundsCash,
        'cashIn': 0,
        'paidIn': 0,
        'cashOut': 0,
        'paidOut': 0,
        'netMovement': 550,
      },
    };

Map<String, dynamic> dailyShiftJson(int id, {bool slice = false, String recon = 'Z_FINAL'}) => {
      'shiftId': id,
      'status': 'CLOSED',
      'openedById': 1,
      'openedBy': 'John',
      'openedAt': '2026-10-06T14:00:00Z',
      'closedAt': '2026-10-07T01:00:00Z',
      'appearsBecause': ['ACTIVITY', 'CLOSED'],
      'spansDates': slice,
      'dateSlice': slice,
      'reconciliation': {
        'source': recon,
        'openingCash': 100,
        'countedCash': 640,
        'expectedCash': 650,
        'variance': -10,
        'countedAt': '2026-10-07T01:00:00Z',
        'zReportNumber': 'Z-2026-000007',
      },
      'totals': dailyTotalsJson(sales: 777),
    };

Map<String, dynamic> dailyJson({
  Map<String, dynamic>? totals,
  Map<String, dynamic>? filters,
  Map<String, dynamic>? semantics,
  List<dynamic>? stores,
  Map<String, dynamic>? unassigned,
}) =>
    {
      'summary': {'date': '2026-10-07'},
      'financials': {
        'date': '2026-10-07',
        'timezone': 'Asia/Phnom_Penh',
        'filters': filters ?? {'date': '2026-10-07'},
        'filterSemantics': semantics,
        'totals': totals ?? dailyTotalsJson(),
        'stores': stores ??
            [
              {
                'storeId': 1,
                'storeName': 'Main Store',
                'totals': dailyTotalsJson(),
                'registers': [
                  {
                    'registerId': 11,
                    'code': 'R01',
                    'name': 'Front',
                    'totals': dailyTotalsJson(),
                    'shifts': [dailyShiftJson(101, slice: true)],
                  }
                ],
                'shiftsWithoutRegister': [],
              }
            ],
        'unassigned': unassigned,
      },
    };

