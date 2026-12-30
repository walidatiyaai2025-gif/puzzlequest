<?php
namespace Tests\Feature;
use App\Services\Variety;
use App\Support\Json;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Tests\TestCase;

/**
 * Gameplay variety contract (docs/29_VARIETY_AR.md): server combo/golden,
 * mid-level mystery box, stuck assist, sticker album, star-gated village.
 * Runs in CI; variety is enabled here only (see setUp).
 */
final class VarietyTest extends TestCase {
    use RefreshDatabase;
    protected function setUp(): void {
        parent::setUp();
        // phpunit.xml disables variety globally (exact-economy tests);
        // this suite is the variety contract, so opt back in.
        config(['variety.enabled' => true]);
        $this->seed(DatabaseSeeder::class);
    }
    private function guest(): array {
        return $this->postJson('/api/v1/auth/guest', [
            'device_name' => 'Variety QA', 'platform' => 'android',
            'device_id' => (string) Str::uuid()])->assertCreated()->json();
    }
    private function h(array $u): array {
        return ['Authorization' => 'Bearer '.$u['access_token'],
                'Idempotency-Key' => (string) Str::uuid()];
    }
    private function start(array $u): array {
        return $this->postJson('/api/v1/attempts',
            ['level_id' => 'green_valley_house_001', 'offline' => false],
            $this->h($u))->assertCreated()->json();
    }
    private function events(string $attemptId, ?array $pieceIds = null): array {
        $snapshot = Json::read(DB::table('attempts')->where('id', $attemptId)->value('snapshot'));
        $pieces = $snapshot['manifest']['pieces'];
        if ($pieceIds !== null) {
            $byId = collect($pieces)->keyBy('id');
            $pieces = array_map(fn($id) => $byId[$id], $pieceIds);
        }
        return array_map(fn($p) => ['event_id' => (string) Str::uuid(),
            'piece_id' => $p['id'], 'anchor' => $p['snap_anchor_px']], $pieces);
    }
    private function place(array $u, string $attemptId, array $events): array {
        return $this->postJson('/api/v1/attempts/'.$attemptId.'/events',
            ['events' => $events], $this->h($u))->assertOk()->json();
    }

    public function test_new_migrations_are_retry_safe(): void {
        // MariaDB DDL implicitly commits: re-running up() after a partial
        // failure (tables already created) must not error.
        foreach ([
            '2026_12_29_000001_create_daily_challenge',
            '2026_12_29_000002_create_gameplay_analytics_events',
            '2026_12_30_000001_create_variety_tables',
            '2026_12_30_000002_create_monetization_tables',
        ] as $name) {
            $migration = require database_path('migrations/'.$name.'.php');
            $migration->up();
            $migration->up();
        }
        $this->assertTrue(\Illuminate\Support\Facades\Schema::hasTable('variety_stickers'));
        $this->assertTrue(\Illuminate\Support\Facades\Schema::hasTable('piggy_banks'));
    }

    public function test_pure_combo_golden_and_stuck_rules(): void {
        // Distinct seconds only: a 16-piece batch in one second is chain 1.
        $batch = Variety::comboFromTimestamps(array_fill(0, 16, 1000), 8, 3, 15, 240, 2, 30);
        $this->assertSame(1, $batch['best_chain']);
        $this->assertSame(0, $batch['coins']);
        $fast = Variety::comboFromTimestamps([0, 3, 6, 9, 30, 33], 8, 3, 15, 240, 2, 30);
        $this->assertSame(4, $fast['best_chain']);
        $this->assertSame(45, $fast['score_bonus']);
        $this->assertSame(6, $fast['coins']);
        $this->assertSame(['early' => true, 'coins' => 25, 'score_bonus' => 100],
            Variety::goldenPayout(0, 16, 25, 100));
        $this->assertSame(['early' => false, 'coins' => 12, 'score_bonus' => 50],
            Variety::goldenPayout(15, 16, 25, 100));
        $this->assertTrue(Variety::isStuck(46000, null, 0, 16, 45));
        $this->assertFalse(Variety::isStuck(46000, 30000, 4, 16, 45));
        $this->assertFalse(Variety::isStuck(90000, null, 16, 16, 45));
    }

    public function test_golden_first_pays_once_and_awards_golden_sticker(): void {
        $u = $this->guest();
        $a = $this->start($u);
        $this->assertTrue($a['variety']['eligible']);
        $golden = $a['variety']['golden_piece_id'];
        $this->assertNotEmpty($golden);
        $snapshot = Json::read(DB::table('attempts')->where('id', $a['id'])->value('snapshot'));
        $ids = array_column($snapshot['manifest']['pieces'], 'id');
        $ordered = array_merge([$golden], array_values(array_diff($ids, [$golden])));
        $result = $this->place($u, $a['id'], $this->events($a['id'], $ordered));
        $this->assertSame('completed', $result['state']);
        // 300 start + 500 first completion + 25 golden; one-second batch
        // earns no combo. Score includes the +100 golden bonus.
        $this->assertSame(825, $result['wallet']['coins']);
        $this->assertSame(25, $result['variety']['bonuses']['golden']['coins']);
        $this->assertArrayNotHasKey('combo', $result['variety']['bonuses']);
        $this->assertDatabaseHas('variety_stickers', [
            'user_id' => $u['player']['id'],
            'level_id' => 'green_valley_house_001', 'tier' => 3]);
        $this->assertSame(1, DB::table('ledger')
            ->where('user_id', $u['player']['id'])
            ->where('reference', 'variety:golden:'.$a['id'])->count());
        // Replaying completion events never double-pays.
        $again = $this->place($u, $a['id'], $this->events($a['id'], $ordered));
        $this->assertSame(825, $again['wallet']['coins']);
    }

    public function test_mystery_box_mid_level_claims_exactly_once(): void {
        $u = $this->guest();
        $a = $this->start($u);
        $threshold = $a['variety']['mystery']['threshold_pieces'];
        $this->assertSame(8, $threshold);
        $this->postJson('/api/v1/attempts/'.$a['id'].'/variety/mystery/claim',
            [], $this->h($u))->assertStatus(409)
            ->assertJsonPath('error', 'mystery_not_unlocked');
        $snapshot = Json::read(DB::table('attempts')->where('id', $a['id'])->value('snapshot'));
        $half = array_slice(array_column($snapshot['manifest']['pieces'], 'id'), 0, 8);
        $view = $this->place($u, $a['id'], $this->events($a['id'], $half));
        $this->assertTrue($view['variety']['mystery']['claimable']);
        $claim = $this->postJson('/api/v1/attempts/'.$a['id'].'/variety/mystery/claim',
            [], $this->h($u))->assertOk()->json();
        $this->assertFalse($claim['duplicate']);
        $this->assertNotEmpty($claim['reward']['delta']);
        $coinsAfter = $claim['wallet']['coins'];
        $again = $this->postJson('/api/v1/attempts/'.$a['id'].'/variety/mystery/claim',
            [], $this->h($u))->assertOk()->json();
        $this->assertTrue($again['duplicate']);
        $this->assertSame($coinsAfter, $again['wallet']['coins']);
        $this->assertSame(1, DB::table('ledger')
            ->where('reference', 'variety:mystery:'.$a['id'])->count());
    }

    public function test_adaptive_assist_requires_server_verified_stuck(): void {
        $u = $this->guest();
        $a = $this->start($u);
        $this->postJson('/api/v1/attempts/'.$a['id'].'/variety/assist',
            ['kind' => 'hint'], $this->h($u))->assertStatus(409)
            ->assertJsonPath('error', 'variety_not_stuck');
        $this->travel(46)->seconds();
        $assist = $this->postJson('/api/v1/attempts/'.$a['id'].'/variety/assist',
            ['kind' => 'hint'], $this->h($u))->assertOk()->json();
        $this->assertNotEmpty($assist['piece_id']);
        $this->assertSame(1, $assist['assists_left']);
        // Free assist never counts as a rating help.
        $this->assertSame(0, (int) DB::table('attempts')
            ->where('id', $a['id'])->value('hints_used'));
        // Cooldown blocks an immediate second assist.
        $this->postJson('/api/v1/attempts/'.$a['id'].'/variety/assist',
            ['kind' => 'tray'], $this->h($u))->assertStatus(409)
            ->assertJsonPath('error', 'variety_assist_cooldown');
    }

    public function test_album_and_star_gated_village(): void {
        $u = $this->guest();
        $a = $this->start($u);
        $this->place($u, $a['id'], $this->events($a['id']));
        $album = $this->getJson('/api/v1/variety/album', $this->h($u))
            ->assertOk()->json();
        $this->assertGreaterThanOrEqual(1, $album['total_owned']);
        $world = collect($album['worlds'])->firstWhere('world_id', 'green_valley');
        $this->assertNotNull($world);
        $sticker = collect($world['stickers'])
            ->firstWhere('level_id', 'green_valley_house_001');
        $this->assertTrue($sticker['owned']);
        if (!$world['complete']) {
            $this->postJson('/api/v1/variety/album/green_valley/claim',
                [], $this->h($u))->assertStatus(409)
                ->assertJsonPath('error', 'variety_album_incomplete');
        }
        $village = $this->getJson('/api/v1/variety/village', $this->h($u))
            ->assertOk()->json();
        $this->assertSame(3, $village['total_stars']);
        $cottage = collect($village['buildings'])->firstWhere('id', 'cottage');
        $this->assertTrue($cottage['next']['stars_met']);
        $this->assertTrue($cottage['next']['eligible']);
        $coinsBefore = $village['wallet']['coins'];
        $advanced = $this->postJson('/api/v1/variety/village/cottage/advance',
            ['expected_stage' => 0], $this->h($u))->assertOk()->json();
        $this->assertSame(1, $advanced['stage']);
        $this->assertSame($coinsBefore - 100, $advanced['wallet']['coins']);
        // Stale expected_stage cannot charge or advance twice.
        $this->postJson('/api/v1/variety/village/cottage/advance',
            ['expected_stage' => 0], $this->h($u))->assertStatus(409);
        $state = $this->getJson('/api/v1/variety/state', $this->h($u))
            ->assertOk()->assertJsonPath('enabled', true)->json();
        $this->assertSame(3, $state['village']['total_stars']);
    }
}
