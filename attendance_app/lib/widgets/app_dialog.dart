import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../core/haptics.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';

/// Colour family of a dialog: drives the icon badge and the main button.
enum DialogTone {
  info,
  warning,
  danger,
  success;

  Color get color => switch (this) {
    DialogTone.info => AppColors.primary,
    DialogTone.warning => AppColors.warning,
    DialogTone.danger => AppColors.error,
    DialogTone.success => AppColors.success,
  };
}

/// One action button of an [AppDialog].
class DialogAction<T> {
  const DialogAction({required this.label, this.value, this.primary = false});

  final String label;

  /// Popped as the dialog result.
  final T? value;

  /// Filled in the tone colour; the others are quiet secondary buttons.
  final bool primary;
}

/// Opens a dialog with a fade + scale entrance. Every dialog in the app goes
/// through here so they all look and move the same.
Future<T?> showAppDialog<T>(BuildContext context, {required Widget dialog, bool barrierDismissible = true}) {
  return showGeneralDialog<T>(
    context: context,
    useRootNavigator: true,
    barrierDismissible: barrierDismissible,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: 0.5),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (_, _, _) => dialog,
    transitionBuilder: (_, animation, _, child) {
      final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(scale: Tween(begin: 0.94, end: 1.0).animate(curved), child: child),
      );
    },
  );
}

/// The app's dialog: icon badge, title, message, optional content, actions.
class AppDialog<T> extends StatelessWidget {
  const AppDialog({
    super.key,
    required this.title,
    this.message,
    this.icon,
    this.header,
    this.tone = DialogTone.info,
    this.content,
    this.actions = const [],
  });

  final String title;
  final String? message;
  final IconData? icon;
  final Widget? header;
  final DialogTone tone;
  final Widget? content;
  final List<DialogAction<T>> actions;

  @override
  Widget build(BuildContext context) {
    return AppDialogCard(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (header != null) ...[
            header!,
            const SizedBox(height: 18),
          ] else if (icon != null) ...[
            DialogIconBadge(icon: icon!, color: tone.color),
            const SizedBox(height: 18),
          ],
          Text(
            title,
            textAlign: TextAlign.center,
            style: AppTextStyles.title.copyWith(fontSize: 18, fontWeight: FontWeight.w700, height: 1.3),
          ),
          if (message != null) ...[
            const SizedBox(height: 8),
            Text(
              message!,
              textAlign: TextAlign.center,
              style: AppTextStyles.body.copyWith(fontSize: 14, height: 1.5, color: AppColors.textSecondary),
            ),
          ],
          if (content != null) ...[const SizedBox(height: 18), content!],
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 24),
            DialogButtons(
              tone: tone,
              children: [
                for (final a in actions)
                  DialogButton(
                    label: a.label,
                    primary: a.primary,
                    tone: tone,
                    onTap: () => Navigator.of(context).pop(a.value),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// The bare card every dialog sits on, for dialogs with custom content.
class AppDialogCard extends StatelessWidget {
  const AppDialogCard({super.key, required this.child, this.padding = const EdgeInsets.fromLTRB(24, 28, 24, 20)});

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    // Lift above the keyboard when a dialog holds a text field.
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return AnimatedPadding(
      duration: const Duration(milliseconds: 180),
      padding: EdgeInsets.only(bottom: keyboard),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(color: Colors.black.withValues(alpha: 0.14), blurRadius: 40, offset: const Offset(0, 16)),
                ],
              ),
              child: Material(
                type: MaterialType.transparency,
                child: Padding(padding: padding, child: child),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Two soft rings around the icon, in the dialog's tone.
class DialogIconBadge extends StatelessWidget {
  const DialogIconBadge({super.key, required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 64,
      height: 64,
      decoration: BoxDecoration(color: color.withValues(alpha: 0.08), shape: BoxShape.circle),
      alignment: Alignment.center,
      child: Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(color: color.withValues(alpha: 0.16), shape: BoxShape.circle),
        child: Icon(icon, size: 22, color: color),
      ),
    );
  }
}

/// Side-by-side row of [DialogButton]s.
class DialogButtons extends StatelessWidget {
  const DialogButtons({super.key, required this.children, this.tone = DialogTone.info});

  final List<Widget> children;
  final DialogTone tone;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(child: children[i]),
        ],
      ],
    );
  }
}

class DialogButton extends StatelessWidget {
  const DialogButton({super.key, required this.label, required this.onTap, this.primary = false, this.tone = DialogTone.info});

  final String label;
  final VoidCallback onTap;
  final bool primary;
  final DialogTone tone;

  @override
  Widget build(BuildContext context) {
    final style = AppTextStyles.body.copyWith(fontSize: 15, fontWeight: FontWeight.w600);
    const size = Size.fromHeight(50);
    if (primary) {
      return FilledButton(
        onPressed: onTap,
        style: FilledButton.styleFrom(
          backgroundColor: tone.color,
          foregroundColor: Colors.white,
          minimumSize: size,
          elevation: 0,
          shape: const StadiumBorder(),
          textStyle: style,
        ),
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      );
    }
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        backgroundColor: AppColors.background,
        foregroundColor: AppColors.textPrimary,
        minimumSize: size,
        shape: const StadiumBorder(side: BorderSide(color: AppColors.border)),
        textStyle: style,
      ),
      child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }
}

// ── Ready-made dialogs ──────────────────────────────────────────

/// "Are you sure?" Returns true only when the user confirms.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  String? message,
  String confirmLabel = 'Confirm',
  String cancelLabel = 'Cancel',
  IconData icon = Iconsax.info_circle_copy,
  DialogTone tone = DialogTone.info,
}) async {
  AppHaptics.selection();
  final yes = await showAppDialog<bool>(
    context,
    dialog: AppDialog<bool>(
      title: title,
      message: message,
      icon: icon,
      tone: tone,
      actions: [
        DialogAction(label: cancelLabel, value: false),
        DialogAction(label: confirmLabel, value: true, primary: true),
      ],
    ),
  );
  return yes == true;
}

/// Dialog with one text field. Returns the trimmed text, or null.
Future<String?> promptText(
  BuildContext context, {
  required String title,
  String? message,
  String? hint,
  String confirmLabel = 'Save',
  IconData icon = Iconsax.edit_2_copy,
}) async {
  final controller = TextEditingController();
  final res = await showAppDialog<String>(
    context,
    dialog: Builder(
      builder: (ctx) {
        void submit() {
          final v = controller.text.trim();
          if (v.isNotEmpty) Navigator.of(ctx).pop(v);
        }

        return AppDialogCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DialogIconBadge(icon: icon, color: AppColors.primary),
              const SizedBox(height: 18),
              Text(title, textAlign: TextAlign.center, style: AppTextStyles.title.copyWith(fontSize: 18, fontWeight: FontWeight.w700)),
              if (message != null) ...[
                const SizedBox(height: 6),
                Text(message, textAlign: TextAlign.center, style: AppTextStyles.body.copyWith(color: AppColors.textSecondary)),
              ],
              const SizedBox(height: 18),
              TextField(
                controller: controller,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => submit(),
                decoration: InputDecoration(hintText: hint),
              ),
              const SizedBox(height: 22),
              DialogButtons(
                children: [
                  DialogButton(label: 'Cancel', onTap: () => Navigator.of(ctx).pop()),
                  DialogButton(label: confirmLabel, primary: true, onTap: submit),
                ],
              ),
            ],
          ),
        );
      },
    ),
  );
  return res;
}
