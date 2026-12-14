import 'package:flutter/material.dart';

import '../core/haptics.dart';
import '../models/models.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import 'common.dart';

/// Month grid where each day is tinted by its attendance status.
class MonthCalendar extends StatelessWidget {
  const MonthCalendar({super.key, required this.days, this.onDayTap});
  final List<ReportDay> days;
  final ValueChanged<ReportDay>? onDayTap;

  static const _weekdays = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
  static const _legend = ['on_time', 'late', 'half_day', 'absent', 'leave', 'holiday', 'weekly_off'];

  @override
  Widget build(BuildContext context) {
    if (days.isEmpty) return const SizedBox.shrink();
    final leading = days.first.date.weekday - 1; // Monday first
    final today = DateUtils.dateOnly(DateTime.now());
    final cells = <Widget>[
      for (final w in _weekdays)
        Center(child: Text(w, style: AppTextStyles.caption.copyWith(fontWeight: FontWeight.w600))),
      for (var i = 0; i < leading; i++) const SizedBox.shrink(),
      for (final d in days) _cell(d, DateUtils.isSameDay(d.date, today)),
    ];
    return AppCard(
      child: Column(
        children: [
          GridView.count(
            crossAxisCount: 7,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            children: cells,
          ),
          AppSpacing.md.vGap,
          Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              for (final s in _legend)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(color: StatusStyle.of(s).color, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 4),
                    Text(StatusStyle.of(s).label, style: AppTextStyles.caption.copyWith(fontSize: 10)),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _cell(ReportDay d, bool isToday) {
    final style = StatusStyle.of(d.status);
    final muted = d.status == 'upcoming' || d.status == 'not_joined' || d.status.isEmpty;
    final tappable = onDayTap != null && d.status != 'not_joined' && d.status != 'upcoming';
    return GestureDetector(
      onTap: tappable
          ? () {
              AppHaptics.selection();
              onDayTap!(d);
            }
          : null,
      child: Container(
        decoration: BoxDecoration(
          color: muted ? Colors.transparent : style.color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(AppRadius.sm),
          border: isToday ? Border.all(color: AppColors.primary, width: 1.5) : null,
        ),
        child: Center(
          child: Text(
            '${d.date.day}',
            style: AppTextStyles.caption.copyWith(
              fontWeight: FontWeight.w600,
              color: muted ? AppColors.border : style.color,
            ),
          ),
        ),
      ),
    );
  }
}
