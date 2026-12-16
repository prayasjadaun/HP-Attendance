import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:intl/intl.dart';

import '../core/formatters.dart';
import '../core/haptics.dart';
import '../core/periods.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../widgets/common.dart';
import 'calendar_day_screen.dart';
import '../widgets/day_stats.dart';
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

class _CalendarScreenState extends State<CalendarScreen> {
  final _api = ApiService.instance;
  final Map<String, RangeReport> _cache = {};

  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  late DateTime _selected = DateUtils.dateOnly(DateTime.now());
  RangeReport? _report;
  String? _error;
  bool _loading = false;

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
    });
    _load();
    if (mounted) _openDay(DateUtils.dateOnly(d));
  }

  void _goToday() {
    final now = DateTime.now();
    setState(() {
      _month = DateTime(now.year, now.month);
      _selected = DateUtils.dateOnly(now);
      _report = _cache[_key(_month)];
    });
    _load();
  }

  /// Everyone's attendance for [day] on its own screen.
  Future<void> _openDay(DateTime day) async {
    AppHaptics.selection();
    setState(() => _selected = day);
    await Navigator.push(context, MaterialPageRoute(builder: (_) => CalendarDayScreen(date: day)));
    // Something may have been edited there.
    if (mounted) _refresh();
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
            scrolledSubtitle: 'Calendar  |  ${DateFormat('MMMM yyyy').format(_month)}',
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
                      if (_error != null && _report == null)
                        EmptyState(
                          icon: Iconsax.wifi_square_copy,
                          title: 'Could not load',
                          message: _error,
                          action: OutlinedButton(onPressed: () => _load(force: true), child: const Text('Retry')),
                        )
                      else
                        _monthSummary(),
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
                              stats: DayStats.of(entriesFor(_report, day)),
                              selected: DateUtils.isSameDay(day, _selected),
                              isToday: day == today,
                              isFuture: day.isAfter(today),
                              onTap: () => _openDay(day),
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
              _legend(AppColors.wfh, 'WFH'),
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

  Widget _monthSummary() {
    final r = _report;
    if (r == null) return const SizedBox.shrink();
    Widget stat(String v, String label, Color c) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(v, style: AppTextStyles.number.copyWith(fontSize: 20)),
          Row(
            children: [
              Container(width: 6, height: 6, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
              5.hGap,
              Text(label, style: AppTextStyles.caption.copyWith(fontSize: 11)),
            ],
          ),
        ],
      ),
    );
    var leave = 0.0;
    for (final row in r.rows) {
      leave += row.summary.leaveDays;
    }
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${DateFormat('MMMM').format(_month).toUpperCase()} SO FAR', style: AppTextStyles.overline),
          10.vGap,
          Row(
            children: [
              stat('${r.total('present')}', 'Present', AppColors.success),
              stat('${r.total('late')}', 'Late', AppColors.late),
              stat('${r.total('absent')}', 'Absent', AppColors.absent),
              stat(Fmt.days(leave), 'Leave', AppColors.leave),
            ],
          ),
          10.vGap,
          Text('Employee-days across the team. Tap any date for the full list.', style: AppTextStyles.caption.copyWith(fontSize: 11)),
        ],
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
  final DayStats stats;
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
                DaySegmentBar(stats: s, track: selected ? AppColors.inkRaised : AppColors.divider)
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
