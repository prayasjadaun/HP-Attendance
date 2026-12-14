import 'package:flutter/cupertino.dart';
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
import '../widgets/app_dialog.dart';
import '../widgets/common.dart';
import '../widgets/pickers.dart';

/// Mark attendance for any past date (or today) in one go: pick the date,
/// select one or many employees, set the in / out time and save.
/// Pops `true` when something was saved.
class MarkAttendanceScreen extends StatefulWidget {
  const MarkAttendanceScreen({super.key, this.initialDate});
  final DateTime? initialDate;

  @override
  State<MarkAttendanceScreen> createState() => _MarkAttendanceScreenState();
}

class _MarkAttendanceScreenState extends State<MarkAttendanceScreen> {
  final _api = ApiService.instance;
  final _note = TextEditingController();

  late DateTime _date = _defaultDate();
  Dashboard? _day;
  String? _error;
  bool _loading = true;
  bool _saving = false;

  String _mode = 'present';
  TimeOfDay _in = const TimeOfDay(hour: 9, minute: 0);
  TimeOfDay? _out = const TimeOfDay(hour: 18, minute: 0);
  final Set<int> _sel = {};
  String _q = '';

  DateTime _defaultDate() {
    final today = DateUtils.dateOnly(DateTime.now());
    final d = widget.initialDate == null
        ? null
        : DateUtils.dateOnly(widget.initialDate!);
    if (d != null && d.isBefore(today)) return d;
    return today.subtract(const Duration(days: 1));
  }

  bool get _isToday => DateUtils.isSameDay(_date, DateTime.now());

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await _api.dashboard(_date);
      _day = d;
      // Drop selections that cannot be edited on the new date.
      final ok = {
        for (final i in d.items)
          if (_editable(i)) i.employee.id,
      };
      _sel.removeWhere((id) => !ok.contains(id));
    } on ApiException catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() => _loading = false);
  }

  static TimeOfDay? _parse(String? v) {
    if (v == null || !v.contains(':')) return null;
    final p = v.split(':');
    return TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1]));
  }

  bool _editable(DashboardItem it) => !(it.attendance?.isOnFullLeave ?? false);

  DateTime _at(TimeOfDay t) =>
      DateTime(_date.year, _date.month, _date.day, t.hour, t.minute);

  Future<void> _pickDate() async {
    final d = await context.pickDate(
      title: 'Mark attendance for',
      initial: _date,
      first: DateTime(2024),
      last: DateTime.now(),
      confirmLabel: 'Use this date',
    );
    if (d == null || DateUtils.isSameDay(d, _date)) return;
    setState(() => _date = DateUtils.dateOnly(d));
    _load();
  }

  Future<void> _pickTime(bool isIn) async {
    final t = await context.pickTime(
      title: isIn ? 'Punch in time' : 'Punch out time',
      subtitle: Fmt.day(_date),
      initial: isIn ? _in : (_out ?? const TimeOfDay(hour: 18, minute: 0)),
    );
    if (t == null) return;
    setState(() => isIn ? _in = t : _out = t);
  }

  String? _validate() {
    if (_sel.isEmpty) return 'Select at least one employee.';
    if (_mode != 'present') return null;
    final now = DateTime.now();
    if (_at(_in).isAfter(now) || (_out != null && _at(_out!).isAfter(now)))
      return 'Times cannot be in the future.';
    if (_out != null && !_at(_out!).isAfter(_at(_in)))
      return 'Punch out must be after punch in.';
    return null;
  }

  Future<void> _save() async {
    final problem = _validate();
    if (problem != null) {
      context.showSnack(problem, isError: true);
      return;
    }
    final items = _day!.items
        .where((i) => _sel.contains(i.employee.id))
        .toList();
    final overwrite = items.where((i) => i.attendance != null).length;
    if (overwrite > 0) {
      final ok = await context.confirm(
        'Replace $overwrite record${overwrite == 1 ? '' : 's'}?',
        '$overwrite selected employee${overwrite == 1 ? ' already has' : 's already have'} attendance on ${Fmt.day(_date)}. It will be replaced.',
        ok: 'Replace',
        icon: Iconsax.refresh_copy,
      );
      if (!ok || !mounted) return;
    }

    setState(() => _saving = true);
    final failed = <String, String>{};
    var done = 0;
    for (final it in items) {
      try {
        await _api.setDay(
          it.employee.id,
          _date,
          status: _mode,
          punchIn: _mode == 'present' ? _at(_in) : null,
          punchOut: _mode == 'present' && _out != null ? _at(_out!) : null,
          note: _note.text.trim(),
        );
        done++;
      } on ApiException catch (e) {
        failed[it.employee.name] = e.message;
      }
    }
    if (!mounted) return;
    setState(() => _saving = false);

    if (done == 0) {
      context.showSnack(failed.values.first, isError: true);
      return;
    }
    AppHaptics.success();
    if (failed.isNotEmpty) {
      await showAppDialog<void>(
        context,
        dialog: AppDialog<void>(
          title: 'Saved for $done of ${items.length}',
          message: failed.entries.map((e) => '${e.key}: ${e.value}').join('\n'),
          icon: Iconsax.warning_2_copy,
          tone: DialogTone.warning,
          actions: const [DialogAction(label: 'Done', primary: true)],
        ),
      );
    } else {
      context.showSnack(
        'Attendance saved for $done employee${done == 1 ? '' : 's'}',
      );
    }
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final d = _day;
    final q = _q.toLowerCase();
    final items = d == null
        ? <DashboardItem>[]
        : d.items
              .where(
                (i) =>
                    i.employee.name.toLowerCase().contains(q) ||
                    i.employee.empCode.toLowerCase().contains(q),
              )
              .toList();
    final editable = items.where(_editable).toList();
    final allSel =
        editable.isNotEmpty &&
        editable.every((i) => _sel.contains(i.employee.id));

    return Scaffold(
      appBar: AppBar(title: const Text('Mark attendance')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.sm,
          AppSpacing.md,
          140,
        ),
        children: [
          // ── Date
          const SectionLabel('Date'),
          AppCard(
            onTap: _pickDate,
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: AppColors.ink,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        DateFormat('MMM').format(_date).toUpperCase(),
                        style: AppTextStyles.overline.copyWith(
                          fontSize: 9,
                          color: AppColors.inkMuted,
                        ),
                      ),
                      Text(
                        '${_date.day}',
                        style: AppTextStyles.heading.copyWith(
                          fontSize: 18,
                          color: Colors.white,
                          height: 1.1,
                        ),
                      ),
                    ],
                  ),
                ),
                14.hGap,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        DateFormat('EEEE, dd MMM yyyy').format(_date),
                        style: AppTextStyles.body.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        d?.holiday != null
                            ? 'Holiday: ${d!.holiday}'
                            : (d?.isWeeklyOff ?? false)
                            ? 'Weekly off'
                            : (_isToday ? 'Today' : 'Working day'),
                        style: AppTextStyles.caption.copyWith(
                          color: d?.holiday != null || (d?.isWeeklyOff ?? false)
                              ? AppColors.holiday
                              : null,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  'Change',
                  style: AppTextStyles.caption.copyWith(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),

          // ── Status + time
          const SectionLabel('Mark as'),
          CupertinoSlidingSegmentedControl<String>(
            groupValue: _mode,
            thumbColor: AppColors.surface,
            backgroundColor: AppColors.border,
            padding: const EdgeInsets.all(3),
            children: {
              'present': Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Text(
                  'Present',
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              'absent': Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Text(
                  'Absent',
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            },
            onValueChanged: (v) => setState(() => _mode = v ?? 'present'),
          ),
          if (_mode == 'present') ...[
            12.vGap,
            Row(
              children: [
                Expanded(
                  child: _timeBox(
                    'Punch in',
                    _in,
                    () => _pickTime(true),
                    AppColors.success,
                  ),
                ),
                8.hGap,
                Expanded(
                  child: _timeBox(
                    'Punch out',
                    _out,
                    () => _pickTime(false),
                    AppColors.error,
                    onClear: _out == null
                        ? null
                        : () => setState(() => _out = null),
                  ),
                ),
              ],
            ),
            if (d != null) ...[8.vGap, _hint(d)],
          ],
          12.vGap,
          TextField(
            controller: _note,
            maxLength: 120,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              hintText: 'Note (optional), e.g. Entered from register',
              counterText: '',
            ),
          ),

          // ── Employees
          Row(
            children: [
              Expanded(
                child: SectionLabel('Employees  |  ${_sel.length} selected'),
              ),
              if (editable.isNotEmpty)
                TextButton(
                  onPressed: () => setState(() {
                    final ids = editable.map((i) => i.employee.id);
                    allSel ? _sel.removeAll(ids) : _sel.addAll(ids);
                  }),
                  child: Text(allSel ? 'Clear all' : 'Select all'),
                ),
            ],
          ),
          TextField(
            onChanged: (v) => setState(() => _q = v),
            decoration: const InputDecoration(
              hintText: 'Search employee',
              prefixIcon: Icon(Iconsax.search_normal_1_copy, size: 19),
            ),
          ),
          12.vGap,
          if (_loading && d == null)
            const LoadingBlock(height: 220)
          else if (_error != null)
            EmptyState(
              icon: Iconsax.wifi_square_copy,
              title: 'Could not load',
              message: _error,
              action: OutlinedButton(
                onPressed: _load,
                child: const Text('Retry'),
              ),
            )
          else
            AnimatedOpacity(
              duration: const Duration(milliseconds: 150),
              opacity: _loading ? 0.5 : 1,
              child: GroupedList(children: [for (final it in items) _row(it)]),
            ),
        ],
      ),
      bottomSheet: Container(
        decoration: BoxDecoration(
          color: AppColors.background,

          border: Border(top: BorderSide(color: AppColors.border, width: 1.2)),
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(AppRadius.xl),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 4,
              offset: const Offset(0, -2),
            ),
          ],
        ),
        padding: EdgeInsets.fromLTRB(
          AppSpacing.md,
          8,
          AppSpacing.md,
          MediaQuery.paddingOf(context).bottom + 12,
        ),
        child: ElevatedButton(
          onPressed: _saving || _loading || _sel.isEmpty ? null : _save,
          child: _saving
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(
                  _sel.isEmpty
                      ? 'Select employees'
                      : '${_mode == 'present' ? 'Save attendance' : 'Mark absent'} for ${_sel.length}',
                ),
        ),
      ),
    );
  }

  Widget _timeBox(
    String label,
    TimeOfDay? t,
    VoidCallback onTap,
    Color color, {
    VoidCallback? onClear,
  }) => AppCard(
    onTap: onTap,
    padding: const EdgeInsets.all(12),
    child: Row(
      children: [
        Icon(Iconsax.clock_copy, size: 18, color: color),
        10.hGap,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label.toUpperCase(),
                style: AppTextStyles.overline.copyWith(fontSize: 9.5),
              ),
              Text(
                t == null ? 'Not set' : t.format(context),
                style: AppTextStyles.number.copyWith(
                  fontSize: 17,
                  color: t == null ? AppColors.textSecondary : null,
                ),
              ),
            ],
          ),
        ),
        if (onClear != null)
          GestureDetector(
            onTap: onClear,
            child: const Icon(
              Iconsax.close_circle_copy,
              size: 18,
              color: AppColors.weeklyOff,
            ),
          ),
      ],
    ),
  );

  /// Late / on-time hint for the chosen punch in.
  Widget _hint(Dashboard d) {
    final grace = _parse(d.office.graceUntil);
    final start = _parse(d.office.officeStart);
    if (grace == null || start == null) return const SizedBox.shrink();
    final inMin = _in.hour * 60 + _in.minute;
    final late = inMin > grace.hour * 60 + grace.minute;
    final lateBy = inMin - (start.hour * 60 + start.minute);
    final color = late ? AppColors.late : AppColors.success;
    final worked = _out == null
        ? null
        : (_out!.hour * 60 + _out!.minute) - inMin;
    final text = [
      late ? 'Late by ${Fmt.minutes(lateBy)}' : 'On time',
      if (worked != null && worked > 0) 'Worked ${Fmt.minutes(worked)}',
      if (_out == null) 'No punch out',
    ].join('  |  ');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: [
          Icon(
            late ? Iconsax.timer_1_copy : Iconsax.tick_circle_copy,
            size: 17,
            color: color,
          ),
          10.hGap,
          Expanded(
            child: Text(
              text,
              style: AppTextStyles.caption.copyWith(
                color: color,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(DashboardItem it) {
    final e = it.employee;
    final a = it.attendance;
    final canEdit = _editable(it);
    final on = _sel.contains(e.id);
    final String current;
    if (a == null) {
      current = 'No record';
    } else if (a.isOnFullLeave) {
      current = 'On ${a.leaveCode ?? ''} leave  |  cannot change';
    } else if (a.punchIn != null) {
      current =
          '${StatusStyle.of(a.status).label}  |  ${Fmt.time(a.punchIn)} - ${Fmt.time(a.punchOut)}';
    } else {
      current = StatusStyle.of(a.status).label;
    }
    return InkWell(
      onTap: canEdit
          ? () {
              AppHaptics.selection();
              setState(() => on ? _sel.remove(e.id) : _sel.add(e.id));
            }
          : null,
      child: Opacity(
        opacity: canEdit ? 1 : 0.45,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              EmployeeAvatar(e, size: 38),
              12.hGap,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      e.name,
                      style: AppTextStyles.body.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      current,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 11,
                        color: a == null
                            ? null
                            : StatusStyle.of(a.status).color,
                      ),
                    ),
                  ],
                ),
              ),
              AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: on ? AppColors.primary : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: on ? AppColors.primary : AppColors.border,
                    width: 1.6,
                  ),
                ),
                child: on
                    ? const Icon(
                        Icons.check_rounded,
                        size: 16,
                        color: Colors.white,
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
