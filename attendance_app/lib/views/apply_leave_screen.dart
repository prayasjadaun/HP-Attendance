import 'dart:async';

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
import '../widgets/leave_widgets.dart';
import '../widgets/pickers.dart';

/// Admin records a leave or work from home for one or many employees. Pops
/// `true` when saved. With one employee it shows that person's balances; with
/// several it uses the bulk endpoint and previews every employee separately.
/// Work from home goes through the same API with a WFH-kind leave type.
class ApplyLeaveScreen extends StatefulWidget {
  const ApplyLeaveScreen({
    super.key,
    this.employee,
    this.initialDate,
    this.wfh = false,
  });
  final Employee? employee;
  final DateTime? initialDate;

  /// Open in work-from-home mode.
  final bool wfh;

  @override
  State<ApplyLeaveScreen> createState() => _ApplyLeaveScreenState();
}

class _ApplyLeaveScreenState extends State<ApplyLeaveScreen> {
  final _api = ApiService.instance;
  final _reason = TextEditingController();

  List<Employee> _employees = [];
  List<LeaveBalance> _balances = [];
  List<LeaveType> _types = [];
  BulkLeaveResult? _bulk;
  int? _typeId;
  late bool _wfh = widget.wfh;
  bool _halfDay = false;
  late DateTime _start = DateUtils.dateOnly(
    widget.initialDate ?? DateTime.now(),
  );
  late DateTime _end = _start;

  LeavePreview? _preview;
  String? _previewError;
  bool _previewing = false;
  bool _saving = false;
  bool _loadingBalances = false;
  Timer? _debounce;

  Employee? get _employee => _employees.length == 1 ? _employees.first : null;
  bool get _multi => _employees.length > 1;

  /// Types / balances of the current mode (leave or work from home).
  List<LeaveType> get _modeTypes =>
      _types.where((t) => t.isWfh == _wfh).toList();
  List<LeaveBalance> get _modeBalances =>
      _balances.where((b) => b.isWfh == _wfh).toList();

  String get _what => _wfh ? 'work from home' : 'leave';

  /// Keeps the chosen type inside the current mode.
  void _pickDefaultType() {
    if (_multi) {
      final list = _modeTypes;
      if (list.every((t) => t.id != _typeId)) {
        _typeId = list.isEmpty ? null : list.first.id;
      }
    } else {
      final list = _modeBalances;
      if (list.every((b) => b.typeId != _typeId)) {
        _typeId = list.isEmpty ? null : list.first.typeId;
      }
    }
  }

  void _setMode(bool wfh) {
    if (wfh == _wfh) return;
    setState(() {
      _wfh = wfh;
      if (wfh) _halfDay = false; // WFH is full days only
      _preview = null;
      _bulk = null;
      _previewError = null;
      _pickDefaultType();
    });
    _schedulePreview();
  }

  @override
  void initState() {
    super.initState();
    if (widget.employee != null) {
      _employees = [widget.employee!];
      _loadBalances();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  /// Single employee: their balances. Several: the active leave types.
  Future<void> _loadBalances() async {
    if (_employees.isEmpty) return;
    setState(() => _loadingBalances = true);
    try {
      if (_multi) {
        if (_types.isEmpty)
          _types = (await _api.leaveTypes()).where((t) => t.isActive).toList();
      } else {
        _balances = await _api.leaveBalance(_employee!.id, _start.year);
      }
      _pickDefaultType();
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
    if (_employees.isEmpty || _typeId == null) {
      if (mounted) setState(() => _preview = _bulk = null);
      return;
    }
    setState(() => _previewing = true);
    final end = _halfDay ? _start : _end;
    try {
      if (_multi) {
        _preview = null;
        _bulk = await _api.bulkLeave(
          _employees.map((e) => e.id).toList(),
          _typeId!,
          _start,
          end,
          _halfDay,
          '',
          dryRun: true,
        );
      } else {
        _bulk = null;
        _preview = await _api.previewLeave(
          _employee!.id,
          _typeId!,
          _start,
          end,
          _halfDay,
        );
      }
      _previewError = null;
    } on ApiException catch (e) {
      _preview = null;
      _bulk = null;
      _previewError = e.message;
    }
    if (mounted) setState(() => _previewing = false);
  }

  Future<void> _pickEmployee() async {
    final list = await _api.employees();
    if (!mounted) return;
    final picked = await showModalBottomSheet<List<Employee>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.background,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
      ),
      builder: (_) => _EmployeePicker(
        employees: list,
        selected: {for (final e in _employees) e.id},
      ),
    );
    if (picked == null || picked.isEmpty) return;
    setState(() {
      _employees = picked;
      _balances = [];
      _preview = null;
      _bulk = null;
      _previewError = null;
    });
    _loadBalances();
  }

  Future<void> _pickDate(bool isStart) async {
    final initial = isStart ? _start : _end;
    final d = await context.pickDate(
      title: _wfh
          ? (isStart ? 'Work from home from' : 'Work from home until')
          : (isStart ? 'Leave from' : 'Leave until'),
      initial: initial,
      first: DateTime(DateTime.now().year - 1),
      last: DateTime(DateTime.now().year + 1, 12, 31),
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
    if (_employees.isEmpty || _typeId == null) return;
    if (_multi) return _saveBulk();
    setState(() => _saving = true);
    try {
      await _api.applyLeave(
        _employee!.id,
        _typeId!,
        _start,
        _halfDay ? _start : _end,
        _halfDay,
        _reason.text.trim(),
      );
      if (!mounted) return;
      context.showSnack(
        _wfh
            ? 'Work from home given to ${_employee!.name}'
            : 'Leave added for ${_employee!.name}',
      );
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _saveBulk() async {
    setState(() => _saving = true);
    try {
      final r = await _api.bulkLeave(
        _employees.map((e) => e.id).toList(),
        _typeId!,
        _start,
        _halfDay ? _start : _end,
        _halfDay,
        _reason.text.trim(),
      );
      if (!mounted) return;
      if (r.okCount == 0) {
        setState(() {
          _bulk = r;
          _saving = false;
        });
        context.showSnack(
          'Nothing was added. See the list for reasons.',
          isError: true,
        );
        return;
      }
      if (r.failedCount > 0) {
        await showAppDialog<void>(
          context,
          dialog: AppDialog<void>(
            title: 'Added for ${r.okCount} of ${r.results.length}',
            message:
                '${r.failedCount} employee${r.failedCount == 1 ? ' was' : 's were'} skipped:',
            icon: Iconsax.warning_2_copy,
            tone: DialogTone.warning,
            content: _BulkRows(rows: r.results.where((x) => !x.ok).toList()),
            actions: const [DialogAction(label: 'Done', primary: true)],
          ),
        );
      } else {
        context.showSnack(
          _wfh
              ? 'Work from home given to ${r.okCount} employees'
              : 'Leave added for ${r.okCount} employees',
        );
      }
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
    if (mounted) setState(() => _saving = false);
  }

  String get _saveLabel {
    final base = _wfh ? 'Give work from home' : 'Add leave';
    if (_multi) {
      final b = _bulk;
      if (b == null || b.days == null) return base;
      return _wfh
          ? 'Give ${Fmt.days(b.days!)} day WFH to ${b.okCount}'
          : 'Add ${Fmt.days(b.days!)} day leave for ${b.okCount}';
    }
    if (_preview == null) return base;
    final d = Fmt.days(_preview!.days);
    return _wfh ? 'Give $d day work from home' : 'Add $d day leave';
  }

  @override
  Widget build(BuildContext context) {
    final ready = _multi ? (_bulk?.okCount ?? 0) > 0 : _preview != null;
    final canSave =
        _employees.isNotEmpty &&
        _typeId != null &&
        ready &&
        !_previewing &&
        !_saving;
    return Scaffold(
      appBar: AppBar(title: Text(_wfh ? 'Work from home' : 'Add leave')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.sm,
          AppSpacing.md,
          140,
        ),
        children: [
          CupertinoSlidingSegmentedControl<bool>(
            groupValue: _wfh,
            thumbColor: AppColors.surface,
            backgroundColor: AppColors.border,
            padding: const EdgeInsets.all(3),
            children: {
              for (final (v, icon, label) in [
                (false, Iconsax.airplane_copy, 'Leave'),
                (true, Iconsax.home_wifi_copy, 'Work from home'),
              ])
                v: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        icon,
                        size: 16,
                        color: _wfh == v
                            ? (v ? AppColors.wfh : AppColors.leave)
                            : AppColors.textSecondary,
                      ),
                      6.hGap,
                      Text(
                        label,
                        style: AppTextStyles.body.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
            },
            onValueChanged: (v) => _setMode(v ?? false),
          ),
          if (_wfh) ...[
            10.vGap,
            Text(
              'Work from home days count as present, not as leave. '
              'The employee does not punch in on these days.',
              style: AppTextStyles.caption.copyWith(fontSize: 11.5),
            ),
          ],
          SectionLabel(
            _multi ? 'Employees  |  ${_employees.length} selected' : 'Employee',
          ),
          _employeeCard(),
          if (_employees.isNotEmpty) ...[
            SectionLabel(
              _wfh
                  ? (_multi ? 'Type' : 'Type  |  ${_start.year} used')
                  : (_multi
                        ? 'Leave type'
                        : 'Leave type  |  ${_start.year} balance'),
            ),
            if (_loadingBalances && _balances.isEmpty && _types.isEmpty)
              const LoadingBlock(height: 110)
            else if ((_multi ? _modeTypes.isEmpty : _modeBalances.isEmpty))
              AppCard(
                padding: const EdgeInsets.all(12),
                child: Text(
                  _wfh
                      ? 'No work from home type is active. Turn one on in Settings > Leave types.'
                      : 'No leave type is active. Add one in Settings > Leave types.',
                  style: AppTextStyles.caption,
                ),
              )
            else if (_multi)
              SizedBox(
                height: 96,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _modeTypes.length,
                  separatorBuilder: (_, _) => 8.hGap,
                  itemBuilder: (_, i) => _TypeCard(
                    type: _modeTypes[i],
                    selected: _modeTypes[i].id == _typeId,
                    onTap: () {
                      setState(() => _typeId = _modeTypes[i].id);
                      _schedulePreview();
                    },
                  ),
                ),
              )
            else
              SizedBox(
                height: 118,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _modeBalances.length,
                  separatorBuilder: (_, _) => 8.hGap,
                  itemBuilder: (_, i) => LeaveBalanceCard(
                    balance: _modeBalances[i],
                    selected: _modeBalances[i].typeId == _typeId,
                    onTap: () {
                      setState(() => _typeId = _modeBalances[i].typeId);
                      _schedulePreview();
                    },
                  ),
                ),
              ),
            const SectionLabel('Duration'),
            if (!_wfh)
              CupertinoSlidingSegmentedControl<bool>(
                groupValue: _halfDay,
                thumbColor: AppColors.surface,
                backgroundColor: AppColors.border,
                padding: const EdgeInsets.all(3),
                children: {
                  false: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    child: Text(
                      'Full day(s)',
                      style: AppTextStyles.body.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  true: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    child: Text(
                      'Half day',
                      style: AppTextStyles.body.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                },
                onValueChanged: (v) {
                  setState(() => _halfDay = v ?? false);
                  _schedulePreview();
                },
              ),
            if (!_wfh) 12.vGap,
            Row(
              children: [
                Expanded(
                  child: _dateBox(
                    _halfDay ? 'Date' : 'From',
                    _start,
                    () => _pickDate(true),
                  ),
                ),
                if (!_halfDay) ...[
                  8.hGap,
                  Expanded(child: _dateBox('To', _end, () => _pickDate(false))),
                ],
              ],
            ),
            12.vGap,
            _previewBox(),
            if (_multi && _bulk != null) ...[
              8.vGap,
              AppCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: _BulkRows(rows: _bulk!.results),
              ),
            ],
            SectionLabel(_wfh ? 'Note' : 'Reason'),
            TextField(
              controller: _reason,
              maxLength: 200,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: _wfh
                    ? 'e.g. Internet installation, travel (optional)'
                    : 'e.g. Fever, family function (optional)',
                counterText: '',
              ),
            ),
          ],
        ],
      ),
      bottomSheet: Container(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: AppColors.border, width: 1.2)),
          color: AppColors.background,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(AppRadius.xl),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 8,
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
          onPressed: canSave ? _save : null,
          child: _saving
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(_saveLabel),
        ),
      ),
    );
  }

  Widget _employeeCard() {
    final locked = widget.employee != null;
    final Widget leading;
    final String title;
    final String subtitle;
    if (_employees.isEmpty) {
      leading = Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: AppColors.primarySoft,
          borderRadius: BorderRadius.circular(13),
        ),
        child: const Icon(
          Iconsax.people_copy,
          color: AppColors.primary,
          size: 20,
        ),
      );
      title = 'Choose employees';
      subtitle = 'Pick one or select many for the same $_what';
    } else if (_multi) {
      final shown = _employees.take(3).toList();
      leading = SizedBox(
        width: 42.0 + (shown.length - 1) * 18,
        height: 42,
        child: Stack(
          children: [
            for (var i = 0; i < shown.length; i++)
              Positioned(
                left: i * 18.0,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.surface, width: 2),
                  ),
                  child: EmployeeAvatar(shown[i], size: 38),
                ),
              ),
          ],
        ),
      );
      title = '${_employees.length} employees';
      subtitle = _employees.map((e) => e.name.split(' ').first).join(', ');
    } else {
      leading = EmployeeAvatar(_employee!, size: 42);
      title = _employee!.name;
      subtitle = _employee!.empCode;
    }
    return AppCard(
      onTap: locked ? null : _pickEmployee,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          leading,
          14.hGap,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.caption,
                ),
              ],
            ),
          ),
          if (!locked)
            Text(
              _employees.isEmpty ? 'Select' : 'Change',
              style: AppTextStyles.caption.copyWith(
                color: AppColors.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
        ],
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
              Text(
                label.toUpperCase(),
                style: AppTextStyles.overline.copyWith(fontSize: 9.5),
              ),
              Text(
                DateFormat('EEE, dd MMM').format(d),
                style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700),
              ),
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
    } else if (_multi && _bulk != null) {
      final b = _bulk!;
      final ok = b.okCount;
      color = b.failedCount == 0
          ? AppColors.success
          : (ok == 0 ? AppColors.error : AppColors.warning);
      icon = b.failedCount == 0
          ? Iconsax.tick_circle_copy
          : Iconsax.warning_2_copy;
      final days = b.days == null
          ? ''
          : '${_halfDay ? 'Half day (0.5)' : '${Fmt.days(b.days!)} working day${b.days == 1 ? '' : 's'}'} each  |  ';
      text = b.failedCount == 0
          ? '${days}Ready for all $ok employees'
          : '$days$ok ready, ${b.failedCount} will be skipped';
    } else if (_preview != null) {
      color = AppColors.success;
      icon = Iconsax.tick_circle_copy;
      final p = _preview!;
      final left = p.remainingAfter == null
          ? 'no limit'
          : '${Fmt.days(p.remainingAfter!)} left after this';
      text = _halfDay
          ? 'Half day leave (0.5)  |  $left'
          : _wfh
          ? '${Fmt.days(p.days)} working day${p.days == 1 ? '' : 's'} from home (weekly offs and holidays skipped)'
          : '${Fmt.days(p.days)} working day${p.days == 1 ? '' : 's'} (weekly offs and holidays skipped)  |  $left';
    } else {
      return const SizedBox.shrink();
    }
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          10.hGap,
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
}

class _TypeCard extends StatelessWidget {
  const _TypeCard({
    required this.type,
    required this.selected,
    required this.onTap,
  });
  final LeaveType type;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = leaveColor(type.code);
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        width: 132,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected ? AppColors.ink : AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(
            color: selected ? AppColors.ink : AppColors.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Tag(type.code, color: color, filled: selected),
                const Spacer(),
                if (!type.isPaid)
                  Text(
                    'Unpaid',
                    style: AppTextStyles.caption.copyWith(
                      fontSize: 9.5,
                      color: selected ? AppColors.inkMuted : null,
                    ),
                  ),
              ],
            ),
            const Spacer(),
            Text(
              type.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.body.copyWith(
                fontWeight: FontWeight.w700,
                color: selected ? Colors.white : AppColors.textPrimary,
              ),
            ),
            Text(
              type.quota == null
                  ? 'No limit'
                  : '${Fmt.days(type.quota!)} / year',
              style: AppTextStyles.caption.copyWith(
                fontSize: 11,
                color: selected ? AppColors.inkMuted : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Per-employee outcome of a bulk leave (preview or save).
class _BulkRows extends StatelessWidget {
  const _BulkRows({required this.rows});
  final List<BulkLeaveRow> rows;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(
                    r.ok ? Iconsax.tick_circle_copy : Iconsax.close_circle_copy,
                    size: 17,
                    color: r.ok ? AppColors.success : AppColors.error,
                  ),
                ),
                10.hGap,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        r.name,
                        style: AppTextStyles.body.copyWith(
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                        ),
                      ),
                      Text(
                        r.ok
                            ? (r.remainingAfter == null
                                  ? 'OK'
                                  : '${Fmt.days(r.remainingAfter!)} left after this')
                            : (r.error ?? 'Cannot add'),
                        style: AppTextStyles.caption.copyWith(
                          fontSize: 11.5,
                          color: r.ok ? null : AppColors.error,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Multi-select employee list. Pops the chosen employees.
class _EmployeePicker extends StatefulWidget {
  const _EmployeePicker({required this.employees, required this.selected});
  final List<Employee> employees;
  final Set<int> selected;

  @override
  State<_EmployeePicker> createState() => _EmployeePickerState();
}

class _EmployeePickerState extends State<_EmployeePicker> {
  String _q = '';
  late final Set<int> _sel = {...widget.selected};

  void _toggle(Employee e) {
    AppHaptics.selection();
    setState(() => _sel.contains(e.id) ? _sel.remove(e.id) : _sel.add(e.id));
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.toLowerCase();
    final list = widget.employees
        .where(
          (e) =>
              e.name.toLowerCase().contains(q) ||
              e.empCode.toLowerCase().contains(q),
        )
        .toList();
    final allShown = list.isNotEmpty && list.every((e) => _sel.contains(e.id));
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      maxChildSize: 0.92,
      builder: (context, controller) => Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.sm,
          AppSpacing.md,
          0,
        ),
        child: Column(
          children: [
            const SheetGrabber(),
            12.vGap,
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Select employees',
                    style: AppTextStyles.heading.copyWith(fontSize: 19),
                  ),
                ),
                TextButton(
                  onPressed: list.isEmpty
                      ? null
                      : () => setState(() {
                          if (allShown) {
                            _sel.removeAll(list.map((e) => e.id));
                          } else {
                            _sel.addAll(list.map((e) => e.id));
                          }
                        }),
                  child: Text(allShown ? 'Clear all' : 'Select all'),
                ),
              ],
            ),
            8.vGap,
            TextField(
              onChanged: (v) => setState(() => _q = v),
              decoration: const InputDecoration(
                hintText: 'Search employee',
                prefixIcon: Icon(Iconsax.search_normal_1_copy, size: 19),
              ),
            ),
            12.vGap,
            Expanded(
              child: ListView(
                controller: controller,
                padding: EdgeInsets.zero,
                children: [
                  GroupedList(
                    children: [
                      for (final e in list)
                        InkWell(
                          onTap: () => _toggle(e),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              children: [
                                EmployeeAvatar(e, size: 38),
                                12.hGap,
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        e.name,
                                        style: AppTextStyles.body.copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      Text(
                                        [
                                          e.empCode,
                                          if (e.designation.isNotEmpty)
                                            e.designation,
                                        ].join('  |  '),
                                        style: AppTextStyles.caption.copyWith(
                                          fontSize: 11,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                _Check(on: _sel.contains(e.id)),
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
            Padding(
              padding: EdgeInsets.only(
                top: 8,
                bottom: MediaQuery.paddingOf(context).bottom + 12,
              ),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _sel.isEmpty
                      ? null
                      : () => Navigator.pop(
                          context,
                          widget.employees
                              .where((e) => _sel.contains(e.id))
                              .toList(),
                        ),
                  child: Text(
                    _sel.isEmpty
                        ? 'Select employees'
                        : 'Done  |  ${_sel.length} selected',
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Check extends StatelessWidget {
  const _Check({required this.on});
  final bool on;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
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
        ? const Icon(Icons.check_rounded, size: 16, color: Colors.white)
        : null,
  );
}
