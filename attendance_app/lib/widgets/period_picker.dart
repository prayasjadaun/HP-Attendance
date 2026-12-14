import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../core/formatters.dart';
import '../core/haptics.dart';
import '../core/periods.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_text_styles.dart';

/// Horizontal period chips + the selected range, with a custom range picker.
class PeriodPicker extends StatelessWidget {
  const PeriodPicker({
    super.key,
    required this.period,
    required this.range,
    required this.onChanged,
    this.periods = const [Period.thisMonth, Period.lastMonth, Period.thisWeek, Period.last3Months, Period.thisYear, Period.custom],
  });

  final Period period;
  final DateTimeRange range;
  final void Function(Period period, DateTimeRange range) onChanged;
  final List<Period> periods;

  Future<void> _pick(BuildContext context, Period p) async {
    AppHaptics.selection();
    if (p != Period.custom) {
      onChanged(p, p.range!);
      return;
    }
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2024),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: range,
      helpText: 'Report period',
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: Theme.of(context).colorScheme.copyWith(primary: AppColors.primary),
        ),
        child: child!,
      ),
    );
    if (picked != null) onChanged(Period.custom, picked);
  }

  /// Step a month-shaped range back/forward.
  void _shift(int months) {
    final s = range.start;
    final r = monthRange(DateTime(s.year, s.month + months));
    onChanged(Period.custom, r);
  }

  bool get _isMonth {
    final s = range.start, e = range.end;
    return s.day == 1 && DateUtils.isSameDay(e, DateTime(s.year, s.month + 1, 0));
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 38,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final p in periods)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: GestureDetector(
                    onTap: () => _pick(context, p),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: period == p ? AppColors.ink : AppColors.surface,
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                        border: Border.all(color: period == p ? AppColors.ink : AppColors.border),
                      ),
                      child: Row(
                        children: [
                          if (p == Period.custom) ...[
                            Icon(Iconsax.calendar_edit_copy, size: 14, color: period == p ? Colors.white : AppColors.textPrimary),
                            const SizedBox(width: 5),
                          ],
                          Text(
                            p.label,
                            style: AppTextStyles.caption.copyWith(
                              fontWeight: FontWeight.w700,
                              color: period == p ? Colors.white : AppColors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              if (_isMonth)
                IconButton(onPressed: () => _shift(-1), icon: const Icon(Iconsax.arrow_left_2_copy, size: 18))
              else
                const SizedBox(width: 14),
              const Icon(Iconsax.calendar_1_copy, size: 16, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(Fmt.range(range), style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700)),
                ),
              ),
              Text('${range.duration.inDays + 1} days', style: AppTextStyles.caption),
              if (_isMonth)
                IconButton(onPressed: () => _shift(1), icon: const Icon(Iconsax.arrow_right_3_copy, size: 18))
              else
                const SizedBox(width: 14),
            ],
          ),
        ),
      ],
    );
  }
}
