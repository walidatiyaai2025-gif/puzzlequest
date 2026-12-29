<?php
namespace Tests\Feature;
use App\Services\{Wallet,Wheel};
use App\Support\Json;
use Carbon\CarbonImmutable;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\{Cache,DB};
use Illuminate\Support\Str;
use Tests\TestCase;

final class WheelTest extends TestCase {
    use RefreshDatabase;
    protected function setUp(): void {
        parent::setUp();$this->seed(DatabaseSeeder::class);
        $this->travelTo(CarbonImmutable::parse('2026-12-20T12:00:00Z'));
    }
    private function guest(): array {
        return $this->postJson('/api/v1/auth/guest',
            ['device_name'=>'Wheel QA','platform'=>'android',
             'device_id'=>(string)Str::uuid()])->assertCreated()->json();
    }
    private function headers(array $u): array {
        return ['Authorization'=>'Bearer '.$u['access_token'],
                'Idempotency-Key'=>(string)Str::uuid()];
    }
    /** One-segment tiers make the server prize deterministic in tests. */
    private function deterministicTiers(): void {
        config(['wheel.tiers'=>[
            ['min_streak'=>1,'prizes'=>[['id'=>'coins_10','label_ar'=>'١٠','label_en'=>'10',
                'coins'=>10,'hints'=>0,'weight'=>1]]],
            ['min_streak'=>3,'prizes'=>[['id'=>'coins_99','label_ar'=>'٩٩','label_en'=>'99',
                'coins'=>99,'hints'=>0,'weight'=>1]]],
        ]]);
    }
    private function enableRewardedAds(): void {
        app(\App\Services\Settings::class)->set('legal_approved',true);
        app(\App\Services\Settings::class)->set('ad_monetization',[
            'production_live'=>false,'banner_enabled'=>false,
            'interstitial_enabled'=>false,'rewarded_enabled'=>true,
            'units'=>['android_rewarded'=>'ca-app-pub-3218037275900725/0123456789'],
        ]);
        app(\App\Services\AdConfiguration::class)->setProductionLive(true);
    }
    private function signedSsvUrl(array $u,string $requestId,string $tx): string {
        $key=openssl_pkey_new(['config'=>__DIR__.'/../Fixtures/openssl.cnf',
            'private_key_type'=>OPENSSL_KEYTYPE_EC,'curve_name'=>'prime256v1']);
        Cache::put('admob:ssv:keys',
            [['keyId'=>7,'pem'=>openssl_pkey_get_details($key)['key']]],3600);
        $query=http_build_query([
            'ad_network'=>'1','ad_unit'=>'ca-app-pub-3218037275900725/0123456789',
            'custom_data'=>$requestId,'reward_amount'=>'1',
            'reward_item'=>'wheel_extra_spin',
            'timestamp'=>(string)(now()->timestamp*1000),
            'transaction_id'=>$tx,'user_id'=>(string)$u['player']['id'],
        ],'','&',PHP_QUERY_RFC3986);
        openssl_sign($query,$signature,$key,OPENSSL_ALGO_SHA256);
        return '/api/v1/ads/ssv?'.$query.'&signature='.
            rtrim(strtr(base64_encode($signature),'+/','-_'),'=').'&key_id=7';
    }

    public function test_free_spin_once_per_utc_day_and_wallet_credited_once(): void {
        $this->deterministicTiers();$u=$this->guest();$uid=$u['player']['id'];
        $this->getJson('/api/v1/rewards/wheel')->assertUnauthorized();
        $this->getJson('/api/v1/rewards/wheel',$this->headers($u))->assertOk()
            ->assertJsonPath('free_spin_available',true)
            ->assertJsonPath('streak_days',0)
            ->assertJsonPath('next_streak_day',1)
            ->assertJsonPath('extra_spins.available',false);
        $spin=$this->postJson('/api/v1/rewards/wheel/spin',[],$this->headers($u))
            ->assertOk()->assertJsonPath('source','free')
            ->assertJsonPath('streak_day',1)
            ->assertJsonPath('prize.coins',10)
            ->assertJsonPath('wallet.coins',310)->json();
        $this->assertSame('2026-12-20',$spin['date_utc']);
        // A fresh operation key the same UTC day cannot spin again.
        $this->postJson('/api/v1/rewards/wheel/spin',[],$this->headers($u))
            ->assertConflict()->assertJsonPath('error','wheel_free_spin_used');
        $this->assertSame(310,app(Wallet::class)->balance($uid)['coins']);
        $this->assertSame(1,DB::table('ledger')->where('user_id',$uid)
            ->where('reference','wheel:free:2026-12-20')->count());
        $claim=DB::table('claims')->where('user_id',$uid)
            ->where('type','wheel_spin')->sole();
        $this->assertSame('free:2026-12-20',$claim->reference);
        $payload=Json::read($claim->payload);
        $this->assertSame(1,$payload['streak_day']);
        $this->assertSame(10,$payload['prize']['coins']);
        $this->assertSame(1,DB::table('audits')->where('action','wheel_spin')
            ->where('subject','user:'.$uid)->count());
        $this->getJson('/api/v1/rewards/wheel',$this->headers($u))->assertOk()
            ->assertJsonPath('free_spin_available',false)
            ->assertJsonPath('streak_days',1)
            ->assertJsonPath('extra_spins.available',true);
    }

    public function test_streak_escalates_tier_and_resets_after_gap(): void {
        $this->deterministicTiers();$u=$this->guest();
        $spin=fn()=> $this->postJson('/api/v1/rewards/wheel/spin',[],
            $this->headers($u))->assertOk();
        $spin()->assertJsonPath('streak_day',1)->assertJsonPath('prize.coins',10);
        $this->travel(1)->days();
        $this->getJson('/api/v1/rewards/wheel',$this->headers($u))->assertOk()
            ->assertJsonPath('streak_days',1)->assertJsonPath('next_streak_day',2);
        $spin()->assertJsonPath('streak_day',2)->assertJsonPath('prize.coins',10);
        $this->travel(1)->days();
        // Day 3 reaches the escalated tier.
        $spin()->assertJsonPath('streak_day',3)
            ->assertJsonPath('tier_min_streak',3)
            ->assertJsonPath('prize.coins',99);
        // Miss two UTC days: streak resets to day 1 and the base tier.
        $this->travel(3)->days();
        $this->getJson('/api/v1/rewards/wheel',$this->headers($u))->assertOk()
            ->assertJsonPath('streak_days',0)->assertJsonPath('next_streak_day',1);
        $spin()->assertJsonPath('streak_day',1)
            ->assertJsonPath('tier_min_streak',1)
            ->assertJsonPath('prize.coins',10)
            ->assertJsonPath('wallet.coins',300+10+10+99+10);
        $this->assertSame(4,DB::table('claims')->where('user_id',$u['player']['id'])
            ->where('type','wheel_spin')->count());
    }

    public function test_weighted_prize_pick_stays_within_table_bounds(): void {
        $wheel=app(Wheel::class);
        foreach($wheel->tiers() as $tier){
            $total=array_sum(array_column($tier['prizes'],'weight'));
            $seen=[];
            for($roll=1;$roll<=$total;$roll++){
                $prize=$wheel->pickPrize($tier,$roll);
                $seen[$prize['segment_index']]=true;
                $this->assertGreaterThanOrEqual(0,$prize['segment_index']);
                $this->assertLessThan(count($tier['prizes']),$prize['segment_index']);
                $this->assertSame($tier['prizes'][$prize['segment_index']]['id'],$prize['id']);
                $this->assertTrue($prize['coins']>0||$prize['hints']>0);
            }
            // Every segment is reachable and the boundary rolls are exact.
            $this->assertCount(count($tier['prizes']),$seen);
            $this->assertSame(0,$wheel->pickPrize($tier,1)['segment_index']);
            $this->assertSame(count($tier['prizes'])-1,
                $wheel->pickPrize($tier,$total)['segment_index']);
            foreach([0,$total+1] as $bad){
                try{$wheel->pickPrize($tier,$bad);$this->fail('roll accepted');}
                catch(\Illuminate\Http\Exceptions\HttpResponseException $e){
                    $this->assertSame(422,$e->getResponse()->getStatusCode());
                }
            }
        }
        // Higher streak tiers never pay less on their top segment.
        $tiers=$wheel->tiers();
        $tops=array_map(fn($t)=>max(array_column($t['prizes'],'coins')),$tiers);
        $sorted=$tops;sort($sorted);
        $this->assertSame($sorted,$tops);
    }

    public function test_extra_spin_only_via_signed_ssv_and_idempotent(): void {
        $this->deterministicTiers();config(['wheel.extra_spins_per_day'=>1]);
        $u=$this->guest();$uid=$u['player']['id'];$this->enableRewardedAds();
        $requestExtra=fn()=> $this->postJson('/api/v1/ads/requests',[
            'attempt_id'=>Wheel::ATTEMPT_SENTINEL,'type'=>'wheel_extra_spin',
        ],$this->headers($u));
        // No extra spin before today's free spin, and no client-side grant.
        $requestExtra()->assertConflict()
            ->assertJsonPath('error','wheel_free_spin_first');
        $this->postJson('/api/v1/rewards/wheel/spin',[],$this->headers($u))
            ->assertOk()->assertJsonPath('wallet.coins',310);
        $request=$requestExtra()->assertCreated()->json();
        $requestId=$request['reward_request_id'];
        $this->assertSame(Wheel::ATTEMPT_SENTINEL,
            DB::table('reward_requests')->where('id',$requestId)->value('attempt_id'));
        // The pending reservation already exhausts the daily cap of 1.
        $requestExtra()->assertConflict()
            ->assertJsonPath('error','wheel_extra_spin_limit');
        // Forged/unsigned callback grants nothing.
        $this->getJson('/api/v1/ads/ssv?custom_data='.$requestId.'&signature=bad')
            ->assertBadRequest();
        $this->assertSame(310,app(Wallet::class)->balance($uid)['coins']);
        // Google-signed callback grants exactly one extra spin.
        $url=$this->signedSsvUrl($u,$requestId,'wheel-tx-1');
        $this->getJson($url)->assertOk();
        $this->assertSame(320,app(Wallet::class)->balance($uid)['coins']);
        // Duplicate callback: accepted as duplicate, never re-credits.
        $this->getJson($url)->assertOk()->assertJsonPath('duplicate',true);
        $this->assertSame(320,app(Wallet::class)->balance($uid)['coins']);
        $this->assertSame(1,DB::table('ledger')->where('user_id',$uid)
            ->where('reference','wheel:extra:'.$requestId)->count());
        $extra=DB::table('claims')->where('user_id',$uid)->where('type','wheel_spin')
            ->where('reference','extra:'.$requestId)->sole();
        $payload=Json::read($extra->payload);
        $this->assertSame('extra',$payload['source']);
        $this->assertSame(1,$payload['streak_day']);
        $this->assertSame($requestId,$payload['reward_request_id']);
        // Cap still enforced after the grant; state exposes the reveal.
        $requestExtra()->assertConflict()
            ->assertJsonPath('error','wheel_extra_spin_limit');
        $this->getJson('/api/v1/rewards/wheel',$this->headers($u))->assertOk()
            ->assertJsonPath('extra_spins.used_today',1)
            ->assertJsonPath('extra_spins.available',false)
            ->assertJsonPath('last_spin.source','extra')
            ->assertJsonPath('last_spin.prize.coins',10);
    }
}
