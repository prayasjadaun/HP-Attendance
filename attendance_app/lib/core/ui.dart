import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import 'haptics.dart';

extension ContextUi on BuildContext {
  void showSnack(String message, {bool isError = false}) {
    if (isError) AppHaptics.error();
    ScaffoldMessenger.of(this)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          elevation: 0,
          backgroundColor: isError ? AppColors.error : AppColors.ink,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 90),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
          content: Row(
            children: [
              Icon(isError ? Iconsax.danger_copy : Iconsax.tick_circle_copy, color: isError ? Colors.white : AppColors.mint, size: 18),
              const SizedBox(width: 10),
              Expanded(child: Text(message, style: AppTextStyles.body.copyWith(color: Colors.white))),
            ],
          ),
        ),
      );
  }

  Future<bool> confirm(String title, String message, {String ok = 'Confirm', bool destructive = false}) async {
    final res = await showCupertinoDialog<bool>(
      context: this,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(title),
        content: Padding(padding: const EdgeInsets.only(top: 6), child: Text(message)),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          CupertinoDialogAction(
            isDestructiveAction: destructive,
            isDefaultAction: !destructive,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(ok),
          ),
        ],
      ),
    );
    return res ?? false;
  }

  /// iOS wheel time picker in a bottom sheet. Returns null if dismissed.
  Future<TimeOfDay?> pickTime({
    required String title,
    TimeOfDay? initial,
    String? subtitle,
    bool allowNow = false,
    String confirmLabel = 'Set time',
  }) {
    var value = initial ?? TimeOfDay.now();
    return showModalBottomSheet<TimeOfDay>(
      context: this,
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
              Text(title, style: AppTextStyles.heading.copyWith(fontSize: 20)),
              if (subtitle != null) Text(subtitle, style: AppTextStyles.caption),
              SizedBox(
                height: 200,
                child: CupertinoDatePicker(
                  mode: CupertinoDatePickerMode.time,
                  initialDateTime: DateTime(2000, 1, 1, value.hour, value.minute),
                  onDateTimeChanged: (d) => value = TimeOfDay(hour: d.hour, minute: d.minute),
                ),
              ),
              AppSpacing.sm.vGap,
              ElevatedButton(onPressed: () => Navigator.pop(ctx, value), child: Text(confirmLabel)),
              if (allowNow)
                TextButton(
                  onPressed: () => Navigator.pop(ctx, const TimeOfDay(hour: -1, minute: -1)),
                  child: const Text('Use current time'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class SheetGrabber extends StatelessWidget {
  const SheetGrabber({super.key});

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      width: 38,
      height: 5,
      decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(3)),
    ),
  );
}
