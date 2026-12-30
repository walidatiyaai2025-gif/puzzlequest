<?php
namespace Tests\Feature;
use App\Services\Wallet;
use App\Support\Json;
use Carbon\CarbonImmutable;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\{DB,Cache};
use Illuminate\Support\Str;
use Tests\TestCase;

/**
 * Convergence gate (PR #49) — gaps not covered by DoubleRewardTest,
 * AdmobCallbackProbeTest or WheelTest:
 *  - one AdMob transaction_id can never credit two different requests;
 *  - a granted request replayed under a different transaction conflicts;
 *  - wheel spin retry with the same Idempotency-Key replays, never re-pays.
 * Social gifts/club/league have no backend routes yet (client models only,
 * see docs/24_MEGA_SOCIAL_AR.md) so there is nothing server-side to test
 * for them here; friends/challenges are covered by FriendsArenaTest.
 */
final class ConvergenceAdsRetentionTest extends TestCase {
    use RefreshDatabase;
    protected function setUp(): void {
        parent::setUp();$this->seed(DatabaseSeeder::class);
        $this->travelTo(CarbonImmutable::parse('2026-12-20T12:00:00Z'));
    }
    private function guest(): array {
        return $this->postJson('/api/v1/auth/guest',
            ['device_name'=>'Convergence QA','platform'=>'android',
             'device_id'=>(string)Str::uuid()])->assertCreated()->json();
    }
    private function headers(array $u,?string $key=null): array {
        return ['Authorization'=>'Bearer '.$u['access_token'],
                'Idempotency-Key'=>$key??(string)Str::uuid()];
    }
    private function completeFirst(array $u): string {
        $id=$this->postJson('/api/v1/attempts',
            ['level_id'=>'green_valley_house_001','offline'=>false],
            $this->headers($u))->assertCreated()->json('id');
        $a=DB::table('attempts')->where('id',$id)->first();
        $events=array_map(fn($p)=>['event_id'=>(string)Str::uuid(),
            'piece_id'=>$p['id'],'anchor'=>$p['snap_anchor_px']],
            Json::read($a->snapshot)['manifest']['pieces']);
        $this->postJson('/api/v1/attempts/'.$id.'/events',
            ['events'=>$events],$this->headers($u))->assertOk();
        return $id;
    }
    private function enableAds(): void {
        app(\App\Services\Settings::class)->set('legal_approved',true);
        app(\App\Services\Settings::class)->set('ad_monetization',[
            'production_live'=>false,'banner_enabled'=>false,
            'interstitial_enabled'=>false,'rewarded_enabled'=>true,
            'units'=>['android_rewarded'=>'ca-app-pub-3218037275900725/0123456789'],
        ]);
        app(\App\Services\AdConfiguration::class)->setProductionLive(true);
    }
    private function doubleRequest(array $u,string $attempt): array {
        return $this->postJson('/api/v1/ads/requests',
            ['attempt_id'=>$attempt,'type'=>'double_reward','platform'=>'android'],
            $this->headers($u))->assertCreated()->json();
    }
    private function ssvUrl(int $uid,array $request,string $transaction): string {
        $key=openssl_pkey_new(['config'=>__DIR__.'/../Fixtures/openssl.cnf',
            'private_key_type'=>OPENSSL_KEYTYPE_EC,'curve_name'=>'prime256v1']);
        Cache::put('admob:ssv:keys',
            [['keyId'=>41,'pem'=>openssl_pkey_get_details($key)['key']]],3600);
        $query=http_build_query(['ad_network'=>'1',
            'ad_unit'=>'ca-app-pub-3218037275900725/0123456789',
            'custom_data'=>$request['reward_request_id'],'reward_amount'=>'1',
            'reward_item'=>'puzzle_reward',
            'timestamp'=>(string)(now()->timestamp*1000),
            'transaction_id'=>$transaction,'user_id'=>(string)$uid],
            '','&',PHP_QUERY_RFC3986);
        openssl_sign($query,$signature,$key,OPENSSL_ALGO_SHA256);
        return '/api/v1/ads/ssv?'.$query.'&signature='.
            rtrim(strtr(base64_encode($signature),'+/','-_'),'=').'&key_id=41';
    }
    private function coins(int $uid): int {
        return app(Wallet::class)->balance($uid)['coins'];
    }

    public function test_ssv_transaction_id_cannot_credit_two_requests(): void {
        $this->enableAds();
        $a=$this->guest();$b=$this->guest();
        $reqA=$this->doubleRequest($a,$this->completeFirst($a));
        $reqB=$this->doubleRequest($b,$this->completeFirst($b));
        $this->assertSame(800,$this->coins($a['player']['id']));
        $this->assertSame(800,$this->coins($b['player']['id']));

        $this->getJson($this->ssvUrl($a['player']['id'],$reqA,'conv-tx-1'))
            ->assertOk()->assertJsonPath('accepted',true);
        $this->assertSame(1300,$this->coins($a['player']['id']));

        // Same provider transaction, different signed request: fail closed.
        $this->getJson($this->ssvUrl($b['player']['id'],$reqB,'conv-tx-1'))
            ->assertStatus(409)->assertJsonPath('error','ssv_transaction_reused');
        $this->assertSame(800,$this->coins($b['player']['id']));
        $this->assertSame('pending',DB::table('reward_requests')
            ->where('id',$reqB['reward_request_id'])->value('state'));
    }

    public function test_granted_ssv_replayed_with_new_transaction_conflicts(): void {
        $this->enableAds();
        $u=$this->guest();$uid=$u['player']['id'];
        $request=$this->doubleRequest($u,$this->completeFirst($u));
        $this->getJson($this->ssvUrl($uid,$request,'conv-tx-2'))
            ->assertOk()->assertJsonPath('accepted',true);
        $this->assertSame(1300,$this->coins($uid));

        // Exact replay = duplicate (covered elsewhere); a *different*
        // transaction for the already-granted request must conflict.
        $this->getJson($this->ssvUrl($uid,$request,'conv-tx-3'))
            ->assertStatus(409)->assertJsonPath('error','ssv_transaction_conflict');
        $this->assertSame(1300,$this->coins($uid));
        $this->assertSame(1,DB::table('ledger')->where('user_id',$uid)
            ->where('reference','like','double:%')->count());
    }

    public function test_wheel_spin_retry_same_idempotency_key_replays_once(): void {
        config(['wheel.tiers'=>[
            ['min_streak'=>1,'prizes'=>[['id'=>'coins_10','label_ar'=>'١٠',
                'label_en'=>'10','coins'=>10,'hints'=>0,'weight'=>1]]],
        ]]);
        $u=$this->guest();$uid=$u['player']['id'];
        $key=(string)Str::uuid();
        $first=$this->postJson('/api/v1/rewards/wheel/spin',[],
            $this->headers($u,$key))->assertOk()
            ->assertJsonPath('prize.coins',10)
            ->assertJsonPath('wallet.coins',310)->json();
        // Network retry of the very same operation: replay, no second prize
        // and no wheel_free_spin_used error for the legitimate retry.
        $retry=$this->postJson('/api/v1/rewards/wheel/spin',[],
            $this->headers($u,$key))->assertOk()
            ->assertHeader('Idempotency-Replayed','true')->json();
        $this->assertSame($first['prize'],$retry['prize']);
        $this->assertSame(310,$this->coins($uid));
        $this->assertSame(1,DB::table('ledger')->where('user_id',$uid)
            ->where('reference','wheel:free:2026-12-20')->count());
    }
}
