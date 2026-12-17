/// A table, as returned by `GET /api/tables` — see `TableController` on the
/// backend. Only the fields the table-selection screen needs.
class WaiterTable {
  const WaiterTable({
    required this.id,
    required this.tableNumber,
    required this.displayName,
    required this.status,
    required this.section,
  });

  factory WaiterTable.fromJson(final Map<String, dynamic> json) => WaiterTable(
        id: (json['id'] as num).toInt(),
        tableNumber: json['tableNumber'] as String? ?? '',
        displayName: json['displayName'] as String?,
        status: json['status'] as String? ?? 'AVAILABLE',
        section: json['section'] as String?,
      );

  final int id;
  final String tableNumber;
  final String? displayName;

  /// AVAILABLE, OCCUPIED, RESERVED, or OUT_OF_ORDER.
  final String status;
  final String? section;

  String get label => displayName?.isNotEmpty == true ? displayName! : tableNumber;
}
