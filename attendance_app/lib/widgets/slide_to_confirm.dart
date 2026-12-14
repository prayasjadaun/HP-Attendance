import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../core/haptics.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';

/// Slide-to-confirm track designed to sit on the dark ink punch card.
/// Drag the square thumb past 85% to fire [onConfirm]; release early to snap back.
class SlideToConfirm extends StatefulWidget {
  const SlideToConfirm({
    super.key,
    required this.label,
    required this.onConfirm,
    this.isLoading = false,
    this.color = AppColors.primary,
    this.icon = Iconsax.arrow_right_3_copy,
  });

  final String label;
  final Future<void> Function() onConfirm;
  final bool isLoading;
  final Color color;
  final IconData icon;

  @override
  State<SlideToConfirm> createState() => _SlideToConfirmState();
}

class _SlideToConfirmState extends State<SlideToConfirm> with TickerProviderStateMixin {
  late final AnimationController _snap = AnimationController(vsync: this, duration: const Duration(milliseconds: 240))
    ..addListener(() => setState(() => _drag = _snap.value));
  late final AnimationController _shimmer = AnimationController(vsync: this, duration: const Duration(milliseconds: 2000))
    ..repeat();

  double _drag = 0;
  bool _confirmed = false;
  int _lastStep = 0;

  static const double _height = 64;
  static const double _pad = 6;
  static const double _thumb = _height - _pad * 2;

  @override
  void dispose() {
    _snap.dispose();
    _shimmer.dispose();
    super.dispose();
  }

  double _max(double w) => w - _thumb - _pad * 2;

  void _reset() {
    _confirmed = false;
    _lastStep = 0;
    _snap.value = _drag;
    _snap.animateTo(0, curve: Curves.easeOutCubic);
  }

  void _update(DragUpdateDetails d, double w) {
    if (_confirmed || widget.isLoading) return;
    setState(() => _drag = (_drag + d.delta.dx).clamp(0, _max(w)));
    final step = ((_drag / _max(w)) * 5).floor();
    if (step != _lastStep) {
      _lastStep = step;
      HapticFeedback.selectionClick();
    }
  }

  Future<void> _end(double w) async {
    if (_confirmed || widget.isLoading) return;
    if (_drag >= _max(w) * 0.85) {
      setState(() {
        _confirmed = true;
        _drag = _max(w);
      });
      AppHaptics.success();
      await widget.onConfirm();
      if (mounted) _reset();
    } else {
      _reset();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.color;
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        final p = (_drag / _max(w)).clamp(0.0, 1.0);
        return Container(
          height: _height,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
          ),
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              // fill that follows the thumb
              Positioned(
                left: _pad,
                top: _pad,
                bottom: _pad,
                child: Container(
                  width: _drag + _thumb,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [c.withValues(alpha: 0.25), c.withValues(alpha: 0.65)]),
                    borderRadius: BorderRadius.circular(17),
                  ),
                ),
              ),
              // label with moving shine
              Positioned.fill(
                child: Opacity(
                  opacity: (1 - p * 1.4).clamp(0.0, 1.0),
                  child: Padding(
                    padding: const EdgeInsets.only(left: _thumb + 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        AnimatedBuilder(
                          animation: _shimmer,
                          builder: (context, child) => ShaderMask(
                            blendMode: BlendMode.srcIn,
                            shaderCallback: (r) => LinearGradient(
                              colors: [Colors.white.withValues(alpha: 0.55), Colors.white, Colors.white.withValues(alpha: 0.55)],
                              stops: [
                                (_shimmer.value - 0.25).clamp(0.0, 1.0),
                                _shimmer.value,
                                (_shimmer.value + 0.25).clamp(0.0, 1.0),
                              ],
                            ).createShader(r),
                            child: child,
                          ),
                          child: Text(widget.label, style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700)),
                        ),
                        const SizedBox(width: 6),
                        Icon(Icons.keyboard_double_arrow_right_rounded, size: 18, color: Colors.white.withValues(alpha: 0.5)),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: _pad + _drag,
                child: GestureDetector(
                  onHorizontalDragUpdate: (d) => _update(d, w),
                  onHorizontalDragEnd: (_) => _end(w),
                  child: Container(
                    width: _thumb,
                    height: _thumb,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(17),
                      boxShadow: [BoxShadow(color: c.withValues(alpha: 0.45), blurRadius: 14, offset: const Offset(0, 4))],
                    ),
                    child: widget.isLoading
                        ? Padding(padding: const EdgeInsets.all(15), child: CircularProgressIndicator(strokeWidth: 2.5, color: c))
                        : Icon(_confirmed ? Iconsax.tick_circle_copy : widget.icon, color: c, size: 22),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
