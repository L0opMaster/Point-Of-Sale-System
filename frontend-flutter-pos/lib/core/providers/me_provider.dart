import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/auth_models.dart';
import '../services/api_service.dart';
import 'auth_provider.dart';

/// The store rules the server reports with `GET /api/auth/me` (the same numbers as POS settings: nothing is hardcoded here).
@immutable
class StorePolicy {
  const StorePolicy({
    this.discountLimitPercent,
    this.cashEventLimit,
    this.enforcementMode,
    this.refundApprovalLimit,
    this.refundApprovalExempt = false,
    this.allStoresAccess = false,
    this.backofficeAccess = false,
    this.requireDevicePlacement,
    this.requireDeviceRegisterBinding,
    this.showPosDeviceControls,
    this.requireDeviceSecret,
  });

  /// A till user may discount up to this % of the bill without approval.
  final double? discountLimitPercent;

  /// A cash-out above this amount (in the store currency) needs approval.
  final double? cashEventLimit;

  /// `AUDIT` or `ENFORCE`. Informational: the app asks for approval in both.
  final String? enforcementMode;

  /// A holder of POS_REFUND refunds up to this amount (store currency) without a second person.
  final double? refundApprovalLimit;

  /// True for the OWNER: a refund never needs a second person.
  final bool refundApprovalExempt;

  /// True when the user may use every store: they may edit the company settings (the store settings are always theirs to edit).
  final bool allStoresAccess;

  /// True for Back Office General Staff (and Top Management): may open Back Office screens without a bound POS register.
  final bool backofficeAccess;

  /// Vendor-controlled device & register flexibility policies (V221/V222); null = not reported yet.
  final bool? requireDevicePlacement;
  final bool? requireDeviceRegisterBinding;
  final bool? showPosDeviceControls;
  final bool? requireDeviceSecret;

  static StorePolicy fromMe(final Map<String, dynamic> json) => StorePolicy(
        discountLimitPercent: (json['discountLimitPercent'] as num?)?.toDouble(),
        cashEventLimit: (json['cashEventLimit'] as num?)?.toDouble(),
        enforcementMode: json['enforcementMode']?.toString(),
        refundApprovalLimit: (json['refundApprovalLimit'] as num?)?.toDouble(),
        refundApprovalExempt: json['refundApprovalExempt'] == true,
        allStoresAccess: json['allStoresAccess'] == true,
        backofficeAccess: json['backofficeAccess'] == true,
        requireDevicePlacement: json['requireDevicePlacement'] as bool?,
        requireDeviceRegisterBinding: json['requireDeviceRegisterBinding'] as bool?,
        showPosDeviceControls: json['showPosDeviceControls'] as bool?,
        requireDeviceSecret: json['requireDeviceSecret'] as bool?,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'discountLimitPercent': discountLimitPercent,
        'cashEventLimit': cashEventLimit,
        'enforcementMode': enforcementMode,
        'refundApprovalLimit': refundApprovalLimit,
        'refundApprovalExempt': refundApprovalExempt,
        'allStoresAccess': allStoresAccess,
        'backofficeAccess': backofficeAccess,
        'requireDevicePlacement': requireDevicePlacement,
        'requireDeviceRegisterBinding': requireDeviceRegisterBinding,
        'showPosDeviceControls': showPosDeviceControls,
        'requireDeviceSecret': requireDeviceSecret,
      };
}

/// Effective POS device & register control flags resolved from [storePolicyProvider] with [currentUserProvider] fallback
/// (preserving safe defaults `requireRegisterBinding=true`, `showPosDeviceControls=true` when omitted by older servers/tests).
@immutable
class DeviceControlPolicy {
  const DeviceControlPolicy({
    this.requireDevicePlacement = false,
    this.requireDeviceRegisterBinding = true,
    this.showPosDeviceControls = true,
    this.requireDeviceSecret = false,
  });

  final bool requireDevicePlacement;
  final bool requireDeviceRegisterBinding;
  final bool showPosDeviceControls;
  final bool requireDeviceSecret;
}

final Provider<DeviceControlPolicy> deviceControlPolicyProvider = Provider<DeviceControlPolicy>((final Ref ref) {
  final StorePolicy policy = ref.watch(storePolicyProvider);
  final User? user = ref.watch(currentUserProvider);
  return DeviceControlPolicy(
    requireDevicePlacement: policy.requireDevicePlacement ?? user?.requireDevicePlacement ?? false,
    requireDeviceRegisterBinding: policy.requireDeviceRegisterBinding ?? user?.requireDeviceRegisterBinding ?? true,
    showPosDeviceControls: policy.showPosDeviceControls ?? user?.showPosDeviceControls ?? true,
    requireDeviceSecret: policy.requireDeviceSecret ?? user?.requireDeviceSecret ?? false,
  );
});

final StateProvider<StorePolicy> storePolicyProvider =
    StateProvider<StorePolicy>((final Ref ref) => const StorePolicy());

/// Keeps the user's permissions in step with the server: `GET /api/auth/me` on start, after every sign-in, every few minutes,
/// after a role change, and after the server answers 403 FORBIDDEN. A role change therefore needs no new sign-in.
class PermissionSync {
  PermissionSync(this._ref,
      {this.interval = const Duration(minutes: 5), this.minGap = const Duration(seconds: 2)});

  final Ref _ref;
  final Duration interval;

  /// Calls closer together than this (a burst of 403s) are merged into one, unless forced.
  final Duration minGap;
  Timer? _timer;
  bool _busy = false;
  DateTime? _last;

  void start() {
    _timer?.cancel();
    _timer = Timer.periodic(interval, (_) => refreshNow());
    unawaited(refreshNow(force: true));
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _last = null;
  }

  /// Fetches `/api/auth/me` and applies it. Never throws: on any failure the permissions stay as they were.
  Future<void> refreshNow({final bool force = false}) async {
    final DateTime now = DateTime.now();
    if (_busy ||
        (!force && _last != null && now.difference(_last!) < minGap)) {
      return;
    }
    _busy = true;
    _last = now;
    try {
      final Map<String, dynamic> me =
          await _ref.read(apiServiceProvider).get<Map<String, dynamic>>('/api/auth/me');
      final String? existingUsername = _ref.read(currentUserProvider)?.username;
      final User fresh = User.fromJson(<String, dynamic>{
        'id': me['id'],
        if (me['username'] != null || existingUsername != null)
          'username': me['username'] ?? existingUsername,
        'email': me['email'],
        'fullName': me['fullName'],
        'roles': me['roles'] ?? const <String>[],
        'permissions': me['permissions'] ?? me['effectivePermissions'] ?? const <String>[],
        if (me['enabledModules'] is List) 'enabledModules': me['enabledModules'],
        if (me['requireDevicePlacement'] is bool) 'requireDevicePlacement': me['requireDevicePlacement'],
        if (me['requireDeviceRegisterBinding'] is bool) 'requireDeviceRegisterBinding': me['requireDeviceRegisterBinding'],
        if (me['showPosDeviceControls'] is bool) 'showPosDeviceControls': me['showPosDeviceControls'],
        if (me['requireDeviceSecret'] is bool) 'requireDeviceSecret': me['requireDeviceSecret'],
      });
      final policy = StorePolicy.fromMe(me);
      _ref.read(storePolicyProvider.notifier).state = policy;
      await _saveCachedPolicy(fresh.id, policy);
      await _ref.read(authProvider.notifier).updateUser(fresh);
    } catch (_) {
      // offline, or the session ended (the 401 handler deals with that): keep what we have
    } finally {
      _busy = false;
    }
  }

  static String _policyCacheKey(final int userId) => 'cached_store_policy_v1_$userId';

  static Future<void> _saveCachedPolicy(final int userId, final StorePolicy policy) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_policyCacheKey(userId), jsonEncode(policy.toJson()));
    } catch (_) {}
  }

  static Future<StorePolicy?> loadCachedPolicy(final int userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_policyCacheKey(userId));
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return StorePolicy.fromMe(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return null;
    }
  }
}

final Provider<PermissionSync> permissionSyncProvider =
    Provider<PermissionSync>((final Ref ref) {
  final PermissionSync sync = PermissionSync(ref);
  ref.onDispose(sync.stop);
  return sync;
});

/// Watch this once at the app root: it starts the sync when someone is signed in, stops it on sign-out,
/// and resets [storePolicyProvider] whenever the signed-in user signs out or changes account.
final Provider<void> permissionSyncLifecycleProvider = Provider<void>((final Ref ref) {
  final PermissionSync sync = ref.read(permissionSyncProvider);
  bool disposed = false;
  ref.onDispose(() => disposed = true);
  ref.listen<int?>(
    currentUserProvider.select((final User? u) => u?.id),
    (final int? prev, final int? next) {
      if (prev != next) {
        // Defer provider mutation out of the listener callback so Riverpod never
        // modifies its dirty-elements LinkedMap while iterating it on startup.
        Future<void>.microtask(() {
          if (disposed) return;
          if (ref.read(currentUserProvider)?.id != next) return;
          ref.read(storePolicyProvider.notifier).state = const StorePolicy();
          if (next != null) {
            unawaited(PermissionSync.loadCachedPolicy(next).then((cached) {
              if (cached == null || disposed) return;
              if (ref.read(currentUserProvider)?.id != next) return;
              if (ref.read(storePolicyProvider).discountLimitPercent == null) {
                ref.read(storePolicyProvider.notifier).state = cached;
              }
            }));
          }
        });
      }
      if (next != null) {
        Future<void>.microtask(() {
          if (!disposed) sync.start();
        });
      } else {
        sync.stop();
      }
    },
    fireImmediately: true,
  );
});
