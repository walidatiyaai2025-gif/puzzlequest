/// Gameplay variety — pure display policy (docs/29_VARIETY_AR.md).
///
/// Parses the server `variety` block embedded in the attempt view plus the
/// album/village payloads. Nothing here grants coins, hints, stickers or
/// stages: combo/golden/mystery payouts, stuck detection, sticker tiers
/// and star gates are all decided by App\Services\Variety on the server.
/// Local helpers only decide what to *show* (banner, progress, offer).
library;

import '../../core/models.dart' show arr, number, obj;

/// Display multiplier for a fast-placement chain (mirrors the juice combo
/// meter tiers; the server bonus uses its own capped formula).
int varietyComboMultiplier(int chain) =>
    chain <= 1 ? 1 : (chain > 5 ? 5 : chain);

/// True when the player has been without a correct placement long enough
/// that the adaptive offer *may* be due. The server re-verifies stuck-ness
/// on `POST attempts/{id}/variety/assist`; this only times the prompt.
bool varietyStuckDue({
  required int sinceLastPlacementMs,
  required int placed,
  required int pieceCount,
  int stuckSeconds = 45,
}) =>
    pieceCount > 0 &&
    placed < pieceCount &&
    sinceLastPlacementMs >= stuckSeconds * 1000;

/// Parsed `variety` block from an attempt view (null-safe).
class VarietyAttemptView {
  VarietyAttemptView(Map<String, dynamic>? raw)
      : raw = raw ?? const {},
        mystery = obj((raw ?? const {})['mystery']),
        adaptive = obj((raw ?? const {})['adaptive']),
        bonuses = obj((raw ?? const {})['bonuses']);

  final Map<String, dynamic> raw;
  final Map<String, dynamic> mystery;
  final Map<String, dynamic> adaptive;
  final Map<String, dynamic> bonuses;

  bool get present => raw.isNotEmpty;
  bool get eligible => raw['eligible'] == true;
  String? get goldenPieceId {
    final id = raw['golden_piece_id'];
    return id is String && id.isNotEmpty ? id : null;
  }

  bool get goldenPlaced => raw['golden_placed'] == true;
  int get mysteryThreshold => number(mystery['threshold_pieces']);
  int get mysteryPlaced => number(mystery['placed_pieces']);
  bool get mysteryClaimable => mystery['claimable'] == true;
  bool get mysteryClaimed => mystery['claimed'] == true;

  /// 0..1 progress toward unlocking the mystery box (display only).
  double get mysteryProgress => mysteryThreshold <= 0
      ? 0
      : (mysteryPlaced / mysteryThreshold).clamp(0.0, 1.0).toDouble();

  bool get stuck => adaptive['stuck'] == true;
  bool get offerAvailable => adaptive['offer_available'] == true;
  int get assistsUsed => number(adaptive['assists_used']);
  int get assistsMax => number(adaptive['assists_max']);

  int bonusCoins(String kind) => number(obj(bonuses[kind])['coins']);
  int bonusScore(String kind) => number(obj(bonuses[kind])['score_bonus']);
  int get totalBonusCoins =>
      bonusCoins('combo') + bonusCoins('golden') + bonusCoins('mystery');
}

/// One album sticker (server-tracked; tier 3 = golden).
class VarietySticker {
  const VarietySticker({
    required this.levelId,
    required this.displayCode,
    required this.title,
    required this.owned,
    required this.tier,
  });
  final String levelId;
  final String displayCode;
  final Map<String, dynamic> title;
  final bool owned;
  final int tier;
  bool get golden => tier >= 3;

  factory VarietySticker.fromJson(Map<String, dynamic> json) => VarietySticker(
        levelId: '${json['level_id'] ?? ''}',
        displayCode: '${json['display_code'] ?? ''}',
        title: obj(json['title']),
        owned: json['owned'] == true,
        tier: number(json['tier']),
      );
}

class VarietyAlbumWorld {
  const VarietyAlbumWorld({
    required this.worldId,
    required this.title,
    required this.owned,
    required this.golden,
    required this.total,
    required this.complete,
    required this.rewardClaimable,
    required this.rewardClaimed,
    required this.stickers,
  });
  final String worldId;
  final Map<String, dynamic> title;
  final int owned;
  final int golden;
  final int total;
  final bool complete;
  final bool rewardClaimable;
  final bool rewardClaimed;
  final List<VarietySticker> stickers;

  double get progress =>
      total <= 0 ? 0 : (owned / total).clamp(0.0, 1.0).toDouble();

  factory VarietyAlbumWorld.fromJson(Map<String, dynamic> json) =>
      VarietyAlbumWorld(
        worldId: '${json['world_id'] ?? ''}',
        title: obj(json['title']),
        owned: number(json['owned']),
        golden: number(json['golden']),
        total: number(json['total']),
        complete: json['complete'] == true,
        rewardClaimable: json['reward_claimable'] == true,
        rewardClaimed: json['reward_claimed'] == true,
        stickers: arr(json['stickers'])
            .map((e) => VarietySticker.fromJson(obj(e)))
            .toList(),
      );
}

class VarietyBuilding {
  const VarietyBuilding({
    required this.id,
    required this.stage,
    required this.nextStage,
    required this.priceCoins,
    required this.starsRequired,
    required this.starsMet,
    required this.levelCompleted,
    required this.eligible,
  });
  final String id;
  final int stage;

  /// Null when fully upgraded.
  final int? nextStage;
  final int priceCoins;
  final int starsRequired;
  final bool starsMet;
  final bool levelCompleted;
  final bool eligible;

  factory VarietyBuilding.fromJson(Map<String, dynamic> json) {
    final next = obj(json['next']);
    return VarietyBuilding(
      id: '${json['id'] ?? ''}',
      stage: number(json['stage']),
      nextStage: next.isEmpty ? null : number(next['to_stage']),
      priceCoins: number(next['price_coins']),
      starsRequired: number(next['stars_required']),
      starsMet: next['stars_met'] == true,
      levelCompleted: next['level_completed'] == true,
      eligible: next['eligible'] == true,
    );
  }
}

/// Home summary (`GET variety/state`) — display only.
class VarietyHomeSummary {
  VarietyHomeSummary(Map<String, dynamic> raw)
      : enabled = raw['enabled'] == true,
        album = obj(raw['album']),
        village = obj(raw['village']);
  final bool enabled;
  final Map<String, dynamic> album;
  final Map<String, dynamic> village;

  int get stickersOwned => number(album['total_owned']);
  int get stickersTotal => number(album['total_stickers']);
  int get claimableWorlds => arr(album['claimable_worlds']).length;
  int get totalStars => number(village['total_stars']);
  bool get hasClaimable => claimableWorlds > 0;
}
