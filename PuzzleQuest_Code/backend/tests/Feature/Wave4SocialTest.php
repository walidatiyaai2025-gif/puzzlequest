<?php
namespace Tests\Feature;

use App\Services\Identity;
use App\Support\Json;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Tests\TestCase;

/**
 * Wave 4 social contract: friends weekly leaderboard, daily gifts with
 * caps + idempotency, async challenge reward settled once with pair/day
 * anti-farm caps, club lite weekly goal claim, server share card.
 * Written but NOT run in the worker environment (no PHP); CI must run it.
 */
final class Wave4SocialTest extends TestCase {
    use RefreshDatabase;

    protected function setUp(): void {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
    }

    private function player(string $name): array {
        $result = app(Identity::class)->guest([
            'device_name' => 'Social test', 'platform' => 'android',
            'device_id' => (string) Str::uuid()]);
        DB::table('users')->where('id', $result['player']['id'])->update([
            'name' => $name, 'is_guest' => false,
            'email_verified_at' => now(), 'status' => 'active']);
        return $result;
    }
    private function h(array $p): array {
        return ['Authorization' => 'Bearer '.$p['access_token'],
            'Idempotency-Key' => (string) Str::uuid()];
    }
    private function uid(array $p): int { return (int) $p['player']['id']; }
    private function makeFriends(array $a, array $b): void {
        $code = $this->getJson('/api/v1/social/me', $this->h($b))
            ->assertOk()->json('friend_id');
        $req = $this->postJson('/api/v1/social/requests',
            ['friend_id' => $code], $this->h($a))->assertOk()->json('id');
        $this->postJson("/api/v1/social/requests/$req/accept", [], $this->h($b))
            ->assertOk();
    }
    private function verifiedAttempt(int $uid, string $level, int $score,
            int $rating = 3, int $elapsedMs = 60000): void {
        DB::table('attempts')->insert([
            'id' => (string) Str::uuid(), 'user_id' => $uid,
            'level_id' => $level, 'revision_id' => (string) Str::uuid(),
            'state' => 'completed', 'snapshot' => '{}', 'placed' => '[]',
            'elapsed_ms' => $elapsedMs, 'rating' => $rating, 'score' => $score,
            'completed_at' => now(), 'rank_verified' => true,
            'created_at' => now(), 'updated_at' => now(),
        ]);
    }
    private function coins(int $uid): int {
        return (int) DB::table('wallets')->where('user_id', $uid)->value('coins');
    }
    private function completeChallengeRun(array $p, string $challengeId): void {
        $attempt = $this->postJson("/api/v1/social/challenges/$challengeId/start",
            [], $this->h($p))->assertOk()->json();
        $snapshot = Json::read(DB::table('attempts')
            ->where('id', $attempt['id'])->value('snapshot'));
        $events = array_map(static fn ($piece) => [
            'event_id' => (string) Str::uuid(),
            'piece_id' => $piece['id'], 'anchor' => $piece['snap_anchor_px'],
        ], $snapshot['manifest']['pieces']);
        $this->postJson('/api/v1/attempts/'.$attempt['id'].'/events',
            ['events' => $events], $this->h($p))
            ->assertOk()->assertJsonPath('state', 'completed');
    }
    private function asyncRace(array $a, array $b): string {
        $id = $this->postJson('/api/v1/social/challenges', [
            'friend_user_id' => $this->uid($b),
            'level_id' => 'green_valley_house_001', 'mode' => 'async',
        ], $this->h($a))->assertOk()->json('id');
        $this->postJson("/api/v1/social/challenges/$id/accept", [], $this->h($b))
            ->assertOk();
        $this->completeChallengeRun($a, $id);
        $this->completeChallengeRun($b, $id);
        return $id;
    }

    public function test_friends_leaderboard_is_weekly_best_per_stage_and_friends_only(): void {
        $a = $this->player('Alpha'); $b = $this->player('Beta');
        $stranger = $this->player('Stranger'); $quiet = $this->player('Quiet');
        $this->makeFriends($a, $b);
        $this->makeFriends($a, $quiet);
        // Best per stage: the 900 replay must not add to the 1000.
        $this->verifiedAttempt($this->uid($a), 'green_valley_house_001', 1000);
        $this->verifiedAttempt($this->uid($a), 'green_valley_house_001', 900);
        $this->verifiedAttempt($this->uid($b), 'green_valley_house_001', 1500);
        $this->verifiedAttempt($this->uid($stranger), 'green_valley_house_001', 99999);
        $board = $this->getJson('/api/v1/social/leaderboard', $this->h($a))
            ->assertOk()->assertJsonPath('period', 'weekly_friends')
            ->assertJsonPath('friends_count', 2)->json();
        $this->assertSame(['Beta', 'Alpha', 'Quiet'],
            array_column($board['rows'], 'name'));
        $this->assertSame(1500, $board['rows'][0]['score']);
        $this->assertSame(1000, $board['me']['score']);
        $this->assertSame(2, $board['me']['rank']);
        $this->assertSame(0, $board['rows'][2]['score']); // zero-score friend kept
        $guest = app(Identity::class)->guest([
            'device_name' => 'Guest', 'platform' => 'android',
            'device_id' => (string) Str::uuid()]);
        $this->getJson('/api/v1/social/leaderboard', $this->h($guest))
            ->assertForbidden();
    }

    public function test_daily_gift_credits_once_per_pair_and_respects_caps(): void {
        config(['social.gift.send_cap_per_day' => 2,
            'social.gift.receive_cap_per_day' => 5]);
        $a = $this->player('Alpha'); $b = $this->player('Beta');
        $c = $this->player('Gamma'); $d = $this->player('Delta');
        $stranger = $this->player('Stranger');
        $this->makeFriends($a, $b);
        $this->makeFriends($a, $c);
        $this->makeFriends($a, $d);
        $before = $this->coins($this->uid($b));
        $gift = $this->postJson('/api/v1/social/friends/'.$this->uid($b).'/gift',
            ['kind' => 'coins'], $this->h($a))->assertOk()
            ->assertJsonPath('already_sent', false)
            ->assertJsonPath('coins', 20)->json();
        $this->assertSame($before + 20, $this->coins($this->uid($b)));
        // Same pair again today: idempotent, no second credit, kind ignored.
        $this->postJson('/api/v1/social/friends/'.$this->uid($b).'/gift',
            ['kind' => 'hints'], $this->h($a))->assertOk()
            ->assertJsonPath('already_sent', true)
            ->assertJsonPath('id', $gift['id']);
        $this->assertSame($before + 20, $this->coins($this->uid($b)));
        $this->assertDatabaseCount('friend_gifts', 1);
        // Hints gift to a second friend reaches the send cap of 2.
        $hintsBefore = (int) DB::table('wallets')
            ->where('user_id', $this->uid($c))->value('hints');
        $this->postJson('/api/v1/social/friends/'.$this->uid($c).'/gift',
            ['kind' => 'hints'], $this->h($a))->assertOk()
            ->assertJsonPath('remaining_today', 0);
        $this->assertSame($hintsBefore + 1, (int) DB::table('wallets')
            ->where('user_id', $this->uid($c))->value('hints'));
        $this->postJson('/api/v1/social/friends/'.$this->uid($d).'/gift',
            ['kind' => 'coins'], $this->h($a))->assertStatus(429)
            ->assertJsonPath('error', 'gift_daily_send_cap');
        // Non-friends and self can never receive a gift.
        $this->postJson('/api/v1/social/friends/'.$this->uid($stranger).'/gift',
            ['kind' => 'coins'], $this->h($a))->assertForbidden();
        $this->postJson('/api/v1/social/friends/'.$this->uid($a).'/gift',
            ['kind' => 'coins'], $this->h($a))->assertForbidden();
        $this->getJson('/api/v1/social/gifts', $this->h($a))->assertOk()
            ->assertJsonPath('sent_today', 2)
            ->assertJsonCount(2, 'sent_to');
    }

    public function test_gift_receive_cap_blocks_farming_one_recipient(): void {
        config(['social.gift.receive_cap_per_day' => 1]);
        $a = $this->player('Alpha'); $b = $this->player('Beta');
        $c = $this->player('Gamma');
        $this->makeFriends($a, $b);
        $this->makeFriends($c, $b);
        $this->postJson('/api/v1/social/friends/'.$this->uid($b).'/gift',
            ['kind' => 'coins'], $this->h($a))->assertOk();
        $this->postJson('/api/v1/social/friends/'.$this->uid($b).'/gift',
            ['kind' => 'coins'], $this->h($c))->assertStatus(429)
            ->assertJsonPath('error', 'gift_daily_receive_cap');
        $this->assertDatabaseCount('friend_gifts', 1);
    }

    public function test_async_challenge_reward_settles_once_with_pair_day_cap(): void {
        $a = $this->player('Alpha'); $b = $this->player('Beta');
        $this->makeFriends($a, $b);
        $coinsA = $this->coins($this->uid($a));
        $coinsB = $this->coins($this->uid($b));
        $id = $this->asyncRace($a, $b);
        $detail = $this->getJson("/api/v1/social/challenges/$id", $this->h($a))
            ->assertOk()->assertJsonPath('state', 'completed')->json();
        $rewardA = $detail['reward']['coins'];
        $this->assertGreaterThan(0, $rewardA);
        $this->assertSame($coinsA + $rewardA, $this->coins($this->uid($a)));
        $this->assertGreaterThan($coinsB, $this->coins($this->uid($b)));
        // Winner+loser (60+15) or draw (30+30); never anything else.
        $total = ($this->coins($this->uid($a)) - $coinsA)
            + ($this->coins($this->uid($b)) - $coinsB);
        $this->assertContains($total, [60, 75]);
        $this->assertSame(2, DB::table('ledger')
            ->where('reference', 'like', 'social:challenge:%:reward')->count());
        // Re-reading detail never re-credits.
        $this->getJson("/api/v1/social/challenges/$id", $this->h($b))->assertOk();
        $this->assertSame(2, DB::table('ledger')
            ->where('reference', 'like', 'social:challenge:%:reward')->count());
        // Second race against the same friend today: recorded at 0 coins.
        $coinsA2 = $this->coins($this->uid($a));
        $coinsB2 = $this->coins($this->uid($b));
        $id2 = $this->asyncRace($a, $b);
        $this->getJson("/api/v1/social/challenges/$id2", $this->h($a))
            ->assertOk()->assertJsonPath('reward.coins', 0);
        $this->assertSame($coinsA2, $this->coins($this->uid($a)));
        $this->assertSame($coinsB2, $this->coins($this->uid($b)));
        $this->assertDatabaseCount('social_challenge_rewards', 4);
    }

    public function test_club_create_join_weekly_goal_and_single_claim(): void {
        config(['social.club.weekly_goal_score' => 100]);
        $a = $this->player('Alpha'); $b = $this->player('Beta');
        $late = $this->player('Late');
        $club = $this->postJson('/api/v1/social/club',
            ['name' => 'نادي الأبطال'], $this->h($a))->assertOk()
            ->assertJsonPath('club.my_role', 'owner')
            ->assertJsonPath('club.member_count', 1)->json('club');
        $this->assertMatchesRegularExpression('/^[A-Z2-9]{8}$/', $club['code']);
        $this->postJson('/api/v1/social/club', ['name' => 'نادي آخر'], $this->h($a))
            ->assertStatus(409)->assertJsonPath('error', 'already_in_club');
        $this->postJson('/api/v1/social/club/join', ['code' => 'ZZZZZZZZ'], $this->h($b))
            ->assertStatus(404);
        $this->postJson('/api/v1/social/club/join', ['code' => $club['code']], $this->h($b))
            ->assertOk()->assertJsonPath('club.member_count', 2)
            ->assertJsonCount(2, 'club.members');
        // Re-joining the same club is idempotent.
        $this->postJson('/api/v1/social/club/join', ['code' => $club['code']], $this->h($b))
            ->assertOk()->assertJsonPath('club.member_count', 2);
        // Goal not reached yet.
        $this->postJson('/api/v1/social/club/claim-weekly', [], $this->h($a))
            ->assertStatus(409)->assertJsonPath('error', 'club_goal_not_reached');
        $this->verifiedAttempt($this->uid($a), 'green_valley_house_001', 80);
        $this->verifiedAttempt($this->uid($b), 'green_valley_house_002', 50);
        $state = $this->getJson('/api/v1/social/club', $this->h($a))->assertOk()
            ->assertJsonPath('club.weekly_goal.progress_score', 130)
            ->assertJsonPath('club.weekly_goal.reached', true)
            ->assertJsonPath('club.weekly_goal.claimable', true)->json();
        $coinsBefore = $this->coins($this->uid($a));
        $this->postJson('/api/v1/social/club/claim-weekly', [], $this->h($a))
            ->assertOk()->assertJsonPath('already_claimed', false)
            ->assertJsonPath('coins', 100);
        $this->assertSame($coinsBefore + 100, $this->coins($this->uid($a)));
        $this->postJson('/api/v1/social/club/claim-weekly', [], $this->h($a))
            ->assertOk()->assertJsonPath('already_claimed', true);
        $this->assertSame($coinsBefore + 100, $this->coins($this->uid($a)));
        // Joining after the goal with no own contribution cannot claim.
        $this->postJson('/api/v1/social/club/join', ['code' => $club['code']], $this->h($late))
            ->assertOk();
        $this->postJson('/api/v1/social/club/claim-weekly', [], $this->h($late))
            ->assertStatus(409)
            ->assertJsonPath('error', 'club_contribution_required');
        // Owner leaving promotes the oldest remaining member.
        $this->postJson('/api/v1/social/club/leave', [], $this->h($a))
            ->assertOk()->assertJsonPath('club', null);
        $this->getJson('/api/v1/social/club', $this->h($b))->assertOk()
            ->assertJsonPath('club.owner_id', $this->uid($b))
            ->assertJsonPath('club.my_role', 'owner');
        // Club-hopping cannot re-claim the same week.
        $other = $this->player('Other');
        $club2 = $this->postJson('/api/v1/social/club',
            ['name' => 'نادي ثان'], $this->h($other))->assertOk()->json('club');
        $this->postJson('/api/v1/social/club/join', ['code' => $club2['code']], $this->h($a))
            ->assertOk();
        $this->postJson('/api/v1/social/club/claim-weekly', [], $this->h($a))
            ->assertOk()->assertJsonPath('already_claimed', true);
        $this->assertSame($coinsBefore + 100, $this->coins($this->uid($a)));
    }

    public function test_share_card_is_server_composed_for_rank_and_challenge(): void {
        $a = $this->player('Alpha'); $b = $this->player('Beta');
        $outsider = $this->player('Outsider');
        $this->makeFriends($a, $b);
        $this->verifiedAttempt($this->uid($a), 'green_valley_house_001', 700);
        $card = $this->getJson('/api/v1/social/share-card', $this->h($a))
            ->assertOk()->assertJsonPath('card.kind', 'weekly_friends')
            ->assertJsonPath('card.rank', 1)
            ->assertJsonPath('card.score', 700)->json();
        $this->assertStringContainsString('#1', $card['text_ar']);
        $this->assertStringContainsString('700', $card['text_en']);
        $id = $this->asyncRace($a, $b);
        $race = $this->getJson("/api/v1/social/share-card?challenge_id=$id", $this->h($a))
            ->assertOk()->assertJsonPath('card.kind', 'challenge')
            ->assertJsonPath('card.opponent_name', 'Beta')->json();
        $this->assertNotNull($race['card']['my_score']);
        $this->assertStringContainsString('PuzzleQuest', $race['text_ar']);
        // Non-participants cannot mint a card for someone else's race.
        $this->getJson("/api/v1/social/share-card?challenge_id=$id", $this->h($outsider))
            ->assertStatus(404);
    }
}
