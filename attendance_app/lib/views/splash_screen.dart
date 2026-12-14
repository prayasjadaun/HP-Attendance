import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';

/// Flutter side of the launch screen.
///
/// Its first frame is pixel-identical to `LaunchScreen.storyboard`: the same
/// solid indigo ([AppColors.primary]) and the very same `LaunchImage` PNG,
/// 140x140 pt, centred on the full screen. So the hand-over from iOS to
/// Flutter is invisible. Only after that do the glow, ripples, name and
/// progress bar animate in.
///
/// [main] defers Flutter's first frame until [launchLogo] is decoded,
/// otherwise a frame without the logo would flash.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.ready, required this.onDone});

  /// True once the app knows where to go (session restored).
  final bool ready;

  /// Called when the intro has played and [ready] is true.
  final VoidCallback onDone;

  static const launchLogo = AssetImage('assets/logo/launch_logo.png');

  /// Same size as the image view in LaunchScreen.storyboard.
  static const double logoSize = 140;

  /// Same colour as the storyboard background (#4F46E5).
  static const Color background = AppColors.primary;

  static Future<void> precache(BuildContext context) => precacheImage(launchLogo, context);

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with TickerProviderStateMixin {
  /// Hold the untouched launch look for a beat before moving.
  static const _hold = Duration(milliseconds: 250);
  static const _minTotal = Duration(milliseconds: 1700);

  /// One-shot intro.
  late final AnimationController _intro = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000));

  /// Endless loop for ripples and the progress bar.
  late final AnimationController _loop = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));

  late final _move = CurvedAnimation(parent: _intro, curve: const Interval(0, 0.7, curve: Curves.easeInOutCubic));
  late final _glow = CurvedAnimation(parent: _intro, curve: const Interval(0.1, 0.8, curve: Curves.easeOut));
  late final _title = CurvedAnimation(parent: _intro, curve: const Interval(0.35, 0.85, curve: Curves.easeOutCubic));
  late final _tagline = CurvedAnimation(parent: _intro, curve: const Interval(0.5, 1, curve: Curves.easeOutCubic));
  late final _footer = CurvedAnimation(parent: _intro, curve: const Interval(0.7, 1, curve: Curves.easeOut));

  bool _introDone = false;
  bool _finished = false;
  static bool _firstFrameReleased = false;

  @override
  void initState() {
    super.initState();
    _run();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _releaseFirstFrame();
  }

  /// [main] deferred the first frame; draw it only once the logo is decoded.
  void _releaseFirstFrame() {
    if (_firstFrameReleased) return;
    _firstFrameReleased = true;
    var done = false;
    void allow() {
      if (done) return;
      done = true;
      WidgetsBinding.instance.allowFirstFrame();
    }

    SplashScreen.precache(context).whenComplete(allow);
    Timer(const Duration(seconds: 2), allow); // never hang on the launch screen
  }

  Future<void> _run() async {
    final minWait = Future<void>.delayed(_minTotal);
    await Future<void>.delayed(_hold);
    if (!mounted) return;
    _loop.repeat();
    await _intro.forward();
    await minWait;
    if (!mounted) return;
    _introDone = true;
    _maybeFinish();
  }

  @override
  void didUpdateWidget(SplashScreen old) {
    super.didUpdateWidget(old);
    _maybeFinish();
  }

  void _maybeFinish() {
    if (_finished || !_introDone || !widget.ready) return;
    _finished = true;
    widget.onDone();
  }

  @override
  void dispose() {
    _intro.dispose();
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      // Material: gives the texts a proper DefaultTextStyle.
      child: Material(
        color: SplashScreen.background,
        child: AnimatedBuilder(
          animation: Listenable.merge([_intro, _loop]),
          builder: (context, _) {
            final lift = -64.0 * _move.value;
            final scale = 1 - 0.22 * _move.value;
            return Stack(
              fit: StackFit.expand,
              children: [
                // Depth: lighter at the top, deeper indigo at the bottom.
                Opacity(
                  opacity: _glow.value,
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFF6366F1), SplashScreen.background, Color(0xFF3730A3)],
                        stops: [0, 0.5, 1],
                      ),
                    ),
                  ),
                ),
                // Soft light behind the logo.
                Center(
                  child: Transform.translate(
                    offset: Offset(0, lift),
                    child: Opacity(
                      opacity: _glow.value,
                      child: Container(
                        width: 340,
                        height: 340,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [Colors.white.withValues(alpha: 0.22), Colors.white.withValues(alpha: 0)],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                // Ripples spreading out from the logo.
                Center(
                  child: Transform.translate(
                    offset: Offset(0, lift),
                    child: CustomPaint(
                      size: const Size.square(320),
                      painter: _RipplePainter(progress: _loop.value, strength: _glow.value),
                    ),
                  ),
                ),
                // The logo, exactly where the storyboard puts it.
                Center(
                  child: Transform.translate(
                    offset: Offset(0, lift),
                    child: Transform.scale(
                      scale: scale,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(SplashScreen.logoSize * 0.225),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF1E1B4B).withValues(alpha: 0.45 * _glow.value),
                              blurRadius: 40,
                              offset: const Offset(0, 18),
                            ),
                          ],
                        ),
                        child: const Image(
                          image: SplashScreen.launchLogo,
                          width: SplashScreen.logoSize,
                          height: SplashScreen.logoSize,
                          filterQuality: FilterQuality.high,
                          gaplessPlayback: true,
                        ),
                      ),
                    ),
                  ),
                ),
                // Name and tagline.
                Center(
                  child: Transform.translate(
                    offset: const Offset(0, 62),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Opacity(
                          opacity: _title.value,
                          child: Transform.translate(
                            offset: Offset(0, 16 * (1 - _title.value)),
                            child: Text(
                              'HP Presence',
                              style: AppTextStyles.heading.copyWith(
                                fontSize: 30,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.4,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Opacity(
                          opacity: _tagline.value,
                          child: Transform.translate(
                            offset: Offset(0, 12 * (1 - _tagline.value)),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
                              ),
                              child: Text(
                                'Attendance, made simple',
                                style: AppTextStyles.caption.copyWith(
                                  color: Colors.white.withValues(alpha: 0.9),
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0.2,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                // Progress bar + caption.
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: bottom + 40,
                  child: Opacity(
                    opacity: _footer.value,
                    child: Column(
                      children: [
                        _ProgressBar(progress: _loop.value),
                        const SizedBox(height: 12),
                        Text(
                          'Getting your team ready',
                          style: AppTextStyles.caption.copyWith(
                            color: Colors.white.withValues(alpha: 0.7),
                            fontSize: 11.5,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Indeterminate slim bar: a white segment gliding across a faint track.
class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.progress});
  final double progress;

  static const double _width = 120;
  static const double _segment = 44;

  @override
  Widget build(BuildContext context) {
    final t = Curves.easeInOutSine.transform(progress < 0.5 ? progress * 2 : 2 - progress * 2);
    return Container(
      width: _width,
      height: 4,
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(2)),
      alignment: Alignment.centerLeft,
      child: Transform.translate(
        offset: Offset((_width - _segment) * t, 0),
        child: Container(
          width: _segment,
          height: 4,
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(2)),
        ),
      ),
    );
  }
}

/// Two rounded-square ripples expanding from the logo and fading out.
class _RipplePainter extends CustomPainter {
  _RipplePainter({required this.progress, required this.strength});
  final double progress;
  final double strength;

  @override
  void paint(Canvas canvas, Size size) {
    if (strength <= 0) return;
    final c = size.center(Offset.zero);
    for (var i = 0; i < 2; i++) {
      final t = (progress + i * 0.5) % 1.0;
      final side = 112 + 180 * Curves.easeOut.transform(t);
      final alpha = (1 - t) * 0.35 * strength;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Colors.white.withValues(alpha: alpha);
      final rect = Rect.fromCenter(center: c, width: side, height: side);
      canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(side * 0.26)), paint);
    }
  }

  @override
  bool shouldRepaint(_RipplePainter old) => old.progress != progress || old.strength != strength;
}
