<?php
namespace App\Services;
use App\Support\Json;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * Collections / album progress / mastery / badge claims.
 *
 * Audit of the pre-existing state this builds on (no schema change):
 *  - GET collections returned raw `progress` rows + `claims` achievement
 *    references + config definitions; album/world aggregation was done
 *    client-side and there was no mastery concept at all.
 *  - The five approved badges were auto-inserted by Game::awardBadges
 *    (insertOrIgnore on claims unique user+type+reference) with
 *    `economic_reward: false` in APPROVED_PRODUCT_RULES.json, plus the
 *    crown_10000_coins badge from Wallet. There was no claim step.
 *  - The collection chest (Rewards) is a separate once-per-player reward
 *    and is deliberately untouched here.
 *
 * This service is purely derived + one claim stamp, so migration
 * 2026_12_29_000012 is NOT needed: `progress`, `attempts`, `levels`,
 * `worlds` and the unique `claims(user_id,type,reference)` key already
 * carry everything, and adding tables would only create a second source
 * of truth that can drift from confirmed progress.
 *
 * Rules (server-authoritative; the client only displays):
 *  - Album: a picture is collected on first confirmed completion
 *    (`progress.best_stars >= 1`), per published world / published level
 *    with an active revision. Percent, stars, next uncollected level.
 *  - Mastery per level comes from ONE best eligible attempt (axes are
 *    never mixed across attempts): no-hint 40 + speed 40 + piece-count
 *    tier 20 = 100. Speed uses the attempt snapshot thresholds
 *    (three/two-star seconds, capped like Game::catalog); piece tiers
 *    mirror Game::standardTimeLimit bands (<=16, <=32, >32).
 *  - Eligible attempts are completed + rank_verified only, excluding
 *    friend-arena and daily-challenge attempts. That excludes offline
 *    sync (client-reported elapsed, rank_verified=false) and skip-ad
 *    finishes (score 0, rank_verified=false): mastery must not be
 *    farmable from unverified clocks. Album collection still counts
 *    those completions, matching the approved picture-unlock rule.
 *  - Badges: legacy five + crown keep their approved no-economic-reward
 *    policy; new mastery badges are likewise stamps, not currency.
 *    Claiming is an explicit one-time stamp in
 *    claims(type='badge_claim', reference=badge_id). Retries return
 *    duplicate=true with the original claimed_at and change nothing —
 *    no wallet delta is ever issued here, so a retry cannot double-pay.
 */
final class CollectionsMastery {
    public const CLAIM_TYPE = 'badge_claim';
    public const EARNED_TYPE = 'achievement';
    public const MASTER_POINTS = 85;

    /** New mastery badges: id => [name, metric, target]. */
    public static function masteryBadgeDefinitions(): array {
        return [
            'no_hint_solver'   => ['No-Hint Solver', 'no_hint_levels', 1],
            'no_hint_master'   => ['No-Hint Master', 'no_hint_levels', 5],
            'speed_solver'     => ['Speed Solver', 'speed_levels', 1],
            'speed_master'     => ['Speed Master', 'speed_levels', 5],
            'big_picture_solver' => ['Big Picture Solver', 'large_piece_levels', 1],
            'album_master'     => ['Album Master', 'complete_albums', 1],
            'level_master'     => ['Level Master', 'master_levels', 1],
            'mastery_collector' => ['Mastery Collector', 'master_levels', 5],
        ];
    }

    public static function pieceTier(int $pieces): int {
        return $pieces <= 16 ? 1 : ($pieces <= 32 ? 2 : 3);
    }

    public static function albumPercent(int $collected, int $total): int {
        if ($total <= 0) return 0;
        return intdiv(max(0, min($collected, $total)) * 100, $total);
    }

    public static function masteryTier(int $points): string {
        return $points >= self::MASTER_POINTS ? 'master'
            : ($points >= 65 ? 'gold'
            : ($points >= 40 ? 'silver'
            : ($points > 0 ? 'bronze' : 'none')));
    }

    /**
     * Pure mastery breakdown for one completed attempt. Input keys:
     * hints_used, elapsed_ms, piece_count, three_star_seconds,
     * two_star_seconds (thresholds optional; derived from the standard
     * time limit exactly as Game::catalog caps them).
     */
    public static function masteryForAttempt(array $a): array {
        $pieces = max(1, (int) ($a['piece_count'] ?? 0));
        $elapsed = max(0, (int) ($a['elapsed_ms'] ?? 0));
        $hints = max(0, (int) ($a['hints_used'] ?? 0));
        $limit = Game::standardTimeLimit($pieces);
        $three = isset($a['three_star_seconds'])
            ? min((int) $a['three_star_seconds'], (int) ($limit * .6))
            : (int) ($limit * .6);
        $two = isset($a['two_star_seconds'])
            ? min((int) $a['two_star_seconds'], (int) ($limit * .8))
            : (int) ($limit * .8);
        $noHint = $hints === 0;
        $speedBand = $elapsed <= $three * 1000 ? 'three_star'
            : ($elapsed <= $two * 1000 ? 'two_star'
            : ($elapsed <= $limit * 1000 ? 'within_limit' : 'over_limit'));
        $speedPoints = ['three_star' => 40, 'two_star' => 30,
                        'within_limit' => 20, 'over_limit' => 10][$speedBand];
        $tier = self::pieceTier($pieces);
        $piecePoints = [1 => 10, 2 => 15, 3 => 20][$tier];
        $points = ($noHint ? 40 : 0) + $speedPoints + $piecePoints;
        return [
            'points' => $points,
            'tier' => self::masteryTier($points),
            'no_hint' => $noHint,
            'hints_used' => $hints,
            'speed_band' => $speedBand,
            'speed_points' => $speedPoints,
            'elapsed_ms' => $elapsed,
            'piece_count' => $pieces,
            'piece_tier' => $tier,
            'piece_points' => $piecePoints,
        ];
    }

    /** Eligible (verified, non-challenge) completed attempts for a player. */
    private function eligibleAttempts(int $uid) {
        $q = DB::table('attempts')->where('user_id', $uid)
            ->where('state', 'completed')->where('rank_verified', true);
        if (Schema::hasTable('friend_challenge_runs'))
            $q->whereNotIn('id', DB::table('friend_challenge_runs')->select('attempt_id'));
        if (Schema::hasTable('daily_challenge_entries'))
            $q->whereNotIn('id', DB::table('daily_challenge_entries')->select('attempt_id'));
        return $q->orderBy('completed_at')->get();
    }

    /**
     * Per-level best mastery plus distinct-level axis counts. Axis counts
     * (for badges) consider every eligible attempt: a no-hint clear counts
     * even if a faster hinted clear holds the level's best points.
     */
    private function mastery(int $uid): array {
        $best = [];
        $noHint = $speed = $large = [];
        foreach ($this->eligibleAttempts($uid) as $attempt) {
            $snapshot = Json::read($attempt->snapshot);
            if (!is_array($snapshot) || empty($snapshot['piece_count'])) continue;
            $m = self::masteryForAttempt([
                'hints_used' => $attempt->hints_used,
                'elapsed_ms' => $attempt->elapsed_ms,
                'piece_count' => $snapshot['piece_count'],
                'three_star_seconds' => $snapshot['three_star_seconds'] ?? null,
                'two_star_seconds' => $snapshot['two_star_seconds'] ?? null,
            ]);
            $levelId = $attempt->level_id;
            if ($m['no_hint']) $noHint[$levelId] = true;
            if ($m['speed_band'] === 'three_star') $speed[$levelId] = true;
            if ($m['piece_tier'] === 3) $large[$levelId] = true;
            $current = $best[$levelId] ?? null;
            if (!$current || $m['points'] > $current['points']
                || ($m['points'] === $current['points']
                    && $m['elapsed_ms'] < $current['elapsed_ms']))
                $best[$levelId] = $m + ['level_id' => $levelId];
        }
        ksort($best);
        $levels = array_values($best);
        return [
            'levels' => $levels,
            'total_points' => array_sum(array_column($levels, 'points')),
            'master_levels' => count(array_filter($levels,
                fn($l) => $l['points'] >= self::MASTER_POINTS)),
            'no_hint_levels' => count($noHint),
            'speed_levels' => count($speed),
            'large_piece_levels' => count($large),
            'by_level' => $best,
        ];
    }

    /** Album progress per published world; also returns overall totals. */
    private function albums(int $uid, array $masteryByLevel): array {
        $progress = DB::table('progress')->where('user_id', $uid)
            ->where('best_stars', '>=', 1)->get()->keyBy('level_id');
        $worlds = DB::table('worlds')->where('published', true)
            ->orderBy('position')->get();
        $levels = DB::table('levels')->where('published', true)
            ->whereNotNull('active_revision_id')
            ->orderBy('position')->get()->groupBy('world_id');
        $albums = [];
        $totals = ['collected' => 0, 'total' => 0, 'stars' => 0,
                   'max_stars' => 0, 'complete_albums' => 0];
        foreach ($worlds as $world) {
            $worldLevels = $levels->get($world->id, collect());
            $collected = $stars = $masteryPoints = $masterLevels = 0;
            $next = null;
            foreach ($worldLevels as $level) {
                $row = $progress->get($level->id);
                if ($row) {
                    $collected++;
                    $stars += min(3, (int) $row->best_stars);
                } elseif ($next === null) {
                    $next = $level->id;
                }
                $m = $masteryByLevel[$level->id] ?? null;
                if ($m) {
                    $masteryPoints += $m['points'];
                    if ($m['points'] >= self::MASTER_POINTS) $masterLevels++;
                }
            }
            $total = $worldLevels->count();
            $complete = $total > 0 && $collected === $total;
            $albums[] = [
                'world_id' => $world->id,
                'title' => Json::read($world->title),
                'collected' => $collected,
                'total' => $total,
                'percent' => self::albumPercent($collected, $total),
                'complete' => $complete,
                'stars' => $stars,
                'max_stars' => $total * 3,
                'mastery_points' => $masteryPoints,
                'max_mastery_points' => $total * 100,
                'master_levels' => $masterLevels,
                'next_level_id' => $next,
            ];
            $totals['collected'] += $collected;
            $totals['total'] += $total;
            $totals['stars'] += $stars;
            $totals['max_stars'] += $total * 3;
            if ($complete) $totals['complete_albums']++;
        }
        $totals['percent'] = self::albumPercent($totals['collected'], $totals['total']);
        return [$albums, $totals];
    }

    /**
     * Legacy badge eligibility derived from confirmed progress, mirroring
     * Game::awardBadges / Wallet crown, so a missing auto-inserted row
     * (e.g. progress predating a badge) never blocks a legitimate claim.
     * Returns badge_id => [current, target, eligible].
     */
    private function legacyProgress(int $uid): array {
        $p = DB::table('progress')->where('user_id', $uid)->get();
        $launch = (array) config('puzzlequest.rules.collections.launch_level_image_ids', []);
        $launchDone = count(array_intersect($launch, $p->pluck('level_id')->all()));
        $stars = (int) $p->sum('best_stars');
        $threes = $p->where('best_stars', 3)->count();
        $lifetime = (int) DB::table('wallets')->where('user_id', $uid)
            ->value('lifetime_coins');
        return [
            'first_steps' => [min($p->count(), 1), 1],
            'green_valley_explorer' => [$launchDone, max(1, count($launch))],
            'perfect_solver' => [min($threes, 1), 1],
            'star_collector' => [min($stars, 10), 10],
            'puzzle_master' => [min($threes, 3), 3],
            'crown_10000_coins' => [min($lifetime, 10000), 10000],
        ];
    }

    private function badges(int $uid, array $metrics): array {
        $earnedRows = DB::table('claims')->where('user_id', $uid)
            ->where('type', self::EARNED_TYPE)->pluck('reference')->flip();
        $claimedRows = DB::table('claims')->where('user_id', $uid)
            ->where('type', self::CLAIM_TYPE)->get()->keyBy('reference');
        $legacy = $this->legacyProgress($uid);
        $names = [];
        foreach ((array) config('puzzlequest.rules.achievements.entries', []) as $e)
            if (!empty($e['id'])) $names[$e['id']] = $e['name'] ?? $e['id'];
        $names['crown_10000_coins'] = 'Coin Crown';
        $badges = [];
        foreach ($legacy as $id => [$current, $target]) {
            $earned = $earnedRows->has($id) || $current >= $target;
            $badges[] = $this->badgeRow($id, $names[$id] ?? $id, 'legacy',
                $earned, $current, $target, $claimedRows->get($id));
        }
        foreach (self::masteryBadgeDefinitions() as $id => [$name, $metric, $target]) {
            $current = (int) ($metrics[$metric] ?? 0);
            $badges[] = $this->badgeRow($id, $name, 'mastery',
                $current >= $target, min($current, $target), $target,
                $claimedRows->get($id));
        }
        return $badges;
    }

    private function badgeRow(string $id, string $name, string $source,
                              bool $earned, int $current, int $target,
                              ?object $claim): array {
        return [
            'id' => $id,
            'name' => $name,
            'source' => $source,
            'earned' => $earned,
            'claimed' => $claim !== null,
            'claimable' => $earned && $claim === null,
            'claimed_at' => $claim?->created_at,
            'progress_current' => $current,
            'progress_target' => $target,
            'economic_reward' => false,
        ];
    }

    public function state(int $uid): array {
        $mastery = $this->mastery($uid);
        [$albums, $totals] = $this->albums($uid, $mastery['by_level']);
        $metrics = $mastery + ['complete_albums' => $totals['complete_albums']];
        $badges = $this->badges($uid, $metrics);
        unset($mastery['by_level']);
        return [
            'albums' => $albums,
            'album_totals' => $totals,
            'mastery' => $mastery,
            'badges' => $badges,
            'claimable_badge_ids' => array_values(array_column(
                array_filter($badges, fn($b) => $b['claimable']), 'id')),
        ];
    }

    /**
     * One-time badge claim stamp. Idempotent: the unique claims key plus
     * the user-row lock make concurrent/retried claims return the original
     * stamp with duplicate=true; no wallet is touched. Unknown badge =>
     * 422 badge_unknown; unearned => 409 badge_not_earned.
     */
    public function claimBadge(int $uid, string $badgeId): array {
        return DB::transaction(function () use ($uid, $badgeId) {
            DB::table('users')->where('id', $uid)->lockForUpdate()->first();
            $badge = collect($this->state($uid)['badges'])
                ->firstWhere('id', $badgeId);
            if (!$badge) Json::fail('badge_unknown', 422);
            $existing = DB::table('claims')->where('user_id', $uid)
                ->where('type', self::CLAIM_TYPE)
                ->where('reference', $badgeId)->first();
            if ($existing)
                return ['duplicate' => true, 'badge_id' => $badgeId,
                        'claimed_at' => $existing->created_at,
                        'state' => $this->state($uid)];
            if (!$badge['earned']) Json::fail('badge_not_earned', 409);
            // Heal a missing legacy auto-award row so the existing
            // collections/achievements reads agree with this claim.
            if ($badge['source'] === 'legacy')
                DB::table('claims')->insertOrIgnore([
                    'user_id' => $uid, 'type' => self::EARNED_TYPE,
                    'reference' => $badgeId, 'created_at' => now()]);
            $now = now();
            DB::table('claims')->insertOrIgnore([
                'user_id' => $uid, 'type' => self::CLAIM_TYPE,
                'reference' => $badgeId,
                'payload' => Json::encode(['badge_id' => $badgeId,
                    'source' => $badge['source'], 'economic_reward' => false]),
                'created_at' => $now]);
            $row = DB::table('claims')->where('user_id', $uid)
                ->where('type', self::CLAIM_TYPE)
                ->where('reference', $badgeId)->first();
            // The user-row lock serializes claims, so reaching here means
            // this call inserted the stamp (existing was checked above).
            return ['duplicate' => false,
                    'badge_id' => $badgeId,
                    'claimed_at' => $row->created_at,
                    'state' => $this->state($uid)];
        }, 3);
    }
}
