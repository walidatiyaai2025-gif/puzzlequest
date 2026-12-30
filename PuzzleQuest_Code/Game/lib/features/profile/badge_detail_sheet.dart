import 'package:flutter/material.dart';

import 'achievements_grid.dart';
import 'profile_models.dart';
import 'profile_theme.dart';

/// Opens the badge detail sheet for [achievement].
///
/// The claim button (shown only when the badge is claim-ready) forwards to
/// [onClaim] and closes the sheet; granting the reward remains the host's
/// server-authoritative job.
Future<void> showBadgeDetailSheet(
  BuildContext context, {
  required ProfileAchievement achievement,
  ValueChanged<ProfileAchievement>? onClaim,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => BadgeDetailSheet(
      achievement: achievement,
      onClaim: onClaim == null
          ? null
          : () {
              Navigator.of(sheetContext).pop();
              onClaim(achievement);
            },
    ),
  );
}

/// Opens the detail sheet for a collection [sticker] (locked stickers show
/// their earning hint instead of a claim action).
Future<void> showStickerDetailSheet(
  BuildContext context, {
  required CollectionSticker sticker,
  required String worldName,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => StickerDetailSheet(sticker: sticker, worldName: worldName),
  );
}

class _SheetShell extends StatelessWidget {
  const _SheetShell({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        decoration: const BoxDecoration(
          color: ProfilePalette.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          border: Border(
            top: BorderSide(color: ProfilePalette.cardBorder, width: 1.5),
          ),
        ),
        padding: EdgeInsets.fromLTRB(
          24,
          12,
          24,
          24 + MediaQuery.paddingOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 44,
              height: 5,
              decoration: BoxDecoration(
                color: ProfilePalette.muted.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(height: 18),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _RarityChip extends StatelessWidget {
  const _RarityChip({required this.rarity});

  final BadgeRarity rarity;

  @override
  Widget build(BuildContext context) {
    final color = ProfilePalette.rarity(rarity);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color),
      ),
      child: Text(
        rarity.arabicLabel,
        style: TextStyle(
          color: color,
          fontSize: 13,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

/// Detail content for one achievement badge.
class BadgeDetailSheet extends StatelessWidget {
  const BadgeDetailSheet({super.key, required this.achievement, this.onClaim});

  final ProfileAchievement achievement;

  /// Called when the player taps «استلم المكافأة». Callback only — the host
  /// performs the server claim and refreshes the data.
  final VoidCallback? onClaim;

  @override
  Widget build(BuildContext context) {
    final state = achievement.state;
    return _SheetShell(
      children: [
        BadgeMedallion(
          glyph: achievement.glyph,
          rarity: achievement.rarity,
          state: state,
          size: 104,
          glow: state == AchievementState.claimReady ? 0.7 : 0,
        ),
        const SizedBox(height: 14),
        Text(
          achievement.title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: ProfilePalette.white,
            fontSize: 24,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 8),
        _RarityChip(rarity: achievement.rarity),
        const SizedBox(height: 12),
        Text(
          achievement.description,
          textAlign: TextAlign.center,
          style: const TextStyle(color: ProfilePalette.muted, fontSize: 15),
        ),
        const SizedBox(height: 18),
        ProfileProgressBar(
          fraction: achievement.fraction,
          label: achievement.progressLabel,
          color: ProfilePalette.rarity(achievement.rarity),
          height: 22,
        ),
        if (achievement.rewardLabel != null) ...[
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.card_giftcard_rounded,
                  color: ProfilePalette.gold, size: 20),
              const SizedBox(width: 6),
              Text(
                'المكافأة: ${achievement.rewardLabel}',
                style: const TextStyle(
                  color: ProfilePalette.gold,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ],
        if (achievement.unlockedAtLabel != null) ...[
          const SizedBox(height: 6),
          Text(
            'فُتح في ${achievement.unlockedAtLabel}',
            style: const TextStyle(color: ProfilePalette.muted, fontSize: 13),
          ),
        ],
        const SizedBox(height: 20),
        if (state == AchievementState.claimReady)
          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton(
              onPressed: onClaim,
              style: FilledButton.styleFrom(
                backgroundColor: ProfilePalette.gold,
                foregroundColor: const Color(0xFF4A2E00),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: const Text(
                'استلم المكافأة',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
              ),
            ),
          )
        else
          Text(
            switch (state) {
              AchievementState.claimed => 'تم استلام هذه المكافأة ✓',
              AchievementState.inProgress => 'واصل اللعب لإكمال هذا الإنجاز!',
              AchievementState.locked => 'لم يبدأ هذا الإنجاز بعد',
              AchievementState.claimReady => '',
            },
            style: TextStyle(
              color: state == AchievementState.claimed
                  ? ProfilePalette.success
                  : ProfilePalette.muted,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
      ],
    );
  }
}

/// Detail content for one collection sticker.
class StickerDetailSheet extends StatelessWidget {
  const StickerDetailSheet({
    super.key,
    required this.sticker,
    required this.worldName,
  });

  final CollectionSticker sticker;
  final String worldName;

  @override
  Widget build(BuildContext context) {
    return _SheetShell(
      children: [
        BadgeMedallion(
          glyph: sticker.glyph,
          rarity: sticker.rarity,
          state: sticker.unlocked
              ? AchievementState.claimed
              : AchievementState.locked,
          size: 104,
        ),
        const SizedBox(height: 14),
        Text(
          sticker.unlocked ? sticker.name : 'ملصق غامض',
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: ProfilePalette.white,
            fontSize: 24,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 8),
        _RarityChip(rarity: sticker.rarity),
        const SizedBox(height: 12),
        Text(
          'من ألبوم: $worldName',
          style: const TextStyle(color: ProfilePalette.muted, fontSize: 14),
        ),
        if (sticker.unlocked && sticker.copies > 1) ...[
          const SizedBox(height: 6),
          Text(
            'لديك ${sticker.copies} نسخ من هذا الملصق',
            style: const TextStyle(color: ProfilePalette.gold, fontSize: 14),
          ),
        ],
        if (!sticker.unlocked && sticker.hint != null) ...[
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.lightbulb_rounded,
                  color: ProfilePalette.gold, size: 20),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  sticker.hint!,
                  style: const TextStyle(
                    color: ProfilePalette.white,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 8),
      ],
    );
  }
}
