<?php
namespace Tests\Feature;
use Tests\TestCase;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\{DB,Crypt};
use Illuminate\Support\Str;
use App\Services\{Identity,LocalSchedule,Notifications};
use App\Support\Json;
use Carbon\CarbonImmutable;
use Database\Seeders\DatabaseSeeder;

/**
 * Retention push: daily_ready / streak_risk / village_done.
 * Opt-in, quiet hours in the recipient timezone, frequency caps,
 * idempotency and deep-link targets. No FCM HTTP is exercised here;
 * decision() is the dispatch gate dispatchDue() applies per delivery.
 */
final class PushRetentionTest extends TestCase {
    use RefreshDatabase;
    protected function setUp(): void {parent::setUp();$this->seed(DatabaseSeeder::class);}

    private function player(?string $zone='UTC',array $prefs=['push'=>true]): int {
        $p=app(Identity::class)->guest(['device_name'=>'Test','platform'=>'android',
            'device_id'=>(string)Str::uuid()]);
        $uid=$p['player']['id'];
        DB::table('users')->where('id',$uid)->update(['is_guest'=>false,
            'email_verified_at'=>now(),'timezone'=>$zone,
            'preferences'=>Json::encode($prefs)]);
        DB::table('push_devices')->insert(['id'=>(string)Str::uuid(),'user_id'=>$uid,
            'api_token_id'=>DB::table('api_tokens')->where('user_id',$uid)->value('id'),
            'token'=>Crypt::encryptString('fake-device-token'),
            'token_hash'=>hash('sha256',Str::uuid()),'platform'=>'android',
            'permission'=>true,'active'=>true,'created_at'=>now(),'updated_at'=>now()]);
        return $uid;
    }
    private function decide(string $campaignId,int $uid): array {
        $d=DB::table('push_deliveries')->where('campaign_id',$campaignId)->first();
        $c=DB::table('push_campaigns')->where('id',$campaignId)->first();
        return app(Notifications::class)->decision($d,$c,DB::table('users')->find($uid));
    }
    private function markSent(string $campaignId,int $uid,int $hoursAgo): void {
        DB::table('push_deliveries')->where('campaign_id',$campaignId)
            ->update(['state'=>'sent_to_provider',
                'attempted_at'=>now()->subHours($hoursAgo),'updated_at'=>now()]);
    }

    public function test_opt_in_required_and_no_rows_for_opted_out(): void {
        $this->travelTo(CarbonImmutable::parse('2026-12-29T10:00:00Z'));
        $off=$this->player('UTC',['push'=>false]);
        $r=app(Notifications::class)->dailyReady($off,'2026-12-29');
        $this->assertSame(['suppressed','preference_disabled'],[$r['state'],$r['reason']]);
        $this->assertSame(0,DB::table('push_campaigns')->count());
        $this->assertSame(0,DB::table('inbox')->where('user_id',$off)->count());
        // Retention-specific opt-out beats the master toggle; promotional
        // consent is neither required nor implied.
        $retentionOff=$this->player('UTC',['push'=>true,'retention_push'=>false]);
        $r=app(Notifications::class)->streakRisk($retentionOff,'2026-12-29',5);
        $this->assertSame('retention_opt_out',$r['reason']);
        $on=$this->player('UTC',['push'=>true,'promotional_push'=>false]);
        $r=app(Notifications::class)->dailyReady($on,'2026-12-29');
        $this->assertSame('scheduled',$r['state']);
        $this->assertSame('daily_challenge',$r['screen']);
    }

    public function test_daily_ready_waits_for_local_morning_with_jitter_and_is_idempotent(): void {
        // 04:30 UTC = 23:30 previous day in New York (quiet), 13:30 in Tokyo.
        $this->travelTo(CarbonImmutable::parse('2026-12-29T04:30:00Z'));
        $ny=$this->player('America/New_York');
        $r=app(Notifications::class)->dailyReady($ny,'2026-12-29');
        $this->assertSame('scheduled',$r['state']);
        $dueLocal=CarbonImmutable::parse($r['due_at'])->setTimezone('America/New_York');
        $this->assertSame('2026-12-29',$dueLocal->format('Y-m-d'));
        $this->assertSame(9,$dueLocal->hour); // 09:00 + <60m jitter, never 08:00 sharp for all
        $again=app(Notifications::class)->dailyReady($ny,'2026-12-29');
        $this->assertSame('duplicate',$again['state']);
        $this->assertSame($r['campaign_id'],$again['campaign_id']);
        $this->assertSame(1,DB::table('push_deliveries')->where('user_id',$ny)->count());
        $this->assertSame(1,DB::table('inbox')->where('user_id',$ny)
            ->where('logical_id','retention:daily_ready:2026-12-29')->count());
        $target=Json::read(DB::table('push_campaigns')->where('id',$r['campaign_id'])->value('target'));
        $this->assertSame(['screen'=>'daily_challenge','kind'=>'daily_ready',
            'logical_id'=>'2026-12-29','date_utc'=>'2026-12-29'],$target);
    }

    public function test_streak_risk_evening_window_and_late_suppression(): void {
        $this->travelTo(CarbonImmutable::parse('2026-12-29T12:00:00Z')); // 07:00 NY
        $uid=$this->player('America/New_York');
        $r=app(Notifications::class)->streakRisk($uid,'2026-12-29',6);
        $dueLocal=CarbonImmutable::parse($r['due_at'])->setTimezone('America/New_York');
        $this->assertSame(19,$dueLocal->hour);
        $this->assertLessThan(30,$dueLocal->minute);
        // After 21:00 local there is no enqueue at all.
        $late=$this->player('UTC');
        $this->travelTo(CarbonImmutable::parse('2026-12-29T21:30:00Z'));
        $r=app(Notifications::class)->streakRisk($late,'2026-12-29',6);
        $this->assertSame(['suppressed','outside_send_window'],[$r['state'],$r['reason']]);
    }

    public function test_village_done_quiet_hours_defer_to_morning_not_0800_burst(): void {
        $this->travelTo(CarbonImmutable::parse('2026-12-29T23:15:00Z')); // quiet in UTC
        $uid=$this->player('UTC');
        $r=app(Notifications::class)->villageDone($uid,'scene-1',['scene_id'=>'scene-1']);
        $due=CarbonImmutable::parse($r['due_at']);
        $this->assertSame('2026-12-30',$due->format('Y-m-d'));
        $this->assertSame(9,$due->hour);
        $this->assertSame('village',$r['screen']);
        // Daytime village completion is immediate.
        $this->travelTo(CarbonImmutable::parse('2026-12-30T10:00:00Z'));
        $r=app(Notifications::class)->villageDone($uid,'scene-2',['scene_id'=>'scene-2']);
        $this->assertSame('2026-12-30T10:00:00+00:00',$r['due_at']);
        $this->assertSame(['send',null],$this->decide($r['campaign_id'],$uid));
    }

    public function test_dispatch_rechecks_opt_out_staleness_and_completion(): void {
        $this->travelTo(CarbonImmutable::parse('2026-12-29T10:00:00Z'));
        $uid=$this->player('UTC');
        $r=app(Notifications::class)->dailyReady($uid,'2026-12-29');
        DB::table('users')->where('id',$uid)
            ->update(['preferences'=>Json::encode(['push'=>true,'daily_ready_push'=>false])]);
        $this->assertSame(['suppress','retention_opt_out'],$this->decide($r['campaign_id'],$uid));
        DB::table('users')->where('id',$uid)
            ->update(['preferences'=>Json::encode(['push'=>true])]);
        $this->travelTo(CarbonImmutable::parse('2026-12-30T10:00:00Z'));
        // Isolate staleness from campaign expiry.
        DB::table('push_campaigns')->where('id',$r['campaign_id'])
            ->update(['expires_at'=>now()->addDay()]);
        $this->assertSame(['suppress','retention_stale'],$this->decide($r['campaign_id'],$uid));
    }

    public function test_retention_caps_kind_gap_and_total(): void {
        $this->travelTo(CarbonImmutable::parse('2026-12-29T10:00:00Z'));
        $uid=$this->player('UTC');
        $daily=app(Notifications::class)->dailyReady($uid,'2026-12-29');
        $this->markSent($daily['campaign_id'],$uid,1); // sent 09:00
        // Same kind again inside 24h: capped even with a new logical id.
        $again=app(Notifications::class)->retention($uid,'daily_ready','2026-12-29b',
            ['date_utc'=>'2026-12-29']);
        $this->assertSame(['suppress','retention_kind_cap_24h'],
            $this->decide($again['campaign_id'],$uid));
        // Different kind inside the 3h gap: deferred, not stacked.
        $village=app(Notifications::class)->villageDone($uid,'scene-9',['scene_id'=>'scene-9']);
        [$action,$next]=$this->decide($village['campaign_id'],$uid);
        $this->assertSame('defer',$action);
        $this->assertSame('12:00',$next->format('H:i'));
        // After the gap it may send (still under the 2/24h total cap).
        $this->travelTo(CarbonImmutable::parse('2026-12-29T12:05:00Z'));
        $this->assertSame(['send',null],$this->decide($village['campaign_id'],$uid));
    }

    public function test_missing_timezone_parks_then_reschedule_recomputes(): void {
        $this->travelTo(CarbonImmutable::parse('2026-12-29T10:00:00Z'));
        $uid=$this->player(null);
        $r=app(Notifications::class)->dailyReady($uid,'2026-12-29');
        $this->assertSame('waiting_timezone',$r['state']);
        $this->assertNull($r['due_at']);
        app(Notifications::class)->reschedule($uid,'Africa/Cairo');
        $d=DB::table('push_deliveries')->where('campaign_id',$r['campaign_id'])->first();
        $this->assertSame('pending',$d->state);
        $this->assertSame('Africa/Cairo',$d->timezone);
        $this->assertSame(9,CarbonImmutable::parse($d->due_at)
            ->setTimezone('Africa/Cairo')->hour);
    }

    public function test_local_schedule_quiet_and_dst_wall_clock(): void {
        $zone='America/New_York';
        // Spring forward 2026-03-08: 09:00 local is 13:00 UTC (EDT), not 14:00.
        $this->assertSame('13:00',LocalSchedule::wallTimeOn('2026-03-08','09:00',$zone)
            ->format('H:i'));
        $this->assertTrue(LocalSchedule::isQuietAt(
            CarbonImmutable::parse('2026-12-29T03:00:00Z'),$zone)); // 22:00 EST
        $this->assertFalse(LocalSchedule::isQuietAt(
            CarbonImmutable::parse('2026-12-29T13:00:00Z'),$zone)); // 08:00 EST
        $next=LocalSchedule::nextAllowed(CarbonImmutable::parse('2026-12-29T04:00:00Z'),$zone);
        $this->assertSame('08:00',$next->setTimezone($zone)->format('H:i'));
        $this->assertFalse(LocalSchedule::isValidZone('Not/AZone'));
        $this->assertFalse(LocalSchedule::isValidZone(null));
    }
}
