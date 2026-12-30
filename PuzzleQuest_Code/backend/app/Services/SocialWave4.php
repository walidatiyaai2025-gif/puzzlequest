<?php
namespace App\Services;

use App\Support\Json;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Illuminate\Support\Str;

/**
 * Wave 4 social: friends weekly leaderboard, daily friend gifts, async
 * friend-challenge rewards, club lite with a weekly goal, and a
 * server-composed share result card.
 *
 * Server-authoritative throughout: the app never sends an amount, a score,
 * a rank or a prize. Every credit goes through Wallet with an idempotent
 * reference and is anchored by a unique row (gift pair/day, challenge
 * reward participant, club claim user/week), so retries, double taps and
 * the `operation` middleware can never double-credit. Amounts and caps
 * live in config/social.php. All day/week boundaries are UTC.
 */
final class SocialWave4 {
    public function __construct(
        private Identity $identity,
        private Wallet $wallet,
        private Notifications $notifications,
    ) {}

    private function cfg(string $key): mixed { return config('social.'.$key); }

    private function enabled(): void {
        if ($this->cfg('enabled') !== true) Json::fail('social_disabled', 503);
        if (!Schema::hasTable('friend_gifts')) Json::fail('social_unavailable', 503);
    }

    /** Same gate as FriendsArena: verified, non-guest, active account. */
    private function requirePlayer(object $u): int {
        $this->identity->eligible($u);
        if ($u->is_guest || !$u->email_verified_at || $u->status !== 'active')
            Json::fail('friends_requires_verified_account', 403);
        return (int) $u->id;
    }

    private function blocked(int $a, int $b): bool {
        return DB::table('friend_blocks')->where(function ($q) use ($a, $b) {
            $q->where('blocker_id', $a)->where('blocked_id', $b);
        })->orWhere(function ($q) use ($a, $b) {
            $q->where('blocker_id', $b)->where('blocked_id', $a);
        })->exists();
    }

    private function isFriend(int $a, int $b): bool {
        [$low, $high] = [min($a, $b), max($a, $b)];
        return $a !== $b && !$this->blocked($a, $b) && DB::table('friendships')
            ->where('user_low', $low)->where('user_high', $high)->exists();
    }

    /** Friend ids (blocked pairs excluded), capped like FriendsArena. */
    private function friendIds(int $uid): array {
        $rows = DB::table('friendships')
            ->where('user_low', $uid)->orWhere('user_high', $uid)
            ->limit(150)->get();
        $ids = [];
        foreach ($rows as $r) {
            $other = (int) ($r->user_low == $uid ? $r->user_high : $r->user_low);
            if (!$this->blocked($uid, $other)) $ids[] = $other;
        }
        return $ids;
    }

    private function profile(int $uid): ?array {
        $u = DB::table('users')->where('id', $uid)
            ->first(['id', 'name', 'avatar', 'status', 'is_guest', 'email_verified_at']);
        if (!$u || $u->status !== 'active' || $u->is_guest || !$u->email_verified_at)
            return null;
        $p = DB::table('player_presence')->where('user_id', $uid)->first();
        return [
            'player_id' => $uid,
            'friend_id' => DB::table('friend_codes')->where('user_id', $uid)->value('code'),
            'name' => $u->name,
            'avatar' => $u->avatar,
            'online' => (bool) ($p && !$p->invisible && $p->last_seen_at
                && CarbonImmutable::parse($p->last_seen_at)->gte(now()->subSeconds(90))),
        ];
    }

    private function weekStart(): CarbonImmutable {
        return CarbonImmutable::now('UTC')->startOfWeek(CarbonImmutable::MONDAY);
    }

    /**
     * Best-per-stage verified score per player for a window — the same
     * rule as Game::leaderboard (challenge and daily-challenge attempts
     * excluded, replays never accumulate). $joinedAt optionally restricts
     * each player to attempts completed while a club member.
     *
     * @return array<int,array{score:int,stars:int,elapsed_ms:int,stages:int,reached_at:?string}>
     */
    private function weeklyScores(array $ids, CarbonImmutable $start, array $joinedAt = []): array {
        $out = [];
        foreach ($ids as $id)
            $out[$id] = ['score' => 0, 'stars' => 0, 'elapsed_ms' => 0,
                'stages' => 0, 'reached_at' => null];
        if (!$ids) return $out;
        $attempts = DB::table('attempts')
            ->where('state', 'completed')->where('rank_verified', true)
            ->where('completed_at', '>=', $start)
            ->where('completed_at', '<', $start->addWeek())
            ->whereIn('user_id', $ids)
            ->whereNotIn('id', DB::table('friend_challenge_runs')
                ->whereNotNull('attempt_id')->select('attempt_id'))
            ->when(Schema::hasTable('daily_challenge_entries'),
                fn ($q) => $q->whereNotIn('id',
                    DB::table('daily_challenge_entries')->select('attempt_id')))
            ->get(['user_id', 'level_id', 'score', 'rating', 'elapsed_ms', 'completed_at']);
        foreach ($attempts->groupBy('user_id') as $uid => $mine) {
            if (isset($joinedAt[$uid]))
                $mine = $mine->filter(fn ($a) => $a->completed_at >= $joinedAt[$uid]);
            $best = $mine->groupBy('level_id')->map(fn ($rows) => $rows->sort(
                fn ($a, $b) => ($b->score <=> $a->score) ?: ($b->rating <=> $a->rating)
                    ?: ($a->elapsed_ms <=> $b->elapsed_ms)
                    ?: strcmp($a->completed_at, $b->completed_at))->first());
            $out[(int) $uid] = [
                'score' => (int) $best->sum('score'),
                'stars' => (int) $best->sum('rating'),
                'elapsed_ms' => (int) $best->sum('elapsed_ms'),
                'stages' => $best->count(),
                'reached_at' => $best->max('completed_at'),
            ];
        }
        return $out;
    }

    // ---- Friends leaderboard -------------------------------------------

    /** Weekly friends board: me + friends (incl. zero-score), polished rows. */
    public function leaderboard(object $u): array {
        $this->enabled();
        $uid = $this->requirePlayer($u);
        $start = $this->weekStart();
        $ids = array_values(array_unique([$uid, ...$this->friendIds($uid)]));
        $scores = $this->weeklyScores($ids, $start);
        $rows = [];
        foreach ($ids as $id) {
            $profile = $this->profile($id);
            if (!$profile) continue;
            $rows[] = $profile + $scores[$id] + ['is_me' => $id === $uid];
        }
        usort($rows, fn ($a, $b) => ($b['score'] <=> $a['score'])
            ?: ($b['stars'] <=> $a['stars'])
            ?: (($a['score'] > 0 ? $a['elapsed_ms'] : PHP_INT_MAX)
                <=> ($b['score'] > 0 ? $b['elapsed_ms'] : PHP_INT_MAX))
            ?: strcmp($a['reached_at'] ?? '9999', $b['reached_at'] ?? '9999')
            ?: ($a['player_id'] <=> $b['player_id']));
        foreach ($rows as $i => &$row) $row['rank'] = $i + 1;
        unset($row);
        $rows = array_slice($rows, 0, (int) $this->cfg('leaderboard_limit'));
        return [
            'period' => 'weekly_friends',
            'starts_at' => $start->toIso8601String(),
            'ends_at' => $start->addWeek()->toIso8601String(),
            'rows' => $rows,
            'me' => collect($rows)->firstWhere('player_id', $uid),
            'friends_count' => count($ids) - 1,
        ];
    }

    // ---- Daily friend gifts --------------------------------------------

    public function gifts(object $u): array {
        $this->enabled();
        $uid = $this->requirePlayer($u);
        $today = now()->toDateString();
        $sent = DB::table('friend_gifts')->where('sender_id', $uid)
            ->where('gift_date', $today)->get(['recipient_id', 'kind']);
        return [
            'date' => $today,
            'amounts' => ['coins' => (int) $this->cfg('gift.coins'),
                'hints' => (int) $this->cfg('gift.hints')],
            'send_cap' => (int) $this->cfg('gift.send_cap_per_day'),
            'sent_today' => $sent->count(),
            'remaining_today' => max(0,
                (int) $this->cfg('gift.send_cap_per_day') - $sent->count()),
            'sent_to' => $sent->map(fn ($g) => [
                'player_id' => (int) $g->recipient_id, 'kind' => $g->kind])->all(),
            'received_today' => DB::table('friend_gifts')
                ->where('recipient_id', $uid)->where('gift_date', $today)->count(),
            'receive_cap' => (int) $this->cfg('gift.receive_cap_per_day'),
        ];
    }

    /**
     * Send today's gift to a friend. Server-minted fixed amount (the
     * sender's balance is untouched), non-transferable lots, one per
     * ordered pair per UTC day. Re-sending to the same friend today is an
     * idempotent success returning the original gift, never a second credit.
     */
    public function sendGift(object $u, int $recipient, string $kind): array {
        $this->enabled();
        $uid = $this->requirePlayer($u);
        if (!in_array($kind, ['coins', 'hints'], true)) Json::fail('invalid_gift_kind');
        if (!$this->isFriend($uid, $recipient)) Json::fail('friendship_required', 403);
        if (!$this->profile($recipient)) Json::fail('friend_unavailable', 404);
        $today = now()->toDateString();
        $result = DB::transaction(function () use ($uid, $recipient, $kind, $today) {
            // Lock both users (ordered) so send/receive caps and the
            // pair-per-day uniqueness cannot race.
            DB::table('users')->whereIn('id', [$uid, $recipient])
                ->orderBy('id')->lockForUpdate()->get();
            if (!$this->isFriend($uid, $recipient))
                Json::fail('friendship_required', 403);
            $existing = DB::table('friend_gifts')->where('sender_id', $uid)
                ->where('recipient_id', $recipient)->where('gift_date', $today)
                ->lockForUpdate()->first();
            if ($existing) return ['gift' => $existing, 'already_sent' => true];
            if (DB::table('friend_gifts')->where('sender_id', $uid)
                    ->where('gift_date', $today)->count()
                >= (int) $this->cfg('gift.send_cap_per_day'))
                Json::fail('gift_daily_send_cap', 429);
            if (DB::table('friend_gifts')->where('recipient_id', $recipient)
                    ->where('gift_date', $today)->count()
                >= (int) $this->cfg('gift.receive_cap_per_day'))
                Json::fail('gift_daily_receive_cap', 429);
            $coins = $kind === 'coins' ? (int) $this->cfg('gift.coins') : 0;
            $hints = $kind === 'hints' ? (int) $this->cfg('gift.hints') : 0;
            $id = (string) Str::uuid();
            DB::table('friend_gifts')->insert([
                'id' => $id, 'sender_id' => $uid, 'recipient_id' => $recipient,
                'kind' => $kind, 'coins' => $coins, 'hints' => $hints,
                'gift_date' => $today, 'created_at' => now(), 'updated_at' => now(),
            ]);
            $delta = array_filter(['coins' => $coins, 'hints' => $hints]);
            if ($delta) $this->wallet->change($recipient, 'social:gift:'.$id,
                $delta, ['sender_id' => $uid, 'kind' => $kind], false);
            $senderName = DB::table('users')->where('id', $uid)->value('name');
            $this->notifications->inbox($recipient, 'social:gift:'.$id, 'events',
                ['ar' => 'هدية من صديق', 'en' => 'A gift from a friend'],
                ['ar' => "أرسل لك {$senderName} هدية اليوم. افتح ساحة الأصدقاء.",
                 'en' => "{$senderName} sent you a gift today. Open Friends Arena."],
                ['screen' => 'friends_arena']);
            return ['gift' => DB::table('friend_gifts')->where('id', $id)->first(),
                'already_sent' => false];
        }, 3);
        $g = $result['gift'];
        return [
            'id' => $g->id, 'recipient_id' => (int) $g->recipient_id,
            'kind' => $g->kind, 'coins' => (int) $g->coins,
            'hints' => (int) $g->hints, 'date' => $today,
            'already_sent' => $result['already_sent'],
        ] + $this->gifts($u);
    }

    // ---- Async challenge reward -----------------------------------------

    /**
     * Settle the reward of a completed async same-puzzle race exactly
     * once. Called from FriendsArena::completedAttempt and lazily from
     * challenge detail (expiry wins). Live/general modes earn nothing.
     * Caps record a 0-coin row so a capped challenge can never be
     * re-settled on a later day. Returns [user_id => coins] or null.
     */
    public function settleChallengeReward(string $challengeId): ?array {
        if ($this->cfg('enabled') !== true
            || !Schema::hasTable('social_challenge_rewards')) return null;
        // Fast path for detail/list reads: already settled, no lock needed.
        $settled = DB::table('social_challenge_rewards')
            ->where('challenge_id', $challengeId)->get();
        if ($settled->count() >= 2)
            return $settled->mapWithKeys(
                fn ($r) => [(int) $r->user_id => (int) $r->coins])->all();
        return DB::transaction(function () use ($challengeId) {
            $row = DB::table('friend_challenges')->where('id', $challengeId)
                ->lockForUpdate()->first();
            if (!$row || $row->mode !== 'async' || $row->state !== 'completed')
                return null;
            $existing = DB::table('social_challenge_rewards')
                ->where('challenge_id', $challengeId)->get();
            if ($existing->count() >= 2)
                return $existing->mapWithKeys(
                    fn ($r) => [(int) $r->user_id => (int) $r->coins])->all();
            $runs = DB::table('friend_challenge_runs')
                ->where('challenge_id', $challengeId)->get()->keyBy('user_id');
            $today = now()->toDateString();
            $pair = [(int) $row->creator_id, (int) $row->opponent_id];
            // Anti-farm: one rewarded challenge per pair per day.
            $pairRewardedToday = DB::table('social_challenge_rewards')
                ->join('friend_challenges', 'friend_challenges.id', '=',
                    'social_challenge_rewards.challenge_id')
                ->where('social_challenge_rewards.challenge_id', '!=', $challengeId)
                ->where('social_challenge_rewards.reward_date', $today)
                ->where('social_challenge_rewards.coins', '>', 0)
                ->where(function ($q) use ($pair) {
                    $q->where(fn ($p) => $p->where('friend_challenges.creator_id', $pair[0])
                            ->where('friend_challenges.opponent_id', $pair[1]))
                      ->orWhere(fn ($p) => $p->where('friend_challenges.creator_id', $pair[1])
                            ->where('friend_challenges.opponent_id', $pair[0]));
                })->exists();
            $amounts = [];
            foreach ($pair as $uid) {
                $outcome = $row->winner_id === null ? 'draw'
                    : ((int) $row->winner_id === $uid ? 'win' : 'loss');
                $coins = match ($outcome) {
                    'win' => (int) $this->cfg('challenge_reward.winner_coins'),
                    'loss' => (int) $this->cfg('challenge_reward.loser_coins'),
                    default => (int) $this->cfg('challenge_reward.draw_coins'),
                };
                // A participant who never completed earns nothing (expiry).
                if (($runs[$uid]->state ?? null) !== 'completed') $coins = 0;
                if ($pairRewardedToday) $coins = 0;
                if ($coins > 0 && DB::table('social_challenge_rewards')
                        ->where('user_id', $uid)->where('reward_date', $today)
                        ->where('coins', '>', 0)->count()
                    >= (int) $this->cfg('challenge_reward.rewarded_cap_per_user_per_day'))
                    $coins = 0;
                $inserted = DB::table('social_challenge_rewards')->insertOrIgnore([
                    'challenge_id' => $challengeId, 'user_id' => $uid,
                    'outcome' => $outcome, 'coins' => $coins,
                    'reward_date' => $today,
                    'created_at' => now(), 'updated_at' => now(),
                ]);
                if ($inserted && $coins > 0) {
                    $this->wallet->change($uid,
                        'social:challenge:'.$challengeId.':reward',
                        ['coins' => $coins],
                        ['challenge_id' => $challengeId, 'outcome' => $outcome], false);
                    $this->notifications->inbox($uid,
                        'social:challenge-reward:'.$challengeId, 'events',
                        ['ar' => 'مكافأة تحدي الأصدقاء', 'en' => 'Friends challenge reward'],
                        ['ar' => "حصلت على {$coins} عملة من تحدي الأصدقاء.",
                         'en' => "You earned {$coins} coins from the friends challenge."],
                        ['screen' => 'inbox', 'challenge_id' => $challengeId]);
                }
                $amounts[$uid] = $inserted ? $coins
                    : (int) DB::table('social_challenge_rewards')
                        ->where('challenge_id', $challengeId)->where('user_id', $uid)
                        ->value('coins');
            }
            return $amounts;
        }, 3);
    }

    /** Own reward projection for a challenge detail payload. */
    public function challengeRewardFor(int $uid, string $challengeId): ?array {
        $amounts = $this->settleChallengeReward($challengeId);
        if ($amounts === null) return null;
        return ['coins' => $amounts[$uid] ?? 0,
            'settled' => true];
    }

    // ---- Club lite --------------------------------------------------------

    private function membership(int $uid): ?object {
        return DB::table('club_members')->where('user_id', $uid)->first();
    }

    private function clubPayload(int $uid): array {
        $member = $this->membership($uid);
        if (!$member) return ['club' => null];
        $club = DB::table('clubs')->where('id', $member->club_id)->first();
        if (!$club) return ['club' => null];
        $members = DB::table('club_members')->where('club_id', $club->id)
            ->orderBy('joined_at')->orderBy('id')->get();
        $start = $this->weekStart();
        $joinedAt = $members->mapWithKeys(
            fn ($m) => [(int) $m->user_id => $m->joined_at])->all();
        $scores = $this->weeklyScores(
            $members->map(fn ($m) => (int) $m->user_id)->all(), $start, $joinedAt);
        $progress = array_sum(array_column($scores, 'score'));
        $goal = (int) $this->cfg('club.weekly_goal_score');
        $claimed = DB::table('club_weekly_claims')->where('user_id', $uid)
            ->where('week_start', $start->toDateString())->exists();
        $list = [];
        foreach ($members as $m) {
            $profile = $this->profile((int) $m->user_id);
            if (!$profile) continue;
            $list[] = $profile + [
                'role' => $m->role, 'joined_at' => $m->joined_at,
                'is_me' => (int) $m->user_id === $uid,
                'weekly_score' => $scores[(int) $m->user_id]['score'] ?? 0,
                'weekly_stars' => $scores[(int) $m->user_id]['stars'] ?? 0,
            ];
        }
        usort($list, fn ($a, $b) => $b['weekly_score'] <=> $a['weekly_score']);
        $own = $scores[$uid]['score'] ?? 0;
        return ['club' => [
            'id' => $club->id, 'name' => $club->name, 'code' => $club->code,
            'owner_id' => (int) $club->owner_id,
            'my_role' => $member->role,
            'member_count' => $members->count(),
            'max_members' => (int) $this->cfg('club.max_members'),
            'members' => $list,
            'weekly_goal' => [
                'week_start' => $start->toDateString(),
                'ends_at' => $start->addWeek()->toIso8601String(),
                'goal_score' => $goal,
                'progress_score' => $progress,
                'percent' => $goal > 0 ? min(100, intdiv($progress * 100, $goal)) : 100,
                'reached' => $progress >= $goal,
                'my_contribution' => $own,
                'reward_coins' => (int) $this->cfg('club.weekly_reward_coins'),
                'reward_hints' => (int) $this->cfg('club.weekly_reward_hints'),
                'claimed' => $claimed,
                'claimable' => $progress >= $goal && $own > 0 && !$claimed,
            ],
        ]];
    }

    public function club(object $u): array {
        $this->enabled();
        return $this->clubPayload($this->requirePlayer($u));
    }

    public function createClub(object $u, string $name): array {
        $this->enabled();
        $uid = $this->requirePlayer($u);
        $name = trim(preg_replace('/\s+/u', ' ', $name));
        if (mb_strlen($name) < 3 || mb_strlen($name) > 40
            || !preg_match('/^[\p{Arabic}\p{L}\p{N} _\-]+$/u', $name))
            Json::fail('invalid_club_name');
        DB::transaction(function () use ($uid, $name) {
            DB::table('users')->where('id', $uid)->lockForUpdate()->first();
            if ($this->membership($uid)) Json::fail('already_in_club', 409);
            $alphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
            $code = null;
            for ($try = 0; $try < 20 && $code === null; $try++) {
                $candidate = '';
                for ($i = 0; $i < 8; $i++)
                    $candidate .= $alphabet[random_int(0, strlen($alphabet) - 1)];
                if (!DB::table('clubs')->where('code', $candidate)->exists())
                    $code = $candidate;
            }
            if ($code === null) throw new \RuntimeException('Unable to generate club code');
            $id = (string) Str::uuid();
            DB::table('clubs')->insert(['id' => $id, 'name' => $name,
                'code' => $code, 'owner_id' => $uid,
                'created_at' => now(), 'updated_at' => now()]);
            DB::table('club_members')->insert(['club_id' => $id, 'user_id' => $uid,
                'role' => 'owner', 'joined_at' => now(),
                'created_at' => now(), 'updated_at' => now()]);
        }, 3);
        return $this->clubPayload($uid);
    }

    public function joinClub(object $u, string $code): array {
        $this->enabled();
        $uid = $this->requirePlayer($u);
        $code = strtoupper(trim($code));
        DB::transaction(function () use ($uid, $code) {
            DB::table('users')->where('id', $uid)->lockForUpdate()->first();
            $club = DB::table('clubs')->where('code', $code)
                ->lockForUpdate()->first();
            if (!$club) Json::fail('club_not_found', 404);
            $existing = $this->membership($uid);
            if ($existing) {
                if ($existing->club_id === $club->id) return; // idempotent re-join
                Json::fail('already_in_club', 409);
            }
            if (DB::table('club_members')->where('club_id', $club->id)->count()
                >= (int) $this->cfg('club.max_members'))
                Json::fail('club_full', 409);
            DB::table('club_members')->insert(['club_id' => $club->id,
                'user_id' => $uid, 'role' => 'member', 'joined_at' => now(),
                'created_at' => now(), 'updated_at' => now()]);
        }, 3);
        return $this->clubPayload($uid);
    }

    public function leaveClub(object $u): array {
        $this->enabled();
        $uid = $this->requirePlayer($u);
        DB::transaction(function () use ($uid) {
            $member = DB::table('club_members')->where('user_id', $uid)
                ->lockForUpdate()->first();
            if (!$member) Json::fail('not_in_club', 409);
            $club = DB::table('clubs')->where('id', $member->club_id)
                ->lockForUpdate()->first();
            DB::table('club_members')->where('id', $member->id)->delete();
            $remaining = DB::table('club_members')->where('club_id', $member->club_id)
                ->orderBy('joined_at')->orderBy('id')->get();
            if ($remaining->isEmpty()) {
                if ($club) DB::table('clubs')->where('id', $club->id)->delete();
            } elseif ($member->role === 'owner') {
                $heir = $remaining->first();
                DB::table('club_members')->where('id', $heir->id)
                    ->update(['role' => 'owner', 'updated_at' => now()]);
                DB::table('clubs')->where('id', $member->club_id)
                    ->update(['owner_id' => $heir->user_id, 'updated_at' => now()]);
            }
        }, 3);
        return ['club' => null, 'left' => true];
    }

    /**
     * Claim the weekly club reward: goal reached, own contribution > 0,
     * once per player per week across all clubs (unique row + wallet ref).
     */
    public function claimClubWeekly(object $u): array {
        $this->enabled();
        $uid = $this->requirePlayer($u);
        $start = $this->weekStart();
        $already = DB::transaction(function () use ($uid, $start) {
            DB::table('users')->where('id', $uid)->lockForUpdate()->first();
            $member = $this->membership($uid);
            if (!$member) Json::fail('not_in_club', 409);
            if (DB::table('club_weekly_claims')->where('user_id', $uid)
                    ->where('week_start', $start->toDateString())->exists())
                return true;
            $members = DB::table('club_members')->where('club_id', $member->club_id)->get();
            $joinedAt = $members->mapWithKeys(
                fn ($m) => [(int) $m->user_id => $m->joined_at])->all();
            $scores = $this->weeklyScores(
                $members->map(fn ($m) => (int) $m->user_id)->all(), $start, $joinedAt);
            $progress = array_sum(array_column($scores, 'score'));
            if ($progress < (int) $this->cfg('club.weekly_goal_score'))
                Json::fail('club_goal_not_reached', 409,
                    ['progress_score' => $progress,
                     'goal_score' => (int) $this->cfg('club.weekly_goal_score')]);
            if (($scores[$uid]['score'] ?? 0) <= 0)
                Json::fail('club_contribution_required', 409);
            $coins = (int) $this->cfg('club.weekly_reward_coins');
            $hints = (int) $this->cfg('club.weekly_reward_hints');
            $inserted = DB::table('club_weekly_claims')->insertOrIgnore([
                'club_id' => $member->club_id, 'user_id' => $uid,
                'week_start' => $start->toDateString(),
                'coins' => $coins, 'hints' => $hints,
                'created_at' => now(), 'updated_at' => now(),
            ]);
            if (!$inserted) return true;
            $delta = array_filter(['coins' => $coins, 'hints' => $hints]);
            if ($delta) $this->wallet->change($uid,
                'social:club-weekly:'.$start->toDateString(),
                $delta, ['club_id' => $member->club_id], false);
            return false;
        }, 3);
        return ['claimed' => true, 'already_claimed' => $already,
            'coins' => (int) $this->cfg('club.weekly_reward_coins'),
            'hints' => (int) $this->cfg('club.weekly_reward_hints'),
            'week_start' => $start->toDateString()] + $this->clubPayload($uid);
    }

    // ---- Share result card ------------------------------------------------

    private function clock(?int $ms): string {
        if ($ms === null) return '—';
        $s = intdiv($ms, 1000);
        return sprintf('%d:%02d', intdiv($s, 60), $s % 60);
    }

    /**
     * Server-composed share card. With a completed challenge id it shows
     * that race result; without one, the weekly friends rank. The app
     * renders these fields as an image and shares image + text; it cannot
     * invent a score because every number here is read from the server.
     */
    public function shareCard(object $u, ?string $challengeId): array {
        $this->enabled();
        $uid = $this->requirePlayer($u);
        $code = DB::table('friend_codes')->where('user_id', $uid)->value('code');
        $url = $code ? secure_url('f/'.$code) : secure_url('/');
        $me = $this->profile($uid);
        if ($challengeId !== null) {
            $row = DB::table('friend_challenges')->where('id', $challengeId)
                ->where(fn ($q) => $q->where('creator_id', $uid)
                    ->orWhere('opponent_id', $uid))->first();
            if (!$row) Json::fail('challenge_not_found', 404);
            if ($row->state !== 'completed')
                Json::fail('challenge_not_completed', 409);
            $reward = $this->challengeRewardFor($uid, $challengeId);
            $runs = DB::table('friend_challenge_runs')
                ->where('challenge_id', $challengeId)->get()->keyBy('user_id');
            $otherId = (int) $row->creator_id === $uid
                ? (int) $row->opponent_id : (int) $row->creator_id;
            $mine = $runs[$uid] ?? null;
            $theirs = $runs[$otherId] ?? null;
            $other = $this->profile($otherId);
            $level = $row->level_id
                ? DB::table('levels')->where('id', $row->level_id)->first() : null;
            $outcome = $row->winner_id === null ? 'draw'
                : ((int) $row->winner_id === $uid ? 'win' : 'loss');
            $headlineAr = match ($outcome) {
                'win' => '🏆 فزت في تحدي الأصدقاء!',
                'loss' => '🧩 لعبت تحدي أصدقاء في PuzzleQuest',
                default => '🤝 تعادل في تحدي الأصدقاء!',
            };
            $headlineEn = match ($outcome) {
                'win' => '🏆 I won a friends challenge!',
                'loss' => '🧩 I played a friends challenge in PuzzleQuest',
                default => '🤝 A draw in the friends challenge!',
            };
            $card = [
                'kind' => 'challenge', 'outcome' => $outcome,
                'player_name' => $me['name'] ?? '',
                'opponent_name' => $other['name'] ?? '',
                'level_title' => $level ? Json::read($level->title) : null,
                'display_code' => $level?->display_code,
                'my_score' => $mine?->score === null ? null : (int) $mine->score,
                'opponent_score' => $theirs?->score === null ? null : (int) $theirs->score,
                'my_elapsed_ms' => $mine?->elapsed_ms === null ? null : (int) $mine->elapsed_ms,
                'opponent_elapsed_ms' => $theirs?->elapsed_ms === null ? null : (int) $theirs->elapsed_ms,
                'my_rating' => $mine?->rating === null ? null : (int) $mine->rating,
                'reward_coins' => $reward['coins'] ?? 0,
            ];
            $textAr = $headlineAr."\n"
                ."نتيجتي: {$card['my_score']} نقطة في ".$this->clock($card['my_elapsed_ms'])
                ." ضد {$card['opponent_name']}: {$card['opponent_score']} نقطة في "
                .$this->clock($card['opponent_elapsed_ms'])."\n"
                .'تحداني في PuzzleQuest: '.$url;
            $textEn = $headlineEn."\n"
                ."My score: {$card['my_score']} pts in ".$this->clock($card['my_elapsed_ms'])
                ." vs {$card['opponent_name']}: {$card['opponent_score']} pts in "
                .$this->clock($card['opponent_elapsed_ms'])."\n"
                .'Challenge me in PuzzleQuest: '.$url;
        } else {
            $board = $this->leaderboard($u);
            $mine = $board['me'];
            $card = [
                'kind' => 'weekly_friends',
                'player_name' => $me['name'] ?? '',
                'rank' => $mine['rank'] ?? null,
                'friends_count' => $board['friends_count'],
                'score' => $mine['score'] ?? 0,
                'stars' => $mine['stars'] ?? 0,
                'stages' => $mine['stages'] ?? 0,
            ];
            $textAr = "🏅 ترتيبي هذا الأسبوع بين أصدقائي في PuzzleQuest: #{$card['rank']}\n"
                ."{$card['score']} نقطة · {$card['stars']} نجمة · {$card['stages']} مرحلة\n"
                .'أضفني وتحداني: '.$url;
            $textEn = "🏅 My weekly rank among friends in PuzzleQuest: #{$card['rank']}\n"
                ."{$card['score']} pts · {$card['stars']} stars · {$card['stages']} stages\n"
                .'Add me and challenge me: '.$url;
        }
        return ['card' => $card, 'text_ar' => $textAr, 'text_en' => $textEn,
            'share_url' => $url];
    }
}
