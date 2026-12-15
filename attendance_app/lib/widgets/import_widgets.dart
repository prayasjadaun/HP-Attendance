import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../models/import_models.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import 'common.dart';

/// 1 Choose file -> 2 Check -> 3 Import, shown at the top of import screens.
class ImportSteps extends StatelessWidget {
  const ImportSteps({super.key, required this.current});

  /// 0 = choose file, 1 = validate & preview, 2 = done.
  final int current;

  static const _labels = ['Choose file', 'Check & preview', 'Imported'];

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(AppSpacing.md, 10, AppSpacing.md, 12),
    color: AppColors.surface,
    child: Row(
      children: [
        for (var i = 0; i < _labels.length; i++) ...[
          if (i > 0)
            Expanded(
              child: Container(
                height: 2,
                margin: const EdgeInsets.only(bottom: 16, left: 4, right: 4),
                color: i <= current ? AppColors.primary : AppColors.border,
              ),
            ),
          _dot(i),
        ],
      ],
    ),
  );

  Widget _dot(int i) {
    final done = i < current || current == 2;
    final active = i == current;
    final color = done || active ? AppColors.primary : AppColors.textSecondary;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: done ? AppColors.primary : (active ? AppColors.primarySoft : AppColors.background),
            shape: BoxShape.circle,
            border: Border.all(color: done || active ? AppColors.primary : AppColors.border),
          ),
          child: done
              ? const Icon(Icons.check_rounded, size: 14, color: Colors.white)
              : Text('${i + 1}', style: AppTextStyles.caption.copyWith(color: color, fontWeight: FontWeight.w800, fontSize: 11)),
        ),
        4.vGap,
        Text(
          _labels[i],
          style: AppTextStyles.caption.copyWith(
            fontSize: 10.5,
            color: active ? AppColors.textPrimary : AppColors.textSecondary,
            fontWeight: active ? FontWeight.w800 : FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

/// pass = fine, warn = imported with care / partly skipped, fail = blocks import.
enum CheckLevel { pass, warn, fail }

class ImportCheck {
  const ImportCheck(this.level, this.title, [this.detail = '']);
  final CheckLevel level;
  final String title;
  final String detail;
}

/// "Validation report": a list of checks with an overall verdict on top.
class ImportValidationCard extends StatelessWidget {
  const ImportValidationCard({super.key, required this.checks});
  final List<ImportCheck> checks;

  static (Color, IconData) style(CheckLevel l) => switch (l) {
    CheckLevel.pass => (AppColors.success, Iconsax.tick_circle_copy),
    CheckLevel.warn => (AppColors.warning, Iconsax.warning_2_copy),
    CheckLevel.fail => (AppColors.error, Iconsax.close_circle_copy),
  };

  @override
  Widget build(BuildContext context) {
    final fails = checks.where((c) => c.level == CheckLevel.fail).length;
    final warns = checks.where((c) => c.level == CheckLevel.warn).length;
    final overall = fails > 0 ? CheckLevel.fail : (warns > 0 ? CheckLevel.warn : CheckLevel.pass);
    final (color, icon) = style(overall);
    final verdict = switch (overall) {
      CheckLevel.pass => 'All checks passed. Ready to import.',
      CheckLevel.warn => '$warns thing${warns == 1 ? '' : 's'} to look at. You can still import.',
      CheckLevel.fail => 'Fix ${fails == 1 ? 'this' : 'these'} before importing.',
    };
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.08),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.lg)),
            ),
            child: Row(
              children: [
                Icon(icon, color: color, size: 22),
                10.hGap,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Validation report', style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w800)),
                      Text(verdict, style: AppTextStyles.caption.copyWith(color: color, fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          for (final c in checks) _row(c),
          6.vGap,
        ],
      ),
    );
  }

  Widget _row(ImportCheck c) {
    final (color, icon) = style(c.level);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.only(top: 1), child: Icon(icon, size: 17, color: color)),
          10.hGap,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(c.title, style: AppTextStyles.body.copyWith(fontSize: 13.5, fontWeight: FontWeight.w600)),
                if (c.detail.isNotEmpty) Text(c.detail, style: AppTextStyles.caption.copyWith(fontSize: 11.5)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

(Color, IconData) issueStyle(String level) => switch (level) {
  'error' => (AppColors.error, Iconsax.close_circle_copy),
  'warn' => (AppColors.warning, Iconsax.warning_2_copy),
  _ => (AppColors.textSecondary, Iconsax.info_circle_copy),
};

/// One issue: coloured icon + text. Used inside row cards and sheets.
class IssueLine extends StatelessWidget {
  const IssueLine(this.issue, {super.key, this.dense = false});
  final ImportIssue issue;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final (color, icon) = issueStyle(issue.level);
    return Padding(
      padding: EdgeInsets.only(top: dense ? 3 : 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.only(top: 1.5), child: Icon(icon, size: dense ? 12 : 14, color: color)),
          6.hGap,
          Expanded(
            child: Text(
              issue.text,
              style: AppTextStyles.caption.copyWith(
                fontSize: dense ? 11 : 12,
                color: issue.level == 'info' ? AppColors.textSecondary : color,
                fontWeight: issue.level == 'info' ? FontWeight.w500 : FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// An issue with where it is (row 4 / Asha, 14 Dec) and what tapping does.
class IssueEntry {
  const IssueEntry(this.where, this.issue, {this.onTap});
  final String where;
  final ImportIssue issue;
  final VoidCallback? onTap;
}

/// "Warnings & issues" list on the preview: errors first, then warnings.
/// Shows a few, with "Show all" to open the rest.
class IssuesPanel extends StatefulWidget {
  const IssuesPanel({super.key, required this.entries, this.collapsedCount = 5});
  final List<IssueEntry> entries;
  final int collapsedCount;

  @override
  State<IssuesPanel> createState() => _IssuesPanelState();
}

class _IssuesPanelState extends State<IssuesPanel> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final sorted = [...widget.entries]
      ..sort((a, b) => _rank(a.issue.level).compareTo(_rank(b.issue.level)));
    final errors = sorted.where((e) => e.issue.isError).length;
    final warns = sorted.where((e) => e.issue.isWarn).length;
    final shown = _all ? sorted : sorted.take(widget.collapsedCount).toList();
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
            child: Row(
              children: [
                if (errors > 0) ...[_count(errors, errors == 1 ? 'error' : 'errors', AppColors.error), 8.hGap],
                if (warns > 0) _count(warns, warns == 1 ? 'warning' : 'warnings', AppColors.warning),
              ],
            ),
          ),
          for (var i = 0; i < shown.length; i++) ...[
            if (i > 0) const Divider(height: 1, indent: 14),
            _entry(shown[i]),
          ],
          if (sorted.length > widget.collapsedCount)
            TextButton(
              onPressed: () => setState(() => _all = !_all),
              child: Text(_all ? 'Show less' : 'Show all ${sorted.length}'),
            )
          else
            6.vGap,
        ],
      ),
    );
  }

  static int _rank(String level) => switch (level) {
    'error' => 0,
    'warn' => 1,
    _ => 2,
  };

  Widget _count(int n, String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(AppRadius.pill)),
    child: Text('$n $label', style: AppTextStyles.caption.copyWith(color: color, fontWeight: FontWeight.w800, fontSize: 11.5)),
  );

  Widget _entry(IssueEntry e) {
    final (color, icon) = issueStyle(e.issue.level);
    return InkWell(
      onTap: e.onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(padding: const EdgeInsets.only(top: 1), child: Icon(icon, size: 16, color: color)),
            10.hGap,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(e.where, style: AppTextStyles.caption.copyWith(fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                  2.vGap,
                  Text(e.issue.text, style: AppTextStyles.caption.copyWith(fontSize: 12)),
                ],
              ),
            ),
            if (e.onTap != null) const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.textSecondary),
          ],
        ),
      ),
    );
  }
}
