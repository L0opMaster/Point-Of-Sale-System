import 'package:frontend_flutter_pos/core/models/daily_report_model.dart';
import 'package:frontend_flutter_pos/features/reports/providers/daily_report_provider.dart';

/// A Daily Report service that answers an empty day without touching the network, for tests that only need the
/// Reports hub to be able to open the Daily Report screen.
class StubDailyReportService implements DailyReportService {
  @override
  Future<DailyReport> fetch(DailyReportFilters filters) async => DailyReport.fromJson({
        'financials': {'date': filters.date, 'totals': <String, dynamic>{}, 'stores': []}
      });
}
