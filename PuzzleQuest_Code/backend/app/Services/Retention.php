<?php
namespace App\Services;
use App\Support\Json;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\DB;

/**
 * Retention: daily streak (freeze/repair), weekly league, season pass
 * and the event calendar. Server-authoritative end to end: play days,
 * league points and season XP are derived from completed attempts the
 * server already verified; the client renders state and forwards taps.
 * Every grant/charge rides an idempotent wallet reference plus a unique
 * DB key, so retries (including operation-key replays) never double-pay.
 * Comeback lives in Monetization and is only surfaced here.
 */
final class Retention {
    public function __construct(private Wallet $wallet, private Monetization $monetization) {}

    private function cfg(): array { return (array) config('retention', []); }
    private function knob(string $path, int $default, int $min, int $max): int {
        $v = data_get($this->cfg(), $path, $default);
        return is_int($v) && $v >= $min && $v <= $max ? $v : $default;
    }
    private function enabled(): void {
        if (!($this->cfg()['enabled'] ?? true)) Json::fail('retention_disabled', 409);
    }
    private function row(int $uid): object {
        DB::table('player_retention')->insertOrIgnore([
            'user_id' => $uid, 'created_at' => now(), 'updated_at' => now()]);
        return DB::table('player_retention')->where('user_id', $uid)->first();
    }
    private function weekStart(?CarbonImmutable $at = null): CarbonImmutable {
        return ($at ?? now('UTC')->toImmutable())->startOfWeek(CarbonImmutable::MONDAY)->startOfDay();
    }

    // ---- Streak ----------------------------------------------------------
    /** Covered UTC days: real completions plus freeze/repair rows. */
    private function coveredDays(int $uid): array {
        $days = [];
        foreach (DB::table('attempts')->where('user_id', $uid)
                     ->where('state', 'completed')->whereNotNull('completed_at')
                     ->where('completed_at', '>=', now('UTC')->subDays(400))
                     ->pluck('completed_at') as $at) {
            $days[CarbonImmutable::parse($at)->setTimezone('UTC')->toDateString()] = 'play';
        }
        foreach (DB::table('streak_days')->where('user_id', $uid)->get() as $r) {
            $days[(string) $r->day] = (string) $r->source;
        }
        return $days;
    }
    private function streakLength(array $days, CarbonImmutable $end): int {
        $n = 0; $d = $end;
        while (isset($days[$d->toDateString()])) { $n++; $d = $d->subDay(); }
        return $n;
    }
    public function streakState(int $uid): array {
        $today = now('UTC')->toImmutable()->startOfDay();
        $yesterday = $today->subDay();
        $days = $this->coveredDays($uid);
        $playedToday = isset($days[$today->toDateString()]);
        $current = $playedToday
            ? $this->streakLength($days, $today)
            : $this->streakLength($days, $yesterday);
        // A break is repairable only when yesterday is the single gap
        // between a live streak (day before) and today.
        $gap = !isset($days[$yesterday->toDateString()])
            && isset($days[$yesterday->subDay()->toDateString()]);
        $repairDeadline = $today->addHours(
            $this->knob('streak.repair_window_hours', 48, 1, 24 * 7));
        $row = $this->row($uid);
        return [
            'current_streak' => $current,
            'played_today' => $playedToday,
            'at_risk' => !$playedToday && $current > 0,
            'freezes' => (int) $row->streak_freezes,
            'max_freezes' => $this->knob('streak.max_freezes', 3, 0, 10),
            'freeze_price_coins' => $this->knob('streak.freeze_price_coins', 150, 0, 100000),
            'can_apply_freeze' => $gap && (int) $row->streak_freezes > 0,
            'repair' => [
                'available' => $gap && now('UTC')->lt($repairDeadline),
                'missed_day' => $gap ? $yesterday->toDateString() : null,
                'price_coins' => $this->knob('streak.repair_price_coins', 300, 0, 100000),
                'deadline' => $gap ? $repairDeadline->toIso8601String() : null,
            ],
        ];
    }
    public function buyFreeze(int $uid, string $operation): array {
        $this->enabled();
        return DB::transaction(function () use ($uid, $operation) {
            DB::table('users')->where('id', $uid)->lockForUpdate()->first();
            $row = $this->row($uid);
            $max = $this->knob('streak.max_freezes', 3, 0, 10);
            if ((int) $row->streak_freezes >= $max) Json::fail('streak_freeze_full', 409);
            $price = $this->knob('streak.freeze_price_coins', 150, 0, 100000);
            $wallet = $this->wallet->change($uid, 'streak-freeze-buy:' . $operation,
                ['coins' => -$price], ['reward' => 'streak_freeze']);
            DB::table('player_retention')->where('user_id', $uid)->update([
                'streak_freezes' => (int) $row->streak_freezes + 1, 'updated_at' => now()]);
            return ['wallet' => $wallet, 'streak' => $this->streakState($uid)];
        }, 3);
    }
    /** Spend one freeze to cover yesterday, the only coverable gap. */
    public function applyFreeze(int $uid): array {
        $this->enabled();
        return DB::transaction(function () use ($uid) {
            DB::table('users')->where('id', $uid)->lockForUpdate()->first();
            $state = $this->streakState($uid);
            if (!$state['can_apply_freeze']) Json::fail('streak_freeze_not_applicable', 409);
            $inserted = DB::table('streak_days')->insertOrIgnore([
                'user_id' => $uid, 'day' => $state['repair']['missed_day'],
                'source' => 'freeze', 'created_at' => now()]);
            if ($inserted) {
                DB::table('player_retention')->where('user_id', $uid)->update([
                    'streak_freezes' => $state['freezes'] - 1, 'updated_at' => now()]);
            }
            return ['streak' => $this->streakState($uid)];
        }, 3);
    }
    /** Pay coins to fill yesterday after the fact, inside the window. */
    public function repairStreak(int $uid, string $operation): array {
        $this->enabled();
        return DB::transaction(function () use ($uid, $operation) {
            DB::table('users')->where('id', $uid)->lockForUpdate()->first();
            $state = $this->streakState($uid);
            if (!$state['repair']['available']) Json::fail('streak_repair_not_available', 409);
            $price = $state['repair']['price_coins'];
            $wallet = $this->wallet->change($uid,
                'streak-repair:' . $state['repair']['missed_day'] . ':' . $operation,
                ['coins' => -$price], ['reward' => 'streak_repair']);
            DB::table('streak_days')->insertOrIgnore([
                'user_id' => $uid, 'day' => $state['repair']['missed_day'],
                'source' => 'repair', 'created_at' => now()]);
            return ['wallet' => $wallet, 'streak' => $this->streakState($uid)];
        }, 3);
    }

    // ---- Weekly league -----------------------------------------------------
    /**
     * Best verified score per level inside [from, to), per user — the
     * same points source as Game::leaderboard, so league, friends
     * leaderboard and club goal can never disagree.
     */
    public function weeklyPoints(array $uids, CarbonImmutable $from, CarbonImmutable $to): array {
        if (!$uids) return [];
        $best = [];
        $rows = DB::table('attempts')->whereIn('user_id', $uids)
            ->where('state', 'completed')->where('rank_verified', true)
            ->where('completed_at', '>=', $from)->where('completed_at', '<', $to)
            ->get(['user_id', 'level_id', 'score', 'rating']);
        foreach ($rows as $r) {
            $key = $r->user_id . '|' . $r->level_id;
            if (!isset($best[$key]) || $r->score > $best[$key]->score) $best[$key] = $r;
        }
        $points = [];
        foreach ($best as $r) {
            $points[(int) $r->user_id]['points'] =
                ($points[(int) $r->user_id]['points'] ?? 0) + (int) $r->score;
            $points[(int) $r->user_id]['stars'] =
                ($points[(int) $r->user_id]['stars'] ?? 0) + (int) $r->rating;
        }
        return $points;
    }
    private function tiers(): array {
        $tiers = data_get($this->cfg(), 'league.tiers', []);
        return is_array($tiers) && $tiers ? array_values($tiers)
            : [['id' => 'bronze', 'name_ar' => 'الدوري البرونزي', 'name_en' => 'Bronze League']];
    }
    /**
     * Lazy settlement: on the first league read of a new week, rank the
     * player inside last week's tier cohort, move tier, pay any reward
     * once (wallet reference per week). Cohort membership is read at
     * settlement time — an approximation documented in docs/33.
     */
    private function settleLeague(int $uid): void {
        $week = $this->weekStart();
        $row = $this->row($uid);
        if ($row->last_league_week === $week->toDateString()) return;
        DB::transaction(function () use ($uid, $week) {
            DB::table('users')->where('id', $uid)->lockForUpdate()->first();
            $row = $this->row($uid);
            if ($row->last_league_week === $week->toDateString()) return;
            $tier = min((int) $row->league_tier, count($this->tiers()) - 1);
            if ($row->last_league_week) {
                $prevFrom = $week->subWeek(); $prevTo = $week;
                $cohort = DB::table('player_retention')
                    ->where('league_tier', $tier)->pluck('user_id')
                    ->map(fn ($i) => (int) $i)->all();
                if (!in_array($uid, $cohort, true)) $cohort[] = $uid;
                $points = $this->weeklyPoints($cohort, $prevFrom, $prevTo);
                $mine = $points[$uid]['points'] ?? 0;
                if ($mine > 0) {
                    $rank = 1;
                    foreach ($points as $other => $p) {
                        if ($other !== $uid && $p['points'] > $mine) $rank++;
                    }
                    $size = max(count($points), 1);
                    $promo = $this->knob('league.promotion_count', 5, 0, 30);
                    $demo = $this->knob('league.demotion_count', 5, 0, 30);
                    if ($rank <= $promo) {
                        $tier = min($tier + 1, count($this->tiers()) - 1);
                        $reward = $rank === 1
                            ? $this->knob('league.top_reward_coins', 500, 0, 100000)
                            : $this->knob('league.promotion_reward_coins', 200, 0, 100000);
                        if ($reward > 0) $this->wallet->change($uid,
                            'league:' . $prevFrom->toDateString() . ':reward',
                            ['coins' => $reward],
                            ['reward' => 'league', 'rank' => $rank]);
                    } elseif ($size > $promo && $rank > $size - $demo) {
                        $tier = max($tier - 1, 0);
                    }
                }
            }
            DB::table('player_retention')->where('user_id', $uid)->update([
                'league_tier' => $tier,
                'last_league_week' => $week->toDateString(),
                'updated_at' => now()]);
        }, 3);
    }
    public function league(int $uid): array {
        $this->settleLeague($uid);
        $row = $this->row($uid);
        $tiers = $this->tiers();
        $tier = min((int) $row->league_tier, count($tiers) - 1);
        $week = $this->weekStart();
        $cohort = DB::table('player_retention')->where('league_tier', $tier)
            ->pluck('user_id')->map(fn ($i) => (int) $i)->all();
        if (!in_array($uid, $cohort, true)) $cohort[] = $uid;
        $points = $this->weeklyPoints($cohort, $week, $week->addWeek());
        $prev = $this->weeklyPoints($cohort, $week->subWeek(), $week);
        $prevRank = [];
        $prevSorted = $prev;
        uasort($prevSorted, fn ($a, $b) => $b['points'] <=> $a['points']);
        $i = 0;
        foreach ($prevSorted as $other => $p) $prevRank[$other] = ++$i;
        $users = DB::table('users')->whereIn('id', $cohort)
            ->where('status', 'active')->get(['id', 'name', 'avatar'])->keyBy('id');
        $entries = [];
        foreach ($cohort as $other) {
            if (!isset($users[$other])) continue;
            if ($other !== $uid && !isset($points[$other])) continue;
            $entries[] = [
                'player_id' => $other,
                'name' => $users[$other]->name,
                'avatar' => $users[$other]->avatar,
                'points' => $points[$other]['points'] ?? 0,
                'stars' => $points[$other]['stars'] ?? 0,
                'previous_rank' => $prevRank[$other] ?? null,
                'is_me' => $other === $uid,
            ];
        }
        usort($entries, fn ($a, $b) => ($b['points'] <=> $a['points'])
            ?: ($b['stars'] <=> $a['stars']) ?: ($a['player_id'] <=> $b['player_id']));
        $size = $this->knob('league.group_size', 30, 1, 100);
        $entries = array_slice($entries, 0, $size);
        // The player is always present, even outside the visible group.
        if (!collect($entries)->firstWhere('is_me')) {
            $entries[] = ['player_id' => $uid, 'name' => $users[$uid]->name ?? '',
                'avatar' => $users[$uid]->avatar ?? null,
                'points' => $points[$uid]['points'] ?? 0,
                'stars' => $points[$uid]['stars'] ?? 0,
                'previous_rank' => $prevRank[$uid] ?? null, 'is_me' => true];
        }
        foreach ($entries as $i => &$e) $e['rank'] = $i + 1;
        unset($e);
        return [
            'league' => $tiers[$tier] + ['tier' => $tier],
            'week_starts_at' => $week->toIso8601String(),
            'week_ends_at' => $week->addWeek()->toIso8601String(),
            'promotion_count' => $this->knob('league.promotion_count', 5, 0, 30),
            'demotion_count' => $this->knob('league.demotion_count', 5, 0, 30),
            'entries' => $entries,
            'me' => collect($entries)->firstWhere('is_me'),
        ];
    }

    // ---- Season pass -------------------------------------------------------
    private function seasonWindow(): array {
        $epoch = CarbonImmutable::parse(
            (string) data_get($this->cfg(), 'season.epoch', '2026-01-05'), 'UTC')->startOfDay();
        $length = $this->knob('season.length_days', 28, 7, 90);
        $now = now('UTC')->toImmutable();
        $index = max(0, intdiv((int) floor($epoch->diffInDays($now, false)), $length));
        $starts = $epoch->addDays($index * $length);
        return ['id' => 'season_' . ($index + 1), 'index' => $index,
                'starts_at' => $starts, 'ends_at' => $starts->addDays($length)];
    }
    private function seasonXp(int $uid, array $season): int {
        $row = DB::table('attempts')->where('user_id', $uid)
            ->where('state', 'completed')
            ->where('completed_at', '>=', $season['starts_at'])
            ->where('completed_at', '<', $season['ends_at'])
            ->selectRaw('COALESCE(SUM(score),0) as score, COALESCE(SUM(rating),0) as stars')
            ->first();
        return intdiv((int) $row->score, 10) + (int) $row->stars * 10;
    }
    public function seasonPass(int $uid): array {
        $season = $this->seasonWindow();
        $xp = $this->seasonXp($uid, $season);
        $row = $this->row($uid);
        $premium = $row->season_premium === $season['id'];
        $claimed = DB::table('season_claims')->where('user_id', $uid)
            ->where('season', $season['id'])->get()
            ->map(fn ($c) => $c->tier . ':' . $c->track)->all();
        $tiers = [];
        foreach ((array) data_get($this->cfg(), 'season.tiers', []) as $i => $t) {
            $tier = $i + 1;
            $unlocked = $xp >= (int) ($t['xp'] ?? PHP_INT_MAX);
            $tiers[] = [
                'tier' => $tier,
                'xp_required' => (int) ($t['xp'] ?? 0),
                'unlocked' => $unlocked,
                'free' => ['reward' => $t['free'] ?? [],
                    'claimed' => in_array($tier . ':free', $claimed, true),
                    'claimable' => $unlocked && !in_array($tier . ':free', $claimed, true)],
                'premium' => ['reward' => $t['premium'] ?? [],
                    'claimed' => in_array($tier . ':premium', $claimed, true),
                    'claimable' => $unlocked && $premium
                        && !in_array($tier . ':premium', $claimed, true)],
            ];
        }
        return [
            'season' => $season['id'],
            'starts_at' => $season['starts_at']->toIso8601String(),
            'ends_at' => $season['ends_at']->toIso8601String(),
            'xp' => $xp,
            'premium_owned' => $premium,
            'premium_price_coins' => $this->knob('season.premium_price_coins', 2000, 0, 1000000),
            'tiers' => $tiers,
        ];
    }
    public function claimSeasonTier(int $uid, int $tier, string $track): array {
        $this->enabled();
        return DB::transaction(function () use ($uid, $tier, $track) {
            DB::table('users')->where('id', $uid)->lockForUpdate()->first();
            $state = $this->seasonPass($uid);
            $row = collect($state['tiers'])->firstWhere('tier', $tier);
            if (!$row) Json::fail('season_tier_not_found', 404);
            if (!$row['unlocked']) Json::fail('season_tier_locked', 409);
            if ($track === 'premium' && !$state['premium_owned'])
                Json::fail('season_premium_required', 409);
            if ($row[$track]['claimed']) Json::fail('season_tier_claimed', 409);
            $reward = array_filter((array) $row[$track]['reward'],
                fn ($v) => is_int($v) && $v > 0);
            DB::table('season_claims')->insert([
                'user_id' => $uid, 'season' => $state['season'], 'tier' => $tier,
                'track' => $track, 'created_at' => now()]);
            $wallet = $reward ? $this->wallet->change($uid,
                'season:' . $state['season'] . ':' . $tier . ':' . $track,
                $reward, ['reward' => 'season_pass']) : $this->wallet->balance($uid);
            return ['granted' => $reward, 'wallet' => $wallet,
                    'season_pass' => $this->seasonPass($uid)];
        }, 3);
    }
    public function buySeasonPremium(int $uid): array {
        $this->enabled();
        return DB::transaction(function () use ($uid) {
            DB::table('users')->where('id', $uid)->lockForUpdate()->first();
            $state = $this->seasonPass($uid);
            if ($state['premium_owned']) Json::fail('season_premium_owned', 409);
            // Reference is per season: a retry can never charge twice.
            $wallet = $this->wallet->change($uid,
                'season:premium:' . $state['season'],
                ['coins' => -$state['premium_price_coins']],
                ['reward' => 'season_premium']);
            DB::table('player_retention')->where('user_id', $uid)->update([
                'season_premium' => $state['season'], 'updated_at' => now()]);
            return ['wallet' => $wallet, 'season_pass' => $this->seasonPass($uid)];
        }, 3);
    }

    // ---- Events calendar ---------------------------------------------------
    /**
     * Only events backed by a real system are listed: the running
     * season, the league week and the daily challenge. No schedule is
     * advertised that the server does not actually run.
     */
    public function events(): array {
        $now = now('UTC')->toImmutable();
        $season = $this->seasonWindow();
        $week = $this->weekStart();
        $events = [
            ['id' => $season['id'], 'kind' => 'season',
             'title_ar' => 'موسم جديد', 'title_en' => 'Season Pass',
             'subtitle_ar' => 'اجمع نقاط الخبرة وافتح مستويات الموسم',
             'reward_label_ar' => 'مكافآت حتى ١٠٠٠ عملة',
             'starts_at' => $season['starts_at'], 'ends_at' => $season['ends_at']],
            ['id' => 'league_' . $week->toDateString(), 'kind' => 'limited',
             'title_ar' => 'أسبوع الدوري', 'title_en' => 'League Week',
             'subtitle_ar' => 'اصعد في دوريك قبل نهاية الأسبوع',
             'reward_label_ar' => 'مكافأة صعود من الخادم',
             'starts_at' => $week, 'ends_at' => $week->addWeek()],
            ['id' => 'daily_' . $now->toDateString(), 'kind' => 'daily',
             'title_ar' => 'تحدي اليوم', 'title_en' => 'Daily Challenge',
             'subtitle_ar' => 'لغز واحد كل يوم مع سلسلة أيام متتالية',
             'reward_label_ar' => 'مكافأة حسب التقييم والسلسلة',
             'starts_at' => $now->startOfDay(), 'ends_at' => $now->startOfDay()->addDay()],
            ['id' => 'league_' . $week->addWeek()->toDateString(), 'kind' => 'limited',
             'title_ar' => 'أسبوع الدوري القادم', 'title_en' => 'Next League Week',
             'subtitle_ar' => 'يبدأ الاثنين القادم',
             'reward_label_ar' => 'مكافأة صعود من الخادم',
             'starts_at' => $week->addWeek(), 'ends_at' => $week->addWeeks(2)],
        ];
        foreach ($events as &$e) {
            $e['live'] = $now->gte($e['starts_at']) && $now->lt($e['ends_at']);
            $e['starts_at'] = $e['starts_at']->toIso8601String();
            $e['ends_at'] = $e['ends_at']->toIso8601String();
        }
        unset($e);
        return ['server_time' => $now->toIso8601String(), 'events' => $events];
    }

    /** Whole retention block for home/profile in one read. */
    public function state(int $uid): array {
        $league = $this->league($uid);
        return [
            'enabled' => (bool) ($this->cfg()['enabled'] ?? true),
            'streak' => $this->streakState($uid),
            // Comeback arming/claim stays owned by Monetization
            // (POST monetization/comeback/claim); surfaced read-only here.
            'comeback' => $this->monetization->comebackState($uid),
            'league' => ['league' => $league['league'], 'me' => $league['me'],
                         'week_ends_at' => $league['week_ends_at']],
            'season_pass' => $this->seasonPass($uid),
        ];
    }
}
