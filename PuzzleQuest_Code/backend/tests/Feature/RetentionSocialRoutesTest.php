<?php
namespace Tests\Feature;
use App\Services\{Identity, Wallet};
use Carbon\CarbonImmutable;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Route;
use Illuminate\Support\Str;
use Tests\TestCase;

/**
 * Retention + social-hub routes (docs/33): existence, auth, and the
 * server-authoritative grants behind streak/league/season/gifts/club.
 */
final class RetentionSocialRoutesTest extends TestCase {
    use RefreshDatabase;
    protected function setUp(): void {
        parent::setUp(); $this->seed(DatabaseSeeder::class);
        $this->travelTo(CarbonImmutable::parse('2026-12-30T12:00:00Z')); // Wed
    }
    private function player(string $name, bool $verified = true): array {
        $r = app(Identity::class)->guest(['device_name' => 'Retention QA',
            'platform' => 'android', 'device_id' => (string) Str::uuid()]);
        if ($verified) DB::table('users')->where('id', $r['player']['id'])->update([
            'name' => $name, 'is_guest' => false,
            'email_verified_at' => now(), 'status' => 'active']);
        return $r;
    }
    private function h(array $p): array {
        return ['Authorization' => 'Bearer ' . $p['access_token'],
                'Idempotency-Key' => (string) Str::uuid()];
    }
    private function completed(int $uid, CarbonImmutable $at, int $score = 1000): void {
        $level = DB::table('levels')->first();
        DB::table('attempts')->insert([
            'id' => (string) Str::uuid(), 'user_id' => $uid,
            'level_id' => $level->id, 'revision_id' => (string) Str::uuid(),
            'state' => 'completed', 'snapshot' => '{}', 'placed' => '[]',
            'score' => $score, 'rating' => 3, 'rank_verified' => true,
            'completed_at' => $at, 'created_at' => $at, 'updated_at' => $at]);
    }
    private function makeFriends(array $a, array $b): void {
        $low = min($a['player']['id'], $b['player']['id']);
        $high = max($a['player']['id'], $b['player']['id']);
        DB::table('friendships')->insert(['user_low' => $low, 'user_high' => $high,
            'created_at' => now(), 'updated_at' => now()]);
    }

    public function test_routes_exist_once_and_require_player_auth(): void {
        $expected = [
            'GET api/v1/retention/state', 'GET api/v1/social/league',
            'GET api/v1/events', 'GET api/v1/season-pass',
            'GET api/v1/social/leaderboard/friends', 'GET api/v1/social/gifts',
            'GET api/v1/social/club', 'GET api/v1/social/clubs',
            'GET api/v1/social/share-card', 'GET api/v1/share/{token}',
            'POST api/v1/retention/streak/freeze/buy',
            'POST api/v1/retention/streak/freeze/apply',
            'POST api/v1/retention/streak/repair',
            'POST api/v1/season-pass/claim', 'POST api/v1/season-pass/premium',
            'POST api/v1/social/friends/{id}/gift',
            'POST api/v1/social/gifts/{id}/claim',
            'POST api/v1/social/club', 'POST api/v1/social/club/join',
            'POST api/v1/social/club/leave', 'POST api/v1/social/club/goal/claim',
            'POST api/v1/social/share-card',
        ];
        $actual = [];
        foreach (Route::getRoutes() as $route) {
            foreach ($route->methods() as $m) {
                if ($m === 'HEAD') continue;
                $actual[] = $m . ' ' . $route->uri();
            }
        }
        foreach ($expected as $e) {
            $this->assertContains($e, $actual, "missing route $e");
            $this->assertSame(1, count(array_keys($actual, $e, true)),
                "duplicate route $e");
        }
        // Every player route rejects anonymous callers; only the public
        // share snapshot is reachable without a token (and 404s cleanly).
        foreach (['retention/state', 'social/league', 'events', 'season-pass',
                  'social/leaderboard/friends', 'social/gifts', 'social/club',
                  'social/clubs', 'social/share-card'] as $path) {
            $this->getJson('/api/v1/' . $path)->assertUnauthorized();
        }
        $this->postJson('/api/v1/retention/streak/repair', [])->assertUnauthorized();
        $this->postJson('/api/v1/season-pass/claim',
            ['tier' => 1, 'track' => 'free'])->assertUnauthorized();
        $this->getJson('/api/v1/share/' . str_repeat('a', 48))->assertNotFound();
    }

    public function test_streak_freeze_and_repair_cover_exactly_yesterday(): void {
        $u = $this->player('Streaky'); $uid = $u['player']['id'];
        app(Wallet::class)->change($uid, 'test:fund', ['coins' => 5000]);
        // Played Mon + Tue is yesterday... travel Wed: play Mon(28) only,
        // yesterday Tue(29) is the gap, today not yet played.
        $this->completed($uid, CarbonImmutable::parse('2026-12-28T10:00:00Z'));
        $state = $this->getJson('/api/v1/retention/state', $this->h($u))
            ->assertOk()->json('streak');
        $this->assertTrue($state['repair']['available']);
        $this->assertSame('2026-12-29', $state['repair']['missed_day']);
        $this->assertFalse($state['can_apply_freeze']); // none owned yet
        $this->postJson('/api/v1/retention/streak/freeze/buy', [], $this->h($u))
            ->assertOk()->assertJsonPath('streak.freezes', 1);
        $this->postJson('/api/v1/retention/streak/freeze/apply', [], $this->h($u))
            ->assertOk()->assertJsonPath('streak.freezes', 0)
            ->assertJsonPath('streak.current_streak', 2)
            ->assertJsonPath('streak.repair.available', false);
        // A second apply has no gap to cover and spends nothing.
        $this->postJson('/api/v1/retention/streak/freeze/apply', [], $this->h($u))
            ->assertConflict();
        // Repair path: another player pays coins for the same gap, once.
        $v = $this->player('Repairer'); $vid = $v['player']['id'];
        app(Wallet::class)->change($vid, 'test:fund', ['coins' => 5000]);
        $this->completed($vid, CarbonImmutable::parse('2026-12-28T10:00:00Z'));
        $before = app(Wallet::class)->balance($vid)['coins'];
        $this->postJson('/api/v1/retention/streak/repair', [], $this->h($v))
            ->assertOk()->assertJsonPath('streak.current_streak', 2);
        $this->assertSame($before - 300, app(Wallet::class)->balance($vid)['coins']);
        $this->postJson('/api/v1/retention/streak/repair', [], $this->h($v))
            ->assertConflict();
        $this->assertSame($before - 300, app(Wallet::class)->balance($vid)['coins']);
    }

    public function test_league_season_and_events_are_server_derived(): void {
        $u = $this->player('League'); $uid = $u['player']['id'];
        app(Wallet::class)->change($uid, 'test:fund', ['coins' => 10000]);
        $this->completed($uid, CarbonImmutable::parse('2026-12-29T10:00:00Z'), 2000);
        $league = $this->getJson('/api/v1/social/league', $this->h($u))
            ->assertOk()->json();
        $this->assertSame(2000, $league['me']['points']);
        $this->assertSame(1, $league['me']['rank']);
        $this->assertSame('bronze', $league['league']['id']);
        // XP = 2000/10 + 3*10 = 230 -> tier 1 free claimable, tier 2 locked.
        $pass = $this->getJson('/api/v1/season-pass', $this->h($u))
            ->assertOk()->json();
        $this->assertSame(230, $pass['xp']);
        $this->assertTrue($pass['tiers'][0]['free']['claimable']);
        $this->assertFalse($pass['tiers'][1]['unlocked']);
        $this->postJson('/api/v1/season-pass/claim',
            ['tier' => 1, 'track' => 'premium'], $this->h($u))->assertConflict();
        $before = app(Wallet::class)->balance($uid)['coins'];
        $this->postJson('/api/v1/season-pass/claim',
            ['tier' => 1, 'track' => 'free'], $this->h($u))
            ->assertOk()->assertJsonPath('granted.coins', 50);
        $this->postJson('/api/v1/season-pass/claim',
            ['tier' => 1, 'track' => 'free'], $this->h($u))->assertConflict();
        $this->assertSame($before + 50, app(Wallet::class)->balance($uid)['coins']);
        // Premium is a one-time coin purchase per season.
        $this->postJson('/api/v1/season-pass/premium', [], $this->h($u))
            ->assertOk()->assertJsonPath('season_pass.premium_owned', true);
        $this->postJson('/api/v1/season-pass/premium', [], $this->h($u))
            ->assertConflict();
        $this->postJson('/api/v1/season-pass/claim',
            ['tier' => 1, 'track' => 'premium'], $this->h($u))
            ->assertOk()->assertJsonPath('granted.coins', 150);
        $events = $this->getJson('/api/v1/events', $this->h($u))
            ->assertOk()->json('events');
        $kinds = collect($events)->pluck('kind')->all();
        $this->assertContains('season', $kinds);
        $this->assertContains('daily', $kinds);
        $this->assertTrue(collect($events)->contains('live', true));
    }

    public function test_gifts_friends_leaderboard_club_and_share_card(): void {
        $a = $this->player('Alpha'); $b = $this->player('Beta');
        $aid = $a['player']['id']; $bid = $b['player']['id'];
        // Guests are gated out of other-player features, like FriendsArena.
        $guest = $this->player('Guest', false);
        $this->getJson('/api/v1/social/gifts', $this->h($guest))->assertForbidden();
        $this->getJson('/api/v1/social/club', $this->h($guest))->assertForbidden();
        // Non-friends cannot gift.
        $this->postJson("/api/v1/social/friends/$bid/gift", [], $this->h($a))
            ->assertNotFound();
        $this->makeFriends($a, $b);
        $this->completed($bid, CarbonImmutable::parse('2026-12-29T10:00:00Z'), 1500);
        $board = $this->getJson('/api/v1/social/leaderboard/friends', $this->h($a))
            ->assertOk()->json();
        $this->assertSame($bid, $board['rows'][0]['player_id']);
        $this->assertSame(1500, $board['rows'][0]['points']);
        $gift = $this->postJson("/api/v1/social/friends/$bid/gift", [], $this->h($a))
            ->assertOk()->json('gift');
        $this->assertSame(50, $gift['amount']);
        // Cooldown blocks an immediate second gift to the same friend.
        $this->postJson("/api/v1/social/friends/$bid/gift", [], $this->h($a))
            ->assertConflict()->assertJsonPath('error', 'gift_cooldown');
        $inbox = $this->getJson('/api/v1/social/gifts', $this->h($b))
            ->assertOk()->json();
        $this->assertSame(1, $inbox['unclaimed_count']);
        $before = app(Wallet::class)->balance($bid)['coins'];
        $this->postJson('/api/v1/social/gifts/' . $gift['id'] . '/claim', [],
            $this->h($b))->assertOk()->assertJsonPath('granted.coins', 50);
        $this->postJson('/api/v1/social/gifts/' . $gift['id'] . '/claim', [],
            $this->h($b))->assertConflict();
        $this->assertSame($before + 50, app(Wallet::class)->balance($bid)['coins']);
        // Club lite: create, join, goal progress from weekly points.
        $club = $this->postJson('/api/v1/social/club',
            ['name' => 'نادي النجوم'], $this->h($a))
            ->assertOk()->json('club');
        $this->assertSame(1, $club['member_count']);
        $this->postJson('/api/v1/social/club/join',
            ['club_id' => $club['id']], $this->h($b))
            ->assertOk()->assertJsonPath('club.member_count', 2)
            ->assertJsonPath('club.weekly_earned_points', 1500);
        $this->postJson('/api/v1/social/club/goal/claim', [], $this->h($b))
            ->assertConflict(); // 1500 < 5000 goal
        $this->getJson('/api/v1/social/clubs', $this->h($a))
            ->assertOk()->assertJsonCount(1, 'clubs');
        $this->postJson('/api/v1/social/club/leave', [], $this->h($b))
            ->assertOk()->assertJsonPath('club', null);
        // Share card: own data authed, snapshot public by token only.
        $this->getJson('/api/v1/social/share-card', $this->h($b))
            ->assertOk()->assertJsonPath('name', 'Beta')
            ->assertJsonPath('puzzles_solved', 0);
        $share = $this->postJson('/api/v1/social/share-card', [], $this->h($b))
            ->assertOk()->json();
        $this->getJson('/api/v1/share/' . $share['token'])
            ->assertOk()->assertJsonPath('share_card.name', 'Beta');
    }
}
