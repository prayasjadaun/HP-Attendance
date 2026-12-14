import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:intl/intl.dart';

import '../core/formatters.dart';
import '../core/haptics.dart';
import '../core/periods.dart';
import '../core/ui.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../widgets/common.dart';
import '../widgets/day_edit_sheet.dart';
import '../widgets/home_app_bar.dart';
import '../widgets/pickers.dart';
import '../widgets/refresh_indicator_wrapper.dart';

/// Month calendar of the whole team. Every day shows a present / absent /
/// leave bar; tapping a day lists every employee's status for that day.
class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

enum _DayFilter { all, present, late, absent, leave, none }

class _CalendarScreenState extends State<CalendarScreen> {
  final _api = ApiService.instance;
  final Map<String, RangeReport> _cache = {};

  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  late DateTime _selected = DateUtils.dateOnly(DateTime.now());
  RangeReport? _report;
  String? _error;
  bool _loading = false;
  _DayFilter _filter = _DayFilter.all;

  String _key(DateTime m) => '${m.year}-${m.month}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool force = false}) async {
    final key = _key(_month);
    if (!force && _cache.containsKey(key)) {
      setState(() {
        _report = _cache[key];
        _error = null;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await _api.report(monthRange(_month), days: true);
      _cache[key] = r;
      if (_key(_month) == key) _report = r;
    } on ApiException catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _refresh() async {
    _cache.clear();
    await _load(force: true);
  }

  void _goMonth(int delta) {
    AppHaptics.selection();
    final m = DateTime(_month.year, _month.month + delta);
    final now = DateTime.now();
    if (m.isAfter(DateTime(now.year + 1, 12))) return;
    setState(() {
      _month = m;
      _report = _cache[_key(m)];
      final today = DateUtils.dateOnly(now);
      _selected = (m.year == today.year && m.month == today.month) ? today : DateTime(m.year, m.month, 1);
      _filter = _DayFilter.all;
    });
    _load();
  }

  Future<void> _jump() async {
    final d = await context.pickDate(
      title: 'Go to date',
      initial: _selected,
      first: DateTime(2024),
      last: DateTime(DateTime.now().year + 1, 12, 31),
      confirmLabel: 'Show day',
    );
    if (d == null) return;
    setState(() {
      _month = DateTime(d.year, d.month);
      _selected = DateUtils.dateOnly(d);
      _report = _cache[_key(_month)];
      _filter = _DayFilter.all;
    });
    _load();
  }

  void _goToday() {
    final now = DateTime.now();
    setState(() {
      _month = DateTime(now.year, now.month);
      _selected = DateUtils.dateOnly(now);
      _report = _cache[_key(_month)];
      _filter = _DayFilter.all;
    });
    _load();
  }

  /// Every employee's entry for [day].
  List<(EmployeeReportRow, ReportDay)> _entries(DateTime day) {
    final r = _report;
    if (r == null) return const [];
    final out = <(EmployeeReportRow, ReportDay)>[];
    for (final row in r.rows) {
      for (final d in row.days) {
        if (DateUtils.isSameDay(d.date, day)) {
          out.add((row, d));
          break;
        }
      }
    }
    return out;
  }

  Future<void> _openDay(EmployeeReportRow row, ReportDay day) async {
    if (day.date.isAfter(DateTime.now())) {
      context.showSnack('That day has not come yet. Use Leaves for future dates.');
      return;
    }
    final employee = Employee.fromJson(row.employee);
    final changed = await DayEditSheet.show(context, employee, day, officeEnd: _report?.office['office_end']);
    if (changed && mounted) {
      _cache.remove(_key(_month));
      _load(force: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicatorWrapper(
      extraOffset: HomeAppBar.barHeight,
      onRefresh: _refresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          HomeAppBar(
            scrolledSubtitle: 'Calendar  |  ${Fmt.shortDay(_selected)}',
            actions: [
              CircleAction(icon: Iconsax.search_status_copy, onTap: _jump),
              CircleAction(icon: Iconsax.calendar_tick_copy, onTap: _goToday, dark: true),
            ],
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(0, 0, 0, MediaQuery.paddingOf(context).bottom + 40),
            sliver: SliverList.list(
              children: [
                const PageHeader(safeTop: false, subtitle: 'Team, day by day', title: 'Calendar'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _monthCard(),
                      12.vGap,
                      _dayPanel(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────── month grid

  Widget _monthCard() {
    final first = DateTime(_month.year, _month.month, 1);
    final daysInMonth = DateUtils.getDaysInMonth(_month.year, _month.month);
    final lead = first.weekday - 1; // Monday first
    final cells = lead + daysInMonth;
    final rows = (cells / 7).ceil();
    final today = DateUtils.dateOnly(DateTime.now());

    return AppCard(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
      child: Column(
        children: [
          Row(
            children: [
              _navButton(Iconsax.arrow_left_2_copy, () => _goMonth(-1)),
              Expanded(
                child: GestureDetector(
                  onTap: _jump,
                  behavior: HitTestBehavior.opaque,
                  child: Column(
                    children: [
                      Text(DateFormat('MMMM yyyy').format(_month), style: AppTextStyles.title.copyWith(fontWeight: FontWeight.w800)),
                      AnimatedOpacity(
                        opacity: _loading ? 1 : 0,
                        duration: const Duration(milliseconds: 150),
                        child: Text('Loading...', style: AppTextStyles.caption.copyWith(fontSize: 10.5)),
                      ),
                    ],
                  ),
                ),
              ),
              _navButton(Iconsax.arrow_right_3_copy, () => _goMonth(1)),
            ],
          ),
          6.vGap,
          Row(
            children: [
              for (final w in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                Expanded(
                  child: Center(child: Text(w, style: AppTextStyles.overline.copyWith(fontSize: 10))),
                ),
            ],
          ),
          6.vGap,
          GestureDetector(
            onHorizontalDragEnd: (d) {
              final v = d.primaryVelocity ?? 0;
              if (v.abs() < 200) return;
              _goMonth(v < 0 ? 1 : -1);
            },
            child: Column(
              children: [
                for (var r = 0; r < rows; r++)
                  Row(
                    children: [
                      for (var c = 0; c < 7; c++)
                        Expanded(
                          child: () {
                            final n = r * 7 + c - lead + 1;
                            if (n < 1 || n > daysInMonth) return const SizedBox(height: 58);
                            final day = DateTime(_month.year, _month.month, n);
                            return _DayCell(
                              day: day,
                              stats: _DayStats.of(_entries(day)),
                              selected: DateUtils.isSameDay(day, _selected),
                              isToday: day == today,
                              isFuture: day.isAfter(today),
                              onTap: () {
                                AppHaptics.selection();
                                setState(() {
                                  _selected = day;
                                  _filter = _DayFilter.all;
                                });
                              },
                            );
                          }(),
                        ),
                    ],
                  ),
              ],
            ),
          ),
          8.vGap,
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            runSpacing: 4,
            children: [
              _legend(AppColors.success, 'Present'),
              _legend(AppColors.absent, 'Absent'),
              _legend(AppColors.leave, 'Leave'),
              _legend(AppColors.holiday, 'Holiday'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _navButton(IconData icon, VoidCallback onTap) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(12),
    child: Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(12)),
      child: Icon(icon, size: 18),
    ),
  );

  Widget _legend(Color c, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(width: 8, height: 8, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
      5.hGap,
      Text(label, style: AppTextStyles.caption.copyWith(fontSize: 10.5)),
    ],
  );

  // ─────────────────────────────────────────────── selected day

  Widget _dayPanel() {
    if (_error != null && _report == null) {
      return EmptyState(
        icon: Iconsax.wifi_square_copy,
        title: 'Could not load',
        message: _error,
        action: OutlinedButton(onPressed: () => _load(force: true), child: const Text('Retry')),
      );
    }
    if (_report == null) return const LoadingBlock(height: 260);

    final entries = _entries(_selected);
    final s = _DayStats.of(entries);
    final today = DateUtils.dateOnly(DateTime.now());
    final isFuture = _selected.isAfter(today);
    final holidayName = entries.map((e) => e.$2.holidayName).whereType<String>().firstOrNull;

    bool matches(ReportDay d) => switch (_filter) {
      _DayFilter.all => true,
      _DayFilter.present => _DayStats.isPresent(d.status),
      _DayFilter.late => d.status == 'late',
      _DayFilter.absent => d.status == 'absent',
      _DayFilter.leave => d.status == 'leave' || d.leaveCode != null,
      _DayFilter.none => d.status == 'not_marked',
    };
    final shown = entries.where((e) => e.$2.status != 'not_joined' && matches(e.$2)).toList()
      ..sort((a, b) => _rank(a.$2).compareTo(_rank(b.$2)) != 0
          ? _rank(a.$2).compareTo(_rank(b.$2))
          : a.$1.name.compareTo(b.$1.name));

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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Day summary (dark)
        Container(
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
                          (_selected == today ? 'Today' : DateFormat('EEEE').format(_selected)).toUpperCase(),
                          style: AppTextStyles.overline.copyWith(color: AppColors.inkMuted),
                        ),
                        Text(
                          DateFormat('dd MMMM yyyy').format(_selected),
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
                _SegmentBar(stats: s, height: 6, track: AppColors.inkRaised),
              ],
            ],
          ),
        ),
        12.vGap,
        SizedBox(
          height: 38,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              chip(_DayFilter.all, entries.where((e) => e.$2.status != 'not_joined').length, 'All', AppColors.primary),
              chip(_DayFilter.present, s.present, 'Present', AppColors.success),
              chip(_DayFilter.late, s.late, 'Late', AppColors.late),
              chip(_DayFilter.absent, s.absent, 'Absent', AppColors.absent),
              chip(_DayFilter.leave, s.leave, 'Leave', AppColors.leave),
              if (s.notMarked > 0) chip(_DayFilter.none, s.notMarked, 'No record', AppColors.notMarked),
            ],
          ),
        ),
        12.vGap,
        if (shown.isEmpty)
          const EmptyState(icon: Iconsax.people_copy, title: 'Nobody here', message: 'No employee matches this filter on this day.')
        else
          GroupedList(children: [for (final e in shown) _employeeRow(e.$1, e.$2)]),
      ],
    );
  }

  static int _rank(ReportDay d) => switch (d.status) {
    'absent' => 0,
    'not_marked' => 1,
    'leave' => 2,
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

  Widget _employeeRow(EmployeeReportRow row, ReportDay d) {
    final employee = Employee.fromJson(row.employee);
    final style = StatusStyle.of(d.status);
    final String line;
    if (d.punchIn != null) {
      final parts = <String>[
        'In ${Fmt.hhmm(d.punchIn)}',
        d.punchOut == null ? 'No punch out' : 'Out ${Fmt.hhmm(d.punchOut)}',
        if (d.lateMinutes > 0) 'Late ${Fmt.minutes(d.lateMinutes)}',
      ];
      line = parts.join('  |  ');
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
      onTap: () => _openDay(row, d),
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
                      if (d.leaveCode != null && d.status != 'leave') ...[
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

/// Team counts for one day.
class _DayStats {
  _DayStats({
    required this.present,
    required this.late,
    required this.absent,
    required this.leave,
    required this.notMarked,
    required this.holiday,
    required this.weeklyOff,
  });

  final int present;
  final int late;
  final int absent;
  final int leave;
  final int notMarked;
  final int holiday;
  final int weeklyOff;

  /// Employees with a real status on a working day.
  int get counted => present + absent + leave + notMarked;

  static bool isPresent(String s) => s == 'on_time' || s == 'late' || s == 'half_day';

  static _DayStats of(List<(EmployeeReportRow, ReportDay)> entries) {
    var present = 0, late = 0, absent = 0, leave = 0, none = 0, holiday = 0, off = 0;
    for (final (_, d) in entries) {
      switch (d.status) {
        case 'on_time' || 'half_day':
          present++;
        case 'late':
          present++;
          late++;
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
      if (d.leaveCode != null && d.status != 'leave') leave++;
    }
    return _DayStats(
      present: present,
      late: late,
      absent: absent,
      leave: leave,
      notMarked: none,
      holiday: holiday,
      weeklyOff: off,
    );
  }
}

class _SegmentBar extends StatelessWidget {
  const _SegmentBar({required this.stats, this.height = 4, this.track = AppColors.divider});
  final _DayStats stats;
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

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.stats,
    required this.selected,
    required this.isToday,
    required this.isFuture,
    required this.onTap,
  });

  final DateTime day;
  final _DayStats stats;
  final bool selected;
  final bool isToday;
  final bool isFuture;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = stats;
    final isHoliday = s.holiday > 0 && s.counted == 0;
    final isOff = s.weeklyOff > 0 && s.counted == 0 && !isHoliday;
    final hasData = s.counted > 0 && !isFuture;

    Color numColor = AppColors.textPrimary;
    if (selected) {
      numColor = Colors.white;
    } else if (isHoliday) {
      numColor = AppColors.holiday;
    } else if (isOff || isFuture) {
      numColor = AppColors.weeklyOff;
    }

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: 54,
          decoration: BoxDecoration(
            color: selected
                ? AppColors.ink
                : isHoliday
                ? AppColors.holiday.withValues(alpha: 0.08)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            border: isToday && !selected ? Border.all(color: AppColors.primary, width: 1.5) : null,
          ),
          padding: const EdgeInsets.fromLTRB(5, 6, 5, 7),
          child: Column(
            children: [
              Text(
                '${day.day}',
                style: AppTextStyles.body.copyWith(fontWeight: isToday || selected ? FontWeight.w800 : FontWeight.w600, color: numColor),
              ),
              const Spacer(),
              if (hasData)
                _SegmentBar(stats: s, track: selected ? AppColors.inkRaised : AppColors.divider)
              else if (isHoliday)
                Icon(Iconsax.gift_copy, size: 11, color: selected ? Colors.white : AppColors.holiday)
              else if (isOff)
                Text('off', style: AppTextStyles.caption.copyWith(fontSize: 9, color: selected ? AppColors.inkMuted : AppColors.weeklyOff))
              else
                const SizedBox(height: 4),
              if (hasData && s.absent > 0) ...[
                2.vGap,
                Text(
                  '${s.absent}A',
                  style: AppTextStyles.caption.copyWith(
                    fontSize: 8.5,
                    height: 1,
                    fontWeight: FontWeight.w800,
                    color: selected ? const Color(0xFFFB7185) : AppColors.absent,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
