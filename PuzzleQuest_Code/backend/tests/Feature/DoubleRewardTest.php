<?php
namespace Tests\Feature;
use App\Services\Wallet;
use App\Support\Json;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\{DB,Cache};
use Illuminate\Support\Str;
use Tests\TestCase;

/** Owner decision 2026-12-29: repeat completion = 50 coins, doublable.
 * first completion 500, repeat 50, double_reward SSV mirrors the attempt's
 * actual ledger award, mutually exclusive with bonus_coins both ways. */
final class DoubleRewardTest extends TestCase {
    use RefreshDatabase;
    protected function setUp(): void {parent::setUp();$this->seed(DatabaseSeeder::class);}
    private function guest(): array {return $this->postJson('/api/v1/auth/guest',['device_name'=>'Test Android','device_id'=>(string)Str::uuid(),'platform'=>'android'])->assertCreated()->json();}
    private function headers(array $user): array {return ['Authorization'=>'Bearer '.$user['access_token'],'Idempotency-Key'=>(string)Str::uuid()];}
    private function start(array $u): array {return $this->postJson('/api/v1/attempts',['level_id'=>'green_valley_house_001','offline'=>false],$this->headers($u))->assertCreated()->json();}
    private function complete(array $u,string $id): array {
        $a=DB::table('attempts')->where('id',$id)->first();
        $events=array_map(fn($p)=>['event_id'=>(string)Str::uuid(),'piece_id'=>$p['id'],'anchor'=>$p['snap_anchor_px']],Json::read($a->snapshot)['manifest']['pieces']);
        return $this->postJson('/api/v1/attempts/'.$id.'/events',['events'=>$events],$this->headers($u))->assertOk()->json();
    }
    private function enableAds(array $overrides=[]): void {
        app(\App\Services\Settings::class)->set('legal_approved',true);
        app(\App\Services\Settings::class)->set('ad_monetization',array_merge([
            'production_live'=>false,'banner_enabled'=>false,
            'interstitial_enabled'=>false,'rewarded_enabled'=>true,
            'units'=>['android_rewarded'=>'ca-app-pub-3218037275900725/0123456789'],
        ],$overrides));
        if(($overrides['rewarded_enabled']??true)!==false)
            app(\App\Services\AdConfiguration::class)->setProductionLive(true);
    }
    private function requestAd(array $u,string $attempt,string $type,int $status=201): array {
        return $this->postJson('/api/v1/ads/requests',
            ['attempt_id'=>$attempt,'type'=>$type,'platform'=>'android'],
            $this->headers($u))->assertStatus($status)->json();
    }
    /** Signed AdMob SSV callback URL for one reward request. */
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
    private function coins(int $uid): int {return app(Wallet::class)->balance($uid)['coins'];}
    private function ledgerCoins(int $uid,string $reference): ?int {
        $row=DB::table('ledger')->where('user_id',$uid)->where('reference',$reference)->first();
        return $row?(int)(Json::read($row->delta)['coins']??0):null;
    }

    public function test_repeat_completion_awards_50_once_per_attempt(): void {
        $u=$this->guest();$uid=$u['player']['id'];
        $first=$this->complete($u,$this->start($u)['id']);
        $this->assertSame(500,$first['coins_awarded']);
        $this->assertSame(500,$first['double_reward_coins']);
        $this->assertFalse($first['double_reward_claimed']);
        $this->assertSame(800,$this->coins($uid));

        $replayId=$this->start($u)['id'];
        $replay=$this->complete($u,$replayId);
        $this->assertSame(50,$replay['coins_awarded']);
        $this->assertSame(50,$replay['double_reward_coins']);
        $this->assertSame(850,$this->coins($uid));
        $this->assertSame(50,$this->ledgerCoins($uid,'repeat:'.$replayId));

        // Re-reading the attempt never re-credits the repeat award.
        $view=$this->getJson('/api/v1/attempts/'.$replayId,$this->headers($u))
            ->assertOk()->json();
        $this->assertSame(50,$view['coins_awarded']);
        $this->assertSame(850,$this->coins($uid));
        $this->assertSame(1,DB::table('ledger')->where('user_id',$uid)
            ->where('reference','repeat:'.$replayId)->count());

        // A further replay is a new attempt and earns its own 50.
        $again=$this->complete($u,$this->start($u)['id']);
        $this->assertSame(50,$again['coins_awarded']);
        $this->assertSame(900,$this->coins($uid));
    }

    public function test_double_first_completion_grants_500_and_replay_is_idempotent(): void {
        $u=$this->guest();$uid=$u['player']['id'];$this->enableAds();
        $attempt=$this->start($u)['id'];
        $this->requestAd($u,$attempt,'double_reward',409); // not completed yet
        $this->complete($u,$attempt);
        $request=$this->requestAd($u,$attempt,'double_reward');
        // Explicit retry reuses the same pending request, like bonus_coins.
        $retry=$this->requestAd($u,$attempt,'double_reward');
        $this->assertSame($request['reward_request_id'],$retry['reward_request_id']);
        $this->assertTrue($retry['reused']);

        $url=$this->ssvUrl($uid,$request,'double-first-1');
        $this->getJson($url)->assertOk()->assertJsonPath('accepted',true);
        $this->assertSame(1300,$this->coins($uid)); // 300 + 500 first + 500 double
        $this->assertSame(500,$this->ledgerCoins($uid,'double:'.$attempt));

        // Exact SSV replay is a duplicate, never a second credit.
        $this->getJson($url)->assertOk()->assertJsonPath('duplicate',true);
        $this->assertSame(1300,$this->coins($uid));
        $view=$this->getJson('/api/v1/attempts/'.$attempt,$this->headers($u))
            ->assertOk()->json();
        $this->assertTrue($view['double_reward_claimed']);
        $this->assertSame(0,$view['double_reward_coins']);

        // No second double, and bonus is mutually excluded after doubling.
        $this->requestAd($u,$attempt,'double_reward',409);
        $this->requestAd($u,$attempt,'bonus_coins',409);
        $this->assertSame(1300,$this->coins($uid));
    }

    public function test_double_repeat_completion_grants_50(): void {
        $u=$this->guest();$uid=$u['player']['id'];$this->enableAds();
        $this->complete($u,$this->start($u)['id']);
        $replayId=$this->start($u)['id'];
        $this->complete($u,$replayId);
        $this->assertSame(850,$this->coins($uid));
        // bonus_coins stays first-completion only.
        $this->requestAd($u,$replayId,'bonus_coins',409);
        $request=$this->requestAd($u,$replayId,'double_reward');
        $this->getJson($this->ssvUrl($uid,$request,'double-repeat-1'))
            ->assertOk()->assertJsonPath('accepted',true);
        $this->assertSame(900,$this->coins($uid));
        $this->assertSame(50,$this->ledgerCoins($uid,'double:'.$replayId));
    }

    public function test_bonus_then_double_is_mutually_excluded(): void {
        $u=$this->guest();$uid=$u['player']['id'];$this->enableAds();
        $attempt=$this->start($u)['id'];
        $this->complete($u,$attempt);
        $bonus=$this->requestAd($u,$attempt,'bonus_coins');
        $this->getJson($this->ssvUrl($uid,$bonus,'bonus-then-double-1'))
            ->assertOk()->assertJsonPath('accepted',true);
        $this->assertSame(1300,$this->coins($uid));
        $this->requestAd($u,$attempt,'double_reward',409);
        $this->assertSame(1300,$this->coins($uid));
        $this->assertNull($this->ledgerCoins($uid,'double:'.$attempt));
    }

    public function test_pending_bonus_and_double_grant_only_once_in_either_order(): void {
        foreach(['double_reward','bonus_coins'] as $winner){
            $u=$this->guest();$uid=$u['player']['id'];$this->enableAds();
            $attempt=$this->start($u)['id'];
            $this->complete($u,$attempt);
            // Both requests may exist while SSV is pending; the first signed
            // grant wins and the competing callback must fail closed.
            $requests=[
                'bonus_coins'=>$this->requestAd($u,$attempt,'bonus_coins'),
                'double_reward'=>$this->requestAd($u,$attempt,'double_reward'),
            ];
            $loser=$winner==='double_reward'?'bonus_coins':'double_reward';
            $this->getJson($this->ssvUrl($uid,$requests[$winner],'race-'.$winner))
                ->assertOk()->assertJsonPath('accepted',true);
            $this->getJson($this->ssvUrl($uid,$requests[$loser],'race-'.$loser))
                ->assertStatus(409);
            $this->assertSame(1300,$this->coins($uid)); // exactly one +500
            $this->assertSame(1,DB::table('reward_requests')
                ->where('attempt_id',$attempt)->where('state','granted')
                ->whereIn('type',['bonus_coins','double_reward'])->count());
        }
    }

    public function test_double_reward_respects_ad_config_gates(): void {
        $u=$this->guest();$uid=$u['player']['id'];
        $attempt=$this->start($u)['id'];
        $this->complete($u,$attempt);
        // Rewarded disabled (same gate that suppresses ads for testers).
        $this->enableAds(['rewarded_enabled'=>false]);
        $this->postJson('/api/v1/ads/requests',
            ['attempt_id'=>$attempt,'type'=>'double_reward','platform'=>'android'],
            $this->headers($u))->assertStatus(409)
            ->assertJsonPath('error','rewarded_disabled');
        // Paid ads not live.
        $this->enableAds();
        app(\App\Services\AdConfiguration::class)->setProductionLive(false);
        $this->postJson('/api/v1/ads/requests',
            ['attempt_id'=>$attempt,'type'=>'double_reward','platform'=>'android'],
            $this->headers($u))->assertStatus(503)
            ->assertJsonPath('error','paid_ads_not_approved');
        $this->assertSame(800,$this->coins($uid));
        $this->assertSame(0,DB::table('reward_requests')->where('user_id',$uid)->count());
    }

    public function test_repeat_knob_and_double_base_come_from_actual_award(): void {
        $u=$this->guest();$uid=$u['player']['id'];$this->enableAds();
        app(\App\Services\Settings::class)->set('repeat_completion_coins',70);
        $this->complete($u,$this->start($u)['id']);
        $replayId=$this->start($u)['id'];
        $replay=$this->complete($u,$replayId);
        $this->assertSame(70,$replay['coins_awarded']);
        $this->assertSame(870,$this->coins($uid));
        // Changing the knob afterwards must not change this attempt's base.
        app(\App\Services\Settings::class)->set('repeat_completion_coins',50);
        $request=$this->requestAd($u,$replayId,'double_reward');
        $this->getJson($this->ssvUrl($uid,$request,'double-knob-1'))
            ->assertOk()->assertJsonPath('accepted',true);
        $this->assertSame(940,$this->coins($uid));
        $this->assertSame(70,$this->ledgerCoins($uid,'double:'.$replayId));
    }

    public function test_repeat_decay_after_five_and_double_only_first_two(): void {
        $u=$this->guest();$uid=$u['player']['id'];$this->enableAds();
        $this->complete($u,$this->start($u)['id']); // first completion 500
        $ids=[];
        for($i=1;$i<=6;$i++){
            $ids[$i]=$this->start($u)['id'];
            $view=$this->complete($u,$ids[$i]);
            // Promised 50 for the first five repeats today, then 10.
            $this->assertSame($i<=5?50:10,$view['coins_awarded']);
            // Ad doubling mirrors only the first two repeats of the day.
            $this->assertSame($i<=2?50:0,$view['double_reward_coins']);
        }
        $meta=Json::read(DB::table('ledger')->where('user_id',$uid)
            ->where('reference','repeat:'.$ids[6])->value('metadata'));
        $this->assertSame(6,$meta['repeat_index_today']);
        $this->assertTrue($meta['decayed']);
        $this->assertSame(50,$meta['base_coins']);
        // Third repeat cannot even request the double ad.
        $this->postJson('/api/v1/ads/requests',
            ['attempt_id'=>$ids[3],'type'=>'double_reward','platform'=>'android'],
            $this->headers($u))->assertStatus(409)
            ->assertJsonPath('error','double_reward_not_eligible');
        // Second repeat still can, and SSV mirrors the actual 50.
        $request=$this->requestAd($u,$ids[2],'double_reward');
        $before=$this->coins($uid);
        $this->getJson($this->ssvUrl($uid,$request,'double-decay-1'))
            ->assertOk()->assertJsonPath('accepted',true);
        $this->assertSame($before+50,$this->coins($uid));
    }

    public function test_double_reward_requires_an_actual_award(): void {
        $u=$this->guest();$uid=$u['player']['id'];$this->enableAds();
        // Completed attempt with no ledger award (e.g. pre-feature repeat).
        $attempt=(string)Str::uuid();
        DB::table('attempts')->insert(['id'=>$attempt,'user_id'=>$uid,
            'level_id'=>'green_valley_house_001','revision_id'=>(string)Str::uuid(),
            'state'=>'completed','snapshot'=>'{}','placed'=>'[]',
            'completed_at'=>now(),'created_at'=>now(),'updated_at'=>now()]);
        $this->postJson('/api/v1/ads/requests',
            ['attempt_id'=>$attempt,'type'=>'double_reward','platform'=>'android'],
            $this->headers($u))->assertStatus(409)
            ->assertJsonPath('error','double_reward_not_eligible');
        $this->assertSame(300,$this->coins($uid));
    }
}
