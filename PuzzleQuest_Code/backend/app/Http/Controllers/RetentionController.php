<?php
namespace App\Http\Controllers;
use App\Services\{Identity, Retention};
use Illuminate\Http\Request;

/**
 * Retention loops API (wave 4). Kept out of GameController so the
 * feature ships as additive files; all authority lives in
 * App\Services\Retention. The app sends no streak/points/XP/prize —
 * only which server-defined reward it wants to claim.
 */
final class RetentionController extends Controller {
    public function __construct(private Retention $retention, private Identity $identity) {}
    private function player(Request $r): object {
        $u = $r->attributes->get('player');
        $this->identity->eligible($u);
        return $u;
    }
    public function state(Request $r) {
        return response()->json($this->retention->state($this->player($r)->id))
            ->header('Cache-Control', 'private, no-store, max-age=0');
    }
    public function checkin(Request $r) {
        return response()->json($this->retention->checkin($this->player($r)->id));
    }
    public function buyFreeze(Request $r) {
        return response()->json($this->retention->buyFreeze($this->player($r)->id));
    }
    public function repairStreak(Request $r) {
        return response()->json($this->retention->repairStreak($this->player($r)->id));
    }
    public function claimComeback(Request $r) {
        return response()->json($this->retention->claimComeback($this->player($r)->id));
    }
    public function claimSeason(Request $r) {
        $d = $r->validate(['level' => 'required|integer|min:1|max:100']);
        return response()->json(
            $this->retention->claimSeasonLevel($this->player($r)->id, (int) $d['level']));
    }
    public function claimDoubleCoins(Request $r) {
        $d = $r->validate(['attempt_id' => 'required|uuid']);
        return response()->json(
            $this->retention->claimDoubleCoins($this->player($r)->id, $d['attempt_id']));
    }
    public function startRush(Request $r) {
        return response()->json($this->retention->startRush($this->player($r)->id));
    }
    public function claimRush(Request $r) {
        $d = $r->validate(['run_id' => 'required|uuid']);
        return response()->json(
            $this->retention->claimRush($this->player($r)->id, $d['run_id']));
    }
}
