import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import 'offline_db_factory_stub.dart'
    if (dart.library.io) 'offline_db_factory_io.dart' as db_factory;
import 'web_offline_cache.dart';

/// Outbox sync lifecycle states.
class SyncOutboxStatus {
  static const String pending = 'PENDING';
  static const String inFlight = 'IN_FLIGHT';
  static const String synced = 'SYNCED';
  static const String conflict = 'CONFLICT';
}

class OfflineOutboxItem {
  const OfflineOutboxItem({
    required this.id,
    required this.entityType,
    required this.clientRef,
    required this.payloadJson,
    required this.status,
    required this.retryCount,
    this.nextAttemptAt,
    this.lastError,
    required this.createdAt,
  });

  final int id;
  final String entityType;
  final String clientRef;
  final String payloadJson;
  final String status;
  final int retryCount;
  final DateTime? nextAttemptAt;
  final String? lastError;
  final DateTime createdAt;

  factory OfflineOutboxItem.fromRow(final Map<String, Object?> row) {
    return OfflineOutboxItem(
      id: (row['id'] as num).toInt(),
      entityType: row['entity_type'] as String,
      clientRef: row['client_ref'] as String,
      payloadJson: row['payload_json'] as String,
      status: row['status'] as String,
      retryCount: (row['retry_count'] as num?)?.toInt() ?? 0,
      nextAttemptAt: _parseDate(row['next_attempt_at'] as String?),
      lastError: row['last_error'] as String?,
      createdAt: _parseDate(row['created_at'] as String?) ?? DateTime.now().toUtc(),
    );
  }
}

class OfflineSaleRecord {
  const OfflineSaleRecord({
    required this.clientRef,
    required this.offlineReceiptRef,
    this.serverSaleId,
    this.serverInvoiceNumber,
    this.storeId,
    this.shiftId,
    required this.grandTotal,
    required this.paidAmount,
    required this.status,
    required this.payloadJson,
    required this.syncStatus,
    this.syncWarning,
    this.lastError,
    required this.createdAt,
  });

  final String clientRef;
  final String offlineReceiptRef;
  final int? serverSaleId;
  final String? serverInvoiceNumber;
  final int? storeId;
  final int? shiftId;
  final double grandTotal;
  final double paidAmount;
  final String status;
  final String payloadJson;
  final String syncStatus;
  final String? syncWarning;
  final String? lastError;
  final DateTime createdAt;

  factory OfflineSaleRecord.fromRow(final Map<String, Object?> row) {
    return OfflineSaleRecord(
      clientRef: row['client_ref'] as String,
      offlineReceiptRef: row['offline_receipt_ref'] as String,
      serverSaleId: (row['server_sale_id'] as num?)?.toInt(),
      serverInvoiceNumber: row['server_invoice_number'] as String?,
      storeId: (row['store_id'] as num?)?.toInt(),
      shiftId: (row['shift_id'] as num?)?.toInt(),
      grandTotal: (row['grand_total'] as num?)?.toDouble() ?? 0,
      paidAmount: (row['paid_amount'] as num?)?.toDouble() ?? 0,
      status: row['status'] as String? ?? 'PAID',
      payloadJson: row['payload_json'] as String,
      syncStatus: row['sync_status'] as String,
      syncWarning: row['sync_warning'] as String?,
      lastError: row['last_error'] as String?,
      createdAt: _parseDate(row['created_at'] as String?) ?? DateTime.now().toUtc(),
    );
  }
}

DateTime? _parseDate(final String? raw) {
  if (raw == null || raw.isEmpty) return null;
  return DateTime.tryParse(raw);
}

/// Embedded SQLite store backing offline master-data reads, local held tickets,
/// offline sales, monotonic receipt sequence counters, and transactional outbox sync.
class OfflineDatabase {
  OfflineDatabase._({
    final DatabaseFactory? factory,
  })  : dbPath = null,
        _explicitFactory = factory;

  OfflineDatabase.inMemory()
      : dbPath = inMemoryDatabasePath,
        _explicitFactory = db_factory.createInMemoryDatabaseFactory();

  static OfflineDatabase? _shared;
  static OfflineDatabase get instance => _shared ??= OfflineDatabase._();

  static const int _schemaVersion = 2;

  final String? dbPath;
  final DatabaseFactory? _explicitFactory;
  final WebOfflineCache _webCache = WebOfflineCache();
  Database? _db;
  Future<Database>? _opening;

  bool get _isWebUnsupported => kIsWeb && _explicitFactory == null;

  /// Clears browser-persisted master data when signing out on Flutter Web.
  Future<void> clearWebCache() => _webCache.clear();

  Future<Database> open() {
    if (_isWebUnsupported) {
      throw UnsupportedError('Offline SQLite database is not supported on Flutter Web');
    }
    final existing = _db;
    if (existing != null && existing.isOpen) {
      return Future<Database>.value(existing);
    }
    return _opening ??= _openInternal();
  }

  Future<Database> _openInternal() async {
    final factory = _resolveFactory();
    final path = await _resolvePath();
    final db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: _schemaVersion,
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
      ),
    );
    _db = db;
    _opening = null;
    // Recover rows left IN_FLIGHT after a sudden crash or power cut.
    await db.update(
      'sync_outbox',
      <String, Object?>{'status': SyncOutboxStatus.pending},
      where: 'status = ?',
      whereArgs: <Object?>[SyncOutboxStatus.inFlight],
    );
    return db;
  }

  static bool get _isWidgetTest {
    if (kReleaseMode) return false;
    try {
      return WidgetsBinding.instance.runtimeType.toString().contains('Test');
    } catch (_) {
      return false;
    }
  }

  DatabaseFactory _resolveFactory() {
    final explicit = _explicitFactory;
    if (explicit != null) return explicit;
    return db_factory.resolvePlatformDatabaseFactory(isWidgetTest: _isWidgetTest);
  }

  Future<String> _resolvePath() async {
    if (dbPath != null) return dbPath!;
    if (_isWidgetTest) return inMemoryDatabasePath;
    final dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    return p.join(dir.path, 'kaknnea_pos_offline.db');
  }

  Future<void> _onCreate(final Database db, final int version) async {
    await db.execute('''
      CREATE TABLE cached_products (
        id INTEGER NOT NULL,
        store_id INTEGER NOT NULL DEFAULT 0,
        sku TEXT,
        barcode TEXT,
        name_en TEXT NOT NULL,
        name_km TEXT,
        price REAL NOT NULL DEFAULT 0,
        effective_tax_rate REAL NOT NULL DEFAULT 0,
        tax_rate REAL NOT NULL DEFAULT 0,
        tax_enabled INTEGER NOT NULL DEFAULT 0,
        track_inventory INTEGER NOT NULL DEFAULT 0,
        available_sale_qty REAL NOT NULL DEFAULT 0,
        sale_unit_allows_fraction INTEGER NOT NULL DEFAULT 1,
        category_id INTEGER,
        json_payload TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        PRIMARY KEY (store_id, id)
      )
    ''');
    await db.execute('CREATE INDEX idx_cp_store ON cached_products(store_id)');
    await db.execute('CREATE INDEX idx_cp_barcode ON cached_products(barcode)');
    await db.execute('CREATE INDEX idx_cp_sku ON cached_products(sku)');
    await db.execute('CREATE INDEX idx_cp_cat ON cached_products(category_id)');

    await db.execute('''
      CREATE TABLE cached_categories (
        id INTEGER PRIMARY KEY,
        name_en TEXT NOT NULL,
        name_km TEXT,
        active INTEGER NOT NULL DEFAULT 1
      )
    ''');

    await db.execute('''
      CREATE TABLE cached_payment_methods (
        id INTEGER PRIMARY KEY,
        code TEXT NOT NULL,
        name TEXT NOT NULL,
        is_cash INTEGER NOT NULL DEFAULT 0,
        active INTEGER NOT NULL DEFAULT 1
      )
    ''');

    await db.execute('''
      CREATE TABLE cached_customers (
        id INTEGER PRIMARY KEY,
        code TEXT,
        display_name TEXT NOT NULL,
        phone TEXT,
        email TEXT,
        loyalty_points INTEGER NOT NULL DEFAULT 0,
        credit_limit REAL NOT NULL DEFAULT 0,
        credit_balance REAL NOT NULL DEFAULT 0,
        json_payload TEXT NOT NULL
      )
    ''');
    await db.execute('CREATE INDEX idx_cc_phone ON cached_customers(phone)');
    await db.execute('CREATE INDEX idx_cc_name ON cached_customers(display_name)');

    await db.execute('''
      CREATE TABLE cached_settings (
        store_id INTEGER PRIMARY KEY,
        json_payload TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE offline_held_tickets (
        local_id TEXT PRIMARY KEY,
        server_sale_id INTEGER,
        store_id INTEGER,
        shift_id INTEGER,
        status TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE offline_sales (
        client_ref TEXT PRIMARY KEY,
        offline_receipt_ref TEXT NOT NULL,
        server_sale_id INTEGER,
        server_invoice_number TEXT,
        store_id INTEGER,
        shift_id INTEGER,
        grand_total REAL NOT NULL,
        paid_amount REAL NOT NULL,
        status TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        sync_status TEXT NOT NULL,
        sync_warning TEXT,
        last_error TEXT,
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute('CREATE INDEX idx_os_created ON offline_sales(created_at DESC)');

    await db.execute('''
      CREATE TABLE sync_outbox (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        entity_type TEXT NOT NULL,
        client_ref TEXT NOT NULL UNIQUE,
        payload_json TEXT NOT NULL,
        status TEXT NOT NULL,
        retry_count INTEGER NOT NULL DEFAULT 0,
        next_attempt_at TEXT,
        last_error TEXT,
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute('CREATE INDEX idx_outbox_status ON sync_outbox(status, id)');

    await db.execute('''
      CREATE TABLE offline_sequence_counters (
        counter_key TEXT PRIMARY KEY,
        next_value INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE sync_metadata (
        meta_key TEXT PRIMARY KEY,
        meta_value TEXT NOT NULL
      )
    ''');
  }

  Future<void> _onUpgrade(final Database db, final int oldVersion, final int newVersion) async {
    if (oldVersion < 2) {
      await db.execute('''
        CREATE TABLE cached_products_v2 (
          id INTEGER NOT NULL,
          store_id INTEGER NOT NULL DEFAULT 0,
          sku TEXT,
          barcode TEXT,
          name_en TEXT NOT NULL,
          name_km TEXT,
          price REAL NOT NULL DEFAULT 0,
          effective_tax_rate REAL NOT NULL DEFAULT 0,
          tax_rate REAL NOT NULL DEFAULT 0,
          tax_enabled INTEGER NOT NULL DEFAULT 0,
          track_inventory INTEGER NOT NULL DEFAULT 0,
          available_sale_qty REAL NOT NULL DEFAULT 0,
          sale_unit_allows_fraction INTEGER NOT NULL DEFAULT 1,
          category_id INTEGER,
          json_payload TEXT NOT NULL,
          updated_at TEXT NOT NULL,
          PRIMARY KEY (store_id, id)
        )
      ''');
      await db.execute('INSERT OR REPLACE INTO cached_products_v2 SELECT * FROM cached_products');
      await db.execute('DROP TABLE cached_products');
      await db.execute('ALTER TABLE cached_products_v2 RENAME TO cached_products');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_cp_store ON cached_products(store_id)');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_cp_barcode ON cached_products(barcode)');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_cp_sku ON cached_products(sku)');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_cp_cat ON cached_products(category_id)');
    }
  }

  Future<void> close() async {
    final db = _db;
    _db = null;
    if (db != null && db.isOpen) {
      await db.close();
    }
  }

  // ── Bootstrap Master-Data Cache ───────────────────────────────────────────

  Future<void> replaceBootstrapSnapshot({
    required final int storeId,
    required final Map<String, dynamic>? settingsJson,
    required final List<Map<String, dynamic>> categoriesJson,
    required final List<Map<String, dynamic>> productsJson,
    required final List<Map<String, dynamic>> paymentMethodsJson,
    required final List<Map<String, dynamic>> customersJson,
    required final String generatedAt,
  }) async {
    if (_isWebUnsupported) {
      return _webCache.replaceBootstrapSnapshot(
        storeId: storeId,
        settingsJson: settingsJson,
        categoriesJson: categoriesJson,
        productsJson: productsJson,
        paymentMethodsJson: paymentMethodsJson,
        customersJson: customersJson,
        generatedAt: generatedAt,
      );
    }
    final db = await open();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    await db.transaction((final Transaction txn) async {
      if (settingsJson != null) {
        await txn.insert(
          'cached_settings',
          <String, Object?>{
            'store_id': storeId,
            'json_payload': jsonEncode(settingsJson),
            'updated_at': generatedAt,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      await txn.delete('cached_categories');
      for (final c in categoriesJson) {
        await txn.insert(
          'cached_categories',
          <String, Object?>{
            'id': (c['id'] as num).toInt(),
            'name_en': c['nameEn']?.toString() ?? '',
            'name_km': c['nameKm']?.toString(),
            'active': (c['active'] as bool? ?? true) ? 1 : 0,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      await txn.delete(
        'cached_products',
        where: 'store_id = ?',
        whereArgs: <Object?>[storeId],
      );
      for (final prod in productsJson) {
        await txn.insert(
          'cached_products',
          <String, Object?>{
            'id': (prod['id'] as num).toInt(),
            'store_id': storeId,
            'sku': prod['sku']?.toString(),
            'barcode': prod['barcode']?.toString(),
            'name_en': prod['nameEn']?.toString() ?? '',
            'name_km': prod['nameKm']?.toString(),
            'price': (prod['price'] as num?)?.toDouble() ?? 0.0,
            'effective_tax_rate': (prod['effectiveTaxRate'] as num?)?.toDouble() ?? 0.0,
            'tax_rate': (prod['taxRate'] as num?)?.toDouble() ?? 0.0,
            'tax_enabled': (prod['taxEnabled'] as bool? ?? false) ? 1 : 0,
            'track_inventory': (prod['trackInventory'] as bool? ?? false) ? 1 : 0,
            'available_sale_qty': (prod['availableSaleQty'] as num?)?.toDouble() ??
                (prod['stock'] as num?)?.toDouble() ??
                0.0,
            'sale_unit_allows_fraction':
                (prod['saleUnitAllowsFraction'] as bool? ?? true) ? 1 : 0,
            'category_id': (prod['categoryId'] as num?)?.toInt(),
            'json_payload': jsonEncode(prod),
            'updated_at': nowIso,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      // Preserve stock deductions for offline sales in this store not yet synced to the server.
      final unsyncedSales = await txn.query(
        'offline_sales',
        columns: <String>['payload_json'],
        where: 'store_id = ? AND sync_status != ?',
        whereArgs: <Object?>[storeId, SyncOutboxStatus.synced],
      );
      for (final saleRow in unsyncedSales) {
        try {
          final payload = jsonDecode(saleRow['payload_json'] as String);
          if (payload is Map && payload['lines'] is List) {
            for (final line in payload['lines'] as List) {
              if (line is Map) {
                final pid = (line['productId'] as num?)?.toInt();
                final qty = (line['quantity'] as num?)?.toDouble();
                if (pid != null && qty != null && qty > 0) {
                  await txn.rawUpdate(
                    'UPDATE cached_products SET available_sale_qty = available_sale_qty - ? WHERE id = ? AND store_id = ?',
                    <Object?>[qty, pid, storeId],
                  );
                }
              }
            }
          }
        } catch (_) {}
      }

      if (paymentMethodsJson.isNotEmpty) {
        await txn.delete('cached_payment_methods');
        for (final m in paymentMethodsJson) {
          await txn.insert(
            'cached_payment_methods',
            <String, Object?>{
              'id': (m['id'] as num).toInt(),
              'code': m['code']?.toString() ?? '',
              'name': m['name']?.toString() ?? '',
              'is_cash': (m['cash'] as bool? ?? m['isCash'] as bool? ?? false) ? 1 : 0,
              'active': (m['active'] as bool? ?? true) ? 1 : 0,
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      }

      if (customersJson.isNotEmpty) {
        await txn.delete('cached_customers');
        for (final c in customersJson) {
          await txn.insert(
            'cached_customers',
            <String, Object?>{
              'id': (c['id'] as num).toInt(),
              'code': c['code']?.toString(),
              'display_name': c['displayName']?.toString() ??
                  c['nameEn']?.toString() ??
                  '',
              'phone': c['phone']?.toString(),
              'email': c['email']?.toString(),
              'loyalty_points': (c['loyaltyPoints'] as num?)?.toInt() ?? 0,
              'credit_limit': (c['creditLimit'] as num?)?.toDouble() ?? 0.0,
              'credit_balance': (c['creditBalance'] as num?)?.toDouble() ?? 0.0,
              'json_payload': jsonEncode(c),
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      }

      await txn.insert(
        'sync_metadata',
        <String, Object?>{
          'meta_key': 'last_bootstrap_at_$storeId',
          'meta_value': generatedAt,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await txn.insert(
        'sync_metadata',
        <String, Object?>{
          'meta_key': 'last_bootstrap_store_id',
          'meta_value': storeId.toString(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
  }

  static Map<String, dynamic> _hydrateProductRow(final Map<String, Object?> row) {
    final map = Map<String, dynamic>.from(jsonDecode(row['json_payload'] as String) as Map);
    final trackInv = (row['track_inventory'] as num?)?.toInt() == 1;
    final qty = (row['available_sale_qty'] as num?)?.toDouble();
    if (trackInv && qty != null) {
      map['availableSaleQty'] = qty;
      map['stock'] = qty;
    }
    return map;
  }

  Future<List<Map<String, dynamic>>> queryCachedProducts({
    required final int storeId,
    final String? query,
    final int? categoryId,
    final int? limit,
    final int? offset,
  }) async {
    if (_isWebUnsupported) {
      return _webCache.queryCachedProducts(
        storeId: storeId,
        query: query,
        categoryId: categoryId,
        limit: limit,
        offset: offset,
      );
    }
    final db = await open();
    final whereParts = <String>['store_id = ?'];
    final args = <Object?>[storeId];
    if (categoryId != null) {
      whereParts.add('category_id = ?');
      args.add(categoryId);
    }
    final trimmed = query?.trim() ?? '';
    if (trimmed.isNotEmpty) {
      whereParts.add('(LOWER(name_en) LIKE ? OR LOWER(name_km) LIKE ? OR LOWER(sku) LIKE ? OR LOWER(barcode) LIKE ?)');
      final pattern = '%${trimmed.toLowerCase()}%';
      args..add(pattern)..add(pattern)..add(pattern)..add(pattern);
    }
    final rows = await db.query(
      'cached_products',
      columns: <String>['json_payload', 'available_sale_qty', 'track_inventory'],
      where: whereParts.join(' AND '),
      whereArgs: args,
      orderBy: 'LOWER(name_en) ASC, id ASC',
      limit: limit,
      offset: offset,
    );
    return rows.map(_hydrateProductRow).toList();
  }

  Future<Map<String, dynamic>?> findCachedProductByBarcode({
    required final int storeId,
    required final String barcode,
  }) async {
    if (_isWebUnsupported) {
      return _webCache.findCachedProductByBarcode(
        storeId: storeId,
        barcode: barcode,
      );
    }
    final norm = barcode.trim();
    if (norm.isEmpty) return null;
    final db = await open();
    final rows = await db.query(
      'cached_products',
      columns: <String>['json_payload', 'available_sale_qty', 'track_inventory'],
      where: 'store_id = ? AND LOWER(barcode) = ?',
      whereArgs: <Object?>[storeId, norm.toLowerCase()],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _hydrateProductRow(rows.first);
  }

  Future<List<Map<String, dynamic>>> queryCachedCategories() async {
    if (_isWebUnsupported) return _webCache.queryCachedCategories();
    final db = await open();
    final rows = await db.query(
      'cached_categories',
      where: 'active = 1',
      orderBy: 'LOWER(name_en) ASC, id ASC',
    );
    return rows
        .map((r) => <String, dynamic>{
              'id': r['id'],
              'nameEn': r['name_en'],
              'nameKm': r['name_km'],
              'active': true,
            })
        .toList();
  }

  Future<List<Map<String, dynamic>>> queryCachedPaymentMethods() async {
    if (_isWebUnsupported) return _webCache.queryCachedPaymentMethods();
    final db = await open();
    final rows = await db.query(
      'cached_payment_methods',
      where: 'active = 1',
      orderBy: 'id ASC',
    );
    return rows
        .map((r) => <String, dynamic>{
              'id': r['id'],
              'code': r['code'],
              'name': r['name'],
              'cash': (r['is_cash'] as num?)?.toInt() == 1,
              'active': true,
            })
        .toList();
  }

  Future<List<Map<String, dynamic>>> queryCachedCustomers({final String? query}) async {
    if (_isWebUnsupported) return _webCache.queryCachedCustomers(query: query);
    final db = await open();
    final trimmed = query?.trim() ?? '';
    final List<Map<String, Object?>> rows;
    if (trimmed.isEmpty) {
      rows = await db.query(
        'cached_customers',
        columns: <String>['json_payload'],
        orderBy: 'LOWER(display_name) ASC',
        limit: 200,
      );
    } else {
      final p = '%${trimmed.toLowerCase()}%';
      rows = await db.query(
        'cached_customers',
        columns: <String>['json_payload'],
        where: 'LOWER(display_name) LIKE ? OR LOWER(phone) LIKE ? OR LOWER(code) LIKE ?',
        whereArgs: <Object?>[p, p, p],
        orderBy: 'LOWER(display_name) ASC',
        limit: 100,
      );
    }
    return rows
        .map((r) => Map<String, dynamic>.from(jsonDecode(r['json_payload'] as String) as Map))
        .toList();
  }

  Future<Map<String, dynamic>?> getCachedSettings(final int storeId) async {
    if (_isWebUnsupported) return _webCache.getCachedSettings(storeId);
    final db = await open();
    final rows = await db.query(
      'cached_settings',
      columns: <String>['json_payload'],
      where: 'store_id = ?',
      whereArgs: <Object?>[storeId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Map<String, dynamic>.from(jsonDecode(rows.first['json_payload'] as String) as Map);
  }

  Future<String?> getMetadata(final String key) async {
    if (_isWebUnsupported) return _webCache.getMetadata(key);
    final db = await open();
    final rows = await db.query(
      'sync_metadata',
      columns: <String>['meta_value'],
      where: 'meta_key = ?',
      whereArgs: <Object?>[key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['meta_value'] as String?;
  }

  Future<void> setMetadata(final String key, final String value) async {
    if (_isWebUnsupported) {
      await _webCache.setMetadata(key, value);
      return;
    }
    final db = await open();
    await db.insert(
      'sync_metadata',
      <String, Object?>{'meta_key': key, 'meta_value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> upsertCachedProduct({
    required final int storeId,
    required final Map<String, dynamic> productJson,
  }) async {
    if (_isWebUnsupported) {
      await _webCache.upsertCachedProduct(storeId: storeId, productJson: productJson);
      return;
    }
    final int? id = (productJson['id'] as num?)?.toInt();
    if (id == null) return;
    final db = await open();
    await db.insert(
      'cached_products',
      <String, Object?>{
        'id': id,
        'store_id': storeId,
        'sku': productJson['sku']?.toString(),
        'barcode': productJson['barcode']?.toString(),
        'name_en': productJson['nameEn']?.toString() ?? '',
        'name_km': productJson['nameKm']?.toString(),
        'price': (productJson['price'] as num?)?.toDouble() ?? 0.0,
        'effective_tax_rate': (productJson['effectiveTaxRate'] as num?)?.toDouble() ?? 0.0,
        'tax_rate': (productJson['taxRate'] as num?)?.toDouble() ?? 0.0,
        'tax_enabled': (productJson['taxEnabled'] as bool? ?? false) ? 1 : 0,
        'track_inventory': (productJson['trackInventory'] as bool? ?? false) ? 1 : 0,
        'available_sale_qty': (productJson['availableSaleQty'] as num?)?.toDouble() ??
            (productJson['stock'] as num?)?.toDouble() ??
            0.0,
        'sale_unit_allows_fraction':
            (productJson['saleUnitAllowsFraction'] as bool? ?? true) ? 1 : 0,
        'category_id': (productJson['categoryId'] as num?)?.toInt(),
        'json_payload': jsonEncode(productJson),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteCachedProduct({
    required final int storeId,
    required final int productId,
  }) async {
    if (_isWebUnsupported) {
      await _webCache.deleteCachedProduct(storeId: storeId, productId: productId);
      return;
    }
    final db = await open();
    await db.delete(
      'cached_products',
      where: 'id = ? AND store_id = ?',
      whereArgs: <Object?>[productId, storeId],
    );
  }

  Future<void> upsertCachedCustomer(final Map<String, dynamic> customerJson) async {
    if (_isWebUnsupported) {
      await _webCache.upsertCachedCustomer(customerJson);
      return;
    }
    final int? id = (customerJson['id'] as num?)?.toInt();
    if (id == null) return;
    final db = await open();
    await db.insert(
      'cached_customers',
      <String, Object?>{
        'id': id,
        'code': customerJson['code']?.toString(),
        'display_name': customerJson['displayName']?.toString() ??
            customerJson['nameEn']?.toString() ??
            '',
        'phone': customerJson['phone']?.toString(),
        'email': customerJson['email']?.toString(),
        'loyalty_points': (customerJson['loyaltyPoints'] as num?)?.toInt() ?? 0,
        'credit_limit': (customerJson['creditLimit'] as num?)?.toDouble() ?? 0.0,
        'credit_balance': (customerJson['creditBalance'] as num?)?.toDouble() ?? 0.0,
        'json_payload': jsonEncode(customerJson),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteCachedCustomer(final int customerId) async {
    if (_isWebUnsupported) {
      await _webCache.deleteCachedCustomer(customerId);
      return;
    }
    final db = await open();
    await db.delete(
      'cached_customers',
      where: 'id = ?',
      whereArgs: <Object?>[customerId],
    );
  }

  // ── Atomic Offline Sale & Outbox Write ────────────────────────────────────

  /// Atomically generates a local sequence reference (`OFF-...`), saves the
  /// offline receipt ledger row, enqueues the FIFO sync payload, decrements cached
  /// stock best-effort, and removes any consumed local held ticket.
  Future<OfflineSaleRecord> recordOfflineSale({
    required final String clientRef,
    required final String terminalShortCode,
    required final int storeId,
    required final int? shiftId,
    required final double grandTotal,
    required final double paidAmount,
    required final Map<String, dynamic> syncPayload,
    required final List<({int productId, double qty})> stockDeductions,
    final String? consumedLocalHeldTicketId,
    final Map<String, dynamic>? receiptSnapshot,
  }) async {
    final db = await open();
    final now = DateTime.now().toUtc();
    final nowIso = now.toIso8601String();
    final localDateKey =
        '${now.toLocal().year.toString().padLeft(4, '0')}${now.toLocal().month.toString().padLeft(2, '0')}${now.toLocal().day.toString().padLeft(2, '0')}';

    return db.transaction((final Transaction txn) async {
      // Idempotency guard on local DB level too.
      final existing = await txn.query(
        'offline_sales',
        where: 'client_ref = ?',
        whereArgs: <Object?>[clientRef],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        return OfflineSaleRecord.fromRow(existing.first);
      }

      final counterKey = 'OFF-$storeId-$localDateKey';
      final counterRows = await txn.query(
        'offline_sequence_counters',
        columns: <String>['next_value'],
        where: 'counter_key = ?',
        whereArgs: <Object?>[counterKey],
        limit: 1,
      );
      final seq = counterRows.isEmpty
          ? 1
          : ((counterRows.first['next_value'] as num).toInt() + 1);
      await txn.insert(
        'offline_sequence_counters',
        <String, Object?>{'counter_key': counterKey, 'next_value': seq},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

      final offlineReceiptRef =
          'OFF-$terminalShortCode-$localDateKey-${seq.toString().padLeft(4, '0')}';

      final fullPayload = Map<String, dynamic>.from(syncPayload)
        ..['clientRef'] = clientRef
        ..['offlineReceiptRef'] = offlineReceiptRef
        ..['clientCreatedAt'] = syncPayload['clientCreatedAt'] ?? nowIso;
      final payloadJson = jsonEncode(fullPayload);

      final row = <String, Object?>{
        'client_ref': clientRef,
        'offline_receipt_ref': offlineReceiptRef,
        'server_sale_id': null,
        'server_invoice_number': null,
        'store_id': storeId,
        'shift_id': shiftId,
        'grand_total': grandTotal,
        'paid_amount': paidAmount,
        'status': 'PAID',
        'payload_json': payloadJson,
        'sync_status': SyncOutboxStatus.pending,
        'sync_warning': null,
        'last_error': null,
        'created_at': nowIso,
      };
      await txn.insert('offline_sales', row);

      await txn.insert('sync_outbox', <String, Object?>{
        'entity_type': 'SALE',
        'client_ref': clientRef,
        'payload_json': payloadJson,
        'status': SyncOutboxStatus.pending,
        'retry_count': 0,
        'next_attempt_at': null,
        'last_error': null,
        'created_at': nowIso,
      });

      for (final item in stockDeductions) {
        await txn.rawUpdate(
          'UPDATE cached_products SET available_sale_qty = available_sale_qty - ? WHERE id = ? AND store_id = ?',
          <Object?>[item.qty, item.productId, storeId],
        );
      }

      if (receiptSnapshot != null) {
        await txn.insert(
          'sync_metadata',
          <String, Object?>{
            'meta_key': 'receipt_snap_$clientRef',
            'meta_value': jsonEncode(receiptSnapshot),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      if (consumedLocalHeldTicketId != null) {
        await txn.delete(
          'offline_held_tickets',
          where: 'local_id = ?',
          whereArgs: <Object?>[consumedLocalHeldTicketId],
        );
      }

      return OfflineSaleRecord.fromRow(row);
    });
  }

  // ── Outbox Worker Operations ──────────────────────────────────────────────

  Future<({int pending, int conflict})> getOutboxCounts() async {
    if (_isWebUnsupported) return (pending: 0, conflict: 0);
    final db = await open();
    final rows = await db.rawQuery(
      'SELECT status, COUNT(*) AS cnt FROM sync_outbox WHERE status IN (?, ?, ?) GROUP BY status',
      <Object?>[
        SyncOutboxStatus.pending,
        SyncOutboxStatus.inFlight,
        SyncOutboxStatus.conflict,
      ],
    );
    var pending = 0;
    var conflict = 0;
    for (final r in rows) {
      final st = r['status'] as String?;
      final cnt = (r['cnt'] as num?)?.toInt() ?? 0;
      if (st == SyncOutboxStatus.pending || st == SyncOutboxStatus.inFlight) {
        pending += cnt;
      } else if (st == SyncOutboxStatus.conflict) {
        conflict += cnt;
      }
    }
    return (pending: pending, conflict: conflict);
  }

  Future<OfflineOutboxItem?> claimNextDuePendingOutboxItem() async {
    final db = await open();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    return db.transaction((final Transaction txn) async {
      final rows = await txn.query(
        'sync_outbox',
        where: 'status = ? AND (next_attempt_at IS NULL OR next_attempt_at <= ?)',
        whereArgs: <Object?>[SyncOutboxStatus.pending, nowIso],
        orderBy: 'id ASC',
        limit: 1,
      );
      if (rows.isEmpty) return null;
      final item = OfflineOutboxItem.fromRow(rows.first);
      await txn.update(
        'sync_outbox',
        <String, Object?>{'status': SyncOutboxStatus.inFlight},
        where: 'id = ?',
        whereArgs: <Object?>[item.id],
      );
      return OfflineOutboxItem(
        id: item.id,
        entityType: item.entityType,
        clientRef: item.clientRef,
        payloadJson: item.payloadJson,
        status: SyncOutboxStatus.inFlight,
        retryCount: item.retryCount,
        nextAttemptAt: item.nextAttemptAt,
        lastError: item.lastError,
        createdAt: item.createdAt,
      );
    });
  }

  Future<void> markOutboxSynced({
    required final int outboxId,
    required final String clientRef,
    required final int? serverSaleId,
    required final String? serverInvoiceNumber,
    final String? warnings,
  }) async {
    final db = await open();
    await db.transaction((final Transaction txn) async {
      await txn.update(
        'sync_outbox',
        <String, Object?>{
          'status': SyncOutboxStatus.synced,
          'last_error': null,
          'next_attempt_at': null,
        },
        where: 'id = ?',
        whereArgs: <Object?>[outboxId],
      );
      await txn.update(
        'offline_sales',
        <String, Object?>{
          'sync_status': SyncOutboxStatus.synced,
          'server_sale_id': serverSaleId,
          'server_invoice_number': serverInvoiceNumber,
          'sync_warning': warnings,
          'last_error': null,
        },
        where: 'client_ref = ?',
        whereArgs: <Object?>[clientRef],
      );
    });
  }

  Future<void> markOutboxConflict({
    required final int outboxId,
    required final String clientRef,
    required final String error,
  }) async {
    final db = await open();
    await db.transaction((final Transaction txn) async {
      await txn.update(
        'sync_outbox',
        <String, Object?>{
          'status': SyncOutboxStatus.conflict,
          'last_error': error,
        },
        where: 'id = ?',
        whereArgs: <Object?>[outboxId],
      );
      await txn.update(
        'offline_sales',
        <String, Object?>{
          'sync_status': SyncOutboxStatus.conflict,
          'last_error': error,
        },
        where: 'client_ref = ?',
        whereArgs: <Object?>[clientRef],
      );
    });
  }

  Future<void> scheduleOutboxRetry({
    required final int outboxId,
    required final String clientRef,
    required final int nextRetryCount,
    required final DateTime nextAttemptAt,
    required final String error,
  }) async {
    final db = await open();
    await db.transaction((final Transaction txn) async {
      await txn.update(
        'sync_outbox',
        <String, Object?>{
          'status': SyncOutboxStatus.pending,
          'retry_count': nextRetryCount,
          'next_attempt_at': nextAttemptAt.toUtc().toIso8601String(),
          'last_error': error,
        },
        where: 'id = ?',
        whereArgs: <Object?>[outboxId],
      );
      await txn.update(
        'offline_sales',
        <String, Object?>{'last_error': error},
        where: 'client_ref = ?',
        whereArgs: <Object?>[clientRef],
      );
    });
  }

  Future<void> releaseInFlightBackToPending(final int outboxId) async {
    final db = await open();
    await db.update(
      'sync_outbox',
      <String, Object?>{'status': SyncOutboxStatus.pending},
      where: 'id = ?',
      whereArgs: <Object?>[outboxId],
    );
  }

  Future<void> retryConflictItem(final String clientRef) async {
    final db = await open();
    await db.transaction((final Transaction txn) async {
      await txn.update(
        'sync_outbox',
        <String, Object?>{
          'status': SyncOutboxStatus.pending,
          'retry_count': 0,
          'next_attempt_at': null,
          'last_error': null,
        },
        where: 'client_ref = ?',
        whereArgs: <Object?>[clientRef],
      );
      await txn.update(
        'offline_sales',
        <String, Object?>{
          'sync_status': SyncOutboxStatus.pending,
          'last_error': null,
        },
        where: 'client_ref = ?',
        whereArgs: <Object?>[clientRef],
      );
    });
  }

  Future<List<OfflineSaleRecord>> listOfflineSales({
    final int limit = 100,
    final int? storeId,
  }) async {
    if (_isWebUnsupported) return const <OfflineSaleRecord>[];
    final db = await open();
    final rows = await db.query(
      'offline_sales',
      where: storeId != null ? 'store_id = ?' : null,
      whereArgs: storeId != null ? <Object?>[storeId] : null,
      orderBy: 'created_at DESC',
      limit: limit,
    );
    return rows.map(OfflineSaleRecord.fromRow).toList();
  }

  // ── Local Held Tickets ────────────────────────────────────────────────────

  Future<List<Map<String, dynamic>>> listHeldTickets({final int? storeId}) async {
    if (_isWebUnsupported) {
      return _webCache.listHeldTickets(storeId: storeId);
    }
    final db = await open();
    final rows = await db.query(
      'offline_held_tickets',
      where: storeId != null ? 'store_id = ?' : null,
      whereArgs: storeId != null ? <Object?>[storeId] : null,
      orderBy: 'updated_at DESC',
    );
    return rows
        .map((r) => Map<String, dynamic>.from(jsonDecode(r['payload_json'] as String) as Map))
        .toList();
  }

  Future<Map<String, dynamic>> upsertHeldTicket(final Map<String, dynamic> ticketData) async {
    if (_isWebUnsupported) {
      return _webCache.upsertHeldTicket(ticketData);
    }
    final db = await open();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    return db.transaction((final Transaction txn) async {
      final rawId = ticketData['id']?.toString();
      final parsedInt = rawId != null ? int.tryParse(rawId) : null;
      final int numericId;
      if (parsedInt != null && parsedInt < 0) {
        numericId = parsedInt;
      } else {
        final counterRows = await txn.query(
          'offline_sequence_counters',
          columns: <String>['next_value'],
          where: 'counter_key = ?',
          whereArgs: const <Object?>['LOCAL_HELD_TICKET'],
          limit: 1,
        );
        final seq = counterRows.isEmpty
            ? 1
            : ((counterRows.first['next_value'] as num).toInt() + 1);
        await txn.insert(
          'offline_sequence_counters',
          <String, Object?>{'counter_key': 'LOCAL_HELD_TICKET', 'next_value': seq},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        numericId = -seq;
      }
      final localId = numericId.toString();
      final copy = Map<String, dynamic>.from(ticketData)
        ..['id'] = numericId
        ..['localId'] = localId
        ..['localOnly'] = true
        ..['updatedAt'] = nowIso;
      await txn.insert(
        'offline_held_tickets',
        <String, Object?>{
          'local_id': localId,
          'server_sale_id': (ticketData['serverSaleId'] as num?)?.toInt(),
          'store_id': (ticketData['storeId'] as num?)?.toInt(),
          'shift_id': (ticketData['shiftId'] as num?)?.toInt(),
          'status': copy['status']?.toString() ?? 'HOLD',
          'payload_json': jsonEncode(copy),
          'updated_at': nowIso,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      return copy;
    });
  }

  Future<Map<String, dynamic>?> releaseLocalInProgressTicket(final String ticketId) async {
    if (_isWebUnsupported) {
      return _webCache.releaseLocalInProgressTicket(ticketId);
    }
    final db = await open();
    final rows = await db.query(
      'offline_held_tickets',
      where: 'local_id = ?',
      whereArgs: <Object?>[ticketId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final payload = Map<String, dynamic>.from(jsonDecode(rows.first['payload_json'] as String) as Map)
      ..['status'] = 'open'
      ..['updatedAt'] = DateTime.now().toUtc().toIso8601String();
    await db.update(
      'offline_held_tickets',
      <String, Object?>{
        'status': 'HOLD',
        'payload_json': jsonEncode(payload),
        'updated_at': payload['updatedAt'],
      },
      where: 'local_id = ?',
      whereArgs: <Object?>[ticketId],
    );
    return payload;
  }

  Future<void> deleteHeldTicket(final String localId) async {
    if (_isWebUnsupported) {
      await _webCache.deleteHeldTicket(localId);
      return;
    }
    final db = await open();
    await db.delete(
      'offline_held_tickets',
      where: 'local_id = ?',
      whereArgs: <Object?>[localId],
    );
  }

  static String _serverHeldSnapshotKey(final int? storeId) =>
      'cached_server_held_tickets_${storeId ?? 'all'}';

  Future<List<Map<String, dynamic>>> getCachedServerHeldTickets({
    final int? storeId,
  }) async {
    if (_isWebUnsupported) {
      return _webCache.getCachedServerHeldTickets(storeId: storeId);
    }
    final raw = await getMetadata(_serverHeldSnapshotKey(storeId));
    if (raw == null || raw.isEmpty) return const <Map<String, dynamic>>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <Map<String, dynamic>>[];
      return decoded
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .where((r) =>
              (r['status']?.toString() ?? '').toLowerCase() != 'in_progress')
          .map((e) => e..['cachedSnapshot'] = true)
          .toList();
    } catch (_) {
      return const <Map<String, dynamic>>[];
    }
  }

  Future<void> replaceCachedServerHeldTickets(
    final List<Map<String, dynamic>> tickets, {
    final int? storeId,
  }) async {
    if (_isWebUnsupported) {
      await _webCache.replaceCachedServerHeldTickets(tickets, storeId: storeId);
      return;
    }
    final sanitized = tickets
        .where((r) =>
            (r['status']?.toString() ?? '').toLowerCase() != 'in_progress')
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    await setMetadata(_serverHeldSnapshotKey(storeId), jsonEncode(sanitized));
  }

  /// Removes `SYNCED` history older than [retention] so SQLite stays compact
  /// over long-term use. Unsynced `PENDING`, `IN_FLIGHT`, and `CONFLICT` rows
  /// are never deleted regardless of age.
  Future<int> pruneSyncedHistory({
    final Duration retention = const Duration(days: 30),
  }) async {
    if (_isWebUnsupported) return 0;
    final db = await open();
    final cutoffIso =
        DateTime.now().toUtc().subtract(retention).toIso8601String();
    return db.transaction((final Transaction txn) async {
      final oldSales = await txn.query(
        'offline_sales',
        columns: <String>['client_ref'],
        where: 'sync_status = ? AND created_at < ?',
        whereArgs: <Object?>[SyncOutboxStatus.synced, cutoffIso],
      );
      for (final row in oldSales) {
        final ref = row['client_ref'] as String?;
        if (ref != null) {
          await txn.delete(
            'sync_metadata',
            where: 'meta_key = ?',
            whereArgs: <Object?>['receipt_snap_$ref'],
          );
        }
      }
      await txn.delete(
        'sync_outbox',
        where: 'status = ? AND created_at < ?',
        whereArgs: <Object?>[SyncOutboxStatus.synced, cutoffIso],
      );
      return txn.delete(
        'offline_sales',
        where: 'sync_status = ? AND created_at < ?',
        whereArgs: <Object?>[SyncOutboxStatus.synced, cutoffIso],
      );
    });
  }
}

final Provider<OfflineDatabase> offlineDatabaseProvider =
    Provider<OfflineDatabase>((final Ref ref) => OfflineDatabase.instance);
