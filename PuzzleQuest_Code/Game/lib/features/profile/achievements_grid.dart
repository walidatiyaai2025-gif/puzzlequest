import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'profile_models.dart';
import 'profile_theme.dart';

/// Circular badge medallion: rarity-gradient disc, glyph icon, optional
/// silhouette treatment for locked badges and a soft glow for claim-ready.
class BadgeMedallion extends StatelessWidget {
  const BadgeMedallion({
    super.key,
    required this.glyph,
    required this.rarity,
    this.state = AchievementState.claimed,
    this.size = 64,
    this.glow = 0,
  });

  final ProfileGlyph glyph;
  final BadgeRarity rarity;
  final AchievementState state;
  final double size;

  /// 0..1 pulsing glow strength (driven by the grid for claim-ready cards).
  final double glow;

  @override
  Widget build(BuildContext context) {
    final locked = state == AchievementState.locked;
    final colors = ProfilePalette.rarityGradient(rarity);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: locked
            ? const LinearGradient(
                colors: [ProfilePalette.silhouette, ProfilePalette.silhouette],
              )
            : LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: colors,
              ),
        border: Border.all(
          color: locked
              ? ProfilePalette.cardBorder
              : ProfilePalette.white.withValues(alpha: 0.55),
          width: 2,
        ),
        boxShadow: glow > 0
            ? [
                BoxShadow(
                  color: ProfilePalette.gold.withValues(alpha: 0.35 + 0.4 * glow),
                  blurRadius: 10 + 14 * glow,
                  spreadRadius: 1 + 3 * glow,
                ),
              ]
            : null,
      ),
      alignment: Alignment.center,
      child: Icon(
        locked ? Icons.lock_rounded : profileGlyphIcon(glyph),
        size: size * 0.48,
        color: locked
            ? ProfilePalette.muted.withValues(alpha: 0.7)
            : ProfilePalette.white,
      ),
    );
  }
}

/// Grid of achievements with locked / in-progress / claim-ready / claimed
/// states, progress bars and a pulsing glow on claim-ready cards.
///
/// Claiming is callback-only: [onClaim] asks the host to perform the
/// server-authoritative claim; this widget never grants rewards or mutates
/// the achievement. Tapping a card reports through [onTap] (the host usually
/// opens [showBadgeDetailSheet]).
class AchievementsGrid extends StatefulWidget {
  const AchievementsGrid({
    super.key,
    required this.achievements,
    this.onClaim,
    this.onTap,
    this.crossAxisCount = 3,
  });

  final List<ProfileAchievement> achievements;
  final ValueChanged<ProfileAchievement>? onClaim;
  final ValueChanged<ProfileAchievement>? onTap;
  final int crossAxisCount;

  @override
  State<AchievementsGrid> createState() => _AchievementsGridState();
}

class _AchievementsGridState extends State<AchievementsGrid>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  bool get _hasClaimReady =>
      widget.achievements.any((a) => a.state == AchievementState.claimReady);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPulse();
  }

  @override
  void didUpdateWidget(AchievementsGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncPulse();
  }

  void _syncPulse() {
    final shouldPulse =
        _hasClaimReady && !MediaQuery.disableAnimationsOf(context);
    if (shouldPulse && !_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    } else if (!shouldPulse && _pulse.isAnimating) {
      _pulse.stop();
      _pulse.value = 0.6; // steady glow when motion is reduced
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.achievements.isEmpty) {
      return const _EmptyAchievements();
    }
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, _) {
        final glow = _pulse.isAnimating
            ? 0.5 + 0.5 * math.sin(_pulse.value * math.pi)
            : 0.6;
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: widget.achievements.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: widget.crossAxisCount,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 0.64,
          ),
          itemBuilder: (context, index) {
            final achievement = widget.achievements[index];
            return _AchievementCard(
              achievement: achievement,
              glow: achievement.state == AchievementState.claimReady ? glow : 0,
              onClaim: widget.onClaim == null
                  ? null
                  : () => widget.onClaim!(achievement),
              onTap: widget.onTap == null
                  ? null
                  : () => widget.onTap!(achievement),
            );
          },
        );
      },
    );
  }
}

class _EmptyAchievements extends StatelessWidget {
  const _EmptyAchievements();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: profileCardDecoration(),
      padding: const EdgeInsets.all(24),
      alignment: Alignment.center,
      child: const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.emoji_events_rounded,
              size: 40, color: ProfilePalette.muted),
          SizedBox(height: 8),
          Text(
            'لا إنجازات بعد — العب أول لغز لتبدأ مجموعتك!',
            textAlign: TextAlign.center,
            style: TextStyle(color: ProfilePalette.muted, fontSize: 14),
          ),
        ],
      ),
    );
  }
}

class _AchievementCard extends StatelessWidget {
  const _AchievementCard({
    required this.achievement,
    required this.glow,
    required this.onClaim,
    required this.onTap,
  });

  final ProfileAchievement achievement;
  final double glow;
  final VoidCallback? onClaim;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final state = achievement.state;
    final rarityColor = ProfilePalette.rarity(achievement.rarity);
    return Semantics(
      button: onTap != null,
      label: '${achievement.title}، ${achievement.rarity.arabicLabel}، '
          '${_stateLabel(state)}، ${achievement.progressLabel}',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          decoration: profileCardDecoration(
            radius: 18,
            borderColor: state == AchievementState.claimReady
                ? ProfilePalette.gold
                : null,
          ),
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
          child: Column(
            children: [
              BadgeMedallion(
                glyph: achievement.glyph,
                rarity: achievement.rarity,
                state: state,
                size: 56,
                glow: glow,
              ),
              const SizedBox(height: 6),
              Text(
                achievement.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: state == AchievementState.locked
                      ? ProfilePalette.muted
                      : ProfilePalette.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                achievement.rarity.arabicLabel,
                style: TextStyle(
                  color: rarityColor,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              if (state == AchievementState.claimReady)
                _ClaimButton(onPressed: onClaim)
              else if (state == AchievementState.claimed)
                const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.check_circle_rounded,
                        size: 16, color: ProfilePalette.success),
                    SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        'تم الاستلام',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: ProfilePalette.success,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                )
              else
                _ProgressBar(
                  fraction: achievement.fraction,
                  label: achievement.progressLabel,
                  color: rarityColor,
                ),
            ],
          ),
        ),
      ),
    );
  }

  static String _stateLabel(AchievementState state) => switch (state) {
        AchievementState.locked => 'مقفل',
        AchievementState.inProgress => 'قيد التقدم',
        AchievementState.claimReady => 'جاهز للاستلام',
        AchievementState.claimed => 'تم استلامه',
      };
}

class _ClaimButton extends StatelessWidget {
  const _ClaimButton({required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 34,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: ProfilePalette.gold,
          foregroundColor: const Color(0xFF4A2E00),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          minimumSize: const Size(0, 34),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: const Text(
          'استلم',
          style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14),
        ),
      ),
    );
  }
}

/// Rounded progress bar with a centred `n / target` label.
class ProfileProgressBar extends StatelessWidget {
  const ProfileProgressBar({
    super.key,
    required this.fraction,
    required this.label,
    this.color = ProfilePalette.gold,
    this.height = 16,
  });

  final double fraction;
  final String label;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    final clamped = fraction.isNaN ? 0.0 : fraction.clamp(0.0, 1.0).toDouble();
    return ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(height: height, color: ProfilePalette.silhouette),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FractionallySizedBox(
              widthFactor: clamped,
              child: Container(
                height: height,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [color.withValues(alpha: 0.75), color],
                  ),
                ),
              ),
            ),
          ),
          Text(
            label,
            style: TextStyle(
              color: ProfilePalette.white,
              fontSize: height * 0.68,
              fontWeight: FontWeight.w800,
              height: 1,
            ),
          ),
        ],
      ),
    );
  }
}

class _ProgressBar extends StatelessWidget {
  const _ProgressBar({
    required this.fraction,
    required this.label,
    required this.color,
  });

  final double fraction;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) =>
      ProfileProgressBar(fraction: fraction, label: label, color: color);
}
