import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/api_service.dart';

/// Raw device network-status stream (wifi/mobile/none) from `connectivity_plus`.
final connectivityProvider = StreamProvider<ConnectivityResult>((ref) {
  return Connectivity().onConnectivityChanged;
});

/// App-wide online/offline & outbox queue status surfaced in the POS header and
/// consulted by repositories/checkout flows to decide online vs local fallback.
@immutable
class ConnectivityStatusState {
  const ConnectivityStatusState({
    this.online = true,
    this.syncing = false,
    this.pendingCount = 0,
    this.conflictCount = 0,
    this.reauthRequired = false,
    this.lastCheckedAt,
  });

  final bool online;
  final bool syncing;
  final int pendingCount;
  final int conflictCount;
  final bool reauthRequired;
  final DateTime? lastCheckedAt;

  ConnectivityStatusState copyWith({
    final bool? online,
    final bool? syncing,
    final int? pendingCount,
    final int? conflictCount,
    final bool? reauthRequired,
    final DateTime? lastCheckedAt,
  }) {
    return ConnectivityStatusState(
      online: online ?? this.online,
      syncing: syncing ?? this.syncing,
      pendingCount: pendingCount ?? this.pendingCount,
      conflictCount: conflictCount ?? this.conflictCount,
      reauthRequired: reauthRequired ?? this.reauthRequired,
      lastCheckedAt: lastCheckedAt ?? this.lastCheckedAt,
    );
  }
}

class ConnectivityStatusNotifier
    extends StateNotifier<ConnectivityStatusState> {
  ConnectivityStatusNotifier({
    required final Future<bool> Function() healthProbe,
    final Connectivity? connectivity,
    final bool startMonitoring = true,
  })  : _healthProbe = healthProbe,
        _connectivity = connectivity,
        super(const ConnectivityStatusState()) {
    if (startMonitoring) {
      _start();
    }
  }

  final Future<bool> Function() _healthProbe;
  final Connectivity? _connectivity;
  StreamSubscription<ConnectivityResult>? _subscription;
  Timer? _offlineRetryTimer;
  Future<bool>? _inFlightProbe;
  int _offlineRetryAttempt = 0;

  static bool get _isWidgetTest {
    try {
      return WidgetsBinding.instance.runtimeType.toString().contains('Test');
    } catch (_) {
      return false;
    }
  }

  void _start() {
    if (_isWidgetTest) return;
    try {
      final conn = _connectivity ?? Connectivity();
      _subscription = conn.onConnectivityChanged.listen((
        final ConnectivityResult result,
      ) {
        if (result == ConnectivityResult.none) {
          markOffline();
        } else {
          unawaited(probeNow());
        }
      });
    } catch (_) {
      // Widget/unit tests without platform channel still work via ApiService hooks and probeNow().
    }
    unawaited(probeNow());
  }

  Future<bool> probeNow() {
    final existing = _inFlightProbe;
    if (existing != null) return existing;
    final future = _runProbe().whenComplete(() {
      _inFlightProbe = null;
    });
    _inFlightProbe = future;
    return future;
  }

  Future<bool> _runProbe() async {
    try {
      final conn = _connectivity;
      if (conn != null) {
        final iface = await conn.checkConnectivity();
        if (iface == ConnectivityResult.none) {
          markOffline();
          return false;
        }
      }
    } catch (_) {}

    final healthy = await _healthProbe();
    if (!mounted) return healthy;
    if (healthy) {
      markOnline();
    } else {
      markOffline();
    }
    return healthy;
  }

  void markOnline() {
    if (!mounted) return;
    _offlineRetryTimer?.cancel();
    _offlineRetryTimer = null;
    _offlineRetryAttempt = 0;
    if (!state.online) {
      state = state.copyWith(online: true, lastCheckedAt: DateTime.now());
    } else {
      state = state.copyWith(lastCheckedAt: DateTime.now());
    }
  }

  void markOffline() {
    if (!mounted) return;
    if (state.online) {
      state = state.copyWith(online: false, lastCheckedAt: DateTime.now());
    } else {
      state = state.copyWith(lastCheckedAt: DateTime.now());
    }
    _scheduleOfflineRetry();
  }

  void _scheduleOfflineRetry() {
    if (_isWidgetTest) return;
    if (_offlineRetryTimer != null && _offlineRetryTimer!.isActive) return;
    const delays = <int>[10, 20, 30, 60];
    final delaySec = delays[_offlineRetryAttempt.clamp(0, delays.length - 1)];
    _offlineRetryTimer = Timer(Duration(seconds: delaySec), () {
      _offlineRetryTimer = null;
      if (!mounted || state.online) return;
      _offlineRetryAttempt++;
      unawaited(probeNow());
    });
  }

  bool get isOnline => state.online;
  int get pendingCount => state.pendingCount;

  void updateQueueCounts({
    final int? pendingCount,
    final int? conflictCount,
    final bool? syncing,
    final bool? reauthRequired,
  }) {
    if (!mounted) return;
    state = state.copyWith(
      pendingCount: pendingCount ?? state.pendingCount,
      conflictCount: conflictCount ?? state.conflictCount,
      syncing: syncing ?? state.syncing,
      reauthRequired: reauthRequired ?? state.reauthRequired,
    );
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _offlineRetryTimer?.cancel();
    super.dispose();
  }
}

final StateNotifierProvider<ConnectivityStatusNotifier, ConnectivityStatusState>
    connectivityStatusProvider =
    StateNotifierProvider<ConnectivityStatusNotifier, ConnectivityStatusState>(
        (final Ref ref) {
  final api = ref.watch(apiServiceProvider);
  final notifier = ConnectivityStatusNotifier(
    healthProbe: () => api.checkHealth(),
  );
  ApiService.onNetworkUnreachable = notifier.markOffline;
  ApiService.onNetworkReachable = notifier.markOnline;
  ref.onDispose(() {
    if (ApiService.onNetworkUnreachable == notifier.markOffline) {
      ApiService.onNetworkUnreachable = null;
    }
    if (ApiService.onNetworkReachable == notifier.markOnline) {
      ApiService.onNetworkReachable = null;
    }
  });
  return notifier;
});
