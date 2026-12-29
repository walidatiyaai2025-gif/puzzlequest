<?php
namespace App\Services;
use App\Support\Json;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\{DB,Http,Cache};
use Illuminate\Support\Str;
final class Ads {
    public function __construct(private Wallet $wallet,private Game $game,private AdConfiguration $adConfig,private Wheel $wheel){}
    public static function touchSession(int $uid,bool $optionalRead=false): void {
        // A recently recorded optional read cannot create a new ad session.
        // Keep all ad authorization and mutations on the original locked path.
        if($optionalRead){
            $last=DB::table('ad_sessions')->where('user_id',$uid)->value('last_activity_at');
            if($last&&CarbonImmutable::parse($last)->gt(now()->subSeconds(15)))return;
        }
        DB::transaction(function()use($uid,$optionalRead){DB::table('users')->where('id',$uid)->lockForUpdate()->first();$s=DB::table('ad_sessions')->where('user_id',$uid)->first();
            if(!$s)DB::table('ad_sessions')->insert(['user_id'=>$uid,'session_id'=>(string)Str::uuid(),'started_at'=>now(),'last_activity_at'=>now()]);
            elseif(CarbonImmutable::parse($s->last_activity_at)->diffInSeconds(now())>=1800)DB::table('ad_sessions')->where('user_id',$uid)->update(['session_id'=>(string)Str::uuid(),'started_at'=>now(),'last_activity_at'=>now(),'completions'=>0,'interstitials'=>0,'last_interstitial_at'=>null]);
            elseif(!$optionalRead||CarbonImmutable::parse($s->last_activity_at)->lte(now()->subSeconds(15)))DB::table('ad_sessions')->where('user_id',$uid)->update(['last_activity_at'=>now()]);
        },3);
    }
    public function request(int $uid,string $attempt,string $type,string $platform='android'): array {
        if(!in_array($type,['hint','full_image','bonus_coins','double_reward','offline_download','extra_time','skip_level','shuffle',Wheel::AD_REWARD_TYPE],true))Json::fail('unsupported_ad_reward');$settings=$this->adConfig->get();if(!$settings['rewarded_enabled'])Json::fail('rewarded_disabled',409);if(!$settings['production_live'])Json::fail('paid_ads_not_approved',503);$configured=$this->adConfig->unit($platform,'rewarded');if(!$configured)Json::fail('admob_not_configured',503);$units=[$configured];
        if($type===Wheel::AD_REWARD_TYPE){
            // Extra wheel spin: no puzzle attempt is involved. Eligibility
            // (today's free spin taken, daily extra cap incl. pending
            // reservations) is server-decided; the stored attempt_id is the
            // fixed wheel sentinel, never a client-chosen attempt.
            $this->wheel->assertExtraSpinEligible($uid);
            $attempt=Wheel::ATTEMPT_SENTINEL;
        }elseif($type==='offline_download'){
