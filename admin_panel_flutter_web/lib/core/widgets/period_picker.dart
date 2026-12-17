import 'package:flutter/material.dart';

/// `yyyy-MM-dd`, the date format every report and list endpoint takes.
String isoDate(final DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// A period the insights read: both days included.
class DateSpan {
  const DateSpan(this.from, this.to);

  /// Today only.
  factory DateSpan.today() {
    final DateTime now = DateTime.now();
    final DateTime d = DateTime(now.year, now.month, now.day);
    return DateSpan(d, d);
  }

  final DateTime from;
  final DateTime to;

  Map<String, dynamic> get query => {'from': isoDate(from), 'to': isoDate(to)};

  bool contains(final DateTime t) {
    final DateTime d = DateTime(t.year, t.month, t.day);
    return !d.isBefore(from) && !d.isAfter(to);
  }

  @override
  bool operator ==(Object other) => other is DateSpan && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(from, to);
}



/// The period of an insight page, as the POS's report filter offers it: Today, the last 7 days, this month, or any range from the calendar.
class PeriodPicker extends StatelessWidget {
  const PeriodPicker({super.key, required this.span, required this.onChanged});

  final DateSpan span;
  final ValueChanged<DateSpan> onChanged;

  static DateTime _today() {
    final DateTime n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  static Map<String, DateSpan> presets() {
    final DateTime t = _today();
    return {
      'today': DateSpan(t, t),
      'week': DateSpan(t.subtract(const Duration(days: 6)), t),
      'month': DateSpan(DateTime(t.year, t.month), t),
    };
  }

  Future<void> _pickCustom(final BuildContext context) async {
    final DateTimeRange? picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: _today().add(const Duration(days: 1)),
      initialDateRange: DateTimeRange(start: span.from, end: span.to),
    );
    if (picked != null) onChanged(DateSpan(picked.start, picked.end));
  }

  @override
  Widget build(final BuildContext context) {
    final Map<String, DateSpan> p = presets();
    final String selected = p.entries.where((e) => e.value == span).map((e) => e.key).firstOrNull ?? 'custom';
    final String rangeLabel = span.from == span.to ? isoDate(span.from) : '${isoDate(span.from)} → ${isoDate(span.to)}';
    return Wrap(
      spacing: 12,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SegmentedButton<String>(
          key: const ValueKey('period'),
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 'today', label: Text('Today')),
            ButtonSegment(value: 'week', label: Text('Last 7 days')),
            ButtonSegment(value: 'month', label: Text('This month')),
            ButtonSegment(value: 'custom', label: Text('Custom'), icon: Icon(Icons.date_range, size: 18)),
          ],
          selected: {selected},
          onSelectionChanged: (s) async {
            if (s.first != 'custom') return onChanged(p[s.first]!);
            await _pickCustom(context);
          },
        ),
        ActionChip(
          avatar: const Icon(Icons.calendar_today, size: 16),
          tooltip: 'Pick custom date range',
          label: Text(rangeLabel, key: const ValueKey('period-label')),
          onPressed: () => _pickCustom(context),
        ),
      ],
    );
  }
}
