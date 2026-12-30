<?php
namespace Tests\Feature;
use App\Services\{Identity, Wallet};
use Carbon\CarbonImmutable;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Tests\TestCase;

/** Mega-UI server data: catalog, achievements, season, gifts, retention. */
final class ServerDataTest extends TestCase {
    use RefreshDatabase;
    protected function setUp(): void {
        parent::setUp(); $this->seed(DatabaseSeeder::class);
        // Wednesday: season live, weekend bonus not yet live.
        $this->travelTo(CarbonImmutable::parse('2026-12-30T12:00:00Z'));
    }
    private function guest(): array {
        return $this->postJson('/api/v1/auth/guest',
            ['device_name' => 'ServerData QA', 'platform' => 'android',
             'device_id' => (string)Str::uuid()])->assertCreated()->json();
    }
    private function verified(string $name): array {
        $result = app(Identity::class)->guest([
            'device_name' => 'ServerData QA', 'platform' => 'android',
            'device_id' => (string)Str::uuid()]);
        DB::table('users')->where('id', $result['player']['id'])->update([
            'name' => $name, 'is_guest' => false,
            'email_verified_at' => now(), 'status' => 'active']);
        return $result;
    }
    private function headers(array $u, ?string $key = null): array {
        return ['Authorization' => 'Bearer ' . $u['access_token'],
                'Idempotency-Key' => $key ?? (string)Str::uuid()];
    }
    private function completeLevel(int $uid, int $stars = 3): void {
        $level = DB::table('levels')->first();
        DB::table('progress')->insertOrIgnore([
            'user_id' => $uid, 'level_id' => $level->id,
            'best_stars' => $stars, 'best_elapsed_ms' => 60000,
            'first_completed_at' => now(),
            'created_at' => now(), 'updated_at' => now(),
        ]);
    }

    public function test_shop_catalog_is_real_offers_with_server_prices(): void {
        $u = $this->guest(); $uid = $u['player']['id'];
        $catalog = $this->getJson('/api/v1/shop/catalog', $this->headers($u))
            ->assertOk()->assertJsonPath('real_money_purchases', false)->json();
        $ids = array_column($catalog['offers'], 'id');
        $this->assertContains('hint_pack', $ids);
        $this->assertContains('starter_pack', $ids);
        $this->assertContains('remove_ads', $ids);
        $hint = collect($catalog['offers'])->firstWhere('id', 'hint_pack');
        $this->assertSame(100, $hint['price_coins']); // approved rules price
        $this->assertSame(['hints' => 1], $hint['grants']);
        $this->assertArrayHasKey('piggy', $catalog);
        $this->assertArrayHasKey('wallet_history', $catalog);
        // Buying through the existing purchase endpoint charges that price.
        $before = app(Wallet::class)->balance($uid);
        $this->postJson('/api/v1/shop/purchases', ['offer_id' => 'hint_pack'],
            $this->headers($u))->assertOk();
        $after = app(Wallet::class)->balance($uid);
        $this->assertSame($before['coins'] - 100, $after['coins']);
        $this->assertSame($before['hints'] + 1, $after['hints']);
    }

    public function test_cosmetic_sinks_are_one_time_coin_purchases(): void {
        $u = $this->guest(); $uid = $u['player']['id'];
        $catalog = $this->getJson('/api/v1/shop/catalog', $this->headers($u))
            ->assertOk()->json();
        $cosmetics = collect($catalog['offers'])
            ->where('cosmetic', true)->values();
        $this->assertSame([2000, 3500, 5000, 8000],
            $cosmetics->pluck('price_coins')->all());
        $this->assertTrue($cosmetics->every(
            fn ($o) => $o['once_per_player'] && !$o['owned'] && $o['eligible']));
        // Insufficient balance: clean conflict, no ownership, no charge.
        $this->postJson('/api/v1/shop/purchases',
            ['offer_id' => 'cosmetic_village_lanterns'], $this->headers($u))
            ->assertConflict();
        $this->assertSame(300, app(Wallet::class)->balance($uid)['coins']);
        app(Wallet::class)->change($uid, 'test:fund-cosmetic', ['coins' => 5000]);
        $this->postJson('/api/v1/shop/purchases',
            ['offer_id' => 'cosmetic_village_lanterns'], $this->headers($u))
            ->assertOk()->assertJsonPath('owned', true)
            ->assertJsonPath('wallet.coins', 3300);
        // Second purchase under a new operation key never re-charges.
        $this->postJson('/api/v1/shop/purchases',
            ['offer_id' => 'cosmetic_village_lanterns'], $this->headers($u))
            ->assertConflict()->assertJsonPath('error', 'already_purchased');
        $this->assertSame(3300, app(Wallet::class)->balance($uid)['coins']);
        $catalog = $this->getJson('/api/v1/shop/catalog', $this->headers($u))
            ->assertOk()->json();
        $owned = collect($catalog['offers'])
            ->firstWhere('id', 'cosmetic_village_lanterns');
        $this->assertTrue($owned['owned']);
        $this->assertFalse($owned['eligible']);
    }

    public function test_achievement_progress_and_claim_pays_once(): void {
        $u = $this->guest(); $uid = $u['player']['id'];
        $rows = $this->getJson('/api/v1/achievements', $this->headers($u))
            ->assertOk()->json('achievements');
        $first = collect($rows)->firstWhere('id', 'first_steps');
        $this->assertSame(0, $first['progress']);
        $this->assertFalse($first['claimable']);
        $this->postJson('/api/v1/achievements/first_steps/claim', [],
            $this->headers($u))->assertConflict()
            ->assertJsonPath('error', 'achievement_not_eligible');

        $this->completeLevel($uid);
        $rows = $this->getJson('/api/v1/achievements', $this->headers($u))
            ->assertOk()->json('achievements');
        $first = collect($rows)->firstWhere('id', 'first_steps');
        $this->assertTrue($first['claimable']);
        $before = app(Wallet::class)->balance($uid)['coins'];
        $key = (string)Str::uuid();
        $this->postJson('/api/v1/achievements/first_steps/claim', [],
            $this->headers($u, $key))->assertOk()
            ->assertJsonPath('granted_coins', 50);
        // Same key replays, new key conflicts: paid exactly once either way.
        $this->postJson('/api/v1/achievements/first_steps/claim', [],
            $this->headers($u, $key))->assertOk();
        $this->postJson('/api/v1/achievements/first_steps/claim', [],
            $this->headers($u))->assertConflict()
            ->assertJsonPath('error', 'achievement_already_claimed');
        $this->assertSame($before + 50,
            app(Wallet::class)->balance($uid)['coins']);
        $this->postJson('/api/v1/achievements/nope/claim', [],
            $this->headers($u))->assertNotFound();
    }

    public function test_events_calendar_season_xp_and_tier_claims(): void {
        $u = $this->guest(); $uid = $u['player']['id'];
        $payload = $this->getJson('/api/v1/events', $this->headers($u))
            ->assertOk()->json();
        $kinds = array_unique(array_column($payload['events'], 'kind'));
        $this->assertContains('daily', $kinds);
        $this->assertContains('season', $kinds);
        $this->assertContains('limited', $kinds);
        $this->assertSame(0, $payload['season']['xp']);
        $this->assertFalse($payload['season']['premium_owned']);

        // Two 3-star completions this week: 2*10 + 6*5 = 50 XP.
        foreach (range(1, 2) as $i) {
            DB::table('attempts')->insert([
                'id' => (string)Str::uuid(), 'user_id' => $uid,
                'level_id' => 'level_x', 'revision_id' => (string)Str::uuid(),
                'state' => 'completed', 'snapshot' => '{}',
                'rating' => 3, 'completed_at' => now(),
                'created_at' => now(), 'updated_at' => now(),
            ]);
        }
        $season = $this->getJson('/api/v1/events', $this->headers($u))
            ->assertOk()->json('season');
        $this->assertSame(50, $season['xp']);

        $before = app(Wallet::class)->balance($uid)['coins'];
        $this->postJson('/api/v1/events/season/claim',
            ['tier' => 1, 'premium' => false], $this->headers($u))
            ->assertOk()->assertJsonPath('granted.coins', 50);
        $this->postJson('/api/v1/events/season/claim',
            ['tier' => 1, 'premium' => false], $this->headers($u))
            ->assertConflict()
            ->assertJsonPath('error', 'season_reward_already_claimed');
        // Premium track is locked until bought with earned coins.
        $this->postJson('/api/v1/events/season/claim',
            ['tier' => 1, 'premium' => true], $this->headers($u))
            ->assertConflict()
            ->assertJsonPath('error', 'season_premium_required');
        app(Wallet::class)->change($uid, 'test:fund', ['coins' => 5000]);
        $this->postJson('/api/v1/events/season/premium', [],
            $this->headers($u))->assertOk()
            ->assertJsonPath('season.premium_owned', true);
        $this->postJson('/api/v1/events/season/premium', [],
            $this->headers($u))->assertConflict();
        $this->postJson('/api/v1/events/season/claim',
            ['tier' => 1, 'premium' => true], $this->headers($u))
            ->assertOk()->assertJsonPath('granted.coins', 150);
        // Locked tier (needs 300 XP) refuses cleanly.
        $this->postJson('/api/v1/events/season/claim',
            ['tier' => 5, 'premium' => false], $this->headers($u))
            ->assertConflict()->assertJsonPath('error', 'season_tier_locked');
        $this->assertSame($before + 50 + 5000 - 1500 + 150,
            app(Wallet::class)->balance($uid)['coins']);
    }

    public function test_weekend_bonus_only_inside_window_and_once(): void {
        $u = $this->guest(); $uid = $u['player']['id'];
        // Wednesday: not live yet.
        $this->postJson('/api/v1/events/weekend/claim', [],
            $this->headers($u))->assertConflict()
            ->assertJsonPath('error', 'event_not_live');
        $this->travelTo(CarbonImmutable::parse('2027-01-01T12:00:00Z')); // Fri
        $before = app(Wallet::class)->balance($uid)['coins'];
        $this->postJson('/api/v1/events/weekend/claim', [],
            $this->headers($u))->assertOk()
            ->assertJsonPath('granted_coins', 100);
        $this->postJson('/api/v1/events/weekend/claim', [],
            $this->headers($u))->assertConflict()
            ->assertJsonPath('error', 'event_already_claimed');
        $this->assertSame($before + 100,
            app(Wallet::class)->balance($uid)['coins']);
    }

    public function test_social_summary_gifts_and_guest_state(): void {
        $guest = $this->guest();
        $this->getJson('/api/v1/social/summary', $this->headers($guest))
            ->assertOk()
            ->assertJsonPath('requires_verified_account', true)
            ->assertJsonPath('friends', [])
            ->assertJsonPath('club', null);

        $a = $this->verified('أحمد'); $b = $this->verified('سارة');
        $aId = $a['player']['id']; $bId = $b['player']['id'];
        // Not friends yet: gift refused.
        $this->postJson('/api/v1/social/gifts', ['recipient_id' => $bId],
            $this->headers($a))->assertForbidden();
        DB::table('friendships')->insert([
            'user_low' => min($aId, $bId), 'user_high' => max($aId, $bId),
            'created_at' => now(), 'updated_at' => now(),
        ]);
        $giftId = $this->postJson('/api/v1/social/gifts',
            ['recipient_id' => $bId], $this->headers($a))
            ->assertCreated()->json('gift_id');
        // One per friend per day, even with a fresh operation key.
        $this->postJson('/api/v1/social/gifts', ['recipient_id' => $bId],
            $this->headers($a))->assertConflict()
            ->assertJsonPath('error', 'gift_already_sent_today');

        $summary = $this->getJson('/api/v1/social/summary',
            $this->headers($b))->assertOk()->json();
        $this->assertCount(1, $summary['friends']);
        $this->assertCount(1, $summary['gifts']);
        $this->assertSame(25, $summary['gifts'][0]['coins']);
        $this->assertNull($summary['club']);

        $before = app(Wallet::class)->balance($bId)['coins'];
        $this->postJson("/api/v1/social/gifts/$giftId/claim", [],
            $this->headers($b))->assertOk()
            ->assertJsonPath('granted_coins', 25);
        $this->postJson("/api/v1/social/gifts/$giftId/claim", [],
            $this->headers($b))->assertConflict()
            ->assertJsonPath('error', 'gift_already_claimed');
        // Sender cannot claim their own gift.
        $this->postJson("/api/v1/social/gifts/$giftId/claim", [],
            $this->headers($a))->assertNotFound();
        $this->assertSame($before + 25,
            app(Wallet::class)->balance($bId)['coins']);
    }

    public function test_retention_hub_aggregates_server_state(): void {
        $u = $this->guest(); $uid = $u['player']['id'];
        $this->completeLevel($uid);
        $payload = $this->getJson('/api/v1/retention', $this->headers($u))
            ->assertOk()->json();
        $this->assertFalse($payload['daily_reward']['claimed_today']);
        $this->assertTrue($payload['wheel']['free_spin_available']);
        $this->assertArrayHasKey('missions', $payload);
        $this->assertArrayHasKey('daily_challenge', $payload);
        // first_steps + perfect_solver are claimable after a 3-star clear.
        $this->assertGreaterThanOrEqualTo(2,
            $payload['achievements_claimable']);
        $this->assertGreaterThan(0, $payload['badge_count']);
        $this->assertFalse($payload['weekend_claimable']); // Wednesday
    }
}
