import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../core/formatters.dart';
import '../core/haptics.dart';
import '../models/models.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';

/// Status key -> label/colour/icon used everywhere.
class StatusStyle {
  const StatusStyle(this.label, this.color, this.icon);
  final String label;
  final Color color;
  final IconData icon;

  static StatusStyle of(String status) => switch (status) {
    'on_time' => const StatusStyle('On time', AppColors.onTime, Iconsax.tick_circle),
    'late' => const StatusStyle('Late', AppColors.late, Iconsax.timer_1),
    'half_day' => const StatusStyle('Half day', AppColors.halfDay, Iconsax.clock),
    'absent' => const StatusStyle('Absent', AppColors.absent, Iconsax.close_circle),
    'leave' => const StatusStyle('Leave', AppColors.leave, Iconsax.airplane),
    'holiday' => const StatusStyle('Holiday', AppColors.holiday, Iconsax.gift),
    'weekly_off' => const StatusStyle('Week off', AppColors.weeklyOff, Iconsax.coffee),
    'in_office' => const StatusStyle('In office', AppColors.primary, Iconsax.building),
    'not_marked' => const StatusStyle('Not marked', AppColors.notMarked, Iconsax.minus_cirlce),
    _ => const StatusStyle('', AppColors.weeklyOff, Iconsax.minus),
  };
}

/// White rounded card with the soft Housy shadow.
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.md),
    this.onTap,
    this.color = AppColors.surface,
  });

  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap == null
              ? null
              : () {
                  AppHaptics.tap();
                  onTap!();
                },
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

class StatusPill extends StatelessWidget {
  const StatusPill(this.status, {super.key, this.labelOverride});
  final String status;
  final String? labelOverride;

  @override
  Widget build(BuildContext context) {
    final s = StatusStyle.of(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 3),
      decoration: BoxDecoration(
        color: s.color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(s.icon, size: 12, color: s.color),
          const SizedBox(width: 4),
          Text(
            labelOverride ?? s.label,
            style: AppTextStyles.caption.copyWith(
              fontSize: 11,
              color: s.color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class EmployeeAvatar extends StatelessWidget {
  const EmployeeAvatar(this.employee, {super.key, this.size = 44, this.ring});
  final Employee employee;
  final double size;
  final Color? ring;

  static const _palette = [
    Color(0xFF1E5AA8),
    Color(0xFF00897B),
    Color(0xFF8E44AD),
    Color(0xFFD35400),
    Color(0xFF2E7D32),
    Color(0xFFC2185B),
    Color(0xFF5C6BC0),
  ];

  @override
  Widget build(BuildContext context) {
    final color = _palette[employee.id % _palette.length];
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(ring == null ? 0 : 2),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: ring == null ? null : Border.all(color: ring!, width: 2),
      ),
      child: CircleAvatar(
        backgroundColor: color.withValues(alpha: 0.14),
        child: Text(
          employee.initials,
          style: AppTextStyles.body.copyWith(
            color: color,
            fontWeight: FontWeight.w700,
            fontSize: size * 0.34,
          ),
        ),
      ),
    );
  }
}

/// "< December 2026 >" switcher.
class MonthSwitcher extends StatelessWidget {
  const MonthSwitcher({super.key, required this.month, required this.onChanged});
  final DateTime month;
  final ValueChanged<DateTime> onChanged;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final isCurrent = month.year == now.year && month.month == now.month;
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs, vertical: 2),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Iconsax.arrow_left_2, size: 20),
            onPressed: () {
              AppHaptics.selection();
              onChanged(DateTime(month.year, month.month - 1));
            },
          ),
          Expanded(
            child: Text(
              Fmt.month(month),
              textAlign: TextAlign.center,
              style: AppTextStyles.title.copyWith(fontSize: 15),
            ),
          ),
          IconButton(
            icon: Icon(
              Iconsax.arrow_right_3,
              size: 20,
              color: isCurrent ? AppColors.border : null,
            ),
            onPressed: isCurrent
                ? null
                : () {
                    AppHaptics.selection();
                    onChanged(DateTime(month.year, month.month + 1));
                  },
          ),
        ],
      ),
    );
  }
}

/// Small coloured count tile: "12 / Late".
class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.value,
    required this.label,
    required this.color,
    this.icon,
    this.selected = false,
    this.onTap,
  });

  final String value;
  final String label;
  final Color color;
  final IconData? icon;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap == null
          ? null
          : () {
              AppHaptics.selection();
              onTap!();
            },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? color : color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 14, color: selected ? Colors.white : color),
                  const SizedBox(width: 4),
                ],
                Text(
                  value,
                  style: AppTextStyles.title.copyWith(
                    color: selected ? Colors.white : color,
                    height: 1.1,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.caption.copyWith(
                fontSize: 11,
                color: selected ? Colors.white : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl, horizontal: AppSpacing.lg),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.08),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 32, color: AppColors.primary),
          ),
          AppSpacing.md.vGap,
          Text(title, style: AppTextStyles.title, textAlign: TextAlign.center),
          if (message != null) ...[
            AppSpacing.xs.vGap,
            Text(message!, style: AppTextStyles.caption, textAlign: TextAlign.center),
          ],
          if (action != null) ...[AppSpacing.md.vGap, action!],
        ],
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm, top: AppSpacing.xs),
      child: Row(
        children: [
          Expanded(child: Text(text, style: AppTextStyles.title)),
          ?trailing,
        ],
      ),
    );
  }
}

/// Label / value row used in detail cards.
class InfoRow extends StatelessWidget {
  const InfoRow({super.key, required this.icon, required this.label, required this.value, this.color});
  final IconData icon;
  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(icon, size: 18, color: AppColors.textSecondary),
          AppSpacing.sm.hGap,
          Expanded(child: Text(label, style: AppTextStyles.caption.copyWith(fontSize: 13))),
          Text(
            value,
            style: AppTextStyles.body.copyWith(
              fontWeight: FontWeight.w600,
              color: color ?? AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
