import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_text_styles.dart';
import '../widgets/app_dialog.dart';
import 'haptics.dart';

extension ContextUi on BuildContext {
  /// Floating toast shown in the root overlay. Not a SnackBar: SnackBars are
  /// mirrored into every Scaffold and their Hero tags clash during page pushes.
  void showSnack(String message, {bool isError = false}) {
    if (isError) AppHaptics.error();
    _Toast.show(this, message, isError: isError);
  }

  /// Custom confirm dialog. Returns true only when confirmed.
  Future<bool> confirm(String title, String message, {String ok = 'Confirm', bool destructive = false, IconData? icon}) {
    return confirmAction(
      this,
      title: title,
      message: message,
      confirmLabel: ok,
      icon: icon ?? (destructive ? Iconsax.trash_copy : Iconsax.info_circle_copy),
      tone: destructive ? DialogTone.danger : DialogTone.info,
    );
  }
}

class _Toast {
  static OverlayEntry? _entry;
  static int _seq = 0;

  static void show(BuildContext context, String message, {required bool isError}) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    _entry?.remove();
    _entry = null;
    final id = ++_seq;
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (ctx) => _ToastView(
        message: message,
        isError: isError,
        onDone: () {
          if (_seq == id && _entry == entry) {
            entry.remove();
            _entry = null;
          }
        },
      ),
    );
    _entry = entry;
    overlay.insert(entry);
  }
}

class _ToastView extends StatefulWidget {
  const _ToastView({required this.message, required this.isError, required this.onDone});

  final String message;
  final bool isError;
  final VoidCallback onDone;

  @override
  State<_ToastView> createState() => _ToastViewState();
}

class _ToastViewState extends State<_ToastView> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 260));

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    await _c.forward();
    await Future<void>.delayed(Duration(milliseconds: widget.isError ? 3200 : 2400));
    if (!mounted) return;
    await _c.reverse();
    if (mounted) widget.onDone();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom + 84;
    final curved = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
    return Positioned(
      left: 16,
      right: 16,
      bottom: bottom,
      child: FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, 0.4), end: Offset.zero).animate(curved),
          child: GestureDetector(
            onTap: () async {
              await _c.reverse();
              if (mounted) widget.onDone();
            },
            child: Material(
              color: Colors.transparent,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                decoration: BoxDecoration(
                  color: widget.isError ? AppColors.error : AppColors.ink,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.18), blurRadius: 24, offset: const Offset(0, 10))],
                ),
                child: Row(
                  children: [
                    Icon(
                      widget.isError ? Iconsax.danger_copy : Iconsax.tick_circle_copy,
                      color: widget.isError ? Colors.white : AppColors.mint,
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text(widget.message, style: AppTextStyles.body.copyWith(color: Colors.white))),
                  ],
                ),
              ),
            ),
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
