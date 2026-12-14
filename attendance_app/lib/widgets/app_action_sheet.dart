import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../core/haptics.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';

/// One choice in [showAppActionSheet].
class SheetOption<T> {
  const SheetOption({
    required this.label,
    required this.value,
    this.subtitle,
    this.icon,
    this.color,
    this.selected = false,
    this.destructive = false,
  });

  final String label;
  final T value;
  final String? subtitle;
  final IconData? icon;

  /// Icon tint; defaults to primary (or error when [destructive]).
  final Color? color;

  /// Marks the current value with a tick.
  final bool selected;
  final bool destructive;
}

/// The app's action sheet: a floating card of options above a separate
/// Cancel button, sliding up from the bottom. Returns the chosen value.
Future<T?> showAppActionSheet<T>(
  BuildContext context, {
  String? title,
  String? message,
  required List<SheetOption<T>> options,
  String cancelLabel = 'Cancel',
}) {
  AppHaptics.selection();
  return showGeneralDialog<T>(
    context: context,
    useRootNavigator: true,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration: const Duration(milliseconds: 280),
    pageBuilder: (_, _, _) => _ActionSheet<T>(title: title, message: message, options: options, cancelLabel: cancelLabel),
    transitionBuilder: (_, animation, _, child) {
      final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, 0.25), end: Offset.zero).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class _ActionSheet<T> extends StatelessWidget {
  const _ActionSheet({required this.title, required this.message, required this.options, required this.cancelLabel});

  final String? title;
  final String? message;
  final List<SheetOption<T>> options;
  final String cancelLabel;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.7;
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: EdgeInsets.fromLTRB(12, 0, 12, bottom > 0 ? bottom : 12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Card(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: maxHeight),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (title != null || message != null)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
                              child: Column(
                                children: [
                                  if (title != null)
                                    Text(
                                      title!,
                                      textAlign: TextAlign.center,
                                      style: AppTextStyles.title.copyWith(fontSize: 16, fontWeight: FontWeight.w700),
                                    ),
                                  if (message != null) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      message!,
                                      textAlign: TextAlign.center,
                                      style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary, height: 1.4),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          for (final o in options) _OptionRow<T>(option: o),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                _Card(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(22),
                    onTap: () => Navigator.of(context).pop(),
                    child: SizedBox(
                      height: 56,
                      child: Center(
                        child: Text(cancelLabel, style: AppTextStyles.body.copyWith(fontSize: 16, fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 30, offset: const Offset(0, 10))],
      ),
      child: ClipRRect(borderRadius: BorderRadius.circular(22), child: Material(color: Colors.transparent, child: child)),
    );
  }
}

class _OptionRow<T> extends StatelessWidget {
  const _OptionRow({required this.option});
  final SheetOption<T> option;

  @override
  Widget build(BuildContext context) {
    final o = option;
    final tint = o.color ?? (o.destructive ? AppColors.error : AppColors.primary);
    final textColor = o.destructive ? AppColors.error : AppColors.textPrimary;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: o.selected ? AppColors.primarySoft : Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            AppHaptics.selection();
            Navigator.of(context).pop(o.value);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Row(
              children: [
                if (o.icon != null) ...[
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(color: tint.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                    child: Icon(o.icon, size: 20, color: tint),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        o.label,
                        style: AppTextStyles.body.copyWith(
                          fontSize: 15,
                          fontWeight: o.selected ? FontWeight.w800 : FontWeight.w600,
                          color: o.selected ? AppColors.primary : textColor,
                        ),
                      ),
                      if (o.subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(o.subtitle!, style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary)),
                      ],
                    ],
                  ),
                ),
                if (o.selected)
                  const Icon(Iconsax.tick_circle_copy, size: 20, color: AppColors.primary)
                else if (o.icon != null)
                  const Icon(Iconsax.arrow_right_3_copy, size: 16, color: AppColors.textSecondary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
