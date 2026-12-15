import 'package:file_picker/file_picker.dart';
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

/// eSSL / ZKTeco file -> day-by-day preview (in, breaks, out) -> attendance.
class EsslImportScreen extends StatefulWidget {
  const EsslImportScreen({super.key});

  @override
  State<EsslImportScreen> createState() => _EsslImportScreenState();
}

class _EsslImportScreenState extends State<EsslImportScreen> {
  final _api = ApiService.instance;
  EsslPreview? _preview;
  Map<String, dynamic>? _result;
  List<Employee>? _employees;
  final Map<String, int> _mappings = {}; // device id -> employee id
  final Set<String> _excluded = {}; // row keys the user unticked
  bool _useDirection = true;
  bool _replaceManual = false;
  bool _busy = false;
  bool _relinking = false;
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

  // ───────────────────────────────────────────────────── actions

  Future<void> _pick() async {
    final PlatformFile? file;
    try {
      // Any type: eSSL exports .xls / .xlsx / .csv and machines give .dat / .txt.
      file = await FilePicker.pickFile(type: FileType.any);
    } catch (e) {
      if (mounted) context.showSnack('Could not open the file: $e', isError: true);
      return;
    }
    if (file == null) return;
    setState(() => _busy = true);
    try {
      final bytes = await file.xFile.readAsBytes();
      var p = await _api.previewEsslImport(file.name, bytes, useDirection: _useDirection);
      final old = _preview;
      if (old != null) _api.cancelImport(old.batchId);
      _mappings.clear();
      _excluded.clear();
      _replaceManual = false;
      // Link device IDs whose name in the file matches an employee.
      final guesses = {for (final u in p.unmatched) if (u.suggested != null) u.externalId: u.suggested!.id};
      if (guesses.isNotEmpty) {
        _mappings.addAll(guesses);
        p = await _api.repreviewEssl(p.batchId, _mappings);
        if (mounted) {
          context.showSnack('${guesses.length} device ID${guesses.length == 1 ? '' : 's'} linked by name. Check below.');
        }
      }
      if (mounted) {
        setState(() {
          _preview = p;
          _result = null;
          _filter = 'all';
        });
      }
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    } catch (e) {
      if (mounted) context.showSnack('Could not read the file: $e', isError: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _link(EsslUnmatched u) async {
    final p = _preview;
    if (p == null) return;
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
          const SheetOption(label: 'Don\'t link', subtitle: 'Punches are kept, link later', value: -1, icon: Iconsax.link_2_copy, destructive: true),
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
      if (mounted) setState(() => _preview = next);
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
    final p = _preview;
    if (p == null) return;
    final rows = p.rows;
    final days = rows.where((r) => _included(r) && r.state != 'unmatched').length;
    final unlinked = rows.where((r) => _included(r) && r.state == 'unmatched').length;
    final ok = await context.confirm(
      'Add $days day${days == 1 ? '' : 's'} to attendance?',
      [
        'In, breaks and out are saved from the file.',
        if (_replaceManual) 'Days edited in the app will be replaced.',
        if (unlinked > 0) '$unlinked day${unlinked == 1 ? '' : 's'} without an employee are kept aside; link them later in Biometric devices.',
      ].join('\n'),
      ok: 'Import',
      icon: Iconsax.document_upload_copy,
    );
    if (!ok) return;
    // Rows that cannot be imported are left out on the server too.
    final exclude = [
      for (final r in rows)
        if (!_included(r)) r.key,
    ];
    setState(() => _busy = true);
    try {
      final r = await _api.confirmImport(p.batchId, {
        'exclude': exclude,
        'mappings': _mappings,
        'replace_manual': _replaceManual,
      });
      if (mounted) setState(() => _result = r);
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  void dispose() {
    final p = _preview;
    if (p != null && _result == null) _api.cancelImport(p.batchId);
    super.dispose();
  }

  // ───────────────────────────────────────────────────── build

  @override
  Widget build(BuildContext context) {
    final p = _preview;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Import eSSL attendance'),
        leading: _result != null
            ? IconButton(onPressed: () => Navigator.pop(context, true), icon: const Icon(Icons.close_rounded))
            : null,
      ),
      body: _busy && p == null
          ? const _Busy(message: 'Reading punches...')
          : _result != null
          ? _done(_result!)
          : p == null
          ? _start()
          : _previewView(p),
      bottomNavigationBar: p != null && _result == null ? _bottomBar(p) : null,
    );
  }

  // ───────────────────────────────────────────────────── step 1

  Widget _start() => ListView(
    padding: const EdgeInsets.all(AppSpacing.md),
    children: [
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(AppRadius.xl)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.25), borderRadius: BorderRadius.circular(15)),
              child: const Icon(Iconsax.finger_scan_copy, color: Colors.white),
            ),
            14.vGap,
            Text('Bring in punches from eSSL', style: AppTextStyles.title.copyWith(color: Colors.white)),
            4.vGap,
            Text(
              'Upload the file from eTimeTrackLite or the machine. You see every day with punch in, '
              'breaks and punch out before anything is saved.',
              style: AppTextStyles.caption.copyWith(color: AppColors.inkMuted),
            ),
          ],
        ),
      ),
      const SectionLabel('Which file?'),
      GroupedList(
        children: [
          _fileKind(Iconsax.document_text_copy, 'Attendance logs (best)',
              'eTimeTrackLite > Reports > Attendance Logs / Device Logs > export to Excel'),
          _fileKind(Iconsax.calendar_1_copy, 'Daily In / Out report',
              'One row per employee per day with In Time and Out Time'),
          _fileKind(Iconsax.cpu_copy, 'Machine file (attlog.dat)', 'Downloaded from the device on a USB stick'),
        ],
      ),
      AppSpacing.sm.vGap,
      AppCard(
        padding: const EdgeInsets.fromLTRB(16, 2, 8, 2),
        child: SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: Text('Use In / Out from the file', style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600)),
          subtitle: Text(
            'Off = the first punch is in, then break / back, the last is out. '
            'Turn off if people press the wrong key on the machine.',
            style: AppTextStyles.caption,
          ),
          value: _useDirection,
          activeTrackColor: AppColors.primary,
          onChanged: (v) => setState(() => _useDirection = v),
        ),
      ),
      AppSpacing.lg.vGap,
      ElevatedButton.icon(
        onPressed: _busy ? null : _pick,
        icon: const Icon(Iconsax.folder_open_copy, size: 18),
        label: const Text('Choose file'),
      ),
      AppSpacing.sm.vGap,
      Text('.xls, .xlsx, .csv, .txt or .dat', style: AppTextStyles.caption, textAlign: TextAlign.center),
    ],
  );

  Widget _fileKind(IconData icon, String title, String sub) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: 12),
    child: Row(
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(10)),
          child: Icon(icon, size: 18, color: AppColors.primary),
        ),
        14.hGap,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700)),
              Text(sub, style: AppTextStyles.caption.copyWith(fontSize: 11.5)),
            ],
          ),
        ),
      ],
    ),
  );

  // ───────────────────────────────────────────────────── step 2: preview

  List<EsslDayRow> _visible(EsslPreview p) {
    final q = _search.trim().toLowerCase();
    return p.rows.where((r) {
      final okFilter = switch (_filter) {
        'all' => true,
        'problems' => const {'unmatched', 'manual', 'leave', 'inactive'}.contains(r.state),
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
                  onPressed: _busy ? null : _pick,
                  child: const Text('Change', style: TextStyle(color: AppColors.inkMuted)),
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
      if (p.warnings.isNotEmpty) ...[
        AppSpacing.sm.vGap,
        _warnings(p.warnings),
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
      AppSpacing.md.vGap,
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

  Widget _heroStat(String value, String label) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value, style: AppTextStyles.heading.copyWith(color: Colors.white, fontSize: 22)),
        Text(label, style: AppTextStyles.caption.copyWith(color: AppColors.inkMuted, fontSize: 11)),
      ],
    ),
  );

  Widget _warnings(List<String> w) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.warning.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(AppRadius.md),
      border: Border.all(color: AppColors.warning.withValues(alpha: 0.3)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('${w.length} line${w.length == 1 ? '' : 's'} skipped',
            style: AppTextStyles.caption.copyWith(color: AppColors.warning, fontWeight: FontWeight.w800)),
        for (final line in w.take(4)) Text(line, style: AppTextStyles.caption.copyWith(fontSize: 11)),
        if (w.length > 4) Text('...and ${w.length - 4} more', style: AppTextStyles.caption.copyWith(fontSize: 11)),
      ],
    ),
  );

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
            'These IDs on the machine match no employee. Linking saves the ID as the employee\'s Biometric ID.',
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
              child: Text(allOn ? 'Untick day' : 'Tick day', style: const TextStyle(fontSize: 12)),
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
      child: AppCard(
        padding: const EdgeInsets.fromLTRB(4, 8, 12, 8),
        onTap: () => _details(r),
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
                  if (r.state != 'new' && r.state != 'unmatched' || r.state == 'unmatched') ...[
                    4.vGap,
                    Wrap(
                      spacing: 6,
                      children: [
                        if (r.state != 'new') Tag(stateLabel, color: stateColor),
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
    );
  }

  String _existingLine(Map<String, dynamic> e) {
    String t(String? v) => v == null ? '--' : Fmt.hm24(DateTime.parse(v).toLocal());
    if (e['leave_code'] != null && e['punch_in'] == null) return '${e['leave_code']} leave';
    if (e['punch_in'] == null) return StatusStyle.of('${e['status']}').label;
    return '${t(e['punch_in'])} - ${t(e['punch_out'])}';
  }

  Future<void> _details(EsslDayRow r) async {
    final res = r.result;
    await showModalBottomSheet<void>(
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
              const SectionLabel('Punches in the file'),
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
  }

  Widget _bottomBar(EsslPreview p) {
    final days = p.rows.where((r) => _included(r) && r.state != 'unmatched').length;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(AppSpacing.md, 10, AppSpacing.md, 10),
        decoration: const BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: ElevatedButton(
          onPressed: _busy || _relinking || days == 0 ? null : _confirm,
          child: _busy
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : Text(days == 0 ? 'Nothing to import' : 'Import $days day${days == 1 ? '' : 's'}'),
        ),
      ),
    );
  }

  // ───────────────────────────────────────────────────── step 3: done

  Widget _done(Map<String, dynamic> r) => ListView(
    padding: const EdgeInsets.all(AppSpacing.lg),
    children: [
      AppSpacing.xl.vGap,
      Center(
        child: Container(
          width: 76,
          height: 76,
          decoration: BoxDecoration(color: AppColors.success.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(24)),
          child: const Icon(Iconsax.tick_circle_copy, size: 38, color: AppColors.success),
        ),
      ),
      AppSpacing.md.vGap,
      Text('Attendance imported', style: AppTextStyles.heading, textAlign: TextAlign.center),
      4.vGap,
      Text('Open Today or any employee to see the days.', style: AppTextStyles.caption, textAlign: TextAlign.center),
      AppSpacing.lg.vGap,
      GroupedList(
        children: [
          GroupedTile(icon: Iconsax.calendar_tick_copy, iconColor: AppColors.success, title: 'Days updated', value: '${r['days_updated'] ?? 0}'),
          GroupedTile(icon: Iconsax.finger_scan_copy, title: 'New punches saved', value: '${r['new_punches'] ?? 0}'),
          if ((r['manual_replaced'] ?? 0) > 0)
            GroupedTile(icon: Iconsax.edit_2_copy, iconColor: AppColors.warning, title: 'App days replaced', value: '${r['manual_replaced']}'),
          if ((r['not_linked'] ?? 0) > 0)
            GroupedTile(
              icon: Iconsax.user_search_copy,
              iconColor: AppColors.error,
              title: 'Punches not linked',
              subtitle: 'Link them in Settings > Biometric devices',
              value: '${r['not_linked']}',
            ),
        ],
      ),
      AppSpacing.lg.vGap,
      ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('Done')),
    ],
  );
}

class _Busy extends StatelessWidget {
  const _Busy({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const CircularProgressIndicator(strokeWidth: 2.5, color: AppColors.primary),
        AppSpacing.md.vGap,
        Text(message, style: AppTextStyles.caption),
      ],
    ),
  );
}
