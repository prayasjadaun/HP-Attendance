import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../core/haptics.dart';
import '../models/models.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';

/// Status key -> label / colour / icon used everywhere.
class StatusStyle {
  const StatusStyle(this.label, this.color, this.icon);
  final String label;
  final Color color;
  final IconData icon;

  static StatusStyle of(String status) => switch (status) {
    'on_time' => const StatusStyle('On time', AppColors.onTime, Iconsax.tick_circle_copy),
    'late' => const StatusStyle('Late', AppColors.late, Iconsax.timer_1_copy),
    'half_day' => const StatusStyle('Half day', AppColors.halfDay, Iconsax.clock_copy),
    'absent' => const StatusStyle('Absent', AppColors.absent, Iconsax.close_circle_copy),
    'leave' => const StatusStyle('On leave', AppColors.leave, Iconsax.airplane_copy),
    'wfh' => const StatusStyle('Work from home', AppColors.wfh, Iconsax.home_wifi_copy),
    'holiday' => const StatusStyle('Holiday', AppColors.holiday, Iconsax.gift_copy),
    'weekly_off' => const StatusStyle('Week off', AppColors.weeklyOff, Iconsax.coffee_copy),
    'in_office' => const StatusStyle('In office', AppColors.primary, Iconsax.building_copy),
    'on_break' => const StatusStyle('On break', AppColors.warning, Iconsax.coffee_copy),
    'not_marked' => const StatusStyle('Not marked', AppColors.notMarked, Iconsax.minus_cirlce_copy),
    'cancelled' => const StatusStyle('Cancelled', AppColors.notMarked, Iconsax.close_square_copy),
    _ => const StatusStyle('', AppColors.weeklyOff, Iconsax.minus_copy),
  };
}

/// Flat white card with a hairline border (no drop shadow).
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.md),
    this.onTap,
    this.color = AppColors.surface,
    this.radius = AppRadius.lg,
  });

  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final Color color;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: color == AppColors.surface ? const BorderSide(color: AppColors.border) : BorderSide.none,
      ),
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
    );
  }
}

/// iOS "inset grouped" list: rows inside one rounded card, hairline dividers.
class GroupedList extends StatelessWidget {
  const GroupedList({super.key, required this.children, this.indent = 64});
  final List<Widget> children;
  final double indent;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(indent: indent, height: 1),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// Tappable row for a [GroupedList].
class GroupedTile extends StatelessWidget {
  const GroupedTile({
    super.key,
    required this.title,
    this.icon,
    this.iconColor = AppColors.primary,
    this.subtitle,
    this.value,
    this.trailing,
    this.onTap,
    this.destructive = false,
  });

  final String title;
  final IconData? icon;
  final Color iconColor;
  final String? subtitle;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final color = destructive ? AppColors.error : iconColor;
    return InkWell(
      onTap: onTap == null
          ? null
          : () {
              AppHaptics.tap();
              onTap!();
            },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: 13),
        child: Row(
          children: [
            if (icon != null) ...[
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
                child: Icon(icon, size: 18, color: color),
              ),
              14.hGap,
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: AppTextStyles.body.copyWith(
                        fontWeight: FontWeight.w600,
                        color: destructive ? AppColors.error : AppColors.textPrimary,
                      )),
                  if (subtitle != null) Text(subtitle!, style: AppTextStyles.caption.copyWith(fontSize: 11.5)),
                ],
              ),
            ),
            if (value != null)
              Text(value!, style: AppTextStyles.body.copyWith(color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
            ?trailing,
            if (onTap != null && trailing == null) ...[
              6.hGap,
              const Icon(Icons.chevron_right_rounded, size: 22, color: AppColors.weeklyOff),
            ],
          ],
        ),
      ),
    );
  }
}

class StatusPill extends StatelessWidget {
  const StatusPill(this.status, {super.key, this.labelOverride, this.dense = false});
  final String status;
  final String? labelOverride;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final s = StatusStyle.of(status);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: dense ? 7 : 9, vertical: dense ? 3 : 4),
      decoration: BoxDecoration(
        color: s.color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 6, height: 6, decoration: BoxDecoration(color: s.color, shape: BoxShape.circle)),
          const SizedBox(width: 5),
          Text(
            labelOverride ?? s.label,
            style: AppTextStyles.caption.copyWith(fontSize: dense ? 10.5 : 11, color: s.color, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

/// Small tag like "CL" / "Paid".
class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, this.color = AppColors.primary, this.filled = false});
  final String text;
  final Color color;
  final bool filled;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: filled ? color : color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      text,
      style: AppTextStyles.caption.copyWith(
        fontSize: 10.5,
        fontWeight: FontWeight.w800,
        color: filled ? Colors.white : color,
        letterSpacing: 0.3,
      ),
    ),
  );
}

/// Rounded-square avatar with initials.
class EmployeeAvatar extends StatelessWidget {
  const EmployeeAvatar(this.employee, {super.key, this.size = 44, this.dot});
  final Employee employee;
  final double size;

  /// Status dot in the corner.
  final Color? dot;

  static const _palette = [
    Color(0xFF4F46E5),
    Color(0xFF0EA5E9),
    Color(0xFF10B981),
    Color(0xFFF59E0B),
    Color(0xFFE11D48),
    Color(0xFFA855F7),
    Color(0xFF14B8A6),
  ];

  static Color colorFor(int id) => _palette[id % _palette.length];

  @override
  Widget build(BuildContext context) {
    final color = colorFor(employee.id);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [color.withValues(alpha: 0.22), color.withValues(alpha: 0.10)],
              ),
              borderRadius: BorderRadius.circular(size * 0.32),
            ),
            child: Text(
              employee.initials,
              style: AppTextStyles.body.copyWith(color: color, fontWeight: FontWeight.w800, fontSize: size * 0.34),
            ),
          ),
          if (dot != null)
            Positioned(
              right: -2,
              bottom: -2,
              child: Container(
                width: size * 0.3,
                height: size * 0.3,
                decoration: BoxDecoration(
                  color: dot,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.surface, width: 2.5),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Big iOS-style page title used at the top of each tab.
class PageHeader extends StatelessWidget {
  const PageHeader({super.key, required this.title, this.subtitle, this.trailing, this.safeTop = true});
  final String title;
  final String? subtitle;
  final Widget? trailing;

  /// Add the status-bar inset on top. Off when a pinned bar sits above.
  final bool safeTop;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(AppSpacing.md + 4, (safeTop ? MediaQuery.paddingOf(context).top : 0) + AppSpacing.md, AppSpacing.md, AppSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (subtitle != null) Text(subtitle!.toUpperCase(), style: AppTextStyles.overline),
                Text(title, style: AppTextStyles.largeTitle),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Round icon button used in page headers.
class CircleAction extends StatelessWidget {
  const CircleAction({super.key, required this.icon, required this.onTap, this.dark = false, this.badge});
  final IconData icon;
  final VoidCallback onTap;
  final bool dark;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        AppHaptics.tap();
        onTap();
      },
      child: Container(
        height: 42,
        padding: EdgeInsets.symmetric(horizontal: badge == null ? 0 : 14),
        constraints: const BoxConstraints(minWidth: 42),
        decoration: BoxDecoration(
          color: dark ? AppColors.ink : AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.pill),
          border: dark ? null : Border.all(color: AppColors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 19, color: dark ? Colors.white : AppColors.textPrimary),
            if (badge != null) ...[
              6.hGap,
              Text(badge!, style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700, color: dark ? Colors.white : AppColors.textPrimary)),
            ],
          ],
        ),
      ),
    );
  }
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, AppSpacing.md, 0, AppSpacing.sm),
      child: Row(
        children: [
          Expanded(child: Text(text.toUpperCase(), style: AppTextStyles.overline)),
          ?trailing,
        ],
      ),
    );
  }
}

/// Count + label chip, used as filters.
class FilterChipTile extends StatelessWidget {
  const FilterChipTile({
    super.key,
    required this.value,
    required this.label,
    required this.color,
    this.selected = false,
    this.onTap,
  });

  final String value;
  final String label;
  final Color color;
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
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? AppColors.ink : AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.pill),
          border: Border.all(color: selected ? AppColors.ink : AppColors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 7, height: 7, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
            7.hGap,
            Text(label,
                style: AppTextStyles.caption.copyWith(
                  color: selected ? Colors.white : AppColors.textPrimary,
                  fontWeight: FontWeight.w600,
                )),
            6.hGap,
            Text(value,
                style: AppTextStyles.caption.copyWith(
                  color: selected ? AppColors.inkMuted : AppColors.textSecondary,
                  fontWeight: FontWeight.w700,
                )),
          ],
        ),
      ),
    );
  }
}

/// Coloured number tile in a grid.
class MetricTile extends StatelessWidget {
  const MetricTile({super.key, required this.value, required this.label, required this.color, this.icon});
  final String value;
  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(width: 8, height: 8, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
              const Spacer(),
              if (icon != null) Icon(icon, size: 14, color: color),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(value, style: AppTextStyles.heading.copyWith(fontSize: 20, height: 1.1)),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTextStyles.caption.copyWith(fontSize: 11)),
            ],
          ),
        ],
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.message, this.action});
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
            width: 64,
            height: 64,
            decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(20)),
            child: Icon(icon, size: 28, color: AppColors.primary),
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

/// Label / value row.
class InfoRow extends StatelessWidget {
  const InfoRow({super.key, required this.label, required this.value, this.icon, this.color});
  final IconData? icon;
  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          if (icon != null) ...[Icon(icon, size: 17, color: AppColors.textSecondary), AppSpacing.sm.hGap],
          Expanded(child: Text(label, style: AppTextStyles.caption.copyWith(fontSize: 13))),
          Text(value, style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700, color: color ?? AppColors.textPrimary)),
        ],
      ),
    );
  }
}

/// Centered spinner block.
class LoadingBlock extends StatelessWidget {
  const LoadingBlock({super.key, this.height = 200});
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: const Center(child: CircularProgressIndicator(strokeWidth: 2.5, color: AppColors.primary)),
  );
}
