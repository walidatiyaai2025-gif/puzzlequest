<?php
namespace App\Services;
use App\Support\Json;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * Gameplay variety (docs/29_VARIETY_AR.md): combo/streak scoring for fast
 * placements, a golden piece, a mid-level mystery box, adaptive difficulty
 * (stuck detection -> free hint / tray assist), a server-tracked sticker
 * album per world, and village progression gated on total stars.
 *
 * Server-authoritative throughout, mirroring DailyChallenge:
 *  - Combo derives only from server placement timestamps
 *    (game_events.created_at), one chain step per distinct second, so a
 *    coalesced batch sync cannot inflate it. The client combo meter is
 *    display-only and is never sent here.
 *  - Golden piece + mystery reward are deterministic hashes of the
 *    attempt id; the client cannot choose, reroll or preview the prize.
 *  - Every credit goes through Wallet with an idempotent `variety:*`
 *    reference and a unique variety_attempt_bonuses row, so completion
 *    retries / lost responses never double-pay.
 *  - Arena, daily-challenge and offline attempts are excluded from
 *    combo/golden/mystery/assist (competitive purity + unverifiable
 *    timing); stickers still follow verified progress only.
 *  - Hooks from Game must stay safe if this code lands before the
 *    migration during a cPanel update: missing tables = feature off.
 */
final class Variety {
    public function __construct(private Wallet $wallet) {}

    public function enabled(): bool {
        return (bool) config('variety.enabled', true) && self::tableExists();
    }
    public static function tableExists(): bool {
        static $exists = null;
        return $exists ??= Schema::hasTable('variety_attempt_bonuses');
    }
    private function knob(string $key, int $default): int {
        $v = config('variety.'.$key, $default);
        return is_int($v) && $v >= 0 ? $v : $default;
    }

    // ---- pure, unit-testable rules -------------------------------------

    /**
     * Combo from placement timestamps (unix seconds, any order).
     * Distinct seconds only; a gap <= window extends the chain.
     * Returns best chain plus capped score/coin bonuses (0 below min).
     */
    public static function comboFromTimestamps(array $seconds, int $window, int $minChain,
            int $scorePerStep, int $scoreCap, int $coinsPerStep, int $coinsCap): array {
        $uniq = array_values(array_unique(array_map('intval', $seconds)));
        sort($uniq);
        $chain = 0; $best = 0; $prev = null;
        foreach ($uniq as $t) {
            $chain = ($prev !== null && $t - $prev <= max(1, $window)) ? $chain + 1 : 1;
            $best = max($best, $chain);
            $prev = $t;
        }
        $steps = $best >= max(2, $minChain) ? $best - 1 : 0;
        return ['best_chain' => $best, 'placement_seconds' => count($uniq),
            'score_bonus' => min($scoreCap, $steps * $scorePerStep),
            'coins' => min($coinsCap, $steps * $coinsPerStep)];
    }

    /** Deterministic index in [0,$count) for an attempt-scoped pick. */
    public static function pickIndex(string $salt, string $attemptId, int $count): int {
        if ($count <= 0) return 0;
        $seed = hash('sha256', 'puzzlequest-variety:'.$salt.':'.$attemptId);
        return (int) (hexdec(substr($seed, 0, 8)) % $count);
    }

    /** Golden payout: full when placed in the first half, else half. */
    public static function goldenPayout(int $position, int $pieceCount,
            int $coins, int $score): array {
        $early = $pieceCount > 0 && $position >= 0 && ($position + 1) * 2 <= $pieceCount;
        return ['early' => $early,
            'coins' => $early ? $coins : intdiv($coins, 2),
            'score_bonus' => $early ? $score : intdiv($score, 2)];
    }

    /** Stuck = playing, pieces remain, no placement for >= $stuckSeconds. */
    public static function isStuck(int $elapsedMs, ?int $lastPlacementElapsedMs,
            int $placed, int $pieceCount, int $stuckSeconds): bool {
        if ($pieceCount <= 0 || $placed >= $pieceCount) return false;
        $sinceMs = $elapsedMs - ($lastPlacementElapsedMs ?? 0);
        return $sinceMs >= max(1, $stuckSeconds) * 1000;
    }

    // ---- attempt-scoped state ------------------------------------------

    private function eligibleAttempt(object $a): bool {
        if ($a->offline) return false;
        if (DB::table('friend_challenge_runs')->where('attempt_id', $a->id)->exists())
            return false;
        return !DailyChallenge::isDailyAttempt($a->id);
    }

    /** Golden piece id for this attempt (server-picked, stable). */
    public function goldenPieceId(object $a, array $snapshot): ?string {
        $ids = array_column((array) ($snapshot['manifest']['pieces'] ?? []), 'id');
        sort($ids);
        if (!$ids) return null;
        return $ids[self::pickIndex('golden', $a->id, count($ids))];
    }

    private function mysteryThreshold(int $pieceCount): int {
        $fraction = (float) config('variety.mystery_unlock_fraction', 0.5);
        $fraction = $fraction > 0 && $fraction <= 1 ? $fraction : 0.5;
        return max(1, (int) ceil($pieceCount * $fraction));
    }

    private function bonusRow(string $attemptId, string $kind): ?object {
        return DB::table('variety_attempt_bonuses')
            ->where('attempt_id', $attemptId)->where('kind', $kind)->first();
    }

    /**
     * Variety block embedded in Game::view. Read-only; safe pre-migration
     * (returns null). Never reveals the mystery prize before claiming.
     */
    public function attemptState(int $uid, object $a, array $snapshot, int $elapsedMs): ?array {
        if (!$this->enabled()) return null;
        $placed = Json::read($a->placed);
        $pieceCount = (int) ($snapshot['piece_count'] ?? 0);
        $eligible = $this->eligibleAttempt($a);
        $bonuses = [];
        foreach (DB::table('variety_attempt_bonuses')->where('attempt_id', $a->id)->get() as $row)
            $bonuses[$row->kind] = ['score_bonus' => (int) $row->score_bonus,
                'coins' => (int) $row->coins, 'detail' => Json::read($row->detail)];
        $assistsUsed = (int) DB::table('variety_assists')
            ->where('attempt_id', $a->id)->count();
        // Only query placement history when "stuck" is reachable at all
        // (playing, pieces remain, elapsed past the stuck window); the
        // ordinary event-batch view must not gain a game_events query.
        $stuckWindowMs = $this->knob('stuck_seconds', 45) * 1000;
        $lastEvent = ($eligible && $a->state === 'playing'
                && count($placed) < $pieceCount && $elapsedMs >= $stuckWindowMs)
            ? DB::table('game_events')->where('attempt_id', $a->id)
                ->max('created_at')
            : null;
        // Server elapsed at last placement ~= elapsed now minus wall gap.
        $lastPlacementElapsedMs = null;
        if ($lastEvent && $a->state === 'playing')
            $lastPlacementElapsedMs = max(0, $elapsedMs
                - (int) CarbonImmutable::parse($lastEvent)->diffInMilliseconds(now()));
        $stuck = $eligible && $a->state === 'playing' && self::isStuck(
            $elapsedMs, $lastPlacementElapsedMs, count($placed), $pieceCount,
            $this->knob('stuck_seconds', 45));
        return [
            'eligible' => $eligible,
            'golden_piece_id' => $eligible ? $this->goldenPieceId($a, $snapshot) : null,
            'golden_placed' => $eligible
                && in_array($this->goldenPieceId($a, $snapshot), $placed, true),
            'mystery' => [
                'threshold_pieces' => $this->mysteryThreshold($pieceCount),
                'placed_pieces' => count($placed),
                'claimable' => $eligible && $a->state !== 'completed'
                    && count($placed) >= $this->mysteryThreshold($pieceCount)
                    && !isset($bonuses['mystery']),
                'claimed' => isset($bonuses['mystery']),
            ],
            'bonuses' => $bonuses,
            'adaptive' => [
                'stuck' => $stuck,
                'assists_used' => $assistsUsed,
                'assists_max' => $this->knob('assist_max_per_attempt', 2),
                'offer_available' => $stuck
                    && $assistsUsed < $this->knob('assist_max_per_attempt', 2),
            ],
        ];
    }

    // ---- credits (idempotent) ------------------------------------------

    private function creditBonus(int $uid, object $a, string $kind,
            int $scoreBonus, array $delta, array $detail): array {
        if ($existing = $this->bonusRow($a->id, $kind))
            return ['duplicate' => true, 'kind' => $kind,
                'score_bonus' => (int) $existing->score_bonus,
                'coins' => (int) $existing->coins,
                'detail' => Json::read($existing->detail),
                'wallet' => $this->wallet->balance($uid)];
        $delta = array_filter($delta, fn($v) => is_int($v) && $v > 0);
        $wallet = $delta
            ? $this->wallet->change($uid, 'variety:'.$kind.':'.$a->id, $delta,
                ['attempt_id' => $a->id, 'level_id' => $a->level_id, 'variety' => $kind] + $detail)
            : $this->wallet->balance($uid);
        DB::table('variety_attempt_bonuses')->insertOrIgnore([
            'user_id' => $uid, 'attempt_id' => $a->id, 'kind' => $kind,
            'score_bonus' => $scoreBonus, 'coins' => (int) ($delta['coins'] ?? 0),
            'detail' => Json::encode($detail + ['delta' => $delta]),
            'created_at' => now(),
        ]);
        if ($scoreBonus > 0)
            DB::table('attempts')->where('id', $a->id)
                ->increment('score', $scoreBonus);
        return ['duplicate' => false, 'kind' => $kind, 'score_bonus' => $scoreBonus,
            'coins' => (int) ($delta['coins'] ?? 0), 'detail' => $detail + ['delta' => $delta],
            'wallet' => $wallet];
    }

    /**
     * Game::finish hook (ordinary completions only; Game routes arena and
     * daily away before this). Awards combo + golden exactly once and
     * records the level sticker. $timed=false for skip-ad completions:
     * sticker only, no timing-based bonus.
     */
    public function onCompleted(int $uid, string $attemptId, int $rating, bool $timed = true): void {
        if (!$this->enabled()) return;
        $a = DB::table('attempts')->where('id', $attemptId)->where('user_id', $uid)->first();
        if (!$a || $a->state !== 'completed') return;
        $this->awardSticker($uid, $a->level_id, $rating);
        if (!$timed || !$this->eligibleAttempt($a)) return;
        $snapshot = Json::read($a->snapshot);
        $placed = Json::read($a->placed);
        // Combo from server placement seconds.
        $seconds = DB::table('game_events')->where('attempt_id', $a->id)
            ->where('type', 'piece_placed')->pluck('created_at')
            ->map(fn($t) => CarbonImmutable::parse($t)->timestamp)->all();
        $combo = self::comboFromTimestamps($seconds,
            $this->knob('combo_window_seconds', 8), $this->knob('combo_min_chain', 3),
            $this->knob('combo_score_per_step', 15), $this->knob('combo_score_cap', 240),
            $this->knob('combo_coins_per_step', 2), $this->knob('combo_coins_cap', 30));
        if ($combo['score_bonus'] > 0 || $combo['coins'] > 0)
            $this->creditBonus($uid, $a, 'combo', $combo['score_bonus'],
                ['coins' => $combo['coins']], ['best_chain' => $combo['best_chain']]);
        // Golden piece, by its position in the placement order.
        $goldenId = $this->goldenPieceId($a, $snapshot);
        $position = $goldenId !== null ? array_search($goldenId, $placed, true) : false;
        if ($position !== false) {
            $payout = self::goldenPayout((int) $position,
                (int) ($snapshot['piece_count'] ?? 0),
                $this->knob('golden_coins', 25), $this->knob('golden_score', 100));
            $this->creditBonus($uid, $a, 'golden', $payout['score_bonus'],
                ['coins' => $payout['coins']],
                ['piece_id' => $goldenId, 'early' => $payout['early']]);
        }
    }

    /** Claim the mid-level mystery box once per eligible attempt. */
    public function claimMystery(int $uid, string $attemptId): array {
        if (!$this->enabled()) Json::fail('variety_disabled', 409);
        return DB::transaction(function () use ($uid, $attemptId) {
            DB::table('users')->where('id', $uid)->lockForUpdate()->first();
            $a = DB::table('attempts')->where('id', $attemptId)
                ->where('user_id', $uid)->lockForUpdate()->first();
            if (!$a) Json::fail('attempt_not_found', 404);
            if (!$this->eligibleAttempt($a)) Json::fail('variety_not_eligible', 409);
            if ($existing = $this->bonusRow($a->id, 'mystery'))
                return ['duplicate' => true, 'reward' => Json::read($existing->detail),
                    'wallet' => $this->wallet->balance($uid)];
            $snapshot = Json::read($a->snapshot);
            $placed = count(Json::read($a->placed));
            $threshold = $this->mysteryThreshold((int) ($snapshot['piece_count'] ?? 0));
            if ($a->state === 'completed' || $placed < $threshold)
                Json::fail('mystery_not_unlocked', 409,
                    ['placed_pieces' => $placed, 'threshold_pieces' => $threshold]);
            $table = array_values(array_filter((array) config('variety.mystery_rewards', []),
                fn($r) => is_array($r)));
            if (!$table) Json::fail('variety_not_configured', 503);
            $reward = $table[self::pickIndex('mystery', $a->id, count($table))];
            $delta = [];
            foreach (Wallet::RESOURCES as $resource)
                if (is_int($reward[$resource] ?? null) && $reward[$resource] > 0)
                    $delta[$resource] = $reward[$resource];
            if (!$delta) Json::fail('variety_not_configured', 503);
            $result = $this->creditBonus($uid, $a, 'mystery', 0, $delta,
                ['placed_pieces' => $placed]);
            return ['duplicate' => $result['duplicate'],
                'reward' => $result['detail'], 'wallet' => $result['wallet']];
        }, 3);
    }

    /**
     * Adaptive assist for a stuck player: 'hint' reveals one remaining
     * piece target for free (rating helps untouched), 'tray' returns the
     * remaining pieces edge-first so the tray becomes approachable.
     * Server verifies stuck-ness; the client cannot self-declare it.
     */
    public function assist(int $uid, string $attemptId, string $kind): array {
        if (!$this->enabled()) Json::fail('variety_disabled', 409);
        if (!in_array($kind, ['hint', 'tray'], true)) Json::fail('variety_invalid_assist');
        return DB::transaction(function () use ($uid, $attemptId, $kind) {
            DB::table('users')->where('id', $uid)->lockForUpdate()->first();
            $a = DB::table('attempts')->where('id', $attemptId)
                ->where('user_id', $uid)->lockForUpdate()->first();
            if (!$a) Json::fail('attempt_not_found', 404);
            if (!$this->eligibleAttempt($a) || $a->state !== 'playing')
                Json::fail('variety_not_eligible', 409);
            $snapshot = Json::read($a->snapshot);
            $placed = Json::read($a->placed);
            $pieceCount = (int) ($snapshot['piece_count'] ?? 0);
            $elapsedMs = (int) $a->elapsed_ms + ($a->active_since
                ? (int) max(0, CarbonImmutable::parse($a->active_since)
                    ->diffInMilliseconds(now())) : 0);
            $lastEvent = DB::table('game_events')->where('attempt_id', $a->id)
                ->max('created_at');
            $lastPlacementElapsedMs = $lastEvent ? max(0, $elapsedMs
                - (int) CarbonImmutable::parse($lastEvent)->diffInMilliseconds(now())) : null;
            if (!self::isStuck($elapsedMs, $lastPlacementElapsedMs,
                    count($placed), $pieceCount, $this->knob('stuck_seconds', 45)))
                Json::fail('variety_not_stuck', 409);
            $used = DB::table('variety_assists')->where('attempt_id', $a->id)
                ->orderByDesc('id')->get();
            if ($used->count() >= $this->knob('assist_max_per_attempt', 2))
                Json::fail('variety_assist_exhausted', 409);
            if ($used->isNotEmpty() && CarbonImmutable::parse($used->first()->created_at)
                    ->diffInSeconds(now()) < $this->knob('assist_cooldown_seconds', 60))
                Json::fail('variety_assist_cooldown', 409);
            $remaining = array_values(array_filter(
                (array) ($snapshot['manifest']['pieces'] ?? []),
                fn($p) => !in_array($p['id'], $placed, true)));
            if (!$remaining) Json::fail('variety_not_eligible', 409);
            DB::table('variety_assists')->insert([
                'user_id' => $uid, 'attempt_id' => $a->id, 'kind' => $kind,
                'created_at' => now()]);
            $left = $this->knob('assist_max_per_attempt', 2) - $used->count() - 1;
            if ($kind === 'tray') {
                // Edge pieces first (anchor on the board border), then by id.
                $board = (float) ($snapshot['manifest']['board_size'] ?? 960);
                usort($remaining, function ($x, $y) use ($board) {
                    $edge = fn($p) => ($p['snap_anchor_px'][0] <= 1
                        || $p['snap_anchor_px'][1] <= 1
                        || $p['snap_anchor_px'][0] >= $board - 1
                        || $p['snap_anchor_px'][1] >= $board - 1) ? 0 : 1;
                    return ($edge($x) <=> $edge($y)) ?: strcmp($x['id'], $y['id']);
                });
                return ['kind' => 'tray', 'assists_left' => $left,
                    'tray_order' => array_column($remaining, 'id')];
            }
            $piece = $remaining[self::pickIndex('assist:'.$used->count(), $a->id,
                count($remaining))];
            return ['kind' => 'hint', 'assists_left' => $left,
                'piece_id' => $piece['id'],
                'target_anchor' => $piece['snap_anchor_px']];
        }, 3);
    }

    // ---- collection album ----------------------------------------------

    private function awardSticker(int $uid, string $levelId, int $rating): void {
        $worldId = DB::table('levels')->where('id', $levelId)->value('world_id');
        if (!$worldId) return;
        $tier = $rating >= 3 ? 3 : 1;
        $now = now();
        DB::table('variety_stickers')->upsert([[
            'user_id' => $uid, 'world_id' => $worldId, 'level_id' => $levelId,
            'tier' => $tier, 'created_at' => $now, 'updated_at' => $now,
        ]], ['user_id', 'level_id'], [
            'tier' => DB::raw('CASE WHEN tier < '.$tier.' THEN '.$tier.' ELSE tier END'),
            'updated_at' => $now,
        ]);
    }

    /** Backfill stickers from verified progress (pre-feature completions). */
    private function syncStickers(int $uid): void {
        $rows = DB::table('progress')->join('levels', 'levels.id', '=', 'progress.level_id')
            ->where('progress.user_id', $uid)->where('progress.best_stars', '>=', 1)
            ->get(['progress.level_id', 'progress.best_stars', 'levels.world_id']);
        foreach ($rows as $row) $this->awardSticker($uid, $row->level_id, (int) $row->best_stars);
    }

    public function album(int $uid): array {
        if (!$this->enabled()) Json::fail('variety_disabled', 409);
        $this->syncStickers($uid);
        $stickers = DB::table('variety_stickers')->where('user_id', $uid)
            ->get()->keyBy('level_id');
        $claimed = DB::table('claims')->where('user_id', $uid)
            ->where('type', 'variety_album')->pluck('reference')->flip();
        $worlds = [];
        $levels = DB::table('levels')->join('worlds', 'worlds.id', '=', 'levels.world_id')
            ->where('levels.published', true)->where('worlds.published', true)
            ->orderBy('worlds.position')->orderBy('levels.position')
            ->get(['levels.id', 'levels.world_id', 'levels.display_code',
                   'levels.title', 'worlds.title as world_title']);
        foreach ($levels->groupBy('world_id') as $worldId => $worldLevels) {
            $items = [];
            $owned = 0; $golden = 0;
            foreach ($worldLevels as $level) {
                $sticker = $stickers->get($level->id);
                if ($sticker) { $owned++; if ((int) $sticker->tier >= 3) $golden++; }
                $items[] = ['level_id' => $level->id,
                    'display_code' => $level->display_code,
                    'title' => Json::read($level->title),
                    'owned' => $sticker !== null,
                    'tier' => $sticker ? (int) $sticker->tier : 0];
            }
            $complete = $owned === count($items) && $items !== [];
            $worlds[] = ['world_id' => $worldId,
                'title' => Json::read($worldLevels->first()->world_title),
                'owned' => $owned, 'golden' => $golden, 'total' => count($items),
                'complete' => $complete,
                'reward_claimed' => $claimed->has($worldId),
                'reward_claimable' => $complete && !$claimed->has($worldId),
                'reward' => (array) config('variety.album_world_reward', []),
                'stickers' => $items];
        }
        return ['worlds' => $worlds,
            'total_owned' => array_sum(array_column($worlds, 'owned')),
            'total_stickers' => array_sum(array_column($worlds, 'total')),
            'wallet' => $this->wallet->balance($uid)];
    }

    public function claimAlbumWorld(int $uid, string $worldId): array {
        if (!$this->enabled()) Json::fail('variety_disabled', 409);
        return DB::transaction(function () use ($uid, $worldId) {
            DB::table('users')->where('id', $uid)->lockForUpdate()->first();
            $existing = DB::table('claims')->where('user_id', $uid)
                ->where('type', 'variety_album')->where('reference', $worldId)->first();
            if ($existing)
                return ['duplicate' => true, 'world_id' => $worldId,
                    'reward' => Json::read($existing->payload),
                    'wallet' => $this->wallet->balance($uid), 'album' => $this->album($uid)];
            $world = collect($this->album($uid)['worlds'])
                ->firstWhere('world_id', $worldId);
            if (!$world) Json::fail('variety_world_not_found', 404);
            if (!$world['complete']) Json::fail('variety_album_incomplete', 409,
                ['owned' => $world['owned'], 'total' => $world['total']]);
            $reward = (array) config('variety.album_world_reward', []);
            $delta = [];
            foreach (Wallet::RESOURCES as $resource)
                if (is_int($reward[$resource] ?? null) && $reward[$resource] > 0)
                    $delta[$resource] = $reward[$resource];
            if (!$delta) Json::fail('variety_not_configured', 503);
            $wallet = $this->wallet->change($uid, 'variety:album:'.$worldId, $delta,
                ['world_id' => $worldId, 'variety' => 'album']);
            DB::table('claims')->insert([
                'user_id' => $uid, 'type' => 'variety_album',
                'reference' => $worldId, 'payload' => Json::encode($delta),
                'created_at' => now()]);
            return ['duplicate' => false, 'world_id' => $worldId, 'reward' => $delta,
                'wallet' => $wallet, 'album' => $this->album($uid)];
        }, 3);
    }

    // ---- village progression tied to stars ------------------------------

    public function totalStars(int $uid): int {
        return (int) DB::table('progress')->where('user_id', $uid)->sum('best_stars');
    }

    public function village(int $uid): array {
        if (!$this->enabled()) Json::fail('variety_disabled', 409);
        $stars = $this->totalStars($uid);
        $gates = (array) config('variety.village_star_gates', []);
        $buildings = [];
        foreach ((array) config('puzzlequest.rules.village.buildings', []) as $id => $rules) {
            $stage = (int) (DB::table('player_buildings')->where('user_id', $uid)
                ->where('building_id', $id)->value('stage') ?? 0);
            $transition = collect($rules['transitions'] ?? [])
                ->firstWhere('from_stage', $stage);
            $next = null;
            if ($transition) {
                $starsRequired = (int) ($gates[$id][$transition['to_stage']] ?? 0);
                $level = DB::table('levels')
                    ->where('display_code', $transition['requires_level_completed'])->first();
                $levelDone = $level && DB::table('progress')->where('user_id', $uid)
                    ->where('level_id', $level->id)->exists();
                $next = ['to_stage' => (int) $transition['to_stage'],
                    'price_coins' => (int) $transition['price_coins'],
                    'requires_level_completed' => $transition['requires_level_completed'],
                    'level_completed' => (bool) $levelDone,
                    'stars_required' => $starsRequired,
                    'stars_met' => $stars >= $starsRequired,
                    'eligible' => (bool) $levelDone && $stars >= $starsRequired];
            }
            $buildings[] = ['id' => $id, 'stage' => $stage,
                'state_names' => $rules['state_names'] ?? [], 'next' => $next];
        }
        return ['total_stars' => $stars, 'buildings' => $buildings,
            'wallet' => $this->wallet->balance($uid)];
    }

    /**
     * Star-gated village advance. Same gates as Rewards::upgrade plus the
     * star requirement, and the same wallet reference, so using either
     * path charges once and advances once.
     */
    public function advanceVillage(int $uid, string $building, int $expectedStage): array {
        if (!$this->enabled()) Json::fail('variety_disabled', 409);
        return DB::transaction(function () use ($uid, $building, $expectedStage) {
            DB::table('users')->where('id', $uid)->lockForUpdate()->first();
            $rules = config('puzzlequest.rules.village.buildings.'.$building);
            if (!$rules) Json::fail('building_not_found', 404);
            DB::table('player_buildings')->insertOrIgnore([
                'user_id' => $uid, 'building_id' => $building, 'stage' => 0,
                'created_at' => now(), 'updated_at' => now()]);
            $b = DB::table('player_buildings')->where('user_id', $uid)
                ->where('building_id', $building)->lockForUpdate()->first();
            if ((int) $b->stage !== $expectedStage)
                Json::fail('building_stage_changed', 409, ['stage' => (int) $b->stage]);
            $transition = collect($rules['transitions'] ?? [])
                ->firstWhere('from_stage', (int) $b->stage);
            if (!$transition) Json::fail('building_fully_upgraded', 409);
            $starsRequired = (int) (config('variety.village_star_gates', [])
                [$building][$transition['to_stage']] ?? 0);
            $stars = $this->totalStars($uid);
            if ($stars < $starsRequired)
                Json::fail('village_stars_required', 409,
                    ['total_stars' => $stars, 'stars_required' => $starsRequired]);
            $level = DB::table('levels')
                ->where('display_code', $transition['requires_level_completed'])->first();
            if (!$level || !DB::table('progress')->where('user_id', $uid)
                    ->where('level_id', $level->id)->exists())
                Json::fail('building_goal_not_met', 409);
            $wallet = $this->wallet->change($uid,
                'building:'.$building.':'.$transition['to_stage'],
                ['coins' => -(int) $transition['price_coins']],
                ['variety' => 'village_stars', 'total_stars' => $stars]);
            DB::table('player_buildings')->where('id', $b->id)
                ->update(['stage' => $transition['to_stage'], 'updated_at' => now()]);
            return ['building' => $building, 'stage' => (int) $transition['to_stage'],
                'total_stars' => $stars, 'wallet' => $wallet,
                'village' => $this->village($uid)];
        }, 3);
    }

    /** Home summary: album + village + recent bonuses in one read. */
    public function state(int $uid): array {
        if (!$this->enabled())
            return ['enabled' => false, 'wallet' => $this->wallet->balance($uid)];
        $album = $this->album($uid);
        $recent = DB::table('variety_attempt_bonuses')->where('user_id', $uid)
            ->orderByDesc('id')->limit(10)->get()
            ->map(fn($r) => ['kind' => $r->kind, 'attempt_id' => $r->attempt_id,
                'score_bonus' => (int) $r->score_bonus, 'coins' => (int) $r->coins,
                'created_at' => $r->created_at])->all();
        return ['enabled' => true,
            'album' => ['total_owned' => $album['total_owned'],
                'total_stickers' => $album['total_stickers'],
                'claimable_worlds' => array_values(array_map(
                    fn($w) => $w['world_id'],
                    array_filter($album['worlds'], fn($w) => $w['reward_claimable']))),
                'worlds' => array_map(fn($w) => [
                    'world_id' => $w['world_id'], 'title' => $w['title'],
                    'owned' => $w['owned'], 'golden' => $w['golden'],
                    'total' => $w['total'], 'complete' => $w['complete'],
                    'reward_claimable' => $w['reward_claimable']], $album['worlds'])],
            'village' => $this->village($uid),
            'recent_bonuses' => $recent,
            'wallet' => $this->wallet->balance($uid)];
    }
}
