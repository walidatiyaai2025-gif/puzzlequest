import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Professional animated-logo intro, drawn entirely in code (no external
/// or copyrighted assets): four original puzzle pieces assemble into the
/// PuzzleQuest mark, the title reveals, and a subtle shine sweeps across.
///
/// Behaviour contract:
/// * Never blocks loading — it is a decorative overlay; the caller keeps
///   initializing underneath it.
/// * Fades out to [fallback] (or nothing) as soon as [ready] becomes true
///   or [maxDuration] elapses, whichever comes first. A tap skips it.
/// * Reduced motion (in-app toggle or OS disable-animations) renders the
///   assembled mark instantly, with no running ticker and no fade.
/// * The app theme is dark-only (see [PQColors]); the mark uses those
///   approved brand colors on the brand background, matching the native
///   Android/iOS launch screens so there is no white flash.
class AnimatedLogoIntro extends StatefulWidget {
  const AnimatedLogoIntro({
    super.key,
    required this.ready,
    this.reduceMotion = false,
    this.arabic = true,
    this.fallback,
    this.onFinished,
    this.maxDuration = const Duration(milliseconds: 2500),
    this.fadeDuration = const Duration(milliseconds: 280),
  });

  /// True when app initialization finished; triggers the fade-out.
  final bool ready;
  final bool reduceMotion;
  final bool arabic;

  /// Shown after the intro fades (e.g. the static owner logo) so a slow
  /// load never leaves an empty splash panel.
  final Widget? fallback;
  final VoidCallback? onFinished;

  /// Hard cap on the intro; loading continues regardless.
  final Duration maxDuration;
  final Duration fadeDuration;

  @override
  State<AnimatedLogoIntro> createState() => _AnimatedLogoIntroState();
}

class _AnimatedLogoIntroState extends State<AnimatedLogoIntro>
    with SingleTickerProviderStateMixin {
  late final AnimationController _assemble = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );
  Timer? _timeout;
  Timer? _fadeTimer;
  bool _motionResolved = false;
  bool _noMotion = false;
  bool _finishing = false;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _timeout = Timer(widget.maxDuration, _finish);
    if (widget.ready) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _finish());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_motionResolved) return;
    _motionResolved = true;
    _noMotion =
        widget.reduceMotion || MediaQuery.disableAnimationsOf(context);
    if (_noMotion) {
      _assemble.value = 1;
    } else {
      _assemble.forward();
    }
  }

  @override
  void didUpdateWidget(covariant AnimatedLogoIntro oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.ready && !oldWidget.ready) _finish();
  }

  void _finish() {
    if (_finishing || _done || !mounted) return;
    _timeout?.cancel();
    final fade = _noMotion ? Duration.zero : widget.fadeDuration;
    if (fade == Duration.zero) {
      setState(() {
        _finishing = true;
        _done = true;
      });
      widget.onFinished?.call();
      return;
    }
    setState(() => _finishing = true);
    _fadeTimer = Timer(fade, () {
      if (!mounted) return;
      setState(() => _done = true);
      widget.onFinished?.call();
    });
  }

  @override
  void dispose() {
    _timeout?.cancel();
    _fadeTimer?.cancel();
    _assemble.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_done) return widget.fallback ?? const SizedBox.shrink();
    final fade = _noMotion ? Duration.zero : widget.fadeDuration;
    return Semantics(
      label: 'PuzzleQuest',
      child: GestureDetector(
        key: const ValueKey('animated-logo-intro'),
        behavior: HitTestBehavior.opaque,
        onTap: _finish,
        child: IgnorePointer(
          ignoring: _finishing,
          child: AnimatedOpacity(
            key: const ValueKey('animated-logo-opacity'),
            opacity: _finishing ? 0 : 1,
            duration: fade,
            child: AnimatedBuilder(
              animation: _assemble,
              builder: (context, _) {
                final t = _noMotion ? 1.0 : _assemble.value;
                final titleT =
                    Curves.easeOut.transform(((t - 0.45) / 0.35).clamp(0.0, 1.0));
                // Scale down as a unit in short splash panels instead of
                // overflowing the fixed-size mark + title column.
                return FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ExcludeSemantics(
                      child: CustomPaint(
                        key: const ValueKey('animated-logo-mark'),
                        size: const Size(168, 168),
                        painter: _LogoMarkPainter(t),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Opacity(
                      opacity: titleT,
                      child: Transform.translate(
                        offset: Offset(0, 14 * (1 - titleT)),
                        child: Column(children: [
                          const Text(
                            'PuzzleQuest',
                            textDirection: TextDirection.ltr,
                            style: TextStyle(
                              color: PQColors.white,
                              fontSize: 34,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            widget.arabic
                                ? 'مغامرة الألغاز'
                                : 'A puzzle adventure',
                            style: const TextStyle(
                              color: PQColors.gold,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ]),
                      ),
                    ),
                  ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Four original jigsaw pieces flying in from the corners, snapping into a
/// 2x2 mark with a slight overshoot, then a diagonal shine sweep.
class _LogoMarkPainter extends CustomPainter {
  const _LogoMarkPainter(this.t);

  /// 0..1 assemble progress.
  final double t;

  static const _colors = <Color>[
    PQColors.primary,
    PQColors.gold,
    PQColors.purple,
    PQColors.actionGreen,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / 2;
    final gap = cell * 0.045;
    // Subtle parallax breathing once assembled (kept tiny and decorative).
    final floatY = t >= 1 ? 0.0 : math.sin(t * math.pi) * -4;
    for (var i = 0; i < 4; i++) {
      final col = i % 2;
      final row = i ~/ 2;
      // Stagger each piece, ease with a gentle overshoot on landing.
      final local = ((t - i * 0.12) / 0.62).clamp(0.0, 1.0);
      final eased = Curves.easeOutBack.transform(local);
      final from = Offset(
        (col == 0 ? -1 : 1) * cell * 1.15,
        (row == 0 ? -1 : 1) * cell * 1.15,
      );
      final offset = from * (1 - eased) + Offset(0, floatY * eased);
      final rect = Rect.fromLTWH(
        col * cell + gap + offset.dx,
        row * cell + gap + offset.dy,
        cell - gap * 2,
        cell - gap * 2,
      );
      canvas.save();
      canvas.translate(rect.center.dx, rect.center.dy);
      canvas.rotate((1 - eased) * (i.isEven ? -0.35 : 0.35));
      canvas.translate(-rect.center.dx, -rect.center.dy);
      final paint = Paint()..color = _colors[i].withValues(alpha: local);
      final body = RRect.fromRectAndRadius(rect, Radius.circular(cell * 0.18));
      canvas.drawRRect(body, paint);
      // Jigsaw knob pointing toward the centre of the mark.
      final knobCenter = Offset(
        col == 0 ? rect.right : rect.left,
        rect.center.dy,
      );
      canvas.drawCircle(knobCenter, cell * 0.16, paint);
      // Soft top highlight for a polished, slightly 3D feel.
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(rect.left, rect.top, rect.width, rect.height * 0.42),
          Radius.circular(cell * 0.18),
        ),
        Paint()..color = Colors.white.withValues(alpha: 0.14 * local),
      );
      canvas.restore();
    }
    // Shine sweep after assembly.
    final shine = ((t - 0.72) / 0.28).clamp(0.0, 1.0);
    if (shine > 0 && shine < 1) {
      final bounds = Offset.zero & size;
      canvas.save();
      canvas.clipRRect(
          RRect.fromRectAndRadius(bounds, Radius.circular(cell * 0.2)));
      final x = -size.width * 0.4 + shine * size.width * 1.8;
      final band = Rect.fromLTWH(x, 0, size.width * 0.35, size.height);
      canvas.drawRect(
        band,
        Paint()
          ..shader = LinearGradient(
            colors: [
              Colors.transparent,
              Colors.white.withValues(alpha: 0.22),
              Colors.transparent,
            ],
          ).createShader(band),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _LogoMarkPainter oldDelegate) =>
      oldDelegate.t != t;
}
