import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/features/events/events_models.dart';

// Written but NOT run in the worker environment (no Flutter/Dart); CI must
// run it. Pure display policy only — the server owns schedules and rewards.
void main() {
  final now = DateTime(2026, 12, 29, 12);

  GameEvent event({
    String id = 'e1',
    DateTime? startsAt,
    DateTime? endsAt,
    GameEventKind kind = GameEventKind.limited,
  }) =>
      GameEvent(
        id: id,
        titleAr: 'حدث',
        kind: kind,
        startsAt: startsAt ?? DateTime(2026, 12, 28),
        endsAt: endsAt ?? DateTime(2027, 1, 2),
      );

  group('GameEvent timing', () {
    test('live / upcoming / ended', () {
      expect(event().isLiveAt(now), isTrue);
      expect(event(startsAt: DateTime(2027)).isUpcomingAt(now), isTrue);
      expect(event(endsAt: DateTime(2026, 12, 1)).hasEndedAt(now), isTrue);
      expect(event().statusLabelAr(now), 'جارٍ الآن');
    });

    test('remaining counts to end when live, to start when upcoming', () {
      expect(event().remainingAt(now),
          DateTime(2027, 1, 2).difference(now));
      final upcoming = event(
          startsAt: DateTime(2026, 12, 30, 12), endsAt: DateTime(2027));
      expect(upcoming.remainingAt(now), const Duration(days: 1));
      expect(event(endsAt: DateTime(2026)).remainingAt(now), Duration.zero);
    });

    test('coversDay spans the whole window date-wise', () {
      final e = event();
      expect(e.coversDay(DateTime(2026, 12, 28, 23)), isTrue);
      expect(e.coversDay(DateTime(2027, 1, 2)), isTrue);
      expect(e.coversDay(DateTime(2026, 12, 27)), isFalse);
      expect(e.coversDay(DateTime(2027, 1, 3)), isFalse);
    });

    test('liveEventsAt sorts soonest-ending first; next upcoming picked', () {
      final a = event(id: 'a', endsAt: DateTime(2027, 1, 5));
      final b = event(id: 'b', endsAt: DateTime(2026, 12, 31));
      final c = event(
          id: 'c', startsAt: DateTime(2027, 2), endsAt: DateTime(2027, 2, 3));
      expect(liveEventsAt([a, b, c], now).map((e) => e.id), ['b', 'a']);
      expect(nextUpcomingEvent([a, b, c], now)?.id, 'c');
      expect(nextUpcomingEvent([a, b], now), isNull);
    });
  });

  group('formatCountdownAr / formatClock', () {
    test('arabic units', () {
      expect(formatCountdownAr(Duration.zero), 'انتهى');
      expect(formatCountdownAr(const Duration(days: 2, hours: 3)),
          'يومان و3 ساعات');
      expect(formatCountdownAr(const Duration(hours: 5, minutes: 12)),
          '5 ساعات و12 دقيقة');
      expect(formatCountdownAr(const Duration(seconds: 45)), '45 ثانية');
      expect(formatCountdownAr(const Duration(minutes: 1)), 'دقيقة واحدة');
    });

    test('clock', () {
      expect(formatClock(const Duration(seconds: 90)), '01:30');
      expect(formatClock(const Duration(hours: 1, minutes: 2, seconds: 3)),
          '1:02:03');
      expect(formatClock(const Duration(seconds: -5)), '00:00');
    });
  });

  group('buildMonthGrid', () {
    test('December 2026: Sunday-first whole weeks, today flagged', () {
      // 2026-12-01 is a Tuesday; offset 2, 31 days -> 35 cells.
      final days = buildMonthGrid(
          year: 2026, month: 12, today: now, events: [event()]);
      expect(days.length, 35);
      expect(days.first.date, DateTime(2026, 11, 29));
      expect(days.first.inMonth, isFalse);
      final today = days.singleWhere((d) => d.isToday);
      expect(today.date, DateTime(2026, 12, 29));
      expect(today.hasEvents, isTrue);
      expect(days.where((d) => d.inMonth).length, 31);
    });

    test('event dots attach to every covered day only', () {
      final days = buildMonthGrid(
          year: 2026, month: 12, today: now, events: [event()]);
      final withEvents =
          days.where((d) => d.hasEvents).map((d) => d.date.day).toList();
      expect(withEvents, [28, 29, 30, 31, 1, 2]);
    });
  });

  group('SeasonPassState', () {
    SeasonPassState pass({int xp = 250, bool premium = false}) =>
        SeasonPassState(
          seasonTitleAr: 'موسم الشتاء',
          endsAt: DateTime(2027, 1, 31),
          currentXp: xp,
          premiumOwned: premium,
          tiers: const [
            SeasonTier(
              tier: 1,
              xpRequired: 100,
              freeReward:
                  SeasonReward(kind: SeasonRewardKind.coins, amount: 50),
              premiumReward:
                  SeasonReward(kind: SeasonRewardKind.gems, amount: 5),
              freeClaimed: true,
            ),
            SeasonTier(
              tier: 2,
              xpRequired: 300,
              freeReward:
                  SeasonReward(kind: SeasonRewardKind.hints, amount: 1),
              premiumReward: SeasonReward(
                  kind: SeasonRewardKind.item, itemLabelAr: 'إطار ذهبي'),
            ),
          ],
        );

    test('tier / progress math', () {
      final s = pass();
      expect(s.currentTier, 1);
      expect(s.nextTier?.tier, 2);
      expect(s.xpIntoTier, 150);
      expect(s.xpBandSize, 200);
      expect(s.progressToNextTier, 0.75);
      expect(s.xpToNextTier, 50);
      expect(s.isMaxed, isFalse);
    });

    test('maxed and zero-xp edges', () {
      expect(pass(xp: 999).isMaxed, isTrue);
      expect(pass(xp: 999).progressToNextTier, 1);
      expect(pass(xp: 0).currentTier, 0);
      expect(pass(xp: 0).xpToNextTier, 100);
    });

    test('claim states incl. premium lock', () {
      final s = pass();
      expect(s.claimStateFor(s.tiers[0], premium: false),
          TierClaimState.claimed);
      expect(s.claimStateFor(s.tiers[0], premium: true),
          TierClaimState.premiumLocked);
      expect(s.claimStateFor(s.tiers[1], premium: false),
          TierClaimState.locked);
      final owned = pass(premium: true);
      expect(owned.claimStateFor(owned.tiers[0], premium: true),
          TierClaimState.claimable);
      expect(owned.claimableCount, 1);
    });

    test('reward labels', () {
      expect(pass().tiers[0].freeReward.labelAr, '50 عملة');
      expect(pass().tiers[1].premiumReward.labelAr, 'إطار ذهبي');
    });
  });

  group('DoubleCoinsState', () {
    final state = DoubleCoinsState(
      multiplier: 2,
      startsAt: DateTime(2026, 12, 25),
      endsAt: DateTime(2026, 12, 27),
    );

    test('active / upcoming / off and labels', () {
      expect(state.isActiveAt(DateTime(2026, 12, 26)), isTrue);
      expect(state.isUpcomingAt(DateTime(2026, 12, 24)), isTrue);
      expect(state.isActiveAt(now), isFalse);
      expect(state.badgeLabelAr, '×2');
      expect(state.titleAr, 'عملات مضاعفة ×2');
      expect(state.statusLabelAr(now), 'غير مفعّلة الآن');
    });

    test('multiplier 1 is never active', () {
      final off = DoubleCoinsState(
          multiplier: 1,
          startsAt: DateTime(2026),
          endsAt: DateTime(2027));
      expect(off.isActiveAt(now), isFalse);
    });

    test('egypt weekend is friday-saturday', () {
      expect(isEgyptWeekend(DateTime(2026, 12, 25)), isTrue); // Friday
      expect(isEgyptWeekend(DateTime(2026, 12, 26)), isTrue); // Saturday
      expect(isEgyptWeekend(DateTime(2026, 12, 27)), isFalse); // Sunday
    });
  });
}
