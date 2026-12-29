<?php
namespace App\Services;
use App\Support\Json;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\DB;

/**
 * Daily challenge: one server-selected published puzzle per UTC day,
 * the same for every player, played as a single timed attempt through
 * the existing attempts system.
 *
 * Server-authoritative throughout, mirroring Wheel/Rewards::daily:
 *  - Selection is deterministic from the UTC date seed over the eligible
 *    published catalog (published level + published world + published
 *    active revision with a playable payload), avoiding levels used in
 *    the previous `avoid_repeat_days` while alternatives exist. The pick
 *    is pinned in `daily_challenges` on first use that day, so publishing
 *    or unpublishing content mid-day never swaps today's puzzle.
 *  - One entry per player per day (`daily_challenge_entries` unique
 *    user+date) linked to a normal attempt started with the pinned
 *    revision, so a locked stage can be today's puzzle without unlocking
 *    the campaign. Game::finish routes daily attempts here instead of
 *    progress/first-repeat coins/badges, and assistance/ads/extra-time
 *    are disabled for the attempt (see Game), keeping the leaderboard a
 *    pure timed run on identical content.
 *  - Rewards are rating tiers plus a consecutive-day streak bonus from
 *    config/daily_challenge.php, credited exactly once: claims unique
 *    (user,type,reference) with reference = UTC date, wallet ledger
 *    reference `daily_challenge:<date>`.
 *  - The streak counts consecutive UTC days with a completed entry. The
 *    wheel streak is reported alongside (read-only) but deliberately not
 *    merged: feeding daily completions into the wheel tier economy would
 *    silently reprice wheel prizes.
 */
final class DailyChallenge {
    public const CLAIM_TYPE = 'daily_challenge';

    public function __construct(private Wallet $wallet, private Game $game) {}

    public function enabled(): bool {
        return (bool) config('daily_challenge.enabled', true);
    }
    public function today(): string { return now('UTC')->toDateString(); }

    /** Sanitized rating tiers; fails closed on a broken table. */
    public function tiers(): array {
        $tiers = [];
        foreach ((array) config('daily_challenge.reward_tiers', []) as $rating => $tier) {
            $rating = (int) $rating;
            $coins = (int) ($tier['coins'] ?? 0);
            $hints = (int) ($tier['hints'] ?? 0);
            if ($rating < 1 || $rating > 3 || $coins < 0 || $hints < 0
                || ($coins === 0 && $hints === 0)) continue;
            $tiers[$rating] = ['rating' => $rating, 'coins' => $coins, 'hints' => $hints];
        }
        ksort($tiers);
        if (!isset($tiers[1], $tiers[2], $tiers[3]))
            Json::fail('daily_challenge_not_configured', 503);
        return array_values($tiers);
    }

    /** Reward for a rating on streak day N (1 = first consecutive day). */
    public function rewardFor(int $rating, int $streakDay): array {
        $tier = null;
        foreach ($this->tiers() as $candidate)
            if ($candidate['rating'] === $rating) $tier = $candidate;
        if (!$tier) Json::fail('daily_challenge_not_configured', 503);
        $perDay = max(0, (int) config('daily_challenge.streak_bonus_coins_per_day', 0));
        $cap = max(0, (int) config('daily_challenge.streak_bonus_cap_coins', 0));
        $bonus = min($cap, $perDay * max(0, $streakDay - 1));
        return ['rating' => $rating, 'coins' => $tier['coins'] + $bonus,
                'hints' => $tier['hints'], 'streak_day' => max(1, $streakDay),
                'streak_bonus_coins' => $bonus];
    }

    /** Deterministic UTC-date seed pick; pure, unit-testable. */
    public static function pickIndex(string $dateUtc, int $count): int {
        if ($count <= 0) Json::fail('daily_challenge_unavailable', 503);
        $seed = hash('sha256', 'puzzlequest-daily-challenge:'.$dateUtc);
        return (int) (hexdec(substr($seed, 0, 8)) % $count);
    }

    /**
     * Eligible published levels with their active published revision,
     * ordered by level id so the seed pick is stable for a given catalog.
     * Mirrors the catalog's playability checks; never invents content.
     */
    public function eligibleLevels(): array {
        $levels = DB::table('levels')
            ->join('worlds', 'worlds.id', '=', 'levels.world_id')
            ->where('levels.published', true)->where('worlds.published', true)
            ->whereNotNull('levels.active_revision_id')
            ->orderBy('levels.id')
            ->get(['levels.id', 'levels.world_id', 'levels.display_code',
                   'levels.title', 'levels.active_revision_id']);
        if ($levels->isEmpty()) return [];
        $revisions = DB::table('content_revisions')
            ->whereIn('id', $levels->pluck('active_revision_id')->unique()->values())
            ->where('state', 'published')->get()->keyBy('id');
        $eligible = [];
        foreach ($levels as $level) {
            $revision = $revisions->get($level->active_revision_id);
            if (!$revision || $revision->level_id !== $level->id) continue;
            $payload = Json::read($revision->payload);
            if (empty($payload['piece_count'])
                || !isset($payload['three_star_seconds'], $payload['two_star_seconds'])
                || !is_array($payload['hashes'] ?? null) || !$payload['hashes']
                || !is_array($payload['manifest']['pieces'] ?? null)
                || count($payload['manifest']['pieces']) !== (int) $payload['piece_count'])
                continue;
            $eligible[] = ['level' => $level, 'revision' => $revision, 'payload' => $payload];
        }
        return $eligible;
    }

    /**
     * Today's (or a past day's) pinned challenge row. With $create the
     * deterministic pick is pinned race-safely (insertOrIgnore on the
     * date primary key); returns null when no eligible level exists.
     */
    public function challengeFor(string $dateUtc, bool $create = false): ?object {
        $row = DB::table('daily_challenges')->where('date_utc', $dateUtc)->first();
        if ($row || !$create) return $row;
        $eligible = $this->eligibleLevels();
        if (!$eligible) return null;
        $avoidDays = max(0, (int) config('daily_challenge.avoid_repeat_days', 0));
        if ($avoidDays > 0 && count($eligible) > 1) {
            $since = CarbonImmutable::parse($dateUtc, 'UTC')->subDays($avoidDays)->toDateString();
            $recent = DB::table('daily_challenges')
                ->where('date_utc', '>=', $since)->where('date_utc', '<', $dateUtc)
                ->pluck('level_id')->flip();
            $fresh = array_values(array_filter($eligible,
                fn($e) => !$recent->has($e['level']->id)));
            if ($fresh) $eligible = $fresh;
        }
        $pick = $eligible[self::pickIndex($dateUtc, count($eligible))];
        DB::table('daily_challenges')->insertOrIgnore([
            'date_utc' => $dateUtc, 'level_id' => $pick['level']->id,
            'revision_id' => $pick['revision']->id, 'created_at' => now('UTC'),
        ]);
        return DB::table('daily_challenges')->where('date_utc', $dateUtc)->first();
    }

    private function levelSummary(object $challenge): ?array {
        $level = DB::table('levels')->where('id', $challenge->level_id)->first();
        $revision = DB::table('content_revisions')->where('id', $challenge->revision_id)
            ->where('level_id', $challenge->level_id)->first();
        if (!$level || !$revision) return null;
        $payload = Json::read($revision->payload);
        $pieces = (int) ($payload['piece_count'] ?? 0);
        return ['id' => $level->id, 'world_id' => $level->world_id,
                'display_code' => $level->display_code,
                'title' => Json::read($level->title),
                'revision' => $revision->revision, 'revision_id' => $revision->id,
                'piece_count' => $pieces,
                'time_limit_seconds' => Game::standardTimeLimit($pieces)];
    }

    /** Pinned level_spec in the same shape the arena start returns. */
    private function levelSpec(object $challenge): array {
        $level = DB::table('levels')->where('id', $challenge->level_id)->first();
        $revision = DB::table('content_revisions')->where('id', $challenge->revision_id)
            ->where('level_id', $challenge->level_id)->where('state', 'published')->first();
        if (!$level || !$revision) Json::fail('daily_challenge_unavailable', 503);
        $payload = Json::read($revision->payload);
        $files = [];
        foreach ((array) ($payload['hashes'] ?? []) as $file => $hash)
            $files[$file] = ['url' => secure_url('api/v1/content/'.$level->id.'/'.$revision->revision.'/'.$file),
                             'sha256' => $hash];
        return ['id' => $level->id, 'display_code' => $level->display_code,
                'world_id' => $level->world_id, 'title' => Json::read($level->title),
                'revision' => $revision->revision, 'revision_id' => $revision->id,
                'piece_count' => $payload['piece_count'],
                'three_star_seconds' => $payload['three_star_seconds'],
                'two_star_seconds' => $payload['two_star_seconds'],
                'assets' => $files, 'manifest' => $payload['manifest'],
                'unlocked' => true];
    }

    private function entry(int $uid, string $dateUtc): ?object {
        return DB::table('daily_challenge_entries')
            ->where('user_id', $uid)->where('date_utc', $dateUtc)->first();
    }

    /**
     * Entry state reconciled with its attempt. A playing/paused attempt
     * past its (extension-free) limit is a timed-out entry: finalized
     * lazily and idempotently here so state/leaderboard reads agree.
     */
    private function entryState(object $entry): string {
        if ($entry->state === 'completed' || $entry->state === 'timed_out')
            return $entry->state;
        $attempt = DB::table('attempts')->where('id', $entry->attempt_id)->first();
        if (!$attempt) return $entry->state;
        if ($attempt->state === 'completed') return 'completed';
        $snapshot = Json::read($attempt->snapshot);
        $limitMs = Game::standardTimeLimit((int) ($snapshot['piece_count'] ?? 0)) * 1000;
        if ($this->game->elapsed($attempt) >= $limitMs) {
            DB::table('daily_challenge_entries')->where('id', $entry->id)
                ->where('state', 'playing')->update([
                    'state' => 'timed_out', 'elapsed_ms' => $limitMs,
                    'updated_at' => now('UTC')]);
            return 'timed_out';
        }
        return $attempt->state === 'paused' ? 'paused' : 'playing';
    }

    /** Consecutive completed UTC days ending on $endDate (0 if not completed). */
    public function streakEndingOn(int $uid, string $endDate): int {
        $dates = DB::table('daily_challenge_entries')->where('user_id', $uid)
            ->where('state', 'completed')->pluck('date_utc')
            ->map(fn($d) => substr((string) $d, 0, 10))->flip();
        $cursor = CarbonImmutable::parse($endDate, 'UTC');
        $streak = 0;
        while ($dates->has($cursor->toDateString())) {
            $streak++;
            $cursor = $cursor->subDay();
        }
        return $streak;
    }

    /** [current streak (alive via today/yesterday), streak day if completed today]. */
    public function streak(int $uid, ?string $today = null): array {
        $today ??= $this->today();
        $doneToday = $this->streakEndingOn($uid, $today);
        if ($doneToday > 0) return [$doneToday, $doneToday];
        $yesterday = CarbonImmutable::parse($today, 'UTC')->subDay()->toDateString();
        $alive = $this->streakEndingOn($uid, $yesterday);
        return [$alive, $alive + 1];
    }

    /** Read-only wheel streak for display; never merged into wheel tiers. */
    private function wheelStreakDays(int $uid): int {
        $dates = [];
        foreach (DB::table('claims')->where('user_id', $uid)
                     ->where('type', Wheel::CLAIM_TYPE)
                     ->where('reference', 'like', 'free:%')
                     ->pluck('reference') as $reference)
            $dates[substr($reference, 5)] = true;
        return app(Wheel::class)->streak($dates, $this->today())[0];
    }

    private function entryPayload(int $uid, ?object $entry): ?array {
        if (!$entry) return null;
        $state = $this->entryState($entry);
        $fresh = $this->entry($uid, substr((string) $entry->date_utc, 0, 10)) ?? $entry;
        $payload = ['date_utc' => substr((string) $fresh->date_utc, 0, 10),
                    'state' => $state, 'attempt_id' => $fresh->attempt_id,
                    'score' => (int) $fresh->score, 'rating' => (int) $fresh->rating,
                    'elapsed_ms' => (int) $fresh->elapsed_ms,
                    'completed_at' => $fresh->completed_at,
                    'claimed' => $fresh->claimed_at !== null,
                    'claimable' => $state === 'completed' && $fresh->claimed_at === null];
        if ($state === 'completed')
            $payload['reward'] = $this->rewardFor((int) $fresh->rating,
                $this->streakEndingOn($uid, $payload['date_utc']));
        return $payload;
    }

    public function state(int $uid): array {
        $today = $this->today();
        $challenge = $this->enabled() ? $this->challengeFor($today, true) : null;
        [$streak, $nextStreakDay] = $this->streak($uid, $today);
        $pendingClaims = DB::table('daily_challenge_entries')->where('user_id', $uid)
            ->where('state', 'completed')->whereNull('claimed_at')
            ->orderBy('date_utc')->pluck('date_utc')
            ->map(fn($d) => substr((string) $d, 0, 10))->all();
        return [
            'enabled' => $this->enabled(),
            'available' => $challenge !== null,
            'date_utc' => $today,
            'level' => $challenge ? $this->levelSummary($challenge) : null,
            'entry' => $this->entryPayload($uid, $this->entry($uid, $today)),
            'streak_days' => $streak,
            'next_streak_day' => $nextStreakDay,
            'wheel_streak_days' => $this->wheelStreakDays($uid),
            'reward_tiers' => $this->tiers(),
            'streak_bonus' => [
                'coins_per_day' => max(0, (int) config('daily_challenge.streak_bonus_coins_per_day', 0)),
                'cap_coins' => max(0, (int) config('daily_challenge.streak_bonus_cap_coins', 0)),
            ],
            'pending_claim_dates' => $pendingClaims,
            'next_reset_at' => now('UTC')->addDay()->startOfDay()->toIso8601String(),
            'wallet' => $this->wallet->balance($uid),
        ];
    }

    /**
     * Start or resume today's single attempt. Resuming a finished entry
     * returns its result with playable=false instead of minting a retry;
     * the daily screen shows the result/claim/leaderboard from state.
     */
    public function start(object $user): array {
        if (!$this->enabled()) Json::fail('daily_challenge_disabled', 409);
        return DB::transaction(function () use ($user) {
            DB::table('users')->where('id', $user->id)->lockForUpdate()->first();
            $today = $this->today();
            $challenge = $this->challengeFor($today, true);
            if (!$challenge) Json::fail('daily_challenge_unavailable', 503);
            $entry = $this->entry($user->id, $today);
            if (!$entry) {
                $attempt = $this->game->start($user, $challenge->level_id, false,
                    $challenge->revision_id);
                DB::table('daily_challenge_entries')->insert([
                    'date_utc' => $today, 'user_id' => $user->id,
                    'attempt_id' => $attempt['id'], 'state' => 'playing',
                    'created_at' => now('UTC'), 'updated_at' => now('UTC'),
                ]);
                $entry = $this->entry($user->id, $today);
            }
            $state = $this->entryState($entry);
            return array_merge($this->game->view($user->id, $entry->attempt_id), [
                'daily_challenge' => true, 'date_utc' => $today,
                'entry_state' => $state,
                'playable' => in_array($state, ['playing', 'paused'], true),
                'level_spec' => $this->levelSpec($challenge),
            ]);
        }, 3);
    }

    /** Game::finish hook: record the result; no progress/wallet side effects. */
    public function completedAttempt(string $attemptId, int $score, int $elapsedMs, int $rating): void {
        DB::table('daily_challenge_entries')->where('attempt_id', $attemptId)
            ->where('state', '!=', 'completed')->update([
                'state' => 'completed', 'score' => $score, 'rating' => $rating,
                'elapsed_ms' => $elapsedMs, 'completed_at' => now('UTC'),
                'updated_at' => now('UTC')]);
    }

    /**
     * Game hooks call this on ordinary attempt paths, so it must stay
     * safe if new code lands before the migration during a cPanel
     * update: a missing table simply means "not a daily attempt".
     */
    public static function tableExists(): bool {
        static $exists = null;
        return $exists ??= \Illuminate\Support\Facades\Schema::hasTable('daily_challenge_entries');
    }
    public static function isDailyAttempt(string $attemptId): bool {
        return self::tableExists() && DB::table('daily_challenge_entries')
            ->where('attempt_id', $attemptId)->exists();
    }

    /** Claim a completed day's reward exactly once (default: today). */
    public function claim(int $uid, ?string $dateUtc = null): array {
        if (!$this->enabled()) Json::fail('daily_challenge_disabled', 409);
        $dateUtc ??= $this->today();
        if (!preg_match('/^\d{4}-\d{2}-\d{2}$/D', $dateUtc) || $dateUtc > $this->today())
            Json::fail('daily_challenge_invalid_date');
        return DB::transaction(function () use ($uid, $dateUtc) {
            DB::table('users')->where('id', $uid)->lockForUpdate()->first();
            $existing = DB::table('claims')->where('user_id', $uid)
                ->where('type', self::CLAIM_TYPE)->where('reference', $dateUtc)->first();
            if ($existing) {
                return ['duplicate' => true, 'date_utc' => $dateUtc,
                        'reward' => Json::read($existing->payload)['reward'] ?? null,
                        'wallet' => $this->wallet->balance($uid),
                        'state' => $this->state($uid)];
            }
            $entry = $this->entry($uid, $dateUtc);
            if (!$entry || $this->entryState($entry) !== 'completed')
                Json::fail('daily_challenge_not_completed', 409);
            $reward = $this->rewardFor((int) $entry->rating,
                $this->streakEndingOn($uid, $dateUtc));
            $payload = ['date_utc' => $dateUtc, 'attempt_id' => $entry->attempt_id,
                        'score' => (int) $entry->score, 'reward' => $reward];
            $delta = array_filter(['coins' => $reward['coins'], 'hints' => $reward['hints']],
                fn($amount) => $amount > 0);
            $wallet = $this->wallet->change($uid, 'daily_challenge:'.$dateUtc, $delta, $payload);
            DB::table('claims')->insert([
                'user_id' => $uid, 'type' => self::CLAIM_TYPE,
                'reference' => $dateUtc, 'payload' => Json::encode($payload),
                'created_at' => now('UTC'),
            ]);
            DB::table('daily_challenge_entries')->where('id', $entry->id)
                ->update(['claimed_at' => now('UTC'), 'updated_at' => now('UTC')]);
            DB::table('audits')->insert([
                'admin_id' => null, 'action' => 'daily_challenge_claim',
                'subject' => 'user:'.$uid,
                'metadata' => Json::encode($payload),
                'created_at' => now('UTC'),
            ]);
            Rewards::invalidateMissionProjection($uid);
            return ['duplicate' => false, 'date_utc' => $dateUtc, 'reward' => $reward,
                    'wallet' => $wallet, 'state' => $this->state($uid)];
        }, 3);
    }

    /**
     * Daily leaderboard: score desc, elapsed asc, completion time asc.
     * Global scope mirrors the weekly board's public-player criteria;
     * friends scope is self + accepted friendships (blocks excluded).
     */
    public function leaderboard(int $uid, string $scope = 'global', ?string $dateUtc = null): array {
        if (!in_array($scope, ['global', 'friends'], true))
            Json::fail('daily_challenge_invalid_scope');
        $dateUtc ??= $this->today();
        if (!preg_match('/^\d{4}-\d{2}-\d{2}$/D', $dateUtc) || $dateUtc > $this->today())
            Json::fail('daily_challenge_invalid_date');
        $entries = DB::table('daily_challenge_entries')
            ->where('date_utc', $dateUtc)->where('state', 'completed')->get();
        if ($scope === 'friends') {
            $friendIds = DB::table('friendships')
                ->where('user_low', $uid)->pluck('user_high')
                ->merge(DB::table('friendships')->where('user_high', $uid)->pluck('user_low'));
            $blocked = DB::table('friend_blocks')
                ->where('blocker_id', $uid)->pluck('blocked_id')
                ->merge(DB::table('friend_blocks')->where('blocked_id', $uid)->pluck('blocker_id'))
                ->flip();
            $allowed = $friendIds->reject(fn($id) => $blocked->has($id))
                ->push($uid)->unique()->flip();
            $entries = $entries->filter(fn($e) => $allowed->has($e->user_id));
            $users = DB::table('users')->whereIn('id', $entries->pluck('user_id'))
                ->where('status', 'active')->get(['id', 'name', 'avatar'])->keyBy('id');
        } else {
            $users = DB::table('users')->where('is_guest', false)
                ->whereNotNull('email_verified_at')->where('visibility', 'public')
                ->where('status', 'active')->get(['id', 'name', 'avatar'])->keyBy('id');
            $entries = $entries->filter(fn($e) => $users->has($e->user_id));
        }
        $rows = $entries->map(function ($e) use ($users) {
            $u = $users->get($e->user_id);
            return ['player_id' => (int) $e->user_id, 'name' => $u->name,
                    'avatar' => $u->avatar, 'score' => (int) $e->score,
                    'rating' => (int) $e->rating, 'elapsed_ms' => (int) $e->elapsed_ms,
                    'completed_at' => $e->completed_at];
        })->values()->all();
        usort($rows, fn($a, $b) => ($b['score'] <=> $a['score'])
            ?: ($a['elapsed_ms'] <=> $b['elapsed_ms'])
            ?: strcmp((string) $a['completed_at'], (string) $b['completed_at'])
            ?: ($a['player_id'] <=> $b['player_id']));
        foreach ($rows as $i => &$row) $row['rank'] = $i + 1;
        unset($row);
        $limit = max(1, (int) config('daily_challenge.leaderboard_limit', 100));
        $challenge = $this->challengeFor($dateUtc);
        return ['scope' => $scope, 'date_utc' => $dateUtc,
                'level' => $challenge ? $this->levelSummary($challenge) : null,
                'rows' => array_slice($rows, 0, $limit),
                'me' => collect($rows)->firstWhere('player_id', $uid),
                'total_players' => count($rows)];
    }
}
