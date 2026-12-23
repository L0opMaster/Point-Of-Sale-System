import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../models/table_info.dart';
import '../services/api_service.dart';
import '../services/qr_menu_api.dart';
import 'services_providers.dart';

/// Distinct, user-facing outcomes for resolving a scanned table token.
/// Kept as a closed set of states (rather than a raw exception message) so
/// every screen can render clear, distinct copy per the product spec —
/// invalid/unknown token, inactive table, and network failure are each
/// handled differently.
enum TableSessionStatus {
  idle,
  loading,
  ready,
  invalidToken,
  inactiveTable,
  moduleDisabled,
  networkError,
}

class TableSessionState {
  const TableSessionState({
    this.status = TableSessionStatus.idle,
    this.token,
    this.info,
    this.errorMessage,
  });

  final TableSessionStatus status;
  final String? token;
  final TableInfo? info;
  final String? errorMessage;

  TableSessionState copyWith({
    TableSessionStatus? status,
    String? token,
    TableInfo? info,
    String? errorMessage,
  }) => TableSessionState(
    status: status ?? this.status,
    token: token ?? this.token,
    info: info ?? this.info,
    errorMessage: errorMessage,
  );
}

final tableSessionProvider =
    StateNotifierProvider<TableSessionNotifier, TableSessionState>(
      (ref) => TableSessionNotifier(ref.watch(qrMenuApiProvider)),
    );

class TableSessionNotifier extends StateNotifier<TableSessionState> {
  TableSessionNotifier(this._api) : super(const TableSessionState());

  final QrMenuApi _api;

  /// Fetches and validates the table for [token], updating state through a
  /// loading -> (ready | invalidToken | inactiveTable | networkError)
  /// transition. On success, persists the token so a page refresh or app
  /// reopen can restore the session without re-scanning.
  Future<void> resolve(String token) async {
    if (token.isEmpty) {
      state = const TableSessionState(status: TableSessionStatus.invalidToken);
      return;
    }
    state = TableSessionState(status: TableSessionStatus.loading, token: token);
    try {
      final info = await _api.getTable(token);
      state = TableSessionState(
        status: TableSessionStatus.ready,
        token: token,
        info: info,
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(AppConfig.tableTokenKey, token);
    } on ApiException catch (e) {
      if (e.isNetworkError) {
        state = TableSessionState(
          status: TableSessionStatus.networkError,
          token: token,
          errorMessage: e.message,
        );
        return;
      }
      if (e.statusCode == 403 || e.code == 'MODULE_DISABLED') {
        state = TableSessionState(
          status: TableSessionStatus.moduleDisabled,
          token: token,
          errorMessage: e.message,
        );
        return;
      }
      // The backend distinguishes "not found" from "inactive" only via its
      // message text (see QrOrderService.requireTable) — there is no
      // machine-readable error code on this endpoint, so this is a
      // best-effort classification for friendlier copy. Any non-2xx from
      // this endpoint is safely bucketed as "invalid QR, please rescan"
      // either way, matching the backend contract.
      final isInactive = e.message.toLowerCase().contains('inactive');
      if (!isInactive) {
        final prefs = await SharedPreferences.getInstance();
        if (prefs.getString(AppConfig.tableTokenKey) == token) {
          await prefs.remove(AppConfig.tableTokenKey);
        }
      }
      state = TableSessionState(
        status: isInactive
            ? TableSessionStatus.inactiveTable
            : TableSessionStatus.invalidToken,
        token: token,
        errorMessage: e.message,
      );
    } catch (e) {
      state = TableSessionState(
        status: TableSessionStatus.networkError,
        token: token,
        errorMessage: e.toString(),
      );
    }
  }

  Future<String?> lastKnownToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(AppConfig.tableTokenKey);
  }

  /// Quietly refreshes [TableSessionState.info] after `CATALOG_UPDATED`
  /// without disturbing navigation or showing a loading spinner.
  Future<void> refreshSilently() async {
    final token = state.token;
    if (token == null ||
        token.isEmpty ||
        state.status != TableSessionStatus.ready) {
      return;
    }
    try {
      final info = await _api.getTable(token);
      if (!mounted || state.token != token) return;
      state = state.copyWith(info: info, errorMessage: null);
    } on ApiException catch (e) {
      if (!mounted || state.token != token) return;
      if (e.statusCode == 403 ||
          e.code == 'MODULE_DISABLED' ||
          e.code == 'FEATURE_DISABLED') {
        state = TableSessionState(
          status: TableSessionStatus.moduleDisabled,
          token: token,
          errorMessage: e.message,
        );
      }
    } catch (_) {}
  }

  void reset() {
    state = const TableSessionState();
  }
}
