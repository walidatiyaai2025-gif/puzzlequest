<?php
namespace App\Http\Controllers;
use App\Services\{CollectionsMastery,DailyChallenge,DailyMissions,Identity,LiveOpsEvents,PlayerStreak};
use Illuminate\Http\Request;
/** Retention vertical slice API: daily + streak + missions + mastery.
 * All authority in services; this controller only authenticates/validates. */
final class RetentionController extends Controller {
    public function __construct(private Identity $identity,private PlayerStreak $streak,
        private DailyMissions $missions,private CollectionsMastery $mastery,
        private DailyChallenge $daily,private LiveOpsEvents $events) {}
    private function uid(Request $r): int { $u=$r->attributes->get('player'); $this->identity->eligible($u); return (int)$u->id; }
    private function json(array $data) { return response()->json($data)->header('Cache-Control','private, no-store, max-age=0'); }
    public function home(Request $r) { $uid=$this->uid($r); return $this->json([
        'daily'=>$this->daily->state($uid),'streak'=>$this->streak->state($uid),
        'daily_missions'=>$this->missions->state($uid),'events'=>$this->events->active()]); }
    public function streak(Request $r) { return $this->json($this->streak->state($this->uid($r))); }
    public function streakCalendar(Request $r) { $d=$r->validate(['month'=>'sometimes|date_format:Y-m']);
        return $this->json($this->streak->calendar($this->uid($r),$d['month']??null)); }
    public function freeze(Request $r) { $d=$r->validate(['operation_id'=>'required|string|max:80']);
        return $this->json($this->streak->applyFreeze($this->uid($r),$d['operation_id'])); }
    public function timezone(Request $r) { $d=$r->validate(['timezone'=>'required|string|max:64']);
        return $this->json($this->streak->setTimezone($this->uid($r),$d['timezone'])); }
    public function missions(Request $r) { return $this->json($this->missions->state($this->uid($r))); }
    public function claimMission(Request $r,string $id) { return $this->json($this->missions->claim($this->uid($r),$id)); }
    public function claimWeeklyChest(Request $r) { return $this->json($this->missions->claimWeeklyChest($this->uid($r))); }
    public function mastery(Request $r) { return $this->json($this->mastery->state($this->uid($r))); }
    public function claimBadge(Request $r,string $badgeId) { return $this->json($this->mastery->claimBadge($this->uid($r),$badgeId)); }
    public function events(Request $r) { $this->uid($r); return $this->json($this->events->active()); }
}
