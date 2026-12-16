import 'package:flutter/material.dart';

import '../models/models.dart';
import '../theme/app_colors.dart';

/// One employee's entry for a day, from a range report.
typedef DayEntry = (EmployeeReportRow, ReportDay);

/// Every employee's entry for [day] in [report].
List<DayEntry> entriesFor(RangeReport? report, DateTime day) {
  if (report == null) return const [];
  final out = <DayEntry>[];
  for (final row in report.rows) {
    for (final d in row.days) {
      if (DateUtils.isSameDay(d.date, day)) {
        out.add((row, d));
        break;
      }
    }
  }
  return out;
}

/// Team counts for one day.
class DayStats {
  DayStats({
    required this.present,
    required this.late,
    required this.absent,
    required this.leave,
    required this.notMarked,
    required this.holiday,
    required this.weeklyOff,
    this.wfh = 0,
  });

  final int present;
  final int late;
  final int absent;
  final int leave;
  final int notMarked;
  final int holiday;
  final int weeklyOff;

  /// Working from home (already inside [present]).
  final int wfh;

  /// Employees with a real status on a working day.
  int get counted => present + absent + leave + notMarked;

  static bool isPresent(String s) => s == 'on_time' || s == 'late' || s == 'half_day' || s == 'wfh';

  static DayStats of(List<DayEntry> entries) {
    var present = 0, late = 0, absent = 0, leave = 0, none = 0, holiday = 0, off = 0, wfh = 0;
    for (final (_, d) in entries) {
      switch (d.status) {
        case 'on_time' || 'half_day':
          present++;
        case 'late':
          present++;
          late++;
        case 'wfh':
          present++;
          wfh++;
        case 'absent':
          absent++;
        case 'leave':
          leave++;
        case 'not_marked':
          none++;
        case 'holiday':
          holiday++;
        case 'weekly_off':
          off++;
      }
      if (d.leaveCode != null && d.status != 'leave' && d.status != 'wfh') leave++;
    }
    return DayStats(
      present: present,
      late: late,
      absent: absent,
      leave: leave,
      notMarked: none,
      holiday: holiday,
      weeklyOff: off,
      wfh: wfh,
    );
  }
}

/// Present / absent / leave proportions as one rounded bar.
class DaySegmentBar extends StatelessWidget {
  const DaySegmentBar({super.key, required this.stats, this.height = 4, this.track = AppColors.divider});
  final DayStats stats;
  final double height;
  final Color track;

  @override
  Widget build(BuildContext context) {
    final s = stats;
    final parts = [
      (s.present, AppColors.success),
      (s.absent, AppColors.absent),
      (s.leave, AppColors.leave),
      (s.notMarked, track),
    ];
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: SizedBox(
        height: height,
        child: Row(
          children: [
            for (final (n, c) in parts)
              if (n > 0) Expanded(flex: n, child: Container(color: c)),
            if (s.counted == 0) Expanded(child: Container(color: track)),
          ],
        ),
      ),
    );
  }
}
