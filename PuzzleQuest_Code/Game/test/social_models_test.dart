import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/features/social/social_models.dart';

void main() {
  final now = DateTime(2026, 12, 29, 12);

  group('gift cooldown', () {
    test('no nextGiftAt means sendable now', () {
      const friend = SocialFriend(id: '1', name: 'سارة');
      expect(friend.canReceiveGift(now), isTrue);
      expect(friend.giftCooldown(now), Duration.zero);
    });

    test('future nextGiftAt blocks until it passes', () {
      final friend = SocialFriend(
        id: '1',
        name: 'سارة',
        nextGiftAt: now.add(const Duration(hours: 3, minutes: 12)),
      );
      expect(friend.canReceiveGift(now), isFalse);
      expect(friend.giftCooldown(now),
          const Duration(hours: 3, minutes: 12));
      expect(friend.canReceiveGift(now.add(const Duration(hours: 4))),
          isTrue);
    });

    test('cooldown labels are Arabic and compact', () {
      expect(socialCooldownLabel(Duration.zero), 'الآن');
      expect(socialCooldownLabel(const Duration(seconds: 30)),
          'أقل من دقيقة');
      expect(socialCooldownLabel(const Duration(minutes: 45)), '45 د');
      expect(
          socialCooldownLabel(const Duration(hours: 3, minutes: 12)),
          '3 س 12 د');
      expect(socialCooldownLabel(const Duration(days: 2)), '2 أيام');
    });
  });

  group('arabic digits', () {
    test('converts western digits only', () {
      expect(socialArabicDigits(123), '١٢٣');
      expect(socialArabicDigits('مستوى 12'), 'مستوى ١٢');
      expect(socialArabicDigits(0), '٠');
    });
  });

  group('club weekly goal', () {
    test('progress clamps and reached needs a real goal', () {
      const club = SocialClub(
        id: 'c1',
        name: 'نادي النجوم',
        weeklyGoalPoints: 1000,
        weeklyEarnedPoints: 250,
      );
      expect(club.weeklyGoalProgress, 0.25);
      expect(club.weeklyGoalReached, isFalse);

      const over = SocialClub(
        id: 'c1',
        name: 'نادي النجوم',
        weeklyGoalPoints: 1000,
        weeklyEarnedPoints: 1500,
      );
      expect(over.weeklyGoalProgress, 1);
      expect(over.weeklyGoalReached, isTrue);

      const noGoal = SocialClub(id: 'c2', name: 'بدون هدف');
      expect(noGoal.weeklyGoalProgress, 0);
      expect(noGoal.weeklyGoalReached, isFalse);
    });

    test('members sorted by weekly points without mutating input', () {
      const members = [
        SocialClubMember(id: 'a', name: 'أ', weeklyPoints: 10),
        SocialClubMember(id: 'b', name: 'ب', weeklyPoints: 90, isOnline: true),
        SocialClubMember(id: 'c', name: 'ج', weeklyPoints: 50),
      ];
      const club = SocialClub(id: 'c1', name: 'نادي', members: members);
      expect(club.membersByPoints.map((m) => m.id), ['b', 'c', 'a']);
      expect(members.first.id, 'a');
      expect(club.onlineCount, 1);
    });
  });

  group('league zones and rank delta', () {
    const config = SocialLeagueConfig(promotionCount: 5, demotionCount: 5);

    test('promotion, safe and demotion bands', () {
      expect(config.zoneFor(1, 30), LeagueZone.promotion);
      expect(config.zoneFor(5, 30), LeagueZone.promotion);
      expect(config.zoneFor(6, 30), LeagueZone.safe);
      expect(config.zoneFor(25, 30), LeagueZone.safe);
      expect(config.zoneFor(26, 30), LeagueZone.demotion);
      expect(config.zoneFor(30, 30), LeagueZone.demotion);
    });

    test('promotion wins when bands overlap in a tiny table', () {
      expect(config.zoneFor(3, 6), LeagueZone.promotion);
      expect(config.zoneFor(6, 6), LeagueZone.demotion);
    });

    test('rank delta sign: positive climbed, negative dropped', () {
      const climbed =
          SocialLeagueEntry(id: '1', name: 'أ', rank: 3, previousRank: 7);
      const dropped =
          SocialLeagueEntry(id: '2', name: 'ب', rank: 9, previousRank: 4);
      const unknown = SocialLeagueEntry(id: '3', name: 'ج', rank: 5);
      expect(climbed.rankDelta, 4);
      expect(dropped.rankDelta, -5);
      expect(unknown.rankDelta, 0);
    });
  });

  group('challenges and badges', () {
    test('only incoming pending challenges are actionable', () {
      const incoming = SocialChallenge(
        id: '1',
        opponentName: 'عمر',
        direction: SocialChallengeDirection.incoming,
      );
      const outgoing = SocialChallenge(
        id: '2',
        opponentName: 'ليلى',
        direction: SocialChallengeDirection.outgoing,
      );
      const done = SocialChallenge(
        id: '3',
        opponentName: 'كريم',
        direction: SocialChallengeDirection.incoming,
        status: SocialChallengeStatus.finished,
        myScore: 80,
        opponentScore: 60,
        iWon: true,
      );
      expect(incoming.isActionable, isTrue);
      expect(outgoing.isActionable, isFalse);
      expect(done.isActionable, isFalse);
      expect(done.hasResult, isTrue);
      expect(incoming.hasResult, isFalse);
    });

    test('badge counts unclaimed gifts plus actionable challenges', () {
      final count = socialBadgeCount(
        gifts: const [
          SocialGift(id: 'g1', senderName: 'أ'),
          SocialGift(id: 'g2', senderName: 'ب', claimed: true),
          SocialGift(id: 'g3', senderName: 'ج'),
        ],
        challenges: const [
          SocialChallenge(
            id: 'c1',
            opponentName: 'د',
            direction: SocialChallengeDirection.incoming,
          ),
          SocialChallenge(
            id: 'c2',
            opponentName: 'هـ',
            direction: SocialChallengeDirection.outgoing,
          ),
        ],
      );
      expect(count, 3);
    });
  });
}
