<?php
namespace App\Services;
use App\Support\Json;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\DB;

/**
 * Daily wheel of fortune with a consecutive-day streak.
 *
 * Server-authoritative like Rewards::daily: one free spin per UTC day,
 * the streak is derived from this player's own `wheel_spin` claim rows
 * (never a device cache or a client-supplied value), the prize is picked
 * here from the owner-tunable weighted table in config/wheel.php, and the
 * wallet credit is idempotent by ledger reference. Extra spins exist only
 * as the grant side of a verified AdMob SSV rewarded ad (Ads service,
 * reward type `wheel_extra_spin`); nothing here trusts the client.
 *
 * Claim rows (shared contract with the missions worker, which counts
 * `wheel_spins` from these rows):
 *   type      = 'wheel_spin'                       (exactly)
 *   reference = 'free:<UTC date>'                  (free spin)
 *             | 'extra:<reward_request_id>'        (SSV extra spin)
 *   payload   = {source, date_utc, streak_day, tier_min_streak,
 *                prize:{id,coins,hints,segment_index},
 *                reward_request_id?}
 * The claims unique key (user_id,type,reference) plus the wallet ledger
 * unique key (user_id,reference) make every spin credit exactly once.
 */
final class Wheel {
    public const CLAIM_TYPE = 'wheel_spin';
    public const AD_REWARD_TYPE = 'wheel_extra_spin';
    /**
     * reward_requests.attempt_id is a non-nullable UUID with no foreign key.
     * A wheel extra spin is not tied to a puzzle attempt, so both the app
     * and Ads::request use this fixed sentinel instead of inventing an
     * attempt or requiring a schema migration.
     */
    public const ATTEMPT_SENTINEL = '00000000-0000-4000-8000-000000000001';

    public function __construct(private Wallet $wallet) {}

    /** Sanitized, owner-tunable tiers; fails closed on a broken table. */
    public function tiers(): array {
        $tiers = [];
        foreach ((array) config('wheel.tiers', []) as $tier) {
            $prizes = [];
            foreach ((array) ($tier['prizes'] ?? []) as $prize) {
                $coins = (int) ($prize['coins'] ?? 0);
                $hints = (int) ($prize['hints'] ?? 0);
                $weight = (int) ($prize['weight'] ?? 0);
                if ($weight <= 0 || $coins < 0 || $hints < 0 || ($coins === 0 && $hints === 0)) continue;
                $prizes[] = [
                    'id' => (string) ($prize['id'] ?? 'prize_'.count($prizes)),
                    'label_ar' => (string) ($prize['label_ar'] ?? ''),
                    'label_en' => (string) ($prize['label_en'] ?? ''),
                    'coins' => $coins, 'hints' => $hints, 'weight' => $weight,
                ];
            }
            $min = max(1, (int) ($tier['min_streak'] ?? 1));
            if ($prizes) $tiers[] = ['min_streak' => $min, 'prizes' => $prizes];
        }
        usort($tiers, fn($a, $b) => $a['min_streak'] <=> $b['min_streak']);
        if (!$tiers || $tiers[0]['min_streak'] !== 1) Json::fail('wheel_not_configured', 503);
        return $tiers;
    }

    public function tierForStreak(int $streakDay): array {
        $chosen = null;
        foreach ($this->tiers() as $tier) {
            if ($streakDay >= $tier['min_streak']) $chosen = $tier;
        }
        return $chosen ?? $this->tiers()[0];
    }

    /**
     * Weighted pick. $roll is injectable for tests (1..total weight);
     * production rolls use random_int (CSPRNG), never the client.
     * Returns the prize plus its segment_index for the wheel animation.
     */
    public function pickPrize(array $tier, ?int $roll = null): array {
        $total = array_sum(array_column($tier['prizes'], 'weight'));
        if ($total <= 0) Json::fail('wheel_not_configured', 503);
        $roll ??= random_int(1, $total);
        if ($roll < 1 || $roll > $total) Json::fail('wheel_roll_out_of_bounds');
        foreach ($tier['prizes'] as $index => $prize) {
            if ($roll <= $prize['weight']) return $prize + ['segment_index' => $index];
            $roll -= $prize['weight'];
        }
        Json::fail('wheel_not_configured', 503); // unreachable with a valid roll
    }

    private function today(): string { return now('UTC')->toDateString(); }

    /** Free-spin UTC dates for this player, ascending, as a lookup set. */
    private function freeSpinDates(int $uid): array {
        $dates = [];
        foreach (DB::table('claims')->where('user_id', $uid)
                     ->where('type', self::CLAIM_TYPE)
                     ->where('reference', 'like', 'free:%')
                     ->orderBy('reference')->pluck('reference') as $reference) {
            $dates[substr($reference, 5)] = true;
        }
        return $dates;
    }

    /**
     * Streak derived only from free-spin dates: consecutive UTC days ending
     * today (already spun) or yesterday (streak alive, spin still due).
     * Any older last spin means the streak reset.
     * Returns [current_streak, streak_day_of_todays_spin_if_taken_or_next].
     */
    public function streak(array $freeDates, ?string $today = null): array {
        $today ??= $this->today();
        $cursor = CarbonImmutable::parse($today, 'UTC');
        $spunToday = isset($freeDates[$today]);
        if (!$spunToday) $cursor = $cursor->subDay();
        $streak = 0;
        while (isset($freeDates[$cursor->toDateString()])) {
            $streak++;
            $cursor = $cursor->subDay();
        }
        // If today is already spun, today's spin was streak day $streak;
        // otherwise taking it now makes it day $streak + 1 (1 after a gap).
        return [$streak, $spunToday ? $streak : $streak + 1];
    }

    private function spinsOn(int $uid, string $date): array {
        return DB::table('claims')->where('user_id', $uid)
            ->where('type', self::CLAIM_TYPE)
            ->where(function ($q) use ($date) {
                // JSON columns normalize spacing differently per engine
                // (SQLite stores as inserted, MariaDB adds spaces).
                $q->where('reference', 'free:'.$date)
                  ->orWhere('payload', 'like', '%"date_utc":"'.$date.'"%')
                  ->orWhere('payload', 'like', '%"date_utc": "'.$date.'"%');
            })
            ->orderBy('id')->get()
            ->map(function ($row) {
                $payload = Json::read($row->payload);
                return [
                    'reference' => $row->reference,
                    'source' => $payload['source'] ?? null,
                    'date_utc' => $payload['date_utc'] ?? null,
                    'streak_day' => (int) ($payload['streak_day'] ?? 0),
                    'tier_min_streak' => (int) ($payload['tier_min_streak'] ?? 1),
                    'prize' => $payload['prize'] ?? null,
                    'reward_request_id' => $payload['reward_request_id'] ?? null,
                    'created_at' => $row->created_at,
                ];
            })->all();
    }

    public function state(int $uid): array {
        $today = $this->today();
        $freeDates = $this->freeSpinDates($uid);
        [$streak, $spinStreakDay] = $this->streak($freeDates, $today);
        $spunToday = isset($freeDates[$today]);
        $tier = $this->tierForStreak($spinStreakDay);
        $todaySpins = $this->spinsOn($uid, $today);
        $extraUsed = count(array_filter($todaySpins, fn($s) => $s['source'] === 'extra'));
        $extraMax = max(0, (int) config('wheel.extra_spins_per_day', 0));
        return [
            'enabled' => (bool) config('wheel.enabled', true),
            'date_utc' => $today,
            'free_spin_available' => (bool) config('wheel.enabled', true) && !$spunToday,
            'free_spin_used_today' => $spunToday,
            'streak_days' => $streak,
            'next_streak_day' => $spinStreakDay,
            'tier_min_streak' => $tier['min_streak'],
            'segments' => $tier['prizes'],
            'extra_spins' => [
                'used_today' => $extraUsed,
                'max_per_day' => $extraMax,
                'available' => (bool) config('wheel.enabled', true)
                    && $spunToday && $extraUsed < $extraMax,
                'ad_reward_type' => self::AD_REWARD_TYPE,
                'attempt_id' => self::ATTEMPT_SENTINEL,
            ],
            'today_spins' => $todaySpins,
            'last_spin' => $todaySpins ? end($todaySpins) : null,
            'next_reset_at' => now('UTC')->addDay()->startOfDay()->toIso8601String(),
            'wallet' => $this->wallet->balance($uid),
        ];
    }

    /** Take today's free spin. Exactly once per UTC day. */
    public function spinFree(int $uid): array {
        if (!config('wheel.enabled', true)) Json::fail('wheel_disabled', 409);
        return DB::transaction(function () use ($uid) {
            DB::table('users')->where('id', $uid)->lockForUpdate()->first();
            $today = $this->today();
            $freeDates = $this->freeSpinDates($uid);
            if (isset($freeDates[$today])) Json::fail('wheel_free_spin_used', 409);
            [, $streakDay] = $this->streak($freeDates, $today);
            $spin = $this->grant($uid, 'free', 'free:'.$today, $streakDay, null);
            return $spin + ['state' => $this->state($uid)];
        }, 3);
    }

    /**
     * Eligibility gate for creating a wheel_extra_spin SSV request.
     * Counts today's granted extra spins plus still-pending requests so
     * parallel requests cannot reserve more than the daily cap. Caller
     * (Ads::request) runs inside the operation/user lock; re-check here
     * under the same user row lock for direct callers.
     */
    public function assertExtraSpinEligible(int $uid): void {
        if (!config('wheel.enabled', true)) Json::fail('wheel_disabled', 409);
        $today = $this->today();
        if (!isset($this->freeSpinDates($uid)[$today]))
            Json::fail('wheel_free_spin_first', 409);
        $extraMax = max(0, (int) config('wheel.extra_spins_per_day', 0));
        $granted = count(array_filter(
            $this->spinsOn($uid, $today), fn($s) => $s['source'] === 'extra'));
        // Count every unexpired pending request, including one created
        // before midnight: it reserves a slot on whichever UTC day its
        // SSV callback grants, so today's cap cannot be over-reserved.
        $pending = DB::table('reward_requests')->where('user_id', $uid)
            ->where('type', self::AD_REWARD_TYPE)->where('state', 'pending')
            ->where('expires_at', '>', now())
            ->count();
        if ($granted + $pending >= $extraMax)
            Json::fail('wheel_extra_spin_limit', 409);
    }

    /**
     * Grant side of a verified SSV callback (Ads::verifyCallback only —
     * the signature, user, ad unit and transaction were already checked).
     * Idempotent by reward request: a duplicate callback returns the
     * original spin and never credits the wallet twice.
     */
    public function grantExtraSpin(int $uid, string $rewardRequestId): array {
        return DB::transaction(function () use ($uid, $rewardRequestId) {
            DB::table('users')->where('id', $uid)->lockForUpdate()->first();
            $reference = 'extra:'.$rewardRequestId;
            $existing = DB::table('claims')->where('user_id', $uid)
                ->where('type', self::CLAIM_TYPE)
                ->where('reference', $reference)->first();
            if ($existing) {
                $payload = Json::read($existing->payload);
                return ['duplicate' => true, 'spin' => $payload,
                        'wallet' => $this->wallet->balance($uid)];
            }
            $today = $this->today();
            $freeDates = $this->freeSpinDates($uid);
            // The free spin must precede an extra spin on the same UTC day;
            // a callback arriving after midnight for yesterday's request
            // still honours yesterday's streak day instead of minting a
            // free-standing spin on a day with no free spin.
            $request = DB::table('reward_requests')->where('id', $rewardRequestId)
                ->where('user_id', $uid)->first();
            $requestDate = $request
                ? CarbonImmutable::parse($request->created_at)->setTimezone('UTC')->toDateString()
                : $today;
            $spinDate = isset($freeDates[$today]) ? $today : $requestDate;
            if (!isset($freeDates[$spinDate]))
                Json::fail('wheel_free_spin_first', 409);
            $extraMax = max(0, (int) config('wheel.extra_spins_per_day', 0));
            $granted = count(array_filter(
                $this->spinsOn($uid, $spinDate), fn($s) => $s['source'] === 'extra'));
            if ($granted >= $extraMax) Json::fail('wheel_extra_spin_limit', 409);
            [, $streakDay] = $this->streak($freeDates, $spinDate);
            $spin = $this->grant($uid, 'extra', $reference, $streakDay,
                $rewardRequestId, $spinDate);
            return ['duplicate' => false, 'spin' => $spin,
                    'wallet' => $spin['wallet']];
        }, 3);
    }

    /** Pick, credit (idempotent reference), record claim + audit. Caller holds the user lock. */
    private function grant(int $uid, string $source, string $reference,
                           int $streakDay, ?string $rewardRequestId,
                           ?string $date = null): array {
        $date ??= $this->today();
        $tier = $this->tierForStreak($streakDay);
        $prize = $this->pickPrize($tier);
        $payload = [
            'source' => $source,
            'date_utc' => $date,
            'streak_day' => $streakDay,
            'tier_min_streak' => $tier['min_streak'],
            'prize' => [
                'id' => $prize['id'], 'coins' => $prize['coins'],
                'hints' => $prize['hints'],
                'segment_index' => $prize['segment_index'],
            ],
        ];
        if ($rewardRequestId !== null) $payload['reward_request_id'] = $rewardRequestId;
        $delta = array_filter(
            ['coins' => $prize['coins'], 'hints' => $prize['hints']],
            fn($amount) => $amount > 0);
        $wallet = $this->wallet->change($uid, 'wheel:'.$reference, $delta, $payload);
        DB::table('claims')->insert([
            'user_id' => $uid, 'type' => self::CLAIM_TYPE,
            'reference' => $reference, 'payload' => Json::encode($payload),
            'created_at' => now('UTC'),
        ]);
        // Audit per the existing convention (audits table; admin_id is
        // nullable and stays null for player-earned rewards). The wallet
        // ledger row above carries the same metadata.
        DB::table('audits')->insert([
            'admin_id' => null, 'action' => 'wheel_spin',
            'subject' => 'user:'.$uid,
            'metadata' => Json::encode($payload + ['reference' => $reference]),
            'created_at' => now('UTC'),
        ]);
        Rewards::invalidateMissionProjection($uid);
        return $payload + ['wallet' => $wallet];
    }
}
