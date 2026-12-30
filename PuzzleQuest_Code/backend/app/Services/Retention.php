<?php
namespace App\Services;
use App\Support\Json;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

/**
 * Retention loops (wave 4): streak freeze/repair, comeback rewards,
 * weekly league divisions, season-pass free track and limited-time
 * events (double-coins weekend, puzzle rush).
 *
 * Server-authoritative throughout, like Wheel/DailyChallenge:
 *  - Active days are derived from server records only (retention_days
 *    check-ins, daily/wheel claims, completed attempts). The app never
 *    sends a streak, an absence, points, XP or a prize.
 *  - Every grant/debit goes through Wallet with an idempotent reference
 *    (`retention:...`, `league:{week}`, `season:{id}:{level}`,
 *    `event:double:{attempt}`, `event:rush:{run}`), and one-time grants
 *    also pin a claims row, so retries can never pay twice.
 *  - Kill switches live in config/retention.php and can be overridden at
 *    runtime via the settings table (see config header). A switch off
 *    blocks new grants; nothing already credited is revoked.
 *  - Tables are additive (2026_12_30_000101_create_retention); if the
 *    migration has not run yet every entry point fails closed with
 *    `retention_unavailable` instead of erroring.
 */
final class Retention {
    public function __construct(private Wallet $wallet, private Settings $settings) {}

    // ---------- plumbing ----------

    public static function tableExists(): bool {
        return \Illuminate\Support\Facades\Schema::hasTable('retention_state');
    }

    private function requireTables(): void {
        if (!self::tableExists()) Json::fail('retention_unavailable', 503);
    }

    /** Config value, with a boolean settings-table override winning. */
    public function enabled(string $feature): bool {
        $overrides = $this->settings->many([
            'retention.enabled', 'retention.'.$feature.'.enabled',
        ]);
        if (array_key_exists('retention.enabled', $overrides)
            && is_bool($overrides['retention.enabled'])
            && !$overrides['retention.enabled']) return false;
        if (array_key_exists('retention.'.$feature.'.enabled', $overrides)
            && is_bool($overrides['retention.'.$feature.'.enabled']))
            return $overrides['retention.'.$feature.'.enabled'];
        if (!config('retention.enabled', true)) return false;
        return (bool) config('retention.'.$feature.'.enabled', true);
    }

    private function requireEnabled(string $feature): void {
        $this->requireTables();
        if (!$this->enabled($feature)) Json::fail('retention_'.$feature.'_disabled', 409);
    }

    private function today(): CarbonImmutable {
        return CarbonImmutable::now('UTC')->startOfDay();
    }

    private function weekKey(CarbonImmutable $day): string {
        return $day->format('o-\WW');
    }

    private function weekStart(CarbonImmutable $day): CarbonImmutable {
        return $day->startOfWeek(CarbonImmutable::MONDAY);
    }

    /** Locked state row, created on first use. Caller holds transaction. */
    private function stateRow(int $uid): object {
        DB::table('users')->where('id', $uid)->lockForUpdate()->first();
        $row = DB::table('retention_state')->where('user_id', $uid)->lockForUpdate()->first();
        if (!$row) {
            DB::table('retention_state')->insertOrIgnore([
                'user_id' => $uid, 'created_at' => now(), 'updated_at' => now()]);
            $row = DB::table('retention_state')->where('user_id', $uid)->lockForUpdate()->first();
        }
        return $row;
    }

    private function saveState(int $uid, array $fields): void {
        DB::table('retention_state')->where('user_id', $uid)
            ->update($fields + ['updated_at' => now()]);
    }

    // ---------- active days / streak ----------

    /**
     * Set of active UTC dates (Y-m-d => true) from server records only:
     * retention check-ins/freezes/repairs, daily-reward claims, free
     * wheel spins and completed attempts.
     */
    public function activeDays(int $uid): array {
        $days = [];
        foreach (DB::table('retention_days')->where('user_id', $uid)->pluck('date_utc') as $d)
            $days[substr((string) $d, 0, 10)] = true;
        foreach (DB::table('claims')->where('user_id', $uid)->where('type', 'daily')
                     ->pluck('reference') as $ref)
            if (preg_match('/^\d{4}-\d{2}-\d{2}$/', (string) $ref)) $days[$ref] = true;
        foreach (DB::table('claims')->where('user_id', $uid)->where('type', 'wheel_spin')
                     ->where('reference', 'like', 'free:%')->pluck('reference') as $ref)
            $days[substr((string) $ref, 5, 10)] = true;
        foreach (DB::table('attempts')->where('user_id', $uid)->where('state', 'completed')
                     ->whereNotNull('completed_at')->pluck('completed_at') as $at)
            $days[substr((string) $at, 0, 10)] = true;
        return $days;
    }

    /** Consecutive active days ending today (or yesterday if today pending). */
    public function streakLength(array $days, ?CarbonImmutable $today = null): int {
        $cursor = $today ?? $this->today();
        if (!isset($days[$cursor->toDateString()])) $cursor = $cursor->subDay();
        $streak = 0;
        while (isset($days[$cursor->toDateString()])) {
            $streak++;
            $cursor = $cursor->subDay();
        }
        return $streak;
    }

    /**
     * Lazy upkeep run on every retention touch (inside the caller's
     * transaction, state row locked): weekly freeze grant, automatic
     * freeze consumption for a fully-coverable gap, comeback-episode
     * pinning and previous-week league settlement. Returns fresh row.
     */
    private function touch(int $uid, object $row): object {
        $today = $this->today();
        $fields = ['last_seen_date' => $today->toDateString()];

        if ($this->enabled('streak')) {
            $week = $this->weekKey($today);
            if ($row->freeze_grant_week !== $week) {
                $grant = max(0, (int) config('retention.streak.freeze_grant_per_week', 1));
                $cap = max(0, (int) config('retention.streak.freeze_cap', 3));
                $fields['freezes'] = min($cap, (int) $row->freezes + $grant);
                $fields['freeze_grant_week'] = $week;
                $row->freezes = $fields['freezes'];
            }
        }

        $days = $this->activeDays($uid);
        $past = array_filter(array_keys($days),
            fn($d) => $d < $today->toDateString());
        $lastActive = $past ? max($past) : null;

        if ($lastActive !== null) {
            $gapStart = CarbonImmutable::parse($lastActive, 'UTC')->addDay();
            $gapDays = (int) $gapStart->diffInDays($today); // missed full days before today
            if ($gapDays > 0) {
                // Freeze: only when the whole gap is coverable, so a
                // freeze is never wasted on a streak that still breaks.
                if ($this->enabled('streak') && (int) $row->freezes >= $gapDays
                    && $this->streakLength($days, CarbonImmutable::parse($lastActive, 'UTC')) >= 1) {
                    for ($i = 0; $i < $gapDays; $i++) {
                        DB::table('retention_days')->insertOrIgnore([
                            'user_id' => $uid,
                            'date_utc' => $gapStart->addDays($i)->toDateString(),
                            'source' => 'freeze', 'created_at' => now()]);
                    }
                    $fields['freezes'] = (int) $row->freezes - $gapDays;
                    $row->freezes = $fields['freezes'];
                } elseif ($this->enabled('comeback')
                    && $row->comeback_episode_date !== $lastActive) {
                    // Pin the absence episode once; playing today must
                    // not erase the tier it earned.
                    $tier = $this->comebackTier($gapDays);
                    if ($tier !== null) {
                        $fields['comeback_episode_date'] = $lastActive;
                        $fields['comeback_tier_days'] = $tier;
                    }
                }
            }
        }

        $this->saveState($uid, $fields);
        $row = DB::table('retention_state')->where('user_id', $uid)->first();
        if ($this->enabled('league')) $row = $this->settleLeague($uid, $row);
        return $row;
    }

    private function comebackTier(int $absentDays): ?int {
        $tier = null;
        foreach (array_keys((array) config('retention.comeback.tiers', [])) as $days)
            if ($absentDays >= (int) $days) $tier = max($tier ?? 0, (int) $days);
        return $tier;
    }

    private function streakView(int $uid, object $row): array {
        $days = $this->activeDays($uid);
        $today = $this->today();
        $past = array_filter(array_keys($days), fn($d) => $d < $today->toDateString());
        $lastActive = $past ? max($past) : null;
        $repair = null;
        if ($lastActive !== null && !isset($days[$today->toDateString()])) {
            $gap = (int) CarbonImmutable::parse($lastActive, 'UTC')->addDay()->diffInDays($today);
            $broken = $this->streakLength($days, CarbonImmutable::parse($lastActive, 'UTC'));
            if ($gap > 0
                && $gap <= (int) config('retention.streak.repair_max_gap_days', 3)
                && $broken >= (int) config('retention.streak.repair_min_streak_days', 2))
                $repair = ['gap_days' => $gap, 'broken_streak_days' => $broken,
                    'cost_coins' => (int) config('retention.streak.repair_cost_coins', 200)];
        }
        return [
            'enabled' => $this->enabled('streak'),
            'streak_days' => $this->streakLength($days, $today),
            'active_today' => isset($days[$today->toDateString()]),
            'freezes' => (int) $row->freezes,
            'freeze_cap' => (int) config('retention.streak.freeze_cap', 3),
            'freeze_cost_coins' => (int) config('retention.streak.freeze_cost_coins', 150),
            'repair' => $repair,
        ];
    }

    /** Record today as an active day (idempotent per UTC day). */
    public function checkin(int $uid): array {
        $this->requireEnabled('streak');
        return DB::transaction(function () use ($uid) {
            $row = $this->touch($uid, $this->stateRow($uid));
            DB::table('retention_days')->insertOrIgnore([
                'user_id' => $uid, 'date_utc' => $this->today()->toDateString(),
                'source' => 'checkin', 'created_at' => now()]);
            return ['streak' => $this->streakView($uid, $row),
                'wallet' => $this->wallet->balance($uid)];
        }, 3);
    }

    /** Buy one extra freeze with coins (server price, cap enforced). */
    public function buyFreeze(int $uid): array {
        $this->requireEnabled('streak');
        return DB::transaction(function () use ($uid) {
            $row = $this->touch($uid, $this->stateRow($uid));
            $cap = (int) config('retention.streak.freeze_cap', 3);
            if ((int) $row->freezes >= $cap) Json::fail('freeze_cap_reached', 409);
            $bought = DB::table('claims')->where('user_id', $uid)
                ->where('type', 'retention_freeze_buy')->count();
            $cost = (int) config('retention.streak.freeze_cost_coins', 150);
            $wallet = $this->wallet->change($uid,
                'retention:freeze_buy:'.($bought + 1), ['coins' => -$cost],
                ['feature' => 'streak_freeze']);
            DB::table('claims')->insert(['user_id' => $uid,
                'type' => 'retention_freeze_buy', 'reference' => (string) ($bought + 1),
                'payload' => Json::encode(['cost_coins' => $cost]), 'created_at' => now()]);
            $this->saveState($uid, ['freezes' => (int) $row->freezes + 1]);
            $row = DB::table('retention_state')->where('user_id', $uid)->first();
            return ['streak' => $this->streakView($uid, $row), 'wallet' => $wallet];
        }, 3);
    }

    /** Pay coins to fill a short gap and restore the broken streak. */
    public function repairStreak(int $uid): array {
        $this->requireEnabled('streak');
        return DB::transaction(function () use ($uid) {
            $row = $this->touch($uid, $this->stateRow($uid));
            $view = $this->streakView($uid, $row);
            if ($view['repair'] === null) Json::fail('streak_repair_unavailable', 409);
            $today = $this->today();
            $days = $this->activeDays($uid);
            $past = array_filter(array_keys($days), fn($d) => $d < $today->toDateString());
            $lastActive = max($past);
            $cost = $view['repair']['cost_coins'];
            $wallet = $this->wallet->change($uid,
                'retention:repair:'.$lastActive.':'.$today->toDateString(),
                ['coins' => -$cost],
                ['feature' => 'streak_repair', 'gap_days' => $view['repair']['gap_days']]);
            $gapStart = CarbonImmutable::parse($lastActive, 'UTC')->addDay();
            for ($i = 0; $i < $view['repair']['gap_days']; $i++) {
                DB::table('retention_days')->insertOrIgnore([
                    'user_id' => $uid,
                    'date_utc' => $gapStart->addDays($i)->toDateString(),
                    'source' => 'repair', 'created_at' => now()]);
            }
            DB::table('retention_days')->insertOrIgnore([
                'user_id' => $uid, 'date_utc' => $today->toDateString(),
                'source' => 'checkin', 'created_at' => now()]);
            return ['streak' => $this->streakView($uid, $row), 'wallet' => $wallet];
        }, 3);
    }

    // ---------- comeback ----------

    private function comebackView(object $row): array {
        $pending = $row->comeback_episode_date !== null
            && $row->comeback_tier_days !== null
            && !DB::table('claims')->where('user_id', $row->user_id)
                ->where('type', 'retention_comeback')
                ->where('reference', $row->comeback_episode_date)->exists();
        return [
            'enabled' => $this->enabled('comeback'),
            'pending' => $pending,
            'tier_days' => $pending ? (int) $row->comeback_tier_days : null,
            'reward' => $pending
                ? (array) config('retention.comeback.tiers.'.(int) $row->comeback_tier_days, [])
                : null,
            'tiers' => (object) config('retention.comeback.tiers', []),
        ];
    }

    public function claimComeback(int $uid): array {
        $this->requireEnabled('comeback');
        return DB::transaction(function () use ($uid) {
            $row = $this->touch($uid, $this->stateRow($uid));
            $view = $this->comebackView($row);
            if (!$view['pending']) Json::fail('comeback_not_pending', 409);
            $reward = array_filter(array_map('intval', $view['reward']));
            $wallet = $this->wallet->change($uid,
                'retention:comeback:'.$row->comeback_episode_date, $reward,
                ['feature' => 'comeback', 'tier_days' => (int) $row->comeback_tier_days]);
            DB::table('claims')->insertOrIgnore(['user_id' => $uid,
                'type' => 'retention_comeback',
                'reference' => $row->comeback_episode_date,
                'payload' => Json::encode(['tier_days' => (int) $row->comeback_tier_days,
                    'reward' => $reward]),
                'created_at' => now()]);
            $this->saveState($uid, ['comeback_episode_date' => null,
                'comeback_tier_days' => null]);
            return ['reward' => $reward, 'wallet' => $wallet];
        }, 3);
    }

    // ---------- weekly league ----------

    private function divisions(): array {
        return array_values((array) config('retention.league.divisions', []));
    }

    /** League points for a set of users in one Mon-Sun UTC week window. */
    private function leaguePoints(array $uids, CarbonImmutable $weekStart): array {
        $points = array_fill_keys($uids, 0);
        if (!$uids) return $points;
        $perStar = (int) config('retention.league.points_per_star', 10);
        $perCompletion = (int) config('retention.league.points_per_completion', 5);
        $rows = DB::table('attempts')->whereIn('user_id', $uids)
            ->where('state', 'completed')
            ->where('completed_at', '>=', $weekStart->toDateTimeString())
            ->where('completed_at', '<', $weekStart->addWeek()->toDateTimeString())
            ->get(['user_id', 'rating']);
        foreach ($rows as $r)
            $points[(int) $r->user_id] += (int) $r->rating * $perStar + $perCompletion;
        return $points;
    }

    private function ensureLeagueMember(int $uid, object $row): object {
        $today = $this->today();
        $week = $this->weekKey($today);
        $member = DB::table('retention_league_members')
            ->where('week_key', $week)->where('user_id', $uid)->first();
        if ($member) return $member;
        $division = min(max(0, (int) $row->division), count($this->divisions()) - 1);
        $cohort = max(1, (int) config('retention.league.cohort_size', 30));
        $joined = DB::table('retention_league_members')
            ->where('week_key', $week)->where('division', $division)->count();
        DB::table('retention_league_members')->insertOrIgnore([
            'week_key' => $week, 'user_id' => $uid, 'division' => $division,
            'bucket' => intdiv($joined, $cohort),
            'created_at' => now(), 'updated_at' => now()]);
        return DB::table('retention_league_members')
            ->where('week_key', $week)->where('user_id', $uid)->first();
    }

    /**
     * Settle last week for this player exactly once: rank inside their
     * cohort from server attempt records, promote/relegate, pay the
     * division reward through the wallet. Other members settle lazily
     * on their own next touch; ranks are deterministic either way.
     */
    private function settleLeague(int $uid, object $row): object {
        $prevStart = $this->weekStart($this->today())->subWeek();
        $prevWeek = $this->weekKey($prevStart);
        if ($row->settled_week === $prevWeek) return $row;
        $member = DB::table('retention_league_members')
            ->where('week_key', $prevWeek)->where('user_id', $uid)
            ->lockForUpdate()->first();
        if (!$member || $member->settled_at !== null) {
            $this->saveState($uid, ['settled_week' => $prevWeek]);
            return DB::table('retention_state')->where('user_id', $uid)->first();
        }
        $cohort = DB::table('retention_league_members')
            ->where('week_key', $prevWeek)
            ->where('division', $member->division)
            ->where('bucket', $member->bucket)->pluck('user_id')
            ->map(fn($id) => (int) $id)->all();
        $points = $this->leaguePoints($cohort, $prevStart);
        $ranked = $cohort;
        usort($ranked, fn($a, $b) => ($points[$b] <=> $points[$a]) ?: ($a <=> $b));
        $rank = array_search($uid, $ranked, true) + 1;
        $myPoints = $points[$uid];
        $divisions = $this->divisions();
        $division = (int) $member->division;
        $promoteTop = (int) config('retention.league.promote_top', 5);
        $relegateBottom = (int) config('retention.league.relegate_bottom', 5);
        $next = $division;
        if ($myPoints > 0 && $rank <= $promoteTop && $division < count($divisions) - 1)
            $next = $division + 1;
        elseif ($division > 0 && count($cohort) > $promoteTop + $relegateBottom
            && $rank > count($cohort) - $relegateBottom)
            $next = $division - 1;
        if ($myPoints > 0) {
            $reward = (int) ($divisions[$division]['reward_coins'] ?? 0);
            if ($reward > 0) $this->wallet->change($uid,
                'league:'.$prevWeek, ['coins' => $reward],
                ['feature' => 'league', 'division' => $divisions[$division]['key'] ?? $division,
                 'rank' => $rank, 'points' => $myPoints]);
        }
        DB::table('retention_league_members')->where('id', $member->id)->update([
            'final_points' => $myPoints, 'final_rank' => $rank,
            'settled_at' => now(), 'updated_at' => now()]);
        DB::table('claims')->insertOrIgnore(['user_id' => $uid,
            'type' => 'retention_league', 'reference' => $prevWeek,
            'payload' => Json::encode(['rank' => $rank, 'points' => $myPoints,
                'from_division' => $division, 'to_division' => $next]),
            'created_at' => now()]);
        $this->saveState($uid, ['division' => $next, 'settled_week' => $prevWeek]);
        return DB::table('retention_state')->where('user_id', $uid)->first();
    }

    private function leagueView(int $uid, object $row): array {
        $today = $this->today();
        $weekStart = $this->weekStart($today);
        $member = $this->ensureLeagueMember($uid, $row);
        $cohort = DB::table('retention_league_members')
            ->where('week_key', $member->week_key)
            ->where('division', $member->division)
            ->where('bucket', $member->bucket)->get();
        $points = $this->leaguePoints(
            $cohort->pluck('user_id')->map(fn($id) => (int) $id)->all(), $weekStart);
        $users = DB::table('users')->whereIn('id', array_keys($points))
            ->get(['id', 'name', 'avatar'])->keyBy('id');
        $rows = [];
        foreach ($points as $playerId => $pts) {
            $u = $users[$playerId] ?? null;
            $rows[] = ['player_id' => $playerId, 'name' => $u->name ?? '',
                'avatar' => $u->avatar ?? null, 'points' => $pts,
                'me' => $playerId === $uid];
        }
        usort($rows, fn($a, $b) => ($b['points'] <=> $a['points'])
            ?: ($a['player_id'] <=> $b['player_id']));
        foreach ($rows as $i => &$r) $r['rank'] = $i + 1;
        unset($r);
        $divisions = $this->divisions();
        $lastSettlement = DB::table('claims')->where('user_id', $uid)
            ->where('type', 'retention_league')->orderByDesc('id')->first();
        return [
            'enabled' => $this->enabled('league'),
            'week_key' => $member->week_key,
            'starts_at' => $weekStart->toIso8601String(),
            'ends_at' => $weekStart->addWeek()->toIso8601String(),
            'division' => (int) $member->division,
            'divisions' => $divisions,
            'promote_top' => (int) config('retention.league.promote_top', 5),
            'relegate_bottom' => (int) config('retention.league.relegate_bottom', 5),
            'rows' => $rows,
            'me' => collect($rows)->firstWhere('player_id', $uid),
            'last_settlement' => $lastSettlement ? [
                'week_key' => $lastSettlement->reference,
                'result' => Json::read($lastSettlement->payload)] : null,
        ];
    }

    // ---------- season pass (free track) ----------

    private function seasonXp(int $uid): int {
        $starts = CarbonImmutable::parse((string) config('retention.season.starts_at'), 'UTC');
        $ends = CarbonImmutable::parse((string) config('retention.season.ends_at'), 'UTC');
        $perStar = (int) config('retention.season.xp_per_star', 10);
        $perCompletion = (int) config('retention.season.xp_per_completion', 5);
        $rows = DB::table('attempts')->where('user_id', $uid)
            ->where('state', 'completed')
            ->where('completed_at', '>=', $starts->toDateTimeString())
            ->where('completed_at', '<', $ends->toDateTimeString())
            ->get(['rating']);
        $xp = 0;
        foreach ($rows as $r) $xp += (int) $r->rating * $perStar + $perCompletion;
        return $xp;
    }

    private function seasonView(int $uid): array {
        $levels = (array) config('retention.season.levels', []);
        ksort($levels);
        $xp = $this->seasonXp($uid);
        $seasonId = (string) config('retention.season.id');
        $claimed = DB::table('claims')->where('user_id', $uid)
            ->where('type', 'retention_season')
            ->where('reference', 'like', $seasonId.':%')
            ->pluck('reference')
            ->map(fn($ref) => (int) substr((string) $ref, strlen($seasonId) + 1))
            ->all();
        $current = 0;
        $view = [];
        foreach ($levels as $level => $def) {
            $unlocked = $xp >= (int) $def['xp'];
            if ($unlocked) $current = (int) $level;
            $view[] = ['level' => (int) $level, 'xp_required' => (int) $def['xp'],
                'reward' => (array) $def['reward'], 'unlocked' => $unlocked,
                'claimed' => in_array((int) $level, $claimed, true)];
        }
        $now = CarbonImmutable::now('UTC');
        return [
            'enabled' => $this->enabled('season'),
            'id' => $seasonId,
            'name_ar' => config('retention.season.name_ar'),
            'name_en' => config('retention.season.name_en'),
            'starts_at' => config('retention.season.starts_at'),
            'ends_at' => config('retention.season.ends_at'),
            'active' => $now->gte(CarbonImmutable::parse((string) config('retention.season.starts_at'), 'UTC'))
                && $now->lt(CarbonImmutable::parse((string) config('retention.season.ends_at'), 'UTC')),
            'xp' => $xp,
            'level' => $current,
            'levels' => $view,
        ];
    }

    public function claimSeasonLevel(int $uid, int $level): array {
        $this->requireEnabled('season');
        return DB::transaction(function () use ($uid, $level) {
            $this->touch($uid, $this->stateRow($uid));
            $view = $this->seasonView($uid);
            $def = collect($view['levels'])->firstWhere('level', $level);
            if (!$def) Json::fail('season_level_not_found', 404);
            if (!$def['unlocked']) Json::fail('season_level_locked', 409,
                ['xp' => $view['xp'], 'xp_required' => $def['xp_required']]);
            if ($def['claimed']) Json::fail('season_level_already_claimed', 409);
            $seasonId = (string) config('retention.season.id');
            $reward = array_filter(array_map('intval', $def['reward']));
            $wallet = $this->wallet->change($uid,
                'season:'.$seasonId.':'.$level, $reward,
                ['feature' => 'season_pass', 'level' => $level]);
            DB::table('claims')->insertOrIgnore(['user_id' => $uid,
                'type' => 'retention_season', 'reference' => $seasonId.':'.$level,
                'payload' => Json::encode(['reward' => $reward, 'xp' => $view['xp']]),
                'created_at' => now()]);
            return ['level' => $level, 'reward' => $reward, 'wallet' => $wallet,
                'season' => $this->seasonView($uid)];
        }, 3);
    }

    // ---------- limited-time events ----------

    public function eventEnabled(string $event): bool {
        if (!$this->enabled('events')) return false;
        $override = $this->settings->get(
            'retention.events.'.$event.'.enabled');
        if (is_bool($override)) return $override;
        return (bool) config('retention.events.'.$event.'.enabled', true);
    }

    /** Is the double-coins weekend live at $at (default: now, UTC)? */
    public function doubleCoinsActive(?CarbonImmutable $at = null): bool {
        if (!$this->eventEnabled('double_coins_weekend')) return false;
        $days = array_map('intval',
            (array) config('retention.events.double_coins_weekend.iso_weekdays', [5, 6]));
        return in_array(($at ?? CarbonImmutable::now('UTC'))->dayOfWeekIso, $days, true);
    }

    public function coinMultiplier(): int {
        return $this->doubleCoinsActive()
            ? max(1, (int) config('retention.events.double_coins_weekend.multiplier', 2))
            : 1;
    }

    private function eventsView(int $uid): array {
        $now = CarbonImmutable::now('UTC');
        $run = DB::table('retention_rush_runs')->where('user_id', $uid)
            ->whereNull('claimed_at')->where('expires_at', '>', $now->toDateTimeString())
            ->orderByDesc('started_at')->first();
        $runsToday = DB::table('retention_rush_runs')->where('user_id', $uid)
            ->where('started_at', '>=', $this->today()->toDateTimeString())->count();
        return [
            'enabled' => $this->enabled('events'),
            'double_coins_weekend' => [
                'enabled' => $this->eventEnabled('double_coins_weekend'),
                'active' => $this->doubleCoinsActive($now),
                'multiplier' => $this->coinMultiplier(),
                'iso_weekdays' => array_map('intval', (array) config(
                    'retention.events.double_coins_weekend.iso_weekdays', [5, 6])),
            ],
            'puzzle_rush' => [
                'enabled' => $this->eventEnabled('puzzle_rush'),
                'duration_minutes' => (int) config('retention.events.puzzle_rush.duration_minutes', 15),
                'tiers' => (object) config('retention.events.puzzle_rush.tiers', []),
                'runs_today' => $runsToday,
                'max_runs_per_day' => (int) config('retention.events.puzzle_rush.max_runs_per_day', 3),
                'active_run' => $run ? $this->rushRunView($uid, $run) : null,
            ],
        ];
    }

    /**
     * Claim the weekend bonus for one completed attempt: the server
     * reads the base completion coins from the wallet ledger
     * (`first:{level}` / `repeat:{attempt}`) and credits the extra
     * (multiplier - 1) share exactly once per attempt.
     */
    public function claimDoubleCoins(int $uid, string $attemptId): array {
        $this->requireTables();
        if (!$this->eventEnabled('double_coins_weekend'))
            Json::fail('retention_events_disabled', 409);
        return DB::transaction(function () use ($uid, $attemptId) {
            $this->touch($uid, $this->stateRow($uid));
            $attempt = DB::table('attempts')->where('id', $attemptId)
                ->where('user_id', $uid)->first();
            if (!$attempt || $attempt->state !== 'completed' || !$attempt->completed_at)
                Json::fail('attempt_not_completed', 409);
            $completedAt = CarbonImmutable::parse($attempt->completed_at, 'UTC');
            if (!$this->doubleCoinsActive($completedAt)
                || $completedAt->lt($this->today()))
                Json::fail('double_coins_not_active', 409);
            $base = 0;
            foreach (['repeat:'.$attemptId, 'first:'.$attempt->level_id] as $ref) {
                $ledger = DB::table('ledger')->where('user_id', $uid)
                    ->where('reference', $ref)->first();
                // The base must be today's own completion credit, never
                // an old first-completion row for the same level.
                if ($ledger && substr((string) $ledger->created_at, 0, 10)
                        === $completedAt->toDateString()) {
                    $base = max(0, (int) (Json::read($ledger->delta)['coins'] ?? 0));
                    if ($base > 0) break;
                }
            }
            if ($base <= 0) Json::fail('double_coins_no_base_reward', 409);
            $bonus = $base * ($this->coinMultiplier() - 1);
            $wallet = $this->wallet->change($uid, 'event:double:'.$attemptId,
                ['coins' => $bonus],
                ['feature' => 'double_coins_weekend', 'base_coins' => $base]);
            DB::table('claims')->insertOrIgnore(['user_id' => $uid,
                'type' => 'retention_double_coins', 'reference' => $attemptId,
                'payload' => Json::encode(['base_coins' => $base, 'bonus_coins' => $bonus]),
                'created_at' => now()]);
            return ['attempt_id' => $attemptId, 'base_coins' => $base,
                'bonus_coins' => $bonus, 'wallet' => $wallet];
        }, 3);
    }

    private function rushCompletions(int $uid, object $run): int {
        $until = min($run->expires_at, CarbonImmutable::now('UTC')->toDateTimeString());
        return DB::table('attempts')->where('user_id', $uid)
            ->where('state', 'completed')
            ->where('completed_at', '>=', $run->started_at)
            ->where('completed_at', '<=', $until)->count();
    }

    private function rushRunView(int $uid, object $run): array {
        return ['id' => $run->id, 'started_at' => $run->started_at,
            'expires_at' => $run->expires_at,
            'completions' => $run->final_completions !== null
                ? (int) $run->final_completions : $this->rushCompletions($uid, $run),
            'claimed' => $run->claimed_at !== null];
    }

    /** Start (or resume) a timed puzzle-rush run. Server clock only. */
    public function startRush(int $uid): array {
        $this->requireTables();
        if (!$this->eventEnabled('puzzle_rush'))
            Json::fail('retention_events_disabled', 409);
        return DB::transaction(function () use ($uid) {
            $this->touch($uid, $this->stateRow($uid));
            $now = CarbonImmutable::now('UTC');
            $active = DB::table('retention_rush_runs')->where('user_id', $uid)
                ->whereNull('claimed_at')
                ->where('expires_at', '>', $now->toDateTimeString())
                ->orderByDesc('started_at')->first();
            if ($active) return ['run' => $this->rushRunView($uid, $active)];
            $runsToday = DB::table('retention_rush_runs')->where('user_id', $uid)
                ->where('started_at', '>=', $this->today()->toDateTimeString())->count();
            if ($runsToday >= (int) config('retention.events.puzzle_rush.max_runs_per_day', 3))
                Json::fail('puzzle_rush_daily_limit', 409);
            $id = (string) Str::uuid();
            $minutes = (int) config('retention.events.puzzle_rush.duration_minutes', 15);
            DB::table('retention_rush_runs')->insert([
                'id' => $id, 'user_id' => $uid,
                'started_at' => $now->toDateTimeString(),
                'expires_at' => $now->addMinutes($minutes)->toDateTimeString(),
                'created_at' => now(), 'updated_at' => now()]);
            $run = DB::table('retention_rush_runs')->where('id', $id)->first();
            return ['run' => $this->rushRunView($uid, $run)];
        }, 3);
    }

    /** Claim a rush run: completions counted from server attempt rows. */
    public function claimRush(int $uid, string $runId): array {
        $this->requireTables();
        if (!$this->eventEnabled('puzzle_rush'))
            Json::fail('retention_events_disabled', 409);
        return DB::transaction(function () use ($uid, $runId) {
            $this->touch($uid, $this->stateRow($uid));
            $run = DB::table('retention_rush_runs')->where('id', $runId)
                ->where('user_id', $uid)->lockForUpdate()->first();
            if (!$run) Json::fail('puzzle_rush_run_not_found', 404);
            if ($run->claimed_at !== null) Json::fail('puzzle_rush_already_claimed', 409);
            $completions = $this->rushCompletions($uid, $run);
            $coins = 0;
            foreach ((array) config('retention.events.puzzle_rush.tiers', []) as $need => $reward)
                if ($completions >= (int) $need) $coins = max($coins, (int) $reward);
            DB::table('retention_rush_runs')->where('id', $runId)->update([
                'final_completions' => $completions, 'claimed_at' => now(),
                'updated_at' => now()]);
            $wallet = $this->wallet->balance($uid);
            if ($coins > 0) $wallet = $this->wallet->change($uid,
                'event:rush:'.$runId, ['coins' => $coins],
                ['feature' => 'puzzle_rush', 'completions' => $completions]);
            return ['run_id' => $runId, 'completions' => $completions,
                'reward' => ['coins' => $coins], 'wallet' => $wallet];
        }, 3);
    }

    // ---------- combined state ----------

    public function state(int $uid): array {
        $this->requireTables();
        return DB::transaction(function () use ($uid) {
            $row = $this->touch($uid, $this->stateRow($uid));
            return [
                'enabled' => (bool) config('retention.enabled', true),
                'date_utc' => $this->today()->toDateString(),
                'streak' => $this->streakView($uid, $row),
                'comeback' => $this->comebackView($row),
                'league' => $this->enabled('league') ? $this->leagueView($uid, $row) : null,
                'season' => $this->seasonView($uid),
                'events' => $this->eventsView($uid),
                'wallet' => $this->wallet->balance($uid),
            ];
        }, 3);
    }
}
