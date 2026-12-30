import 'package:flutter/material.dart';

import 'profile_models.dart';
import 'profile_theme.dart';

/// Animated statistics dashboard: puzzles solved, stars, best time, daily
/// streak, accuracy and perfect solves.
///
/// Counters count up once when built (and re-animate when values change).
/// When the platform requests reduced motion the final values are shown
/// immediately.
class StatsDashboard extends StatelessWidget {
  const StatsDashboard({super.key, required this.stats, this.animate = true});

  final PlayerStats stats;

  /// Hosts can disable the count-up (e.g. inside the share card snapshot).
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = !animate || MediaQuery.disableAnimationsOf(context);
    final tiles = <_StatTile>[
      _StatTile(
        icon: Icons.extension_rounded,
        label: 'لغز مكتمل',
        value: stats.puzzlesSolved.toDouble(),
        format: (v) => formatProfileCount(v.round()),
        color: ProfilePalette.purple,
      ),
      _StatTile(
        icon: Icons.star_rounded,
        label: 'نجمة مجمّعة',
        value: stats.totalStars.toDouble(),
        format: (v) => formatProfileCount(v.round()),
        color: ProfilePalette.gold,
      ),
      _StatTile(
        icon: Icons.timer_rounded,
        label: 'أفضل وقت',
        // Animate whole seconds, then format as m:ss.
        value: stats.bestTime.inSeconds.toDouble(),
        format: (v) => stats.hasBestTime
            ? formatProfileDuration(Duration(seconds: v.round()))
            : '—',
        color: const Color(0xFF3FA9F5),
      ),
      _StatTile(
        icon: Icons.local_fire_department_rounded,
        label: 'يوم متتالٍ',
        value: stats.streakDays.toDouble(),
        format: (v) => formatProfileCount(v.round()),
        color: const Color(0xFFFF7A45),
      ),
      _StatTile(
        icon: Icons.track_changes_rounded,
        label: 'الدقة',
        value: stats.accuracyPercent.toDouble(),
        format: (v) => '${v.round()}٪',
        color: ProfilePalette.success,
      ),
      _StatTile(
        icon: Icons.workspace_premium_rounded,
        label: 'حل مثالي',
        value: stats.perfectSolves.toDouble(),
        format: (v) => formatProfileCount(v.round()),
        color: ProfilePalette.danger,
      ),
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: tiles.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 0.92,
      ),
      itemBuilder: (context, index) =>
          _StatCard(tile: tiles[index], reduceMotion: reduceMotion),
    );
  }
}

class _StatTile {
  const _StatTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.format,
    required this.color,
  });

  final IconData icon;
  final String label;
  final double value;
  final String Function(double) format;
  final Color color;
}

class _StatCard extends StatelessWidget {
  const _StatCard({required this.tile, required this.reduceMotion});

  final _StatTile tile;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: profileCardDecoration(radius: 18),
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: tile.color.withValues(alpha: 0.18),
              shape: BoxShape.circle,
            ),
            child: Icon(tile.icon, color: tile.color, size: 20),
          ),
          const SizedBox(height: 6),
          TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: tile.value),
            duration:
                reduceMotion ? Duration.zero : const Duration(milliseconds: 900),
            curve: Curves.easeOutCubic,
            builder: (context, value, _) => Text(
              tile.format(value),
              maxLines: 1,
              style: const TextStyle(
                color: ProfilePalette.white,
                fontSize: 19,
                fontWeight: FontWeight.w900,
                height: 1.1,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            tile.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: ProfilePalette.muted,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
