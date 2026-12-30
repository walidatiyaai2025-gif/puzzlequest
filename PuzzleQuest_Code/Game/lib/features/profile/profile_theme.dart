import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'profile_models.dart';

/// Visual tokens for the profile feature, built on the approved [PQColors]
/// palette so the feature matches the rest of the game.
abstract final class ProfilePalette {
  static const background = PQColors.background;
  static const surface = PQColors.surface;
  static const primary = PQColors.primary;
  static const purple = PQColors.purple;
  static const gold = PQColors.gold;
  static const success = PQColors.success;
  static const danger = PQColors.danger;
  static const white = PQColors.white;
  static const muted = PQColors.muted;

  /// Slightly lifted panel used for cards inside the profile screen.
  static const card = Color(0xFF2C1A5E);
  static const cardBorder = Color(0xFF4A2E8F);

  /// Dark silhouette tint for locked stickers/badges.
  static const silhouette = Color(0xFF1B0F3D);

  static Color rarity(BadgeRarity rarity) => switch (rarity) {
        BadgeRarity.common => const Color(0xFF9DB2CE),
        BadgeRarity.rare => const Color(0xFF3FA9F5),
        BadgeRarity.epic => const Color(0xFFB45CFF),
        BadgeRarity.legendary => PQColors.gold,
      };

  static List<Color> rarityGradient(BadgeRarity rarity) => switch (rarity) {
        BadgeRarity.common => const [Color(0xFFB8C6DB), Color(0xFF7E93B5)],
        BadgeRarity.rare => const [Color(0xFF6FD3FF), Color(0xFF2B7DE0)],
        BadgeRarity.epic => const [Color(0xFFD18CFF), Color(0xFF8F3DF4)],
        BadgeRarity.legendary => const [Color(0xFFFFE29A), Color(0xFFFF9E2C)],
      };

  /// Frame ring gradient stops, drawn by the avatar frame painter.
  static List<Color> frameGradient(AvatarFrameStyle style) => switch (style) {
        AvatarFrameStyle.none => const [Colors.transparent, Colors.transparent],
        AvatarFrameStyle.classicGold =>
          const [Color(0xFFFFE29A), Color(0xFFFFBB31), Color(0xFFB97A12)],
        AvatarFrameStyle.royalCrown =>
          const [Color(0xFFFFF3C4), Color(0xFFFFBB31), Color(0xFF8F3DF4)],
        AvatarFrameStyle.laurel =>
          const [Color(0xFFB8F59A), Color(0xFF39D45E), Color(0xFF1E7A34)],
        AvatarFrameStyle.neonGlow =>
          const [Color(0xFF6FF7FF), Color(0xFF3FA9F5), Color(0xFFB45CFF)],
        AvatarFrameStyle.rainbow => const [
            Color(0xFFFF6B8A),
            Color(0xFFFFBB31),
            Color(0xFF39D45E),
            Color(0xFF3FA9F5),
            Color(0xFFB45CFF),
          ],
      };

  /// Backdrop tint for a collection world page from its accent seed.
  static Color worldAccent(int seed) =>
      HSLColor.fromAHSL(1, seed % 360, 0.55, 0.55).toColor();
}

/// Maps the Flutter-free [ProfileGlyph] vocabulary to Material icons.
IconData profileGlyphIcon(ProfileGlyph glyph) => switch (glyph) {
      ProfileGlyph.star => Icons.star_rounded,
      ProfileGlyph.trophy => Icons.emoji_events_rounded,
      ProfileGlyph.flame => Icons.local_fire_department_rounded,
      ProfileGlyph.bolt => Icons.bolt_rounded,
      ProfileGlyph.target => Icons.track_changes_rounded,
      ProfileGlyph.puzzle => Icons.extension_rounded,
      ProfileGlyph.crown => Icons.workspace_premium_rounded,
      ProfileGlyph.gem => Icons.diamond_rounded,
      ProfileGlyph.moon => Icons.nightlight_round,
      ProfileGlyph.sun => Icons.wb_sunny_rounded,
      ProfileGlyph.tree => Icons.park_rounded,
      ProfileGlyph.castle => Icons.castle_rounded,
      ProfileGlyph.balloon => Icons.air_rounded,
      ProfileGlyph.snow => Icons.ac_unit_rounded,
      ProfileGlyph.leaf => Icons.eco_rounded,
      ProfileGlyph.rocket => Icons.rocket_launch_rounded,
      ProfileGlyph.heart => Icons.favorite_rounded,
      ProfileGlyph.medal => Icons.military_tech_rounded,
      ProfileGlyph.compass => Icons.explore_rounded,
      ProfileGlyph.key => Icons.key_rounded,
    };

/// Shared card decoration for profile surfaces.
BoxDecoration profileCardDecoration({Color? borderColor, double radius = 20}) {
  return BoxDecoration(
    color: ProfilePalette.card,
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: borderColor ?? ProfilePalette.cardBorder),
  );
}

/// Section heading used across the profile screen (Arabic, RTL-friendly).
class ProfileSectionTitle extends StatelessWidget {
  const ProfileSectionTitle({
    super.key,
    required this.title,
    this.icon,
    this.trailing,
  });

  final String title;
  final IconData? icon;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        if (icon != null) ...[
          Icon(icon, color: ProfilePalette.gold, size: 22),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              color: ProfilePalette.white,
              fontSize: 19,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}
