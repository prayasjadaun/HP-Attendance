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
import 'common.dart';

/// Colour per leave type code (stable for the defaults, hashed otherwise).
Color leaveColor(String code) => switch (code) {
  'CL' => AppColors.leave,
  'SL' => AppColors.error,
  'EL' => AppColors.success,
  'LWP' => AppColors.weeklyOff,
  'WFH' => AppColors.wfh,
  _ => EmployeeAvatar.colorFor(code.codeUnits.fold(0, (a, b) => a + b)),
};

/// Date block + employee + type, for [GroupedList].
class LeaveRow extends StatelessWidget {
  const LeaveRow({super.key, required this.leave, required this.onTap, this.showEmployee = true});
  final Leave leave;
  final VoidCallback onTap;
  final bool showEmployee;

  @override
  Widget build(BuildContext context) {
    final l = leave;
    final color = l.isCancelled ? AppColors.weeklyOff : leaveColor(l.typeCode);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 46,
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
              child: Column(
                children: [
                  Text(DateFormat('dd').format(l.start), style: AppTextStyles.title.copyWith(color: color, height: 1.1)),
                  Text(DateFormat('MMM').format(l.start).toUpperCase(), style: AppTextStyles.overline.copyWith(fontSize: 9, color: color)),
                ],
              ),
            ),
            14.hGap,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    showEmployee ? l.employeeName : l.typeName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.body.copyWith(
                      fontWeight: FontWeight.w700,
                      decoration: l.isCancelled ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  2.vGap,
                  Text(
                    [
                      Fmt.leaveDates(l.start, l.end),
                      if (l.reason.isNotEmpty) l.reason,
                    ].join('  |  '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.caption.copyWith(fontSize: 11.5),
                  ),
                ],
              ),
            ),
            8.hGap,
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Tag(l.typeCode, color: color),
                4.vGap,
                Text(
                  l.isCancelled ? 'Cancelled' : (l.isHalfDay ? 'Half day' : '${Fmt.days(l.days)} day${l.days == 1 ? '' : 's'}'),
                  style: AppTextStyles.caption.copyWith(fontSize: 11, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Bottom sheet with leave details and a cancel action. Returns true if cancelled.
Future<bool> showLeaveDetail(BuildContext context, Leave l) async {
  final color = l.isCancelled ? AppColors.weeklyOff : leaveColor(l.typeCode);
  final res = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl))),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetGrabber(),
            AppSpacing.md.vGap,
            Row(
              children: [
                Tag(l.typeCode, color: color, filled: true),
                8.hGap,
                Expanded(child: Text(l.typeName, style: AppTextStyles.caption.copyWith(fontWeight: FontWeight.w700))),
                if (l.isCancelled) const StatusPill('cancelled'),
              ],
            ),
            8.vGap,
            Text(l.employeeName, style: AppTextStyles.heading),
            Text(l.employeeCode, style: AppTextStyles.caption),
            AppSpacing.md.vGap,
            AppCard(
              color: AppColors.background,
              child: Column(
                children: [
                  InfoRow(icon: Iconsax.calendar_1_copy, label: 'From', value: DateFormat('EEE, dd MMM yyyy').format(l.start)),
                  InfoRow(icon: Iconsax.calendar_tick_copy, label: 'To', value: DateFormat('EEE, dd MMM yyyy').format(l.end)),
                  InfoRow(
                    icon: Iconsax.timer_copy,
                    label: 'Counted',
                    value: l.isHalfDay ? 'Half day (0.5)' : '${Fmt.days(l.days)} working day${l.days == 1 ? '' : 's'}',
                  ),
                  if (l.isWfh)
                    InfoRow(icon: Iconsax.home_wifi_copy, label: 'Type', value: 'Work from home (counted present)')
                  else
                    InfoRow(icon: Iconsax.wallet_money_copy, label: 'Pay', value: l.isPaid ? 'Paid' : 'Unpaid'),
                  if (l.reason.isNotEmpty) InfoRow(icon: Iconsax.note_1_copy, label: 'Reason', value: l.reason),
                  InfoRow(
                    icon: Iconsax.user_tick_copy,
                    label: 'Added',
                    value: '${DateFormat('dd MMM, hh:mm a').format(l.createdAt)}${l.createdBy == null ? '' : ' by ${l.createdBy}'}',
                  ),
                ],
              ),
            ),
            AppSpacing.md.vGap,
            if (!l.isCancelled)
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: AppColors.error, side: const BorderSide(color: AppColors.error)),
                onPressed: () async {
                  final ok = await ctx.confirm(
                    l.isWfh ? 'Cancel work from home?' : 'Cancel this leave?',
                    l.isWfh
                        ? 'These days will no longer count as present for ${l.employeeName}.'
                        : 'The days go back to ${l.employeeName}\'s ${l.typeCode} balance.',
                    ok: l.isWfh ? 'Cancel WFH' : 'Cancel leave',
                    destructive: true,
                  );
                  if (!ok) return;
                  try {
                    await ApiService.instance.cancelLeave(l.id);
                    if (ctx.mounted) {
                      ctx.showSnack(l.isWfh ? 'Work from home cancelled' : 'Leave cancelled');
                      Navigator.pop(ctx, true);
                    }
                  } on ApiException catch (e) {
                    if (ctx.mounted) ctx.showSnack(e.message, isError: true);
                  }
                },
                icon: const Icon(Iconsax.close_circle_copy, size: 18),
                label: Text(l.isWfh ? 'Cancel work from home' : 'Cancel leave'),
              ),
          ],
        ),
      ),
    ),
  );
  return res ?? false;
}

/// Balance card: remaining / quota with a progress bar.
class LeaveBalanceCard extends StatelessWidget {
  const LeaveBalanceCard({super.key, required this.balance, this.selected = false, this.onTap, this.width = 132});
  final LeaveBalance balance;
  final bool selected;
  final VoidCallback? onTap;
  final double width;

  @override
  Widget build(BuildContext context) {
    final b = balance;
    final color = leaveColor(b.code);
    final unlimited = b.quota == null;
    final progress = unlimited || b.quota == 0 ? 0.0 : (b.used / b.quota!).clamp(0.0, 1.0);
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        width: width,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected ? AppColors.ink : AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: selected ? AppColors.ink : AppColors.border, width: selected ? 1.5 : 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Tag(b.code, color: color, filled: selected),
                const Spacer(),
                if (!b.isPaid) Text('Unpaid', style: AppTextStyles.caption.copyWith(fontSize: 9.5, color: selected ? AppColors.inkMuted : null)),
              ],
            ),
            10.vGap,
            Text(
              unlimited ? '${Fmt.days(b.used)} used' : Fmt.days(b.remaining!),
              style: AppTextStyles.heading.copyWith(fontSize: 20, color: selected ? Colors.white : AppColors.textPrimary, height: 1.1),
            ),
            Text(
              unlimited ? 'No limit' : 'left of ${Fmt.days(b.quota!)}',
              style: AppTextStyles.caption.copyWith(fontSize: 11, color: selected ? AppColors.inkMuted : null),
            ),
            8.vGap,
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 4,
                backgroundColor: selected ? AppColors.inkRaised : AppColors.background,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
