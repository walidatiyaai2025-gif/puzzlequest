/// Parsers from the server-data API (docs/33_SERVER_DATA_AR.md) into the
/// existing mega-UI models. Pure Dart, no I/O: the host fetches, this
/// maps, and every amount/price/progress value is the server's verbatim.
/// Nothing here invents a price, a reward, or a friend; missing fields
/// degrade to empty sections, never to sample data.
library;

import '../events/events_models.dart';
import '../profile/profile_models.dart';
import '../shop/shop_models.dart';
import '../social/social_models.dart';

int _int(Object? v) => v is num ? v.toInt() : 0;
bool _bool(Object? v) => v == true;
String _str(Object? v) => v?.toString() ?? '';
Map<String, dynamic> _map(Object? v) =>
    v is Map ? v.map((k, value) => MapEntry('$k', value)) : const {};
List<Map<String, dynamic>> _rows(Object? v) =>
    v is List ? v.map(_map).toList() : const [];
DateTime? _date(Object? v) =>
    v is String ? DateTime.tryParse(v)?.toLocal() : null;

/// Arabic grant lines, e.g. «٥ تلميحات» rendered with Western digits to
/// match the rest of the HUD. Unknown resources are skipped, not shown.
List<String> grantLinesAr(Map<String, dynamic> grants) {
  const labels = {
    'coins': 'عملة',
    'hints': 'تلميح',
    'shuffle_uses': 'خلط',
    'full_image_uses': 'عرض صورة كاملة',
  };
  return [
    for (final entry in grants.entries)
      if (labels.containsKey(entry.key) && _int(entry.value) > 0)
        '${_int(entry.value)} ${labels[entry.key]}',
  ];
}

/// Shop catalog from `GET shop/catalog`. The starter pack is the hero
/// bundle and (while its real server window is open) the limited offer;
/// hint/shuffle/full-image are hint packs priced in earned coins;
/// remove-ads and the piggy bank come from monetization state. There
/// are no coin packs and no gems because the server sells neither.
ShopCatalog shopCatalogFromServer(Map<String, dynamic> json) {
  final offers = _rows(json['offers']);
  final hero = <HeroBundle>[];
  final limited = <LimitedOffer>[];
  final hintPacks = <ShopPack>[];
  for (final offer in offers) {
    final id = _str(offer['id']);
    if (id.isEmpty || id == 'remove_ads') continue;
    final price = _bool(offer['owned'])
        ? const ShopPrice.owned()
        : ShopPrice.coins(_int(offer['price_coins']));
    final contents = grantLinesAr(_map(offer['grants']));
    if (id == 'starter_pack') {
      if (_bool(offer['eligible'])) {
        hero.add(HeroBundle(
          id: id,
          titleAr: _str(offer['title_ar']),
          contentsAr: contents,
          price: price,
          tagAr: 'مرة واحدة لكل لاعب',
        ));
        final ends = _date(offer['window_ends_at']);
        if (ends != null && ends.isAfter(DateTime.now())) {
          limited.add(LimitedOffer(
            id: id,
            titleAr: _str(offer['title_ar']),
            contentsAr: contents,
            price: price,
            endsAt: ends,
          ));
        }
      }
      continue;
    }
    final grants = _map(offer['grants']);
    final amount = grants.values.fold<int>(0, (sum, v) => sum + _int(v));
    hintPacks.add(ShopPack(
      id: id,
      titleAr: _str(offer['title_ar']),
      currency: ShopCurrency.hints,
      amount: amount < 1 ? 1 : amount,
      price: price,
      badgeAr: contents.isEmpty ? null : contents.join(' + '),
    ));
  }
  final piggy = _map(json['piggy']);
  final removeAds = _map(json['remove_ads']);
  return ShopCatalog(
    isPlaceholder: false,
    heroBundles: hero,
    limitedOffers: limited,
    gemPacks: hintPacks,
    piggyBank: piggy.isEmpty
        ? null
        : PiggyBankState(
            storedCoins: _int(piggy['stored_coins']),
            capacity: _int(piggy['capacity']),
            alreadyClaimed: false,
          ),
    removeAds: removeAds.isEmpty
        ? null
        : RemoveAdsInfo(
            price: _bool(removeAds['owned'])
                ? const ShopPrice.owned()
                : ShopPrice.coins(_int(removeAds['price_coins'])),
            owned: _bool(removeAds['owned']),
          ),
  );
}

/// Wallet history rows from `GET shop/catalog` (server ledger, newest
/// first). Kind is derived from the ledger reference prefix only.
List<WalletEntry> walletHistoryFromServer(Map<String, dynamic> json) {
  WalletEntryKind kindFor(String reference) {
    if (reference.startsWith('purchase:')) return WalletEntryKind.purchase;
    if (reference.startsWith('mission:')) return WalletEntryKind.mission;
    if (reference.startsWith('wheel')) return WalletEntryKind.wheel;
    if (reference.startsWith('piggy:')) return WalletEntryKind.piggyBank;
    return WalletEntryKind.reward;
  }

  return [
    for (final row in _rows(json['wallet_history']))
      if (_date(row['created_at']) != null)
        WalletEntry(
          id: _str(row['id']),
          titleAr: _str(row['reference']),
          kind: kindFor(_str(row['reference'])),
          createdAt: _date(row['created_at'])!,
          deltaCoins: _int(_map(row['delta'])['coins']),
          deltaGems: _int(_map(row['delta'])['hints']),
        ),
  ];
}

ProfileGlyph _glyph(String name) => ProfileGlyph.values.firstWhere(
      (g) => g.name == name,
      orElse: () => ProfileGlyph.trophy,
    );
BadgeRarity _rarity(String name) => BadgeRarity.values.firstWhere(
      (r) => r.name == name,
      orElse: () => BadgeRarity.common,
    );

/// Achievements from `GET achievements` with server progress/claim state.
List<ProfileAchievement> achievementsFromServer(Map<String, dynamic> json) => [
      for (final row in _rows(json['achievements']))
        ProfileAchievement(
          id: _str(row['id']),
          title: _str(row['title_ar']),
          description: _str(row['description_ar']),
          glyph: _glyph(_str(row['glyph'])),
          rarity: _rarity(_str(row['rarity'])),
          progress: _int(row['progress']),
          target: _int(row['target']) < 1 ? 1 : _int(row['target']),
          claimed: _bool(row['claimed']),
          rewardLabel: _int(row['reward_coins']) > 0
              ? '${_int(row['reward_coins'])} عملة'
              : null,
        ),
    ];

GameEventKind _eventKind(String name) => switch (name) {
      'season' => GameEventKind.season,
      'daily' => GameEventKind.daily,
      'double_coins' => GameEventKind.doubleCoins,
      'puzzle_rush' => GameEventKind.puzzleRush,
      _ => GameEventKind.limited,
    };

/// Calendar events from `GET events` (server schedule, local times).
List<GameEvent> eventsFromServer(Map<String, dynamic> json) => [
      for (final row in _rows(json['events']))
        if (_date(row['starts_at']) != null && _date(row['ends_at']) != null)
          GameEvent(
            id: _str(row['id']),
            titleAr: _str(row['title_ar']),
            subtitleAr: _str(row['subtitle_ar']),
            kind: _eventKind(_str(row['kind'])),
            startsAt: _date(row['starts_at'])!,
            endsAt: _date(row['ends_at'])!,
            rewardLabelAr: _str(row['reward_label_ar']),
          ),
    ];

SeasonReward _seasonReward(Map<String, dynamic> grants) {
  if (_int(grants['coins']) > 0) {
    return SeasonReward(
        kind: SeasonRewardKind.coins, amount: _int(grants['coins']));
  }
  if (_int(grants['hints']) > 0) {
    return SeasonReward(
        kind: SeasonRewardKind.hints, amount: _int(grants['hints']));
  }
  final lines = grantLinesAr(grants);
  return SeasonReward(
      kind: SeasonRewardKind.item, itemLabelAr: lines.join(' + '));
}

/// Season pass state from the `season` block of `GET events`.
SeasonPassState? seasonFromServer(Map<String, dynamic> json) {
  final season = _map(json['season']);
  final ends = _date(season['ends_at']);
  if (season.isEmpty || ends == null) return null;
  return SeasonPassState(
    seasonTitleAr: _str(season['title_ar']),
    endsAt: ends,
    currentXp: _int(season['xp']),
    premiumOwned: _bool(season['premium_owned']),
    tiers: [
      for (final row in _rows(season['tiers']))
        SeasonTier(
          tier: _int(row['tier']),
          xpRequired: _int(row['xp_required']),
          freeReward: _seasonReward(_map(row['free_reward'])),
          premiumReward: _seasonReward(_map(row['premium_reward'])),
          freeClaimed: _bool(row['free_claimed']),
          premiumClaimed: _bool(row['premium_claimed']),
        ),
    ],
  );
}

/// Everything the social hub renders, parsed from `GET social/summary`.
class SocialSummaryData {
  const SocialSummaryData({
    this.friends = const [],
    this.gifts = const [],
    this.challenges = const [],
    this.leagueEntries = const [],
    this.leagueConfig = const SocialLeagueConfig(),
    this.badgeCount = 0,
  });
  final List<SocialFriend> friends;
  final List<SocialGift> gifts;
  final List<SocialChallenge> challenges;
  final List<SocialLeagueEntry> leagueEntries;
  final SocialLeagueConfig leagueConfig;
  final int badgeCount;
}

SocialSummaryData socialFromServer(
    Map<String, dynamic> json, int myPlayerId) {
  final friends = [
    for (final row in _rows(json['friends']))
      SocialFriend(
        id: '${_int(row['player_id'])}',
        name: _str(row['name']),
        isOnline: _bool(row['online']),
        nextGiftAt: _date(row['next_gift_at']),
      ),
  ];
  final gifts = [
    for (final row in _rows(json['gifts']))
      SocialGift(
        id: _str(row['id']),
        senderName: _str(row['sender_name']),
        kind: SocialGiftKind.coins,
        amountLabel: '${_int(row['coins'])} عملة',
        claimed: _bool(row['claimed']),
      ),
  ];
  final challenges = <SocialChallenge>[];
  for (final row in _rows(json['challenges'])) {
    final participants = _rows(row['participants']);
    Map<String, dynamic>? opponent;
    Map<String, dynamic>? mine;
    for (final p in participants) {
      if (_int(_map(p['player'])['player_id']) == myPlayerId) {
        mine = p;
      } else {
        opponent = p;
      }
    }
    final state = _str(row['state']);
    challenges.add(SocialChallenge(
      id: _str(row['id']),
      opponentName: _str(_map(opponent?['player'])['name']),
      direction: _int(row['opponent_id']) == myPlayerId
          ? SocialChallengeDirection.incoming
          : SocialChallengeDirection.outgoing,
      status: switch (state) {
        'accepted' => SocialChallengeStatus.accepted,
        'completed' => SocialChallengeStatus.finished,
        'declined' => SocialChallengeStatus.declined,
        _ => SocialChallengeStatus.pending,
      },
      levelLabel: _str(row['display_code']).isEmpty
          ? null
          : 'المرحلة ${_str(row['display_code'])}',
      myScore: mine?['score'] is num ? _int(mine!['score']) : null,
      opponentScore:
          opponent?['score'] is num ? _int(opponent!['score']) : null,
      iWon: row['winner_id'] == null
          ? null
          : _int(row['winner_id']) == myPlayerId,
    ));
  }
  final league = _map(json['league']);
  final entries = [
    for (final row in _rows(league['rows']))
      SocialLeagueEntry(
        id: '${_int(row['player_id'])}',
        name: _str(row['name']),
        rank: _int(row['rank']),
        points: _int(row['score']),
        isMe: _int(row['player_id']) == myPlayerId,
      ),
  ];
  return SocialSummaryData(
    friends: friends,
    gifts: gifts,
    challenges: challenges,
    leagueEntries: entries,
    leagueConfig: SocialLeagueConfig(
      leagueName: _str(league['name_ar']).isEmpty
          ? 'دوري الأسبوع'
          : _str(league['name_ar']),
      promotionCount: _int(league['promotion_count']),
      demotionCount: _int(league['demotion_count']),
    ),
    badgeCount: _int(json['badge_count']),
  );
}

/// Retention hub state from `GET retention`: only flags/counts the
/// server computed; acting always routes to the owning screen.
class RetentionData {
  const RetentionData({
    this.dailyClaimedToday = true,
    this.dailyNextDay = 1,
    this.wheelFreeSpin = false,
    this.streakDays = 0,
    this.missionsClaimable = 0,
    this.missionsTotal = 0,
    this.dailyChallengeAvailable = false,
    this.dailyChallengeDone = false,
    this.achievementsClaimable = 0,
    this.weekendClaimable = false,
    this.seasonTitleAr = '',
    this.seasonXp = 0,
    this.badgeCount = 0,
  });
  final bool dailyClaimedToday;
  final int dailyNextDay;
  final bool wheelFreeSpin;
  final int streakDays;
  final int missionsClaimable;
  final int missionsTotal;
  final bool dailyChallengeAvailable;
  final bool dailyChallengeDone;
  final int achievementsClaimable;
  final bool weekendClaimable;
  final String seasonTitleAr;
  final int seasonXp;
  final int badgeCount;

  factory RetentionData.fromJson(Map<String, dynamic> json) {
    final daily = _map(json['daily_reward']);
    final wheel = _map(json['wheel']);
    final challenge = _map(json['daily_challenge']);
    final season = _map(json['season']);
    return RetentionData(
      dailyClaimedToday: _bool(daily['claimed_today']),
      dailyNextDay: _int(daily['next_day']),
      wheelFreeSpin: _bool(wheel['free_spin_available']),
      streakDays: _int(wheel['streak_days']),
      missionsClaimable: _int(json['missions_claimable']),
      missionsTotal: _rows(json['missions']).length,
      dailyChallengeAvailable: _bool(challenge['available']),
      dailyChallengeDone:
          _str(_map(challenge['entry'])['state']) == 'completed',
      achievementsClaimable: _int(json['achievements_claimable']),
      weekendClaimable: _bool(json['weekend_claimable']),
      seasonTitleAr: _str(season['title_ar']),
      seasonXp: _int(season['xp']),
      badgeCount: _int(json['badge_count']),
    );
  }
}
