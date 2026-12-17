import '../../../core/utils/receipt_date_format.dart';

/// Model for a shift in the POS system.
class Shift {
  final int id;
  final String status;
  final DateTime startTime;
  final double openingFloat;
  final DateTime? closedAt;
  final DateTime? endTime;
  final double? closingCash;
  final double? expectedCash;
  final double? variance;
  final int? storeId;
  final String? storeName;
  final double? salesTotal;

  /// The register (cash drawer) this shift was opened on; null for shifts
  /// opened before registers existed.
  final int? registerId;
  final String? registerCode;
  final String? registerName;

  /// Who opened / closed / approved it (names, as the backend reports them).
  final int? openedById;
  final String? openedByName;
  final String? closedByName;
  final String? approvedByName;
  final String? approvalNote;

  Shift({
    required this.id,
    required this.status,
    required this.startTime,
    required this.openingFloat,
    this.closedAt,
    this.endTime,
    this.closingCash,
    this.expectedCash,
    this.variance,
    this.storeId,
    this.storeName,
    this.salesTotal,
    this.registerId,
    this.registerCode,
    this.registerName,
    this.openedById,
    this.openedByName,
    this.closedByName,
    this.approvedByName,
    this.approvalNote,
  });

  /// Counted and sent to a manager: the register stays locked until a decision.
  bool get isPendingApproval => status.toUpperCase() == 'PENDING_APPROVAL';

  bool get isOpen => status.toUpperCase() == 'OPEN';

  /// Creates Shift from JSON.
  ///
  /// Backend timestamps (`openedAt`/`closedAt`) are `java.time.Instant`,
  /// serialized as UTC — parsed via [parseBackendTimestamp] and converted to
  /// local time here, the one place this happens, matching the fix for the
  /// same class of bug in receipt timestamps (see receipt_date_format.dart).
  factory Shift.fromJson(Map<String, dynamic> json) => Shift(
        id: json['id'] as int,
        status: json['status'] as String,
        startTime:
            parseBackendTimestamp((json['startTime'] ?? json['openedAt'])
                    as String?) ??
                DateTime.now(),
        openingFloat: ((json['openingFloat'] ?? json['openingCash']) as num)
            .toDouble(),
        closedAt: parseBackendTimestamp(json['closedAt'] as String?),
        endTime: parseBackendTimestamp(
            (json['endTime'] ?? json['closedAt']) as String?),
        closingCash: json['closingCash'] != null
            ? (json['closingCash'] as num).toDouble()
            : null,
        expectedCash: json['expectedCash'] != null
            ? (json['expectedCash'] as num).toDouble()
            : null,
        variance: json['variance'] != null
            ? (json['variance'] as num).toDouble()
            : null,
        storeId: (json['storeId'] as num?)?.toInt(),
        storeName: json['storeName'] as String?,
        salesTotal: json['salesTotal'] != null
            ? (json['salesTotal'] as num).toDouble()
            : null,
        registerId: (json['registerId'] as num?)?.toInt(),
        registerCode: json['registerCode'] as String?,
        registerName: json['registerName'] as String?,
        openedById: (json['openedBy'] as num?)?.toInt(),
        openedByName: json['openedByName'] as String?,
        closedByName: json['closedByName'] as String?,
        approvedByName: json['approvedByName'] as String?,
        approvalNote: json['approvalNote'] as String?,
      );

  /// Converts Shift to JSON.
  Map<String, dynamic> toJson() => {
        'id': id,
        'status': status,
        'startTime': startTime.toIso8601String(),
        'openingFloat': openingFloat,
        'closedAt': closedAt?.toIso8601String(),
        'endTime': endTime?.toIso8601String(),
        'closingCash': closingCash,
        'expectedCash': expectedCash,
        'variance': variance,
        if (storeId != null) 'storeId': storeId,
        'storeName': storeName,
        'salesTotal': salesTotal,
        'registerId': registerId,
        'registerCode': registerCode,
        'registerName': registerName,
        'openedByName': openedByName,
        'closedByName': closedByName,
        'approvedByName': approvedByName,
        'approvalNote': approvalNote,
      };

  /// Creates a copy of the shift optionally overriding fields.
  Shift copyWith({
    int? id,
    String? status,
    DateTime? startTime,
    double? openingFloat,
    DateTime? closedAt,
    DateTime? endTime,
    double? closingCash,
    double? expectedCash,
    double? variance,
    int? storeId,
    String? storeName,
    double? salesTotal,
    int? registerId,
    String? registerCode,
    String? registerName,
    String? openedByName,
    String? closedByName,
    String? approvedByName,
    String? approvalNote,
  }) {
    return Shift(
      id: id ?? this.id,
      status: status ?? this.status,
      startTime: startTime ?? this.startTime,
      openingFloat: openingFloat ?? this.openingFloat,
      closedAt: closedAt ?? this.closedAt,
      endTime: endTime ?? this.endTime,
      closingCash: closingCash ?? this.closingCash,
      expectedCash: expectedCash ?? this.expectedCash,
      variance: variance ?? this.variance,
      storeId: storeId ?? this.storeId,
      storeName: storeName ?? this.storeName,
      salesTotal: salesTotal ?? this.salesTotal,
      registerId: registerId ?? this.registerId,
      registerCode: registerCode ?? this.registerCode,
      registerName: registerName ?? this.registerName,
      openedByName: openedByName ?? this.openedByName,
      closedByName: closedByName ?? this.closedByName,
      approvedByName: approvedByName ?? this.approvedByName,
      approvalNote: approvalNote ?? this.approvalNote,
    );
  }

  /// Sample data for testing.
  static Shift sample() => Shift(
        id: 1,
        status: 'open',
        startTime: DateTime.now(),
        openingFloat: 100.0,
        closedAt: null,
        endTime: null,
        closingCash: null,
        expectedCash: null,
        variance: null,
      );
}

/// State model for shift status in the POS system.
class ShiftState {
  final bool isShiftOpen;
  final Shift? currentShift;
  // Add other fields as needed

  ShiftState({
    required this.isShiftOpen,
    this.currentShift,
  });

  /// Creates ShiftState from JSON.
  factory ShiftState.fromJson(Map<String, dynamic> json) => ShiftState(
        isShiftOpen: json['isShiftOpen'] as bool,
        currentShift: json['currentShift'] != null
            ? Shift.fromJson(json['currentShift'] as Map<String, dynamic>)
            : null,
      );

  /// Converts ShiftState to JSON.
  Map<String, dynamic> toJson() => {
        'isShiftOpen': isShiftOpen,
        'currentShift': currentShift?.toJson(),
      };

  /// Sample data for testing.
  static ShiftState sample() => ShiftState(
        isShiftOpen: true,
        currentShift: Shift.sample(),
      );
}
