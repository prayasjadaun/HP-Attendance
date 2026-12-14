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

/// Bottom sheet for correcting any day: set present with times, leave,
/// absent, or clear the record. Returns true when something changed.
class DayEditSheet extends StatefulWidget {
  const DayEditSheet({super.key, required this.employee, required this.day});
  final Employee employee;
  final ReportDay day;

  static Future<bool> show(BuildContext context, Employee employee, ReportDay day) async {
    final res = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => DayEditSheet(employee: employee, day: day),
    );
    return res ?? false;
  }

  @override
  State<DayEditSheet> createState() => _DayEditSheetState();
}

class _DayEditSheetState extends State<DayEditSheet> {
  late String _mode;
  TimeOfDay? _in;
  TimeOfDay? _out;
  final _note = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final d = widget.day;
    _mode = switch (d.status) {
      'leave' => 'leave',
      'absent' => 'absent',
      _ => 'present',
    };
    _in = _parse(d.punchIn) ?? const TimeOfDay(hour: 9, minute: 0);
    _out = _parse(d.punchOut);
    _note.text = d.note;
  }

  TimeOfDay? _parse(String? v) {
    if (v == null) return null;
    final p = v.split(':');
    return TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1]));
  }

  DateTime _at(TimeOfDay t) {
    final d = widget.day.date;
    return DateTime(d.year, d.month, d.day, t.hour, t.minute);
  }

  Future<void> _pick(bool isIn) async {
    final t = await showTimePicker(
      context: context,
      initialTime: (isIn ? _in : _out) ?? const TimeOfDay(hour: 18, minute: 0),
    );
    if (t != null) setState(() => isIn ? _in = t : _out = t);
  }

  Future<void> _save() async {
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
    final ok = await context.confirm(
      'Clear record?',
      'This removes the attendance entry for ${Fmt.day(widget.day.date)}.',
      ok: 'Clear',
      destructive: true,
    );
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
    // 'absent' may be computed (no row) — clearing then is a harmless no-op.
    final hasRecord = const {'on_time', 'late', 'half_day', 'leave', 'absent'}.contains(widget.day.status);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.sm,
        AppSpacing.lg,
        MediaQuery.of(context).viewInsets.bottom + AppSpacing.lg,
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            AppSpacing.md.vGap,
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Edit attendance', style: AppTextStyles.title),
                      Text('${widget.employee.name} · ${Fmt.day(widget.day.date)}', style: AppTextStyles.caption),
                    ],
                  ),
                ),
                StatusPill(widget.day.status),
              ],
            ),
            if (widget.day.holidayName != null) ...[
              AppSpacing.sm.vGap,
              Text('Holiday: ${widget.day.holidayName}', style: AppTextStyles.caption.copyWith(color: AppColors.holiday)),
            ],
            AppSpacing.lg.vGap,
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'present', label: Text('Present'), icon: Icon(Iconsax.tick_circle, size: 16)),
                ButtonSegment(value: 'leave', label: Text('Leave'), icon: Icon(Iconsax.airplane, size: 16)),
                ButtonSegment(value: 'absent', label: Text('Absent'), icon: Icon(Iconsax.close_circle, size: 16)),
              ],
              selected: {_mode},
              onSelectionChanged: (s) => setState(() => _mode = s.first),
            ),
            if (_mode == 'present') ...[
              AppSpacing.md.vGap,
              Row(
                children: [
                  Expanded(child: _timeBox('Punch in', _in, () => _pick(true))),
                  AppSpacing.sm.hGap,
                  Expanded(child: _timeBox('Punch out', _out, () => _pick(false), clearable: true)),
                ],
              ),
            ],
            AppSpacing.md.vGap,
            TextField(
              controller: _note,
              decoration: const InputDecoration(
                hintText: 'Note (optional) e.g. client visit, sick leave',
                prefixIcon: Icon(Iconsax.note_1, size: 18),
              ),
            ),
            AppSpacing.lg.vGap,
            ElevatedButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Text('Save'),
            ),
            if (hasRecord) ...[
              AppSpacing.xs.vGap,
              Center(
                child: TextButton.icon(
                  onPressed: _clear,
                  icon: const Icon(Iconsax.trash, size: 16, color: AppColors.error),
                  label: Text('Clear record', style: AppTextStyles.body.copyWith(color: AppColors.error)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _timeBox(String label, TimeOfDay? t, VoidCallback onTap, {bool clearable = false}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          border: Border.all(color: AppColors.border),
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Row(
          children: [
            const Icon(Iconsax.clock, size: 18, color: AppColors.primary),
            AppSpacing.sm.hGap,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: AppTextStyles.caption.copyWith(fontSize: 11)),
                  Text(t == null ? 'Not set' : t.format(context),
                      style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600)),
                ],
              ),
            ),
            if (clearable && t != null)
              GestureDetector(
                onTap: () => setState(() => _out = null),
                child: const Icon(Iconsax.close_circle, size: 16, color: AppColors.textSecondary),
              ),
          ],
        ),
      ),
    );
  }
}
