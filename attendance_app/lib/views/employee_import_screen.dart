import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../core/ui.dart';
import '../models/import_models.dart';
import '../services/api_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../widgets/common.dart';

/// Excel -> preview -> import employees. Pops `true` when something was saved.
class EmployeeImportScreen extends StatefulWidget {
  const EmployeeImportScreen({super.key});

  @override
  State<EmployeeImportScreen> createState() => _EmployeeImportScreenState();
}

class _EmployeeImportScreenState extends State<EmployeeImportScreen> {
  final _api = ApiService.instance;
  EmployeeImportPreview? _preview;
  Map<String, dynamic>? _result;
  bool _busy = false;
  bool _downloading = false;
  bool _updateExisting = true;
  String _filter = 'all';

  static const _actionStyle = {
    'create': ('New', AppColors.success, Iconsax.user_add_copy),
    'update': ('Update', AppColors.primary, Iconsax.user_edit_copy),
    'same': ('No change', AppColors.weeklyOff, Iconsax.user_tick_copy),
    'error': ('Fix needed', AppColors.error, Iconsax.danger_copy),
  };

  Future<void> _template() async {
    setState(() => _downloading = true);
    final box = context.findRenderObject() as RenderBox?;
    try {
      final file = await _api.downloadEmployeeTemplate();
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          subject: 'Employees template',
          sharePositionOrigin: box == null ? null : Rect.fromLTWH(0, 0, box.size.width, 100),
        ),
      );
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    } catch (e) {
      if (mounted) context.showSnack('Could not get the template: $e', isError: true);
    }
    if (mounted) setState(() => _downloading = false);
  }

  Future<void> _pick() async {
    final PlatformFile? file;
    try {
      file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['xlsx', 'xls', 'csv']);
    } catch (e) {
      if (mounted) context.showSnack('Could not open the file: $e', isError: true);
      return;
    }
    if (file == null) return;
    setState(() => _busy = true);
    try {
      final bytes = await file.xFile.readAsBytes();
      final p = await _api.previewEmployeeImport(file.name, bytes);
      final old = _preview;
      if (old != null) _api.cancelImport(old.batchId);
      if (mounted) {
        setState(() {
          _preview = p;
          _result = null;
          _filter = p.count('error') > 0 ? 'error' : 'all';
        });
      }
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    } catch (e) {
      if (mounted) context.showSnack('Could not read the file: $e', isError: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  int get _toImport {
    final p = _preview;
    if (p == null) return 0;
    return p.count('create') + (_updateExisting ? p.count('update') : 0);
  }

  Future<void> _confirm() async {
    final p = _preview;
    if (p == null) return;
    final errors = p.count('error');
    final ok = await context.confirm(
      'Import $_toImport employee${_toImport == 1 ? '' : 's'}?',
      errors > 0 ? '$errors row${errors == 1 ? '' : 's'} with problems will be skipped.' : 'This saves them right away.',
      ok: 'Import',
      icon: Iconsax.document_upload_copy,
    );
    if (!ok) return;
    setState(() => _busy = true);
    try {
      final r = await _api.confirmImport(p.batchId, {'update_existing': _updateExisting});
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

  @override
  Widget build(BuildContext context) {
    final p = _preview;
    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {},
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Import employees'),
          leading: _result != null
              ? IconButton(onPressed: () => Navigator.pop(context, true), icon: const Icon(Icons.close_rounded))
              : null,
        ),
        body: _busy && p == null
            ? const LoadingBlock()
            : _result != null
            ? _done(_result!)
            : p == null
            ? _start()
            : _previewView(p),
        bottomNavigationBar: p != null && _result == null ? _bottomBar(p) : null,
      ),
    );
  }

  // ─────────────────────────────────────────────── step 1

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
              decoration: BoxDecoration(color: AppColors.success.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(15)),
              child: const Icon(Iconsax.document_upload_copy, color: AppColors.success),
            ),
            14.vGap,
            Text('Add your whole team at once', style: AppTextStyles.title.copyWith(color: Colors.white)),
            4.vGap,
            Text(
              'Fill an Excel sheet with your employees and import it. You see every row before anything is saved.',
              style: AppTextStyles.caption.copyWith(color: AppColors.inkMuted),
            ),
          ],
        ),
      ),
      const SectionLabel('How it works'),
      GroupedList(
        children: [
          _step(1, 'Download the template', 'Employee Code and Full Name are required.'),
          _step(2, 'Fill it in Excel / Google Sheets', 'Add Biometric ID to link the eSSL machine.'),
          _step(3, 'Upload and check the preview', 'Existing codes are updated, new ones added.'),
        ],
      ),
      AppSpacing.lg.vGap,
      OutlinedButton.icon(
        onPressed: _downloading ? null : _template,
        icon: _downloading
            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Iconsax.document_download_copy, size: 18),
        label: const Text('Download template'),
      ),
      AppSpacing.sm.vGap,
      ElevatedButton.icon(
        onPressed: _busy ? null : _pick,
        icon: const Icon(Iconsax.folder_open_copy, size: 18),
        label: const Text('Choose Excel file'),
      ),
      AppSpacing.sm.vGap,
      Text('.xlsx, .xls or .csv', style: AppTextStyles.caption, textAlign: TextAlign.center),
    ],
  );

  Widget _step(int n, String title, String sub) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: 12),
    child: Row(
      children: [
        Container(
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(10)),
          child: Text('$n', style: AppTextStyles.body.copyWith(color: AppColors.primary, fontWeight: FontWeight.w800)),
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

  // ─────────────────────────────────────────────── step 2: preview

  Widget _previewView(EmployeeImportPreview p) {
    final rows = p.rows.where((r) => _filter == 'all' || r.action == _filter).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.xl),
      children: [
        AppCard(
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
                    Text('${p.rows.length} rows found', style: AppTextStyles.caption),
                  ],
                ),
              ),
              TextButton(onPressed: _busy ? null : _pick, child: const Text('Change')),
            ],
          ),
        ),
        if (p.overLimit) ...[
          AppSpacing.sm.vGap,
          _banner(
            'Your plan allows ${p.planLimit} active employees (you have ${p.activeEmployees}). '
            'Remove some rows or upgrade the plan to import.',
            AppColors.error,
            Iconsax.danger_copy,
          ),
        ],
        AppSpacing.md.vGap,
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
              for (final a in ['create', 'update', 'same', 'error'])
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
        if (p.count('update') > 0) ...[
          AppSpacing.sm.vGap,
          AppCard(
            padding: const EdgeInsets.fromLTRB(16, 2, 8, 2),
            child: SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: Text('Update existing employees', style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600)),
              subtitle: Text('Off = only add new codes', style: AppTextStyles.caption),
              value: _updateExisting,
              activeTrackColor: AppColors.primary,
              onChanged: (v) => setState(() => _updateExisting = v),
            ),
          ),
        ],
        AppSpacing.sm.vGap,
        if (rows.isEmpty)
          const EmptyState(icon: Iconsax.document_text_copy, title: 'Nothing here')
        else
          for (final r in rows) ...[_rowCard(r), AppSpacing.sm.vGap],
      ],
    );
  }

  Widget _rowCard(EmployeeImportRow r) {
    final (label, color, icon) = _actionStyle[r.action] ?? _actionStyle['error']!;
    final d = r.data;
    final details = [
      if ('${d['designation'] ?? ''}'.isNotEmpty) d['designation'],
      if ('${d['department'] ?? ''}'.isNotEmpty) d['department'],
      if ('${d['biometric_id'] ?? ''}'.isNotEmpty) 'Device ID ${d['biometric_id']}',
    ].join('  |  ');
    return AppCard(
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
                    Text(r.name.isEmpty ? '(no name)' : r.name, style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700)),
                    Text(
                      [if (r.code.isNotEmpty) r.code, 'row ${r.row}'].join('  |  '),
                      style: AppTextStyles.caption.copyWith(fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              Tag(r.reactivate ? 'Restore' : label, color: color),
            ],
          ),
          if (details.isNotEmpty && r.action == 'create') ...[
            8.vGap,
            Text(details, style: AppTextStyles.caption),
          ],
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
          for (final e in r.errors) ...[
            6.vGap,
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: Icon(Iconsax.info_circle_copy, size: 13, color: AppColors.error),
                ),
                6.hGap,
                Expanded(child: Text(e, style: AppTextStyles.caption.copyWith(color: AppColors.error))),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _banner(String text, Color color, IconData icon) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(AppRadius.md),
      border: Border.all(color: color.withValues(alpha: 0.25)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: color),
        10.hGap,
        Expanded(child: Text(text, style: AppTextStyles.caption.copyWith(color: color, fontWeight: FontWeight.w600))),
      ],
    ),
  );

  Widget _bottomBar(EmployeeImportPreview p) {
    final n = _toImport;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(AppSpacing.md, 10, AppSpacing.md, 10),
        decoration: const BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: ElevatedButton(
          onPressed: _busy || n == 0 || p.overLimit ? null : _confirm,
          child: _busy
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : Text(n == 0 ? 'Nothing to import' : 'Import $n employee${n == 1 ? '' : 's'}'),
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────── step 3: done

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
      Text('Import done', style: AppTextStyles.heading, textAlign: TextAlign.center),
      AppSpacing.lg.vGap,
      GroupedList(
        children: [
          GroupedTile(icon: Iconsax.user_add_copy, iconColor: AppColors.success, title: 'Added', value: '${r['created'] ?? 0}'),
          GroupedTile(icon: Iconsax.user_edit_copy, title: 'Updated', value: '${r['updated'] ?? 0}'),
          GroupedTile(icon: Iconsax.user_minus_copy, iconColor: AppColors.weeklyOff, title: 'Skipped', value: '${r['skipped'] ?? 0}'),
        ],
      ),
      AppSpacing.lg.vGap,
      ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('Done')),
    ],
  );
}
