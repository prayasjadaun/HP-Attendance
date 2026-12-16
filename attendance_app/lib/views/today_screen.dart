import 'dart:async';

import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:provider/provider.dart';

import '../core/formatters.dart';
import '../models/models.dart';
import '../providers/dashboard_provider.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../widgets/app_bottom_nav.dart';
import '../widgets/common.dart';
import '../widgets/home_app_bar.dart';
import '../widgets/day_edit_sheet.dart';
import 'employee_detail_screen.dart';
import 'employee_form_screen.dart';
import 'mark_attendance_screen.dart';
import '../widgets/pickers.dart';
import '../widgets/refresh_indicator_wrapper.dart';

class TodayScreen extends StatefulWidget {
  const TodayScreen({super.key});

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => context.read<DashboardProvider>().load(),
    );
  }

  Future<void> _pickDate(DashboardProvider p) async {
    final d = await context.pickDate(
      title: 'Show attendance for',
      initial: p.date,
      first: DateTime(2024),
      last: DateTime.now(),
      confirmLabel: 'Show day',
    );
    if (d != null) p.load(day: d);
  }

  Future<void> _open(Employee e) async {
    final p = context.read<DashboardProvider>();
    // Past date: add / correct that day's times right here.
    if (!DateUtils.isSameDay(p.date, DateTime.now())) {
      final changed = await DayEditSheet.openFor(context, e, p.date);
      if (changed && mounted) p.load(day: p.date);
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => EmployeeDetailScreen(employee: e)),
    );
    if (mounted) p.load();
  }

  /// Bulk / back-dated attendance: date + employees + time in one screen.
  Future<void> _markPast(DashboardProvider p) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => MarkAttendanceScreen(initialDate: p.date),
      ),
    );
    if (saved == true && mounted) p.load(day: p.date);
  }

  Future<void> _add() async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const EmployeeFormScreen()),
    );
    if (saved == true && mounted) context.read<DashboardProvider>().load();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<DashboardProvider>();
    final data = p.data;
    final items = p.visible;
    final isToday = DateUtils.isSameDay(p.date, DateTime.now());

    return RefreshIndicatorWrapper(
      extraOffset: HomeAppBar.barHeight,
      onRefresh: () => p.load(),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          HomeAppBar(
            scrolledSubtitle: isToday
                ? 'Today  |  ${Fmt.shortDay(p.date)}'
                : Fmt.day(p.date),
            actions: [
              CircleAction(
                icon: Iconsax.calendar_1_copy,
                onTap: () => _pickDate(p),
              ),
              CircleAction(
                icon: Iconsax.calendar_edit_copy,
                onTap: () => _markPast(p),
              ),
              CircleAction(
                icon: Iconsax.user_add_copy,
                onTap: _add,
                dark: true,
              ),
            ],
          ),
          SliverToBoxAdapter(
            child: PageHeader(
              safeTop: false,
              subtitle: isToday
                  ? '${Fmt.greeting()}  |  ${Fmt.shortDay(p.date)}'
                  : Fmt.day(p.date),
              title: isToday ? 'Today' : 'Attendance',
              trailing: isToday
                  ? null
                  : TextButton.icon(
                      onPressed: () => p.load(day: DateTime.now()),
                      icon: const Icon(
                        Iconsax.refresh_left_square_copy,
                        size: 18,
                      ),
                      label: const Text('Back to today'),
                    ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            sliver: SliverList.list(
              children: [
                _Hero(provider: p),
                if (data != null &&
                    (data.holiday != null || data.isWeeklyOff)) ...[
                  12.vGap,
                  _Banner(
                    icon: data.holiday != null
                        ? Iconsax.gift_copy
                        : Iconsax.coffee_copy,
                    color: data.holiday != null
                        ? AppColors.holiday
                        : AppColors.textSecondary,
                    text: data.holiday != null
                        ? '${data.holiday} - holiday. Anyone punched in is extra work.'
                        : 'Weekly off. Anyone punched in is extra work.',
                  ),
                ],
                AppSpacing.md.vGap,
                TextField(
                  onChanged: p.setQuery,
                  decoration: const InputDecoration(
                    hintText: 'Search name, code, department',
                    prefixIcon: Icon(Iconsax.search_normal_1_copy, size: 19),
                    contentPadding: EdgeInsets.symmetric(vertical: 13),
                  ),
                ),
                if (data != null) ...[12.vGap, _Filters(provider: p)],
                AppSpacing.md.vGap,
              ],
            ),
          ),
          if (p.loading && data == null)
            const SliverToBoxAdapter(child: LoadingBlock())
          else if (p.error != null && data == null)
            SliverToBoxAdapter(
              child: EmptyState(
                icon: Iconsax.wifi_square_copy,
                title: 'Could not load',
                message: p.error,
                action: OutlinedButton(
                  onPressed: () => p.load(),
                  child: const Text('Retry'),
                ),
              ),
            )
          else if (items.isEmpty)
            SliverToBoxAdapter(
              child: EmptyState(
                icon: Iconsax.people_copy,
                title: (data?.items.isEmpty ?? true)
                    ? 'No employees yet'
                    : 'Nobody here',
                message: (data?.items.isEmpty ?? true)
                    ? 'Add your team to start marking attendance.'
                    : 'No employee matches this filter.',
                action: (data?.items.isEmpty ?? true)
                    ? ElevatedButton(
                        onPressed: _add,
                        child: const Text('Add employee'),
                      )
                    : null,
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              sliver: SliverToBoxAdapter(
                child: GroupedList(
                  children: [
                    for (final it in items)
                      _EmployeeRow(
                        item: it,
                        isToday: data!.isToday,
                        onTap: () => _open(it.employee),
                      ),
                  ],
                ),
              ),
            ),
          SliverToBoxAdapter(
            child: SizedBox(height: AppBottomNav.contentInset(context)),
          ),
        ],
      ),
    );
  }
}

/// Dark summary card: present count, live clock, status breakdown bar.
class _Hero extends StatelessWidget {
  const _Hero({required this.provider});
  final DashboardProvider provider;

  @override
  Widget build(BuildContext context) {
    final data = provider.data;
    final s = data?.stats ?? const <String, int>{};
    final total = s['total'] ?? 0;
    final present = s['present'] ?? 0;
    final segments = [
      (s['on_time'] ?? 0, AppColors.onTime, 'On time'),
      (s['late'] ?? 0, AppColors.late, 'Late'),
      (s['half_day'] ?? 0, AppColors.halfDay, 'Half'),
      (s['wfh'] ?? 0, AppColors.wfh, 'WFH'),
      ((s['leave'] ?? 0) + (s['absent'] ?? 0), AppColors.leave, 'Away'),
      (s['not_marked'] ?? 0, AppColors.inkRaised, 'Pending'),
    ];

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.ink,
        borderRadius: BorderRadius.circular(AppRadius.xl),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'PRESENT',
                      style: AppTextStyles.overline.copyWith(
                        color: AppColors.inkMuted,
                      ),
                    ),
                    4.vGap,
                    RichText(
                      text: TextSpan(
                        children: [
                          TextSpan(
                            text: '$present',
                            style: AppTextStyles.largeTitle.copyWith(
                              color: Colors.white,
                              fontSize: 44,
                              height: 1,
                            ),
                          ),
                          TextSpan(
                            text: ' / $total',
                            style: AppTextStyles.heading.copyWith(
                              color: AppColors.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    6.vGap,
                    Text(
                      [
                        '${s['in_office'] ?? 0} in office',
                        '${s['punched_out'] ?? 0} left',
                        if ((s['wfh'] ?? 0) > 0) '${s['wfh']} from home',
                      ].join('  |  '),
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const _LiveClock(),
            ],
          ),
          18.vGap,
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: SizedBox(
              height: 8,
              child: total == 0
                  ? Container(color: AppColors.inkRaised)
                  : Row(
                      children: [
                        for (final (count, color, _) in segments)
                          if (count > 0)
                            Expanded(
                              flex: count,
                              child: Container(
                                margin: const EdgeInsets.only(right: 2),
                                color: color,
                              ),
                            ),
                      ],
                    ),
            ),
          ),
          12.vGap,
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              for (final (count, color, label) in segments)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: color == AppColors.inkRaised
                            ? AppColors.inkMuted
                            : color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    5.hGap,
                    Text(
                      '$label $count',
                      style: AppTextStyles.caption.copyWith(
                        color: Colors.white70,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
            ],
          ),
          if (data != null) ...[
            14.vGap,
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: AppColors.inkRaised,
                borderRadius: BorderRadius.circular(AppRadius.sm),
              ),
              child: Row(
                children: [
                  const Icon(
                    Iconsax.clock_copy,
                    size: 15,
                    color: AppColors.inkMuted,
                  ),
                  8.hGap,
                  Expanded(
                    child: Text(
                      '${Fmt.hhmm(data.office.short(data.office.officeStart))} - ${Fmt.hhmm(data.office.short(data.office.officeEnd))}',
                      style: AppTextStyles.caption.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    'Late after ${Fmt.hhmm(data.office.short(data.office.graceUntil))}',
                    style: AppTextStyles.caption.copyWith(
                      color: AppColors.warning,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _LiveClock extends StatefulWidget {
  const _LiveClock();

  @override
  State<_LiveClock> createState() => _LiveClockState();
}

class _LiveClockState extends State<_LiveClock> {
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  /// Ticks right on each new second, so the seconds never skip or lag.
  void _schedule() {
    final now = DateTime.now();
    _t = Timer(Duration(milliseconds: 1000 - now.millisecond), () {
      if (!mounted) return;
      setState(() {});
      _schedule();
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final h = now.hour % 12 == 0 ? 12 : now.hour % 12;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          '$h:${now.minute.toString().padLeft(2, '0')}',
          style: AppTextStyles.number.copyWith(
            color: Colors.white,
            fontSize: 26,
            fontWeight: FontWeight.w800,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        Text(
          '${now.second.toString().padLeft(2, '0')}s  ${now.hour < 12 ? 'AM' : 'PM'}',
          style: AppTextStyles.caption.copyWith(
            color: AppColors.inkMuted,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.icon, required this.color, required this.text});
  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(AppRadius.md),
    ),
    child: Row(
      children: [
        Icon(icon, color: color, size: 19),
        AppSpacing.sm.hGap,
        Expanded(
          child: Text(
            text,
            style: AppTextStyles.caption.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

class _Filters extends StatelessWidget {
  const _Filters({required this.provider});
  final DashboardProvider provider;

  @override
  Widget build(BuildContext context) {
    final s = provider.data!.stats;
    Widget chip(EmployeeFilter f, int value, String label, Color color) =>
        Padding(
          padding: const EdgeInsets.only(right: 6),
          child: FilterChipTile(
            value: '$value',
            label: label,
            color: color,
            selected: provider.filter == f,
            onTap: () => provider.setFilter(
              provider.filter == f ? EmployeeFilter.all : f,
            ),
          ),
        );
    return SizedBox(
      height: 38,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          chip(EmployeeFilter.all, s['total'] ?? 0, 'All', AppColors.primary),
          chip(
            EmployeeFilter.notMarked,
            s['not_marked'] ?? 0,
            provider.data!.isToday ? 'Pending' : 'No record',
            AppColors.notMarked,
          ),
          chip(
            EmployeeFilter.inOffice,
            s['in_office'] ?? 0,
            'In office',
            AppColors.success,
          ),
          chip(EmployeeFilter.late, s['late'] ?? 0, 'Late', AppColors.late),
          chip(
            EmployeeFilter.punchedOut,
            s['punched_out'] ?? 0,
            'Left',
            AppColors.primary,
          ),
          chip(EmployeeFilter.absent, s['absent'] ?? 0, 'Absent', AppColors.absent),
          chip(EmployeeFilter.onLeave, s['leave'] ?? 0, 'On leave', AppColors.leave),
          chip(EmployeeFilter.wfh, s['wfh'] ?? 0, 'WFH', AppColors.wfh),
        ],
      ),
    );
  }
}

class _EmployeeRow extends StatelessWidget {
  const _EmployeeRow({
    required this.item,
    required this.isToday,
    required this.onTap,
  });
  final DashboardItem item;
  final bool isToday;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final e = item.employee;
    final a = item.attendance;

    String status;
    String line;
    Widget trailing;
    if (a == null) {
      status = 'not_marked';
      line = isToday ? 'Not punched in' : 'No record  |  tap to add time';
      trailing = Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: AppColors.primarySoft,
          borderRadius: BorderRadius.circular(AppRadius.pill),
        ),
        child: Text(
          isToday ? 'Punch in' : 'Add time',
          style: AppTextStyles.caption.copyWith(
            color: AppColors.primary,
            fontWeight: FontWeight.w800,
          ),
        ),
      );
    } else if (a.isPresent) {
      status = a.isInOffice && isToday
          ? (a.isOnBreak ? 'on_break' : (a.isLate ? 'late' : 'in_office'))
          : a.status;
      line = a.isInOffice
          ? (a.isOnBreak
                ? 'On break'
                : (a.isLate ? 'Late by ${Fmt.minutes(a.lateMinutes)}' : 'On time'))
          : 'Worked ${Fmt.minutes(a.workedMinutes)}';
      if (a.breakMinutes > 0) line = '$line  |  break ${Fmt.minutes(a.breakMinutes)}';
      if (a.fromDevice) line = '$line  |  device';
      if (a.leaveCode != null) line = '$line  |  ${a.leaveCode} half day';
      trailing = Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            a.isInOffice ? Fmt.time(a.punchIn) : Fmt.time(a.punchOut),
            style: AppTextStyles.number.copyWith(fontSize: 14),
          ),
          Text(
            a.isInOffice ? 'IN' : 'OUT',
            style: AppTextStyles.overline.copyWith(
              fontSize: 9.5,
              color: a.isInOffice ? AppColors.success : AppColors.textSecondary,
            ),
          ),
        ],
      );
    } else {
      status = a.status;
      line = a.note.isNotEmpty ? a.note : StatusStyle.of(a.status).label;
      trailing = StatusPill(a.status, dense: true);
    }

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            EmployeeAvatar(
              e,
              size: 42,
              dot: a == null ? null : StatusStyle.of(status).color,
            ),
            14.hGap,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    e.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.body.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  2.vGap,
                  Text(
                    line,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.caption.copyWith(
                      fontSize: 11.5,
                      color: StatusStyle.of(status).color == AppColors.notMarked
                          ? AppColors.textSecondary
                          : StatusStyle.of(status).color,
                    ),
                  ),
                ],
              ),
            ),
            8.hGap,
            trailing,
          ],
        ),
      ),
    );
  }
}
