import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/api_service.dart';
import '../models/finance_models.dart';

/// Expenses and other income — `/api/expenses`, `/api/other-incomes` and their
/// category lists. What a user may do is decided by the backend (role or
/// permission); a refused call comes back as an error the screen shows.
class FinanceService {
  final ApiService _api;

  FinanceService(this._api);

  Future<List<FinanceEntry>> list(
    FinanceKind kind, {
    required String from,
    required String to,
  }) async {
    final resp = await _api.get<List<dynamic>>(
      kind.entriesPath,
      queryParameters: {'from': from, 'to': to},
    );
    return resp
        .cast<Map<String, dynamic>>()
        .map((e) => FinanceEntry.fromJson(e, kind: kind))
        .toList();
  }

  Future<FinanceEntry> create(FinanceKind kind, FinanceEntry entry) async {
    final resp = await _api.post<Map<String, dynamic>>(
      kind.entriesPath,
      data: entry.toJson(kind),
    );
    return FinanceEntry.fromJson(resp, kind: kind);
  }

  Future<FinanceEntry> update(FinanceKind kind, FinanceEntry entry) async {
    final resp = await _api.put<Map<String, dynamic>>(
      '${kind.entriesPath}/${entry.id}',
      data: entry.toJson(kind),
    );
    return FinanceEntry.fromJson(resp, kind: kind);
  }

  Future<void> delete(FinanceKind kind, int id) async {
    await _api.delete('${kind.entriesPath}/$id');
  }

  Future<List<FinanceCategory>> categories(FinanceKind kind) async {
    final resp = await _api.get<List<dynamic>>(kind.categoriesPath);
    return resp
        .cast<Map<String, dynamic>>()
        .map(FinanceCategory.fromJson)
        .toList();
  }

  Future<FinanceCategory> createCategory(
    FinanceKind kind, {
    required String nameEn,
    required String nameKm,
  }) async {
    final resp = await _api.post<Map<String, dynamic>>(
      kind.categoriesPath,
      data: {'nameEn': nameEn, 'nameKm': nameKm},
    );
    return FinanceCategory.fromJson(resp);
  }
}

final financeServiceProvider = Provider<FinanceService>((ref) {
  return FinanceService(ref.watch(apiServiceProvider));
});
