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
import '../widgets/import_widgets.dart';
import 'employee_import_preview_screen.dart';
import 'essl_import_screen.dart';

/// Excel -> preview screen (fix issues) -> import employees.
/// Pops `true` when something was saved.
class EmployeeImportScreen extends StatefulWidget {
  const EmployeeImportScreen({super.key});

  @override
  State<EmployeeImportScreen> createState() => _EmployeeImportScreenState();
}

class _EmployeeImportScreenState extends State<EmployeeImportScreen> {
  final _api = ApiService.instance;
  Map<String, dynamic>? _result;
  bool _busy = false;
  bool _downloading = false;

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
    EmployeeImportPreview? preview;
    List<int>? bytes;
    try {
      bytes = await file.xFile.readAsBytes();
      preview = await _api.previewEmployeeImport(file.name, bytes);
    } on ApiException catch (e) {
      if (mounted) setState(() => _busy = false);
      if (mounted && bytes != null && e.message.contains('Import eSSL attendance')) {
        await _offerEssl(file.name, bytes);
      } else if (mounted) {
        context.showSnack(e.message, isError: true);
      }
      return;
    } catch (e) {
      if (mounted) context.showSnack('Could not read the file: $e', isError: true);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    final p = preview;
    if (p == null) return;
    // Step 2: the preview screen returns the result only after a real import.
    final result = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(builder: (_) => EmployeeImportPreviewScreen(preview: p)),
    );
    if (result != null && mounted) setState(() => _result = result);
  }

  /// The chosen file is attendance, not employees: open it in the eSSL import.
  Future<void> _offerEssl(String name, List<int> bytes) async {
    final ok = await context.confirm(
      'This is an attendance file',
      '"$name" has Date / In Time columns, so it holds punches, not employees.\n'
          'Open it in Import eSSL attendance instead?',
      ok: 'Open eSSL import',
      icon: Iconsax.finger_scan_copy,
    );
    if (!ok || !mounted) return;
    final done = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => EsslImportScreen(fileName: name, fileBytes: bytes)),
    );
    if (mounted && done == true) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Import employees'),
        leading: r != null
            ? IconButton(onPressed: () => Navigator.pop(context, true), icon: const Icon(Icons.close_rounded))
            : null,
      ),
      body: Column(
        children: [
          ImportSteps(current: r != null ? 2 : 0),
          Expanded(
            child: _busy
                ? const LoadingBlock()
                : r != null
                ? _done(r)
                : _start(),
          ),
        ],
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
              'Fill an Excel sheet with your employees and upload it. A preview shows every row and '
              'what is missing. Nothing is saved until all issues are fixed.',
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
          _step(3, 'Upload, fix issues, import', 'Missing or wrong values are shown on each row.'),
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
