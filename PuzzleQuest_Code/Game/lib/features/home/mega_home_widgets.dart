import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/guide_policy.dart';
import '../../core/life_motion_policy.dart';
import '../../widgets/guide_mascot.dart';
import 'mega_home_models.dart';

/// Building blocks for MegaHomeScreen. All code-drawn, Arabic-first,
/// reduced-motion aware. None of these widgets grant economy/progress —
/// they render integrator-supplied state and forward taps.

const _ink = Color(0xFF12312A);
const _card = Color(0xF2FFFFFF);

/// Small pill badge, e.g. «مجاني» on the wheel card.
class MegaHomeBadge extends StatelessWidget {
  const MegaHomeBadge({super.key, required this.label, this.color});

  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color ?? const Color(0xFFE5484D),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

/// Coin/gem wallet chip with a code-drawn gradient coin.
class MegaHomeWalletChip extends StatelessWidget {
  const MegaHomeWalletChip({
    super.key,
    required this.amount,
    required this.semanticsLabel,
    this.icon = Icons.star_rounded,
    this.gradient = const [Color(0xFFF7B733), Color(0xFFFC4A1A)],
    this.onTap,
  });

  final int amount;
  final String semanticsLabel;
  final IconData icon;
  final List<Color> gradient;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final chip = Container(
      padding: const EdgeInsetsDirectional.fromSTEB(6, 5, 12, 5),
      decoration: BoxDecoration(
        color: const Color(0x66000000),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(colors: gradient),
              border: Border.all(color: Colors.white70, width: 1.5),
            ),
            child: Icon(icon, size: 14, color: Colors.white),
          ),
          const SizedBox(width: 6),
          Text(
            megaHomeFormatCount(amount),
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 14,
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 4),
            const Icon(Icons.add_circle_rounded, size: 18, color: Colors.white),
          ],
        ],
      ),
    );
    return Semantics(
      button: onTap != null,
      label: '$semanticsLabel: ${megaHomeFormatCount(amount)}',
      child: onTap == null
          ? chip
          : InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(999),
              child: chip,
            ),
    );
  }
}

/// Level badge + XP bar with a travelling shimmer; stronger celebration
/// shimmer + «مستوى جديد!» chip when [MegaHomePlayer.justLeveledUp].
class MegaHomeXpBar extends StatefulWidget {
  const MegaHomeXpBar({
    super.key,
    required this.player,
    this.reduceMotion = false,
  });

  final MegaHomePlayer player;
  final bool reduceMotion;

  @override
  State<MegaHomeXpBar> createState() => _MegaHomeXpBarState();
}

class _MegaHomeXpBarState extends State<MegaHomeXpBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shimmer = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  @override
  void initState() {
    super.initState();
    if (!widget.reduceMotion) _shimmer.repeat();
  }

  @override
  void didUpdateWidget(MegaHomeXpBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.reduceMotion && _shimmer.isAnimating) _shimmer.stop();
    if (!widget.reduceMotion && !_shimmer.isAnimating) _shimmer.repeat();
  }

  @override
  void dispose() {
    _shimmer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    return Semantics(
      label: 'المستوى ${player.level}، '
          '${player.xp} من ${player.xpForNextLevel} نقطة خبرة',
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                colors: [Color(0xFF6A3DF0), Color(0xFF00B4DB)],
              ),
              border: Border.all(color: Colors.white, width: 2.5),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF6A3DF0)
                      .withValues(alpha: player.justLeveledUp ? 0.75 : 0.35),
                  blurRadius: player.justLeveledUp ? 18 : 8,
                ),
              ],
            ),
            alignment: Alignment.center,
            child: Text(
              '${player.level}',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
                fontSize: 20,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                      'المستوى ${player.level}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                        shadows: [Shadow(color: Colors.black38, blurRadius: 4)],
                      ),
                      ),
                    ),
                    if (player.justLeveledUp) ...[
                      const SizedBox(width: 8),
                      const MegaHomeBadge(
                        label: 'مستوى جديد!',
                        color: Color(0xFFF59E0B),
                      ),
                    ],
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'بقي ${player.xpRemaining} للمستوى التالي',
                        textAlign: TextAlign.end,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            const TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: SizedBox(
                    height: 14,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Container(color: const Color(0x55000000)),
                        FractionallySizedBox(
                          alignment: AlignmentDirectional.centerStart,
                          widthFactor: player.xpFraction,
                          child: AnimatedBuilder(
                            animation: _shimmer,
                            builder: (context, _) {
                              final sweep = widget.reduceMotion
                                  ? 0.5
                                  : _shimmer.value;
                              return DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: const [
                                      Color(0xFF00C9A7),
                                      Color(0xFF92FE9D),
                                      Color(0xFFFFFFFF),
                                      Color(0xFF92FE9D),
                                      Color(0xFF00C9A7),
                                    ],
                                    stops: [
                                      0,
                                      (sweep - 0.25).clamp(0.0, 1.0),
                                      sweep,
                                      (sweep + 0.25).clamp(0.0, 1.0),
                                      1,
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Noor the owl (existing [GuideMascot]) with an Arabic greeting bubble.
class MegaHomeNoorGreeting extends StatelessWidget {
  const MegaHomeNoorGreeting({
    super.key,
    required this.message,
    this.celebrating = false,
    this.reduceMotion = false,
    this.onTap,
  });

  final String message;
  final bool celebrating;
  final bool reduceMotion;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        GuideMascot(
          expression:
              celebrating ? GuideExpression.happy : GuideExpression.idle,
          quality: reduceMotion ? LifeQuality.still : LifeQuality.full,
          size: 68,
          semanticsLabel: 'نور، مرشدتك في اللعبة',
        ),
        const SizedBox(width: 4),
        Flexible(
          child: Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: _card,
              borderRadius: BorderRadius.circular(18),
              boxShadow: const [
                BoxShadow(color: Colors.black26, blurRadius: 10, offset: Offset(0, 4)),
              ],
            ),
            child: Text(
              message,
              style: const TextStyle(
                color: _ink,
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                height: 1.35,
              ),
            ),
          ),
        ),
      ],
    );
    if (onTap == null) return row;
    return InkWell(onTap: onTap, borderRadius: BorderRadius.circular(18), child: row);
  }
}

/// Big pulsing «العب الآن» quick-play button.
class MegaHomeQuickPlayButton extends StatefulWidget {
  const MegaHomeQuickPlayButton({
    super.key,
    required this.onTap,
    this.label = 'العب الآن',
    this.subtitle,
    this.reduceMotion = false,
  });

  final VoidCallback? onTap;
  final String label;

  /// e.g. «أكمل: الوادي الأخضر ١٣» supplied by the integrator.
  final String? subtitle;
  final bool reduceMotion;

  @override
  State<MegaHomeQuickPlayButton> createState() =>
      _MegaHomeQuickPlayButtonState();
}

class _MegaHomeQuickPlayButtonState extends State<MegaHomeQuickPlayButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  bool get _animates => !widget.reduceMotion && widget.onTap != null;

  @override
  void initState() {
    super.initState();
    if (_animates) _pulse.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(MegaHomeQuickPlayButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_animates && !_pulse.isAnimating) _pulse.repeat(reverse: true);
    if (!_animates && _pulse.isAnimating) _pulse.stop();
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, child) {
        final scale = _animates ? 1 + 0.025 * _pulse.value : 1.0;
        return Transform.scale(scale: scale, child: child);
      },
      child: Semantics(
        button: true,
        label: widget.subtitle == null
            ? widget.label
            : '${widget.label}، ${widget.subtitle}',
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: const ValueKey('mega-home-quick-play'),
            onTap: widget.onTap,
            borderRadius: BorderRadius.circular(24),
            child: Ink(
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFFF8A00), Color(0xFFE5484D)],
                ),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: Colors.white, width: 2),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x66E5484D),
                    blurRadius: 22,
                    offset: Offset(0, 8),
                  ),
                ],
              ),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.play_arrow_rounded,
                        color: Colors.white, size: 34),
                    const SizedBox(width: 8),
                    Flexible(
                        child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 23,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        if (widget.subtitle != null)
                          Text(
                            widget.subtitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                        )),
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

/// One daily-hub card (wheel / challenge / missions / streak).
class MegaHomeDailyCard extends StatelessWidget {
  const MegaHomeDailyCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.gradient,
    this.badgeLabel,
    this.progress,
    this.onTap,
    this.iconOverride,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final List<Color> gradient;
  final String? badgeLabel;

  /// Optional 0..1 mini progress bar (missions).
  final double? progress;
  final VoidCallback? onTap;

  /// Custom leading art (e.g. the animated streak flame).
  final Widget? iconOverride;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: onTap != null,
      label: '$title، $subtitle',
      child: Material(
        color: _card,
        borderRadius: BorderRadius.circular(20),
        elevation: 3,
        shadowColor: Colors.black38,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Stack(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    iconOverride ??
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(colors: gradient),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Icon(icon, color: Colors.white, size: 24),
                        ),
                    const SizedBox(height: 8),
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: _ink,
                        fontWeight: FontWeight.w900,
                        fontSize: 15.5,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Color(0xFF5A6E66), fontSize: 12),
                    ),
                    if (progress != null) ...[
                      const SizedBox(height: 7),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: progress!.clamp(0.0, 1.0).toDouble(),
                          minHeight: 6,
                          backgroundColor: const Color(0xFFE3EDE7),
                          valueColor:
                              AlwaysStoppedAnimation<Color>(gradient.first),
                        ),
                      ),
                    ],
                  ],
                ),
                if (badgeLabel != null)
                  PositionedDirectional(
                    top: 0,
                    end: 0,
                    child: MegaHomeBadge(label: badgeLabel!),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Animated streak flame (code-drawn, flickers unless reduced motion).
class MegaHomeStreakFlame extends StatefulWidget {
  const MegaHomeStreakFlame({
    super.key,
    required this.days,
    this.reduceMotion = false,
  });

  final int days;
  final bool reduceMotion;

  @override
  State<MegaHomeStreakFlame> createState() => _MegaHomeStreakFlameState();
}

class _MegaHomeStreakFlameState extends State<MegaHomeStreakFlame>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flicker = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );

  @override
  void initState() {
    super.initState();
    if (!widget.reduceMotion && widget.days > 0) {
      _flicker.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _flicker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lit = widget.days > 0;
    return AnimatedBuilder(
      animation: _flicker,
      builder: (context, _) {
        final wobble = (widget.reduceMotion || !lit)
            ? 0.0
            : math.sin(_flicker.value * math.pi) * 0.06;
        return Transform.rotate(
          angle: wobble,
          child: CustomPaint(
            size: const Size(42, 42),
            painter: _FlamePainter(lit: lit),
          ),
        );
      },
    );
  }
}

class _FlamePainter extends CustomPainter {
  const _FlamePainter({required this.lit});

  final bool lit;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    Path flame(double scale, double lift) {
      final cx = w / 2;
      return Path()
        ..moveTo(cx, h * (0.04 + lift))
        ..quadraticBezierTo(
            cx + w * 0.30 * scale, h * 0.38, cx + w * 0.26 * scale, h * 0.66)
        ..quadraticBezierTo(
            cx + w * 0.22 * scale, h * 0.94, cx, h * 0.96)
        ..quadraticBezierTo(
            cx - w * 0.22 * scale, h * 0.94, cx - w * 0.26 * scale, h * 0.66)
        ..quadraticBezierTo(
            cx - w * 0.34 * scale, h * 0.42, cx - w * 0.10 * scale, h * 0.26)
        ..quadraticBezierTo(cx - w * 0.02, h * 0.16, cx, h * (0.04 + lift))
        ..close();
    }

    canvas.drawPath(
      flame(1, 0),
      Paint()..color = lit ? const Color(0xFFF97316) : const Color(0xFFB9C4BE),
    );
    canvas.drawPath(
      flame(0.62, 0.16),
      Paint()..color = lit ? const Color(0xFFFBBF24) : const Color(0xFFD3DCD7),
    );
    canvas.drawPath(
      flame(0.34, 0.30),
      Paint()..color = lit ? const Color(0xFFFFF3C4) : const Color(0xFFE7EEEA),
    );
  }

  @override
  bool shouldRepaint(_FlamePainter oldDelegate) => oldDelegate.lit != lit;
}

/// Shimmer placeholder block for the loading state.
class MegaHomeShimmer extends StatefulWidget {
  const MegaHomeShimmer({
    super.key,
    this.height = 90,
    this.borderRadius = 20,
    this.reduceMotion = false,
  });

  final double height;
  final double borderRadius;
  final bool reduceMotion;

  @override
  State<MegaHomeShimmer> createState() => _MegaHomeShimmerState();
}

class _MegaHomeShimmerState extends State<MegaHomeShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  );

  @override
  void initState() {
    super.initState();
    if (!widget.reduceMotion) _controller.repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final sweep = widget.reduceMotion ? 0.5 : _controller.value;
        return Container(
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.borderRadius),
            gradient: LinearGradient(
              colors: const [
                Color(0x59FFFFFF),
                Color(0xB3FFFFFF),
                Color(0x59FFFFFF),
              ],
              stops: [
                (sweep - 0.35).clamp(0.0, 1.0),
                sweep,
                (sweep + 0.35).clamp(0.0, 1.0),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Friendly empty state (e.g. no published worlds yet).
class MegaHomeEmptyState extends StatelessWidget {
  const MegaHomeEmptyState({
    super.key,
    this.title = 'لا توجد عوالم منشورة بعد',
    this.message = 'نور تجهّز لك مغامرة جديدة… عُد قريباً!',
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('mega-home-empty'),
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.explore_off_rounded,
              size: 44, color: Color(0xFF7A9186)),
          const SizedBox(height: 10),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: _ink,
              fontWeight: FontWeight.w900,
              fontSize: 16.5,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF5A6E66), fontSize: 13),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 12),
            FilledButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
  }
}
