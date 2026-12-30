<?php
namespace Tests\Feature;
use App\Services\{Monetization, Settings, Wallet};
use Carbon\CarbonImmutable;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Tests\TestCase;

/** Fair monetization: piggy, starter timing, remove-ads, caps, A/B, comeback. */
final class MonetizationTest extends TestCase {
    use RefreshDatabase;
    protected function setUp(): void {
        parent::setUp(); $this->seed(DatabaseSeeder::class);
        $this->travelTo(CarbonImmutable::parse('2026-12-30T12:00:00Z'));
    }
    private function guest(): array {
        return $this->postJson('/api/v1/auth/guest',
            ['device_name' => 'Monetization QA', 'platform' => 'android',
             'device_id' => (string)Str::uuid()])->assertCreated()->json();
    }
    private function headers(array $u, ?string $key = null): array {
        return ['Authorization' => 'Bearer ' . $u['access_token'],
                'Idempotency-Key' => $key ?? (string)Str::uuid()];
    }
    private function completeFirstLevel(int $uid): void {
        $level = DB::table('levels')->first();
        DB::table('progress')->insertOrIgnore([
            'user_id' => $uid, 'level_id' => $level->id, 'best_stars' => 3,
            'best_elapsed_ms' => 60000, 'first_completed_at' => now(),
            'created_at' => now(), 'updated_at' => now(),
        ]);
    }

    public function test_piggy_accrues_idempotently_clamps_and_breaks_once(): void {
        $u = $this->guest(); $uid = $u['player']['id'];
        $m = app(Monetization::class);
        $m->accruePiggy($uid, 'first:level_x', 500);   // 10% = 50
        $m->accruePiggy($uid, 'first:level_x', 500);   // retry: no double-save
        $this->assertSame(50, $m->piggyState($uid)['stored_coins']);
        // Below min break: clean 409, nothing granted.
        $this->postJson('/api/v1/monetization/piggy/break', [], $this->headers($u))
            ->assertConflict()->assertJsonPath('error', 'piggy_below_min_break');
        for ($i = 0; $i < 30; $i++) $m->accruePiggy($uid, "repeat:attempt_$i", 500);
        $state = $m->piggyState($uid);
        $this->assertSame($state['capacity'], $state['stored_coins']); // clamped
        $before = app(Wallet::class)->balance($uid)['coins'];
        $key = (string)Str::uuid();
        $this->postJson('/api/v1/monetization/piggy/break', [], $this->headers($u, $key))
            ->assertOk()->assertJsonPath('granted_coins', $state['capacity']);
        // Same operation key replays; a new key finds an empty new cycle.
        $this->postJson('/api/v1/monetization/piggy/break', [], $this->headers($u, $key))
            ->assertOk();
        $this->postJson('/api/v1/monetization/piggy/break', [], $this->headers($u))
            ->assertConflict();
        $this->assertSame($before + $state['capacity'],
            app(Wallet::class)->balance($uid)['coins']);
        $this->assertSame(0, $m->piggyState($uid)['stored_coins']);
        $this->assertSame(2, $m->piggyState($uid)['cycle']);
    }

    public function test_starter_timing_gate_variant_price_and_decline(): void {
        $u = $this->guest(); $uid = $u['player']['id'];
        // Before first completion the pack is not purchasable at all.
        $this->getJson('/api/v1/monetization/state', $this->headers($u))
            ->assertOk()->assertJsonPath('starter.eligible', false)
            ->assertJsonPath('starter.reason', 'awaiting_first_completion');
        $this->postJson('/api/v1/shop/purchases', ['offer_id' => 'starter_pack'],
            $this->headers($u))->assertConflict()
            ->assertJsonPath('error', 'starter_not_eligible');
        $this->completeFirstLevel($uid);
        $starter = app(Monetization::class)->starterState($uid);
        $this->assertTrue($starter['eligible']);
        $this->assertContains($starter['price_coins'], [350, 400]); // A/B variant
        app(Wallet::class)->change($uid, 'test:fund', ['coins' => 1000]);
        $before = app(Wallet::class)->balance($uid)['coins'];
        $this->postJson('/api/v1/shop/purchases', ['offer_id' => 'starter_pack'],
            $this->headers($u))->assertOk();
        $this->assertSame($before - $starter['price_coins'],
            app(Wallet::class)->balance($uid)['coins']);
        // Once per player, and expiry closes the window for everyone else.
        $this->postJson('/api/v1/shop/purchases', ['offer_id' => 'starter_pack'],
            $this->headers($u))->assertConflict();
        $u2 = $this->guest(); $this->completeFirstLevel($u2['player']['id']);
        $this->postJson('/api/v1/monetization/starter/decline', [], $this->headers($u2))
            ->assertOk()->assertJsonPath('starter.reason', 'declined');
        $u3 = $this->guest(); $this->completeFirstLevel($u3['player']['id']);
        DB::table('users')->where('id', $u3['player']['id'])
            ->update(['created_at' => now()->subDays(4)]);
        $this->assertSame('expired',
            app(Monetization::class)->starterState($u3['player']['id'])['reason']);
    }

    public function test_remove_ads_purchase_is_permanent_and_never_recharged(): void {
        $u = $this->guest(); $uid = $u['player']['id'];
        app(Wallet::class)->change($uid, 'test:fund', ['coins' => 10000]);
        $price = app(Monetization::class)->removeAdsState($uid)['price_coins'];
        $this->postJson('/api/v1/shop/purchases', ['offer_id' => 'remove_ads'],
            $this->headers($u))->assertOk()
            ->assertJsonPath('remove_ads.owned', true)
            ->assertJsonPath('remove_ads.removes', ['banner', 'interstitial'])
            ->assertJsonPath('remove_ads.keeps', ['rewarded_opt_in']);
        $balance = app(Wallet::class)->balance($uid)['coins'];
        $this->assertSame(10300 - $price, $balance);
        $this->postJson('/api/v1/shop/purchases', ['offer_id' => 'remove_ads'],
            $this->headers($u))->assertConflict()
            ->assertJsonPath('error', 'already_purchased');
        $this->assertSame($balance, app(Wallet::class)->balance($uid)['coins']);
        // Server refuses interstitials for owners outright.
        $this->postJson('/api/v1/ads/interstitial/authorize',
            ['attempt_id' => (string)Str::uuid()], $this->headers($u))
            ->assertOk()->assertJsonPath('eligible', false)
            ->assertJsonPath('reason', 'remove_ads_owned');
    }

    public function test_rewarded_caps_and_cooldown_are_server_enforced(): void {
        $u = $this->guest(); $uid = $u['player']['id'];
        app(Settings::class)->set('monetization', ['rewarded' => [
            'daily_cap' => 2, 'per_type_daily_cap' => 1, 'cooldown_seconds' => 60,
        ]]);
        $insert = fn (string $type, string $state, $at) => DB::table('reward_requests')->insert([
            'id' => (string)Str::uuid(), 'user_id' => $uid,
            'attempt_id' => (string)Str::uuid(), 'type' => $type, 'state' => $state,
            'ad_unit' => 'ca-app-pub-3218037275900725/0123456789',
            'expires_at' => now()->addDay(), 'created_at' => $at, 'updated_at' => $at,
        ]);
        $m = app(Monetization::class);
        $m->assertRewardedAllowed($uid, 'hint'); // clean slate passes
        $insert('hint', 'granted', now());
        try { $m->assertRewardedAllowed($uid, 'hint'); $this->fail('per-type cap'); }
        catch (\Illuminate\Http\Exceptions\HttpResponseException $e) {
            $this->assertSame(409, $e->getResponse()->getStatusCode());
        }
        $insert('shuffle', 'pending', now()); // live pending counts too
        try { $m->assertRewardedAllowed($uid, 'extra_time'); $this->fail('daily cap'); }
        catch (\Illuminate\Http\Exceptions\HttpResponseException $e) {
            $this->assertSame(409, $e->getResponse()->getStatusCode());
        }
        // Progression-gated types stay reachable past the caps: offline
        // download needs 35 verified ads and skip needs up to 16, both
        // above daily_cap=2/per_type=1 here.
        $m->assertRewardedAllowed($uid, 'offline_download');
        $m->assertRewardedAllowed($uid, 'skip_level');
        // Cooldown alone (caps lifted) blocks same type, not other types.
        app(Settings::class)->set('monetization', ['rewarded' => [
            'daily_cap' => 30, 'per_type_daily_cap' => 12, 'cooldown_seconds' => 60,
        ]]);
        try { $m->assertRewardedAllowed($uid, 'hint'); $this->fail('cooldown'); }
        catch (\Illuminate\Http\Exceptions\HttpResponseException $e) {
            $this->assertStringContainsString('rewarded_cooldown',
                $e->getResponse()->getContent());
        }
        $m->assertRewardedAllowed($uid, 'extra_time');
        $this->travel(61)->seconds();
        $m->assertRewardedAllowed($uid, 'hint'); // cooldown over
    }

    public function test_ab_assignment_is_sticky_under_weight_changes(): void {
        $u = $this->guest(); $uid = $u['player']['id'];
        $m = app(Monetization::class);
        $first = $m->variant($uid, 'starter_price');
        // Owner flips all weight to the other variant: assigned players stay.
        app(Settings::class)->set('monetization', ['experiments' => [
            'starter_price' => ['variants' => [
                'a' => ['weight' => $first['variant'] === 'a' ? 0 : 100, 'price_coins' => 400],
                'b' => ['weight' => $first['variant'] === 'b' ? 0 : 100, 'price_coins' => 350],
            ]],
        ]]);
        $this->assertSame($first['variant'], $m->variant($uid, 'starter_price')['variant']);
        $this->assertDatabaseCount('offer_assignments', 1);
    }

    public function test_comeback_arms_once_per_absence_and_pays_once(): void {
        $u = $this->guest(); $uid = $u['player']['id'];
        // Fresh account: no comeback.
        $this->getJson('/api/v1/monetization/state', $this->headers($u))
            ->assertOk()->assertJsonPath('comeback.eligible', false);
        $this->postJson('/api/v1/monetization/comeback/claim', [], $this->headers($u))
            ->assertConflict();
        // Returning after a 10-day absence arms the gift on state read.
        DB::table('users')->where('id', $uid)->update(['created_at' => now()->subDays(10)]);
        $this->getJson('/api/v1/monetization/state', $this->headers($u))
            ->assertOk()->assertJsonPath('comeback.eligible', true)
            ->assertJsonPath('comeback.coins', 300);
        $before = app(Wallet::class)->balance($uid);
        $this->postJson('/api/v1/monetization/comeback/claim', [], $this->headers($u))
            ->assertOk()->assertJsonPath('granted.coins', 300);
        $this->postJson('/api/v1/monetization/comeback/claim', [], $this->headers($u))
            ->assertConflict();
        $after = app(Wallet::class)->balance($uid);
        $this->assertSame($before['coins'] + 300, $after['coins']);
        $this->assertSame($before['hints'] + 2, $after['hints']);
        // Same absence never re-arms.
        $this->getJson('/api/v1/monetization/state', $this->headers($u))
            ->assertOk()->assertJsonPath('comeback.eligible', false);
    }

    public function test_shop_response_carries_monetization_block(): void {
        $u = $this->guest();
        $this->getJson('/api/v1/shop', $this->headers($u))->assertOk()
            ->assertJsonPath('monetization.real_money_purchases', false)
            ->assertJsonPath('monetization.remove_ads.owned', false)
            ->assertJsonStructure(['offers', 'monetization' => [
                'piggy', 'starter', 'remove_ads', 'rewarded', 'comeback']]);
    }
}
