<?php
namespace App\Services;
use App\Support\Json;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\DB;

/**
 * Fair monetization, server-authoritative end to end.
 *
 * No real-money purchases exist (APPROVED_PRODUCT_RULES.json), so prices
 * are earned coins and breaks/gifts are free. The client only renders
 * this state and forwards taps; every eligibility, price, cap and grant
 * is decided here, and every grant rides an idempotent wallet reference
 * plus a unique DB key, so retries can never double-pay.
 */
final class Monetization {
    public function __construct(private Wallet $wallet, private Settings $settings) {}

    /** Config defaults deep-merged with the owner `monetization` setting. */
    public function config(): array {
        $base = config('monetization', []);
        $saved = $this->settings->get('monetization', []);
        if (!is_array($saved)) $saved = [];
        return array_replace_recursive(is_array($base) ? $base : [], $saved);
    }
    private function knob(array $cfg, string $path, int $default, int $min, int $max): int {
        $v = data_get($cfg, $path, $default);
        return is_int($v) && $v >= $min && $v <= $max ? $v : $default;
    }
    public function enabled(): bool { return (bool)($this->config()['enabled'] ?? true); }

    // ---- A/B assignment -------------------------------------------------
    /**
     * Sticky variant for an experiment. First exposure persists the
     * assignment (deterministic hash bucket by the weights *at that
     * moment*); later weight/price edits never move an assigned player,
     * though the variant's current server price is what is charged.
     */
    public function variant(int $uid, string $experiment): array {
        $cfg = $this->config();
        $variants = data_get($cfg, "experiments.$experiment.variants", []);
        if (!is_array($variants) || !$variants) return ['variant' => 'a', 'price_coins' => null];
        $row = DB::table('offer_assignments')->where('user_id', $uid)
            ->where('experiment', $experiment)->first();
        if (!$row) {
            $total = 0;
            foreach ($variants as $v) $total += max(0, (int)($v['weight'] ?? 0));
            $bucket = $total > 0
                ? hexdec(substr(hash('sha256', "$experiment:$uid"), 0, 8)) % $total : 0;
            $picked = array_key_first($variants);
            foreach ($variants as $name => $v) {
                $w = max(0, (int)($v['weight'] ?? 0));
                if ($bucket < $w) { $picked = $name; break; }
                $bucket -= $w;
            }
            DB::table('offer_assignments')->insertOrIgnore([
                'user_id' => $uid, 'experiment' => $experiment,
                'variant' => (string)$picked, 'assigned_at' => now(),
            ]);
            $row = DB::table('offer_assignments')->where('user_id', $uid)
                ->where('experiment', $experiment)->first();
        }
        $name = (string)$row->variant;
        // A removed variant falls back to the first configured one rather
        // than stranding the player with no price.
        if (!isset($variants[$name])) $name = (string)array_key_first($variants);
        $price = $variants[$name]['price_coins'] ?? null;
        return ['variant' => $name,
            'price_coins' => is_int($price) && $price >= 0 ? $price : null];
    }

    // ---- Piggy bank ------------------------------------------------------
    private function piggyRow(int $uid): object {
        DB::table('piggy_banks')->insertOrIgnore([
            'user_id' => $uid, 'cycle' => 1, 'stored_coins' => 0,
            'created_at' => now(), 'updated_at' => now(),
        ]);
        return DB::table('piggy_banks')->where('user_id', $uid)->first();
    }
    /**
     * Save a slice of a completion award into the bank. Called from the
     * completion path with the award's own ledger reference; the unique
     * accrual key + capacity clamp make it idempotent and loss-free.
     * The wallet award itself is never reduced by this.
     */
    public function accruePiggy(int $uid, string $sourceReference, int $awardCoins): void {
        if (!$this->enabled() || $awardCoins <= 0) return;
        $cfg = $this->config();
        $percent = $this->knob($cfg, 'piggy.accrual_percent', 10, 0, 100);
        $capacity = $this->knob($cfg, 'piggy.capacity', 1000, 1, 1000000);
        $slice = intdiv($awardCoins * $percent, 100);
        if ($slice <= 0) return;
        DB::transaction(function () use ($uid, $sourceReference, $slice, $capacity) {
            DB::table('users')->where('id', $uid)->lockForUpdate()->first();
            $bank = $this->piggyRow($uid);
            $room = max(0, $capacity - (int)$bank->stored_coins);
            $add = min($slice, $room);
            $inserted = DB::table('piggy_accruals')->insertOrIgnore([
                'user_id' => $uid, 'source_reference' => $sourceReference,
                'cycle' => (int)$bank->cycle, 'coins' => $add,
                'created_at' => now(),
            ]);
            if ($inserted && $add > 0) {
                DB::table('piggy_banks')->where('user_id', $uid)->update([
                    'stored_coins' => (int)$bank->stored_coins + $add,
                    'updated_at' => now(),
                ]);
            }
        }, 3);
    }
    public function piggyState(int $uid): array {
        $cfg = $this->config();
        $capacity = $this->knob($cfg, 'piggy.capacity', 1000, 1, 1000000);
        $minBreak = $this->knob($cfg, 'piggy.min_break', 200, 1, $capacity);
        $bank = $this->piggyRow($uid);
        $stored = (int)$bank->stored_coins;
        return [
            'stored_coins' => $stored,
            'capacity' => $capacity,
            'min_break_coins' => $minBreak,
            'cycle' => (int)$bank->cycle,
            'is_full' => $stored >= $capacity,
            'can_break' => $stored >= $minBreak,
            'break_price_coins' => 0, // free break; no real-money purchase exists
            'lifetime_broken_coins' => (int)$bank->lifetime_broken_coins,
        ];
    }
    /** Break the bank: free, once per cycle, idempotent on retry. */
    public function breakPiggy(int $uid): array {
        if (!$this->enabled()) Json::fail('monetization_disabled', 409);
        return DB::transaction(function () use ($uid) {
            DB::table('users')->where('id', $uid)->lockForUpdate()->first();
            $state = $this->piggyState($uid);
            if (!$state['can_break']) {
                Json::fail('piggy_below_min_break', 409, [
                    'stored_coins' => $state['stored_coins'],
                    'min_break_coins' => $state['min_break_coins'],
                ]);
            }
            $amount = $state['stored_coins'];
            // Wallet reference is per cycle: even if this transaction were
            // replayed, the ledger unique key pays the cycle exactly once.
            $wallet = $this->wallet->change($uid,
                'piggy:break:' . $state['cycle'], ['coins' => $amount],
                ['reward' => 'piggy_break', 'cycle' => $state['cycle']]);
            DB::table('piggy_banks')->where('user_id', $uid)->update([
                'stored_coins' => 0, 'cycle' => $state['cycle'] + 1,
                'lifetime_broken_coins' => $state['lifetime_broken_coins'] + $amount,
                'last_broken_at' => now(), 'updated_at' => now(),
            ]);
            return ['granted_coins' => $amount, 'wallet' => $wallet,
                'piggy' => $this->piggyState($uid)];
        }, 3);
    }

    // ---- Entitlements / remove-ads ---------------------------------------
    public function hasEntitlement(int $uid, string $entitlement): bool {
        return DB::table('player_entitlements')->where('user_id', $uid)
            ->where('entitlement', $entitlement)->exists();
    }
    public function removeAdsState(int $uid): array {
        $cfg = $this->config();
        $variant = $this->variant($uid, 'remove_ads_price');
        $price = $variant['price_coins']
            ?? $this->knob($cfg, 'remove_ads.price_coins', 5000, 0, 1000000);
        return [
            'offer_id' => 'remove_ads',
            'owned' => $this->hasEntitlement($uid, 'remove_ads'),
            'price_coins' => $price,
            'variant' => $variant['variant'],
            'permanent' => true,
            'subscription' => false,
            // Clarity contract rendered verbatim by the client.
            'removes' => ['banner', 'interstitial'],
            'keeps' => ['rewarded_opt_in'],
        ];
    }
    /** Coin purchase of remove-ads; owners are never re-charged. */
    public function purchaseRemoveAds(int $uid, string $operation): array {
        if (!$this->enabled()) Json::fail('monetization_disabled', 409);
        return DB::transaction(function () use ($uid, $operation) {
            DB::table('users')->where('id', $uid)->lockForUpdate()->first();
            if ($this->hasEntitlement($uid, 'remove_ads'))
                Json::fail('already_purchased', 409);
            $state = $this->removeAdsState($uid);
            $wallet = $this->wallet->change($uid, 'purchase:' . $operation,
                ['coins' => -$state['price_coins']],
                ['offer' => 'remove_ads', 'price_coins' => $state['price_coins'],
                 'variant' => $state['variant']]);
            DB::table('player_entitlements')->insertOrIgnore([
                'user_id' => $uid, 'entitlement' => 'remove_ads',
                'source' => 'purchase:' . $operation, 'granted_at' => now(),
            ]);
            return ['wallet' => $wallet, 'offer' => 'remove_ads',
                'remove_ads' => $this->removeAdsState($uid)];
        }, 3);
    }

    // ---- Starter pack timing ----------------------------------------------
    public function starterState(int $uid): array {
        $cfg = $this->config();
        $windowHours = $this->knob($cfg, 'starter.window_hours', 72, 1, 24 * 30);
        $user = DB::table('users')->where('id', $uid)->first();
        $created = $user?->created_at
            ? CarbonImmutable::parse($user->created_at) : now()->toImmutable();
        $expires = $created->addHours($windowHours);
        $purchased = DB::table('claims')->where('user_id', $uid)
            ->where('type', 'purchase_once')->where('reference', 'starter_pack')->exists();
        $declined = DB::table('claims')->where('user_id', $uid)
            ->where('type', 'starter_declined')->where('reference', 'starter_pack')->exists();
        $completed = DB::table('progress')->where('user_id', $uid)->exists();
        $requiresCompletion = (bool)data_get($cfg, 'starter.requires_first_completion', true);
        $reason = match (true) {
            $purchased => 'purchased',
            $declined => 'declined',
            now()->gte($expires) => 'expired',
            $requiresCompletion && !$completed => 'awaiting_first_completion',
            default => null,
        };
        $variant = $this->variant($uid, 'starter_price');
        $catalog = collect(config('puzzlequest.rules.store.offers', []))
            ->firstWhere('id', 'starter_pack');
        return [
            'offer_id' => 'starter_pack',
            'eligible' => $reason === null,
            'reason' => $reason,
            'price_coins' => $variant['price_coins']
                ?? (int)($catalog['price_coins'] ?? 400),
            'variant' => $variant['variant'],
            'grants' => $catalog['grants'] ?? [],
            'window_ends_at' => $expires->toIso8601String(),
            'once_per_player' => true,
        ];
    }
    public function declineStarter(int $uid): array {
        DB::table('claims')->insertOrIgnore([
            'user_id' => $uid, 'type' => 'starter_declined',
            'reference' => 'starter_pack', 'created_at' => now(),
        ]);
        return ['starter' => $this->starterState($uid)];
    }

    // ---- Rewarded caps -----------------------------------------------------
    /** Types exempt from caps/cooldown: own server targets (35 / <=16). */
    public const CAP_EXEMPT_TYPES = ['offline_download', 'skip_level'];
    /**
     * Frequency cap + cooldown gate, checked before a rewarded request is
     * created. Counts granted and still-live pending requests (UTC day),
     * so opening parallel requests cannot bypass the cap; the grant
     * itself still requires Google SSV.
     */
    public function assertRewardedAllowed(int $uid, string $type): void {
        if (!$this->enabled()) return;
        // Progression-gated rewarded types have their own server targets
        // that exceed the fair-use caps by design (offline download needs
        // 35 verified ads; skipping a level needs up to 16). Capping or
        // cooling them down would make those approved mechanics
        // unreachable, so they are exempt here and excluded from the
        // counted totals below; every grant still requires Google SSV
        // and the per-mechanic target checks in Ads/Game.
        if (in_array($type, self::CAP_EXEMPT_TYPES, true)) return;
        $cfg = $this->config();
        $dailyCap = $this->knob($cfg, 'rewarded.daily_cap', 30, 0, 1000);
        $perTypeCap = $this->knob($cfg, 'rewarded.per_type_daily_cap', 12, 0, 1000);
        $cooldown = $this->knob($cfg, 'rewarded.cooldown_seconds', 20, 0, 3600);
        $today = now('UTC')->startOfDay();
        $counted = fn () => DB::table('reward_requests')->where('user_id', $uid)
            ->whereNotIn('type', self::CAP_EXEMPT_TYPES)
            ->where('created_at', '>=', $today)
            ->where(fn ($q) => $q->where('state', 'granted')
                ->orWhere(fn ($p) => $p->where('state', 'pending')
                    ->where('expires_at', '>', now())));
        if ($dailyCap > 0 && $counted()->count() >= $dailyCap)
            Json::fail('rewarded_daily_cap', 409, ['daily_cap' => $dailyCap]);
        if ($perTypeCap > 0 && $counted()->where('type', $type)->count() >= $perTypeCap)
            Json::fail('rewarded_type_daily_cap', 409,
                ['type' => $type, 'daily_cap' => $perTypeCap]);
        if ($cooldown > 0) {
            $lastGranted = DB::table('reward_requests')->where('user_id', $uid)
                ->where('type', $type)->where('state', 'granted')
                ->orderByDesc('updated_at')->value('updated_at');
            if ($lastGranted) {
                $readyAt = CarbonImmutable::parse($lastGranted)->addSeconds($cooldown);
                if (now()->lt($readyAt)) Json::fail('rewarded_cooldown', 409, [
                    'type' => $type, 'ready_at' => $readyAt->toIso8601String(),
                ]);
            }
        }
    }
    public function rewardedState(int $uid): array {
        $cfg = $this->config();
        $today = now('UTC')->startOfDay();
        $used = DB::table('reward_requests')->where('user_id', $uid)
            ->whereNotIn('type', self::CAP_EXEMPT_TYPES)
            ->where('created_at', '>=', $today)
            ->where(fn ($q) => $q->where('state', 'granted')
                ->orWhere(fn ($p) => $p->where('state', 'pending')
                    ->where('expires_at', '>', now())))->count();
        $dailyCap = $this->knob($cfg, 'rewarded.daily_cap', 30, 0, 1000);
        return [
            'daily_cap' => $dailyCap,
            'used_today' => $used,
            'remaining_today' => max(0, $dailyCap - $used),
            'per_type_daily_cap' => $this->knob($cfg, 'rewarded.per_type_daily_cap', 12, 0, 1000),
            'cooldown_seconds' => $this->knob($cfg, 'rewarded.cooldown_seconds', 20, 0, 3600),
            'opt_in_only' => true,
        ];
    }

    // ---- Comeback offer ------------------------------------------------------
    /**
     * Arm (once per absence) and report the comeback gift. Arming happens
     * on state read when the player returns after the absence threshold,
     * so playing a puzzle first cannot erase the offer; the claim window
     * is the real stored deadline.
     */
    public function comebackState(int $uid, bool $arm = true): array {
        $cfg = $this->config();
        $absenceDays = $this->knob($cfg, 'comeback.absence_days', 7, 1, 365);
        $windowHours = $this->knob($cfg, 'comeback.claim_window_hours', 48, 1, 24 * 14);
        $coins = $this->knob($cfg, 'comeback.coins', 300, 0, 100000);
        $hints = $this->knob($cfg, 'comeback.hints', 2, 0, 100);
        $open = DB::table('comeback_offers')->where('user_id', $uid)
            ->whereNull('claimed_at')->where('expires_at', '>', now())
            ->orderByDesc('armed_at')->first();
        if (!$open && $arm && $this->enabled()) {
            $user = DB::table('users')->where('id', $uid)->first();
            $lastAttempt = DB::table('attempts')->where('user_id', $uid)
                ->max('created_at');
            $lastActivity = $lastAttempt ?? $user?->created_at;
            if ($lastActivity) {
                $last = CarbonImmutable::parse($lastActivity);
                $accountAgeDays = $user?->created_at
                    ? CarbonImmutable::parse($user->created_at)->diffInDays(now()) : 0;
                if ($last->lte(now()->subDays($absenceDays))
                    && $accountAgeDays >= $absenceDays) {
                    $episode = $last->toIso8601String();
                    DB::table('comeback_offers')->insertOrIgnore([
                        'user_id' => $uid, 'episode_reference' => $episode,
                        'armed_at' => now(),
                        'expires_at' => now()->addHours($windowHours),
                    ]);
                    $open = DB::table('comeback_offers')->where('user_id', $uid)
                        ->where('episode_reference', $episode)
                        ->whereNull('claimed_at')->where('expires_at', '>', now())
                        ->first();
                }
            }
        }
        return [
            'eligible' => (bool)$open,
            'coins' => $coins, 'hints' => $hints,
            'absence_days' => $absenceDays,
            'expires_at' => $open
                ? CarbonImmutable::parse($open->expires_at)->toIso8601String() : null,
        ];
    }
    public function claimComeback(int $uid): array {
        if (!$this->enabled()) Json::fail('monetization_disabled', 409);
        return DB::transaction(function () use ($uid) {
            DB::table('users')->where('id', $uid)->lockForUpdate()->first();
            $offer = DB::table('comeback_offers')->where('user_id', $uid)
                ->whereNull('claimed_at')->where('expires_at', '>', now())
                ->orderByDesc('armed_at')->lockForUpdate()->first();
            if (!$offer) Json::fail('comeback_not_eligible', 409);
            $cfg = $this->config();
            $coins = $this->knob($cfg, 'comeback.coins', 300, 0, 100000);
            $hints = $this->knob($cfg, 'comeback.hints', 2, 0, 100);
            $wallet = $this->wallet->change($uid,
                'comeback:' . $offer->id, ['coins' => $coins, 'hints' => $hints],
                ['reward' => 'comeback', 'episode' => $offer->episode_reference]);
            DB::table('comeback_offers')->where('id', $offer->id)
                ->update(['claimed_at' => now()]);
            return ['granted' => ['coins' => $coins, 'hints' => $hints],
                'wallet' => $wallet, 'comeback' => $this->comebackState($uid, false)];
        }, 3);
    }

    /** Whole monetization block for shop/home. Read + comeback arming. */
    public function state(int $uid): array {
        return [
            'enabled' => $this->enabled(),
            'real_money_purchases' => false,
            'piggy' => $this->piggyState($uid),
            'starter' => $this->starterState($uid),
            'remove_ads' => $this->removeAdsState($uid),
            'rewarded' => $this->rewardedState($uid),
            'comeback' => $this->comebackState($uid),
        ];
    }
}
