import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/x_report_model.dart';
import '../../../core/services/api_service.dart';
import '../services/shift_service.dart';

/// Why the X Report could not be shown. The screen maps each to its own localized message.
enum XReportFailure { noActiveShift, permissionDenied, malformed, other }

class XReportState {
  const XReportState({
    this.report,
    this.loading = false,
    this.failure,
    this.failureDetail,
  });

  /// The last report the server successfully returned. Kept while a refresh runs or fails - never replaced by zeros.
  final XReport? report;

  /// True while a request is in flight (the first load or a refresh).
  final bool loading;
  final XReportFailure? failure;
  final String? failureDetail;

  bool get hasReport => report != null;
}

/// Loads the X Report. Read-only by construction: its only call is the GET below.
class XReportNotifier extends StateNotifier<XReportState> {
  XReportNotifier(this._service) : super(const XReportState());

  final ShiftService _service;

  /// Fetches the current report. A second call while one is running is ignored (no duplicate requests); a failure
  /// is never retried automatically.
  Future<void> load() async {
    if (state.loading) return;
    state = XReportState(report: state.report, loading: true);
    try {
      final report = await _service.getCurrentXReport();
      if (!mounted) return;
      state = XReportState(report: report);
    } on FormatException catch (e) {
      if (!mounted) return;
      state = XReportState(report: state.report, failure: XReportFailure.malformed, failureDetail: e.message);
    } catch (e) {
      if (!mounted) return;
      state = XReportState(report: state.report, failure: _classify(e), failureDetail: e.toString());
    }
  }

  static XReportFailure _classify(Object e) {
    if (e is ApiException) {
      if (e.statusCode == 403) return XReportFailure.permissionDenied;
      if (e.message.toLowerCase().contains('no active shift')) return XReportFailure.noActiveShift;
    }
    return XReportFailure.other;
  }
}

final xReportProvider = StateNotifierProvider.autoDispose<XReportNotifier, XReportState>(
  (ref) => XReportNotifier(ref.watch(shiftServiceProvider)),
);
