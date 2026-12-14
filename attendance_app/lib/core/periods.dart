import 'package:flutter/material.dart';

/// Quick report periods.
enum Period { today, thisWeek, thisMonth, lastMonth, last3Months, thisYear, custom }

extension PeriodX on Period {
  String get label => switch (this) {
    Period.today => 'Today',
    Period.thisWeek => 'This week',
    Period.thisMonth => 'This month',
    Period.lastMonth => 'Last month',
    Period.last3Months => 'Last 3 months',
    Period.thisYear => 'This year',
    Period.custom => 'Custom',
  };

  DateTimeRange? get range {
    final now = DateUtils.dateOnly(DateTime.now());
    return switch (this) {
      Period.today => DateTimeRange(start: now, end: now),
      Period.thisWeek => DateTimeRange(start: now.subtract(Duration(days: now.weekday - 1)), end: now),
      Period.thisMonth => DateTimeRange(start: DateTime(now.year, now.month), end: DateTime(now.year, now.month + 1, 0)),
      Period.lastMonth => DateTimeRange(start: DateTime(now.year, now.month - 1), end: DateTime(now.year, now.month, 0)),
      Period.last3Months => DateTimeRange(start: DateTime(now.year, now.month - 2), end: DateTime(now.year, now.month + 1, 0)),
      Period.thisYear => DateTimeRange(start: DateTime(now.year), end: DateTime(now.year, 12, 31)),
      Period.custom => null,
    };
  }
}

DateTimeRange monthRange(DateTime m) => DateTimeRange(start: DateTime(m.year, m.month), end: DateTime(m.year, m.month + 1, 0));
