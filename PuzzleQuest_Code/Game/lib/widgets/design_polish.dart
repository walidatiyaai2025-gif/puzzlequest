import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Wave-2 page-design polish: original, code-drawn presentation widgets for
/// the home, worlds and win screens. Nothing here mints coins, stars,
/// unlocks or spins; every value shown is passed in from existing
/// server-authoritative state and this file only renders it.
///
/// All layout uses directional padding/alignment so the same widgets work
/// in the English (LTR) UI and the Arabic (RTL) screens, and every
/// animation collapses to its final state when reduced motion is on
/// (explicit flag or [MediaQueryData.disableAnimations]).

bool _reducedMotion(BuildContext context, bool flag) =>
    flag || MediaQuery.disableAnimationsOf(context);

// ---------------------------------------------------------------------------
// Pure animation/format helpers (unit-tested without a widget tree).
// ---------------------------------------------------------------------------

/// Scale of win-screen star [index] at overall celebration progress [t]
/// (0..1). Earned stars pop in one after another with a small overshoot;
/// unearned stars never move. At t=1 every star is exactly scale 1.
double starPopScale(double t, int index, {required bool earned}) {
  if (!earned) return 1;
  // Each star owns a staggered window; windows overlap slightly so the
  // sequence feels continuous rather than three separate pops.
  const start = [0.0, 0.22, 0.44];
  const span = 0.56;
  final local = ((t.clamp(0.0, 1.0) - start[index.clamp(0, 2)]) / span)
      .clamp(0.0, 1.0);
  if (local <= 0) return 0;
  if (local >= 1) return 1;
  // easeOutBack-style overshoot, bounded so the star never explodes.
  const overshoot = 1.70158;
  final u = local - 1;
  final eased = 1 + (overshoot + 1) * u * u * u + overshoot * u * u;
  return eased.clamp(0.0, 1.18);
}

/// Opacity companion to [starPopScale]: earned stars fade in with their
/// pop; unearned stars stay at their dim resting opacity.
double starPopOpacity(double t, int index, {required bool earned}) {
  if (!earned) return 0.38;
  const start = [0.0, 0.22, 0.44];
  final local = ((t.clamp(0.0, 1.0) - start[index.clamp(0, 2)]) / 0.3)
      .clamp(0.0, 1.0);
  return local;
}

/// Coin count-up value at progress [t]: eased, monotonic, and exactly
/// [total] at t=1 (and 0 at t=0 for a positive award).
int coinCountUpValue(double t, int total) {
  if (total <= 0) return total;
  final clamped = t.clamp(0.0, 1.0);
  if (clamped >= 1) return total;
  final eased = 1 - math.pow(1 - clamped, 3).toDouble();
  return (total * eased).floor().clamp(0, total);
}

/// Compact countdown text for the next free wheel spin, e.g. `5h 12m`,
/// `12m`, `<1m`. Language-neutral digits/units; callers add the sentence.
String formatWheelCountdown(Duration remaining) {
  if (remaining <= Duration.zero) return '0m';
  final minutes = remaining.inMinutes;
  if (minutes < 1) return '<1m';
  final hours = minutes ~/ 60;
  final mins = minutes % 60;
  if (hours <= 0) return '${mins}m';
  return mins == 0 ? '${hours}h' : '${hours}h ${mins}m';
}

// ---------------------------------------------------------------------------
// Home: daily-wheel entry point.
// ---------------------------------------------------------------------------

/// Slim home entry for the daily wheel (screen 43). [statusLabel] is the
/// already-localized availability/countdown sentence derived by the caller
/// from the existing `rewards/wheel` state; [freeAvailable] only controls
/// the badge emphasis. Tapping always navigates to the wheel screen, which
/// remains the authority on whether a spin can actually be taken.
class HomeWheelEntry extends StatelessWidget {
  const HomeWheelEntry({
    super.key,
    required this.title,
    required this.statusLabel,
    required this.freeAvailable,
    required this.onTap,
    this.height = 52,
    this.entryKey = const ValueKey('home-wheel-entry'),
  });

  final String title;
  final String statusLabel;
  final bool freeAvailable;
  final VoidCallback onTap;
  final double height;
  final Key entryKey;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Semantics(
      button: true,
      label: '$title — $statusLabel',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: entryKey,
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            height: height,
            padding: const EdgeInsetsDirectional.only(start: 10, end: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: const LinearGradient(
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
                colors: [Color(0xFF6D2BD1), Color(0xFF2A1458), Color(0xFF4C1D95)],
                stops: [0, .55, 1],
              ),
              border: Border.all(
                color: freeAvailable
                    ? PQColors.gold
                    : PQColors.gold.withValues(alpha: .45),
                width: freeAvailable ? 2 : 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: PQColors.primary.withValues(alpha: .45),
                  blurRadius: 14,
                  offset: const Offset(0, 5),
                ),
                const BoxShadow(
                  color: Color(0x66000000),
                  blurRadius: 6,
                  offset: Offset(0, 3),
                ),
              ],
            ),
            child: Row(children: [
              // Original code-drawn mini wheel; no raster asset involved.
              SizedBox.square(
                dimension: math.min(38, height - 12),
                child: const CustomPaint(painter: _MiniWheelPainter()),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w900,
                            color: PQColors.white)),
                    Text(statusLabel,
                        key: const ValueKey('home-wheel-status'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: freeAvailable
                                ? PQColors.gold
                                : PQColors.muted)),
                  ],
                ),
              ),
              if (freeAvailable)
                Container(
                  key: const ValueKey('home-wheel-free-badge'),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: PQColors.gold,
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: const [
                      BoxShadow(
                          color: Color(0x66FFBB31),
                          blurRadius: 8,
                          offset: Offset(0, 2)),
                    ],
                  ),
                  child: const Text('FREE',
                      textDirection: TextDirection.ltr,
                      style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFF3A1C00))),
                ),
              const SizedBox(width: 2),
              Icon(rtl ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
                  color: PQColors.gold, size: 22),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Eight alternating token-coloured segments with a gold rim and hub —
/// drawn, not copied from any artwork.
class _MiniWheelPainter extends CustomPainter {
  const _MiniWheelPainter();

  static const _palette = [
    PQColors.gold,
    PQColors.primary,
    PQColors.actionGreen,
    PQColors.danger,
    PQColors.purple,
    PQColors.gold,
    PQColors.primary,
    PQColors.actionGreen,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 1.5;
    final rect = Rect.fromCircle(center: center, radius: radius);
    const sweep = 2 * math.pi / 8;
    for (var i = 0; i < 8; i++) {
      canvas.drawArc(rect, -math.pi / 2 + i * sweep, sweep, true,
          Paint()..color = _palette[i]);
    }
    canvas.drawCircle(
        center,
        radius,
        Paint()
          ..color = PQColors.gold
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5);
    canvas.drawCircle(center, radius * .24,
        Paint()..color = PQColors.surface);
    canvas.drawCircle(
        center,
        radius * .24,
        Paint()
          ..color = PQColors.gold
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6);
    // Pointer notch at the top.
    final notch = Path()
      ..moveTo(center.dx - 4, 0)
      ..lineTo(center.dx + 4, 0)
      ..lineTo(center.dx, 7)
      ..close();
    canvas.drawPath(notch, Paint()..color = PQColors.gold);
  }

  @override
  bool shouldRepaint(_MiniWheelPainter oldDelegate) => false;
}

// ---------------------------------------------------------------------------
// Worlds: per-world progress bar with locked / completed states.
// ---------------------------------------------------------------------------

enum WorldCardState { locked, inProgress, completed, unconfirmed }

/// Progress bar for a world card. [fraction] is the confirmed completion
/// fraction (null while progress is unconfirmed, e.g. offline); [label] is
/// the already-localized `x/y stages · %` (or state) sentence. The bar
/// fills from the directional start, so it reads correctly in RTL.
class WorldProgressBar extends StatelessWidget {
  const WorldProgressBar({
    super.key,
    required this.state,
    required this.fraction,
    required this.label,
  });

  final WorldCardState state;
  final double? fraction;
  final String label;

  @override
  Widget build(BuildContext context) {
    final completed = state == WorldCardState.completed;
    final locked = state == WorldCardState.locked;
    final value = (fraction ?? 0).clamp(0.0, 1.0);
    final fill = completed
        ? PQColors.success
        : locked
            ? PQColors.muted
            : PQColors.gold;
    return Semantics(
      label: label,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(children: [
            Icon(
              completed
                  ? Icons.check_circle_rounded
                  : locked
                      ? Icons.lock_rounded
                      : Icons.flag_rounded,
              size: 15,
              color: fill,
            ),
            const SizedBox(width: 5),
            Expanded(
              child: Text(label,
                  key: const ValueKey('world-progress-label'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: completed ? PQColors.success : PQColors.white,
                      shadows: const [
                        Shadow(color: Color(0xAA000000), blurRadius: 4),
                      ])),
            ),
          ]),
          const SizedBox(height: 5),
          Container(
            height: 9,
            decoration: BoxDecoration(
              color: PQColors.background.withValues(alpha: .82),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: Colors.white.withValues(alpha: .22)),
              boxShadow: const [
                BoxShadow(
                    color: Color(0x55000000),
                    blurRadius: 4,
                    offset: Offset(0, 2)),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: FractionallySizedBox(
                  widthFactor: value,
                  heightFactor: 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      gradient: LinearGradient(
                        begin: AlignmentDirectional.centerStart,
                        end: AlignmentDirectional.centerEnd,
                        colors: [
                          fill.withValues(alpha: .75),
                          fill,
                          Colors.white.withValues(alpha: .85),
                        ],
                        stops: const [0, .72, 1],
                      ),
                      boxShadow: [
                        BoxShadow(
                            color: fill.withValues(alpha: .55),
                            blurRadius: 6),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Win screen: sequential stars + coin count-up.
// ---------------------------------------------------------------------------

/// The three rating stars, popping in sequentially (centre star largest).
/// With reduced motion the final state renders immediately. Earned stars
/// are gradient-filled drawn icons; no raster star art is used.
class WinCelebrationStars extends StatelessWidget {
  const WinCelebrationStars({
    super.key,
    required this.rating,
    this.reduceMotion = false,
  });

  final int rating;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final still = _reducedMotion(context, reduceMotion);
    final earned = rating.clamp(0, 3);
    Widget row(double t) => Row(
          mainAxisAlignment: MainAxisAlignment.center,
          textDirection: TextDirection.ltr,
          children: [
            for (var i = 0; i < 3; i++)
              SizedBox(
                width: i == 1 ? 72 : 58,
                height: 84,
                child: Opacity(
                  key: ValueKey('win-star-opacity-$i'),
                  opacity: still
                      ? (i < earned ? 1 : 0.38)
                      : starPopOpacity(t, i, earned: i < earned),
                  child: Transform.scale(
                    key: ValueKey('win-star-scale-$i'),
                    scale: still
                        ? 1
                        : starPopScale(t, i, earned: i < earned),
                    child: ShaderMask(
                      shaderCallback: (bounds) => const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0xFFFFF1A2),
                          Color(0xFFFFBC20),
                          Color(0xFFF2910A),
                        ],
                      ).createShader(bounds),
                      child: Icon(
                        i < earned
                            ? Icons.star_rounded
                            : Icons.star_border_rounded,
                        size: i == 1 ? 72 : 58,
                        color: Colors.white,
                        shadows: i < earned
                            ? const [
                                Shadow(
                                    color: Color(0x88FFBB31), blurRadius: 14),
                                Shadow(
                                    color: Color(0x66000000),
                                    offset: Offset(0, 3),
                                    blurRadius: 5),
                              ]
                            : null,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
    if (still) return row(1);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 1150),
      curve: Curves.linear,
      builder: (context, t, _) => row(t),
    );
  }
}

/// Coin award number counting up to the server-credited [amount]. The
/// final rendered value is always exactly [amount]; with reduced motion
/// it is shown immediately. Semantics always announce the final amount.
class CoinCountUpText extends StatelessWidget {
  const CoinCountUpText({
    super.key,
    required this.amount,
    this.reduceMotion = false,
    this.style,
  });

  final int amount;
  final bool reduceMotion;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final still = _reducedMotion(context, reduceMotion);
    Widget text(int value) => Text(
          '$value',
          key: const ValueKey('win-coin-count'),
          textDirection: TextDirection.ltr,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style ?? const TextStyle(fontWeight: FontWeight.w700),
        );
    if (still || amount <= 0) {
      return Semantics(label: '$amount', child: text(amount));
    }
    return Semantics(
      label: '$amount',
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: 1),
        // Starts as the last star pops, then settles on the exact award.
        duration: const Duration(milliseconds: 1250),
        curve: const Interval(0.3, 1, curve: Curves.linear),
        builder: (context, t, _) => text(coinCountUpValue(t, amount)),
      ),
    );
  }
}
