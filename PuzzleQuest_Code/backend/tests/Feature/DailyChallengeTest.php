<?php
namespace Tests\Feature;
use App\Services\{DailyChallenge, Identity};
use App\Support\Json;
use Carbon\CarbonImmutable;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Tests\TestCase;

/**
 * Daily challenge contract: deterministic pinned pick, one timed attempt
 * per player per UTC day, no progress/unlock/first-repeat coins, rating
 * tier + streak bonus claimed exactly once, daily leaderboards.
 * Written but NOT run in the worker environment (no PHP); CI must run it.
 */
final class DailyChallengeTest extends TestCase {
    use RefreshDatabase;
    protected function setUp(): void {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
        $this->travelTo(CarbonImmutable::parse('2026-12-29T12:00:00Z'));
    }
    private function guest(): array {
        return $this->postJson('/api/v1/auth/guest', [
            'device_name' => 'Daily QA', 'platform' => 'android',
            'device_id' => (string) Str::uuid()])->assertCreated()->json();
    }
    private function verified(string $name): array {
        $result = app(Identity::class)->guest([
            'device_name' => 'Daily QA', 'platform' => 'android',
            'device_id' => (string) Str::uuid()]);
        DB::table('users')->where('id', $result['player']['id'])->update([
            'name' => $name, 'is_guest' => false,
            'email_verified_at' => now(), 'status' => 'active',
            'visibility' => 'public']);
        return $result;
    }
    private function h(array $u): array {
        return ['Authorization' => 'Bearer '.$u['access_token'],
                'Idempotency-Key' => (string) Str::uuid()];
    }
    private function complete(array $u, string $attemptId): array {
        $snapshot = Json::read(DB::table('attempts')->where('id', $attemptId)->value('snapshot'));
        $events = array_map(fn($p) => ['event_id' => (string) Str::uuid(),
            'piece_id' => $p['id'], 'anchor' => $p['snap_anchor_px']],
            $snapshot['manifest']['pieces']);
        return $this->postJson('/api/v1/attempts/'.$attemptId.'/events',
            ['events' => $events], $this->h($u))->assertOk()->json();
    }

    public function test_same_pinned_puzzle_for_every_player_and_one_resumable_attempt(): void {
        $a = $this->guest(); $b = $this->guest();
        $stateA = $this->getJson('/api/v1/daily-challenge', $this->h($a))
            ->assertOk()->assertJsonPath('date_utc', '2026-12-29')
            ->assertJsonPath('available', true)->json();
        $stateB = $this->getJson('/api/v1/daily-challenge', $this->h($b))->assertOk()->json();
        $this->assertSame($stateA['level']['id'], $stateB['level']['id']);
        $this->assertDatabaseCount('daily_challenges', 1);

        $start = $this->postJson('/api/v1/daily-challenge/start', [], $this->h($a))
            ->assertOk()->assertJsonPath('playable', true)
            ->assertJsonPath('daily_challenge', true)
            ->assertJsonPath('level_spec.id', $stateA['level']['id'])->json();
        $resume = $this->postJson('/api/v1/daily-challenge/start', [], $this->h($a))
            ->assertOk()->json();
        $this->assertSame($start['id'], $resume['id']);
        $this->assertDatabaseCount('daily_challenge_entries', 1);
        // Claim before completion is rejected and credits nothing.
        $this->postJson('/api/v1/daily-challenge/claim', [], $this->h($a))
            ->assertStatus(409)->assertJsonPath('error', 'daily_challenge_not_completed');
    }

    public function test_completion_records_entry_without_progress_or_completion_coins_then_claims_once(): void {
        $a = $this->guest(); $uid = $a['player']['id'];
        $coinsBefore = (int) DB::table('wallets')->where('user_id', $uid)->value('coins');
        $start = $this->postJson('/api/v1/daily-challenge/start', [], $this->h($a))
            ->assertOk()->json();
        $done = $this->complete($a, $start['id']);
        $this->assertSame('completed', $done['state']);
        $this->assertSame(0, $done['coins_awarded']);
        $this->assertDatabaseCount('progress', 0);
        $this->assertSame($coinsBefore,
            (int) DB::table('wallets')->where('user_id', $uid)->value('coins'));
        $this->assertDatabaseHas('daily_challenge_entries', [
            'user_id' => $uid, 'date_utc' => '2026-12-29', 'state' => 'completed']);

        $claim = $this->postJson('/api/v1/daily-challenge/claim', [], $this->h($a))
            ->assertOk()->assertJsonPath('duplicate', false)->json();
        $this->assertGreaterThan(0, $claim['reward']['coins']);
        $afterFirst = (int) DB::table('wallets')->where('user_id', $uid)->value('coins');
        $this->assertSame($coinsBefore + $claim['reward']['coins'], $afterFirst);
        $again = $this->postJson('/api/v1/daily-challenge/claim', [], $this->h($a))
            ->assertOk()->assertJsonPath('duplicate', true)->json();
        $this->assertSame($claim['reward'], $again['reward']);
        $this->assertSame($afterFirst,
            (int) DB::table('wallets')->where('user_id', $uid)->value('coins'));
        // A finished day never mints a retry attempt.
        $this->postJson('/api/v1/daily-challenge/start', [], $this->h($a))
            ->assertOk()->assertJsonPath('playable', false)
            ->assertJsonPath('entry_state', 'completed');
        $this->assertDatabaseCount('daily_challenge_entries', 1);
    }

    public function test_streak_bonus_and_next_day_pick_avoids_recent_level(): void {
        $a = $this->guest();
        $first = $this->postJson('/api/v1/daily-challenge/start', [], $this->h($a))
            ->assertOk()->json();
        $this->complete($a, $first['id']);
        $claim1 = $this->postJson('/api/v1/daily-challenge/claim', [], $this->h($a))
            ->assertOk()->json();
        $this->assertSame(1, $claim1['reward']['streak_day']);
        $this->assertSame(0, $claim1['reward']['streak_bonus_coins']);

        $this->travelTo(CarbonImmutable::parse('2026-12-30T12:00:00Z'));
        $state = $this->getJson('/api/v1/daily-challenge', $this->h($a))
            ->assertOk()->assertJsonPath('streak_days', 1)
            ->assertJsonPath('next_streak_day', 2)->json();
        $this->assertNotSame($first['level_id'], $state['level']['id']);
        $second = $this->postJson('/api/v1/daily-challenge/start', [], $this->h($a))
            ->assertOk()->json();
        $this->complete($a, $second['id']);
        $claim2 = $this->postJson('/api/v1/daily-challenge/claim', [], $this->h($a))
            ->assertOk()->json();
        $this->assertSame(2, $claim2['reward']['streak_day']);
        $this->assertSame(
            (int) config('daily_challenge.streak_bonus_coins_per_day'),
            $claim2['reward']['streak_bonus_coins']);
    }

    public function test_assistance_and_ad_clock_are_disabled_and_timeout_ends_the_day(): void {
        $a = $this->guest();
        $start = $this->postJson('/api/v1/daily-challenge/start', [], $this->h($a))
            ->assertOk()->json();
        $this->postJson('/api/v1/attempts/'.$start['id'].'/assistance',
            ['type' => 'hint', 'piece_id' => 'piece_000'], $this->h($a))->assertStatus(409);
        $this->postJson('/api/v1/attempts/'.$start['id'].'/clock',
            ['action' => 'ad-start'], $this->h($a))->assertStatus(409);
        $limit = (int) $start['time_limit_ms'];
        $this->travel(intdiv($limit, 1000) + 5)->seconds();
        $state = $this->getJson('/api/v1/daily-challenge', $this->h($a))
            ->assertOk()->assertJsonPath('entry.state', 'timed_out')->json();
        $this->assertFalse($state['entry']['claimable']);
        $this->postJson('/api/v1/daily-challenge/start', [], $this->h($a))
            ->assertOk()->assertJsonPath('playable', false);
    }

    public function test_bonus_coins_ad_is_blocked_on_daily_attempt(): void {
        // Integration gate in Ads.php: a completed daily attempt earns
        // only the daily tier/streak reward, never the generic
        // first-completion bonus_coins ad. Written, not run locally.
        app(\App\Services\Settings::class)->set('legal_approved', true);
        app(\App\Services\Settings::class)->set('ad_monetization', [
            'production_live' => false, 'banner_enabled' => false,
            'interstitial_enabled' => false, 'rewarded_enabled' => true,
            'units' => ['android_rewarded' => 'ca-app-pub-3218037275900725/0123456789']]);
        app(\App\Services\AdConfiguration::class)->setProductionLive(true);
        $a = $this->guest();
        $start = $this->postJson('/api/v1/daily-challenge/start', [], $this->h($a))
            ->assertOk()->json();
        $this->complete($a, $start['id']);
        $this->postJson('/api/v1/ads/requests',
            ['attempt_id' => $start['id'], 'type' => 'bonus_coins',
             'platform' => 'android'], $this->h($a))
            ->assertStatus(409)
            ->assertJsonPath('error', 'daily_challenge_ads_disabled');
        $this->assertDatabaseCount('reward_requests', 0);
    }

    public function test_leaderboards_global_public_only_and_friends_scope(): void {
        $a = $this->verified('Alpha'); $b = $this->verified('Beta');
        $guest = $this->guest();
        foreach ([$a, $b, $guest] as $player) {
            $start = $this->postJson('/api/v1/daily-challenge/start', [], $this->h($player))
                ->assertOk()->json();
            $this->travel(3)->seconds();
            $this->complete($player, $start['id']);
        }
        $global = $this->getJson('/api/v1/daily-challenge/leaderboard', $this->h($a))
            ->assertOk()->assertJsonPath('scope', 'global')->json();
        $this->assertSame(2, $global['total_players']); // guest excluded
        $this->assertSame(1, $global['rows'][0]['rank']);
        $this->assertNotNull($global['me']);

        // Friends scope: only self until a friendship exists.
        $friends = $this->getJson('/api/v1/daily-challenge/leaderboard?scope=friends',
            $this->h($a))->assertOk()->json();
        $this->assertSame(1, $friends['total_players']);
        $low = min($a['player']['id'], $b['player']['id']);
        $high = max($a['player']['id'], $b['player']['id']);
        DB::table('friendships')->insert(['user_low' => $low, 'user_high' => $high,
            'created_at' => now(), 'updated_at' => now()]);
        $friends = $this->getJson('/api/v1/daily-challenge/leaderboard?scope=friends',
            $this->h($a))->assertOk()->json();
        $this->assertSame(2, $friends['total_players']);
    }

    public function test_pick_index_and_reward_math_are_deterministic(): void {
        $this->assertSame(DailyChallenge::pickIndex('2026-12-29', 5),
            DailyChallenge::pickIndex('2026-12-29', 5));
        $this->assertGreaterThanOrEqual(0, DailyChallenge::pickIndex('2026-12-29', 5));
        $this->assertLessThan(5, DailyChallenge::pickIndex('2026-12-29', 5));
        $service = app(DailyChallenge::class);
        $day1 = $service->rewardFor(3, 1);
        $capped = $service->rewardFor(3, 365);
        $this->assertSame(0, $day1['streak_bonus_coins']);
        $this->assertSame((int) config('daily_challenge.streak_bonus_cap_coins'),
            $capped['streak_bonus_coins']);
    }
}
