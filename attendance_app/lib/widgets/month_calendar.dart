import 'package:flutter/material.dart';

import '../core/haptics.dart';
import '../models/models.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import 'common.dart';

/// Month grid: each day shows its number with a status bar underneath.
/// Works for any list of consecutive days (pads the first week).
class MonthCalendar extends StatelessWidget {
  const MonthCalendar({super.key, required this.days, this.onDayTap});
  final List<ReportDay> days;
  final ValueChanged<ReportDay>? onDayTap;

  static const _weekdays = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
  static const _legend = ['on_time', 'late', 'half_day', 'absent', 'leave', 'wfh', 'holiday', 'weekly_off'];

  @override
  Widget build(BuildContext context) {
    if (days.isEmpty) return const SizedBox.shrink();
    final leading = days.first.date.weekday - 1;
    final today = DateUtils.dateOnly(DateTime.now());
    return AppCard(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
      child: Column(
        children: [
          GridView.count(
            padding: EdgeInsets.zero,
            crossAxisCount: 7,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 4,
            crossAxisSpacing: 4,
            childAspectRatio: 0.92,
            children: [
              for (final w in _weekdays) Center(child: Text(w, style: AppTextStyles.overline.copyWith(fontSize: 10))),
              for (var i = 0; i < leading; i++) const SizedBox.shrink(),
              for (final d in days) _cell(d, DateUtils.isSameDay(d.date, today)),
            ],
          ),
          AppSpacing.sm.vGap,
          Wrap(
            spacing: 10,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: [
              for (final s in _legend)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 10,
                      height: 4,
                      decoration: BoxDecoration(color: StatusStyle.of(s).color, borderRadius: BorderRadius.circular(2)),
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
    final tappable = onDayTap != null && !muted;
    return GestureDetector(
      onTap: tappable
          ? () {
              AppHaptics.selection();
              onDayTap!(d);
            }
          : null,
      child: Container(
        decoration: BoxDecoration(color: isToday ? AppColors.ink : Colors.transparent, borderRadius: BorderRadius.circular(AppRadius.sm)),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              '${d.date.day}',
              style: AppTextStyles.body.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: isToday ? Colors.white : (muted ? AppColors.border : AppColors.textPrimary),
              ),
            ),
            const SizedBox(height: 4),
            Container(
              width: 16,
              height: 4,
              decoration: BoxDecoration(color: muted ? Colors.transparent : style.color, borderRadius: BorderRadius.circular(2)),
            ),
          ],
        ),
      ),
    );
  }
}
