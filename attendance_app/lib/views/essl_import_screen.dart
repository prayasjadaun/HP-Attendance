import 'package:file_picker/file_picker.dart';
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
import 'essl_import_preview_screen.dart';

/// eSSL / ZKTeco file -> preview screen (fix issues) -> attendance.
/// Pops `true` when something was saved.
class EsslImportScreen extends StatefulWidget {
  const EsslImportScreen({super.key, this.fileName, this.fileBytes});

  /// A file already chosen elsewhere (e.g. dropped into the employee import):
  /// it is checked right away.
  final String? fileName;
  final List<int>? fileBytes;

  @override
  State<EsslImportScreen> createState() => _EsslImportScreenState();
}

class _EsslImportScreenState extends State<EsslImportScreen> {
  final _api = ApiService.instance;
  Map<String, dynamic>? _result;
  bool _useDirection = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final name = widget.fileName, bytes = widget.fileBytes;
    if (name != null && bytes != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _open(name, bytes));
    }
  }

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
    final List<int> bytes;
    try {
      bytes = await file.xFile.readAsBytes();
    } catch (e) {
      if (mounted) context.showSnack('Could not read the file: $e', isError: true);
      return;
    }
    await _open(file.name, bytes);
  }

  Future<void> _open(String name, List<int> bytes) async {
    if (!mounted) return;
    setState(() => _busy = true);
    EsslPreview? preview;
    final mappings = <String, int>{};
    try {
      var p = await _api.previewEsslImport(name, bytes, useDirection: _useDirection);
      // Link device IDs whose name in the file matches an employee (checked on the preview).
      for (final u in p.unmatched) {
        if (u.suggested != null) mappings[u.externalId] = u.suggested!.id;
      }
      if (mappings.isNotEmpty) p = await _api.repreviewEssl(p.batchId, mappings);
      preview = p;
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    } catch (e) {
      if (mounted) context.showSnack('Could not read the file: $e', isError: true);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    final p = preview;
    if (p == null) return;
    if (mappings.isNotEmpty) {
      context.showSnack('${mappings.length} device ID${mappings.length == 1 ? '' : 's'} linked by name. Check them.');
    }
    // Step 2: the preview screen returns the result only after a real import.
    final result = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(builder: (_) => EsslImportPreviewScreen(preview: p, mappings: mappings)),
    );
    if (result != null && mounted) setState(() => _result = result);
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Import eSSL attendance'),
        leading: r != null
            ? IconButton(onPressed: () => Navigator.pop(context, true), icon: const Icon(Icons.close_rounded))
            : null,
      ),
      body: Column(
        children: [
          ImportSteps(current: r != null ? 2 : 0),
          Expanded(
            child: _busy
                ? const _Busy(message: 'Reading and checking punches...')
                : r != null
                ? _done(r)
                : _start(),
          ),
        ],
      ),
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
              'Upload the file from eTimeTrackLite or the machine. A preview shows every day with punch in, '
              'breaks and punch out, and what is wrong. Nothing is saved until all issues are fixed.',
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
