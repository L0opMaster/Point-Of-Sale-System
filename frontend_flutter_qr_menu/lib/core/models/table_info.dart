/// Mirrors `QrPublicDtos.TableInfoResponse` exactly (field names and shape)
/// from the backend at
/// `backend-spring-boot/src/main/java/com/kaknnea/pos/dto/QrPublicDtos.java`.
class TableInfo {
  const TableInfo({
    required this.tableId,
    required this.tableNumber,
    required this.displayName,
    required this.section,
    required this.status,
    required this.canOrder,
    required this.businessName,
    required this.logoUrl,
    required this.currencyCode,
    required this.currencySymbol,
    this.storeId,
    this.storeName,
    this.storeType,
    this.taxInclusive = false,
  });

  factory TableInfo.fromJson(Map<String, dynamic> json) => TableInfo(
    tableId: (json['tableId'] as num).toInt(),
    tableNumber: json['tableNumber'] as String? ?? '',
    displayName: json['displayName'] as String?,
    section: json['section'] as String?,
    status: json['status'] as String? ?? '',
    canOrder: json['canOrder'] as bool? ?? false,
    businessName: json['businessName'] as String?,
    logoUrl: json['logoUrl'] as String?,
    currencyCode: json['currencyCode'] as String? ?? 'USD',
    currencySymbol: json['currencySymbol'] as String? ?? r'$',
    storeId: (json['storeId'] as num?)?.toInt(),
    storeName: json['storeName'] as String?,
    storeType: (json['storeType'] as String?)?.trim().toUpperCase(),
    taxInclusive: json['taxInclusive'] as bool? ?? false,
  );

  final int tableId;
  final String tableNumber;
  final String? displayName;
  final String? section;
  final String status;
  final bool canOrder;
  final String? businessName;
  final String? logoUrl;
  final String currencyCode;
  final String currencySymbol;

  /// The branch this table belongs to (`storeId` / `storeName` of the public
  /// table endpoint); null for a table that has no store yet or an older
  /// backend that does not send them.
  final int? storeId;
  final String? storeName;
  final String? storeType;
  final bool taxInclusive;

  /// Friendly label for the persistent table header, e.g. "Table T05".
  String get label =>
      displayName?.isNotEmpty == true ? displayName! : tableNumber;
}
