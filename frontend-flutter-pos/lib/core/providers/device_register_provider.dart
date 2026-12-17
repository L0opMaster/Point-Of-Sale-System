import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/auth_models.dart';
import '../models/device_register_context.dart';
import '../services/api_service.dart';
import '../services/store_scoped_reads.dart';
import '../services/device_register_service.dart';
import '../services/terminal_id_service.dart';
import 'auth_provider.dart';
import 'me_provider.dart';

/// The register this POS device is bound to, as reported by the backend.
///
/// Loaded once after a login (and when a stored session is restored at
/// startup), cleared on logout, refreshable on demand. It is never loaded per
/// widget rebuild. The terminal id lives elsewhere and survives all of this.
class DeviceRegisterNotifier
    extends StateNotifier<AsyncValue<DeviceRegisterContext?>> {
  DeviceRegisterNotifier(
    this._service, {
    final bool Function()? isOfflineSession,
  }) : _isOfflineSession = isOfflineSession,
       super(const AsyncValue.data(null));

  static const String _cacheKey = 'cached_device_register_context_v1';

  final DeviceRegisterService _service;
  final bool Function()? _isOfflineSession;

  void _applyContext(final DeviceRegisterContext context) {
    ApiService.boundRegisterId = context.deviceBound ? context.registerId : null;
    StoreScopedReads.deviceStoreId =
        context.deviceBound && context.registerActive ? context.storeId : null;
    state = AsyncValue.data(context);
  }

  Future<void> _saveCached(final DeviceRegisterContext context) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cacheKey, jsonEncode(context.toCacheJson()));
    } catch (_) {}
  }

  Future<DeviceRegisterContext?> _loadCached() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final ctx = DeviceRegisterContext.fromJson(Map<String, dynamic>.from(decoded));
      final localTerminal = await TerminalIdService.getOrCreate();
      if (ctx.terminalId != null && ctx.terminalId != localTerminal) {
        return null;
      }
      return ctx;
    } catch (_) {
      return null;
    }
  }

  Future<void> load() async {
    if (!mounted) return;
    if (_isOfflineSession?.call() ?? false) {
      final cached = await _loadCached();
      if (!mounted) return;
      if (cached != null) {
        _applyContext(cached);
        return;
      }
    }
    try {
      final context = await _service.fetchCurrent();
      if (!mounted) return;
      _applyContext(context);
      unawaited(_saveCached(context));
    } on NetworkUnavailableException catch (error, stackTrace) {
      final cached = await _loadCached();
      if (!mounted) return;
      if (cached != null) {
        _applyContext(cached);
        return;
      }
      ApiService.boundRegisterId = null;
      StoreScopedReads.deviceStoreId = null;
      state = AsyncValue.error(error, stackTrace);
    } on ApiException catch (error, stackTrace) {
      if (error.statusCode == 401 && (_isOfflineSession?.call() ?? false)) {
        final cached = await _loadCached();
        if (!mounted) return;
        if (cached != null) {
          _applyContext(cached);
          return;
        }
      }
      if (!mounted) return;
      ApiService.boundRegisterId = null;
      StoreScopedReads.deviceStoreId = null;
      state = AsyncValue.error(error, stackTrace);
    } catch (error, stackTrace) {
      if (!mounted) return;
      // Unknown is not "bound": send no register until the backend confirms one.
      ApiService.boundRegisterId = null;
      StoreScopedReads.deviceStoreId = null;
      state = AsyncValue.error(error, stackTrace);
    }
  }

  Future<void> refresh() => load();

  /// Logout: forget the register context. The terminal id is NOT touched.
  void clear() {
    ApiService.boundRegisterId = null;
    StoreScopedReads.deviceStoreId = null;
    if (mounted) state = const AsyncValue.data(null);
  }
}

final StateNotifierProvider<DeviceRegisterNotifier,
        AsyncValue<DeviceRegisterContext?>> deviceRegisterProvider =
    StateNotifierProvider<DeviceRegisterNotifier,
        AsyncValue<DeviceRegisterContext?>>((final ref) {
  final notifier = DeviceRegisterNotifier(
    ref.watch(deviceRegisterServiceProvider),
    isOfflineSession: () => ref.read(authProvider.notifier).isOfflineSession,
  );
  bool disposed = false;
  ref.onDispose(() => disposed = true);
  ref.listen<User?>(currentUserProvider, (final User? previous, final User? next) {
    if (next == null) {
      if (!disposed) notifier.clear();
    } else if (previous?.id != next.id) {
      Future<void>.microtask(() {
        if (!disposed) notifier.load();
      });
    }
  });
  ref.listen<bool>(deviceControlPolicyProvider.select((p) => p.requireDeviceRegisterBinding),
      (final bool? previous, final bool next) {
    if (previous != null && previous != next && ref.read(currentUserProvider) != null) {
      Future<void>.microtask(() {
        if (!disposed) notifier.load();
      });
    }
  });
  // A session restored at startup (or a provider created after login) is
  // already signed in: load once now, outside the build.
  if (ref.read(currentUserProvider) != null) {
    Future<void>.microtask(() {
      if (!disposed) notifier.load();
    });
  }
  return notifier;
});
