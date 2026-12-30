<?php
namespace App\Services;
use App\Support\Json;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

/**
 * Social hub extras on top of FriendsArena (friends/requests/challenges
 * stay there): friends leaderboard, friend gifts, club lite and the
 * share card. Same gate as FriendsArena — a verified non-guest account
 * for anything involving other players; the share card is own-data and
 * open to any player. All amounts/points are server-decided; grants
 * ride idempotent wallet references plus unique DB keys.
 */
final class SocialHub {
    public function __construct(
        private Wallet $wallet, private Identity $identity,
        private Retention $retention) {}

    private function cfg(): array { return (array) config('retention', []); }
    private function knob(string $path, int $default, int $min, int $max): int {
        $v = data_get($this->cfg(), $path, $default);
        return is_int($v) && $v >= $min && $v <= $max ? $v : $default;
    }
    private function requirePlayer(object $u): int {
        $this->identity->eligible($u);
        if ($u->is_guest || !$u->email_verified_at || $u->status !== 'active')
            Json::fail('friends_requires_verified_account', 403);
        return (int) $u->id;
    }
    private function friendIds(int $uid): array {
        $ids = [];
        foreach (DB::table('friendships')->where('user_low', $uid)
                     ->orWhere('user_high', $uid)->get() as $r) {
            $other = (int) ($r->user_low == $uid ? $r->user_high : $r->user_low);
            if (!$this->blocked($uid, $other)) $ids[] = $other;
        }
        return $ids;
    }
    private function blocked(int $a, int $b): bool {
        return DB::table('friend_blocks')
            ->where(fn ($q) => $q->where('blocker_id', $a)->where('blocked_id', $b))
            ->orWhere(fn ($q) => $q->where('blocker_id', $b)->where('blocked_id', $a))
            ->exists();
    }
    private function online(int $uid): bool {
        $p = DB::table('player_presence')->where('user_id', $uid)->first();
        return (bool) ($p && !$p->invisible && $p->last_seen_at
            && CarbonImmutable::parse($p->last_seen_at)->gte(now()->subSeconds(90)));
    }
    private function level(int $uid): int {
        return DB::table('progress')->where('user_id', $uid)->count() + 1;
    }
    private function weekStart(): CarbonImmutable {
        return now('UTC')->toImmutable()
            ->startOfWeek(CarbonImmutable::MONDAY)->startOfDay();
    }

    // ---- Friends leaderboard ----------------------------------------------
    public function friendsLeaderboard(object $u): array {
        $uid = $this->requirePlayer($u);
        $ids = array_merge([$uid], $this->friendIds($uid));
        $week = $this->weekStart();
        $points = $this->retention->weeklyPoints($ids, $week, $week->addWeek());
        $users = DB::table('users')->whereIn('id', $ids)
            ->where('status', 'active')->get(['id', 'name', 'avatar'])->keyBy('id');
        $rows = [];
        foreach ($ids as $other) {
            if (!isset($users[$other])) continue;
            $rows[] = [
                'player_id' => $other,
                'name' => $users[$other]->name,
                'avatar' => $users[$other]->avatar,
                'level' => $this->level($other),
                'points' => $points[$other]['points'] ?? 0,
                'stars' => $points[$other]['stars'] ?? 0,
                'online' => $this->online($other),
                'is_me' => $other === $uid,
            ];
        }
        usort($rows, fn ($a, $b) => ($b['points'] <=> $a['points'])
            ?: ($b['stars'] <=> $a['stars']) ?: ($a['player_id'] <=> $b['player_id']));
        foreach ($rows as $i => &$r) $r['rank'] = $i + 1;
        unset($r);
        return [
            'period' => 'weekly_friends',
            'starts_at' => $week->toIso8601String(),
            'ends_at' => $week->addWeek()->toIso8601String(),
            'rows' => $rows,
            'me' => collect($rows)->firstWhere('is_me'),
        ];
    }

    // ---- Gifts --------------------------------------------------------------
    private function giftRow(object $g, ?string $senderName = null): array {
        return [
            'id' => $g->id,
            'sender_id' => (int) $g->sender_id,
            'sender_name' => $senderName,
            'kind' => $g->kind,
            'amount' => (int) $g->amount,
            'amount_label_ar' => ((int) $g->amount) . ' عملة',
            'state' => $g->state,
            'claimed' => $g->state === 'claimed',
            'expires_at' => CarbonImmutable::parse($g->expires_at)->toIso8601String(),
            'created_at' => CarbonImmutable::parse($g->created_at)->toIso8601String(),
        ];
    }
    public function gifts(object $u): array {
        $uid = $this->requirePlayer($u);
        $rows = DB::table('friend_gifts')->where('recipient_id', $uid)
            ->where('expires_at', '>', now())
            ->orderByDesc('created_at')->limit(50)->get();
        $names = DB::table('users')->whereIn('id', $rows->pluck('sender_id'))
            ->pluck('name', 'id');
        $gifts = $rows->map(fn ($g) => $this->giftRow($g, $names[$g->sender_id] ?? null))->all();
        // Per-friend next-gift time so the friends tab can show cooldowns
        // without a second call (docs/24 contract).
        $cooldown = $this->knob('gifts.cooldown_hours', 24, 1, 24 * 30);
        $nextGift = [];
        foreach ($this->friendIds($uid) as $friend) {
            $last = DB::table('friend_gifts')->where('sender_id', $uid)
                ->where('recipient_id', $friend)->max('created_at');
            $ready = $last ? CarbonImmutable::parse($last)->addHours($cooldown) : null;
            $nextGift[] = ['player_id' => $friend,
                'next_gift_at' => $ready && $ready->gt(now())
                    ? $ready->toIso8601String() : null];
        }
        return [
            'gifts' => $gifts,
            'unclaimed_count' => collect($gifts)->where('claimed', false)->count(),
            'gift_coins' => $this->knob('gifts.coins', 50, 0, 100000),
            'cooldown_hours' => $cooldown,
            'next_gift_at' => $nextGift,
        ];
    }
    public function sendGift(object $u, int $friendId): array {
        $uid = $this->requirePlayer($u);
        if (!in_array($friendId, $this->friendIds($uid), true))
            Json::fail('friend_not_found', 404);
        return DB::transaction(function () use ($uid, $friendId) {
            DB::table('users')->where('id', $uid)->lockForUpdate()->first();
            $cooldown = $this->knob('gifts.cooldown_hours', 24, 1, 24 * 30);
            $last = DB::table('friend_gifts')->where('sender_id', $uid)
                ->where('recipient_id', $friendId)->lockForUpdate()
                ->orderByDesc('created_at')->first();
            if ($last && CarbonImmutable::parse($last->created_at)
                    ->addHours($cooldown)->gt(now())) {
                Json::fail('gift_cooldown', 409, [
                    'next_gift_at' => CarbonImmutable::parse($last->created_at)
                        ->addHours($cooldown)->toIso8601String()]);
            }
            $cap = $this->knob('gifts.daily_send_cap', 20, 0, 1000);
            $sentToday = DB::table('friend_gifts')->where('sender_id', $uid)
                ->where('created_at', '>=', now('UTC')->startOfDay())->count();
            if ($cap > 0 && $sentToday >= $cap) Json::fail('gift_daily_cap', 409);
            $gift = [
                'id' => (string) Str::uuid(),
                'sender_id' => $uid, 'recipient_id' => $friendId,
                'kind' => 'coins',
                'amount' => $this->knob('gifts.coins', 50, 0, 100000),
                'state' => 'pending',
                'expires_at' => now()->addDays($this->knob('gifts.expiry_days', 7, 1, 90)),
                'created_at' => now(), 'updated_at' => now(),
            ];
            DB::table('friend_gifts')->insert($gift);
            return ['gift' => $this->giftRow((object) $gift),
                    'next_gift_at' => now()->addHours($cooldown)->toIso8601String()];
        }, 3);
    }
    public function claimGift(object $u, string $id): array {
        $uid = $this->requirePlayer($u);
        return DB::transaction(function () use ($uid, $id) {
            DB::table('users')->where('id', $uid)->lockForUpdate()->first();
            $gift = DB::table('friend_gifts')->where('id', $id)
                ->where('recipient_id', $uid)->lockForUpdate()->first();
            if (!$gift) Json::fail('gift_not_found', 404);
            if ($gift->state === 'claimed') Json::fail('gift_claimed', 409);
            if (CarbonImmutable::parse($gift->expires_at)->lte(now()))
                Json::fail('gift_expired', 409);
            // Wallet reference is the gift id: paid exactly once, ever.
            $wallet = $this->wallet->change($uid, 'gift:' . $gift->id,
                ['coins' => (int) $gift->amount],
                ['reward' => 'friend_gift', 'sender_id' => (int) $gift->sender_id]);
            DB::table('friend_gifts')->where('id', $id)->update([
                'state' => 'claimed', 'claimed_at' => now(), 'updated_at' => now()]);
            return ['granted' => ['coins' => (int) $gift->amount], 'wallet' => $wallet];
        }, 3);
    }

    // ---- Club lite ------------------------------------------------------------
    private function clubState(int $uid): ?array {
        $member = DB::table('club_members')->where('user_id', $uid)->first();
        if (!$member) return null;
        $club = DB::table('clubs')->where('id', $member->club_id)->first();
        if (!$club) return null;
        $members = DB::table('club_members')->where('club_id', $club->id)->get();
        $ids = $members->pluck('user_id')->map(fn ($i) => (int) $i)->all();
        $week = $this->weekStart();
        $points = $this->retention->weeklyPoints($ids, $week, $week->addWeek());
        $users = DB::table('users')->whereIn('id', $ids)
            ->get(['id', 'name', 'avatar'])->keyBy('id');
        $rows = [];
        $earned = 0;
        foreach ($members as $m) {
            $p = $points[(int) $m->user_id]['points'] ?? 0;
            $earned += $p;
            $rows[] = [
                'player_id' => (int) $m->user_id,
                'name' => $users[$m->user_id]->name ?? '',
                'avatar' => $users[$m->user_id]->avatar ?? null,
                'level' => $this->level((int) $m->user_id),
                'weekly_points' => $p,
                'online' => $this->online((int) $m->user_id),
                'role' => $m->role,
                'is_me' => (int) $m->user_id === $uid,
            ];
        }
        usort($rows, fn ($a, $b) => ($b['weekly_points'] <=> $a['weekly_points'])
            ?: ($a['player_id'] <=> $b['player_id']));
        $goal = $this->knob('club.weekly_goal_points', 5000, 1, 10000000);
        $claimed = DB::table('club_goal_claims')->where('user_id', $uid)
            ->where('week_start', $week->toDateString())->exists();
        return [
            'id' => $club->id, 'name' => $club->name, 'emblem' => $club->emblem,
            'owner_id' => (int) $club->owner_id,
            'member_count' => count($rows),
            'capacity' => $this->knob('club.capacity', 30, 1, 1000),
            'members' => $rows,
            'weekly_goal_points' => $goal,
            'weekly_earned_points' => $earned,
            'goal_reward_coins' => $this->knob('club.goal_reward_coins', 200, 0, 100000),
            'goal_reached' => $earned >= $goal,
            'goal_claimed' => $claimed,
            'week_ends_at' => $week->addWeek()->toIso8601String(),
        ];
    }
    public function club(object $u): array {
        $uid = $this->requirePlayer($u);
        return ['club' => $this->clubState($uid)];
    }
    public function clubs(object $u): array {
        $this->requirePlayer($u);
        $capacity = $this->knob('club.capacity', 30, 1, 1000);
        $rows = DB::table('clubs')->whereNull('clubs.hidden_at')
            ->leftJoin('club_members', 'club_members.club_id', '=', 'clubs.id')
            ->groupBy('clubs.id', 'clubs.name', 'clubs.emblem', 'clubs.created_at')
            ->selectRaw('clubs.id, clubs.name, clubs.emblem, COUNT(club_members.id) as member_count')
            ->orderByDesc('member_count')->limit(50)->get();
        return ['clubs' => $rows->filter(fn ($c) => $c->member_count < $capacity)
            ->map(fn ($c) => ['id' => $c->id, 'name' => $c->name,
                'emblem' => $c->emblem, 'member_count' => (int) $c->member_count,
                'capacity' => $capacity])->values()->all()];
    }
    public function createClub(object $u, string $name, ?string $emblem): array {
        UgcModeration::assertClean($name);
        $uid = $this->requirePlayer($u);
        return DB::transaction(function () use ($uid, $name, $emblem) {
            DB::table('users')->where('id', $uid)->lockForUpdate()->first();
            if (DB::table('club_members')->where('user_id', $uid)->exists())
                Json::fail('club_already_member', 409);
            $id = (string) Str::uuid();
            DB::table('clubs')->insert(['id' => $id, 'name' => $name,
                'emblem' => $emblem ?: '🏰', 'owner_id' => $uid,
                'created_at' => now(), 'updated_at' => now()]);
            DB::table('club_members')->insert(['club_id' => $id, 'user_id' => $uid,
                'role' => 'owner', 'created_at' => now(), 'updated_at' => now()]);
            return ['club' => $this->clubState($uid)];
        }, 3);
    }
    public function joinClub(object $u, string $clubId): array {
        $uid = $this->requirePlayer($u);
        return DB::transaction(function () use ($uid, $clubId) {
            DB::table('users')->where('id', $uid)->lockForUpdate()->first();
            if (DB::table('club_members')->where('user_id', $uid)->exists())
                Json::fail('club_already_member', 409);
            $club = DB::table('clubs')->where('id', $clubId)->lockForUpdate()->first();
            if (!$club) Json::fail('club_not_found', 404);
            $count = DB::table('club_members')->where('club_id', $clubId)->count();
            if ($count >= $this->knob('club.capacity', 30, 1, 1000))
                Json::fail('club_full', 409);
            DB::table('club_members')->insert(['club_id' => $clubId, 'user_id' => $uid,
                'role' => 'member', 'created_at' => now(), 'updated_at' => now()]);
            return ['club' => $this->clubState($uid)];
        }, 3);
    }
    public function leaveClub(object $u): array {
        $uid = $this->requirePlayer($u);
        return DB::transaction(function () use ($uid) {
            DB::table('users')->where('id', $uid)->lockForUpdate()->first();
            $member = DB::table('club_members')->where('user_id', $uid)->first();
            if (!$member) Json::fail('club_not_member', 409);
            DB::table('club_members')->where('user_id', $uid)->delete();
            $next = DB::table('club_members')->where('club_id', $member->club_id)
                ->orderBy('created_at')->first();
            if (!$next) {
                DB::table('clubs')->where('id', $member->club_id)->delete();
            } elseif ($member->role === 'owner') {
                DB::table('club_members')->where('id', $next->id)
                    ->update(['role' => 'owner', 'updated_at' => now()]);
                DB::table('clubs')->where('id', $member->club_id)
                    ->update(['owner_id' => $next->user_id, 'updated_at' => now()]);
            }
            return ['club' => null];
        }, 3);
    }
    public function claimClubGoal(object $u): array {
        $uid = $this->requirePlayer($u);
        return DB::transaction(function () use ($uid) {
            DB::table('users')->where('id', $uid)->lockForUpdate()->first();
            $club = $this->clubState($uid);
            if (!$club) Json::fail('club_not_member', 409);
            if (!$club['goal_reached']) Json::fail('club_goal_not_reached', 409);
            if ($club['goal_claimed']) Json::fail('club_goal_claimed', 409);
            $week = $this->weekStart()->toDateString();
            DB::table('club_goal_claims')->insert(['club_id' => $club['id'],
                'user_id' => $uid, 'week_start' => $week, 'created_at' => now()]);
            $reward = $club['goal_reward_coins'];
            $wallet = $this->wallet->change($uid, 'club-goal:' . $week,
                ['coins' => $reward], ['reward' => 'club_goal', 'club_id' => $club['id']]);
            return ['granted' => ['coins' => $reward], 'wallet' => $wallet,
                    'club' => $this->clubState($uid)];
        }, 3);
    }

    // ---- Share card -----------------------------------------------------------
    public function shareCard(object $u): array {
        $uid = (int) $u->id;
        $this->identity->eligible($u);
        $progress = DB::table('progress')->where('user_id', $uid);
        $league = $this->retention->league($uid);
        $club = null;
        try { $club = $this->clubState($uid); } catch (\Throwable $e) { $club = null; }
        return [
            'player_id' => $uid,
            'name' => $u->name,
            'avatar' => $u->avatar,
            'level' => $this->level($uid),
            'puzzles_solved' => (clone $progress)->count(),
            'total_stars' => (int) (clone $progress)->sum('best_stars'),
            'streak_days' => $this->retention->streakState($uid)['current_streak'],
            'league' => $league['league'],
            'league_rank' => $league['me']['rank'] ?? null,
            'club_name' => $club['name'] ?? null,
        ];
    }
    /** Mint a public snapshot link; the token is the consent to share. */
    public function createShareCard(object $u): array {
        $card = $this->shareCard($u);
        $plain = bin2hex(random_bytes(24));
        $days = $this->knob('share_card.token_days', 30, 1, 365);
        DB::table('share_card_tokens')->insert([
            'id' => (string) Str::uuid(), 'user_id' => (int) $u->id,
            'token_hash' => hash('sha256', $plain),
            'payload' => Json::encode($card),
            'expires_at' => now()->addDays($days), 'created_at' => now()]);
        return ['share_card' => $card, 'token' => $plain,
                'share_url' => secure_url('api/v1/share/' . $plain),
                'expires_at' => now()->addDays($days)->toIso8601String()];
    }
    public function publicShareCard(string $token): array {
        $row = DB::table('share_card_tokens')
            ->where('token_hash', hash('sha256', $token))
            ->where('expires_at', '>', now())->first();
        if (!$row) Json::fail('share_card_not_found', 404);
        return ['share_card' => Json::read($row->payload)];
    }
}
