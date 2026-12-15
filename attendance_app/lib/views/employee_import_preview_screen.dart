import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../core/ui.dart';
import '../models/import_models.dart';
import '../services/api_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../widgets/common.dart';
import '../widgets/import_widgets.dart';

/// Step 2 of the Excel import: every row with what is missing / wrong.
/// Import stays locked until each problem is fixed, skipped or kept on purpose.
/// Pops the server's result map after a successful import, else null.
class EmployeeImportPreviewScreen extends StatefulWidget {
  const EmployeeImportPreviewScreen({super.key, required this.preview});
  final EmployeeImportPreview preview;

  @override
  State<EmployeeImportPreviewScreen> createState() => _EmployeeImportPreviewScreenState();
}

class _EmployeeImportPreviewScreenState extends State<EmployeeImportPreviewScreen> {
  final _api = ApiService.instance;
  late EmployeeImportPreview _p = widget.preview;
  bool _imported = false;
  bool _busy = false;
  bool _updateExisting = true;
  String _filter = 'all';

  /// Warnings the user chose to keep: "row|code".
  final Set<String> _kept = {};

  static const _actionStyle = {
    'create': ('New', AppColors.success, Iconsax.user_add_copy),
    'update': ('Update', AppColors.primary, Iconsax.user_edit_copy),
    'same': ('No change', AppColors.weeklyOff, Iconsax.user_tick_copy),
    'error': ('Fix needed', AppColors.error, Iconsax.danger_copy),
    'skip': ('Skipped', AppColors.weeklyOff, Iconsax.user_minus_copy),
  };

  static const _warnTitles = {
    'twin': 'Same name already exists',
    'future_join': 'Joining Date in the future',
    'phone': 'Phone number incomplete',
    'no_bio': 'No Biometric ID',
  };

  // ───────────────────────────────────────────── what still blocks the import

  List<ImportIssue> _pendingOf(EmployeeImportRow r) {
    if (r.skipped) return const [];
    return [
      for (final e in r.errors) ImportIssue('error', e, 'error'),
      for (final w in r.openWarnings)
        if (!_kept.contains('${r.row}|${w.code}')) w,
    ];
  }

  int get _pendingCount => _p.rows.fold(0, (n, r) => n + _pendingOf(r).length);

  int get _toImport => _p.count('create') + (_updateExisting ? _p.count('update') : 0);

  bool get _canImport => _pendingCount == 0 && !_p.overLimit && _toImport > 0;

  // ───────────────────────────────────────────── actions

  Future<void> _send({Map<String, Map<String, String>>? edits, List<int>? skip}) async {
    setState(() => _busy = true);
    try {
      final p = await _api.repreviewEmployees(_p.batchId, edits: edits, skip: skip);
      if (mounted) setState(() => _p = p);
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  List<int> get _skippedRows => [for (final r in _p.rows) if (r.skipped) r.row];

  Future<void> _skip(EmployeeImportRow r, bool skip) =>
      _send(skip: skip ? [..._skippedRows, r.row] : _skippedRows.where((x) => x != r.row).toList());

  void _keep(EmployeeImportRow r) => setState(() {
    for (final w in r.openWarnings) {
      _kept.add('${r.row}|${w.code}');
    }
  });

  void _keepAll(String code) => setState(() {
    for (final r in _p.rows) {
      for (final w in r.openWarnings) {
        if (w.code == code) _kept.add('${r.row}|${w.code}');
      }
    }
  });

  Future<void> _edit(EmployeeImportRow r) async {
    final changed = await showModalBottomSheet<Map<String, String>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.background,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl))),
      builder: (_) => _RowEditor(row: r, fields: _p.fields),
    );
    if (changed == null || changed.isEmpty) return;
    await _send(edits: {'${r.row}': changed});
    if (!mounted) return;
    final now = _p.rows.where((x) => x.row == r.row).firstOrNull;
    if (now != null && now.errors.isEmpty) {
      context.showSnack('Row ${r.row} fixed');
    } else if (now != null) {
      context.showSnack('Row ${r.row} still has a problem', isError: true);
    }
  }

  Future<void> _confirm() async {
    final skipped = _p.count('skip');
    final ok = await context.confirm(
      'Import $_toImport employee${_toImport == 1 ? '' : 's'}?',
      [
        if (_p.count('create') > 0) '${_p.count('create')} new will be added.',
        if (_updateExisting && _p.count('update') > 0) '${_p.count('update')} existing will be updated.',
        if (skipped > 0) '$skipped skipped row${skipped == 1 ? '' : 's'} will not be imported.',
      ].join('\n'),
      ok: 'Import',
      icon: Iconsax.document_upload_copy,
    );
    if (!ok) return;
    setState(() => _busy = true);
    try {
      final res = await _api.confirmImport(_p.batchId, {'update_existing': _updateExisting});
      _imported = true;
      if (mounted) Navigator.pop(context, res);
      return;
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  void dispose() {
    if (!_imported) _api.cancelImport(_p.batchId);
    super.dispose();
  }

  // ───────────────────────────────────────────── build

  @override
  Widget build(BuildContext context) {
    final p = _p;
    final rows = p.rows.where((r) {
      return switch (_filter) {
        'all' => true,
        'issues' => _pendingOf(r).isNotEmpty,
        _ => r.action == _filter,
      };
    }).toList();
    final pendingRows = p.rows.where((r) => _pendingOf(r).isNotEmpty).length;

    return Scaffold(
      appBar: AppBar(title: const Text('Check employees')),
      body: Column(
        children: [
          const ImportSteps(current: 1),
          if (_busy) const LinearProgressIndicator(minHeight: 2, color: AppColors.primary),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.xl),
              children: [
                _fileCard(p),
                AppSpacing.sm.vGap,
                _statusBanner(),
                AppSpacing.sm.vGap,
                ImportValidationCard(checks: _checks(p)),
                if (_pendingCount > 0) ...[
                  SectionLabel('Fix these first ($_pendingCount)'),
                  _fixList(p),
                ],
                if (p.count('update') > 0) ...[
                  AppSpacing.md.vGap,
                  AppCard(
                    padding: const EdgeInsets.fromLTRB(16, 2, 8, 2),
                    child: SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: Text('Update existing employees',
                          style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600)),
                      subtitle: Text('Off = only add new codes', style: AppTextStyles.caption),
                      value: _updateExisting,
                      activeTrackColor: AppColors.primary,
                      onChanged: (v) => setState(() => _updateExisting = v),
                    ),
                  ),
                ],
                const SectionLabel('All rows'),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      FilterChipTile(
                        value: '${p.rows.length}',
                        label: 'All',
                        color: AppColors.textSecondary,
                        selected: _filter == 'all',
                        onTap: () => setState(() => _filter = 'all'),
                      ),
                      if (pendingRows > 0) ...[
                        8.hGap,
                        FilterChipTile(
                          value: '$pendingRows',
                          label: 'Issues',
                          color: AppColors.error,
                          selected: _filter == 'issues',
                          onTap: () => setState(() => _filter = 'issues'),
                        ),
                      ],
                      for (final a in ['create', 'update', 'same', 'skip'])
                        if (p.count(a) > 0) ...[
                          8.hGap,
                          FilterChipTile(
                            value: '${p.count(a)}',
                            label: _actionStyle[a]!.$1,
                            color: _actionStyle[a]!.$2,
                            selected: _filter == a,
                            onTap: () => setState(() => _filter = a),
                          ),
                        ],
                    ],
                  ),
                ),
                AppSpacing.sm.vGap,
                if (rows.isEmpty)
                  const EmptyState(icon: Iconsax.tick_circle_copy, title: 'Nothing here')
                else
                  for (final r in rows) ...[_rowCard(r), AppSpacing.sm.vGap],
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: _bottomBar(),
    );
  }

  Widget _fileCard(EmployeeImportPreview p) => AppCard(
    child: Row(
      children: [
        const Icon(Iconsax.document_text_copy, color: AppColors.success),
        12.hGap,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(p.fileName, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700)),
              Text('${p.rows.length} rows in the file', style: AppTextStyles.caption),
            ],
          ),
        ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Change file')),
      ],
    ),
  );

  Widget _statusBanner() {
    final n = _pendingCount;
    final (color, icon, text) = _p.overLimit
        ? (AppColors.error, Iconsax.lock_1_copy,
            'Over the plan limit. Skip some new rows or upgrade the plan to import.')
        : n > 0
        ? (AppColors.error, Iconsax.lock_1_copy,
            'Import is locked. $n issue${n == 1 ? '' : 's'} left: fix the row, skip it, or keep it as is.')
        : (AppColors.success, Iconsax.tick_circle_copy, 'All issues sorted. Ready to import.');
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          10.hGap,
          Expanded(child: Text(text, style: AppTextStyles.caption.copyWith(color: color, fontWeight: FontWeight.w700))),
        ],
      ),
    );
  }

  List<ImportCheck> _checks(EmployeeImportPreview p) {
    final total = p.rows.length;
    final errors = p.count('error');
    final warnRows = p.rows.where((r) => !r.skipped && r.openWarnings.isNotEmpty).length;
    final adding = p.count('create');
    final cols = p.columns;
    final missingCols = p.fields.where((f) => !cols.contains(f.label)).map((f) => f.label).toList();
    return [
      ImportCheck(CheckLevel.pass, 'File read', '$total row${total == 1 ? '' : 's'} found'),
      ImportCheck(
        CheckLevel.pass,
        'Required columns found',
        [
          'In file: ${cols.join(', ')}',
          if (missingCols.isNotEmpty) 'Not in file (optional): ${missingCols.join(', ')}',
        ].join('\n'),
      ),
      if (errors == 0)
        const ImportCheck(CheckLevel.pass, 'No missing or wrong values')
      else
        ImportCheck(
          CheckLevel.fail,
          '$errors row${errors == 1 ? '' : 's'} with missing or wrong values',
          'Tap Fix on each row, or skip it.',
        ),
      if (warnRows > 0)
        ImportCheck(CheckLevel.warn, '$warnRows row${warnRows == 1 ? '' : 's'} with warnings',
            'Fix them, or choose "Keep as is".'),
      if (p.overLimit)
        ImportCheck(
          CheckLevel.fail,
          'Over the plan limit',
          'Your plan allows ${p.planLimit} active employees. You have ${p.activeEmployees} and this adds $adding.',
        )
      else
        ImportCheck(
          CheckLevel.pass,
          'Within plan limit',
          p.planLimit == null ? 'No employee limit on your plan' : '${p.activeEmployees} + $adding new of ${p.planLimit} allowed',
        ),
      if (p.count('skip') > 0)
        ImportCheck(CheckLevel.pass, '${p.count('skip')} row${p.count('skip') == 1 ? '' : 's'} skipped by you'),
    ];
  }

  /// Every open problem, row by row, with quick actions.
  Widget _fixList(EmployeeImportPreview p) {
    final warnCounts = <String, int>{};
    for (final r in p.rows) {
      for (final i in _pendingOf(r)) {
        if (i.isWarn) warnCounts[i.code] = (warnCounts[i.code] ?? 0) + 1;
      }
    }
    final entries = [
      for (final r in p.rows)
        for (final i in _pendingOf(r))
          IssueEntry(
            'Row ${r.row}  |  ${_rowName(r)}',
            i,
            onTap: () => _edit(r),
          ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        IssuesPanel(entries: entries, collapsedCount: 6),
        for (final e in warnCounts.entries)
          if (e.value > 1)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: OutlinedButton.icon(
                onPressed: () => _keepAll(e.key),
                icon: const Icon(Iconsax.tick_square_copy, size: 16),
                label: Text('Keep all ${e.value} as is: ${_warnTitles[e.key] ?? e.key}'),
              ),
            ),
      ],
    );
  }

  String _rowName(EmployeeImportRow r) {
    final v = r.values;
    final code = (v['emp_code'] ?? '').trim();
    final name = (v['name'] ?? '').trim();
    return [
      code.isEmpty ? 'no code' : code,
      name.isEmpty ? 'no name' : name,
    ].join(' ');
  }

  Widget _rowCard(EmployeeImportRow r) {
    final (label, color, icon) = _actionStyle[r.action] ?? _actionStyle['error']!;
    final pending = _pendingOf(r);
    final fieldIssues = r.fields;
    final v = r.values;
    final name = (v['name'] ?? '').trim();
    final code = (v['emp_code'] ?? '').trim();
    final hasWarnOnly = pending.isNotEmpty && pending.every((i) => i.isWarn);
    final hasBorder = pending.isNotEmpty;

    return Opacity(
      opacity: r.skipped ? 0.55 : 1,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: hasBorder
              ? Border.all(color: (pending.any((i) => i.isError) ? AppColors.error : AppColors.warning).withValues(alpha: 0.5))
              : null,
        ),
        child: AppCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(11)),
                    child: Icon(icon, size: 18, color: color),
                  ),
                  12.hGap,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name.isEmpty ? 'Full Name missing' : name,
                          style: AppTextStyles.body.copyWith(
                            fontWeight: FontWeight.w700,
                            color: name.isEmpty && fieldIssues.containsKey('name') ? AppColors.error : null,
                          ),
                        ),
                        Text(
                          '${code.isEmpty ? 'No Employee Code' : code}  |  row ${r.row}',
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 11.5,
                            color: code.isEmpty ? AppColors.error : null,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Tag(r.reactivate && r.action == 'update' ? 'Restore' : label, color: color),
                ],
              ),
              10.vGap,
              _fieldGrid(r),
              for (final c in r.changes) ...[
                6.vGap,
                Text.rich(
                  TextSpan(
                    style: AppTextStyles.caption,
                    children: [
                      TextSpan(text: '${c.label}: ', style: const TextStyle(fontWeight: FontWeight.w700)),
                      TextSpan(
                        text: c.from.isEmpty ? '(empty)' : c.from,
                        style: const TextStyle(decoration: TextDecoration.lineThrough),
                      ),
                      const TextSpan(text: '  ->  '),
                      TextSpan(text: c.to, style: const TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
              ],
              if (!r.skipped)
                for (final i in r.issues)
                  i.isWarn && _kept.contains('${r.row}|${i.code}')
                      ? IssueLine(ImportIssue('info', '${i.text} (kept as is)', i.code))
                      : IssueLine(i),
              10.vGap,
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (!r.skipped)
                    _miniButton(
                      pending.any((i) => i.isError) ? 'Fix' : 'Edit',
                      Iconsax.edit_2_copy,
                      pending.any((i) => i.isError) ? AppColors.error : AppColors.primary,
                      () => _edit(r),
                      filled: pending.any((i) => i.isError),
                    ),
                  if (hasWarnOnly) _miniButton('Keep as is', Iconsax.tick_square_copy, AppColors.warning, () => _keep(r)),
                  _miniButton(
                    r.skipped ? 'Undo skip' : 'Skip row',
                    r.skipped ? Iconsax.undo_copy : Iconsax.minus_cirlce_copy,
                    AppColors.textSecondary,
                    _busy ? null : () => _skip(r, !r.skipped),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// All columns of the row: value, or what is wrong ("Missing", "Not valid").
  Widget _fieldGrid(EmployeeImportRow r) {
    final v = r.values;
    final issues = r.fields;
    final shown = _p.fields.where((f) {
      final value = (v[f.name] ?? '').trim();
      return f.required || value.isNotEmpty || issues.containsKey(f.name);
    }).toList();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(AppRadius.sm)),
      child: Column(
        children: [
          for (final f in shown) _fieldLine(f, (v[f.name] ?? '').trim(), r.skipped ? null : issues[f.name]),
        ],
      ),
    );
  }

  Widget _fieldLine(ImportField f, String value, FieldIssue? issue) {
    final color = issue == null ? null : (issue.isError ? AppColors.error : AppColors.warning);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 104,
            child: Text(
              '${f.label}${f.required ? ' *' : ''}',
              style: AppTextStyles.caption.copyWith(fontSize: 11.5, color: color),
            ),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? (issue != null ? '' : '-') : value,
              style: AppTextStyles.caption.copyWith(
                fontSize: 12,
                color: color ?? AppColors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (issue != null)
            Container(
              margin: const EdgeInsets.only(left: 6),
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: color!.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(AppRadius.pill),
              ),
              child: Text(issue.short, style: AppTextStyles.caption.copyWith(color: color, fontSize: 10.5, fontWeight: FontWeight.w800)),
            ),
        ],
      ),
    );
  }

  Widget _miniButton(String label, IconData icon, Color color, VoidCallback? onTap, {bool filled = false}) => Material(
    color: filled ? color : color.withValues(alpha: 0.1),
    borderRadius: BorderRadius.circular(AppRadius.pill),
    child: InkWell(
      borderRadius: BorderRadius.circular(AppRadius.pill),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: filled ? Colors.white : color),
            6.hGap,
            Text(label, style: AppTextStyles.caption.copyWith(color: filled ? Colors.white : color, fontWeight: FontWeight.w800)),
          ],
        ),
      ),
    ),
  );

  Widget _bottomBar() {
    final n = _pendingCount;
    final label = _p.overLimit
        ? 'Over plan limit'
        : n > 0
        ? 'Fix $n issue${n == 1 ? '' : 's'} to import'
        : _toImport == 0
        ? 'Nothing to import'
        : 'Import $_toImport employee${_toImport == 1 ? '' : 's'}';
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(AppSpacing.md, 10, AppSpacing.md, 10),
        decoration: const BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: ElevatedButton.icon(
          onPressed: _busy || !_canImport ? null : _confirm,
          icon: Icon(_canImport ? Iconsax.document_upload_copy : Iconsax.lock_1_copy, size: 18),
          label: Text(label),
        ),
      ),
    );
  }
}

/// Edit one row's cells. Pops only the changed values.
class _RowEditor extends StatefulWidget {
  const _RowEditor({required this.row, required this.fields});
  final EmployeeImportRow row;
  final List<ImportField> fields;

  @override
  State<_RowEditor> createState() => _RowEditorState();
}

class _RowEditorState extends State<_RowEditor> {
  late final Map<String, TextEditingController> _c;
  late final Map<String, String> _start;

  static final _iso = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

  @override
  void initState() {
    super.initState();
    final v = widget.row.values;
    _start = {
      for (final f in widget.fields)
        f.name: () {
          final value = (v[f.name] ?? '').trim();
          final m = f.name == 'joining_date' ? _iso.firstMatch(value) : null;
          return m == null ? value : '${m[3]}-${m[2]}-${m[1]}';
        }(),
    };
    _c = {for (final e in _start.entries) e.key: TextEditingController(text: e.value)};
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    final changed = <String, String>{
      for (final e in _c.entries)
        if (e.value.text.trim() != _start[e.key]) e.key: e.value.text.trim(),
    };
    Navigator.pop(context, changed);
  }

  TextInputType _keyboard(String f) => switch (f) {
    'phone' => TextInputType.phone,
    'email' => TextInputType.emailAddress,
    'joining_date' => TextInputType.datetime,
    _ => TextInputType.text,
  };

  @override
  Widget build(BuildContext context) {
    final issues = widget.row.fields;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, 8, AppSpacing.md, AppSpacing.md),
            children: [
              const SheetGrabber(),
              10.vGap,
              Text('Fix row ${widget.row.row}', style: AppTextStyles.title),
              Text('Changes stay in this import only. The Excel file is not changed.', style: AppTextStyles.caption),
              if (widget.row.issues.isNotEmpty) ...[
                10.vGap,
                for (final i in widget.row.issues) IssueLine(i),
              ],
              AppSpacing.md.vGap,
              for (final f in widget.fields) ...[
                TextField(
                  controller: _c[f.name],
                  keyboardType: _keyboard(f.name),
                  textCapitalization: f.name == 'name' ? TextCapitalization.words : TextCapitalization.none,
                  decoration: InputDecoration(
                    labelText: '${f.label}${f.required ? ' *' : ''}',
                    hintText: f.name == 'joining_date' ? 'DD-MM-YYYY' : null,
                    errorText: issues[f.name]?.isError == true ? issues[f.name]!.text : null,
                    helperText: issues[f.name] != null && !issues[f.name]!.isError ? issues[f.name]!.text : null,
                    helperStyle: const TextStyle(color: AppColors.warning),
                  ),
                ),
                AppSpacing.sm.vGap,
              ],
              AppSpacing.sm.vGap,
              ElevatedButton(onPressed: _save, child: const Text('Save and check again')),
            ],
          ),
        ),
      ),
    );
  }
}
