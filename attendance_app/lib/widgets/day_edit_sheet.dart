import 'package:flutter/cupertino.dart';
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
import 'common.dart';
import 'pickers.dart';

/// Correct any past day / today: present with times, absent, or clear.
/// Full-day leaves are read-only here (cancel them from Leaves).
/// Returns true when something changed.
class DayEditSheet extends StatefulWidget {
  const DayEditSheet({super.key, required this.employee, required this.day, this.officeEnd});
  final Employee employee;
  final ReportDay day;

  /// "HH:MM" used as the default punch-out for a past day with no record.
  final String? officeEnd;

  /// Loads [date]'s record for [employee] and opens the editor. Works for
  /// any past date (add a missed day's times) or today.
  static Future<bool> openFor(BuildContext context, Employee employee, DateTime date) async {
    final d = DateUtils.dateOnly(date);
    ReportDay? day;
    String? officeEnd;
    try {
      final r = await ApiService.instance.employeeReport(employee.id, DateTimeRange(start: d, end: d));
      officeEnd = r.office['office_end'];
      for (final x in r.days) {
        if (DateUtils.isSameDay(x.date, d)) day = x;
      }
    } on ApiException catch (e) {
      if (context.mounted) context.showSnack(e.message, isError: true);
      return false;
    }
    if (!context.mounted) return false;
    day ??= ReportDay({'date': Fmt.apiDate(d), 'status': 'not_marked'});
    return show(context, employee, day, officeEnd: officeEnd);
  }

  static Future<bool> show(BuildContext context, Employee employee, ReportDay day, {String? officeEnd}) async {
    final res = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl))),
      builder: (_) => DayEditSheet(employee: employee, day: day, officeEnd: officeEnd),
    );
    return res ?? false;
  }

  @override
  State<DayEditSheet> createState() => _DayEditSheetState();
}

class _DayEditSheetState extends State<DayEditSheet> {
  late String _mode = widget.day.status == 'absent' ? 'absent' : 'present';
  late TimeOfDay? _in = _parse(widget.day.punchIn) ?? const TimeOfDay(hour: 9, minute: 0);
  late TimeOfDay? _out = _parse(widget.day.punchOut) ??
      // A past day being filled in from scratch: assume a full day.
      (widget.day.punchIn == null && DateUtils.dateOnly(widget.day.date).isBefore(DateUtils.dateOnly(DateTime.now()))
          ? (_parse(widget.officeEnd) ?? const TimeOfDay(hour: 18, minute: 0))
          : null);
  late final _note = TextEditingController(text: widget.day.note);
  bool _saving = false;

  // Leave mode
  List<LeaveType> _types = [];
  int? _typeId;
  bool _halfDay = false;
  bool _loadingTypes = false;

  Future<void> _loadTypes() async {
    if (_types.isNotEmpty || _loadingTypes) return;
    setState(() => _loadingTypes = true);
    try {
      _types = (await ApiService.instance.leaveTypes()).where((t) => t.isActive).toList();
      _typeId ??= _types.isEmpty ? null : _types.first.id;
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
    if (mounted) setState(() => _loadingTypes = false);
  }

  Future<void> _saveLeave() async {
    if (_typeId == null) {
      context.showSnack('Choose a leave type.', isError: true);
      return;
    }
    setState(() => _saving = true);
    final d = widget.day.date;
    try {
      // A full-day leave replaces any punches recorded that day.
      if (!_halfDay && widget.day.punchIn != null) {
        await ApiService.instance.clearDay(widget.employee.id, d);
      }
      await ApiService.instance.applyLeave(widget.employee.id, _typeId!, d, d, _halfDay, _note.text.trim());
      if (!mounted) return;
      context.showSnack('Leave added');
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      context.showSnack(e.message, isError: true);
      setState(() => _saving = false);
    }
  }

  bool get _isFullLeave => widget.day.status == 'leave' || _isWfh;
  bool get _isWfh => widget.day.status == 'wfh';
  bool get _isFuture => DateUtils.dateOnly(widget.day.date).isAfter(DateUtils.dateOnly(DateTime.now()));

  static TimeOfDay? _parse(String? v) {
    if (v == null) return null;
    final p = v.split(':');
    return TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1]));
  }

  DateTime _at(TimeOfDay t) {
    final d = widget.day.date;
    return DateTime(d.year, d.month, d.day, t.hour, t.minute);
  }

  Future<void> _pick(bool isIn) async {
    final t = await context.pickTime(
      title: isIn ? 'Punch in time' : 'Punch out time',
      subtitle: Fmt.day(widget.day.date),
      initial: (isIn ? _in : _out) ?? const TimeOfDay(hour: 18, minute: 0),
    );
    if (t != null) setState(() => isIn ? _in = t : _out = t);
  }

  Future<void> _save() async {
    if (_mode == 'leave') return _saveLeave();
    if (_mode == 'present') {
      final now = DateTime.now();
      if (_at(_in!).isAfter(now) || (_out != null && _at(_out!).isAfter(now))) {
        context.showSnack('Times cannot be in the future.', isError: true);
        return;
      }
      if (_out != null && !_at(_out!).isAfter(_at(_in!))) {
        context.showSnack('Punch out must be after punch in.', isError: true);
        return;
      }
    }
    setState(() => _saving = true);
    try {
      await ApiService.instance.setDay(
        widget.employee.id,
        widget.day.date,
        status: _mode,
        punchIn: _mode == 'present' ? _at(_in!) : null,
        punchOut: _mode == 'present' && _out != null ? _at(_out!) : null,
        note: _note.text.trim(),
      );
      if (!mounted) return;
      context.showSnack('Attendance updated');
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      context.showSnack(e.message, isError: true);
      setState(() => _saving = false);
    }
  }

  Future<void> _clear() async {
    final ok = await context.confirm('Clear this day?', 'Removes the record for ${Fmt.day(widget.day.date)}.', ok: 'Clear', destructive: true);
    if (!ok) return;
    try {
      await ApiService.instance.clearDay(widget.employee.id, widget.day.date);
      if (!mounted) return;
      context.showSnack('Record cleared');
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.day;
    final hasRecord = const {'on_time', 'late', 'half_day', 'absent'}.contains(d.status);
    return Padding(
      padding: EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, MediaQuery.of(context).viewInsets.bottom + AppSpacing.md),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetGrabber(),
            AppSpacing.md.vGap,
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(Fmt.day(d.date), style: AppTextStyles.heading.copyWith(fontSize: 20)),
                      Text(widget.employee.name, style: AppTextStyles.caption),
                    ],
                  ),
                ),
                StatusPill(d.status),
              ],
            ),
            if (d.holidayName != null) ...[
              8.vGap,
              Text('Holiday: ${d.holidayName}', style: AppTextStyles.caption.copyWith(color: AppColors.holiday, fontWeight: FontWeight.w600)),
            ],
            AppSpacing.md.vGap,
            if (_isFullLeave || _isFuture)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: (_isWfh ? AppColors.wfh : AppColors.leave).withValues(alpha: 0.10), borderRadius: BorderRadius.circular(AppRadius.md)),
                child: Row(
                  children: [
                    Icon(_isWfh ? Iconsax.home_wifi_copy : Iconsax.airplane_copy, color: _isWfh ? AppColors.wfh : AppColors.leave, size: 20),
                    12.hGap,
                    Expanded(
                      child: Text(
                        _isWfh
                            ? 'Work from home${d.note.isNotEmpty ? ' - ${d.note}' : ''}.\nTo change this day, cancel the work from home from the Leaves tab.'
                            : _isFullLeave
                            ? '${d.leaveCode ?? 'Leave'}${d.note.isNotEmpty ? ' - ${d.note}' : ''}.\nTo change this day, cancel the leave from the Leaves tab.'
                            : 'Future days can only be set through a leave or work from home.',
                        style: AppTextStyles.caption.copyWith(color: _isWfh ? AppColors.wfh : AppColors.leave, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              )
            else ...[
              CupertinoSlidingSegmentedControl<String>(
                groupValue: _mode,
                thumbColor: AppColors.surface,
                backgroundColor: AppColors.background,
                padding: const EdgeInsets.all(3),
                children: {
                  'present': Padding(padding: const EdgeInsets.symmetric(vertical: 9), child: Text('Present', style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700))),
                  'absent': Padding(padding: const EdgeInsets.symmetric(vertical: 9), child: Text('Absent', style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700))),
                  'leave': Padding(padding: const EdgeInsets.symmetric(vertical: 9), child: Text('Leave', style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700))),
                },
                onValueChanged: (v) {
                  setState(() => _mode = v ?? 'present');
                  if (_mode == 'leave') _loadTypes();
                },
              ),
              if (_mode == 'leave') ...[
                12.vGap,
                if (_loadingTypes && _types.isEmpty)
                  const LoadingBlock(height: 44)
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final t in _types)
                        GestureDetector(
                          onTap: () => setState(() => _typeId = t.id),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                            decoration: BoxDecoration(
                              color: _typeId == t.id ? AppColors.ink : AppColors.surface,
                              borderRadius: BorderRadius.circular(AppRadius.pill),
                              border: Border.all(color: _typeId == t.id ? AppColors.ink : AppColors.border),
                            ),
                            child: Text(
                              '${t.code}  ${t.name}',
                              style: AppTextStyles.caption.copyWith(
                                fontWeight: FontWeight.w700,
                                color: _typeId == t.id ? Colors.white : AppColors.textPrimary,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                12.vGap,
                CupertinoSlidingSegmentedControl<bool>(
                  groupValue: _halfDay,
                  thumbColor: AppColors.surface,
                  backgroundColor: AppColors.background,
                  padding: const EdgeInsets.all(3),
                  children: {
                    false: Padding(padding: const EdgeInsets.symmetric(vertical: 7), child: Text('Full day', style: AppTextStyles.caption.copyWith(fontWeight: FontWeight.w700))),
                    true: Padding(padding: const EdgeInsets.symmetric(vertical: 7), child: Text('Half day', style: AppTextStyles.caption.copyWith(fontWeight: FontWeight.w700))),
                  },
                  onValueChanged: (v) => setState(() => _halfDay = v ?? false),
                ),
                if (!_halfDay && widget.day.punchIn != null) ...[
                  8.vGap,
                  Text(
                    'Punches recorded this day will be replaced by the leave.',
                    style: AppTextStyles.caption.copyWith(color: AppColors.late, fontWeight: FontWeight.w600),
                  ),
                ],
              ],
              if (_mode == 'present') ...[
                12.vGap,
                Row(
                  children: [
                    Expanded(child: _timeBox('Punch in', _in, () => _pick(true), AppColors.success)),
                    8.hGap,
                    Expanded(child: _timeBox('Punch out', _out, () => _pick(false), AppColors.error, clearable: true)),
                  ],
                ),
              ],
              12.vGap,
              TextField(
                controller: _note,
                decoration: InputDecoration(hintText: _mode == 'leave' ? 'Reason (optional)' : 'Note (optional) - client visit, forgot to punch...', prefixIcon: const Icon(Iconsax.note_1_copy, size: 18)),
              ),
              AppSpacing.md.vGap,
              ElevatedButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : Text(_mode == 'leave' ? 'Add leave' : 'Save'),
              ),
              if (hasRecord)
                TextButton.icon(
                  onPressed: _clear,
                  icon: const Icon(Iconsax.trash_copy, size: 16, color: AppColors.error),
                  label: Text('Clear record', style: AppTextStyles.body.copyWith(color: AppColors.error, fontWeight: FontWeight.w700)),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _timeBox(String label, TimeOfDay? t, VoidCallback onTap, Color color, {bool clearable = false}) {
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
            child: Icon(label.contains('in') ? Iconsax.login_copy : Iconsax.logout_copy, size: 16, color: color),
          ),
          10.hGap,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label.toUpperCase(), style: AppTextStyles.overline.copyWith(fontSize: 9)),
                Text(t == null ? 'Not set' : Fmt.todLabel(t), style: AppTextStyles.number.copyWith(fontSize: 14)),
              ],
            ),
          ),
          if (clearable && t != null)
            GestureDetector(onTap: () => setState(() => _out = null), child: const Icon(Iconsax.close_circle_copy, size: 16, color: AppColors.textSecondary)),
        ],
      ),
    );
  }
}
