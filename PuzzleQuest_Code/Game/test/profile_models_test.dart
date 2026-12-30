import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/features/profile/profile_models.dart';

ProfileAchievement achievement({
  int progress = 0,
  int target = 10,
  bool claimed = false,
}) {
  return ProfileAchievement(
    id: 'a1',
    title: 'إنجاز',
    description: 'وصف',
    glyph: ProfileGlyph.star,
    rarity: BadgeRarity.rare,
    progress: progress,
    target: target,
    claimed: claimed,
  );
}

void main() {
  group('achievement state derivation', () {
    test('locked when no progress', () {
      expect(achievement().state, AchievementState.locked);
      expect(achievement().fraction, 0);
    });

    test('in progress between 0 and target', () {
      final a = achievement(progress: 4);
      expect(a.state, AchievementState.inProgress);
      expect(a.fraction, closeTo(0.4, 0.0001));
      expect(a.progressLabel, '4 / 10');
    });

    test('claim-ready at or beyond target, fraction clamped', () {
      final a = achievement(progress: 25);
      expect(a.state, AchievementState.claimReady);
      expect(a.fraction, 1);
      expect(a.progressLabel, '10 / 10');
    });

    test('claimed wins over claim-ready', () {
      expect(
        achievement(progress: 10, claimed: true).state,
        AchievementState.claimed,
      );
    });

    test('degenerate target and negative progress are safe', () {
      final a = achievement(progress: -3, target: 0);
      expect(a.safeTarget, 1);
      expect(a.fraction, 0);
      expect(a.progressLabel, '0 / 1');
      expect(a.state, AchievementState.locked);
    });
  });

  group('player stats', () {
    test('accuracy clamped and rounded to percent', () {
      expect(const PlayerStats(accuracy: 0.874).accuracyPercent, 87);
      expect(const PlayerStats(accuracy: 1.4).accuracyPercent, 100);
      expect(const PlayerStats(accuracy: -0.2).accuracyPercent, 0);
      expect(const PlayerStats(accuracy: double.nan).accuracyPercent, 0);
    });

    test('best time presence', () {
      expect(const PlayerStats().hasBestTime, isFalse);
      expect(
        const PlayerStats(bestTime: Duration(seconds: 5)).hasBestTime,
        isTrue,
      );
    });
  });

  group('collection pages', () {
    test('completion counts unlocked stickers only', () {
      const page = CollectionWorldPage(
        worldId: 'green_valley',
        worldName: 'الوادي الأخضر',
        stickers: [
          CollectionSticker(
            id: 's1',
            name: 'أ',
            glyph: ProfileGlyph.tree,
            rarity: BadgeRarity.common,
            unlocked: true,
          ),
          CollectionSticker(
            id: 's2',
            name: 'ب',
            glyph: ProfileGlyph.sun,
            rarity: BadgeRarity.rare,
          ),
        ],
      );
      expect(page.unlockedCount, 1);
      expect(page.completion, 0.5);
      expect(page.isComplete, isFalse);
    });

    test('empty page completes at zero, never NaN', () {
      const page = CollectionWorldPage(
        worldId: 'x',
        worldName: 'س',
        stickers: [],
      );
      expect(page.completion, 0);
      expect(page.isComplete, isFalse);
    });
  });

  group('profile data aggregates', () {
    test('sample data counts are consistent', () {
      final data = ProfileData.sample();
      expect(data.claimReadyCount, 1);
      expect(data.unlockedAchievementCount, 2);
      expect(data.totalStickers, 5);
      expect(data.unlockedStickers, 3);
      expect(data.levelFraction, closeTo(0.65, 0.0001));
    });

    test('initials fall back to first letter, then placeholder', () {
      expect(const ProfileData(displayName: 'وليد').initials, 'و');
      expect(
        const ProfileData(displayName: 'وليد', avatarInitials: 'و ع')
            .initials,
        'و ع',
      );
      expect(const ProfileData(displayName: '  ').initials, '؟');
    });

    test('level progress clamped', () {
      expect(const ProfileData(displayName: 'x', levelProgress: 2)
          .levelFraction, 1);
      expect(
        const ProfileData(displayName: 'x', levelProgress: double.nan)
            .levelFraction,
        0,
      );
    });

    test('default frame catalogue covers every style exactly once', () {
      final styles = ProfileData.defaultFrames.map((f) => f.style).toSet();
      expect(styles, AvatarFrameStyle.values.toSet());
    });
  });

  group('formatting helpers', () {
    test('duration m:ss and h:mm:ss, dash for empty', () {
      expect(formatProfileDuration(Duration.zero), '—');
      expect(
        formatProfileDuration(const Duration(minutes: 1, seconds: 37)),
        '1:37',
      );
      expect(formatProfileDuration(const Duration(seconds: 9)), '0:09');
      expect(
        formatProfileDuration(
          const Duration(hours: 1, minutes: 2, seconds: 3),
        ),
        '1:02:03',
      );
    });

    test('count grouping', () {
      expect(formatProfileCount(0), '0');
      expect(formatProfileCount(999), '999');
      expect(formatProfileCount(12480), '12,480');
      expect(formatProfileCount(1000000), '1,000,000');
      expect(formatProfileCount(-1234), '-1,234');
    });

    test('rarity Arabic labels and ordering', () {
      expect(BadgeRarity.legendary.arabicLabel, 'أسطوري');
      expect(BadgeRarity.common.weight < BadgeRarity.legendary.weight, isTrue);
    });
  });
}
