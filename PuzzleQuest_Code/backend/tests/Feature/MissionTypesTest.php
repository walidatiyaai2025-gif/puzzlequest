<?php
namespace Tests\Feature;

use App\Services\{Identity,Rewards};
use App\Support\Json;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\Exceptions\HttpResponseException;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Tests\TestCase;

/**
 * Extended mission types: coins_earned, building_upgrades, wheel_spins.
 * Aggregation is server-side from the wallet ledger / claims; periods are
 * UTC (daily 00:00 UTC, weekly Monday 00:00 UTC, app timezone is UTC).
 */
final class MissionTypesTest extends TestCase {
    use RefreshDatabase;

    protected function setUp(): void {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
        // Wednesday 2026-12-16 12:00 UTC; weekly cycle starts Mon 2026-12-14.
        $this->travelTo(\Carbon\CarbonImmutable::parse('2026-12-16 12:00:00','UTC'));
    }

    private function player(): int {
        return (int)app(Identity::class)->guest([
            'device_name'=>'Mission types test','platform'=>'android',
            'device_id'=>(string)Str::uuid()])['player']['id'];
    }

    private function ledger(int $uid,string $reference,array $delta,string $at): void {
        DB::table('ledger')->insert([
            'id'=>(string)Str::uuid(),'user_id'=>$uid,'reference'=>$reference,
            'delta'=>Json::encode($delta),'balance'=>'{}','metadata'=>'{}',
            'created_at'=>$at]);
    }

    private function claim(int $uid,string $type,string $reference,string $at): void {
        DB::table('claims')->insert([
            'user_id'=>$uid,'type'=>$type,'reference'=>$reference,'created_at'=>$at]);
    }

    private function rows(int $uid): \Illuminate\Support\Collection {
        return collect(app(Rewards::class)->missions($uid))->keyBy('id');
    }

    public function test_new_types_aggregate_from_ledger_and_claims(): void {
        $one=$this->player();$two=$this->player();
        // coins_earned today: 500 + 100; excluded: purchase debit, hints-only
        // delta, mission-claim credit (self-loop), starter gift 'initial'
        // (created by guest registration at travelled now).
        $this->ledger($one,'first:level_a',['coins'=>500],'2026-12-16 09:00:00');
        $this->ledger($one,'daily:2026-12-16',['coins'=>100,'hints'=>1],'2026-12-16 09:05:00');
        $this->ledger($one,'purchase:op1',['coins'=>-50,'hints'=>3],'2026-12-16 09:10:00');
        $this->ledger($one,'ad:xyz',['hints'=>1],'2026-12-16 09:15:00');
        $this->ledger($one,'mission:daily_player:2026-12-16',['coins'=>75],'2026-12-16 09:20:00');
        // Yesterday (same week): weekly only. Last week: neither.
        $this->ledger($one,'first:level_b',['coins'=>200],'2026-12-15 09:00:00');
        $this->ledger($one,'first:level_c',['coins'=>999],'2026-12-10 09:00:00');
        // Another player's earnings never leak in.
        $this->ledger($two,'first:level_a',['coins'=>5000],'2026-12-16 09:00:00');

        // building_upgrades: one ledger row per stage transition.
        $this->ledger($one,'building:cottage:1',['coins'=>-100],'2026-12-16 10:00:00');
        $this->ledger($one,'building:cottage:2',['coins'=>-200],'2026-12-15 10:00:00');
        $this->ledger($one,'building:windmill:1',['coins'=>-150],'2026-12-10 10:00:00');

        // wheel_spins: claims of type exactly 'wheel_spin'.
        $this->claim($one,'wheel_spin','spin-1','2026-12-16 08:00:00');
        $this->claim($one,'wheel_spin','spin-2','2026-12-16 08:30:00');
        $this->claim($one,'wheel_spin','spin-3','2026-12-15 08:00:00');
        $this->claim($one,'wheel_spin','spin-0','2026-12-10 08:00:00');
        $this->claim($one,'wheel_spin_bonus','spin-x','2026-12-16 08:45:00');

        $rows=$this->rows($one);
        $this->assertSame(600,$rows['daily_coin_collector']['progress']);
        $this->assertSame(800,$rows['weekly_coin_collector']['progress']);
        $this->assertSame(1,$rows['daily_builder']['progress']);
        $this->assertSame(2,$rows['weekly_builder']['progress']);
        $this->assertSame(2,$rows['daily_wheel_spinner']['progress']);
        $this->assertSame(3,$rows['weekly_wheel_spinner']['progress']);
        $this->assertTrue($rows['daily_coin_collector']['eligible']);
        $this->assertFalse($rows['weekly_coin_collector']['eligible']);
        $this->assertSame('2026-12-16',$rows['daily_coin_collector']['cycle']);
        $this->assertSame('2026-12-14',$rows['weekly_coin_collector']['cycle']);
    }

    public function test_period_boundaries_are_utc_midnight_and_monday(): void {
        $uid=$this->player();
        $this->ledger($uid,'first:mon',['coins'=>10],'2026-12-14 00:00:00');   // Mon 00:00 UTC: weekly
        $this->ledger($uid,'first:sun',['coins'=>1000],'2026-12-13 23:59:59'); // before week: neither
        $this->ledger($uid,'first:today',['coins'=>20],'2026-12-16 00:00:00'); // today 00:00 UTC: daily
        $this->ledger($uid,'first:yday',['coins'=>40],'2026-12-15 23:59:59');  // yesterday: weekly only
        $this->claim($uid,'wheel_spin','edge-mon','2026-12-14 00:00:00');
        $this->claim($uid,'wheel_spin','edge-sun','2026-12-13 23:59:59');

        $rows=$this->rows($uid);
        $this->assertSame(20,$rows['daily_coin_collector']['progress']);
        $this->assertSame(70,$rows['weekly_coin_collector']['progress']);
        $this->assertSame(0,$rows['daily_wheel_spinner']['progress']);
        $this->assertSame(1,$rows['weekly_wheel_spinner']['progress']);
    }

    public function test_claim_once_and_mission_credit_does_not_farm_coins_earned(): void {
        $uid=$this->player();
        $this->ledger($uid,'first:level_a',['coins'=>250],'2026-12-16 09:00:00');
        $before=(int)DB::table('wallets')->where('user_id',$uid)->value('coins');

        $result=app(Rewards::class)->mission($uid,'daily_coin_collector');
        $reward=(int)collect(config('puzzlequest.rules.missions.daily'))
            ->firstWhere('id','daily_coin_collector')['reward_coins'];
        $this->assertSame($before+$reward,$result['wallet']['coins']);

        // The mission credit itself must not raise coins_earned progress.
        $rows=$this->rows($uid);
        $this->assertSame(250,$rows['daily_coin_collector']['progress']);
        $this->assertTrue($rows['daily_coin_collector']['claimed']);

        try {
            app(Rewards::class)->mission($uid,'daily_coin_collector');
            $this->fail('Second claim in the same cycle must be rejected');
        } catch (HttpResponseException $e) {
            // Json::fail() aborts with a JSON response, which Laravel wraps
            // in HttpResponseException (not Symfony's HttpException).
            $this->assertSame(409,$e->getResponse()->getStatusCode());
        }
        $this->assertSame(1,DB::table('claims')->where('user_id',$uid)
            ->where('type','mission')
            ->where('reference','daily_coin_collector:2026-12-16')->count());
        $this->assertSame(1,DB::table('ledger')->where('user_id',$uid)
            ->where('reference','mission:daily_coin_collector:2026-12-16')->count());
        $this->assertSame($before+$reward,
            (int)DB::table('wallets')->where('user_id',$uid)->value('coins'));
    }

    public function test_wheel_spin_mission_claims_through_existing_flow(): void {
        $uid=$this->player();
        $this->claim($uid,'wheel_spin','spin-1','2026-12-16 08:00:00');
        $before=(int)DB::table('wallets')->where('user_id',$uid)->value('coins');
        $result=app(Rewards::class)->mission($uid,'daily_wheel_spinner');
        $this->assertGreaterThan($before,$result['wallet']['coins']);
        $this->assertTrue($this->rows($uid)['daily_wheel_spinner']['claimed']);
    }

    public function test_config_has_daily_and_weekly_variants_with_ar_en_names(): void {
        $ids=[];
        foreach(['daily','weekly'] as $period){
            $types=array_column(config('puzzlequest.rules.missions.'.$period),'type');
            foreach(['coins_earned','building_upgrades','wheel_spins'] as $type)
                $this->assertContains($type,$types,"$period missing $type");
            foreach(config('puzzlequest.rules.missions.'.$period) as $m){
                $ids[]=$m['id'];
                $this->assertGreaterThan(0,(int)$m['target']);
                $this->assertGreaterThan(0,(int)$m['reward_coins']);
                if(in_array($m['type'],['coins_earned','building_upgrades','wheel_spins'],true)){
                    $this->assertNotEmpty($m['name']['ar']??null,$m['id'].' Arabic name');
                    $this->assertNotEmpty($m['name']['en']??null,$m['id'].' English name');
                }
            }
        }
        $this->assertSame($ids,array_values(array_unique($ids)),'mission ids unique');
    }
}
