import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:intl/intl.dart';

import '../core/formatters.dart';
import '../core/haptics.dart';
import '../core/ui.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../widgets/common.dart';
import '../widgets/day_edit_sheet.dart';
import '../widgets/day_stats.dart';
import '../widgets/refresh_indicator_wrapper.dart';

/// Everyone's attendance for one day: counts, filters and the full list.
/// Opened from the Calendar tab. Arrows in the bar step to the previous /
/// next day; tapping an employee edits that day.
class CalendarDayScreen extends StatefulWidget {
  const CalendarDayScreen({super.key, required this.date});
  final DateTime date;

  @override
  State<CalendarDayScreen> createState() => _CalendarDayScreenState();
}

enum _DayFilter { all, present, late, absent, leave, wfh, none }

class _CalendarDayScreenState extends State<CalendarDayScreen> {
  final _api = ApiService.instance;

  late DateTime _date = DateUtils.dateOnly(widget.date);
  RangeReport? _report;
  String? _error;
  bool _loading = true;
  _DayFilter _filter = _DayFilter.all;
  String _q = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final day = _date;
    try {
      final r = await _api.report(DateTimeRange(start: day, end: day), days: true);
      if (day == _date) _report = r;
    } on ApiException catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() => _loading = false);
  }

  void _step(int days) {
    AppHaptics.selection();
    setState(() {
      _date = _date.add(Duration(days: days));
      _report = null;
      _filter = _DayFilter.all;
    });
    _load();
  }

  Future<void> _openDay(DayEntry e) async {
    final (row, day) = e;
    if (day.date.isAfter(DateTime.now())) {
      context.showSnack('That day has not come yet. Use Leaves for future dates.');
      return;
    }
    final changed = await DayEditSheet.show(
      context,
      Employee.fromJson(row.employee),
      day,
      officeEnd: _report?.office['office_end'],
    );
    if (changed && mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final today = DateUtils.dateOnly(DateTime.now());
    final canGoNext = _date.isBefore(DateTime(today.year + 1, 12, 31));
    return Scaffold(
      appBar: AppBar(
        title: Column(
          children: [
            Text(DateFormat('EEE, dd MMM yyyy').format(_date)),
            if (_date == today)
              Text('Today', style: AppTextStyles.caption.copyWith(color: AppColors.primary, fontWeight: FontWeight.w700)),
          ],
        ),
        actions: [
          IconButton(onPressed: () => _step(-1), icon: const Icon(Iconsax.arrow_left_2_copy, size: 20)),
          IconButton(onPressed: canGoNext ? () => _step(1) : null, icon: const Icon(Iconsax.arrow_right_3_copy, size: 20)),
          4.hGap,
        ],
      ),
      body: RefreshIndicatorWrapper(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, MediaQuery.paddingOf(context).bottom + 32),
          children: _body(today),
        ),
      ),
    );
  }

  List<Widget> _body(DateTime today) {
    if (_error != null && _report == null) {
      return [
        EmptyState(
          icon: Iconsax.wifi_square_copy,
          title: 'Could not load',
          message: _error,
          action: OutlinedButton(onPressed: _load, child: const Text('Retry')),
        ),
      ];
    }
    if (_report == null) return const [LoadingBlock(height: 170), SizedBox(height: 12), LoadingBlock(height: 320)];

    final entries = entriesFor(_report, _date).where((e) => e.$2.status != 'not_joined').toList();
    final s = DayStats.of(entries);
    final isFuture = _date.isAfter(today);
    final holidayName = entries.map((e) => e.$2.holidayName).whereType<String>().firstOrNull;

    bool matches(ReportDay d) => switch (_filter) {
      _DayFilter.all => true,
      _DayFilter.present => DayStats.isPresent(d.status),
      _DayFilter.late => d.status == 'late',
      _DayFilter.absent => d.status == 'absent',
      _DayFilter.leave => d.status == 'leave' || (d.leaveCode != null && d.status != 'wfh'),
      _DayFilter.wfh => d.status == 'wfh',
      _DayFilter.none => d.status == 'not_marked',
    };
    final q = _q.trim().toLowerCase();
    final shown =
        entries
            .where((e) => matches(e.$2))
            .where((e) => q.isEmpty || e.$1.name.toLowerCase().contains(q) || e.$1.code.toLowerCase().contains(q))
            .toList()
          ..sort((a, b) {
            final r = _rank(a.$2).compareTo(_rank(b.$2));
            return r != 0 ? r : a.$1.name.compareTo(b.$1.name);
          });

    Widget chip(_DayFilter f, int n, String label, Color color) => Padding(
      padding: const EdgeInsets.only(right: 6),
      child: FilterChipTile(
        value: '$n',
        label: label,
        color: color,
        selected: _filter == f,
        onTap: () => setState(() => _filter = _filter == f ? _DayFilter.all : f),
      ),
    );

    return [
      // Day summary
      AnimatedOpacity(
        duration: const Duration(milliseconds: 150),
        opacity: _loading ? 0.6 : 1,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(AppRadius.lg)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (_date == today ? 'Today' : DateFormat('EEEE').format(_date)).toUpperCase(),
                          style: AppTextStyles.overline.copyWith(color: AppColors.inkMuted),
                        ),
                        Text(
                          DateFormat('dd MMMM yyyy').format(_date),
                          style: AppTextStyles.heading.copyWith(color: Colors.white, fontSize: 20),
                        ),
                      ],
                    ),
                  ),
                  if (holidayName != null)
                    Tag(holidayName, color: AppColors.holiday, filled: true)
                  else if (s.weeklyOff > 0 && s.counted == 0)
                    const Tag('Week off', color: AppColors.weeklyOff, filled: true)
                  else if (isFuture)
                    const Tag('Upcoming', color: AppColors.inkMuted, filled: true),
                ],
              ),
              14.vGap,
              Row(
                children: [
                  _heroStat('${s.present}', 'Present', AppColors.mint),
                  _heroStat('${s.late}', 'Late', AppColors.warning),
                  _heroStat('${s.absent}', 'Absent', const Color(0xFFFB7185)),
                  _heroStat('${s.leave}', 'Leave', const Color(0xFF38BDF8)),
                ],
              ),
              if (s.counted > 0) ...[
                12.vGap,
                DaySegmentBar(stats: s, height: 6, track: AppColors.inkRaised),
              ],
            ],
          ),
        ),
      ),
      12.vGap,
      SizedBox(
        height: 38,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            chip(_DayFilter.all, entries.length, 'All', AppColors.primary),
            chip(_DayFilter.present, s.present, 'Present', AppColors.success),
            chip(_DayFilter.late, s.late, 'Late', AppColors.late),
            chip(_DayFilter.absent, s.absent, 'Absent', AppColors.absent),
            chip(_DayFilter.leave, s.leave, 'Leave', AppColors.leave),
            if (s.wfh > 0) chip(_DayFilter.wfh, s.wfh, 'WFH', AppColors.wfh),
            if (s.notMarked > 0) chip(_DayFilter.none, s.notMarked, 'No record', AppColors.notMarked),
          ],
        ),
      ),
      12.vGap,
      TextField(
        onChanged: (v) => setState(() => _q = v),
        decoration: const InputDecoration(
          hintText: 'Search employee',
          prefixIcon: Icon(Iconsax.search_normal_1_copy, size: 19),
          contentPadding: EdgeInsets.symmetric(vertical: 13),
        ),
      ),
      12.vGap,
      if (shown.isEmpty)
        const EmptyState(icon: Iconsax.people_copy, title: 'Nobody here', message: 'No employee matches this filter on this day.')
      else
        GroupedList(children: [for (final e in shown) _employeeRow(e)]),
    ];
  }

  static int _rank(ReportDay d) => switch (d.status) {
    'absent' => 0,
    'not_marked' => 1,
    'leave' => 2,
    'wfh' => 3,
    'late' => 3,
    'half_day' => 4,
    'on_time' => 5,
    _ => 6,
  };

  Widget _heroStat(String value, String label, Color color) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value, style: AppTextStyles.number.copyWith(fontSize: 24, color: Colors.white)),
        Row(
          children: [
            Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
            5.hGap,
            Text(label, style: AppTextStyles.caption.copyWith(color: AppColors.inkMuted, fontSize: 11.5)),
          ],
        ),
      ],
    ),
  );

  Widget _employeeRow(DayEntry e) {
    final (row, d) = e;
    final employee = Employee.fromJson(row.employee);
    final style = StatusStyle.of(d.status);
    final String line;
    if (d.punchIn != null) {
      line = [
        'In ${Fmt.hhmm(d.punchIn)}',
        d.punchOut == null ? 'No punch out' : 'Out ${Fmt.hhmm(d.punchOut)}',
        if (d.lateMinutes > 0) 'Late ${Fmt.minutes(d.lateMinutes)}',
      ].join('  |  ');
    } else if (d.status == 'wfh') {
      line = d.note.isNotEmpty ? d.note : 'Working from home';
    } else if (d.status == 'leave') {
      line = d.leaveCode == null ? 'On leave' : '${d.leaveCode} leave';
    } else if (d.status == 'not_marked') {
      line = d.date.isAfter(DateTime.now()) ? 'Upcoming' : 'No record  |  tap to add';
    } else if (d.note.isNotEmpty) {
      line = d.note;
    } else {
      line = style.label;
    }
    return InkWell(
      onTap: () => _openDay(e),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        child: Row(
          children: [
            EmployeeAvatar(employee, size: 40, dot: d.status == 'not_marked' ? null : style.color),
            12.hGap,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          employee.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (d.leaveCode != null && d.status != 'leave' && d.status != 'wfh') ...[
                        6.hGap,
                        Tag('${d.leaveCode} half', color: AppColors.leave),
                      ],
                    ],
                  ),
                  2.vGap,
                  Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTextStyles.caption.copyWith(fontSize: 11.5)),
                ],
              ),
            ),
            8.hGap,
            StatusPill(d.status, dense: true),
          ],
        ),
      ),
    );
  }
}
