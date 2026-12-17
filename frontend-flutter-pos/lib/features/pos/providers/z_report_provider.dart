import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/z_report_model.dart';
import '../../../core/services/api_service.dart';
import '../services/shift_service.dart';

/// Why the Z Report could not be shown. The screen maps each to its own localized message.
enum ZReportFailure { notFinalized, notFound, permissionDenied, malformed, other }

class ZReportState {
  const ZReportState({
    this.report,
    this.loading = false,
    this.failure,
    this.failureDetail,
  });

  /// The last report the server successfully returned. Kept while a refresh runs or fails - never replaced by zeros.
  final ZReport? report;

  /// True while a request is in flight (the first load or a refresh).
  final bool loading;
  final ZReportFailure? failure;
  final String? failureDetail;

  bool get hasReport => report != null;
}

/// Loads the stored Z Report of ONE shift. Read-only by construction: its only call is
/// `GET /api/shifts/{id}/z-report`. It never calls the X Report or a summary endpoint as a substitute.
class ZReportNotifier extends StateNotifier<ZReportState> {
  ZReportNotifier(this._service, this.shiftId) : super(const ZReportState());

  final ShiftService _service;
  final int shiftId;

  /// Fetches the stored report. A second call while one is running is ignored (no duplicate requests); a failure
  /// is never retried automatically, and a failed refresh keeps the report already shown.
  Future<void> load() async {
    if (state.loading) return;
    state = ZReportState(report: state.report, loading: true);
    try {
      final report = await _service.getZReport(shiftId);
      if (!mounted) return;
      state = ZReportState(report: report);
    } on FormatException catch (e) {
      if (!mounted) return;
      state = ZReportState(report: state.report, failure: ZReportFailure.malformed, failureDetail: e.message);
    } catch (e) {
      if (!mounted) return;
      state = ZReportState(report: state.report, failure: _classify(e), failureDetail: e.toString());
    }
  }

  static ZReportFailure _classify(Object e) {
    if (e is ApiException) {
      if (e.statusCode == 403) return ZReportFailure.permissionDenied;
      final m = e.message.toLowerCase();
      if (m.contains('shift not found')) return ZReportFailure.notFound;
      // "Shift #N has no finalized Z Report (it is not closed yet)" vs "(it was closed before Z Reports existed)".
      if (m.contains('no finalized z report')) {
        return m.contains('not closed yet') ? ZReportFailure.notFinalized : ZReportFailure.notFound;
      }
      if (e.statusCode == 404) return ZReportFailure.notFound;
    }
    return ZReportFailure.other;
  }
}

/// One provider per shift: the selected shift is explicit, and nothing is shared between shifts.
final zReportProvider = StateNotifierProvider.autoDispose.family<ZReportNotifier, ZReportState, int>(
  (ref, shiftId) => ZReportNotifier(ref.watch(shiftServiceProvider), shiftId),
);

/// Why the list of available Z Reports could not be shown.
enum ZReportListFailure { permissionDenied, malformed, other }

class ZReportListState {
  const ZReportListState({this.items = const [], this.loading = false, this.failure, this.failureDetail});

  /// What the server listed as openable by this user. Kept while a reload runs or fails.
  final List<ZReportListItem> items;
  final bool loading;
  final ZReportListFailure? failure;
  final String? failureDetail;
}

/// Loads the finalized shifts the signed-in user may open as a Z Report. Uses the Z Report's own list endpoint, never
/// the shift-management list, so a cashier needs no extra permission to find their own shifts.
class ZReportListNotifier extends StateNotifier<ZReportListState> {
  ZReportListNotifier(this._service) : super(const ZReportListState());

  final ShiftService _service;

  Future<void> load() async {
    if (state.loading) return;
    state = ZReportListState(items: state.items, loading: true);
    try {
      final items = await _service.getZReportList();
      if (!mounted) return;
      state = ZReportListState(items: items);
    } on FormatException catch (e) {
      if (!mounted) return;
      state = ZReportListState(items: state.items, failure: ZReportListFailure.malformed, failureDetail: e.message);
    } catch (e) {
      if (!mounted) return;
      final denied = e is ApiException && e.statusCode == 403;
      state = ZReportListState(
        items: state.items,
        failure: denied ? ZReportListFailure.permissionDenied : ZReportListFailure.other,
        failureDetail: e.toString(),
      );
    }
  }
}

final zReportListProvider = StateNotifierProvider.autoDispose<ZReportListNotifier, ZReportListState>(
  (ref) => ZReportListNotifier(ref.watch(shiftServiceProvider)),
);
