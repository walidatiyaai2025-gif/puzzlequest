<?php
namespace App\Services;
use App\Support\Json;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\{DB,Crypt,Schema};
use Illuminate\Support\Str;
final class Notifications {
    public const CATEGORIES=['system','rewards','achievements','progress','account_security','support','events','promotion'];
    public const SCREENS=['inbox','reward_claim_context','achievements','worlds_levels','my_account','help_support','missions_events','daily_challenge','village'];
    /**
     * Retention kinds (daily-return loop). These are player-state
     * reminders, not marketing: they require the explicit master Push
     * opt-in (preferences.push === true) and honour an optional
     * preferences.retention_push / preferences.<kind>_push opt-out when
     * present, but never require (or imply) promotional_push consent.
     * Kind => [inbox category, deep-link screen, default local HH:MM].
     */
    public const RETENTION=[
        'daily_ready'=>['rewards','daily_challenge','09:00'],
        'streak_risk'=>['events','daily_challenge','19:00'],
        'village_done'=>['progress','village','09:00'],
    ];
    /** Existing contract cap: non-critical pushes per rolling 24h. */
    public const NONCRITICAL_MAX_PER_24H=2;
    /** Retention subset of that cap: at most one per kind, two total. */
    public const RETENTION_MAX_PER_24H=2;
    public const RETENTION_MAX_PER_KIND_24H=1;
    /** No two retention pushes closer than this; the later one defers. */
    public const RETENTION_MIN_GAP_HOURS=3;
    public function __construct(private Fcm $fcm,private WorldNotificationImage $worldImages){}
    public function securityAlert(int $uid,string $eventId): void {
        $title=['ar'=>'تنبيه أمني','en'=>'Security notice'];$body=['ar'=>'تم تغيير إعداد أمني في حسابك. راجع التفاصيل داخل التطبيق.','en'=>'An account security setting changed. Review details in the app.'];$target=['screen'=>'my_account'];
        $this->inbox($uid,'security:'.$eventId,'account_security',$title,$body,$target);
        DB::table('push_campaigns')->insertOrIgnore(['id'=>$eventId,'category'=>'account_security','title'=>Json::encode($title),'body'=>Json::encode($body),'target'=>Json::encode($target),'audience'=>Json::encode(['user_ids'=>[$uid]]),'state'=>'scheduled','critical'=>true,'expires_at'=>now()->addDay(),'created_at'=>now(),'updated_at'=>now()]);
        DB::table('push_deliveries')->insertOrIgnore(['id'=>(string)Str::uuid(),'campaign_id'=>$eventId,'user_id'=>$uid,'original_due_at'=>now(),'due_at'=>now(),'state'=>'pending','created_at'=>now(),'updated_at'=>now()]);
    }
    public function inbox(int $uid,string $logical,string $category,array $title,array $body,array $target): void {
        DB::table('inbox')->insertOrIgnore(['id'=>(string)Str::uuid(),'user_id'=>$uid,'logical_id'=>$logical,'category'=>$category,'title'=>Json::encode($title),'body'=>Json::encode($body),'target'=>Json::encode($target),'expires_at'=>now()->addDays($category==='account_security'?180:90),'created_at'=>now()]);
    }
    /** Player-initiated, consent-gated transactional challenge notification.
     * Queue inside the match transaction; dispatch only after the response.
     * The existing notification scheduler retries provider-not-configured rows. */
    public function arenaInvite(int $uid,string $challengeId,bool $accepted=false): void {
        $campaign=(string)Str::uuid();
        $title=['ar'=>'ساحة الأصدقاء','en'=>'Friends Arena'];
        $body=$accepted
            ?['ar'=>'قبل صديقك التحدي! افتح اللعبة للاستعداد.','en'=>'Your friend accepted! Open the game to get ready.']
            :['ar'=>'صديقك أرسل لك تحدي بازل جديد.','en'=>'Your friend invited you to a puzzle challenge.'];
        DB::table('push_campaigns')->insert([
            'id'=>$campaign,'category'=>'events','title'=>Json::encode($title),
            'body'=>Json::encode($body),'target'=>Json::encode(['screen'=>'friends_arena',
                'challenge_id'=>$challengeId,'arena_kind'=>$accepted?'accepted':'invitation']),
            'audience'=>Json::encode(['user_ids'=>[$uid]]),'state'=>'scheduled',
            'critical'=>false,'expires_at'=>now()->addMinutes($accepted?10:60),
            'created_at'=>now(),'updated_at'=>now()]);
        DB::table('push_deliveries')->insert([
            'id'=>(string)Str::uuid(),'campaign_id'=>$campaign,'user_id'=>$uid,
            'original_due_at'=>now(),'due_at'=>now(),'state'=>'pending',
            'created_at'=>now(),'updated_at'=>now()]);
        DB::afterCommit(function()use($campaign){
            app()->terminating(function()use($campaign){
                try{$this->dispatchDue(1,$campaign);}catch(\Throwable $e){
                    // Pending records remain available to the scheduler.
                    report($e);
                }
            });
        });
    }
    /** Today's daily challenge is ready (call once per player per UTC day). */
    public function dailyReady(int $uid,string $dateUtc): array {
        return $this->retention($uid,'daily_ready',$dateUtc,['date_utc'=>$dateUtc]);
    }
    /** Streak alive from yesterday, today not completed yet (evening nudge). */
    public function streakRisk(int $uid,string $dateUtc,int $streakDays): array {
        return $this->retention($uid,'streak_risk',$dateUtc,
            ['date_utc'=>$dateUtc,'streak_days'=>max(0,$streakDays)]);
    }
    /** A village scene/building finished restoring/upgrading. */
    public function villageDone(int $uid,string $logicalId,array $context=[]): array {
        return $this->retention($uid,'village_done',$logicalId,$context);
    }
    /**
     * Enqueue one retention push + inbox row, idempotently.
     *
     * Opt-in is checked here (no rows at all for opted-out players, so a
     * daily scheduler cannot accumulate spam) and re-checked in
     * decision() at dispatch. The campaign id is deterministic in
     * (user, kind, logicalId), so scheduler retries/restarts collapse to
     * one delivery. Due times are recipient-local wall clock with a
     * deterministic per-player jitter; decision() still enforces quiet
     * hours, the rolling caps and staleness at dispatch.
     *
     * @return array{state:string,reason:?string,kind:string,screen:string,campaign_id:?string,due_at:?string}
     */
    public function retention(int $uid,string $kind,string $logicalId,array $context=[]): array {
        if(!isset(self::RETENTION[$kind]))Json::fail('unsupported_retention_kind');
        if(!preg_match('/^[A-Za-z0-9:_.\-]{1,80}$/D',$logicalId))Json::fail('invalid_retention_logical_id');
        [$category,$screen,$defaultTime]=self::RETENTION[$kind];
        $result=['state'=>'suppressed','reason'=>null,'kind'=>$kind,'screen'=>$screen,
            'campaign_id'=>null,'due_at'=>null];
        $u=DB::table('users')->where('id',$uid)->first();
        if(!$u||$u->status!=='active')return [...$result,'reason'=>'inactive_user'];
        $prefs=Json::read($u->preferences);
        if(($prefs['push']??false)!==true)return [...$result,'reason'=>'preference_disabled'];
        if(($prefs['retention_push']??true)===false||($prefs[$kind.'_push']??true)===false)
            return [...$result,'reason'=>'retention_opt_out'];
        $target=['screen'=>$screen,'kind'=>$kind,'logical_id'=>$logicalId];
        foreach(['date_utc','scene_id','building_id','world_id']as$key){
            $value=$context[$key]??null;
            if(is_string($value)&&preg_match('/^[A-Za-z0-9:_.\-]{1,80}$/D',$value))$target[$key]=$value;
        }
        if(isset($context['streak_days'])&&is_numeric($context['streak_days']))
            $target['streak_days']=max(0,min(3650,(int)$context['streak_days']));
        if(in_array($kind,['daily_ready','streak_risk'],true)
            &&(!isset($target['date_utc'])||!preg_match('/^\d{4}-\d{2}-\d{2}$/D',$target['date_utc'])))
            Json::fail('retention_date_utc_required');
        [$title,$body]=$this->retentionCopy($kind,$target);
        $now=CarbonImmutable::now('UTC');
        $jitter=$this->retentionJitter($uid,$kind);
        $zone=LocalSchedule::isValidZone($u->timezone)?$u->timezone:null;
        $wall=null;$due=null;$expires=null;
        if($zone===null){
            // No reliable zone: never guess one. Park as waiting_timezone
            // with the intended local wall time; reschedule() recomputes
            // the UTC due instant when the player sets a timezone, and
            // decision() suppresses it if it is stale by then.
            $date=$target['date_utc']??$now->format('Y-m-d');
            $wall=$date.' '.$this->jitteredTime($defaultTime,$jitter);
            $expires=$now->addHours(36);
        }else{
            $local=$now->setTimezone($zone);$today=$local->format('Y-m-d');
            if($kind==='daily_ready'){
                // Morning of the player's local day, but never before
                // the UTC day the challenge belongs to has started
                // (UTC+14 mornings precede it), and never so late that
                // the UTC day is already over (stale by dispatch).
                $dueDay=$local->hour>=20?$local->addDay()->format('Y-m-d'):$today;
                $due=$local->hour<9||$local->hour>=20
                    ?LocalSchedule::wallTimeOn($dueDay,'09:00',$zone,$jitter):$now;
                $dayStart=CarbonImmutable::parse($target['date_utc'].'T00:00:00Z');
                if($due->lt($dayStart))$due=$dayStart;
                if($due->format('Y-m-d')>$target['date_utc'])
                    return [...$result,'reason'=>'outside_send_window'];
                $expires=$this->earlier($due->addHours(6),
                    LocalSchedule::wallTimeOn($dueDay,'21:30',$zone));
            }elseif($kind==='streak_risk'){
                // Tomorrow the streak is already broken or renewed; an
                // evening nudge after 21:00 local is pressure, not help.
                if($local->hour>=21)return [...$result,'reason'=>'outside_send_window'];
                $due=$local->hour<19
                    ?LocalSchedule::wallTimeOn($today,'19:00',$zone,$jitter%30):$now;
                $expires=LocalSchedule::wallTimeOn($today,'21:45',$zone);
            }else{ // village_done: immediate in daytime, next morning if quiet
                $due=LocalSchedule::isQuietAt($now,$zone)
                    ?LocalSchedule::nextWallTime($now,'09:00',$zone,$jitter):$now;
                $expires=$due->addHours(6);
            }
            $wall=$due->setTimezone($zone)->format('Y-m-d H:i');
        }
        $campaignId=$this->retentionCampaignId($uid,$kind,$logicalId);
        $inserted=DB::table('push_campaigns')->insertOrIgnore([
            'id'=>$campaignId,'category'=>$category,'title'=>Json::encode($title),
            'body'=>Json::encode($body),'target'=>Json::encode($target),
            'audience'=>Json::encode(['user_ids'=>[$uid],'retention_kind'=>$kind]),
            'local_wall_time'=>$wall,'state'=>'scheduled','critical'=>false,
            'expires_at'=>$expires,'created_at'=>$now,'updated_at'=>$now]);
        if(!$inserted)return [...$result,'state'=>'duplicate','reason'=>'already_enqueued',
            'campaign_id'=>$campaignId];
        DB::table('push_deliveries')->insertOrIgnore([
            'id'=>(string)Str::uuid(),'campaign_id'=>$campaignId,'user_id'=>$uid,
            'original_due_at'=>$due,'due_at'=>$due,'timezone'=>$zone,
            'state'=>$due?'pending':'waiting_timezone',
            'created_at'=>$now,'updated_at'=>$now]);
        $this->inbox($uid,'retention:'.$kind.':'.$logicalId,$category,$title,$body,$target);
        return [...$result,'state'=>$due?'scheduled':'waiting_timezone',
            'campaign_id'=>$campaignId,'due_at'=>$due?->toIso8601String()];
    }
    private function retentionCopy(string $kind,array $target): array {
        $days=(int)($target['streak_days']??0);
        return match($kind){
            'daily_ready'=>[
                ['ar'=>'تحدي اليوم جاهز','en'=>'Today\'s challenge is ready'],
                ['ar'=>'لغز جديد بانتظارك اليوم. العبه قبل نهاية اليوم!',
                 'en'=>'A new puzzle is waiting today. Play it before the day ends!']],
            'streak_risk'=>[
                ['ar'=>'سلسلتك في خطر','en'=>'Your streak is at risk'],
                $days>0
                    ?['ar'=>'أكمل تحدي اليوم للحفاظ على سلسلة '.$days.' يوم.',
                      'en'=>'Finish today\'s challenge to keep your '.$days.'-day streak.']
                    :['ar'=>'أكمل تحدي اليوم للحفاظ على سلسلتك.',
                      'en'=>'Finish today\'s challenge to keep your streak alive.']],
            default=>[ // village_done
                ['ar'=>'اكتملت قريتك','en'=>'Your village is ready'],
                ['ar'=>'انتهى ترميم قريتك. تعالَ وشاهد النتيجة!',
                 'en'=>'Your village restoration is finished. Come and see it!']],
        };
    }
    /** Stable 0-59 minute spread per player+kind (no same-minute burst). */
    private function retentionJitter(int $uid,string $kind): int {
        return (int)(hexdec(substr(hash('sha256',$uid.':'.$kind),0,8))%60);
    }
    private function jitteredTime(string $hhmm,int $jitter): string {
        [$h,$m]=array_map('intval',explode(':',$hhmm));
        $total=($h*60+$m+$jitter)%1440;
        return sprintf('%02d:%02d',intdiv($total,60),$total%60);
    }
    private function earlier(CarbonImmutable $a,CarbonImmutable $b): CarbonImmutable {
        return $a->lt($b)?$a:$b;
    }
    /** UUID-shaped deterministic id: retries of one logical event collide. */
    private function retentionCampaignId(int $uid,string $kind,string $logicalId): string {
        $hex=hash('sha256','retention:'.$uid.':'.$kind.':'.$logicalId);
        return sprintf('%s-%s-5%s-%s-%s',substr($hex,0,8),substr($hex,8,4),
            substr($hex,13,3),dechex(0x8000|(hexdec(substr($hex,16,4))&0x3fff)),
            substr($hex,20,12));
    }
    public function schedule(object $campaign): int {
        if(!in_array($campaign->category,self::CATEGORIES,true))Json::fail('unsupported_notification_category');
        if($campaign->critical)Json::fail('critical_security_is_system_generated_only',403);
        $target=Json::read($campaign->target);if(!in_array($target['screen']??'',self::SCREENS,true))Json::fail('invalid_notification_target');
        if($campaign->category==='events')Json::fail('no_events_published_at_launch',409);
        if($campaign->category==='promotion'){
            if(($target['screen']??'')!=='worlds_levels'||empty($target['world_id']))
                Json::fail('promotion_requires_world_target',422);
            $this->worldImages->resolve($target['world_id']);
        }
        foreach([Json::read($campaign->title),Json::read($campaign->body)]as$text)if(empty($text['ar'])||empty($text['en']))Json::fail('both_translations_required');
        $audience=Json::read($campaign->audience);$q=DB::table('users')->where('status','active')->where('is_guest',false)->whereNotNull('email_verified_at');if(!empty($audience['user_ids']))$q->whereIn('id',$audience['user_ids']);
        if($campaign->category==='promotion')$q->where(function($query){
            // Consent is an independently opt-in preference; no implicit
            // marketing consent from system Push or personalized ad settings.
            $query->where('preferences->promotional_push',true);
        });
        $count=0;
        foreach($q->get()as$u){$due=$campaign->local_wall_time&&$u->timezone?LocalSchedule::utc($campaign->local_wall_time,$u->timezone):($campaign->local_wall_time?null:now());
            DB::table('push_deliveries')->insertOrIgnore(['id'=>(string)Str::uuid(),'campaign_id'=>$campaign->id,'user_id'=>$u->id,'original_due_at'=>$due,'due_at'=>$due,'timezone'=>$u->timezone,'state'=>$due?'pending':'waiting_timezone','created_at'=>now(),'updated_at'=>now()]);
            $this->inbox($u->id,'campaign:'.$campaign->id,$campaign->category,Json::read($campaign->title),Json::read($campaign->body),$target);$count++;
        }
        if(!$count)Json::fail('no_eligible_recipients',409);DB::table('push_campaigns')->where('id',$campaign->id)->update(['state'=>'scheduled','updated_at'=>now()]);return $count;
    }
    public function reschedule(int $uid,string $zone): void {
        foreach(DB::table('push_deliveries')->where('user_id',$uid)->whereIn('state',['pending','waiting_timezone'])->get()as$d){$campaign=DB::table('push_campaigns')->where('id',$d->campaign_id)->first();if(!$campaign||!$campaign->local_wall_time)continue;if($d->due_at&&now()->gte($d->due_at))continue;$due=LocalSchedule::utc($campaign->local_wall_time,$zone);DB::table('push_deliveries')->where('id',$d->id)->update(['timezone'=>$zone,'original_due_at'=>$due,'due_at'=>$due,'state'=>'pending','updated_at'=>now()]);}
    }
    public function decision(object $delivery,object $campaign,object $u): array {
        if($campaign->state==='cancelled'||$u->status!=='active'||now()->gte($campaign->expires_at))return ['suppress','expired_or_cancelled'];
        $prefs=Json::read($u->preferences);if(!($prefs['push']??false))return ['suppress','preference_disabled'];
        if($campaign->category==='promotion'){
            if(!($prefs['promotional_push']??false))return ['suppress','promotion_consent_missing'];
            $target=Json::read($campaign->target);
            if(empty($target['world_id'])||!$this->worldImages->resolve($target['world_id'],false))
                return ['suppress','promotion_world_unavailable'];
        }
        if(!DB::table('push_devices')->where('user_id',$u->id)->where('active',true)->where('permission',true)->exists())return ['suppress','no_permitted_device'];
        $target=Json::read($campaign->target);
        $retentionKind=$target['kind']??null;
        if(is_string($retentionKind)&&isset(self::RETENTION[$retentionKind])){
            // Consent and relevance are re-evaluated at dispatch, not
            // only at enqueue: opting out, finishing the daily, or the
            // UTC day rolling over must silence a queued reminder.
            if(($prefs['retention_push']??true)===false
                ||($prefs[$retentionKind.'_push']??true)===false)
                return ['suppress','retention_opt_out'];
            if(in_array($retentionKind,['daily_ready','streak_risk'],true)){
                $date=$target['date_utc']??null;
                if(!is_string($date)||$date<now('UTC')->toDateString())
                    return ['suppress','retention_stale'];
                if($date>now('UTC')->toDateString()){
                    $dayStart=CarbonImmutable::parse($date.'T00:00:00Z');
                    return $dayStart->lt(CarbonImmutable::parse($campaign->expires_at))
                        ?['defer',$dayStart]:['suppress','retention_stale'];
                }
                if(Schema::hasTable('daily_challenge_entries')
                    &&DB::table('daily_challenge_entries')->where('user_id',$u->id)
                        ->where('date_utc',$date)
                        ->where(fn($q)=>$q->whereNotNull('completed_at')->orWhereNotNull('claimed_at'))
                        ->exists())
                    return ['suppress','retention_already_completed'];
            }
        }
        if($campaign->category==='events' && in_array($target['arena_kind']??null,['invitation','accepted'],true)){
            $challenge=DB::table('friend_challenges')->where('id',$target['challenge_id']??'')->first();
            $accepted=$target['arena_kind']==='accepted';
            if(!$challenge||now()->gte($challenge->expires_at)||
                $challenge->state!==($accepted?'accepted':'pending')||
                (int)($accepted?$challenge->creator_id:$challenge->opponent_id)!==(int)$u->id)
                return ['suppress','arena_challenge_no_longer_pending'];
            // Transactional player-to-player invitation, not a bulk/promotional
            // campaign. OS Do Not Disturb and the explicit Push preference apply.
            return ['send',null];
        }
        if($campaign->critical&&$campaign->category==='account_security')return ['send',null];
        if(!LocalSchedule::isValidZone($u->timezone))return ['suppress','missing_timezone'];
        if(!$delivery->original_due_at||CarbonImmutable::parse($delivery->original_due_at)->diffInSeconds(now())>21600)return ['suppress','late_more_than_six_hours'];
        $now=CarbonImmutable::now('UTC');
        if(LocalSchedule::isQuietAt($now,$u->timezone)){$next=LocalSchedule::nextAllowed($now,$u->timezone);if($next->gt(CarbonImmutable::parse($delivery->original_due_at)->addHours(6))||$next->gte($campaign->expires_at))return ['suppress','quiet_hours_outside_grace'];return ['defer',$next];}
        $recentRows=DB::table('push_deliveries')->join('push_campaigns','push_campaigns.id','=','push_deliveries.campaign_id')->where('push_deliveries.user_id',$u->id)->where('push_campaigns.critical',false)->whereIn('push_deliveries.state',['sending','sent_to_provider','partial','unknown'])->where('attempted_at','>',now()->subDay())->orderByDesc('attempted_at')->limit(20)->get(['push_deliveries.attempted_at','push_campaigns.target']);
        if($recentRows->count()>=self::NONCRITICAL_MAX_PER_24H)return ['suppress','rolling_24h_cap'];
        if(is_string($retentionKind)&&isset(self::RETENTION[$retentionKind])){
            $sentKinds=[];$lastRetentionAt=null;
            foreach($recentRows as$row){
                $sentTarget=Json::read($row->target);
                $sentKind=is_array($sentTarget)?($sentTarget['kind']??null):null;
                if(is_string($sentKind)&&isset(self::RETENTION[$sentKind])){
                    $sentKinds[]=$sentKind;
                    $lastRetentionAt??=CarbonImmutable::parse($row->attempted_at);
                }
            }
            if(count(array_keys($sentKinds,$retentionKind,true))>=self::RETENTION_MAX_PER_KIND_24H)
                return ['suppress','retention_kind_cap_24h'];
            if(count($sentKinds)>=self::RETENTION_MAX_PER_24H)
                return ['suppress','retention_cap_24h'];
            if($lastRetentionAt!==null){
                $gapEnd=$lastRetentionAt->addHours(self::RETENTION_MIN_GAP_HOURS);
                if($gapEnd->gt($now)){
                    // Spread, don't stack: defer inside the validity
                    // window, otherwise drop rather than nag late.
                    if($gapEnd->lt(CarbonImmutable::parse($campaign->expires_at))
                        &&!LocalSchedule::isQuietAt($gapEnd,$u->timezone))
                        return ['defer',$gapEnd];
                    return ['suppress','retention_min_gap'];
                }
            }
        }
        return ['send',null];
    }
    /**
     * FCM data payload (all values stringified by Fcm::send). Deep-link
     * contract: screen is allowlisted server-side and re-validated by
     * PushDeepLink.parse on the client; ids are opaque references the
     * app must re-authorize against the API, never trusted as proof.
     * Retention adds kind + logical_id + date_utc/streak_days/scene_id/
     * building_id/world_id when present.
     */
    private function payloadData(object $campaign): array {
        $target=Json::read($campaign->target);
        $data=['logical_id'=>$campaign->id,'screen'=>$target['screen']];
        if(isset($target['kind'])&&isset(self::RETENTION[$target['kind']])){
            $data['kind']=$target['kind'];
            if(isset($target['logical_id']))$data['retention_logical_id']=$target['logical_id'];
            foreach(['date_utc','streak_days','scene_id','building_id','world_id']as$key)
                if(isset($target[$key])&&is_scalar($target[$key]))$data[$key]=(string)$target[$key];
        }
        if($campaign->category==='events' && isset($target['arena_kind'],$target['challenge_id'])){
            $data['challenge_id']=$target['challenge_id'];$data['arena_kind']=$target['arena_kind'];
        }
        if($campaign->category==='promotion'){
            $data['world_id']=$target['world_id'];
            $data['image_url']=$this->worldImages->resolve($target['world_id']);
        }
        return $data;
    }
    public function dispatchDue(int $limit=50,?string $campaignId=null): array {
        $stats=['sent'=>0,'suppressed'=>0,'deferred'=>0,'failed'=>0];
        $due=DB::table('push_deliveries')->where('state','pending')->where('due_at','<=',now());
        if($campaignId!==null)$due->where('campaign_id',$campaignId);
        foreach($due->orderBy('due_at')->limit($limit)->get()as$row){
            $claimed=DB::transaction(function()use($row,&$stats){$u=DB::table('users')->where('id',$row->user_id)->lockForUpdate()->first();$d=DB::table('push_deliveries')->where('id',$row->id)->lockForUpdate()->first();$c=DB::table('push_campaigns')->where('id',$d->campaign_id)->first();if(!$u||!$c||$d->state!=='pending')return null;[$action,$reason]=$this->decision($d,$c,$u);
                if($action==='suppress'){DB::table('push_deliveries')->where('id',$d->id)->update(['state'=>'suppressed','reason'=>$reason,'updated_at'=>now()]);$stats['suppressed']++;return null;}
                if($action==='defer'){$deferReason=LocalSchedule::isValidZone($u->timezone)&&LocalSchedule::isQuietAt(CarbonImmutable::now('UTC'),$u->timezone)?'quiet_hours':'frequency_gap';DB::table('push_deliveries')->where('id',$d->id)->update(['due_at'=>$reason,'reason'=>$deferReason,'updated_at'=>now()]);$stats['deferred']++;return null;}
                try{$this->fcm->credentials();}catch(\Throwable $e){$stats['failed']++;DB::table('push_deliveries')->where('id',$d->id)->update(['reason'=>'provider_not_configured','due_at'=>now()->addMinutes(5),'updated_at'=>now()]);return null;}
                DB::table('push_deliveries')->where('id',$d->id)->update(['state'=>'sending','attempted_at'=>now(),'updated_at'=>now()]);return [$d,$c,$u];
            },3);
            if(!$claimed)continue;[$d,$c,$u]=$claimed;$accepted=0;$failed=0;$unknown=false;$providerIds=[];
            foreach(DB::table('push_devices')->where('user_id',$u->id)->where('active',true)->where('permission',true)->limit(8)->get()as$device){
                try{$locale=$u->locale==='ar'?'ar':'en';$result=$this->fcm->send(Crypt::decryptString($device->token),['title'=>Json::read($c->title)[$locale],'body'=>Json::read($c->body)[$locale]],$this->payloadData($c));
                    if($result['accepted']){$accepted++;$providerIds[]=$result['name'];}else{$failed++;if(in_array($result['error'],['UNREGISTERED','INVALID_ARGUMENT'],true))DB::table('push_devices')->where('id',$device->id)->update(['active'=>false]);}
                }catch(\Throwable $e){$unknown=true;$failed++;}
            }
            $state=$accepted?($failed?'partial':'sent_to_provider'):($unknown?'unknown':'failed');DB::table('push_deliveries')->where('id',$d->id)->update(['state'=>$state,'reason'=>$unknown?'provider_result_ambiguous_no_automatic_replay':null,'provider_id'=>mb_substr(implode(',',$providerIds),0,255),'updated_at'=>now()]);$accepted?$stats['sent']++:$stats['failed']++;
        }
        // A crashed HTTP send is ambiguous. Never blindly replay and duplicate a remote Push.
        DB::table('push_deliveries')->where('state','sending')->where('attempted_at','<',now()->subMinutes(5))->update(['state'=>'unknown','reason'=>'worker_interrupted_ambiguous','updated_at'=>now()]);
        return $stats;
    }
}
