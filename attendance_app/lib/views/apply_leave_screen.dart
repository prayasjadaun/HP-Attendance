import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:intl/intl.dart';

import '../core/formatters.dart';
import '../core/ui.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../widgets/common.dart';
import '../widgets/leave_widgets.dart';

/// Admin records a leave for an employee. Pops `true` when saved.
class ApplyLeaveScreen extends StatefulWidget {
  const ApplyLeaveScreen({super.key, this.employee, this.initialDate});
  final Employee? employee;
  final DateTime? initialDate;

  @override
  State<ApplyLeaveScreen> createState() => _ApplyLeaveScreenState();
}

class _ApplyLeaveScreenState extends State<ApplyLeaveScreen> {
  final _api = ApiService.instance;
  final _reason = TextEditingController();

  Employee? _employee;
  List<LeaveBalance> _balances = [];
  int? _typeId;
  bool _halfDay = false;
  late DateTime _start = DateUtils.dateOnly(widget.initialDate ?? DateTime.now());
  late DateTime _end = _start;

  LeavePreview? _preview;
  String? _previewError;
  bool _previewing = false;
  bool _saving = false;
  bool _loadingBalances = false;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _employee = widget.employee;
    if (_employee != null) _loadBalances();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _loadBalances() async {
    setState(() => _loadingBalances = true);
    try {
      _balances = await _api.leaveBalance(_employee!.id, _start.year);
      if (_typeId == null && _balances.isNotEmpty) _typeId = _balances.first.typeId;
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
    if (mounted) setState(() => _loadingBalances = false);
    _schedulePreview();
  }

  void _schedulePreview() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), _runPreview);
  }

  Future<void> _runPreview() async {
    if (_employee == null || _typeId == null) return;
    setState(() => _previewing = true);
    try {
      _preview = await _api.previewLeave(_employee!.id, _typeId!, _start, _halfDay ? _start : _end, _halfDay);
      _previewError = null;
    } on ApiException catch (e) {
      _preview = null;
      _previewError = e.message;
    }
    if (mounted) setState(() => _previewing = false);
  }

  Future<void> _pickEmployee() async {
    final list = await _api.employees();
    if (!mounted) return;
    final picked = await showModalBottomSheet<Employee>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.background,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl))),
      builder: (_) => _EmployeePicker(employees: list),
    );
    if (picked != null) {
      setState(() {
        _employee = picked;
        _balances = [];
        _typeId = null;
      });
      _loadBalances();
    }
  }

  Future<void> _pickDate(bool isStart) async {
    final initial = isStart ? _start : _end;
    final d = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(DateTime.now().year - 1),
      lastDate: DateTime(DateTime.now().year + 1, 12, 31),
    );
    if (d == null) return;
    final yearChanged = d.year != _start.year;
    setState(() {
      if (isStart) {
        _start = d;
        if (_end.isBefore(d)) _end = d;
      } else {
        _end = d;
        if (d.isBefore(_start)) _start = d;
      }
    });
    yearChanged && _employee != null ? _loadBalances() : _schedulePreview();
  }

  Future<void> _save() async {
    if (_employee == null || _typeId == null) return;
    setState(() => _saving = true);
    try {
      await _api.applyLeave(_employee!.id, _typeId!, _start, _halfDay ? _start : _end, _halfDay, _reason.text.trim());
      if (!mounted) return;
      context.showSnack('Leave added for ${_employee!.name}');
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final canSave = _employee != null && _typeId != null && _preview != null && !_previewing && !_saving;
    return Scaffold(
      appBar: AppBar(title: const Text('Add leave')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, 140),
        children: [
          const SectionLabel('Employee'),
          AppCard(
            onTap: widget.employee == null ? _pickEmployee : null,
            padding: const EdgeInsets.all(12),
            child: _employee == null
                ? Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(13)),
                        child: const Icon(Iconsax.user_search_copy, color: AppColors.primary, size: 20),
                      ),
                      14.hGap,
                      Expanded(child: Text('Choose employee', style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700))),
                      const Icon(Icons.chevron_right_rounded, color: AppColors.weeklyOff),
                    ],
                  )
                : Row(
                    children: [
                      EmployeeAvatar(_employee!, size: 42),
                      14.hGap,
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(_employee!.name, style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700)),
                            Text(_employee!.empCode, style: AppTextStyles.caption),
                          ],
                        ),
                      ),
                      if (widget.employee == null) Text('Change', style: AppTextStyles.caption.copyWith(color: AppColors.primary, fontWeight: FontWeight.w700)),
                    ],
                  ),
          ),
          if (_employee != null) ...[
            SectionLabel('Leave type  |  ${_start.year} balance'),
            if (_loadingBalances && _balances.isEmpty)
              const LoadingBlock(height: 110)
            else
              SizedBox(
                height: 118,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _balances.length,
                  separatorBuilder: (_, _) => 8.hGap,
                  itemBuilder: (_, i) => LeaveBalanceCard(
                    balance: _balances[i],
                    selected: _balances[i].typeId == _typeId,
                    onTap: () {
                      setState(() => _typeId = _balances[i].typeId);
                      _schedulePreview();
                    },
                  ),
                ),
              ),
            const SectionLabel('Duration'),
            CupertinoSlidingSegmentedControl<bool>(
              groupValue: _halfDay,
              thumbColor: AppColors.surface,
              backgroundColor: AppColors.border,
              padding: const EdgeInsets.all(3),
              children: {
                false: Padding(padding: const EdgeInsets.symmetric(vertical: 9), child: Text('Full day(s)', style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700))),
                true: Padding(padding: const EdgeInsets.symmetric(vertical: 9), child: Text('Half day', style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700))),
              },
              onValueChanged: (v) {
                setState(() => _halfDay = v ?? false);
                _schedulePreview();
              },
            ),
            12.vGap,
            Row(
              children: [
                Expanded(child: _dateBox(_halfDay ? 'Date' : 'From', _start, () => _pickDate(true))),
                if (!_halfDay) ...[
                  8.hGap,
                  Expanded(child: _dateBox('To', _end, () => _pickDate(false))),
                ],
              ],
            ),
            12.vGap,
            _previewBox(),
            const SectionLabel('Reason'),
            TextField(
              controller: _reason,
              maxLength: 200,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(hintText: 'e.g. Fever, family function (optional)', counterText: ''),
            ),
          ],
        ],
      ),
      bottomSheet: Container(
        color: AppColors.background,
        padding: EdgeInsets.fromLTRB(AppSpacing.md, 8, AppSpacing.md, MediaQuery.paddingOf(context).bottom + 12),
        child: ElevatedButton(
          onPressed: canSave ? _save : null,
          child: _saving
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : Text(_preview == null ? 'Add leave' : 'Add ${Fmt.days(_preview!.days)} day leave'),
        ),
      ),
    );
  }

  Widget _dateBox(String label, DateTime d, VoidCallback onTap) => AppCard(
    onTap: onTap,
    padding: const EdgeInsets.all(12),
    child: Row(
      children: [
        const Icon(Iconsax.calendar_1_copy, size: 18, color: AppColors.primary),
        10.hGap,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label.toUpperCase(), style: AppTextStyles.overline.copyWith(fontSize: 9.5)),
              Text(DateFormat('EEE, dd MMM').format(d), style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _previewBox() {
    final Color color;
    final IconData icon;
    final String text;
    if (_previewing) {
      color = AppColors.textSecondary;
      icon = Iconsax.refresh_copy;
      text = 'Checking...';
    } else if (_previewError != null) {
      color = AppColors.error;
      icon = Iconsax.danger_copy;
      text = _previewError!;
    } else if (_preview != null) {
      color = AppColors.success;
      icon = Iconsax.tick_circle_copy;
      final p = _preview!;
      final left = p.remainingAfter == null ? 'no limit' : '${Fmt.days(p.remainingAfter!)} left after this';
      text = _halfDay
          ? 'Half day leave (0.5)  |  $left'
          : '${Fmt.days(p.days)} working day${p.days == 1 ? '' : 's'} (weekly offs and holidays skipped)  |  $left';
    } else {
      return const SizedBox.shrink();
    }
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(AppRadius.md)),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          10.hGap,
          Expanded(child: Text(text, style: AppTextStyles.caption.copyWith(color: color, fontWeight: FontWeight.w600))),
        ],
      ),
    );
  }
}

class _EmployeePicker extends StatefulWidget {
  const _EmployeePicker({required this.employees});
  final List<Employee> employees;

  @override
  State<_EmployeePicker> createState() => _EmployeePickerState();
}

class _EmployeePickerState extends State<_EmployeePicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.toLowerCase();
    final list = widget.employees.where((e) => e.name.toLowerCase().contains(q) || e.empCode.toLowerCase().contains(q)).toList();
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.92,
      builder: (context, controller) => Padding(
        padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, 0),
        child: Column(
          children: [
            const SheetGrabber(),
            12.vGap,
            TextField(
              autofocus: true,
              onChanged: (v) => setState(() => _q = v),
              decoration: const InputDecoration(hintText: 'Search employee', prefixIcon: Icon(Iconsax.search_normal_1_copy, size: 19)),
            ),
            12.vGap,
            Expanded(
              child: ListView(
                controller: controller,
                children: [
                  GroupedList(
                    children: [
                      for (final e in list)
                        InkWell(
                          onTap: () => Navigator.pop(context, e),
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
                                      Text(e.name, style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700)),
                                      Text([e.empCode, if (e.designation.isNotEmpty) e.designation].join('  |  '), style: AppTextStyles.caption.copyWith(fontSize: 11)),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  AppSpacing.xl.vGap,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
