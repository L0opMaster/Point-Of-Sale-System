import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/config/app_config.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/store_scoped_reads.dart';
import '../../../core/storage/offline_database.dart';
import 'cart_service.dart';

/// Abstract service for held ticket operations in POS.
/// Extend this class to provide concrete implementations.
///
/// Consider returning a Result/Either type for error handling.
abstract class HeldTicketService {
  static const String endpoint = '/api/pos/open-tickets';

  /// API service dependency (may be unused by local impls)
  final ApiService api;

  /// Cart service dependency (unused by default but kept for symmetry)
  final CartService cartService;

  HeldTicketService(final ApiService api, final CartService cartService)
    : api = api,
      cartService = cartService;

  /// Fetch held tickets (raw JSON maps)
  Future<List<Map<String, dynamic>>> fetchHeldTickets();

  /// Reads locally cached held-ticket snapshots (offline-created + read
  /// snapshots) without waiting for network, never granting `in_progress`
  /// locks. Implementations without local caching return an empty list.
  Future<List<Map<String, dynamic>>> readCachedHeldTickets() async =>
      const <Map<String, dynamic>>[];

  /// Hold a ticket. Returns the created/updated ticket (including its
  /// backend `id`) on success, or null on failure.
  Future<Map<String, dynamic>?> holdTicket({
    required final Map<String, dynamic> ticketData,
  });

  /// Release a held ticket
  Future<bool> releaseTicket({required final String ticketId});

  /// Deletes (voids) a held ticket with the reason and, when the ticket was sent to the kitchen or paid on, a manager's one-time
  /// approval token (`POST /api/pos/open-tickets/{id}/void`). The ticket is kept on the server as a voided record. Implementations
  /// that keep tickets locally simply release it.
  Future<bool> voidTicket({
    required final String ticketId,
    final String? reason,
    final String? approvalToken,
  }) =>
      releaseTicket(ticketId: ticketId);

  /// Manager/admin recovery for a ticket stuck `in_progress` (e.g. the
  /// terminal that resumed it disappeared before Hold/Pay/Clear) — moves it
  /// back to `HOLD` on the backend without touching its items. See
  /// HeldTicketService#release on the backend. Returns the updated ticket
  /// (including its refreshed `status`) on success, or null on failure.
  Future<Map<String, dynamic>?> releaseInProgressTicket({
    required final String ticketId,
    final String? reason,
  });
}

// ══ OFFLINE ════════════════════════════════════════════════════════════
/// In-memory implementation with SharedPreferences persistence.
/// Used when sync is disabled or in tests. Held tickets are kept in the
/// in-memory `_store` map and mirrored to SharedPreferences under key
/// `_prefsKey` ('held_tickets_local') on every write, and reloaded from
/// there on construction (`_loadFromPrefs`) — no network calls at all.
/// Selected when `AppConfig.enableHeldTicketSync == false`.
class LocalHeldTicketService extends HeldTicketService {
  static const String _prefsKey = 'held_tickets_local';

  final Map<String, Map<String, dynamic>> _store = {};
  int _nextId = 1;

  LocalHeldTicketService(super.api, super.cartService) {
    _loadFromPrefs();
  }

  Future<void> _loadFromPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonStr = prefs.getString(_prefsKey);
      if (jsonStr != null) {
        final List<dynamic> list = json.decode(jsonStr) as List<dynamic>;
        for (final item in list) {
          final map = item as Map<String, dynamic>;
          final id = map['id']?.toString() ?? '${_nextId++}';
          _store[id] = map;
        }
        // update _nextId to be higher than any stored id
        for (final key in _store.keys) {
          final parsed = int.tryParse(key);
          if (parsed != null && parsed >= _nextId) {
            _nextId = parsed + 1;
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _saveToPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = _store.values.toList();
      await prefs.setString(_prefsKey, json.encode(list));
    } catch (_) {}
  }

  @override
  Future<List<Map<String, dynamic>>> fetchHeldTickets() async {
    return _store.values.toList();
  }

  @override
  Future<Map<String, dynamic>?> holdTicket({
    required Map<String, dynamic> ticketData,
  }) async {
    final providedId = ticketData['id']?.toString();
    if (providedId != null && _store.containsKey(providedId)) {
      final copy = Map<String, dynamic>.from(ticketData);
      copy['id'] = providedId;
      _store[providedId] = copy;
      await _saveToPrefs();
      return copy;
    }

    final id = (_nextId++).toString();
    final copy = Map<String, dynamic>.from(ticketData);
    copy['id'] = id;
    _store[id] = copy;
    await _saveToPrefs();
    return copy;
  }

  @override
  Future<bool> releaseTicket({required String ticketId}) async {
    _store.remove(ticketId);
    await _saveToPrefs();
    return true;
  }

  @override
  Future<Map<String, dynamic>?> releaseInProgressTicket({
    required String ticketId,
    String? reason,
  }) async {
    final ticket = _store[ticketId];
    if (ticket == null) return null;
    final updated = Map<String, dynamic>.from(ticket)..['status'] = 'HOLD';
    _store[ticketId] = updated;
    await _saveToPrefs();
    return updated;
  }
}

// ══ ONLINE ═════════════════════════════════════════════════════════════
/// Network-backed implementation that calls the backend REST API
/// (`HeldTicketService.endpoint` = '/api/pos/open-tickets') via
/// [ApiService]. No local persistence — every read/write round-trips to
/// the server. Selected when `AppConfig.enableHeldTicketSync == true`.
class ApiHeldTicketService extends HeldTicketService {
  ApiHeldTicketService(super.api, super.cartService);

  static bool _isLocalTicketId(final Object? raw) {
    if (raw == null) return false;
    final s = raw.toString();
    if (s.startsWith('local-')) return true;
    final parsed = int.tryParse(s);
    return parsed != null && parsed < 0;
  }

  static List<Map<String, dynamic>> _mergeLocalAndSnapshots(
    final List<Map<String, dynamic>> local,
    final List<Map<String, dynamic>> snapshots,
  ) {
    if (local.isEmpty) return snapshots;
    if (snapshots.isEmpty) return local;
    final seenIds =
        local.map((e) => e['id']?.toString()).whereType<String>().toSet();
    return <Map<String, dynamic>>[
      ...local,
      ...snapshots.where((s) => !seenIds.contains(s['id']?.toString())),
    ];
  }

  @override
  Future<List<Map<String, dynamic>>> readCachedHeldTickets() async {
    if (kIsWeb) return const <Map<String, dynamic>>[];
    final storeId = StoreScopedReads.currentStoreId;
    List<Map<String, dynamic>> local = const <Map<String, dynamic>>[];
    List<Map<String, dynamic>> cached = const <Map<String, dynamic>>[];
    try {
      local = await OfflineDatabase.instance.listHeldTickets(storeId: storeId);
    } catch (_) {}
    try {
      cached = await OfflineDatabase.instance
          .getCachedServerHeldTickets(storeId: storeId);
    } catch (_) {}
    return _mergeLocalAndSnapshots(local, cached);
  }

  @override
  Future<List<Map<String, dynamic>>> fetchHeldTickets() async {
    final storeId = StoreScopedReads.currentStoreId;
    List<Map<String, dynamic>> local = const <Map<String, dynamic>>[];
    if (!kIsWeb) {
      try {
        local =
            await OfflineDatabase.instance.listHeldTickets(storeId: storeId);
      } catch (_) {}
    }
    try {
      final resp = await api.get<List<dynamic>>(HeldTicketService.endpoint);
      final remote = resp
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      if (!kIsWeb) {
        try {
          await OfflineDatabase.instance
              .replaceCachedServerHeldTickets(remote, storeId: storeId);
        } catch (_) {}
      }
      if (local.isEmpty) return remote;
      return <Map<String, dynamic>>[...local, ...remote];
    } on NetworkUnavailableException {
      if (!kIsWeb) {
        List<Map<String, dynamic>> cached = const <Map<String, dynamic>>[];
        try {
          cached = await OfflineDatabase.instance
              .getCachedServerHeldTickets(storeId: storeId);
        } catch (_) {}
        return _mergeLocalAndSnapshots(local, cached);
      }
      rethrow;
    }
  }

  @override
  Future<Map<String, dynamic>?> holdTicket({
    required Map<String, dynamic> ticketData,
  }) async {
    final Map<String, dynamic> payload = Map<String, dynamic>.from(ticketData);
    if (!payload.containsKey('storeId') &&
        StoreScopedReads.currentStoreId != null) {
      payload['storeId'] = StoreScopedReads.currentStoreId;
    }
    final isServerTicket =
        payload['id'] != null && !_isLocalTicketId(payload['id']);
    if (_isLocalTicketId(payload['id']) && !kIsWeb) {
      return OfflineDatabase.instance.upsertHeldTicket(payload);
    }
    try {
      return await api.post<Map<String, dynamic>>(
        HeldTicketService.endpoint,
        data: payload,
      );
    } on NetworkUnavailableException {
      if (!kIsWeb && !isServerTicket) {
        return OfflineDatabase.instance.upsertHeldTicket(payload);
      }
      rethrow;
    }
  }

  @override
  Future<bool> releaseTicket({required String ticketId}) async {
    if (_isLocalTicketId(ticketId) && !kIsWeb) {
      await OfflineDatabase.instance.deleteHeldTicket(ticketId);
      return true;
    }
    await api.delete<void>('${HeldTicketService.endpoint}/$ticketId');
    return true;
  }

  @override
  Future<bool> voidTicket({
    required String ticketId,
    String? reason,
    String? approvalToken,
  }) async {
    if (_isLocalTicketId(ticketId) && !kIsWeb) {
      await OfflineDatabase.instance.deleteHeldTicket(ticketId);
      return true;
    }
    await api.post<dynamic>(
      '${HeldTicketService.endpoint}/$ticketId/void',
      data: {
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
        if (approvalToken != null) 'approvalToken': approvalToken,
      },
    );
    return true;
  }

  @override
  Future<Map<String, dynamic>?> releaseInProgressTicket({
    required String ticketId,
    String? reason,
  }) async {
    if (_isLocalTicketId(ticketId) && !kIsWeb) {
      return OfflineDatabase.instance.releaseLocalInProgressTicket(ticketId);
    }
    return api.post<Map<String, dynamic>>(
      '${HeldTicketService.endpoint}/$ticketId/release',
      data: {if (reason != null && reason.isNotEmpty) 'reason': reason},
    );
  }
}

// ══ SWITCH POINT ═══════════════════════════════════════════════════════
/// Provider for HeldTicketService.
/// Selects the network (ONLINE) or local (OFFLINE) implementation via the
/// `AppConfig.enableHeldTicketSync` config flag. Consumers (e.g. the held
/// tickets / open tickets screens) just `ref.read(heldTicketServiceProvider)`
/// and call the abstract HeldTicketService API.
final Provider<HeldTicketService> heldTicketServiceProvider =
    Provider<HeldTicketService>((final ref) {
      final ApiService api = ref.read(apiServiceProvider);
      final CartService cartService = ref.read(cartServiceProvider);
      if (AppConfig.enableHeldTicketSync) {
        // -> ONLINE
        return ApiHeldTicketService(api, cartService);
      }
      // -> OFFLINE
      return LocalHeldTicketService(api, cartService);
    });
