<?php
namespace Tests\Feature;
use App\Services\Settings;
use App\Support\Json;
use Carbon\CarbonImmutable;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Tests\TestCase;

/**
 * Retention loops contract (wave 4): freeze auto-consume, paid streak
 * repair, comeback tiers once per episode, weekly league promotion /
 * relegation + settlement reward once, season-pass free-track claims,
 * double-coins weekend bonus once per attempt, puzzle-rush tiers from
 * server attempt rows, and settings kill switches.
 * Written but NOT run in the worker environment (no PHP); CI must run it.
 */
final class RetentionTest extends TestCase {
    use RefreshDatabase;
    protected function setUp(): void {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
        // Tuesday; season window 2026-12-28..2027-01-25 is active.
        $this->travelTo(CarbonImmutable::parse('2026-12-29T12:00:00Z'));
    }
    private function guest(): array {
        return $this->postJson('/api/v1/auth/guest', [
            'device_name' => 'Retention QA', 'platform' => 'android',
            'device_id' => (string) Str::uuid()])->assertCreated()->json();
    }
    private function h(array $u): array {
        return ['Authorization' => 'Bearer '.$u['access_token'],
                'Idempotency-Key' => (string) Str::uuid()];
    }
    private function coins(int $uid): int {
        return (int) DB::table('wallets')->where('user_id', $uid)->value('coins');
    }
    private function dailyClaim(int $uid, string $date): void {
        DB::table('claims')->insert(['user_id' => $uid, 'type' => 'daily',
            'reference' => $date, 'payload' => Json::encode(['day' => 1]),
            'created_at' => $date.' 12:00:00']);
    }
    private function attempt(int $uid, string $completedAt, int $rating = 3): string {
        $id = (string) Str::uuid();
        DB::table('attempts')->insert([
            'id' => $id, 'user_id' => $uid, 'level_id' => 'level_test',
            'revision_id' => (string) Str::uuid(), 'state' => 'completed',
            'snapshot' => '{}', 'rating' => $rating, 'score' => 100,
            'completed_at' => $completedAt,
            'created_at' => $completedAt, 'updated_at' => $completedAt]);
        return $id;
    }

    public function test_freeze_auto_consumed_for_one_missed_day(): void {
        $a = $this->guest(); $uid = $a['player']['id'];
        $this->dailyClaim($uid, '2026-12-26');
        $this->dailyClaim($uid, '2026-12-27'); // 28th missed, today 29th
        $state = $this->getJson('/api/v1/retention', $this->h($a))
            ->assertOk()->json();
        // Weekly grant (1) was consumed covering the 28th.
        $this->assertSame(0, $state['streak']['freezes']);
        $this->assertSame(3, $state['streak']['streak_days']);
        $this->assertDatabaseHas('retention_days', [
            'user_id' => $uid, 'date_utc' => '2026-12-28', 'source' => 'freeze']);
        // Check-in records today and extends the streak.
        $this->postJson('/api/v1/retention/checkin', [], $this->h($a))
            ->assertOk()->assertJsonPath('streak.streak_days', 4)
            ->assertJsonPath('streak.active_today', true);
    }

    public function test_streak_repair_pays_coins_and_restores_once(): void {
        $a = $this->guest(); $uid = $a['player']['id'];
        foreach (['2026-12-24', '2026-12-25', '2026-12-26'] as $d)
            $this->dailyClaim($uid, $d); // gap 27+28 exceeds the 1 freeze
        $state = $this->getJson('/api/v1/retention', $this->h($a))->assertOk()->json();
        $this->assertSame(2, $state['streak']['repair']['gap_days']);
        $this->assertSame(3, $state['streak']['repair']['broken_streak_days']);
        $before = $this->coins($uid);
        $this->postJson('/api/v1/retention/streak/repair', [], $this->h($a))
            ->assertOk()->assertJsonPath('streak.streak_days', 6);
        $this->assertSame($before - 200, $this->coins($uid));
        $this->postJson('/api/v1/retention/streak/repair', [], $this->h($a))
            ->assertStatus(409);
        $this->assertSame($before - 200, $this->coins($uid));
    }

    public function test_buy_freeze_respects_cap_and_price(): void {
        $a = $this->guest(); $uid = $a['player']['id'];
        $this->getJson('/api/v1/retention', $this->h($a))->assertOk(); // grant 1
        $before = $this->coins($uid);
        $this->postJson('/api/v1/retention/streak/freeze/buy', [], $this->h($a))
            ->assertOk()->assertJsonPath('streak.freezes', 2);
        $this->assertSame($before - 150, $this->coins($uid));
    }

    public function test_comeback_tier_claimed_once_per_episode(): void {
        $a = $this->guest(); $uid = $a['player']['id'];
        $this->dailyClaim($uid, '2026-12-20'); // absent 21..28 = 8 days
        $state = $this->getJson('/api/v1/retention', $this->h($a))->assertOk()->json();
        $this->assertTrue($state['comeback']['pending']);
        $this->assertSame(7, $state['comeback']['tier_days']);
        $before = $this->coins($uid);
        $this->postJson('/api/v1/retention/comeback/claim', [], $this->h($a))
            ->assertOk()->assertJsonPath('reward.coins', 500);
        $this->assertSame($before + 500, $this->coins($uid));
        $this->postJson('/api/v1/retention/comeback/claim', [], $this->h($a))
            ->assertStatus(409);
        $this->assertSame($before + 500, $this->coins($uid));
    }

    public function test_league_promotion_and_settlement_reward_once(): void {
        $a = $this->guest(); $uid = $a['player']['id'];
        DB::table('retention_league_members')->insert([
            'week_key' => '2026-W53', 'user_id' => $uid, 'division' => 0,
            'bucket' => 0, 'created_at' => now(), 'updated_at' => now()]);
        $this->attempt($uid, '2027-01-02 12:00:00', 3); // prev week, 35 pts
        $this->travelTo(CarbonImmutable::parse('2027-01-04T12:00:00Z')); // Monday
        $before = $this->coins($uid);
        $state = $this->getJson('/api/v1/retention', $this->h($a))->assertOk()->json();
        $this->assertSame(1, $state['league']['division']); // promoted
        $this->assertSame(1, $state['league']['last_settlement']['result']['rank']);
        $this->assertSame($before + 50, $this->coins($uid)); // bronze reward
        $this->getJson('/api/v1/retention', $this->h($a))->assertOk();
        $this->assertSame($before + 50, $this->coins($uid)); // never twice
    }

    public function test_league_relegation_for_bottom_of_large_cohort(): void {
        $a = $this->guest(); $uid = $a['player']['id'];
        DB::table('retention_state')->insert(['user_id' => $uid, 'division' => 1,
            'created_at' => now(), 'updated_at' => now()]);
        $members = [$uid];
        for ($i = 0; $i < 11; $i++) {
            $members[] = DB::table('users')->insertGetId([
                'name' => 'Rival '.$i, 'email' => Str::uuid().'@example.invalid',
                'password' => 'x', 'created_at' => now(), 'updated_at' => now()]);
        }
        foreach ($members as $memberId) {
            DB::table('retention_league_members')->insert([
                'week_key' => '2026-W53', 'user_id' => $memberId, 'division' => 1,
                'bucket' => 0, 'created_at' => now(), 'updated_at' => now()]);
            if ($memberId !== $uid)
                $this->attempt($memberId, '2027-01-02 12:00:00', 3);
        }
        // uid scored nothing: rank 12 of 12, inside bottom 5 -> relegated,
        // and no settlement reward without points.
        $this->travelTo(CarbonImmutable::parse('2027-01-04T12:00:00Z'));
        $before = $this->coins($uid);
        $state = $this->getJson('/api/v1/retention', $this->h($a))->assertOk()->json();
        $this->assertSame(0, $state['league']['division']);
        $this->assertSame(12, $state['league']['last_settlement']['result']['rank']);
        $this->assertSame($before, $this->coins($uid));
    }

    public function test_season_pass_levels_from_server_xp_claimed_once(): void {
        $a = $this->guest(); $uid = $a['player']['id'];
        $this->attempt($uid, '2026-12-29 10:00:00', 3);
        $this->attempt($uid, '2026-12-29 11:00:00', 3); // XP = 2*(30+5) = 70
        $state = $this->getJson('/api/v1/retention', $this->h($a))->assertOk()->json();
        $this->assertSame(70, $state['season']['xp']);
        $this->assertSame(2, $state['season']['level']);
        $before = $this->coins($uid);
        $this->postJson('/api/v1/retention/season/claim', ['level' => 2], $this->h($a))
            ->assertOk()->assertJsonPath('reward.coins', 75);
        $this->assertSame($before + 75, $this->coins($uid));
        $this->postJson('/api/v1/retention/season/claim', ['level' => 2], $this->h($a))
            ->assertStatus(409);
        $this->postJson('/api/v1/retention/season/claim', ['level' => 3], $this->h($a))
            ->assertStatus(409)->assertJsonPath('error', 'season_level_locked');
        $this->assertSame($before + 75, $this->coins($uid));
    }

    public function test_double_coins_weekend_bonus_once_per_attempt(): void {
        $a = $this->guest(); $uid = $a['player']['id'];
        $this->travelTo(CarbonImmutable::parse('2027-01-01T12:00:00Z')); // Friday
        $attemptId = $this->attempt($uid, '2027-01-01 11:00:00', 3);
        DB::table('ledger')->insert(['id' => (string) Str::uuid(),
            'user_id' => $uid, 'reference' => 'repeat:'.$attemptId,
            'delta' => Json::encode(['coins' => 50]),
            'balance' => Json::encode(['coins' => 350]),
            'metadata' => null, 'created_at' => '2027-01-01 11:00:00']);
        $before = $this->coins($uid);
        $this->postJson('/api/v1/retention/events/double-coins/claim',
            ['attempt_id' => $attemptId], $this->h($a))
            ->assertOk()->assertJsonPath('bonus_coins', 50);
        $this->assertSame($before + 50, $this->coins($uid));
        // Idempotent wallet reference: a retry credits nothing more.
        $this->postJson('/api/v1/retention/events/double-coins/claim',
            ['attempt_id' => $attemptId], $this->h($a))->assertOk();
        $this->assertSame($before + 50, $this->coins($uid));
    }

    public function test_puzzle_rush_tier_from_server_completions(): void {
        $a = $this->guest(); $uid = $a['player']['id'];
        $run = $this->postJson('/api/v1/retention/events/rush/start', [], $this->h($a))
            ->assertOk()->json('run');
        // Resuming returns the same run instead of consuming a new one.
        $this->postJson('/api/v1/retention/events/rush/start', [], $this->h($a))
            ->assertOk()->assertJsonPath('run.id', $run['id']);
        for ($i = 0; $i < 3; $i++)
            $this->attempt($uid, '2026-12-29 12:05:00', 2);
        $this->travelTo(CarbonImmutable::parse('2026-12-29T12:10:00Z'));
        $before = $this->coins($uid);
        $this->postJson('/api/v1/retention/events/rush/claim',
            ['run_id' => $run['id']], $this->h($a))
            ->assertOk()->assertJsonPath('completions', 3)
            ->assertJsonPath('reward.coins', 250);
        $this->assertSame($before + 250, $this->coins($uid));
        $this->postJson('/api/v1/retention/events/rush/claim',
            ['run_id' => $run['id']], $this->h($a))->assertStatus(409);
        $this->assertSame($before + 250, $this->coins($uid));
    }

    public function test_kill_switches_block_features_without_revoking(): void {
        $a = $this->guest();
        app(Settings::class)->set('retention.league.enabled', false);
        app(Settings::class)->set('retention.events.puzzle_rush.enabled', false);
        $state = $this->getJson('/api/v1/retention', $this->h($a))->assertOk()->json();
        $this->assertNull($state['league']);
        $this->assertFalse($state['events']['puzzle_rush']['enabled']);
        $this->postJson('/api/v1/retention/events/rush/start', [], $this->h($a))
            ->assertStatus(409);
    }
}
