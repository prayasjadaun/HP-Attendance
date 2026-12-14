import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../core/haptics.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_text_styles.dart';

/// Draggable "slide to confirm" pill (same feel as Housy Inspect check-in).
/// Dragging the thumb past 85% triggers [onConfirm]; releasing early snaps back.
class SlideToConfirm extends StatefulWidget {
  const SlideToConfirm({
    super.key,
    required this.label,
    required this.onConfirm,
    this.isLoading = false,
    this.enabled = true,
    this.color = AppColors.primary,
    this.icon = Iconsax.arrow_right_3,
  });

  final String label;
  final Future<void> Function() onConfirm;
  final bool isLoading;
  final bool enabled;
  final Color color;
  final IconData icon;

  @override
  State<SlideToConfirm> createState() => _SlideToConfirmState();
}

class _SlideToConfirmState extends State<SlideToConfirm>
    with TickerProviderStateMixin {
  late final AnimationController _snap = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  )..addListener(() => setState(() => _drag = _snap.value));

  late final AnimationController _shimmer = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  )..repeat();

  double _drag = 0;
  bool _confirmed = false;
  int _lastStep = 0;

  static const double _thumb = 48;
  static const double _height = 58;

  @override
  void dispose() {
    _snap.dispose();
    _shimmer.dispose();
    super.dispose();
  }

  double _max(double w) => w - _height + 2;

  void _reset() {
    _confirmed = false;
    _lastStep = 0;
    _snap.value = _drag;
    _snap.animateTo(0, curve: Curves.easeOut);
  }

  void _update(DragUpdateDetails d, double w) {
    if (_confirmed || widget.isLoading || !widget.enabled) return;
    setState(() => _drag = (_drag + d.delta.dx).clamp(0, _max(w)));
    final step = ((_drag / _max(w)) * 5).floor();
    if (step != _lastStep) {
      _lastStep = step;
      HapticFeedback.mediumImpact();
    }
  }

  Future<void> _end(double w) async {
    if (_confirmed || widget.isLoading || !widget.enabled) return;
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
    final color = widget.enabled ? widget.color : AppColors.weeklyOff;
    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth;
        final progress = (_drag / _max(w)).clamp(0.0, 1.0);
        return Container(
          height: _height,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(AppRadius.xl),
            border: Border.all(color: color.withValues(alpha: 0.25)),
          ),
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              // filled trail behind the thumb
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                child: Container(
                  width: _drag + _height - 2,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(AppRadius.xl),
                  ),
                ),
              ),
              Center(
                child: Opacity(
                  opacity: 1 - progress,
                  child: AnimatedBuilder(
                    animation: _shimmer,
                    builder: (context, child) => ShaderMask(
                      blendMode: BlendMode.srcIn,
                      shaderCallback: (rect) => LinearGradient(
                        colors: [
                          color,
                          color.withValues(alpha: 0.35),
                          color,
                        ],
                        stops: [
                          (_shimmer.value - 0.2).clamp(0.0, 1.0),
                          _shimmer.value,
                          (_shimmer.value + 0.2).clamp(0.0, 1.0),
                        ],
                      ).createShader(rect),
                      child: child,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.only(left: _thumb),
                      child: Text(
                        widget.label,
                        style: AppTextStyles.body.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 4 + _drag,
                child: GestureDetector(
                  onHorizontalDragUpdate: (d) => _update(d, w),
                  onHorizontalDragEnd: (_) => _end(w),
                  child: Container(
                    height: _thumb,
                    width: _thumb,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: color.withValues(alpha: 0.35),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: widget.isLoading
                        ? const Padding(
                            padding: EdgeInsets.all(14),
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Icon(
                            _confirmed ? Iconsax.tick_circle : widget.icon,
                            color: Colors.white,
                            size: 20,
                          ),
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
