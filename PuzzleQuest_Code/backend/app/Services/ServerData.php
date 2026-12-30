<?php
namespace App\Services;
use App\Support\Json;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Illuminate\Support\Str;

/**
 * Server data for the mega UI (docs/33_SERVER_DATA_AR.md): shop catalog,
 * achievements, events/season, social summary + gifts, retention hub.
 *
 * Server-authoritative end to end. Prices come from the existing offer
 * catalogue / monetization variants, progress from authoritative
 * tables, and every grant rides a unique claims row plus an idempotent
 * wallet reference, so retries (same or new operation key) never
 * double-pay. No real-money purchase and no gems currency exist; the
 * mega shop's second balance is hints, labelled as hints by the client.
 */
final class ServerData {
    public function __construct(
        private Wallet $wallet,
        private Settings $settings,
        private Monetization $monetization,
    ) {}

    /** Config defaults deep-merged with the owner `server_data` setting. */
    public function config(): array {
        $base = config('server_data', []);
        $saved = $this->settings->get('server_data', []);
        if (!is_array($saved)) $saved = [];
        return array_replace_recursive(is_array($base) ? $base : [], $saved);
    }
    public function enabled(): bool {
        return (bool)($this->config()['enabled'] ?? true);
    }
    private function assertEnabled(): void {
        if (!$this->enabled()) Json::fail('server_data_disabled', 409);
    }
    private function intKnob(array $cfg, string $path, int $default, int $min, int $max): int {
        $v = data_get($cfg, $path, $default);
        return is_int($v) && $v >= $min && $v <= $max ? $v : $default;
    }

    // ---- Shop catalog ---------------------------------------------------
    /**
     * Mega-shop catalog built only from real, purchasable offers.
     * Purchases still go through POST shop/purchases (Rewards::shop),
     * so the charged price is re-decided there, never trusted here.
     */
    public function shopCatalog(int $uid): array {
        $cfg = $this->config();
        $titles = is_array($cfg['shop_titles_ar'] ?? null) ? $cfg['shop_titles_ar'] : [];
        $monetization = $this->monetization->state($uid);
        $offers = [];
        foreach ((array)config('puzzlequest.rules.store.offers', []) as $offer) {
            $id = (string)($offer['id'] ?? '');
            if ($id === '') continue;
            $row = [
                'id' => $id,
                'title_ar' => (string)($titles[$id] ?? $offer['title'] ?? $id),
                'price_coins' => (int)($offer['price_coins'] ?? 0),
                'grants' => (array)($offer['grants'] ?? []),
                'once_per_player' => (bool)($offer['once_per_player'] ?? false),
                'owned' => false,
                'eligible' => true,
                'eligibility_reason' => null,
                'window_ends_at' => null,
            ];
            if ($id === 'starter_pack') {
                $starter = $monetization['starter'];
                $row['price_coins'] = (int)$starter['price_coins'];
                $row['eligible'] = (bool)$starter['eligible'];
                $row['eligibility_reason'] = $starter['reason'];
                $row['window_ends_at'] = $starter['window_ends_at'];
                $row['owned'] = $starter['reason'] === 'purchased';
            } elseif ($row['once_per_player']) {
                $row['owned'] = DB::table('claims')->where('user_id', $uid)
                    ->where('type', 'purchase_once')->where('reference', $id)->exists();
                $row['eligible'] = !$row['owned'];
            }
            $offers[] = $row;
        }
        foreach ((array)($cfg['cosmetic_offers'] ?? []) as $cosmetic) {
            $id = (string)($cosmetic['id'] ?? '');
            if ($id === '') continue;
            $owned = DB::table('claims')->where('user_id', $uid)
                ->where('type', 'purchase_once')->where('reference', $id)->exists();
            $offers[] = [
                'id' => $id,
                'title_ar' => (string)($titles[$id] ?? $cosmetic['title_ar'] ?? $cosmetic['title'] ?? $id),
                'price_coins' => (int)($cosmetic['price_coins'] ?? 0),
                'grants' => [],
                'once_per_player' => true,
                'cosmetic' => true,
                'owned' => $owned,
                'eligible' => !$owned,
                'eligibility_reason' => $owned ? 'purchased' : null,
                'window_ends_at' => null,
            ];
        }
        $removeAds = $monetization['remove_ads'];
        $offers[] = [
            'id' => 'remove_ads',
            'title_ar' => (string)($titles['remove_ads'] ?? 'إزالة الإعلانات'),
            'price_coins' => (int)$removeAds['price_coins'],
            'grants' => [],
            'once_per_player' => true,
            'owned' => (bool)$removeAds['owned'],
            'eligible' => !$removeAds['owned'],
            'eligibility_reason' => $removeAds['owned'] ? 'purchased' : null,
            'window_ends_at' => null,
        ];
        $history = DB::table('ledger')->where('user_id', $uid)
            ->orderByDesc('created_at')->orderByDesc('id')->limit(25)
            ->get(['id', 'reference', 'delta', 'created_at'])
            ->map(fn ($r) => [
                'id' => $r->id,
                'reference' => $r->reference,
                'delta' => Json::read($r->delta),
                'created_at' => $r->created_at,
            ])->values()->all();
        return [
            'enabled' => $this->enabled(),
            'real_money_purchases' => false,
            'currency_note_ar' => 'الأسعار بالعملات المكتسبة داخل اللعبة',
            'offers' => $offers,
            'piggy' => $monetization['piggy'],
            'remove_ads' => $removeAds,
            'comeback' => $monetization['comeback'],
            'wallet' => $this->wallet->balance($uid),
            'wallet_history' => $history,
            'server_time' => now('UTC')->toIso8601String(),
        ];
    }

    // ---- Achievements ---------------------------------------------------
    /** Authoritative progress metrics; the only inputs achievements use. */
    public function metrics(int $uid): array {
        $progress = DB::table('progress')->where('user_id', $uid);
        return [
            'levels_completed' => (clone $progress)->count(),
            'stars' => (int)(clone $progress)->sum('best_stars'),
            'perfect_levels' => (clone $progress)->where('best_stars', 3)->count(),
            'attempts_completed' => DB::table('attempts')->where('user_id', $uid)
                ->where('state', 'completed')->count(),
            'lifetime_coins' => $this->wallet->earnedCoins($uid),
            'daily_claims' => DB::table('claims')->where('user_id', $uid)
                ->where('type', 'daily')->count(),
            'missions_claimed' => DB::table('claims')->where('user_id', $uid)
                ->where('type', 'mission')->count(),
            'wheel_spins' => DB::table('claims')->where('user_id', $uid)
                ->where('type', 'wheel_spin')->count(),
            'friends' => DB::table('friendships')
                ->where('user_low', $uid)->orWhere('user_high', $uid)->count(),
        ];
    }

    public function achievements(int $uid): array {
        $cfg = $this->config();
        $metrics = $this->metrics($uid);
        $claimed = array_fill_keys(DB::table('claims')->where('user_id', $uid)
            ->where('type', 'achievement_reward')->pluck('reference')->all(), true);
        $rows = [];
        foreach ((array)($cfg['achievements'] ?? []) as $def) {
            if (!is_array($def) || empty($def['id'])) continue;
            $target = max(1, (int)($def['target'] ?? 1));
            $progress = (int)($metrics[(string)($def['metric'] ?? '')] ?? 0);
            $isClaimed = isset($claimed[(string)$def['id']]);
            $rows[] = [
                'id' => (string)$def['id'],
                'title_ar' => (string)($def['title_ar'] ?? $def['id']),
                'description_ar' => (string)($def['description_ar'] ?? ''),
                'glyph' => (string)($def['glyph'] ?? 'trophy'),
                'rarity' => (string)($def['rarity'] ?? 'common'),
                'metric' => (string)($def['metric'] ?? ''),
                'progress' => $progress,
                'target' => $target,
                'reward_coins' => max(0, (int)($def['reward_coins'] ?? 0)),
                'claimed' => $isClaimed,
                'claimable' => !$isClaimed && $progress >= $target,
            ];
        }
        return [
            'enabled' => $this->enabled(),
            'achievements' => $rows,
            'claimable_count' => count(array_filter($rows, fn ($r) => $r['claimable'])),
            'wallet' => $this->wallet->balance($uid),
        ];
    }

    /** Claim once, ever: claims unique key + wallet reference agree. */
    public function claimAchievement(int $uid, string $id): array {
        $this->assertEnabled();
        return DB::transaction(function () use ($uid, $id) {
            DB::table('users')->where('id', $uid)->lockForUpdate()->first();
            $row = collect($this->achievements($uid)['achievements'])
                ->firstWhere('id', $id);
            if (!$row) Json::fail('achievement_not_found', 404);
            if ($row['claimed']) Json::fail('achievement_already_claimed', 409);
            if (!$row['claimable']) Json::fail('achievement_not_eligible', 409, [
                'progress' => $row['progress'], 'target' => $row['target'],
            ]);
            $wallet = $this->wallet->balance($uid);
            if ($row['reward_coins'] > 0) {
                $wallet = $this->wallet->change($uid, 'achievement:' . $id,
                    ['coins' => $row['reward_coins']],
                    ['reward' => 'achievement', 'achievement' => $id]);
            }
            DB::table('claims')->insertOrIgnore([
                'user_id' => $uid, 'type' => 'achievement_reward',
                'reference' => $id,
                'payload' => Json::encode(['reward_coins' => $row['reward_coins']]),
                'created_at' => now(),
            ]);
            // Keep the legacy badge claim in step for old screens.
            DB::table('claims')->insertOrIgnore([
                'user_id' => $uid, 'type' => 'achievement',
                'reference' => $id, 'created_at' => now(),
            ]);
            return ['achievement' => $id, 'granted_coins' => $row['reward_coins'],
                'wallet' => $wallet] + $this->achievements($uid);
        }, 3);
    }

    // ---- Events / season ------------------------------------------------
    private function seasonWindow(?CarbonImmutable $at = null): array {
        $now = $at ?? CarbonImmutable::now('UTC');
        $start = $now->startOfWeek(CarbonImmutable::MONDAY)->startOfDay();
        return [$start, $start->addWeek(), 'season-' . $start->toDateString()];
    }

    public function seasonState(int $uid): array {
        $cfg = $this->config();
        [$start, $end, $seasonId] = $this->seasonWindow();
        $perCompletion = $this->intKnob($cfg, 'season.xp_per_completion', 10, 0, 1000);
        $perStar = $this->intKnob($cfg, 'season.xp_per_star', 5, 0, 1000);
        $attempts = DB::table('attempts')->where('user_id', $uid)
            ->where('state', 'completed')
            ->where('completed_at', '>=', $start)->where('completed_at', '<', $end);
        $xp = (clone $attempts)->count() * $perCompletion
            + (int)(clone $attempts)->sum('rating') * $perStar;
        $premium = DB::table('player_entitlements')->where('user_id', $uid)
            ->where('entitlement', 'season_premium:' . $seasonId)->exists();
        $claimed = array_fill_keys(DB::table('claims')->where('user_id', $uid)
            ->where('type', 'season_reward')
            ->where('reference', 'like', $seasonId . ':%')
            ->pluck('reference')->all(), true);
        $tiers = [];
        foreach ((array)data_get($cfg, 'season.tiers', []) as $tier) {
            if (!is_array($tier) || !isset($tier['tier'])) continue;
            $n = (int)$tier['tier'];
            $tiers[] = [
                'tier' => $n,
                'xp_required' => max(0, (int)($tier['xp_required'] ?? 0)),
                'free_reward' => (array)($tier['free'] ?? []),
                'premium_reward' => (array)($tier['premium'] ?? []),
                'free_claimed' => isset($claimed["$seasonId:$n:free"]),
                'premium_claimed' => isset($claimed["$seasonId:$n:premium"]),
            ];
        }
        return [
            'id' => $seasonId,
            'title_ar' => (string)data_get($cfg, 'season.title_ar', 'موسم الأسبوع'),
            'starts_at' => $start->toIso8601String(),
            'ends_at' => $end->toIso8601String(),
            'xp' => $xp,
            'premium_owned' => $premium,
            'premium_price_coins' => $this->intKnob(
                $cfg, 'season.premium_price_coins', 1500, 0, 1000000),
            'tiers' => $tiers,
        ];
    }

    public function buySeasonPremium(int $uid, string $operation): array {
        $this->assertEnabled();
        return DB::transaction(function () use ($uid, $operation) {
            DB::table('users')->where('id', $uid)->lockForUpdate()->first();
            $season = $this->seasonState($uid);
            if ($season['premium_owned']) Json::fail('already_purchased', 409);
            $wallet = $this->wallet->change($uid, 'purchase:' . $operation,
                ['coins' => -$season['premium_price_coins']],
                ['offer' => 'season_premium', 'season' => $season['id'],
                 'price_coins' => $season['premium_price_coins']]);
            DB::table('player_entitlements')->insertOrIgnore([
                'user_id' => $uid,
                'entitlement' => 'season_premium:' . $season['id'],
                'source' => 'purchase:' . $operation, 'granted_at' => now(),
            ]);
            return ['wallet' => $wallet, 'season' => $this->seasonState($uid)];
        }, 3);
    }

    public function claimSeasonTier(int $uid, int $tier, bool $premium): array {
        $this->assertEnabled();
        return DB::transaction(function () use ($uid, $tier, $premium) {
            DB::table('users')->where('id', $uid)->lockForUpdate()->first();
            $season = $this->seasonState($uid);
            $row = collect($season['tiers'])->firstWhere('tier', $tier);
            if (!$row) Json::fail('season_tier_not_found', 404);
            if ($premium && !$season['premium_owned']) {
                Json::fail('season_premium_required', 409);
            }
            if ($season['xp'] < $row['xp_required']) {
                Json::fail('season_tier_locked', 409, [
                    'xp' => $season['xp'], 'xp_required' => $row['xp_required'],
                ]);
            }
            $track = $premium ? 'premium' : 'free';
            if ($row[$track . '_claimed']) Json::fail('season_reward_already_claimed', 409);
            $reward = [];
            foreach ((array)$row[$track . '_reward'] as $resource => $amount) {
                if (in_array($resource, Wallet::RESOURCES, true) && (int)$amount > 0) {
                    $reward[$resource] = (int)$amount;
                }
            }
            $reference = $season['id'] . ":$tier:$track";
            $wallet = $reward
                ? $this->wallet->change($uid, 'season:' . $reference, $reward,
                    ['reward' => 'season_tier', 'season' => $season['id'],
                     'tier' => $tier, 'track' => $track])
                : $this->wallet->balance($uid);
            DB::table('claims')->insertOrIgnore([
                'user_id' => $uid, 'type' => 'season_reward',
                'reference' => $reference,
                'payload' => Json::encode(['reward' => $reward]),
                'created_at' => now(),
            ]);
            return ['granted' => $reward, 'wallet' => $wallet,
                'season' => $this->seasonState($uid)];
        }, 3);
    }

    /** Weekend window (Fri 00:00 UTC -> Sun 00:00 UTC) containing $at. */
    private function weekendWindow(CarbonImmutable $at): array {
        $friday = $at->startOfDay();
        while ($friday->dayOfWeek !== CarbonImmutable::FRIDAY) {
            $friday = $friday->subDay();
        }
        return [$friday, $friday->addDays(2)];
    }

    public function claimWeekendBonus(int $uid): array {
        $this->assertEnabled();
        $cfg = $this->config();
        if (!data_get($cfg, 'events.weekend_enabled', true)) {
            Json::fail('event_disabled', 409);
        }
        return DB::transaction(function () use ($uid, $cfg) {
            DB::table('users')->where('id', $uid)->lockForUpdate()->first();
            $now = CarbonImmutable::now('UTC');
            [$start, $end] = $this->weekendWindow($now);
            if ($now->gte($end)) Json::fail('event_not_live', 409, [
                'starts_at' => $start->addWeek()->toIso8601String(),
            ]);
            $reference = 'weekend-' . $start->toDateString();
            if (DB::table('claims')->where('user_id', $uid)
                ->where('type', 'event_reward')->where('reference', $reference)
                ->exists()) {
                Json::fail('event_already_claimed', 409);
            }
            $coins = $this->intKnob($cfg, 'events.weekend_reward_coins', 100, 0, 100000);
            $wallet = $coins > 0
                ? $this->wallet->change($uid, 'event:' . $reference,
                    ['coins' => $coins], ['reward' => 'weekend_bonus'])
                : $this->wallet->balance($uid);
            DB::table('claims')->insertOrIgnore([
                'user_id' => $uid, 'type' => 'event_reward',
                'reference' => $reference,
                'payload' => Json::encode(['reward_coins' => $coins]),
                'created_at' => now(),
            ]);
            return ['granted_coins' => $coins, 'wallet' => $wallet,
                'events' => $this->events($uid)['events']];
        }, 3);
    }

    /** Deterministic calendar: real daily challenge, season, weekend. */
    public function events(int $uid): array {
        $cfg = $this->config();
        $now = CarbonImmutable::now('UTC');
        $weeks = $this->intKnob($cfg, 'events.calendar_weeks_ahead', 4, 1, 12);
        $events = [];
        if (data_get($cfg, 'events.daily_enabled', true)) {
            for ($i = -1; $i < $weeks * 7; $i++) {
                $day = $now->startOfDay()->addDays($i);
                $events[] = [
                    'id' => 'daily-' . $day->toDateString(),
                    'kind' => 'daily',
                    'title_ar' => 'تحدي اليوم',
                    'subtitle_ar' => 'مرحلة جديدة كل يوم',
                    'reward_label_ar' => '',
                    'starts_at' => $day->toIso8601String(),
                    'ends_at' => $day->addDay()->toIso8601String(),
                    'claimable' => false,
                ];
            }
        }
        $season = $this->seasonState($uid);
        if (data_get($cfg, 'events.season_enabled', true)) {
            for ($w = 0; $w < $weeks; $w++) {
                [$start, $end, $id] = $this->seasonWindow($now->addWeeks($w));
                $events[] = [
                    'id' => $id, 'kind' => 'season',
                    'title_ar' => $season['title_ar'],
                    'subtitle_ar' => 'اجمع نقاط الموسم وافتح المستويات',
                    'reward_label_ar' => 'مكافآت مستويات الموسم',
                    'starts_at' => $start->toIso8601String(),
                    'ends_at' => $end->toIso8601String(),
                    'claimable' => false,
                ];
            }
        }
        if (data_get($cfg, 'events.weekend_enabled', true)) {
            $coins = $this->intKnob($cfg, 'events.weekend_reward_coins', 100, 0, 100000);
            for ($w = 0; $w < $weeks; $w++) {
                [$start, $end] = $this->weekendWindow($now->addWeeks($w));
                $live = $now->gte($start) && $now->lt($end);
                $claimed = $live && DB::table('claims')->where('user_id', $uid)
                    ->where('type', 'event_reward')
                    ->where('reference', 'weekend-' . $start->toDateString())
                    ->exists();
                $events[] = [
                    'id' => 'weekend-' . $start->toDateString(),
                    'kind' => 'limited',
                    'title_ar' => (string)data_get(
                        $cfg, 'events.weekend_title_ar', 'مكافأة نهاية الأسبوع'),
                    'subtitle_ar' => 'هدية أسبوعية للاعبين النشطين',
                    'reward_label_ar' => $coins . ' عملة',
                    'starts_at' => $start->toIso8601String(),
                    'ends_at' => $end->toIso8601String(),
                    'claimable' => $live && !$claimed,
                    'claimed' => $claimed,
                ];
            }
        }
        usort($events, fn ($a, $b) => strcmp($a['starts_at'], $b['starts_at']));
        return [
            'enabled' => $this->enabled(),
            'server_time' => $now->toIso8601String(),
            'events' => $events,
            'season' => $season,
        ];
    }

    // ---- Social summary + gifts -----------------------------------------
    public function socialSummary(object $player): array {
        $uid = (int)$player->id;
        // Friends Arena requires a verified account; guests get an
        // honest empty summary (league still renders) instead of a 403
        // the hub cannot explain.
        if (!empty($player->is_guest) || empty($player->email_verified_at)) {
            $cfg = $this->config();
            $league = app(Game::class)->leaderboard($uid);
            return [
                'enabled' => $this->enabled(),
                'requires_verified_account' => true,
                'me' => null, 'friends' => [], 'requests' => [],
                'sent_request_count' => 0, 'gifts' => [],
                'gift_coins' => $this->intKnob($cfg, 'gifts.coins', 25, 0, 10000),
                'gifts_sent_today' => 0,
                'gift_daily_send_cap' => $this->intKnob(
                    $cfg, 'gifts.daily_send_cap', 10, 0, 100),
                'challenges' => [], 'club' => null,
                'league' => [
                    'name_ar' => (string)data_get(
                        $cfg, 'league.name_ar', 'دوري الأسبوع'),
                    'promotion_count' => $this->intKnob(
                        $cfg, 'league.promotion_count', 5, 0, 50),
                    'demotion_count' => $this->intKnob(
                        $cfg, 'league.demotion_count', 5, 0, 50),
                    'starts_at' => $league['starts_at'] ?? null,
                    'ends_at' => $league['ends_at'] ?? null,
                    'rows' => $league['rows'] ?? [],
                    'me' => $league['me'] ?? null,
                ],
                'badge_count' => 0,
            ];
        }
        $arena = app(FriendsArena::class);
        $friends = $arena->friends($player);
        $challenges = $arena->challenges($player)['challenges'] ?? [];
        $league = app(Game::class)->leaderboard($uid);
        $cfg = $this->config();
        $giftCoins = $this->intKnob($cfg, 'gifts.coins', 25, 0, 10000);
        $today = now('UTC')->toDateString();
        $sentToday = Schema::hasTable('social_gifts')
            ? DB::table('social_gifts')->where('sender_id', $uid)
                ->where('gift_day', $today)->get(['recipient_id'])
            : collect();
        $sentTo = array_fill_keys($sentToday->pluck('recipient_id')->all(), true);
        $friendRows = [];
        foreach ((array)($friends['friends'] ?? []) as $friend) {
            $friendRows[] = $friend + [
                'gift_sent_today' => isset($sentTo[(int)($friend['player_id'] ?? 0)]),
                'next_gift_at' => isset($sentTo[(int)($friend['player_id'] ?? 0)])
                    ? now('UTC')->addDay()->startOfDay()->toIso8601String() : null,
            ];
        }
        $gifts = [];
        if (Schema::hasTable('social_gifts')) {
            $gifts = DB::table('social_gifts')->where('recipient_id', $uid)
                ->where('expires_at', '>', now())
                ->orderByDesc('created_at')->limit(50)->get()
                ->map(function ($g) {
                    $sender = DB::table('users')->where('id', $g->sender_id)
                        ->value('name');
                    return [
                        'id' => $g->id,
                        'sender_id' => (int)$g->sender_id,
                        'sender_name' => (string)($sender ?? 'لاعب'),
                        'coins' => (int)$g->coins,
                        'claimed' => $g->claimed_at !== null,
                        'created_at' => $g->created_at,
                        'expires_at' => $g->expires_at,
                    ];
                })->values()->all();
        }
        return [
            'enabled' => $this->enabled(),
            'me' => $arena->me($player),
            'friends' => $friendRows,
            'requests' => $friends['requests'] ?? [],
            'sent_request_count' => $friends['sent_count'] ?? 0,
            'gifts' => $gifts,
            'gift_coins' => $giftCoins,
            'gifts_sent_today' => count($sentToday),
            'gift_daily_send_cap' => $this->intKnob($cfg, 'gifts.daily_send_cap', 10, 0, 100),
            'challenges' => $challenges,
            // No club system exists yet; null renders the honest empty
            // state instead of invented members.
            'club' => null,
            'league' => [
                'name_ar' => (string)data_get($cfg, 'league.name_ar', 'دوري الأسبوع'),
                'promotion_count' => $this->intKnob($cfg, 'league.promotion_count', 5, 0, 50),
                'demotion_count' => $this->intKnob($cfg, 'league.demotion_count', 5, 0, 50),
                'starts_at' => $league['starts_at'] ?? null,
                'ends_at' => $league['ends_at'] ?? null,
                'rows' => $league['rows'] ?? [],
                'me' => $league['me'] ?? null,
            ],
            'badge_count' => count(array_filter($gifts, fn ($g) => !$g['claimed']))
                + count(array_filter($challenges, fn ($c) =>
                    ($c['state'] ?? '') === 'pending'
                    && (int)($c['opponent_id'] ?? 0) === $uid)),
        ];
    }

    public function sendGift(object $player, int $recipientId): array {
        $this->assertEnabled();
        $uid = (int)$player->id;
        if ($recipientId === $uid) Json::fail('gift_self_not_allowed', 422);
        $cfg = $this->config();
        return DB::transaction(function () use ($uid, $recipientId, $cfg) {
            DB::table('users')->where('id', $uid)->lockForUpdate()->first();
            [$low, $high] = $uid < $recipientId ? [$uid, $recipientId]
                : [$recipientId, $uid];
            $friends = DB::table('friendships')->where('user_low', $low)
                ->where('user_high', $high)->exists();
            if (!$friends) Json::fail('friendship_required', 403);
            $today = now('UTC')->toDateString();
            $cap = $this->intKnob($cfg, 'gifts.daily_send_cap', 10, 0, 100);
            $sent = DB::table('social_gifts')->where('sender_id', $uid)
                ->where('gift_day', $today)->count();
            if ($sent >= $cap) Json::fail('gift_daily_cap_reached', 409);
            $coins = $this->intKnob($cfg, 'gifts.coins', 25, 0, 10000);
            $expiryDays = $this->intKnob($cfg, 'gifts.expiry_days', 7, 1, 60);
            $id = (string)Str::uuid();
            $inserted = DB::table('social_gifts')->insertOrIgnore([
                'id' => $id, 'sender_id' => $uid, 'recipient_id' => $recipientId,
                'coins' => $coins, 'gift_day' => $today,
                'expires_at' => now()->addDays($expiryDays),
                'created_at' => now(), 'updated_at' => now(),
            ]);
            if (!$inserted) Json::fail('gift_already_sent_today', 409);
            return ['gift_id' => $id, 'coins' => $coins,
                'recipient_id' => $recipientId,
                'gifts_sent_today' => $sent + 1];
        }, 3);
    }

    public function claimGift(object $player, string $giftId): array {
        $this->assertEnabled();
        $uid = (int)$player->id;
        return DB::transaction(function () use ($uid, $giftId) {
            DB::table('users')->where('id', $uid)->lockForUpdate()->first();
            $gift = DB::table('social_gifts')->where('id', $giftId)
                ->where('recipient_id', $uid)->lockForUpdate()->first();
            if (!$gift) Json::fail('gift_not_found', 404);
            if ($gift->claimed_at) Json::fail('gift_already_claimed', 409);
            if (CarbonImmutable::parse($gift->expires_at)->isPast()) {
                Json::fail('gift_expired', 409);
            }
            $wallet = (int)$gift->coins > 0
                ? $this->wallet->change($uid, 'gift:' . $giftId,
                    ['coins' => (int)$gift->coins],
                    ['reward' => 'social_gift', 'sender_id' => (int)$gift->sender_id])
                : $this->wallet->balance($uid);
            DB::table('social_gifts')->where('id', $giftId)
                ->update(['claimed_at' => now(), 'updated_at' => now()]);
            return ['gift_id' => $giftId, 'granted_coins' => (int)$gift->coins,
                'wallet' => $wallet];
        }, 3);
    }

    // ---- Retention hub ----------------------------------------------------
    /** One read for the retention screen; each subsystem stays authority. */
    public function retention(int $uid): array {
        $daily = app(Rewards::class)->daily($uid);
        $wheel = app(Wheel::class)->state($uid);
        $missions = app(Rewards::class)->missionProjection($uid);
        $challenge = app(DailyChallenge::class)->state($uid);
        $achievements = $this->achievements($uid);
        $events = $this->events($uid);
        $claimableMissions = count(array_filter($missions, fn ($m) =>
            ($m['eligible'] ?? false) && !($m['claimed'] ?? false)));
        return [
            'enabled' => $this->enabled(),
            'server_time' => now('UTC')->toIso8601String(),
            'daily_reward' => $daily,
            'wheel' => $wheel,
            'missions' => $missions,
            'missions_claimable' => $claimableMissions,
            'daily_challenge' => $challenge,
            'achievements_claimable' => $achievements['claimable_count'],
            'season' => $events['season'],
            'weekend_claimable' => count(array_filter($events['events'],
                fn ($e) => $e['claimable'] ?? false)) > 0,
            'badge_count' => $claimableMissions
                + $achievements['claimable_count']
                + (!($daily['claimed_today'] ?? true) ? 1 : 0)
                + (($wheel['free_spin_available'] ?? false) ? 1 : 0)
                + count((array)($challenge['pending_claim_dates'] ?? [])),
            'wallet' => $this->wallet->balance($uid),
        ];
    }
}
