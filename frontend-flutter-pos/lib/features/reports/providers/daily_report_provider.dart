import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/daily_report_model.dart';
import '../../../core/services/api_service.dart';

/// The filters the backend's `GET /api/reports/daily` accepts. Null scope / method means "all".
class DailyReportFilters {
  const DailyReportFilters({required this.date, this.storeId, this.registerId, this.shiftId, this.paymentMethod});

  /// Business date, `YYYY-MM-DD`.
  final String date;
  final int? storeId;
  final int? registerId;
  final int? shiftId;
  final String? paymentMethod;

  bool get hasScope => storeId != null || registerId != null || shiftId != null;

  Map<String, dynamic> toQuery() => {
        'date': date,
        if (storeId != null) 'storeId': storeId,
        if (registerId != null) 'registerId': registerId,
        if (shiftId != null) 'shiftId': shiftId,
        if (paymentMethod != null) 'paymentMethod': paymentMethod,
      };
}

/// Reads the Daily Report. A separate, tiny service so nothing about the existing report services changes.
abstract class DailyReportService {
  Future<DailyReport> fetch(DailyReportFilters filters);
}

class ApiDailyReportService implements DailyReportService {
  ApiDailyReportService(this._api);
  final ApiService _api;

  @override
  Future<DailyReport> fetch(DailyReportFilters filters) async {
    final resp = await _api.get<Map<String, dynamic>>('/api/reports/daily', queryParameters: filters.toQuery());
    return DailyReport.fromJson(resp);
  }
}

final dailyReportServiceProvider = Provider<DailyReportService>((ref) => ApiDailyReportService(ref.read(apiServiceProvider)));

enum DailyReportFailure { permissionDenied, malformed, other }

/// One selectable scope entry, read from the report the server returned (never invented here).
class DailyScopeOption {
  const DailyScopeOption(this.id, this.label, {this.parentId});
  final int id;
  final String label;

  /// Store id for a register, register id (or store id for register-less shifts) for a shift.
  final int? parentId;
}

class DailyReportState {
  const DailyReportState({
    required this.filters,
    this.report,
    this.loading = false,
    this.failure,
    this.failureDetail,
    this.stores = const [],
    this.registers = const [],
    this.shifts = const [],
    this.methods = const [],
  });

  final DailyReportFilters filters;

  /// The server's report for [filters]. Null while the first load of a filter set runs and after a failure - a
  /// failed request is never shown as an empty report of zeros.
  final DailyReport? report;
  final bool loading;
  final DailyReportFailure? failure;
  final String? failureDetail;

  /// Choices for the filter drop-downs, taken from the last report that was not narrowed by that filter.
  final List<DailyScopeOption> stores;
  final List<DailyScopeOption> registers;
  final List<DailyScopeOption> shifts;
  final List<String> methods;

  DailyReportState copyWith({
    DailyReportFilters? filters,
    DailyReport? report,
    bool clearReport = false,
    bool? loading,
    DailyReportFailure? failure,
    String? failureDetail,
    bool clearFailure = false,
    List<DailyScopeOption>? stores,
    List<DailyScopeOption>? registers,
    List<DailyScopeOption>? shifts,
    List<String>? methods,
  }) =>
      DailyReportState(
        filters: filters ?? this.filters,
        report: clearReport ? null : (report ?? this.report),
        loading: loading ?? this.loading,
        failure: clearFailure ? null : (failure ?? this.failure),
        failureDetail: clearFailure ? null : (failureDetail ?? this.failureDetail),
        stores: stores ?? this.stores,
        registers: registers ?? this.registers,
        shifts: shifts ?? this.shifts,
        methods: methods ?? this.methods,
      );
}

class DailyReportNotifier extends StateNotifier<DailyReportState> {
  DailyReportNotifier(this._service, String today) : super(DailyReportState(filters: DailyReportFilters(date: today)));

  final DailyReportService _service;
  int _seq = 0;

  /// Loads (or reloads) the report for the current filters. [keepReport] keeps what is on screen while a plain
  /// refresh runs; a changed filter clears it first, so a report for other filters is never shown under new ones.
  Future<void> load({bool keepReport = false}) async {
    final filters = state.filters;
    final seq = ++_seq;
    state = state.copyWith(loading: true, clearFailure: true, clearReport: !keepReport);
    try {
      final report = await _service.fetch(filters);
      if (!mounted || seq != _seq) return;
      state = _withOptions(state.copyWith(report: report, loading: false), report);
    } on FormatException catch (e) {
      if (!mounted || seq != _seq) return;
      state = state.copyWith(
          loading: false, clearReport: true, failure: DailyReportFailure.malformed, failureDetail: e.message);
    } catch (e) {
      if (!mounted || seq != _seq) return;
      final denied = e is ApiException && e.statusCode == 403;
      state = state.copyWith(
          loading: false,
          clearReport: true,
          failure: denied ? DailyReportFailure.permissionDenied : DailyReportFailure.other,
          failureDetail: e.toString());
    }
  }

  /// A new date starts from "all": the stores, registers and shifts of another day are not the same list.
  Future<void> setDate(String date) {
    state = state.copyWith(filters: DailyReportFilters(date: date), stores: const [], registers: const [], shifts: const [], methods: const []);
    return load();
  }

  /// The store the app is working in changed (the shell store bar): another store's registers and shifts are not this store's, so the
  /// register / shift / store filters and their choices start over, and the report is read for the new store. The store itself is not
  /// a filter here - it reaches the server the way it does for every report (the selected store, or none under "All stores").
  Future<void> storeChanged() {
    final f = state.filters;
    state = state.copyWith(
        filters: DailyReportFilters(date: f.date, paymentMethod: f.paymentMethod),
        stores: const [],
        registers: const [],
        shifts: const []);
    return load();
  }

  Future<void> setStore(int? storeId) {
    final f = state.filters;
    state = state.copyWith(filters: DailyReportFilters(date: f.date, storeId: storeId, paymentMethod: f.paymentMethod));
    return load();
  }

  Future<void> setRegister(int? registerId) {
    final f = state.filters;
    state = state.copyWith(
        filters: DailyReportFilters(
            date: f.date, storeId: f.storeId, registerId: registerId, paymentMethod: f.paymentMethod));
    return load();
  }

  Future<void> setShift(int? shiftId) {
    final f = state.filters;
    state = state.copyWith(
        filters: DailyReportFilters(
            date: f.date, storeId: f.storeId, registerId: f.registerId, shiftId: shiftId, paymentMethod: f.paymentMethod));
    return load();
  }

  Future<void> setPaymentMethod(String? method) {
    final f = state.filters;
    state = state.copyWith(
        filters: DailyReportFilters(
            date: f.date, storeId: f.storeId, registerId: f.registerId, shiftId: f.shiftId, paymentMethod: method));
    return load();
  }

  /// Drop-down choices come from what the server returned. They are refreshed only from a report that was not narrowed
  /// by that very filter, so choosing a store does not shrink the list of stores to choose from.
  DailyReportState _withOptions(DailyReportState s, DailyReport report) {
    final f = s.filters;
    var stores = s.stores, registers = s.registers, shifts = s.shifts, methods = s.methods;
    if (!f.hasScope) {
      stores = [];
      registers = [];
      shifts = [];
      for (final st in report.stores) {
        if (st.storeId != null) stores.add(DailyScopeOption(st.storeId!, st.storeName ?? '#${st.storeId}'));
        for (final r in st.registers) {
          if (r.registerId != null) registers.add(DailyScopeOption(r.registerId!, r.label, parentId: st.storeId));
          for (final sh in r.shifts) {
            if (sh.shiftId != null) shifts.add(DailyScopeOption(sh.shiftId!, _shiftLabel(sh), parentId: r.registerId));
          }
        }
        for (final sh in st.shiftsWithoutRegister) {
          if (sh.shiftId != null) shifts.add(DailyScopeOption(sh.shiftId!, _shiftLabel(sh), parentId: null));
        }
      }
    }
    if (f.paymentMethod == null) {
      final seen = <String>{};
      for (final sec in [report.totals.payments, report.totals.refunds, report.totals.repayments]) {
        for (final m in sec?.byMethod ?? const <DailyMethodAmount>[]) {
          if (m.method.isNotEmpty) seen.add(m.method);
        }
      }
      methods = seen.toList()..sort();
    }
    return s.copyWith(stores: stores, registers: registers, shifts: shifts, methods: methods);
  }

  static String _shiftLabel(DailyShiftNode s) => s.openedBy == null || s.openedBy!.isEmpty ? '#${s.shiftId}' : '#${s.shiftId} - ${s.openedBy}';
}

String todayBusinessDate() {
  final d = DateTime.now();
  return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

final dailyReportProvider = StateNotifierProvider.autoDispose<DailyReportNotifier, DailyReportState>(
  (ref) => DailyReportNotifier(ref.watch(dailyReportServiceProvider), todayBusinessDate()),
);
