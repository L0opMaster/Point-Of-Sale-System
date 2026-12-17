import 'package:equatable/equatable.dart';

/// Business model of a store/branch (`RESTAURANT`, `CAFE`, or `MINIMART`).
/// Matches `com.kaknnea.pos.domain.StoreType` on the backend.
enum StoreType {
  restaurant('RESTAURANT', 'Restaurant'),
  cafe('CAFE', 'Café'),
  minimart('MINIMART', 'Minimart');

  const StoreType(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static StoreType parse(final Object? raw, {final StoreType fallback = StoreType.restaurant}) {
    if (raw is! String || raw.trim().isEmpty) return fallback;
    final normalized = raw.trim().toUpperCase();
    for (final t in StoreType.values) {
      if (t.apiValue == normalized) return t;
    }
    return fallback;
  }
}

/// Feature flags derived from a store's [StoreType] (matches backend `StoreFeaturePolicy.StoreFeatures`).
class StoreFeatures extends Equatable {
  const StoreFeatures({
    required this.diningTables,
    required this.kitchenDisplay,
    required this.waiterApp,
    required this.qrMenu,
    required this.modifiers,
    required this.waitingNumber,
    required this.openTickets,
    required this.barcodeFirst,
  });

  factory StoreFeatures.forType(final StoreType type) => switch (type) {
        StoreType.restaurant => const StoreFeatures(
            diningTables: true,
            kitchenDisplay: true,
            waiterApp: true,
            qrMenu: true,
            modifiers: true,
            waitingNumber: false,
            openTickets: true,
            barcodeFirst: false,
          ),
        StoreType.cafe => const StoreFeatures(
            diningTables: false,
            kitchenDisplay: true,
            waiterApp: false,
            qrMenu: true,
            modifiers: true,
            waitingNumber: true,
            openTickets: true,
            barcodeFirst: false,
          ),
        StoreType.minimart => const StoreFeatures(
            diningTables: false,
            kitchenDisplay: false,
            waiterApp: false,
            qrMenu: false,
            modifiers: false,
            waitingNumber: false,
            openTickets: false,
            barcodeFirst: true,
          ),
      };

  factory StoreFeatures.fromJson(final Object? json, {final StoreType fallbackType = StoreType.restaurant}) {
    final defaults = StoreFeatures.forType(fallbackType);
    if (json is! Map<String, dynamic>) return defaults;
    bool flag(String key, bool fallback) => json[key] is bool ? json[key] as bool : fallback;
    return StoreFeatures(
      diningTables: flag('diningTables', defaults.diningTables),
      kitchenDisplay: flag('kitchenDisplay', defaults.kitchenDisplay),
      waiterApp: flag('waiterApp', defaults.waiterApp),
      qrMenu: flag('qrMenu', defaults.qrMenu),
      modifiers: flag('modifiers', defaults.modifiers),
      waitingNumber: flag('waitingNumber', defaults.waitingNumber),
      openTickets: flag('openTickets', defaults.openTickets),
      barcodeFirst: flag('barcodeFirst', defaults.barcodeFirst),
    );
  }

  final bool diningTables;
  final bool kitchenDisplay;
  final bool waiterApp;
  final bool qrMenu;
  final bool modifiers;
  final bool waitingNumber;
  final bool openTickets;
  final bool barcodeFirst;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'diningTables': diningTables,
        'kitchenDisplay': kitchenDisplay,
        'waiterApp': waiterApp,
        'qrMenu': qrMenu,
        'modifiers': modifiers,
        'waitingNumber': waitingNumber,
        'openTickets': openTickets,
        'barcodeFirst': barcodeFirst,
      };

  /// Whether a drawer/shell [route] (with or without leading `/`) applies to this store type.
  bool allowsRoute(final String route) {
    final name = route.startsWith('/') ? route.substring(1) : route;
    return switch (name) {
      'tables' || 'add-table' || 'reservations' => diningTables,
      'open-tickets' => openTickets,
      'modifiers' || 'create-modifier' || 'report-sales-by-modifier' => modifiers,
      _ => true,
    };
  }

  @override
  List<Object?> get props => <Object?>[
        diningTables,
        kitchenDisplay,
        waiterApp,
        qrMenu,
        modifiers,
        waitingNumber,
        openTickets,
        barcodeFirst,
      ];
}
