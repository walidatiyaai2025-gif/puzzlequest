<?php
namespace App\Services;
use App\Support\Json;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
/** Three fixed daily missions + weekly chest. Server-authoritative progress
 * from attempts (UTC day); claims unique + wallet ledger reference make
 * retries idempotent and duplicate-safe. Separate from config missions. */
final class DailyMissions {
    public const MISSIONS=[
        'complete_puzzle'=>['target'=>1,'coins'=>50,'hints'=>0],
        'no_hint_completion'=>['target'=>1,'coins'=>75,'hints'=>1],
        'earn_stars'=>['target'=>3,'coins'=>60,'hints'=>0],
    ];
    public function __construct(private Wallet $wallet) {}
    private function today(): string { return now('UTC')->toDateString(); }
    private function progress(int $uid,string $date): array {
        $rows=DB::table('attempts')->where('user_id',$uid)->where('state','completed')
            ->whereDate('completed_at',$date)->get(['rating','hints_used','shuffles_used','full_images_used']);
        return ['complete_puzzle'=>$rows->count(),
            'no_hint_completion'=>$rows->filter(fn($r)=>!$r->hints_used&&!$r->shuffles_used&&!$r->full_images_used)->count(),
            'earn_stars'=>(int)$rows->sum('rating')];
    }
    public function state(int $uid): array {
        $date=$this->today(); $progress=$this->progress($uid,$date);
        $claimed=DB::table('claims')->where('user_id',$uid)->where('type','daily_mission')
            ->where('reference','like','%:'.$date)->pluck('reference')->all();
        $missions=[];
        foreach(self::MISSIONS as $id=>$m){
            $done=$progress[$id]>=$m['target'];
            $missions[]=['id'=>$id,'progress'=>min($progress[$id],$m['target']),'target'=>$m['target'],
                'completed'=>$done,'claimed'=>in_array($id.':'.$date,$claimed,true),
                'claimable'=>$done&&!in_array($id.':'.$date,$claimed,true),
                'reward'=>['coins'=>$m['coins'],'hints'=>$m['hints']]];
        }
        return ['date_utc'=>$date,'missions'=>$missions,'weekly_chest'=>$this->weeklyChest($uid)];
    }
    public function claim(int $uid,string $id): array {
        if(!isset(self::MISSIONS[$id]))Json::fail('mission_unknown',422);
        $date=$this->today(); $m=self::MISSIONS[$id];
        return DB::transaction(function()use($uid,$id,$date,$m){
            DB::table('users')->where('id',$uid)->lockForUpdate()->first();
            $existing=DB::table('claims')->where('user_id',$uid)->where('type','daily_mission')
                ->where('reference',$id.':'.$date)->first();
            if($existing)return ['duplicate'=>true,'mission_id'=>$id,'reward'=>Json::read($existing->payload)];
            if($this->progress($uid,$date)[$id]<$m['target'])Json::fail('mission_not_completed',409);
            $reward=['coins'=>$m['coins'],'hints'=>$m['hints']];
            DB::table('claims')->insert(['user_id'=>$uid,'type'=>'daily_mission','reference'=>$id.':'.$date,
                'payload'=>Json::encode($reward),'created_at'=>now()]);
            $balance=$this->wallet->change($uid,'daily_mission:'.$id.':'.$date,$reward,['mission_id'=>$id]);
            return ['duplicate'=>false,'mission_id'=>$id,'reward'=>$reward,'balance'=>$balance];
        });
    }
    private function weekStart(): string { return now('UTC')->startOfWeek(\Carbon\Carbon::MONDAY)->toDateString(); }
    public function weeklyChest(int $uid): array {
        $week=$this->weekStart();
        $claimedMissions=DB::table('claims')->where('user_id',$uid)->where('type','daily_mission')
            ->where('created_at','>=',$week.' 00:00:00')->count();
        $claimed=DB::table('claims')->where('user_id',$uid)->where('type','weekly_chest')
            ->where('reference',$week)->exists();
        return ['week_start_utc'=>$week,'progress'=>min($claimedMissions,9),'target'=>9,
            'ready'=>$claimedMissions>=9&&!$claimed,'claimed'=>$claimed,
            'reward'=>['coins'=>300,'hints'=>2],
            'ends_at'=>now('UTC')->startOfWeek(\Carbon\Carbon::MONDAY)->addWeek()->toIso8601String()];
    }
    public function claimWeeklyChest(int $uid): array {
        $week=$this->weekStart();
        return DB::transaction(function()use($uid,$week){
            DB::table('users')->where('id',$uid)->lockForUpdate()->first();
            $existing=DB::table('claims')->where('user_id',$uid)->where('type','weekly_chest')
                ->where('reference',$week)->first();
            if($existing)return ['duplicate'=>true,'reward'=>Json::read($existing->payload)];
            if(!$this->weeklyChest($uid)['ready'])Json::fail('weekly_chest_not_ready',409);
            $reward=['coins'=>300,'hints'=>2];
            DB::table('claims')->insert(['user_id'=>$uid,'type'=>'weekly_chest','reference'=>$week,
                'payload'=>Json::encode($reward),'created_at'=>now()]);
            $balance=$this->wallet->change($uid,'weekly_chest:'.$week,$reward,[]);
            return ['duplicate'=>false,'reward'=>$reward,'balance'=>$balance];
        });
    }
}
