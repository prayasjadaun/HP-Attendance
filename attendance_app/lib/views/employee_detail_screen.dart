import 'dart:async';

import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../core/formatters.dart';
import '../core/ui.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../widgets/common.dart';
import '../widgets/day_edit_sheet.dart';
import '../widgets/live_duration_text.dart';
import '../widgets/month_calendar.dart';
import '../widgets/slide_to_confirm.dart';
import 'employee_form_screen.dart';

class EmployeeDetailScreen extends StatefulWidget {
  const EmployeeDetailScreen({super.key, required this.employee, this.initialMonth});
  final Employee employee;
  final DateTime? initialMonth;

  @override
  State<EmployeeDetailScreen> createState() => _EmployeeDetailScreenState();
}

class _EmployeeDetailScreenState extends State<EmployeeDetailScreen> {
  final _api = ApiService.instance;
  late Employee _employee = widget.employee;
  late DateTime _month = widget.initialMonth ?? DateTime(DateTime.now().year, DateTime.now().month);

  Attendance? _today;
  OfficeSettings? _office;
  EmployeeMonthReport? _report;
  bool _loadingToday = true;
  bool _loadingReport = true;
  bool _punching = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<void> _loadAll() async {
    await Future.wait([_loadToday(), _loadReport()]);
  }

  Future<void> _loadToday() async {
    try {
      final results = await Future.wait([
        _api.todayAttendance(_employee.id),
        if (_office == null) _api.settings(),
      ]);
      _today = results[0] as Attendance?;
      if (results.length > 1) _office = results[1] as OfficeSettings;
      _error = null;
    } on ApiException catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() => _loadingToday = false);
  }

  Future<void> _loadReport() async {
    setState(() => _loadingReport = true);
    try {
      _report = await _api.employeeReport(_employee.id, _month);
      _employee = _report!.employee;
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
    if (mounted) setState(() => _loadingReport = false);
  }

  Future<void> _punchIn({String? time}) async {
    setState(() => _punching = true);
    try {
      final a = await _api.punchIn(_employee.id, time: time);
      _today = a;
      if (!mounted) return;
      context.showSnack(
        a.isLate
            ? '${_employee.name} punched in · Late by ${Fmt.minutes(a.lateMinutes)}'
            : '${_employee.name} punched in on time',
      );
      _loadReport();
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
    if (mounted) setState(() => _punching = false);
  }

  Future<void> _punchOut({String? time}) async {
    setState(() => _punching = true);
    try {
      final a = await _api.punchOut(_employee.id, time: time);
      _today = a;
      if (!mounted) return;
      context.showSnack('${_employee.name} punched out · ${Fmt.minutes(a.workedMinutes)} worked');
      _loadReport();
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
    if (mounted) setState(() => _punching = false);
  }

  Future<void> _punchAtTime(bool isIn) async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.now(),
      helpText: isIn ? 'Punch in time' : 'Punch out time',
    );
    if (t == null) return;
    final value = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    isIn ? _punchIn(time: value) : _punchOut(time: value);
  }

  Future<void> _editDay(ReportDay day) async {
    final changed = await DayEditSheet.show(context, _employee, day);
    if (changed) {
      _loadAll();
    }
  }

  ReportDay _todayAsReportDay() {
    final now = DateTime.now();
    final t = _today;
    String? hm(DateTime? d) =>
        d == null ? null : '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    return ReportDay({
      'date': Fmt.apiDate(now),
      'status': t?.status ?? 'not_marked',
      'punch_in': hm(t?.punchIn),
      'punch_out': hm(t?.punchOut),
      'note': t?.note ?? '',
    });
  }

  Future<void> _onMenu(String v) async {
    switch (v) {
      case 'in_time':
        _punchAtTime(true);
      case 'out_time':
        _punchAtTime(false);
      case 'edit_today':
        _editDay(_todayAsReportDay());
      case 'edit':
        final saved = await Navigator.push<bool>(
          context,
          MaterialPageRoute(builder: (_) => EmployeeFormScreen(employee: _employee)),
        );
        if (saved == true) _loadReport();
      case 'deactivate':
        final ok = await context.confirm(
          'Deactivate ${_employee.name}?',
          'They will be hidden from the attendance list. Past records stay in reports.',
          ok: 'Deactivate',
          destructive: true,
        );
        if (!ok) return;
        try {
          await _api.deactivateEmployee(_employee.id);
          if (!mounted) return;
          context.showSnack('${_employee.name} deactivated');
          Navigator.pop(context);
        } on ApiException catch (e) {
          if (mounted) context.showSnack(e.message, isError: true);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = _today;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Employee'),
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Iconsax.more),
            color: AppColors.surface,
            onSelected: _onMenu,
            itemBuilder: (_) => [
              if (t?.punchIn == null) _menu('in_time', Iconsax.login, 'Punch in at a set time'),
              if (t != null && t.isInOffice) _menu('out_time', Iconsax.logout, 'Punch out at a set time'),
              _menu('edit_today', Iconsax.calendar_edit, 'Leave / absent / fix today'),
              _menu('edit', Iconsax.edit, 'Edit employee'),
              _menu('deactivate', Iconsax.user_remove, 'Deactivate', color: AppColors.error),
            ],
          ),
        ],
      ),
      body: RefreshIndicator(
        color: AppColors.primary,
        onRefresh: _loadAll,
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            _profileCard(),
            AppSpacing.md.vGap,
            _punchCard(),
            AppSpacing.lg.vGap,
            SectionTitle('Monthly overview'),
            MonthSwitcher(
              month: _month,
              onChanged: (m) {
                setState(() => _month = m);
                _loadReport();
              },
            ),
            AppSpacing.md.vGap,
            if (_loadingReport && _report == null)
              const Padding(
                padding: EdgeInsets.all(AppSpacing.xl),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_report != null) ...[
              AnimatedOpacity(
                opacity: _loadingReport ? 0.5 : 1,
                duration: const Duration(milliseconds: 200),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_report!.summary != null) _summaryGrid(_report!.summary!),
                    AppSpacing.md.vGap,
                    MonthCalendar(days: _report!.days, onDayTap: _editDay),
                    AppSpacing.lg.vGap,
                    SectionTitle('Day by day'),
                    ..._dayList(),
                  ],
                ),
              ),
            ],
            AppSpacing.xl.vGap,
          ],
        ),
      ),
    );
  }

  PopupMenuItem<String> _menu(String v, IconData icon, String label, {Color? color}) => PopupMenuItem(
    value: v,
    child: Row(
      children: [
        Icon(icon, size: 18, color: color ?? AppColors.textPrimary),
        AppSpacing.sm.hGap,
        Text(label, style: AppTextStyles.body.copyWith(color: color)),
      ],
    ),
  );

  Widget _profileCard() {
    final e = _employee;
    return AppCard(
      child: Row(
        children: [
          EmployeeAvatar(e, size: 60),
          AppSpacing.md.hGap,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(e.name, style: AppTextStyles.title),
                Text(
                  [if (e.designation.isNotEmpty) e.designation, if (e.department.isNotEmpty) e.department]
                      .join(' · '),
                  style: AppTextStyles.caption,
                ),
                AppSpacing.xs.vGap,
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _chip(Iconsax.personalcard, e.empCode),
                    if (e.phone.isNotEmpty) _chip(Iconsax.call, e.phone),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(IconData icon, String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: AppColors.background,
      borderRadius: BorderRadius.circular(AppRadius.pill),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12, color: AppColors.textSecondary),
        const SizedBox(width: 4),
        Text(text, style: AppTextStyles.caption.copyWith(fontSize: 11)),
      ],
    ),
  );

  Widget _punchCard() {
    if (_loadingToday) {
      return const AppCard(
        child: SizedBox(height: 160, child: Center(child: CircularProgressIndicator())),
      );
    }
    if (_error != null && _today == null) {
      return AppCard(
        child: EmptyState(
          icon: Iconsax.wifi_square,
          title: 'Could not load today',
          message: _error,
          action: OutlinedButton(onPressed: _loadToday, child: const Text('Retry')),
        ),
      );
    }

    final t = _today;
    final now = DateTime.now();
    final heading = Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Today', style: AppTextStyles.caption),
              Text(Fmt.day(now), style: AppTextStyles.title.copyWith(fontSize: 15)),
            ],
          ),
        ),
        if (t != null)
          StatusPill(t.isPresent && t.isInOffice && !t.isLate ? 'in_office' : t.status)
        else
          const StatusPill('not_marked'),
      ],
    );

    // Punched out: show the day's summary.
    if (t != null && t.isPunchedOut) {
      return AppCard(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            heading,
            AppSpacing.lg.vGap,
            _timeline(t),
            AppSpacing.md.vGap,
            _highlightBox('Total working hours', Fmt.minutes(t.workedMinutes), AppColors.primary),
            AppSpacing.md.vGap,
            Row(
              children: [
                Expanded(
                  child: _miniStat('Late by', t.isLate ? Fmt.minutes(t.lateMinutes) : '—', AppColors.late),
                ),
                AppSpacing.sm.hGap,
                Expanded(child: _miniStat('Overtime', Fmt.minutes(t.overtimeMinutes), AppColors.success)),
                AppSpacing.sm.hGap,
                Expanded(child: _miniStat('Left early', Fmt.minutes(t.earlyLeaveMinutes), AppColors.error)),
              ],
            ),
            AppSpacing.md.vGap,
            Center(
              child: Text('Day complete ✓', style: AppTextStyles.caption.copyWith(color: AppColors.success)),
            ),
          ],
        ),
      );
    }

    // In office: live timer + slide to punch out.
    if (t != null && t.isInOffice) {
      return AppCard(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            heading,
            AppSpacing.sm.vGap,
            Text(
              'Punched in at ${Fmt.time(t.punchIn)}'
              '${t.isLate ? ' · Late by ${Fmt.minutes(t.lateMinutes)}' : ' · On time'}',
              style: AppTextStyles.caption.copyWith(color: t.isLate ? AppColors.late : AppColors.success),
            ),
            AppSpacing.lg.vGap,
            Container(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Column(
                children: [
                  Text('Time in office', style: AppTextStyles.caption),
                  AppSpacing.xs.vGap,
                  LiveDurationText(
                    since: t.punchIn!,
                    style: AppTextStyles.heading.copyWith(
                      color: AppColors.primary,
                      fontSize: 30,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (_office != null) ...[
                    AppSpacing.xs.vGap,
                    Text(
                      'Office ends at ${Fmt.hhmm(_office!.short(_office!.officeEnd))}',
                      style: AppTextStyles.caption.copyWith(fontSize: 11),
                    ),
                  ],
                ],
              ),
            ),
            AppSpacing.lg.vGap,
            SlideToConfirm(
              label: 'Slide to punch out',
              color: AppColors.error,
              icon: Iconsax.logout,
              isLoading: _punching,
              onConfirm: () => _punchOut(),
            ),
          ],
        ),
      );
    }

    // Not punched in (or leave/absent marked): slide to punch in.
    final away = t != null && !t.isPresent;
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          heading,
          AppSpacing.md.vGap,
          if (away)
            Text(
              'Marked as ${StatusStyle.of(t.status).label.toLowerCase()}'
              '${t.note.isNotEmpty ? ' · ${t.note}' : ''}. You can still punch in if they arrived.',
              style: AppTextStyles.caption,
            )
          else if (_office != null)
            _GraceCountdown(office: _office!),
          AppSpacing.lg.vGap,
          SlideToConfirm(
            label: 'Slide to punch in',
            icon: Iconsax.login,
            isLoading: _punching,
            onConfirm: () => _punchIn(),
          ),
        ],
      ),
    );
  }

  Widget _timeline(Attendance t) {
    Widget point(String label, DateTime? time, Color color, IconData icon) => Expanded(
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.12), shape: BoxShape.circle),
            child: Icon(icon, size: 16, color: color),
          ),
          AppSpacing.sm.hGap,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: AppTextStyles.caption.copyWith(fontSize: 11)),
              Text(Fmt.time(time), style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600)),
            ],
          ),
        ],
      ),
    );
    return Row(
      children: [
        point('Punch in', t.punchIn, t.isLate ? AppColors.late : AppColors.success, Iconsax.login),
        point('Punch out', t.punchOut, AppColors.error, Iconsax.logout),
      ],
    );
  }

  Widget _highlightBox(String label, String value, Color color) => Container(
    padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(AppRadius.md),
    ),
    child: Column(
      children: [
        Text(label, style: AppTextStyles.caption),
        AppSpacing.xs.vGap,
        Text(value, style: AppTextStyles.heading.copyWith(color: color)),
      ],
    ),
  );

  Widget _miniStat(String label, String value, Color color) => Container(
    padding: const EdgeInsets.symmetric(vertical: 10),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(AppRadius.md),
    ),
    child: Column(
      children: [
        Text(value, style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700, color: color)),
        Text(label, style: AppTextStyles.caption.copyWith(fontSize: 11)),
      ],
    ),
  );

  Widget _summaryGrid(ReportSummary s) {
    final tiles = [
      ('${s.present}', 'Present', AppColors.success),
      ('${s.onTime}', 'On time', AppColors.onTime),
      ('${s.late}', 'Late', AppColors.late),
      ('${s.absent}', 'Absent', AppColors.absent),
      ('${s.leave}', 'Leave', AppColors.leave),
      ('${s.halfDay}', 'Half day', AppColors.halfDay),
      ('${s.holiday}', 'Holidays', AppColors.holiday),
      ('${s.attendancePercent.toStringAsFixed(0)}%', 'Attendance', AppColors.primary),
    ];
    return Column(
      children: [
        GridView.count(
          crossAxisCount: 4,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 1.05,
          children: [
            for (final (v, l, c) in tiles)
              Container(
                decoration: BoxDecoration(
                  color: c.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(v, style: AppTextStyles.title.copyWith(color: c)),
                    Text(l, style: AppTextStyles.caption.copyWith(fontSize: 10.5)),
                  ],
                ),
              ),
          ],
        ),
        AppSpacing.md.vGap,
        AppCard(
          child: Column(
            children: [
              InfoRow(icon: Iconsax.timer, label: 'Total worked', value: Fmt.minutes(s.totalWorked)),
              InfoRow(icon: Iconsax.chart, label: 'Average per day', value: Fmt.minutes(s.avgWorked)),
              InfoRow(icon: Iconsax.login, label: 'Average punch in', value: Fmt.hhmm(s.avgPunchIn)),
              InfoRow(
                icon: Iconsax.timer_1,
                label: 'Total late time',
                value: Fmt.minutes(s.totalLate),
                color: s.totalLate > 0 ? AppColors.late : null,
              ),
              InfoRow(
                icon: Iconsax.flash_1,
                label: 'Overtime',
                value: Fmt.minutes(s.overtime),
                color: s.overtime > 0 ? AppColors.success : null,
              ),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _dayList() {
    final days = _report!.days
        .where((d) => !const {'upcoming', 'not_joined', 'weekly_off'}.contains(d.status))
        .toList()
        .reversed
        .toList();
    if (days.isEmpty) {
      return [
        AppCard(
          child: Text('No days to show yet', style: AppTextStyles.caption, textAlign: TextAlign.center),
        ),
      ];
    }
    return [
      for (final d in days) ...[
        AppCard(
          onTap: d.status == 'holiday' && d.punchIn == null ? null : () => _editDay(d),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 44,
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: BoxDecoration(
                  color: StatusStyle.of(d.status).color.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: Column(
                  children: [
                    Text(
                      '${d.date.day}',
                      style: AppTextStyles.title.copyWith(
                        fontSize: 16,
                        color: StatusStyle.of(d.status).color,
                        height: 1.1,
                      ),
                    ),
                    Text(
                      d.raw['weekday'] ?? '',
                      style: AppTextStyles.caption.copyWith(fontSize: 10),
                    ),
                  ],
                ),
              ),
              12.hGap,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      d.punchIn != null
                          ? '${Fmt.hhmm(d.punchIn)}  →  ${d.punchOut != null ? Fmt.hhmm(d.punchOut) : 'In office'}'
                          : d.holidayName ?? StatusStyle.of(d.status).label,
                      style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                    Text(
                      [
                        if (d.workedMinutes > 0) 'Worked ${Fmt.minutes(d.workedMinutes)}',
                        if (d.lateMinutes > 0) 'Late ${Fmt.minutes(d.lateMinutes)}',
                        if (d.overtimeMinutes > 0) 'OT ${Fmt.minutes(d.overtimeMinutes)}',
                        if (d.note.isNotEmpty) d.note,
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.caption.copyWith(fontSize: 11),
                    ),
                  ],
                ),
              ),
              StatusPill(d.status),
            ],
          ),
        ),
        AppSpacing.sm.vGap,
      ],
    ];
  }
}

/// Before punch-in: shows how long until the grace period ends, or how
/// late a punch-in right now would be.
class _GraceCountdown extends StatefulWidget {
  const _GraceCountdown({required this.office});
  final OfficeSettings office;

  @override
  State<_GraceCountdown> createState() => _GraceCountdownState();
}

class _GraceCountdownState extends State<_GraceCountdown> {
  late final Timer _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _t.cancel();
    super.dispose();
  }

  DateTime _at(String hms) {
    final p = hms.split(':');
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day, int.parse(p[0]), int.parse(p[1]));
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final start = _at(widget.office.officeStart);
    final grace = _at(widget.office.graceUntil);
    final String text;
    final Color color;
    final IconData icon;
    if (now.isBefore(start)) {
      text = 'Office starts at ${Fmt.time(start)}. Punch in now to be on time.';
      color = AppColors.success;
      icon = Iconsax.tick_circle;
    } else if (!now.isAfter(grace)) {
      final left = grace.difference(now);
      text = 'Grace period ends in ${left.inMinutes}m ${left.inSeconds.remainder(60)}s, after that it counts as late.';
      color = AppColors.warning;
      icon = Iconsax.timer_start;
    } else {
      final late = now.difference(start).inMinutes;
      text = 'Punching in now will be marked LATE by ${Fmt.minutes(late)}.';
      color = AppColors.error;
      icon = Iconsax.danger;
    }
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          AppSpacing.sm.hGap,
          Expanded(child: Text(text, style: AppTextStyles.caption.copyWith(color: color))),
        ],
      ),
    );
  }
}
