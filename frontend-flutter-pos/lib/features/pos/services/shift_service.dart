import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/api_service.dart';
import '../../../core/models/x_report_model.dart';
import '../../../core/models/z_report_model.dart';
import '../models/shift_model.dart';

/// Abstract service for shift operations in POS.
/// Extend this class to provide concrete implementations.
///
/// Consider returning a Result/Either type for error handling.
abstract class ShiftService {
  /// API service dependency
  final ApiService api;
  ShiftService(this.api);

  /// Gets the current shift, or null if none is open.
  Future<Shift?> getCurrentShift();

  /// Opens a new shift with the provided opening cash.
  Future<Shift> openShift(double openingCash);

  /// Opens a new shift optionally specifying a [storeId] (used in Easy Mode when unbound).
  Future<Shift> openShiftInStore(double openingCash, {int? storeId}) => openShift(openingCash);

  Future<Shift> closeShift(int shiftId, double closingCash);

  Future<Map<String, dynamic>> getClosePrecheck(int shiftId);

  /// The shift this device is working with: the open one, else the register's
  /// shift waiting for approval, else null. Defaults to [getCurrentShift] so a
  /// service that only knows open shifts keeps working.
  Future<Shift?> getActiveShift() => getCurrentShift();

  /// What closing with [closingCash] would do, worked out by the server
  /// (expected cash, variance, whether a manager must approve).
  Future<Map<String, dynamic>> previewClose(int shiftId, double closingCash) async =>
      getClosePrecheck(shiftId);

  /// Shifts waiting for a manager's decision (managers only).
  Future<List<Shift>> getPendingApproval() async => const <Shift>[];

  /// Approve a counted shift; the manager's own credentials are required.
  Future<Shift> approveShift(int shiftId,
          {required String managerEmail,
          required String password,
          String? note}) =>
      throw UnimplementedError();

  /// Send a counted shift back for a recount (reason required).
  Future<Shift> rejectShift(int shiftId,
          {required String managerEmail,
          required String password,
          required String reason}) =>
      throw UnimplementedError();

  /// Manager force-close of another cashier's shift. The manager's own credentials and a reason are required;
  /// the server works out expected cash and variance and decides CLOSED vs pending.
  Future<Shift> forceCloseShift(int shiftId, double closingCash,
          {required String managerEmail,
          required String managerPassword,
          required String reason}) =>
      throw UnimplementedError();

  /// The X Report of the shift this device / register is working with: a read-only snapshot calculated entirely
  /// by the server (`GET /api/shifts/x-report/current`). The register comes from the device's own context.
  Future<XReport> getCurrentXReport() => throw UnimplementedError();

  /// The stored, immutable Z Report of a finalized shift (`GET /api/shifts/{id}/z-report`). Never a recalculation.
  Future<ZReport> getZReport(int shiftId) => throw UnimplementedError();

  /// The finalized shifts the caller may open as a Z Report (`GET /api/shifts/z-report/history`): their own shifts for
  /// a cashier, any shift for a manager or report viewer. The server decides; this needs no shift-management right.
  Future<List<ZReportListItem>> getZReportList() => throw UnimplementedError();

  /// The shifts of [storeId] (`GET /api/shifts?storeId=`), any status - requires PERM_SHIFTS_HISTORY_VIEW. Used to find the open
  /// shift(s) of a store other than the one this device is bound to.
  Future<List<Shift>> listShifts({int? storeId}) => throw UnimplementedError();

  /// All shifts (any status, any cashier/store) — requires
  /// PERM_SHIFTS_HISTORY_VIEW on the backend, unlike the other methods above.
  Future<List<Shift>> getShiftHistory();
}

/// Concrete implementation of ShiftService using ApiService.
class ApiShiftService extends ShiftService {
  ApiShiftService(super.api);

  @override
  Future<Shift?> getCurrentShift() async {
    final response = await api.get<dynamic>('/api/shifts/current');
    if (response == null || response is! Map<String, dynamic>) return null;
    return Shift.fromJson(response);
  }

  @override
  Future<Shift?> getActiveShift() async {
    final response = await api.get('/api/shifts/active');
    if (response == null || (response is String && response.isEmpty)) return null;
    return Shift.fromJson(response as Map<String, dynamic>);
  }

  @override
  Future<Map<String, dynamic>> previewClose(int shiftId, double closingCash) async {
    return api.get<Map<String, dynamic>>(
      '/api/shifts/$shiftId/close-precheck',
      queryParameters: {'closingCash': closingCash},
    );
  }

  @override
  Future<List<Shift>> getPendingApproval() async {
    final response = await api.get<List<dynamic>>('/api/shifts/pending-approval');
    return response.map((e) => Shift.fromJson(e as Map<String, dynamic>)).toList();
  }

  @override
  Future<Shift> approveShift(int shiftId,
      {required String managerEmail, required String password, String? note}) async {
    final response = await api.post<Map<String, dynamic>>(
      '/api/shifts/$shiftId/approve-variance',
      data: {
        'managerEmail': managerEmail,
        'password': password,
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
      },
    );
    return Shift.fromJson(response);
  }

  @override
  Future<Shift> rejectShift(int shiftId,
      {required String managerEmail, required String password, required String reason}) async {
    final response = await api.post<Map<String, dynamic>>(
      '/api/shifts/$shiftId/reject-variance',
      data: {'managerEmail': managerEmail, 'password': password, 'reason': reason},
    );
    return Shift.fromJson(response);
  }

  @override
  Future<Shift> openShift(double openingCash) => openShiftInStore(openingCash);

  @override
  Future<Shift> openShiftInStore(double openingCash, {int? storeId}) async {
    final response = await api.post(
      '/api/shifts/open',
      data: {
        'openingCash': openingCash,
        if (storeId != null) 'storeId': storeId,
      },
    );
    return Shift.fromJson(response);
  }

  @override
  Future<Shift> closeShift(int shiftId, double closingCash) async {
    final response = await api.post(
      '/api/shifts/$shiftId/close',
      data: {
        'closingCash': closingCash,
        'forceClose': false,
      },
    );
    return Shift.fromJson(response);
  }

  @override
  Future<XReport> getCurrentXReport() async {
    final response = await api.get<Map<String, dynamic>>('/api/shifts/x-report/current');
    return XReport.fromJson(response);
  }

  @override
  Future<ZReport> getZReport(int shiftId) async {
    final response = await api.get<Map<String, dynamic>>('/api/shifts/$shiftId/z-report');
    return ZReport.fromJson(response);
  }

  @override
  Future<List<ZReportListItem>> getZReportList() async {
    final response = await api.get<List<dynamic>>('/api/shifts/z-report/history');
    return response.map((e) => ZReportListItem.fromJson(e as Map<String, dynamic>)).toList(growable: false);
  }

  @override
  Future<Shift> forceCloseShift(int shiftId, double closingCash,
      {required String managerEmail, required String managerPassword, required String reason}) async {
    final response = await api.post(
      '/api/shifts/$shiftId/close',
      data: {
        'closingCash': closingCash,
        'forceClose': true,
        'managerEmail': managerEmail,
        'managerPassword': managerPassword,
        'overrideReason': reason,
      },
    );
    return Shift.fromJson(response);
  }

  @override
  Future<Map<String, dynamic>> getClosePrecheck(int shiftId) async {
    final response = await api.get<Map<String, dynamic>>(
      '/api/shifts/$shiftId/close-precheck',
    );
    return response;
  }

  @override
  Future<List<Shift>> getShiftHistory() async {
    final response = await api.get<List<dynamic>>('/api/shifts/history');
    return response
        .map((e) => Shift.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<List<Shift>> listShifts({int? storeId}) async {
    final response = await api.get<List<dynamic>>(
      '/api/shifts',
      queryParameters: {if (storeId != null) 'storeId': storeId},
    );
    return response.map((e) => Shift.fromJson(e as Map<String, dynamic>)).toList();
  }
}

/// Provider for ShiftService using ApiShiftService.
final Provider<ShiftService> shiftServiceProvider =
    Provider<ShiftService>((final ref) {
  final ApiService api = ref.read(apiServiceProvider);
  return ApiShiftService(api);
});

// For testing, create a FakeShiftService or MockShiftService.
// Example:
// class FakeShiftService extends ShiftService {
//   FakeShiftService() : super(FakeApiService());
//   @override
//   Future<Shift?> getCurrentShift() async => null;
//   @override
//   Future<Shift> openShift(double openingCash) async => Shift(...);
// }
