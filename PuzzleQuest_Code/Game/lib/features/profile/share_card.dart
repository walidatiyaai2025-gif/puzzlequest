import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'achievements_grid.dart';
import 'avatar_frame.dart';
import 'profile_models.dart';
import 'profile_theme.dart';

/// Renderable summary card for sharing a player's profile.
///
/// The card is a fixed-aspect, self-contained widget: wrap it in a
/// [RepaintBoundary] with a [GlobalKey] and call [captureShareCardPng] to get
/// PNG bytes the host can hand to the platform share sheet. This feature does
/// not share anything by itself.
class ProfileShareCard extends StatelessWidget {
  const ProfileShareCard({
    super.key,
    required this.data,
    this.avatarImage,
    this.width = 340,
  });

  final ProfileData data;
  final ImageProvider<Object>? avatarImage;
  final double width;

  @override
  Widget build(BuildContext context) {
    final stats = data.stats;
    final topBadges = [...data.achievements]
      ..sort((a, b) => b.rarity.weight.compareTo(a.rarity.weight));
    final shownBadges = topBadges
        .where((a) => a.state != AchievementState.locked)
        .take(4)
        .toList();

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        width: width,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          gradient: const LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: [
              Color(0xFF3B1B7A),
              ProfilePalette.surface,
              ProfilePalette.background,
            ],
          ),
          border: Border.all(color: ProfilePalette.gold, width: 2),
          boxShadow: [
            BoxShadow(
              color: ProfilePalette.primary.withValues(alpha: 0.45),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.extension_rounded,
                    color: ProfilePalette.gold, size: 20),
                SizedBox(width: 6),
                Text(
                  'PuzzleQuest',
                  style: TextStyle(
                    color: ProfilePalette.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.5,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            ProfileAvatar(
              initials: data.initials,
              image: avatarImage,
              frame: data.selectedFrame,
              level: data.level,
              levelProgress: data.levelFraction,
              size: 104,
            ),
            const SizedBox(height: 16),
            Text(
              data.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: ProfilePalette.white,
                fontSize: 24,
                fontWeight: FontWeight.w900,
              ),
            ),
            Text(
              data.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: ProfilePalette.gold,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                _ShareStat(
                  icon: Icons.extension_rounded,
                  value: formatProfileCount(stats.puzzlesSolved),
                  label: 'لغز',
                ),
                _ShareStat(
                  icon: Icons.star_rounded,
                  value: formatProfileCount(stats.totalStars),
                  label: 'نجمة',
                ),
                _ShareStat(
                  icon: Icons.local_fire_department_rounded,
                  value: formatProfileCount(stats.streakDays),
                  label: 'يوم متتالٍ',
                ),
                _ShareStat(
                  icon: Icons.track_changes_rounded,
                  value: '${stats.accuracyPercent}٪',
                  label: 'الدقة',
                ),
              ],
            ),
            if (shownBadges.isNotEmpty) ...[
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final badge in shownBadges)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      child: BadgeMedallion(
                        glyph: badge.glyph,
                        rarity: badge.rarity,
                        state: badge.state,
                        size: 46,
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 14),
            Text(
              'جمعت ${data.unlockedStickers} من ${data.totalStickers} ملصقًا'
              ' و${data.unlockedAchievementCount} إنجازًا — هل تستطيع التفوق عليّ؟',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: ProfilePalette.muted,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShareStat extends StatelessWidget {
  const _ShareStat({
    required this.icon,
    required this.value,
    required this.label,
  });

  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Icon(icon, color: ProfilePalette.gold, size: 20),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 1,
            style: const TextStyle(
              color: ProfilePalette.white,
              fontSize: 17,
              fontWeight: FontWeight.w900,
            ),
          ),
          Text(
            label,
            maxLines: 1,
            style: const TextStyle(
              color: ProfilePalette.muted,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Renders the [RepaintBoundary] identified by [boundaryKey] to PNG bytes.
///
/// Returns null when the boundary is not mounted/laid out yet. The host owns
/// what happens next (share sheet, save to gallery, …).
Future<Uint8List?> captureShareCardPng(
  GlobalKey boundaryKey, {
  double pixelRatio = 3,
}) async {
  final context = boundaryKey.currentContext;
  if (context == null) return null;
  final renderObject = context.findRenderObject();
  if (renderObject is! RenderRepaintBoundary) return null;
  final image = await renderObject.toImage(pixelRatio: pixelRatio);
  final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
  return byteData?.buffer.asUint8List();
}
