<?php
namespace Tests\Feature;
use App\Services\{CollectionsMastery, Identity};
use App\Support\Json;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Tests\TestCase;

/**
 * Collections/mastery contract: album progress from confirmed progress,
 * mastery from one best verified attempt (no-hint/speed/piece-count),
 * badge claim one-time + idempotent with no wallet delta.
 * Service-level (routes are wired by the integrator); written but NOT
 * run in the worker environment (no PHP); CI must run it.
 */
final class CollectionsMasteryTest extends TestCase {
    use RefreshDatabase;
    protected function setUp(): void {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
    }
    private function uid(): int {
        $result = app(Identity::class)->guest([
            'device_name' => 'Collections QA', 'platform' => 'android',
            'device_id' => (string) Str::uuid()]);
        return $result['player']['id'];
    }
    private function progress(int $uid, string $level, int $stars): void {
        DB::table('progress')->insert([
            'user_id' => $uid, 'level_id' => $level, 'best_stars' => $stars,
            'best_elapsed_ms' => 60000, 'first_completed_at' => now(),
            'created_at' => now(), 'updated_at' => now()]);
    }
    private function attempt(int $uid, string $level, array $over = []): void {
        DB::table('attempts')->insert($over + [
            'id' => (string) Str::uuid(), 'user_id' => $uid,
            'level_id' => $level, 'revision_id' => (string) Str::uuid(),
            'state' => 'completed',
            'snapshot' => Json::encode(['piece_count' => 36,
                'three_star_seconds' => 100, 'two_star_seconds' => 180]),
            'elapsed_ms' => 90000, 'hints_used' => 0, 'rating' => 3,
            'score' => 1200, 'completed_at' => now(),
            'rank_verified' => true,
            'created_at' => now(), 'updated_at' => now()]);
    }

    public function test_mastery_math_no_hint_speed_and_piece_count(): void {
        // 36 pieces => tier 3 (20), no hint (40), three-star speed (40).
        $master = CollectionsMastery::masteryForAttempt([
            'hints_used' => 0, 'elapsed_ms' => 90000, 'piece_count' => 36,
            'three_star_seconds' => 100, 'two_star_seconds' => 180]);
        $this->assertSame(100, $master['points']);
        $this->assertSame('master', $master['tier']);
        $this->assertTrue($master['no_hint']);
        // A hint forfeits the whole no-hint axis; small/slow caps lower.
        $hinted = CollectionsMastery::masteryForAttempt([
            'hints_used' => 1, 'elapsed_ms' => 90000, 'piece_count' => 36,
            'three_star_seconds' => 100, 'two_star_seconds' => 180]);
        $this->assertSame(60, $hinted['points']);
        $this->assertSame('silver', $hinted['tier']);
        $small = CollectionsMastery::masteryForAttempt([
            'hints_used' => 0, 'elapsed_ms' => 1000, 'piece_count' => 16]);
        $this->assertSame(90, $small['points']); // small puzzles can master
        $this->assertSame(1, $small['piece_tier']);
        $this->assertSame(0, CollectionsMastery::albumPercent(3, 0));
        $this->assertSame(60, CollectionsMastery::albumPercent(3, 5));
    }

    public function test_album_progress_and_mastery_exclude_unverified(): void {
        $uid = $this->uid();
        $this->progress($uid, 'green_valley_house_001', 3);
        $this->progress($uid, 'level_002_windmill_spring', 2);
        $this->progress($uid, 'level_003_snow_castle', 1);
        $this->attempt($uid, 'green_valley_house_001');
        // Offline/skip-style completion: collected in album, no mastery.
        $this->attempt($uid, 'level_002_windmill_spring',
            ['rank_verified' => false, 'elapsed_ms' => 1000]);

        $state = app(CollectionsMastery::class)->state($uid);
        $album = collect($state['albums'])
            ->firstWhere('world_id', 'green_valley');
        $this->assertSame(3, $album['collected']);
        $this->assertSame(5, $album['total']);
        $this->assertSame(60, $album['percent']);
        $this->assertFalse($album['complete']);
        $this->assertSame('level_004_sky_balloon', $album['next_level_id']);
        $this->assertSame(6, $album['stars']);
        $this->assertSame(15, $album['max_stars']);
        $this->assertCount(1, $state['mastery']['levels']);
        $this->assertSame(100, $state['mastery']['total_points']);
        $this->assertSame(1, $state['mastery']['master_levels']);
        $this->assertSame(1, $state['mastery']['no_hint_levels']);
        $this->assertSame(1, $state['mastery']['large_piece_levels']);
    }

    public function test_badge_claim_is_one_time_idempotent_and_pays_nothing(): void {
        $uid = $this->uid();
        $this->progress($uid, 'green_valley_house_001', 3);
        $this->attempt($uid, 'green_valley_house_001');
        $coinsBefore = (int) DB::table('wallets')->where('user_id', $uid)
            ->value('coins');
        $service = app(CollectionsMastery::class);

        $state = $service->state($uid);
        $this->assertContains('no_hint_solver', $state['claimable_badge_ids']);
        $this->assertContains('first_steps', $state['claimable_badge_ids']);

        $first = $service->claimBadge($uid, 'no_hint_solver');
        $this->assertFalse($first['duplicate']);
        $again = $service->claimBadge($uid, 'no_hint_solver');
        $this->assertTrue($again['duplicate']);
        $this->assertSame($first['claimed_at'], $again['claimed_at']);
        $this->assertSame(1, DB::table('claims')->where('user_id', $uid)
            ->where('type', CollectionsMastery::CLAIM_TYPE)
            ->where('reference', 'no_hint_solver')->count());
        $this->assertSame($coinsBefore, (int) DB::table('wallets')
            ->where('user_id', $uid)->value('coins'));
        $badge = collect($again['state']['badges'])
            ->firstWhere('id', 'no_hint_solver');
        $this->assertTrue($badge['claimed']);
        $this->assertFalse($badge['claimable']);
        $this->assertFalse($badge['economic_reward']);

        // Legacy claim heals the missing auto-award row, also idempotently.
        $service->claimBadge($uid, 'first_steps');
        $this->assertTrue($service->claimBadge($uid, 'first_steps')['duplicate']);
        $this->assertSame(1, DB::table('claims')->where('user_id', $uid)
            ->where('type', 'achievement')
            ->where('reference', 'first_steps')->count());
    }

    public function test_unearned_and_unknown_badges_are_rejected(): void {
        $uid = $this->uid();
        $service = app(CollectionsMastery::class);
        try {
            $service->claimBadge($uid, 'album_master');
            $this->fail('unearned badge claim must fail');
        } catch (\Illuminate\Http\Exceptions\HttpResponseException $e) {
            $this->assertSame(409, $e->getResponse()->getStatusCode());
        }
        try {
            $service->claimBadge($uid, 'not_a_badge');
            $this->fail('unknown badge claim must fail');
        } catch (\Illuminate\Http\Exceptions\HttpResponseException $e) {
            $this->assertSame(422, $e->getResponse()->getStatusCode());
        }
        $this->assertSame(0, DB::table('claims')->where('user_id', $uid)
            ->where('type', CollectionsMastery::CLAIM_TYPE)->count());
    }
}
