import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../core/formatters.dart';
import '../core/periods.dart';
import '../core/ui.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../services/pdf_report_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../widgets/common.dart';
import '../widgets/day_edit_sheet.dart';
import '../widgets/leave_widgets.dart';
import '../widgets/live_duration_text.dart';
import '../widgets/month_calendar.dart';
import '../widgets/period_picker.dart';
import '../widgets/slide_to_confirm.dart';
import 'apply_leave_screen.dart';
import 'employee_form_screen.dart';
import 'pdf_preview_screen.dart';
import '../widgets/pickers.dart';
import '../widgets/refresh_indicator_wrapper.dart';

enum DetailTab { today, history, leaves }

class EmployeeDetailScreen extends StatefulWidget {
  const EmployeeDetailScreen({
    super.key,
    required this.employee,
    this.initialTab = DetailTab.today,
    this.initialPeriod = Period.thisMonth,
    this.initialRange,
  });

  final Employee employee;
  final DetailTab initialTab;
  final Period initialPeriod;
  final DateTimeRange? initialRange;

  @override
  State<EmployeeDetailScreen> createState() => _EmployeeDetailScreenState();
}

class _EmployeeDetailScreenState extends State<EmployeeDetailScreen> {
  final _api = ApiService.instance;
  late Employee _employee = widget.employee;
  late DetailTab _tab = widget.initialTab;

  // today
  Attendance? _today;
  OfficeSettings? _office;
  bool _loadingToday = true;
  bool _punching = false;
  String? _todayError;

  /// Admin-chosen time for the next punch (null = now).
  TimeOfDay? _punchAt;

  // history
  late Period _period = widget.initialPeriod;
  late DateTimeRange _range = widget.initialRange ?? widget.initialPeriod.range!;
  EmployeeRangeReport? _report;
  bool _loadingReport = true;

  // leaves
  int _year = DateTime.now().year;
  List<LeaveBalance> _balances = [];
  List<Leave> _leaves = [];
  bool _loadingLeaves = true;

  @override
  void initState() {
    super.initState();
    _loadToday();
    _loadReport();
    _loadLeaves();
  }

  Future<void> _refreshAll() => Future.wait([_loadToday(), _loadReport(), _loadLeaves()]);

  Future<void> _loadToday() async {
    try {
      final results = await Future.wait([_api.todayAttendance(_employee.id), if (_office == null) _api.settings()]);
      _today = results[0] as Attendance?;
      if (results.length > 1) _office = results[1] as OfficeSettings;
      _todayError = null;
    } on ApiException catch (e) {
      _todayError = e.message;
    }
    if (mounted) setState(() => _loadingToday = false);
  }

  Future<void> _addPastDay() async {
    final yesterday = DateUtils.dateOnly(DateTime.now()).subtract(const Duration(days: 1));
    final d = await context.pickDate(
      title: 'Add attendance for',
      subtitle: _employee.name,
      initial: yesterday,
      first: DateTime(2024),
      last: yesterday,
      confirmLabel: 'Next: set time',
    );
    if (d == null || !mounted) return;
    final changed = await DayEditSheet.openFor(context, _employee, d);
    if (changed && mounted) _loadReport();
  }

  Future<void> _loadReport() async {
    setState(() => _loadingReport = true);
    try {
      _report = await _api.employeeReport(_employee.id, _range);
      _employee = _report!.employee;
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
    if (mounted) setState(() => _loadingReport = false);
  }

  Future<void> _loadLeaves() async {
    setState(() => _loadingLeaves = true);
    try {
      final r = await Future.wait([_api.leaveBalance(_employee.id, _year), _api.leaves(employeeId: _employee.id, year: _year)]);
      _balances = r[0] as List<LeaveBalance>;
      _leaves = r[1] as List<Leave>;
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
    if (mounted) setState(() => _loadingLeaves = false);
  }

  // ───────────────────────────────────────── punching

  bool _isFuture(TimeOfDay t) {
    final n = TimeOfDay.now();
    return t.hour * 60 + t.minute > n.hour * 60 + n.minute;
  }

  Future<void> _choosePunchTime(String title) async {
    final t = await context.pickTime(
      title: title,
      subtitle: 'Today, ${Fmt.shortDay(DateTime.now())}',
      initial: _punchAt ?? TimeOfDay.now(),
      allowNow: true,
      confirmLabel: 'Use this time',
    );
    if (t == null) return;
    if (t.hour < 0) {
      setState(() => _punchAt = null);
      return;
    }
    if (_isFuture(t)) {
      if (mounted) context.showSnack('Punch time cannot be in the future.', isError: true);
      return;
    }
    setState(() => _punchAt = t);
  }

  Future<void> _punchIn() async {
    setState(() => _punching = true);
    try {
      final a = await _api.punchIn(_employee.id, time: _punchAt == null ? null : Fmt.tod24(_punchAt!));
      _today = a;
      _punchAt = null;
      if (!mounted) return;
      context.showSnack(
        a.isLate
            ? '${_employee.name} in at ${Fmt.time(a.punchIn)}  |  late ${Fmt.minutes(a.lateMinutes)}'
            : '${_employee.name} in at ${Fmt.time(a.punchIn)}  |  on time',
      );
      _loadReport();
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
    if (mounted) setState(() => _punching = false);
  }

  Future<void> _punchOut() async {
    setState(() => _punching = true);
    try {
      final a = await _api.punchOut(_employee.id, time: _punchAt == null ? null : Fmt.tod24(_punchAt!));
      _today = a;
      _punchAt = null;
      if (!mounted) return;
      context.showSnack('${_employee.name} out  |  ${Fmt.minutes(a.workedMinutes)} worked');
      _loadReport();
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
    if (mounted) setState(() => _punching = false);
  }

  /// Change today's recorded punch-in / punch-out time.
  Future<void> _editRecorded(bool isIn) async {
    final a = _today!;
    final current = isIn ? a.punchIn : a.punchOut;
    final t = await context.pickTime(
      title: isIn ? 'Edit punch in' : (current == null ? 'Set punch out' : 'Edit punch out'),
      subtitle: current == null ? null : 'Currently ${Fmt.time(current)}',
      initial: current == null ? TimeOfDay.now() : TimeOfDay.fromDateTime(current),
      confirmLabel: 'Save time',
    );
    if (t == null) return;
    if (_isFuture(t)) {
      if (mounted) context.showSnack('Time cannot be in the future.', isError: true);
      return;
    }
    final now = DateTime.now();
    final at = DateTime(now.year, now.month, now.day, t.hour, t.minute);
    final newIn = isIn ? at : a.punchIn!;
    final newOut = isIn ? a.punchOut : at;
    if (newOut != null && !newOut.isAfter(newIn)) {
      if (mounted) context.showSnack('Punch out must be after punch in.', isError: true);
      return;
    }
    setState(() => _punching = true);
    try {
      _today = await _api.setDay(_employee.id, now, status: 'present', punchIn: newIn, punchOut: newOut);
      if (mounted) context.showSnack('${isIn ? 'Punch in' : 'Punch out'} changed to ${Fmt.todLabel(t)}');
      _loadReport();
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
    if (mounted) setState(() => _punching = false);
  }

  Future<void> _markAbsent() async {
    final ok = await context.confirm('Mark absent today?', '${_employee.name} will be marked absent for today.', ok: 'Mark absent');
    if (!ok) return;
    try {
      _today = await _api.setDay(_employee.id, DateTime.now(), status: 'absent');
      if (mounted) context.showSnack('Marked absent');
      _loadReport();
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
    if (mounted) setState(() {});
  }

  Future<void> _clearToday() async {
    final ok = await context.confirm(
      'Clear today?',
      'Removes today\'s punch record for ${_employee.name}.',
      ok: 'Clear',
      destructive: true,
    );
    if (!ok) return;
    try {
      await _api.clearDay(_employee.id, DateTime.now());
      _today = null;
      if (mounted) context.showSnack('Today cleared');
      _loadReport();
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
    if (mounted) setState(() {});
  }

  Future<void> _applyLeave({DateTime? date, bool wfh = false}) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ApplyLeaveScreen(employee: _employee, initialDate: date, wfh: wfh),
      ),
    );
    if (saved == true) _refreshAll();
  }

  Future<void> _editDay(ReportDay day) async {
    if (await DayEditSheet.show(context, _employee, day)) _refreshAll();
  }

  void _openPdf() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PdfPreviewScreen(
          title: 'Employee report',
          fileName: PdfReportService.fileName('Attendance_${_employee.name}', Fmt.range(_range)),
          build: () async => PdfReportService.employee(await _api.employeeReport(_employee.id, _range)),
        ),
      ),
    );
  }

  Future<void> _onMenu(String v) async {
    switch (v) {
      case 'edit':
        final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => EmployeeFormScreen(employee: _employee)));
        if (saved == true) _loadReport();
      case 'deactivate':
        final ok = await context.confirm(
          'Deactivate ${_employee.name}?',
          'Hidden from the attendance list. Past records stay in reports.',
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

  // ───────────────────────────────────────── build

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        actions: [
          if (_tab == DetailTab.history)
            IconButton(tooltip: 'PDF report', onPressed: _openPdf, icon: const Icon(Iconsax.document_download_copy)),
          PopupMenuButton<String>(
            icon: const Icon(Iconsax.more_copy),
            color: AppColors.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
            onSelected: _onMenu,
            itemBuilder: (_) => [
              _menu('edit', Iconsax.edit_copy, 'Edit details'),
              _menu('deactivate', Iconsax.user_remove_copy, 'Deactivate', color: AppColors.error),
            ],
          ),
        ],
      ),
      body: RefreshIndicatorWrapper(
        onRefresh: _refreshAll,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.xxl),
          children: [
            _profile(),
            AppSpacing.md.vGap,
            CupertinoSlidingSegmentedControl<DetailTab>(
              groupValue: _tab,
              thumbColor: AppColors.surface,
              backgroundColor: AppColors.border,
              padding: const EdgeInsets.all(3),
              children: {
                for (final (t, l) in [(DetailTab.today, 'Today'), (DetailTab.history, 'History'), (DetailTab.leaves, 'Leaves')])
                  t: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    child: Text(l, style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700)),
                  ),
              },
              onValueChanged: (t) => setState(() => _tab = t ?? DetailTab.today),
            ),
            AppSpacing.md.vGap,
            ...switch (_tab) {
              DetailTab.today => _todayTab(),
              DetailTab.history => _historyTab(),
              DetailTab.leaves => _leavesTab(),
            },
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

  Widget _profile() {
    final e = _employee;
    return Column(
      children: [
        EmployeeAvatar(e, size: 76),
        12.vGap,
        Text(e.name, style: AppTextStyles.heading, textAlign: TextAlign.center),
        2.vGap,
        Text(
          [if (e.designation.isNotEmpty) e.designation, if (e.department.isNotEmpty) e.department].join('  |  '),
          style: AppTextStyles.caption,
          textAlign: TextAlign.center,
        ),
        8.vGap,
        Wrap(
          spacing: 6,
          alignment: WrapAlignment.center,
          children: [
            Tag(e.empCode, color: AppColors.textSecondary),
            if (e.biometricId.isNotEmpty) Tag('Device ID ${e.biometricId}', color: AppColors.primary),
            if (e.phone.isNotEmpty) Tag(e.phone, color: AppColors.textSecondary),
          ],
        ),
      ],
    );
  }

  // ───────────────────────────────────────── TODAY

  List<Widget> _todayTab() {
    if (_loadingToday) return const [LoadingBlock()];
    if (_todayError != null && _today == null) {
      return [
        EmptyState(
          icon: Iconsax.wifi_square_copy,
          title: 'Could not load today',
          message: _todayError,
          action: OutlinedButton(onPressed: _loadToday, child: const Text('Retry')),
        ),
      ];
    }
    final t = _today;
    return [
      _punchCard(),
      if (t != null && (t.breaks.isNotEmpty || t.fromDevice)) ...[
        const SectionLabel('Breaks'),
        _breaksCard(t),
      ],
      const SectionLabel('Quick actions'),
      GroupedList(
        children: [
          GroupedTile(
            icon: Iconsax.airplane_copy,
            iconColor: AppColors.leave,
            title: 'Add leave',
            subtitle: 'Today or any future dates',
            onTap: () => _applyLeave(date: DateTime.now()),
          ),
          GroupedTile(
            icon: Iconsax.home_wifi_copy,
            iconColor: AppColors.wfh,
            title: 'Give work from home',
            subtitle: 'Counted as present, no punching',
            onTap: () => _applyLeave(date: DateTime.now(), wfh: true),
          ),
          GroupedTile(
            icon: Iconsax.calendar_add_copy,
            iconColor: AppColors.primary,
            title: 'Add past attendance',
            subtitle: 'Enter in / out time for any earlier date',
            onTap: _addPastDay,
          ),
          if (t == null || (t.punchIn == null && t.status != 'absent' && t.leaveCode == null))
            GroupedTile(icon: Iconsax.close_circle_copy, iconColor: AppColors.error, title: 'Mark absent today', onTap: _markAbsent),
          if (t != null && t.leaveCode == null)
            GroupedTile(
              icon: Iconsax.trash_copy,
              title: 'Clear today\'s record',
              subtitle: 'Undo a wrong punch',
              destructive: true,
              onTap: _clearToday,
            ),
        ],
      ),
    ];
  }

  Widget _breaksCard(Attendance t) => AppCard(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (t.fromDevice)
          Padding(
            padding: EdgeInsets.only(bottom: t.breaks.isEmpty ? 0 : 8),
            child: Row(
              children: [
                const Icon(Iconsax.finger_scan_copy, size: 16, color: AppColors.primary),
                8.hGap,
                Expanded(
                  child: Text(
                    'Recorded by the biometric device',
                    style: AppTextStyles.caption.copyWith(color: AppColors.primary, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        if (t.breaks.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('No breaks today', style: AppTextStyles.caption),
          ),
        for (final b in t.breaks)
          InfoRow(
            icon: Iconsax.coffee_copy,
            label: '${Fmt.time(b.start)}  -  ${b.isOpen ? 'now' : Fmt.time(b.end)}',
            value: b.isOpen ? 'On break' : Fmt.minutes(b.minutes),
            color: b.isOpen ? AppColors.warning : null,
          ),
        if (t.breaks.length > 1)
          InfoRow(label: 'Total', value: Fmt.minutes(t.breakMinutes)),
      ],
    ),
  );

  Widget _darkCard({required List<Widget> children}) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(AppRadius.xl)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
  );

  Widget _cardHeader(String status, {String? label}) => Row(
    children: [
      Expanded(
        child: Text(
          'TODAY  |  ${Fmt.shortDay(DateTime.now()).toUpperCase()}',
          style: AppTextStyles.overline.copyWith(color: AppColors.inkMuted),
        ),
      ),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: StatusStyle.of(status).color.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(AppRadius.pill),
        ),
        child: Text(
          label ?? StatusStyle.of(status).label,
          style: AppTextStyles.caption.copyWith(fontSize: 11, fontWeight: FontWeight.w800, color: StatusStyle.of(status).color),
        ),
      ),
    ],
  );

  /// "Punch time: Now / 09:20 AM  [edit]" row shown above the slider.
  Widget _punchTimeChooser(String title) {
    final custom = _punchAt != null;
    return GestureDetector(
      onTap: () => _choosePunchTime(title),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: AppColors.inkRaised,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: custom ? Border.all(color: AppColors.warning.withValues(alpha: 0.6)) : null,
        ),
        child: Row(
          children: [
            Icon(Iconsax.clock_copy, size: 17, color: custom ? AppColors.warning : AppColors.inkMuted),
            10.hGap,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('PUNCH TIME', style: AppTextStyles.overline.copyWith(fontSize: 9, color: AppColors.inkMuted)),
                  Text(
                    custom ? Fmt.todLabel(_punchAt!) : 'Now (live)',
                    style: AppTextStyles.body.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
            if (custom)
              GestureDetector(
                onTap: () => setState(() => _punchAt = null),
                child: Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: Text(
                    'Reset',
                    style: AppTextStyles.caption.copyWith(color: AppColors.inkMuted, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(AppRadius.pill)),
              child: Row(
                children: [
                  const Icon(Iconsax.edit_2_copy, size: 13, color: Colors.white),
                  5.hGap,
                  Text(
                    'Change',
                    style: AppTextStyles.caption.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Recorded time block, tap to edit.
  Widget _recorded(String label, DateTime? time, Color color, bool isIn) => Expanded(
    child: GestureDetector(
      onTap: _punching ? null : () => _editRecorded(isIn),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: AppColors.inkRaised, borderRadius: BorderRadius.circular(AppRadius.md)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                ),
                6.hGap,
                Text(label, style: AppTextStyles.overline.copyWith(fontSize: 9, color: AppColors.inkMuted)),
                const Spacer(),
                const Icon(Iconsax.edit_2_copy, size: 13, color: AppColors.inkMuted),
              ],
            ),
            6.vGap,
            Text(time == null ? '--:--' : Fmt.time(time), style: AppTextStyles.number.copyWith(color: Colors.white, fontSize: 19)),
          ],
        ),
      ),
    ),
  );

  Widget _punchCard() {
    final t = _today;

    // Work from home: present, no punching.
    if (t != null && t.isWfh) {
      return _darkCard(
        children: [
          _cardHeader('wfh', label: 'Work from home'),
          18.vGap,
          const Icon(Iconsax.home_wifi_copy, color: AppColors.wfh, size: 34),
          12.vGap,
          Text('${_employee.name.split(' ').first} is working from home today', style: AppTextStyles.title.copyWith(color: Colors.white)),
          4.vGap,
          Text(
            '${t.note.isNotEmpty ? '${t.note}. ' : ''}Counted as present. To punch in, cancel the work from home from the Leaves tab.',
            style: AppTextStyles.caption.copyWith(color: AppColors.inkMuted),
          ),
        ],
      );
    }

    // Full-day leave: no punching.
    if (t != null && t.isOnFullLeave) {
      return _darkCard(
        children: [
          _cardHeader('leave', label: '${t.leaveCode} leave'),
          18.vGap,
          const Icon(Iconsax.airplane_copy, color: AppColors.leave, size: 34),
          12.vGap,
          Text('${_employee.name.split(' ').first} is on leave today', style: AppTextStyles.title.copyWith(color: Colors.white)),
          4.vGap,
          Text(
            '${t.note.isNotEmpty ? '${t.note}. ' : ''}To punch in, cancel the leave from the Leaves tab.',
            style: AppTextStyles.caption.copyWith(color: AppColors.inkMuted),
          ),
        ],
      );
    }

    // Done for the day.
    if (t != null && t.isPunchedOut) {
      return _darkCard(
        children: [
          _cardHeader(t.status),
          16.vGap,
          Row(
            children: [
              _recorded('PUNCH IN', t.punchIn, t.isLate ? AppColors.late : AppColors.success, true),
              8.hGap,
              _recorded('PUNCH OUT', t.punchOut, AppColors.error, false),
            ],
          ),
          16.vGap,
          Text('WORKED', style: AppTextStyles.overline.copyWith(color: AppColors.inkMuted)),
          Text(Fmt.minutes(t.workedMinutes), style: AppTextStyles.largeTitle.copyWith(color: Colors.white, fontSize: 36)),
          if (t.breakMinutes > 0)
            Text(
              'after ${Fmt.minutes(t.breakMinutes)} of breaks',
              style: AppTextStyles.caption.copyWith(color: AppColors.inkMuted),
            ),
          12.vGap,
          Row(
            children: [
              _darkStat('Late by', t.isLate ? Fmt.minutes(t.lateMinutes) : '-', AppColors.late),
              _darkStat('Overtime', Fmt.minutes(t.overtimeMinutes), AppColors.mint),
              _darkStat('Left early', Fmt.minutes(t.earlyLeaveMinutes), AppColors.error),
            ],
          ),
          12.vGap,
          Text('Tap a time above to correct it.', style: AppTextStyles.caption.copyWith(color: AppColors.inkMuted, fontSize: 11)),
        ],
      );
    }

    // In office.
    if (t != null && t.isInOffice) {
      return _darkCard(
        children: [
          _cardHeader(
            t.isOnBreak ? 'on_break' : (t.isLate ? 'late' : 'in_office'),
            label: t.isOnBreak ? 'On break' : (t.isLate ? 'Late ${Fmt.minutes(t.lateMinutes)}' : 'In office'),
          ),
          16.vGap,
          Text('TIME IN OFFICE', style: AppTextStyles.overline.copyWith(color: AppColors.inkMuted)),
          4.vGap,
          LiveDurationText(
            since: t.punchIn!,
            style: AppTextStyles.number.copyWith(color: Colors.white, fontSize: 42, fontWeight: FontWeight.w800, letterSpacing: -1),
          ),
          if (_office != null)
            Text(
              'Office ends ${Fmt.hhmm(_office!.short(_office!.officeEnd))}',
              style: AppTextStyles.caption.copyWith(color: AppColors.inkMuted),
            ),
          16.vGap,
          Row(
            children: [
              _recorded('PUNCH IN', t.punchIn, t.isLate ? AppColors.late : AppColors.success, true),
              8.hGap,
              _recorded('PUNCH OUT', null, AppColors.error, false),
            ],
          ),
          12.vGap,
          _punchTimeChooser('Punch out time'),
          12.vGap,
          SlideToConfirm(
            label: _punchAt == null ? 'Slide to punch out' : 'Punch out at ${Fmt.todLabel(_punchAt!)}',
            color: AppColors.error,
            icon: Iconsax.logout_copy,
            isLoading: _punching,
            onConfirm: _punchOut,
          ),
        ],
      );
    }

    // Not punched in yet (or marked absent).
    final absent = t != null && t.status == 'absent';
    return _darkCard(
      children: [
        _cardHeader(absent ? 'absent' : 'not_marked'),
        16.vGap,
        Text(absent ? 'Marked absent' : 'Not punched in', style: AppTextStyles.heading.copyWith(color: Colors.white)),
        4.vGap,
        if (t?.leaveCode != null)
          Text('${t!.leaveCode} half-day leave today.', style: AppTextStyles.caption.copyWith(color: AppColors.leave)),
        if (absent) Text('If they arrived, punch them in below.', style: AppTextStyles.caption.copyWith(color: AppColors.inkMuted)),
        if (_office != null) ...[12.vGap, _LateHint(office: _office!, at: _punchAt)],
        12.vGap,
        _punchTimeChooser('Punch in time'),
        12.vGap,
        SlideToConfirm(
          label: _punchAt == null ? 'Slide to punch in' : 'Punch in at ${Fmt.todLabel(_punchAt!)}',
          color: AppColors.primary,
          icon: Iconsax.login_copy,
          isLoading: _punching,
          onConfirm: _punchIn,
        ),
      ],
    );
  }

  Widget _darkStat(String label, String value, Color color) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: AppTextStyles.body.copyWith(color: color, fontWeight: FontWeight.w800),
        ),
        Text(label, style: AppTextStyles.caption.copyWith(color: AppColors.inkMuted, fontSize: 11)),
      ],
    ),
  );

  // ───────────────────────────────────────── HISTORY

  List<Widget> _historyTab() {
    final r = _report;
    final s = r?.summary;
    return [
      PeriodPicker(
        period: _period,
        range: _range,
        onChanged: (p, range) {
          setState(() {
            _period = p;
            _range = range;
          });
          _loadReport();
        },
      ),
      12.vGap,
      if (_loadingReport && r == null)
        const LoadingBlock()
      else if (r != null)
        AnimatedOpacity(
          opacity: _loadingReport ? 0.45 : 1,
          duration: const Duration(milliseconds: 180),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (s != null) ...[
                GridView.count(
                  padding: EdgeInsets.zero,
                  crossAxisCount: 3,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 1.25,
                  children: [
                    MetricTile(value: '${s.present}', label: 'Present', color: AppColors.success),
                    MetricTile(value: '${s.late}', label: 'Late', color: AppColors.late),
                    MetricTile(value: '${s.absent}', label: 'Absent', color: AppColors.absent),
                    MetricTile(value: Fmt.days(s.leaveDays), label: 'Leave days', color: AppColors.leave),
                    MetricTile(value: '${s.halfDay}', label: 'Half day', color: AppColors.halfDay),
                    MetricTile(value: '${s.attendancePercent.toStringAsFixed(0)}%', label: 'Attendance', color: AppColors.primary),
                  ],
                ),
                12.vGap,
                AppCard(
                  child: Column(
                    children: [
                      if (s.wfh > 0)
                        InfoRow(icon: Iconsax.home_wifi_copy, label: 'Work from home', value: '${s.wfh} day${s.wfh == 1 ? '' : 's'} (in present)'),
                      InfoRow(icon: Iconsax.timer_copy, label: 'Total worked', value: Fmt.minutes(s.totalWorked)),
                      InfoRow(icon: Iconsax.chart_copy, label: 'Average per day', value: Fmt.minutes(s.avgWorked)),
                      InfoRow(icon: Iconsax.login_copy, label: 'Average punch in', value: Fmt.hhmm(s.avgPunchIn)),
                      InfoRow(
                        icon: Iconsax.timer_1_copy,
                        label: 'Total late',
                        value: Fmt.minutes(s.totalLate),
                        color: s.totalLate > 0 ? AppColors.late : null,
                      ),
                      InfoRow(
                        icon: Iconsax.flash_1_copy,
                        label: 'Overtime',
                        value: Fmt.minutes(s.overtime),
                        color: s.overtime > 0 ? AppColors.success : null,
                      ),
                      InfoRow(icon: Iconsax.gift_copy, label: 'Holidays / week offs', value: '${s.holiday} / ${s.weeklyOff}'),
                    ],
                  ),
                ),
              ],
              12.vGap,
              AppCard(
                onTap: _openPdf,
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(color: AppColors.error.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
                      child: const Icon(Iconsax.document_text_copy, color: AppColors.error, size: 20),
                    ),
                    12.hGap,
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('PDF report', style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700)),
                          Text('${Fmt.range(_range)}  |  day by day', style: AppTextStyles.caption.copyWith(fontSize: 11)),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right_rounded, color: AppColors.weeklyOff),
                  ],
                ),
              ),
              if (r.days.length <= 62) ...[const SectionLabel('Calendar'), MonthCalendar(days: r.days, onDayTap: _editDay)],
              const SectionLabel('Day by day'),
              ..._dayList(r.days),
            ],
          ),
        ),
    ];
  }

  List<Widget> _dayList(List<ReportDay> all) {
    final days = all.where((d) => !const {'upcoming', 'not_joined', 'weekly_off'}.contains(d.status)).toList().reversed.toList();
    if (days.isEmpty) {
      return [const AppCard(child: Center(child: Text('Nothing to show for this period')))];
    }
    return [
      GroupedList(
        indent: 70,
        children: [
          for (final d in days)
            InkWell(
              onTap: d.status == 'holiday' && d.punchIn == null ? null : () => _editDay(d),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                child: Row(
                  children: [
                    SizedBox(
                      width: 42,
                      child: Column(
                        children: [
                          Text('${d.date.day}', style: AppTextStyles.title.copyWith(height: 1.1)),
                          Text(d.weekday.toUpperCase(), style: AppTextStyles.overline.copyWith(fontSize: 9)),
                        ],
                      ),
                    ),
                    14.hGap,
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            d.punchIn != null
                                ? '${Fmt.hhmm(d.punchIn)}  -  ${d.punchOut != null ? Fmt.hhmm(d.punchOut) : 'in office'}'
                                : d.holidayName ??
                                    (d.status == 'wfh'
                                        ? 'Work from home'
                                        : (d.leaveCode != null ? '${d.leaveCode} leave' : StatusStyle.of(d.status).label)),
                            style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700, fontSize: 13),
                          ),
                          Text(
                            [
                              if (d.workedMinutes > 0) Fmt.minutes(d.workedMinutes),
                              if (d.breakMinutes > 0) 'break ${Fmt.minutes(d.breakMinutes)}',
                              if (d.lateMinutes > 0) 'late ${Fmt.minutes(d.lateMinutes)}',
                              if (d.overtimeMinutes > 0) 'OT ${Fmt.minutes(d.overtimeMinutes)}',
                              if (d.note.isNotEmpty) d.note,
                            ].join('  |  '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.caption.copyWith(fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    StatusPill(d.status, dense: true),
                  ],
                ),
              ),
            ),
        ],
      ),
    ];
  }

  // ───────────────────────────────────────── LEAVES

  List<Widget> _leavesTab() {
    return [
      Row(
        children: [
          IconButton(
            onPressed: () {
              setState(() => _year--);
              _loadLeaves();
            },
            icon: const Icon(Iconsax.arrow_left_2_copy, size: 18),
          ),
          Expanded(
            child: Text('$_year balance', textAlign: TextAlign.center, style: AppTextStyles.title),
          ),
          IconButton(
            onPressed: () {
              setState(() => _year++);
              _loadLeaves();
            },
            icon: const Icon(Iconsax.arrow_right_3_copy, size: 18),
          ),
        ],
      ),
      8.vGap,
      if (_loadingLeaves && _balances.isEmpty)
        const LoadingBlock(height: 120)
      else
        SizedBox(
          height: 118,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _balances.length,
            separatorBuilder: (_, _) => 8.hGap,
            itemBuilder: (_, i) => LeaveBalanceCard(balance: _balances[i]),
          ),
        ),
      12.vGap,
      Row(
        children: [
          Expanded(
            child: ElevatedButton.icon(onPressed: () => _applyLeave(), icon: const Icon(Iconsax.add_copy, size: 20), label: const Text('Add leave')),
          ),
          8.hGap,
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => _applyLeave(wfh: true),
              icon: const Icon(Iconsax.home_wifi_copy, size: 20),
              label: const Text('Work from home'),
            ),
          ),
        ],
      ),
      SectionLabel('Leaves in $_year'),
      if (!_loadingLeaves && _leaves.isEmpty)
        const AppCard(
          child: EmptyState(icon: Iconsax.airplane_copy, title: 'No leaves this year'),
        )
      else
        GroupedList(
          indent: 74,
          children: [
            for (final l in _leaves)
              LeaveRow(
                leave: l,
                showEmployee: false,
                onTap: () async {
                  if (await showLeaveDetail(context, l)) _refreshAll();
                },
              ),
          ],
        ),
    ];
  }
}

/// Before punch-in: how the punch will count (on time / grace left / late by).
class _LateHint extends StatefulWidget {
  const _LateHint({required this.office, this.at});
  final OfficeSettings office;
  final TimeOfDay? at;

  @override
  State<_LateHint> createState() => _LateHintState();
}

class _LateHintState extends State<_LateHint> {
  late final Timer _t = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));

  @override
  void dispose() {
    _t.cancel();
    super.dispose();
  }

  int _mins(String hms) {
    final p = hms.split(':');
    return int.parse(p[0]) * 60 + int.parse(p[1]);
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final at = widget.at;
    final m = at == null ? now.hour * 60 + now.minute : at.hour * 60 + at.minute;
    final start = _mins(widget.office.officeStart);
    final grace = _mins(widget.office.graceUntil);
    final graceEnd = DateTime(now.year, now.month, now.day, grace ~/ 60, grace % 60);
    // Server: late when punch time is after grace (HH:MM:00).
    final onTime = at == null ? !now.isAfter(graceEnd) : m <= grace;
    final String text;
    final Color color;
    if (onTime) {
      color = AppColors.mint;
      if (at == null && m >= start) {
        final left = graceEnd.difference(now);
        text = 'On time  |  grace ends in ${left.inMinutes}m ${left.inSeconds.remainder(60)}s';
      } else {
        text = 'Will be marked ON TIME';
      }
    } else {
      color = AppColors.warning;
      text = 'Will be marked LATE by ${Fmt.minutes(m - start)}';
    }
    return Row(
      children: [
        Icon(onTime ? Iconsax.tick_circle_copy : Iconsax.danger_copy, size: 15, color: color),
        8.hGap,
        Expanded(
          child: Text(
            text,
            style: AppTextStyles.caption.copyWith(color: color, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}
