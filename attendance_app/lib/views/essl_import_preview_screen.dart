import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../core/formatters.dart';
import '../core/ui.dart';
import '../models/import_models.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../widgets/app_action_sheet.dart';
import '../widgets/common.dart';
import '../widgets/import_widgets.dart';
import '../widgets/pickers.dart';

/// Step 2 of the eSSL import: every day with in / breaks / out and what is wrong.
/// Import stays locked until each issue is fixed, skipped or kept on purpose.
/// Pops the server's result map after a successful import, else null.
class EsslImportPreviewScreen extends StatefulWidget {
  const EsslImportPreviewScreen({super.key, required this.preview, this.mappings = const {}});
  final EsslPreview preview;

  /// Device IDs already linked by name (device id -> employee id).
  final Map<String, int> mappings;

  @override
  State<EsslImportPreviewScreen> createState() => _EsslImportPreviewScreenState();
}

class _EsslImportPreviewScreenState extends State<EsslImportPreviewScreen> {
  final _api = ApiService.instance;
  late EsslPreview _p = widget.preview;
  late final Map<String, int> _mappings = {...widget.mappings}; // device id -> employee id
  final Set<String> _excluded = {}; // day keys the user skipped
  /// Warnings kept on purpose: "day key|code", or 'file' for unreadable lines.
  final Set<String> _kept = {};
  List<Employee>? _employees;
  bool _replaceManual = false;
  bool _busy = false;
  bool _relinking = false;
  bool _imported = false;
  String _filter = 'all';
  String _search = '';

  static const _states = {
    'new': ('New', AppColors.success),
    'update': ('Update', AppColors.primary),
    'same': ('No change', AppColors.weeklyOff),
    'manual': ('Edited in app', AppColors.warning),
    'leave': ('On leave', AppColors.leave),
    'unmatched': ('Not linked', AppColors.error),
    'inactive': ('Inactive', AppColors.weeklyOff),
  };

  static const _warnTitles = {
    'no_out': 'No punch out',
    'open_break': 'Break not ended',
    'long_day': 'Very long day',
  };

  // ───────────────────────────────────────────── what still blocks the import

  /// Errors and warnings of a day that will be imported and are not kept.
  List<ImportIssue> _pendingOf(EsslDayRow r) {
    if (!_included(r)) return const [];
    return [
      for (final i in r.issues)
        if (i.isError || (i.isWarn && !_kept.contains('${r.key}|${i.code}'))) i,
    ];
  }

  int get _pendingRows => _p.rows.where((r) => _pendingOf(r).isNotEmpty).length;

  int get _pendingCount =>
      _p.rows.fold(0, (n, r) => n + _pendingOf(r).length) + (_kept.contains('file') ? 0 : _p.warnings.length);

  int get _days => _p.rows.where((r) => _included(r) && r.state != 'unmatched').length;

  bool get _canImportAll => _pendingCount == 0 && _days > 0;

  void _keepAll(String code) => setState(() {
    for (final r in _p.rows) {
      for (final i in _pendingOf(r)) {
        if (i.code == code) _kept.add('${r.key}|${i.code}');
      }
    }
  });

  Future<void> _sendDayEdits(Map<String, List<Map<String, String>>?> edits) async {
    setState(() => _relinking = true);
    try {
      final next = await _api.repreviewEssl(_p.batchId, _mappings, dayEdits: edits);
      if (mounted) setState(() => _p = next);
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
    if (mounted) setState(() => _relinking = false);
  }

  Future<void> _editDay(EsslDayRow r) async {
    final punches = await Navigator.push<List<FilePunch>>(
      context,
      MaterialPageRoute(builder: (_) => _DayEditor(row: r), fullscreenDialog: true),
    );
    if (punches == null || !mounted) return;
    String iso(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}'
        'T${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}:00';
    await _sendDayEdits({
      r.key: [for (final x in punches) {'at': iso(x.at), 'type': x.type}],
    });
    if (!mounted) return;
    final now = _p.rows.where((x) => x.key == r.key).firstOrNull;
    if (now != null && _pendingOf(now).isEmpty) context.showSnack('Day fixed');
  }

  Future<void> _link(EsslUnmatched u) async {
    final p = _p;
    try {
      _employees ??= await _api.employees();
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
      return;
    }
    if (!mounted) return;
    final taken = {for (final e in _mappings.entries) if (e.key != u.externalId) e.value};
    final list = [..._employees!]..sort((a, b) => a.name.compareTo(b.name));
    final choice = await showAppActionSheet<int>(
      context,
      title: 'Who is device ID ${u.externalId}?',
      message: [
        if (u.nameInFile.isNotEmpty) 'Name in file: ${u.nameInFile}',
        '${u.punches} punches on ${u.days} day${u.days == 1 ? '' : 's'}',
      ].join('  |  '),
      options: [
        if (_mappings.containsKey(u.externalId))
          const SheetOption(label: 'Don\'t link', subtitle: 'Then skip its days to import', value: -1, icon: Iconsax.link_2_copy, destructive: true),
        for (final e in list)
          if (!taken.contains(e.id))
            SheetOption(
              label: e.name,
              subtitle: e.biometricId.isEmpty ? e.empCode : '${e.empCode}  |  device ID ${e.biometricId}',
              value: e.id,
              icon: Iconsax.user_copy,
              selected: _mappings[u.externalId] == e.id,
            ),
      ],
    );
    if (choice == null) return;
    setState(() {
      if (choice == -1) {
        _mappings.remove(u.externalId);
      } else {
        _mappings[u.externalId] = choice;
      }
      _relinking = true;
    });
    try {
      final next = await _api.repreviewEssl(p.batchId, _mappings);
      if (mounted) setState(() => _p = next);
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
    if (mounted) setState(() => _relinking = false);
  }

  bool _canImport(EsslDayRow r) => switch (r.state) {
    'new' || 'update' || 'same' || 'unmatched' => true,
    'manual' => _replaceManual,
    _ => false,
  };

  bool _included(EsslDayRow r) => _canImport(r) && !_excluded.contains(r.key);

  void _toggle(EsslDayRow r) {
    if (!_canImport(r)) return;
    setState(() => _excluded.contains(r.key) ? _excluded.remove(r.key) : _excluded.add(r.key));
  }

  Future<void> _confirm() async {
    final p = _p;
    final days = _days;
    final ok = await context.confirm(
      'Add $days day${days == 1 ? '' : 's'} to attendance?',
      [
        'In, breaks and out are saved as shown.',
        if (_replaceManual) 'Days edited in the app will be replaced.',
        if (_excluded.isNotEmpty) '${_excluded.length} skipped day${_excluded.length == 1 ? '' : 's'} will not be imported.',
      ].join('\n'),
      ok: 'Import',
      icon: Iconsax.document_upload_copy,
    );
    if (!ok) return;
    // Days that are not imported are left out on the server too.
    final exclude = [
      for (final r in p.rows)
        if (!_included(r)) r.key,
    ];
    setState(() => _busy = true);
    try {
      final res = await _api.confirmImport(p.batchId, {
        'exclude': exclude,
        'mappings': _mappings,
        'replace_manual': _replaceManual,
      });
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

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Check attendance')),
    body: Column(
      children: [
        const ImportSteps(current: 1),
        Expanded(child: _previewView(_p)),
      ],
    ),
    bottomNavigationBar: _bottomBar(),
  );

  List<EsslDayRow> _visible(EsslPreview p) {
    final q = _search.trim().toLowerCase();
    return p.rows.where((r) {
      final okFilter = switch (_filter) {
        'all' => true,
        'issues' => _pendingOf(r).isNotEmpty,
        _ => r.state == _filter,
      };
      if (!okFilter) return false;
      if (q.isEmpty) return true;
      return r.title.toLowerCase().contains(q) ||
          r.externalId.toLowerCase().contains(q) ||
          (r.employee?.empCode.toLowerCase().contains(q) ?? false);
    }).toList();
  }

  Widget _previewView(EsslPreview p) {
    final rows = _visible(p);
    // Header items, then day groups (date header + rows).
    final items = <Object>[];
    DateTime? lastDate;
    for (final r in rows) {
      if (lastDate == null || !DateUtils.isSameDay(lastDate, r.date)) {
        items.add(r.date);
        lastDate = r.date;
      }
      items.add(r);
    }
    final head = _previewHeader(p);
    return Stack(
      children: [
        ListView.builder(
          padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.xl),
          itemCount: head.length + (items.isEmpty ? 1 : items.length),
          itemBuilder: (context, i) {
            if (i < head.length) return head[i];
            if (items.isEmpty) {
              return const EmptyState(icon: Iconsax.search_normal_copy, title: 'No days match');
            }
            final item = items[i - head.length];
            if (item is DateTime) return _dateHeader(item, rows.where((r) => DateUtils.isSameDay(r.date, item)));
            return Padding(padding: const EdgeInsets.only(bottom: 6), child: _dayTile(item as EsslDayRow));
          },
        ),
        if (_relinking)
          const Positioned(top: 0, left: 0, right: 0, child: LinearProgressIndicator(minHeight: 2, color: AppColors.primary)),
      ],
    );
  }

  List<Widget> _previewHeader(EsslPreview p) {
    final layout = switch (p.layout) {
      'logs' => 'Logs (one row per punch)',
      'daily' => 'Daily In / Out report',
      'attlog' => 'Machine file (attlog)',
      _ => p.layout,
    };
    final range = p.from == null
        ? ''
        : (DateUtils.isSameDay(p.from, p.to) ? Fmt.day(p.from!) : '${Fmt.shortDay(p.from!)} - ${Fmt.shortDay(p.to!)} ${p.to!.year}');
    return [
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(AppRadius.xl)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Iconsax.document_text_copy, color: Colors.white, size: 20),
                10.hGap,
                Expanded(
                  child: Text(p.fileName, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.body.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Change file', style: TextStyle(color: AppColors.inkMuted)),
                ),
              ],
            ),
            Text('$layout  |  $range', style: AppTextStyles.caption.copyWith(color: AppColors.inkMuted)),
            14.vGap,
            Row(
              children: [
                _heroStat('${p.count('employees')}', 'people'),
                _heroStat('${p.count('rows')}', 'days'),
                _heroStat('${p.count('punches')}', 'punches'),
              ],
            ),
          ],
        ),
      ),
      AppSpacing.sm.vGap,
      _statusBanner(),
      AppSpacing.sm.vGap,
      ImportValidationCard(checks: _checks(p)),
      if (_pendingCount > 0) ...[
        SectionLabel('Fix these first ($_pendingCount)'),
        _fixList(p),
      ],
      if (p.unmatched.isNotEmpty || _mappings.isNotEmpty) ...[
        const SectionLabel('Link device IDs'),
        _linkCard(p),
      ],
      if (p.count('manual') > 0) ...[
        AppSpacing.sm.vGap,
        AppCard(
          padding: const EdgeInsets.fromLTRB(16, 2, 8, 2),
          child: SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: Text(
              'Replace ${p.count('manual')} day${p.count('manual') == 1 ? '' : 's'} edited in the app',
              style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600),
            ),
            subtitle: Text('Off = keep what was marked in the app', style: AppTextStyles.caption),
            value: _replaceManual,
            activeTrackColor: AppColors.warning,
            onChanged: (v) => setState(() => _replaceManual = v),
          ),
        ),
      ],
      const SectionLabel('Preview, day by day'),
      TextField(
        onChanged: (v) => setState(() => _search = v),
        decoration: const InputDecoration(
          hintText: 'Search name, code or device ID',
          prefixIcon: Icon(Iconsax.search_normal_copy, size: 18),
          isDense: true,
        ),
      ),
      AppSpacing.sm.vGap,
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            FilterChipTile(
              value: '${p.count('rows')}',
              label: 'All',
              color: AppColors.textSecondary,
              selected: _filter == 'all',
              onTap: () => setState(() => _filter = 'all'),
            ),
            if (_pendingRows > 0) ...[
              8.hGap,
              FilterChipTile(
                value: '$_pendingRows',
                label: 'Issues',
                color: AppColors.error,
                selected: _filter == 'issues',
                onTap: () => setState(() => _filter = 'issues'),
              ),
            ],
            for (final s in _states.keys)
              if (p.count(s) > 0) ...[
                8.hGap,
                FilterChipTile(
                  value: '${p.count(s)}',
                  label: _states[s]!.$1,
                  color: _states[s]!.$2,
                  selected: _filter == s,
                  onTap: () => setState(() => _filter = s),
                ),
              ],
          ],
        ),
      ),
      AppSpacing.sm.vGap,
    ];
  }

  List<ImportCheck> _checks(EsslPreview p) {
    String n(int c, String one, [String? many]) => '$c ${c == 1 ? one : (many ?? '${one}s')}';
    final ready = p.rows.where((r) => _included(r) && r.state != 'unmatched').length;
    final manual = p.count('manual');
    final leave = p.count('leave');
    final inactive = p.count('inactive');
    final unmatched = p.unmatched.length;
    return [
      ImportCheck(
        p.count('punches') == 0 ? CheckLevel.fail : CheckLevel.pass,
        p.count('punches') == 0 ? 'No punches found in the file' : 'File read',
        '${n(p.count('punches'), 'punch', 'punches')} of ${n(p.count('employees'), 'person', 'people')} on ${n(p.count('rows'), 'day')}',
      ),
      if (p.warnings.isEmpty)
        const ImportCheck(CheckLevel.pass, 'Every line understood', 'Dates, times and IDs look right')
      else
        ImportCheck(
          _kept.contains('file') ? CheckLevel.pass : CheckLevel.fail,
          '${n(p.warnings.length, 'line')} could not be read',
          _kept.contains('file') ? 'You chose to leave them out.' : 'See the list below. Fix the file, or leave them out.',
        ),
      if (_pendingRows > 0)
        ImportCheck(
          CheckLevel.fail,
          '${n(_pendingRows, 'day')} to fix',
          'Missing punch out, open break, very long day, device ID not linked. Fix, skip or keep each one.',
        ),
      if (unmatched == 0)
        ImportCheck(
          CheckLevel.pass,
          'All device IDs matched',
          _mappings.isEmpty ? 'Every ID belongs to an employee' : '${n(_mappings.length, 'ID')} linked by you',
        )
      else
        ImportCheck(
          CheckLevel.fail,
          '${n(unmatched, 'device ID')} not linked',
          'Link each ID to an employee below, or skip its days.',
        ),
      if (manual > 0)
        ImportCheck(
          CheckLevel.warn,
          '${n(manual, 'day')} already marked in the app',
          _replaceManual ? 'They will be replaced by the file.' : 'They are kept as is. Use the switch below to replace.',
        ),
      if (leave > 0) ImportCheck(CheckLevel.pass, '${n(leave, 'day')} on full-day leave', 'Left out. Leave stays as it is.'),
      if (inactive > 0) ImportCheck(CheckLevel.pass, '${n(inactive, 'day')} of inactive employees', 'Left out.'),
      ImportCheck(
        ready == 0 ? CheckLevel.fail : CheckLevel.pass,
        ready == 0 ? 'Nothing to import yet' : 'Ready: ${n(ready, 'day')}',
        [
          if (p.count('new') > 0) '${p.count('new')} new',
          if (p.count('update') > 0) '${p.count('update')} change',
          if (p.count('same') > 0) '${p.count('same')} same as app',
          if (_excluded.isNotEmpty) '${_excluded.length} skipped by you',
          if (p.rows.any((r) => r.edited)) '${p.rows.where((r) => r.edited).length} fixed by you',
        ].join('  |  '),
      ),
    ];
  }

  Widget _heroStat(String value, String label) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value, style: AppTextStyles.heading.copyWith(color: Colors.white, fontSize: 22)),
        Text(label, style: AppTextStyles.caption.copyWith(color: AppColors.inkMuted, fontSize: 11)),
      ],
    ),
  );

  /// Every open problem with quick actions.
  Widget _fixList(EsslPreview p) {
    final warnCounts = <String, int>{};
    for (final r in p.rows) {
      for (final i in _pendingOf(r)) {
        if (i.isWarn) warnCounts[i.code] = (warnCounts[i.code] ?? 0) + 1;
      }
    }
    final entries = [
      if (!_kept.contains('file'))
        for (final w in p.warnings) IssueEntry('In the file', ImportIssue('error', w, 'file')),
      for (final r in p.rows)
        for (final i in _pendingOf(r))
          IssueEntry('${r.title}  |  ${Fmt.shortDay(r.date)}', i, onTap: () => _details(r.key)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        IssuesPanel(entries: entries, collapsedCount: 6),
        if (p.warnings.isNotEmpty && !_kept.contains('file'))
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: OutlinedButton.icon(
              onPressed: () => setState(() => _kept.add('file')),
              icon: const Icon(Iconsax.minus_cirlce_copy, size: 16),
              label: Text('Leave out ${p.warnings.length} unreadable line${p.warnings.length == 1 ? '' : 's'}'),
            ),
          ),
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

  Widget _statusBanner() {
    final n = _pendingCount;
    final (color, icon, text) = n > 0
        ? (AppColors.error, Iconsax.lock_1_copy,
            'Import is locked. $n issue${n == 1 ? '' : 's'} left: fix the day, skip it, or keep it as is.')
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

  Widget _linkCard(EsslPreview p) {
    // Unmatched IDs plus the ones linked here (they are matched now).
    final linkedIds = _mappings.keys.toSet();
    final unmatched = p.unmatched;
    final rowsById = <String, EsslDayRow>{};
    for (final r in p.rows) {
      rowsById.putIfAbsent(r.externalId, () => r);
    }
    final empName = {for (final e in _employees ?? <Employee>[]) e.id: e.name};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, right: 4, bottom: 8),
          child: Text(
            'These IDs on the machine match no employee. Link each one, or skip its days. '
            'Linking saves the ID as the employee\'s Biometric ID.',
            style: AppTextStyles.caption,
          ),
        ),
        GroupedList(
          children: [
            for (final id in linkedIds)
              GroupedTile(
                icon: Iconsax.link_21_copy,
                iconColor: AppColors.success,
                title: 'Device ID $id',
                subtitle: 'Linked to ${rowsById[id]?.employee?.name ?? empName[_mappings[id]] ?? 'employee'}'
                    '${(rowsById[id]?.nameInFile ?? '').isNotEmpty ? '  |  file: ${rowsById[id]!.nameInFile}' : ''}',
                trailing: const Icon(Iconsax.edit_2_copy, size: 16, color: AppColors.textSecondary),
                onTap: () => _link(EsslUnmatched({
                  'external_id': id,
                  'name_in_file': rowsById[id]?.nameInFile ?? '',
                  'punches': p.rows.where((r) => r.externalId == id).fold<int>(0, (n, r) => n + r.punches.length),
                  'days': p.rows.where((r) => r.externalId == id).length,
                })),
              ),
            for (final u in unmatched)
              GroupedTile(
                icon: Iconsax.user_search_copy,
                iconColor: AppColors.error,
                title: 'Device ID ${u.externalId}',
                subtitle: [
                  if (u.nameInFile.isNotEmpty) u.nameInFile,
                  '${u.days} day${u.days == 1 ? '' : 's'}',
                ].join('  |  '),
                trailing: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(AppRadius.pill)),
                  child: Text('Link', style: AppTextStyles.caption.copyWith(color: AppColors.primary, fontWeight: FontWeight.w800)),
                ),
                onTap: () => _link(u),
              ),
          ],
        ),
      ],
    );
  }

  Widget _dateHeader(DateTime d, Iterable<EsslDayRow> rows) {
    final importable = rows.where(_canImport).toList();
    final allOn = importable.isNotEmpty && importable.every((r) => !_excluded.contains(r.key));
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 6, left: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(Fmt.day(d).toUpperCase(), style: AppTextStyles.overline.copyWith(color: AppColors.textSecondary)),
          ),
          if (importable.isNotEmpty)
            TextButton(
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              onPressed: () => setState(() {
                for (final r in importable) {
                  allOn ? _excluded.add(r.key) : _excluded.remove(r.key);
                }
              }),
              child: Text(allOn ? 'Skip whole day' : 'Include whole day', style: const TextStyle(fontSize: 12)),
            ),
        ],
      ),
    );
  }

  Widget _dayTile(EsslDayRow r) {
    final res = r.result;
    final (stateLabel, stateColor) = _states[r.state] ?? ('', AppColors.weeklyOff);
    final can = _canImport(r);
    final on = _included(r);
    final pending = _pendingOf(r);
    final line = res == null
        ? '${r.punches.length} punch${r.punches.length == 1 ? '' : 'es'}: ${r.punches.map((x) => Fmt.hm24(x.at)).join(', ')}'
        : [
            'In ${res.punchIn == null ? '--' : Fmt.hm24(res.punchIn!)}',
            'Out ${res.punchOut == null ? '--' : Fmt.hm24(res.punchOut!)}',
            if (res.breakMinutes > 0) 'Break ${Fmt.minutes(res.breakMinutes)}',
            if (res.workedMinutes > 0) 'Worked ${Fmt.minutes(res.workedMinutes)}',
          ].join('  |  ');
    return Opacity(
      opacity: on || !can ? 1 : 0.55,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: pending.isEmpty
              ? null
              : Border.all(color: (pending.any((i) => i.isError) ? AppColors.error : AppColors.warning).withValues(alpha: 0.5)),
        ),
        child: AppCard(
        padding: const EdgeInsets.fromLTRB(4, 8, 12, 8),
        onTap: () => _details(r.key),
        child: Row(
          children: [
            Checkbox.adaptive(
              value: on,
              onChanged: can ? (_) => _toggle(r) : null,
              activeColor: AppColors.primary,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700)),
                      ),
                      6.hGap,
                      Text('#${r.externalId}', style: AppTextStyles.caption.copyWith(fontSize: 10.5)),
                    ],
                  ),
                  2.vGap,
                  Text(line, maxLines: 2, style: AppTextStyles.caption.copyWith(fontSize: 11.5)),
                  for (final i in pending.take(2)) IssueLine(i, dense: true),
                  if (pending.length > 2)
                    Text('+${pending.length - 2} more', style: AppTextStyles.caption.copyWith(fontSize: 10.5)),
                  if (r.state != 'new' || r.edited || pending.isNotEmpty) ...[
                    4.vGap,
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        if (r.state != 'new') Tag(stateLabel, color: stateColor),
                        if (r.edited) const Tag('Fixed by you', color: AppColors.success),
                        if (pending.isNotEmpty) Tag(on ? 'Tap to fix' : 'Skipped', color: AppColors.error),
                        if (r.state == 'manual' && r.existing != null)
                          Text(
                            'App: ${_existingLine(r.existing!)}',
                            style: AppTextStyles.caption.copyWith(fontSize: 10.5),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            if (res != null) StatusPill(res.status, dense: true),
          ],
        ),
      ),
      ),
    );
  }

  String _existingLine(Map<String, dynamic> e) {
    String t(String? v) => v == null ? '--' : Fmt.hm24(DateTime.parse(v).toLocal());
    if (e['leave_code'] != null && e['punch_in'] == null) return '${e['leave_code']} leave';
    if (e['punch_in'] == null) return StatusStyle.of('${e['status']}').label;
    return '${t(e['punch_in'])} - ${t(e['punch_out'])}';
  }

  /// Day sheet: what is wrong, how it will look, and the ways to fix it.
  Future<void> _details(String key) async {
    final r = _p.rows.where((x) => x.key == key).firstOrNull;
    if (r == null) return;
    final res = r.result;
    final pending = _pendingOf(r);
    final can = _canImport(r);
    final included = _included(r);
    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.background,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl))),
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.8),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, 8, AppSpacing.md, AppSpacing.lg),
            children: [
              const SheetGrabber(),
              8.vGap,
              Text(r.title, style: AppTextStyles.title),
              Text('${Fmt.day(r.date)}  |  device ID ${r.externalId}', style: AppTextStyles.caption),
              if (can) ...[
                AppSpacing.md.vGap,
                if (r.state == 'unmatched' && included)
                  ElevatedButton.icon(
                    onPressed: () => Navigator.pop(ctx, 'link'),
                    icon: const Icon(Iconsax.link_21_copy, size: 18),
                    label: Text('Link device ID ${r.externalId} to an employee'),
                  ),
                if (r.state != 'unmatched' && included)
                  ElevatedButton.icon(
                    onPressed: () => Navigator.pop(ctx, 'edit'),
                    icon: const Icon(Iconsax.edit_2_copy, size: 18),
                    label: Text(pending.isEmpty ? 'Edit punches' : 'Fix punches'),
                  ),
                AppSpacing.sm.vGap,
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(ctx, included ? 'skip' : 'include'),
                        child: Text(included ? 'Skip this day' : 'Include this day'),
                      ),
                    ),
                    if (included && pending.isNotEmpty && pending.every((i) => i.isWarn)) ...[
                      AppSpacing.sm.hGap,
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(ctx, 'keep'),
                          child: const Text('Keep as is'),
                        ),
                      ),
                    ],
                  ],
                ),
                if (r.edited)
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, 'undo'),
                    child: const Text('Undo my changes (use the file again)'),
                  ),
              ],
              if (r.issues.isNotEmpty) ...[
                const SectionLabel('Warnings & notes'),
                AppCard(
                  padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final i in r.issues)
                        i.isWarn && _kept.contains('${r.key}|${i.code}')
                            ? IssueLine(ImportIssue('info', '${i.text} (kept as is)', i.code))
                            : IssueLine(i),
                    ],
                  ),
                ),
              ],
              if (res != null) ...[
                const SectionLabel('After import'),
                AppCard(
                  child: Column(
                    children: [
                      InfoRow(icon: Iconsax.login_copy, label: 'Punch in', value: res.punchIn == null ? '--' : Fmt.time(res.punchIn)),
                      for (final b in res.breaks)
                        InfoRow(
                          icon: Iconsax.coffee_copy,
                          label: 'Break ${Fmt.hm24(b.start)} - ${b.end == null ? 'open' : Fmt.hm24(b.end!)}',
                          value: b.end == null ? 'open' : Fmt.minutes(b.minutes),
                        ),
                      InfoRow(icon: Iconsax.logout_copy, label: 'Punch out', value: res.punchOut == null ? '--' : Fmt.time(res.punchOut)),
                      const Divider(height: 16),
                      InfoRow(label: 'Worked', value: Fmt.minutes(res.workedMinutes)),
                      if (res.lateMinutes > 0) InfoRow(label: 'Late by', value: Fmt.minutes(res.lateMinutes), color: AppColors.late),
                      if (res.overtimeMinutes > 0) InfoRow(label: 'Overtime', value: Fmt.minutes(res.overtimeMinutes), color: AppColors.success),
                      InfoRow(label: 'Status', value: StatusStyle.of(res.status).label, color: StatusStyle.of(res.status).color),
                    ],
                  ),
                ),
              ],
              if (r.existing != null) ...[
                const SectionLabel('In the app now'),
                AppCard(
                  child: Column(
                    children: [
                      InfoRow(label: 'Record', value: _existingLine(r.existing!)),
                      InfoRow(label: 'Marked', value: r.existing!['source'] == 'device' ? 'by device' : 'in the app'),
                    ],
                  ),
                ),
              ],
              SectionLabel(r.edited ? 'Punches (fixed by you)' : 'Punches in the file'),
              GroupedList(
                indent: 16,
                children: [
                  for (final x in r.punches)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                      child: Row(
                        children: [
                          Text(Fmt.time(x.at), style: AppTextStyles.number.copyWith(fontSize: 14)),
                          const Spacer(),
                          Tag(x.label, color: AppColors.textSecondary),
                        ],
                      ),
                    ),
                ],
              ),
              if (r.state == 'manual')
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    'This day was marked in the app. Turn on "Replace days edited in the app" to use the file instead.',
                    style: AppTextStyles.caption.copyWith(color: AppColors.warning),
                  ),
                ),
              if (r.state == 'leave')
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    'Full-day leave on this date. Cancel the leave first if the person came to work.',
                    style: AppTextStyles.caption.copyWith(color: AppColors.leave),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (action == null || !mounted) return;
    switch (action) {
      case 'link':
        final u = _p.unmatched.where((u) => u.externalId == r.externalId).firstOrNull;
        if (u != null) await _link(u);
      case 'edit':
        await _editDay(r);
      case 'skip':
        setState(() => _excluded.add(r.key));
      case 'include':
        setState(() => _excluded.remove(r.key));
      case 'keep':
        setState(() {
          for (final i in pending) {
            _kept.add('${r.key}|${i.code}');
          }
        });
      case 'undo':
        await _sendDayEdits({r.key: null});
    }
  }

  Widget _bottomBar() {
    final n = _pendingCount;
    final days = _days;
    final label = n > 0
        ? 'Fix $n issue${n == 1 ? '' : 's'} to import'
        : days == 0
        ? 'Nothing to import'
        : 'Import $days day${days == 1 ? '' : 's'}';
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(AppSpacing.md, 10, AppSpacing.md, 10),
        decoration: const BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: ElevatedButton.icon(
          onPressed: _busy || _relinking || !_canImportAll ? null : _confirm,
          icon: _busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : Icon(_canImportAll ? Iconsax.document_upload_copy : Iconsax.lock_1_copy, size: 18),
          label: Text(label),
        ),
      ),
    );
  }
}

/// Fix the punches of one day: change times / kinds, add or remove punches.
/// Pops the new list (or null).
class _DayEditor extends StatefulWidget {
  const _DayEditor({required this.row});
  final EsslDayRow row;

  @override
  State<_DayEditor> createState() => _DayEditorState();
}

class _DayEditorState extends State<_DayEditor> {
  late final List<FilePunch> _punches = [...widget.row.punches]..sort((a, b) => a.at.compareTo(b.at));

  static const _types = [
    ('in', 'Punch in', Iconsax.login_copy),
    ('break_out', 'Break start', Iconsax.coffee_copy),
    ('break_in', 'Break end', Iconsax.refresh_left_square_copy),
    ('out', 'Punch out', Iconsax.logout_copy),
    ('unknown', 'Auto (by order)', Iconsax.finger_scan_copy),
  ];

  DateTime get _day => widget.row.date;

  Future<FilePunch?> _ask({FilePunch? current, String? suggestType}) async {
    final t = await context.pickTime(
      title: current == null ? 'Add punch' : 'Change time',
      initial: current == null ? const TimeOfDay(hour: 18, minute: 0) : TimeOfDay.fromDateTime(current.at),
      confirmLabel: 'Next',
    );
    if (t == null || !mounted) return null;
    final type = await showAppActionSheet<String>(
      context,
      title: 'What was this punch?',
      options: [
        for (final (v, label, icon) in _types)
          SheetOption(label: label, value: v, icon: icon, selected: (current?.type ?? suggestType) == v),
      ],
    );
    if (type == null) return null;
    return FilePunch(DateTime(_day.year, _day.month, _day.day, t.hour, t.minute), type);
  }

  Future<void> _add() async {
    final hasOut = _punches.any((p) => p.type == 'out');
    final p = await _ask(suggestType: hasOut ? 'break_in' : 'out');
    if (p != null) setState(() => _punches..add(p)..sort((a, b) => a.at.compareTo(b.at)));
  }

  Future<void> _change(int i) async {
    final p = await _ask(current: _punches[i]);
    if (p != null) {
      setState(() {
        _punches[i] = p;
        _punches.sort((a, b) => a.at.compareTo(b.at));
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.row;
    final problems = r.issues.where((i) => i.needsLook).toList();
    return Scaffold(
      appBar: AppBar(
        title: Text('Fix ${Fmt.shortDay(r.date)}'),
        leading: IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          Text(r.title, style: AppTextStyles.title),
          Text('${Fmt.day(r.date)}  |  device ID ${r.externalId}', style: AppTextStyles.caption),
          if (problems.isNotEmpty) ...[
            AppSpacing.sm.vGap,
            for (final i in problems) IssueLine(i),
          ],
          SectionLabel('Punches (${_punches.length})'),
          if (_punches.isEmpty)
            const EmptyState(icon: Iconsax.finger_scan_copy, title: 'No punches', message: 'Add at least one punch')
          else
            GroupedList(
              children: [
                for (var i = 0; i < _punches.length; i++)
                  InkWell(
                    onTap: () => _change(i),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
                      child: Row(
                        children: [
                          Text(Fmt.time(_punches[i].at), style: AppTextStyles.number.copyWith(fontSize: 15)),
                          12.hGap,
                          Tag(_punches[i].label, color: _punches[i].type == 'out' ? AppColors.primary : AppColors.textSecondary),
                          const Spacer(),
                          IconButton(
                            onPressed: () => setState(() => _punches.removeAt(i)),
                            icon: const Icon(Iconsax.trash_copy, size: 18, color: AppColors.error),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          AppSpacing.sm.vGap,
          OutlinedButton.icon(
            onPressed: _add,
            icon: const Icon(Iconsax.add_copy, size: 18),
            label: const Text('Add punch'),
          ),
          AppSpacing.sm.vGap,
          Text(
            'Tip: a missing punch out? Add a "Punch out" at the time they left. '
            'The file is not changed; this fix is only used for this import.',
            style: AppTextStyles.caption,
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.md, 8, AppSpacing.md, 10),
          child: ElevatedButton(
            onPressed: _punches.isEmpty ? null : () => Navigator.pop(context, _punches),
            child: const Text('Save and check again'),
          ),
        ),
      ),
    );
  }
}
