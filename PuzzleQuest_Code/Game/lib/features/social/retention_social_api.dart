/// Client contract for the retention + social-hub backend (docs/33).
///
/// The MEGA social/events screens are presentation-only; this adapter is
/// the host layer they were waiting for. Every path, method and payload
/// key here matches `backend/routes/api.php` exactly — keep them in sync.
/// Nothing is granted locally: mutations return the server response and
/// callers rebuild from it (or from a fresh GET).
library;

import '../../core/api.dart';
import '../events/events_models.dart';
import 'social_models.dart';

int _int(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
bool _bool(Object? v) => v == true;
DateTime? _date(Object? v) =>
    v is String && v.isNotEmpty ? DateTime.tryParse(v)?.toLocal() : null;
List<Map<String, dynamic>> _rows(Object? v) => v is List
    ? v.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
    : const [];

/// `GET social/gifts` rows -> [SocialGift] (amount label is server-written).
List<SocialGift> giftsFromJson(Map<String, dynamic> json) =>
    _rows(json['gifts']).map((g) => SocialGift(
          id: '${g['id']}',
          senderName: '${g['sender_name'] ?? ''}',
          kind: switch (g['kind']) {
            'coins' => SocialGiftKind.coins,
            'life' => SocialGiftKind.life,
            'booster' => SocialGiftKind.booster,
            _ => SocialGiftKind.mystery,
          },
          amountLabel: g['amount_label_ar'] as String?,
          claimed: _bool(g['claimed']),
        )).toList();

/// `GET social/league` -> league rows + config for the league tab.
({List<SocialLeagueEntry> entries, SocialLeagueConfig config})
    leagueFromJson(Map<String, dynamic> json) {
  final league = objJson(json['league']);
  return (
    entries: _rows(json['entries']).map((e) => SocialLeagueEntry(
          id: '${e['player_id']}',
          name: '${e['name'] ?? ''}',
          rank: _int(e['rank']),
          points: _int(e['points']),
          previousRank:
              e['previous_rank'] == null ? null : _int(e['previous_rank']),
          isMe: _bool(e['is_me']),
        )).toList(),
    config: SocialLeagueConfig(
      leagueName: '${league['name_ar'] ?? 'الدوري'}',
      promotionCount: _int(json['promotion_count']),
      demotionCount: _int(json['demotion_count']),
    ),
  );
}

/// `GET social/club` (`{club: null}` when the player has no club).
SocialClub? clubFromJson(Map<String, dynamic> json) {
  final club = json['club'];
  if (club is! Map) return null;
  final c = Map<String, dynamic>.from(club);
  return SocialClub(
    id: '${c['id']}',
    name: '${c['name'] ?? ''}',
    emblemLabel: '${c['emblem'] ?? '🏰'}',
    members: _rows(c['members']).map((m) => SocialClubMember(
          id: '${m['player_id']}',
          name: '${m['name'] ?? ''}',
          level: _int(m['level']),
          weeklyPoints: _int(m['weekly_points']),
          isOnline: _bool(m['online']),
          isMe: _bool(m['is_me']),
          roleLabel: m['role'] == 'owner' ? 'القائد' : null,
        )).toList(),
    memberCapacity: _int(c['capacity']),
    weeklyGoalPoints: _int(c['weekly_goal_points']),
    weeklyEarnedPoints: _int(c['weekly_earned_points']),
    goalRewardLabel: '${_int(c['goal_reward_coins'])} عملة',
  );
}

/// `GET events` -> [GameEvent] list for the calendar screen.
List<GameEvent> eventsFromJson(Map<String, dynamic> json) =>
    _rows(json['events']).map((e) => GameEvent(
          id: '${e['id']}',
          titleAr: '${e['title_ar'] ?? ''}',
          kind: switch (e['kind']) {
            'season' => GameEventKind.season,
            'daily' => GameEventKind.daily,
            'double_coins' => GameEventKind.doubleCoins,
            'puzzle_rush' => GameEventKind.puzzleRush,
            _ => GameEventKind.limited,
          },
          startsAt: _date(e['starts_at']) ?? DateTime.now(),
          endsAt: _date(e['ends_at']) ?? DateTime.now(),
          subtitleAr: '${e['subtitle_ar'] ?? ''}',
          rewardLabelAr: '${e['reward_label_ar'] ?? ''}',
        )).toList();

SeasonReward _reward(Object? v) {
  final r = objJson(v);
  if (_int(r['coins']) > 0) {
    return SeasonReward(kind: SeasonRewardKind.coins, amount: _int(r['coins']));
  }
  if (_int(r['hints']) > 0) {
    return SeasonReward(kind: SeasonRewardKind.hints, amount: _int(r['hints']));
  }
  return const SeasonReward(kind: SeasonRewardKind.item, itemLabelAr: '');
}

/// `GET season-pass` -> [SeasonPassState] for the season screen.
SeasonPassState seasonPassFromJson(Map<String, dynamic> json) =>
    SeasonPassState(
      seasonTitleAr: 'الموسم',
      endsAt: _date(json['ends_at']) ?? DateTime.now(),
      currentXp: _int(json['xp']),
      premiumOwned: _bool(json['premium_owned']),
      tiers: _rows(json['tiers']).map((t) => SeasonTier(
            tier: _int(t['tier']),
            xpRequired: _int(t['xp_required']),
            freeReward: _reward(objJson(t['free'])['reward']),
            premiumReward: _reward(objJson(t['premium'])['reward']),
            freeClaimed: _bool(objJson(t['free'])['claimed']),
            premiumClaimed: _bool(objJson(t['premium'])['claimed']),
          )).toList(),
    );

/// Thin typed wrapper over [ApiClient]; POSTs are idempotent by default
/// in ApiClient, which the backend `operation` middleware requires.
class RetentionSocialApi {
  RetentionSocialApi(this._api);
  final ApiClient _api;

  Future<Map<String, dynamic>> retentionState() => _api.get('retention/state');
  Future<Map<String, dynamic>> buyStreakFreeze() =>
      _api.post('retention/streak/freeze/buy');
  Future<Map<String, dynamic>> applyStreakFreeze() =>
      _api.post('retention/streak/freeze/apply');
  Future<Map<String, dynamic>> repairStreak() =>
      _api.post('retention/streak/repair');

  Future<Map<String, dynamic>> league() => _api.get('social/league');
  Future<Map<String, dynamic>> friendsLeaderboard() =>
      _api.get('social/leaderboard/friends');
  Future<Map<String, dynamic>> gifts() => _api.get('social/gifts');
  Future<Map<String, dynamic>> sendGift(int friendPlayerId) =>
      _api.post('social/friends/$friendPlayerId/gift');
  Future<Map<String, dynamic>> claimGift(String giftId) =>
      _api.post('social/gifts/$giftId/claim');

  Future<Map<String, dynamic>> club() => _api.get('social/club');
  Future<Map<String, dynamic>> clubs() => _api.get('social/clubs');
  Future<Map<String, dynamic>> createClub(String name, {String? emblem}) =>
      _api.post('social/club', {
        'name': name,
        'emblem': ?emblem,
      });
  Future<Map<String, dynamic>> joinClub(String clubId) =>
      _api.post('social/club/join', {'club_id': clubId});
  Future<Map<String, dynamic>> leaveClub() => _api.post('social/club/leave');
  Future<Map<String, dynamic>> claimClubGoal() =>
      _api.post('social/club/goal/claim');

  Future<Map<String, dynamic>> shareCard() => _api.get('social/share-card');
  Future<Map<String, dynamic>> createShareCard() =>
      _api.post('social/share-card');

  Future<Map<String, dynamic>> events() => _api.get('events');
  Future<Map<String, dynamic>> seasonPass() => _api.get('season-pass');
  Future<Map<String, dynamic>> claimSeasonTier(int tier,
          {required bool premium}) =>
      _api.post('season-pass/claim',
          {'tier': tier, 'track': premium ? 'premium' : 'free'});
  Future<Map<String, dynamic>> buySeasonPremium() =>
      _api.post('season-pass/premium');
}
