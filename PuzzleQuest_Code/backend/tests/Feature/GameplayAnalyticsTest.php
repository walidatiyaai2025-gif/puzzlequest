<?php
namespace Tests\Feature;
use App\Services\GameplayAnalytics;
use Carbon\CarbonImmutable;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Str;
use Tests\TestCase;

/**
 * Gameplay analytics contract: allowlist-only ingestion behind player
 * auth, server-stamped player id, offline-retry deduplication,
 * retention pruning, owner-only aggregate admin summary.
 * Written but NOT run in the worker environment (no PHP); CI must run it.
 */
final class GameplayAnalyticsTest extends TestCase {
    use RefreshDatabase;
    protected function setUp(): void {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
        $this->travelTo(CarbonImmutable::parse('2026-12-29T12:00:00Z'));
    }
    private function guest(): array {
        return $this->postJson('/api/v1/auth/guest', [
            'device_name' => 'Analytics QA', 'platform' => 'android',
            'device_id' => (string) Str::uuid()])->assertCreated()->json();
    }
    private function h(array $u): array {
        return ['Authorization' => 'Bearer '.$u['access_token']];
    }
    private function event(string $name, array $properties = [],
        ?string $id = null, ?int $occurredMs = null): array {
        return ['id' => $id ?? (string) Str::uuid(), 'name' => $name,
            'occurred_at' => $occurredMs ?? now()->timestamp * 1000,
            'properties' => $properties];
    }

    public function test_allowlisted_batch_is_stored_with_server_stamped_player(): void {
        $a = $this->guest();
        $this->postJson('/api/v1/analytics/events', ['events' => [
            $this->event('level_start', ['level_id' => 'level_001_green_valley',
                'world_id' => 'green_valley', 'piece_count' => 16]),
            $this->event('level_complete', ['level_id' => 'level_001_green_valley',
                'world_id' => 'green_valley', 'duration_ms' => 42000, 'stars' => 3]),
            $this->event('wheel_spin'),
        ]], $this->h($a))->assertOk()
            ->assertJsonPath('accepted', 3)->assertJsonPath('duplicates', 0);
        $this->assertDatabaseCount('gameplay_analytics_events', 3);
        $this->assertDatabaseHas('gameplay_analytics_events', [
            'user_id' => $a['player']['id'], 'event' => 'level_complete',
            'level_id' => 'level_001_green_valley', 'world_id' => 'green_valley']);
        $props = json_decode(DB::table('gameplay_analytics_events')
            ->where('event', 'level_complete')->value('properties'), true);
        $this->assertSame(['duration_ms' => 42000, 'stars' => 3], $props);
    }

    public function test_unknown_event_or_property_rejects_whole_batch(): void {
        $a = $this->guest();
        $this->postJson('/api/v1/analytics/events', ['events' => [
            $this->event('level_start'),
            $this->event('screen_view'),
        ]], $this->h($a))->assertStatus(422)
            ->assertJsonPath('error', 'analytics_event_unknown');
        $this->postJson('/api/v1/analytics/events', ['events' => [
            $this->event('level_start', ['email' => 'x@example.com']),
        ]], $this->h($a))->assertStatus(422)
            ->assertJsonPath('error', 'analytics_property_unknown');
        $this->postJson('/api/v1/analytics/events', ['events' => [
            $this->event('level_start', ['level_id' => 'free text!']),
        ]], $this->h($a))->assertStatus(422)
            ->assertJsonPath('error', 'analytics_property_invalid');
        $this->assertDatabaseCount('gameplay_analytics_events', 0);
    }

    public function test_ingestion_requires_player_auth_and_bounded_batch(): void {
        $a = $this->guest();
        $this->postJson('/api/v1/analytics/events',
            ['events' => [$this->event('level_start')]])->assertStatus(401);
        $tooMany = array_map(fn () => $this->event('hint_used'),
            range(1, (int) config('analytics.max_batch') + 1));
        $this->postJson('/api/v1/analytics/events', ['events' => $tooMany],
            $this->h($a))->assertStatus(422)
            ->assertJsonPath('error', 'analytics_batch_invalid');
        // Future-dated and pre-retention events are refused.
        $this->postJson('/api/v1/analytics/events', ['events' => [
            $this->event('level_start', [], null,
                now()->addHour()->timestamp * 1000),
        ]], $this->h($a))->assertStatus(422);
        $this->assertDatabaseCount('gameplay_analytics_events', 0);
    }

    public function test_offline_retry_deduplicates_by_client_event_id(): void {
        $a = $this->guest();
        $batch = ['events' => [$this->event('level_abandon',
            ['level_id' => 'level_002_green_valley', 'duration_ms' => 9000])]];
        $this->postJson('/api/v1/analytics/events', $batch, $this->h($a))
            ->assertOk()->assertJsonPath('accepted', 1);
        $this->postJson('/api/v1/analytics/events', $batch, $this->h($a))
            ->assertOk()->assertJsonPath('accepted', 0)
            ->assertJsonPath('duplicates', 1);
        $this->assertDatabaseCount('gameplay_analytics_events', 1);
    }

    public function test_prune_removes_only_events_past_retention(): void {
        $a = $this->guest();
        $uid = $a['player']['id'];
        $old = now()->subDays((int) config('analytics.retention_days') + 1);
        foreach ([$old, now()] as $when) {
            DB::table('gameplay_analytics_events')->insert([
                'user_id' => $uid, 'client_event_id' => (string) Str::uuid(),
                'event' => 'level_start', 'level_id' => 'level_001_green_valley',
                'occurred_at' => $when, 'created_at' => $when]);
        }
        $this->assertSame(1, app(GameplayAnalytics::class)->prune());
        $this->assertDatabaseCount('gameplay_analytics_events', 1);
        $this->artisan('pq:analytics-prune')->assertExitCode(0);
    }

    public function test_summary_funnel_and_top_abandon_levels(): void {
        $a = $this->guest(); $b = $this->guest();
        $level = ['level_id' => 'level_003_green_valley',
            'world_id' => 'green_valley', 'piece_count' => 36];
        $this->postJson('/api/v1/analytics/events', ['events' => [
            $this->event('level_start', $level),
            $this->event('level_abandon', $level + ['duration_ms' => 5000]),
            $this->event('daily_challenge_start', $level),
        ]], $this->h($a))->assertOk();
        $this->postJson('/api/v1/analytics/events', ['events' => [
            $this->event('level_start', $level),
            $this->event('level_complete', $level + ['stars' => 2]),
        ]], $this->h($b))->assertOk();

        $summary = app(GameplayAnalytics::class)->summary(7);
        $this->assertSame(2, $summary['totals']['level_start']);
        $this->assertSame(50.0, $summary['funnel']['complete_rate_pct']);
        $this->assertSame(50.0, $summary['funnel']['abandon_rate_pct']);
        $this->assertSame('level_003_green_valley',
            $summary['top_abandon_levels'][0]['level_id']);
        $this->assertSame(2, $summary['per_day'][6]['players']);
    }

    public function test_admin_summary_is_owner_only(): void {
        $owner = DB::table('admins')->insertGetId(['name' => 'Owner',
            'email' => Str::uuid().'@example.com',
            'password' => Hash::make('Strong-owner-password-9182'),
            'role' => 'owner', 'created_at' => now(), 'updated_at' => now()]);
        $content = DB::table('admins')->insertGetId(['name' => 'Content',
            'email' => Str::uuid().'@example.com',
            'password' => Hash::make('Strong-owner-password-9182'),
            'role' => 'content', 'created_at' => now(), 'updated_at' => now()]);
        $this->get('/admin/analytics')->assertRedirect('/admin/login');
        $this->withSession(['admin_id' => $content])
            ->get('/admin/analytics')->assertForbidden();
        $this->withSession(['admin_id' => $owner])
            ->get('/admin/analytics?days=7')->assertOk()
            ->assertSee('level_start');
    }
}
