<?php
namespace Tests\Feature;
use App\Services\PlayerStreak;
use Carbon\CarbonImmutable;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\Exceptions\HttpResponseException;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Tests\TestCase;

/**
 * Unified player streak contract: stored-timezone local days, idempotent
 * activity/freeze/grant, one-day freeze bridge, calendar payload and
 * guest merge. The client never supplies a date or a balance.
 */
final class PlayerStreakTest extends TestCase {
    use RefreshDatabase;

    private function user(?string $timezone = null, bool $guest = false): int {
        return DB::table('users')->insertGetId([
            'name' => 'Streak QA', 'email' => Str::uuid().'@example.test',
            'password' => 'x', 'is_guest' => $guest, 'status' => 'active',
            'timezone' => $timezone, 'created_at' => now(), 'updated_at' => now()]);
    }
    private function at(string $utc): void {
        $this->travelTo(CarbonImmutable::parse($utc));
    }
    private function fails(callable $fn, string $code): void {
        try { $fn(); $this->fail("expected {$code}"); }
        catch (HttpResponseException $e) {
            $this->assertSame($code, $e->getResponse()->getData(true)['error'] ?? null);
        }
    }

    public function test_local_day_uses_stored_timezone_not_utc_or_client(): void {
        // 22:30 UTC is already tomorrow in Cairo (UTC+2 in December).
        $uid = $this->user('Africa/Cairo');
        $this->at('2026-12-29T22:30:00Z');
        $state = app(PlayerStreak::class)->recordActivity($uid);
        $this->assertSame('Africa/Cairo', $state['timezone']);
        $this->assertSame('2026-12-30', $state['local_date']);
        $this->assertSame(1, $state['current_streak']);
        $this->assertDatabaseHas('player_streak_days',
            ['user_id' => $uid, 'local_date' => '2026-12-30', 'state' => 'active']);
        // Same local day again (still 2026-12-30 in Cairo): duplicate.
        $this->at('2026-12-30T10:00:00Z');
        $again = app(PlayerStreak::class)->recordActivity($uid);
        $this->assertTrue($again['duplicate']);
        $this->assertSame(1, $again['current_streak']);
        $this->assertDatabaseCount('player_streak_days', 1);
    }

    public function test_timezone_set_validated_and_rate_limited(): void {
        $uid = $this->user();
        $this->at('2026-12-29T12:00:00Z');
        $svc = app(PlayerStreak::class);
        $this->assertSame('UTC', $svc->state($uid)['timezone']);
        $this->fails(fn() => $svc->setTimezone($uid, 'Mars/Olympus'),
            'streak_timezone_invalid');
        $set = $svc->setTimezone($uid, 'Africa/Cairo');
        $this->assertFalse($set['duplicate']);
        $this->assertTrue($set['timezone_confirmed']);
        $this->assertSame('Africa/Cairo',
            DB::table('users')->where('id', $uid)->value('timezone'));
        $this->fails(fn() => $svc->setTimezone($uid, 'Pacific/Kiritimati'),
            'streak_timezone_change_too_soon');
        $this->at('2027-01-29T12:00:00Z');
        $this->assertSame('Pacific/Kiritimati',
            $svc->setTimezone($uid, 'Pacific/Kiritimati')['timezone']);
    }

    public function test_consecutive_days_milestone_freeze_and_reset_after_gap(): void {
        $uid = $this->user('UTC');
        $svc = app(PlayerStreak::class);
        for ($day = 1; $day <= 7; $day++) {
            $this->at(sprintf('2026-12-%02dT12:00:00Z', $day));
            $state = $svc->recordActivity($uid);
        }
        $this->assertSame(7, $state['current_streak']);
        $this->assertTrue($state['freeze_earned']);
        $this->assertSame(1, $state['freeze_balance']);
        // Skip two days: streak is dead, freeze cannot resurrect it.
        $this->at('2026-12-10T12:00:00Z');
        $this->assertSame(0, $svc->state($uid)['current_streak']);
        $this->assertSame(7, $svc->state($uid)['longest_streak']);
        $this->fails(fn() => $svc->applyFreeze($uid, 'freeze-too-late'),
            'streak_freeze_not_eligible');
        $this->assertSame(1, $svc->recordActivity($uid)['current_streak']);
    }

    public function test_freeze_bridges_one_missed_day_exactly_once(): void {
        $uid = $this->user('UTC');
        $svc = app(PlayerStreak::class);
        $svc->grantFreezes($uid, 2, 'grant-1');
        $dup = $svc->grantFreezes($uid, 2, 'grant-1');
        $this->assertTrue($dup['duplicate']);
        $this->assertSame(2, $dup['freeze_balance']);
        $this->at('2026-12-01T12:00:00Z'); $svc->recordActivity($uid);
        $this->at('2026-12-02T12:00:00Z'); $svc->recordActivity($uid);
        // Miss 12-03; on 12-04 the freeze covers yesterday before playing.
        $this->at('2026-12-04T12:00:00Z');
        $before = $svc->state($uid);
        $this->assertTrue($before['freeze_available']);
        $this->assertSame('2026-12-03', $before['freeze_for_date']);
        $frozen = $svc->applyFreeze($uid, 'freeze-1');
        $this->assertFalse($frozen['duplicate']);
        $this->assertSame('2026-12-03', $frozen['frozen_date']);
        $this->assertSame(3, $frozen['current_streak']);
        $this->assertSame(1, $frozen['freeze_balance']);
        // Retry same operation, then a new operation for the same day:
        // neither consumes another freeze.
        $this->assertTrue($svc->applyFreeze($uid, 'freeze-1')['duplicate']);
        $again = $svc->applyFreeze($uid, 'freeze-2');
        $this->assertTrue($again['duplicate']);
        $this->assertSame(1, $again['freeze_balance']);
        $this->assertSame(4, $svc->recordActivity($uid)['current_streak']);
        // Operation id reuse across kinds conflicts.
        $this->fails(fn() => $svc->grantFreezes($uid, 1, 'freeze-1'),
            'streak_operation_conflict');
    }

    public function test_freeze_after_todays_activity_restores_run(): void {
        $uid = $this->user('UTC');
        $svc = app(PlayerStreak::class);
        $svc->grantFreezes($uid, 1, 'grant-x');
        $this->at('2026-12-01T12:00:00Z'); $svc->recordActivity($uid);
        $this->at('2026-12-02T12:00:00Z'); $svc->recordActivity($uid);
        $this->at('2026-12-04T12:00:00Z');
        $this->assertSame(1, $svc->recordActivity($uid)['current_streak']);
        $restored = $svc->applyFreeze($uid, 'freeze-late');
        $this->assertSame(4, $restored['current_streak']);
        $this->assertSame(0, $restored['freeze_balance']);
    }

    public function test_calendar_payload_states(): void {
        $uid = $this->user('UTC');
        $svc = app(PlayerStreak::class);
        $svc->grantFreezes($uid, 1, 'grant-cal');
        $this->at('2026-12-01T12:00:00Z'); $svc->recordActivity($uid);
        $this->at('2026-12-03T12:00:00Z');
        $svc->applyFreeze($uid, 'freeze-cal');
        $calendar = $svc->calendar($uid, '2026-12');
        $this->assertSame('2026-12', $calendar['month']);
        $this->assertCount(31, $calendar['days']);
        $byDate = collect($calendar['days'])->keyBy('date');
        $this->assertSame('active', $byDate['2026-12-01']['state']);
        $this->assertSame('frozen', $byDate['2026-12-02']['state']);
        $this->assertSame('today_pending', $byDate['2026-12-03']['state']);
        $this->assertTrue($byDate['2026-12-03']['is_today']);
        $this->assertSame('future', $byDate['2026-12-04']['state']);
        $this->fails(fn() => $svc->calendar($uid, '2026-13'),
            'streak_calendar_month_invalid');
        $this->fails(fn() => $svc->calendar($uid, '2028-01'),
            'streak_calendar_month_out_of_range');
    }

    public function test_guest_merge_unions_days_and_is_idempotent(): void {
        $guest = $this->user('Africa/Cairo', true);
        $target = $this->user('UTC');
        $svc = app(PlayerStreak::class);
        $svc->grantFreezes($guest, 1, 'guest-grant');
        $svc->grantFreezes($target, 1, 'target-grant');
        $this->at('2026-12-01T12:00:00Z');
        $svc->recordActivity($guest); $svc->recordActivity($target);
        $this->at('2026-12-02T12:00:00Z');
        $svc->recordActivity($guest);
        $this->at('2026-12-03T12:00:00Z');
        $merged = $svc->mergeGuest($guest, $target);
        $this->assertSame(1, $merged['merged_days']); // only 12-02 was new
        $this->assertSame('UTC', $merged['timezone']); // target timezone kept
        $this->assertSame(2, $merged['freeze_balance']);
        $this->assertSame(2, $merged['longest_streak']);
        $this->assertDatabaseMissing('player_streaks', ['user_id' => $guest]);
        $again = $svc->mergeGuest($guest, $target);
        $this->assertTrue($again['duplicate']);
        $this->assertSame(2, $again['freeze_balance']);
        $this->assertDatabaseCount('player_streak_days', 2);
    }

    public function test_pure_helpers(): void {
        $dates = ['2026-12-01', '2026-12-02', '2026-12-04', '2026-12-05', '2026-12-06'];
        $this->assertSame(3, PlayerStreak::contiguousEnding($dates, '2026-12-06'));
        $this->assertSame(0, PlayerStreak::contiguousEnding($dates, '2026-12-07'));
        $this->assertSame(3, PlayerStreak::longestRun($dates));
        $this->assertTrue(PlayerStreak::validTimezone('Africa/Cairo'));
        $this->assertFalse(PlayerStreak::validTimezone('UTC+2'));
    }
}
