<?php
namespace App\Http\Controllers;
use App\Services\{Identity, Retention};
use Illuminate\Http\Request;

/** Retention endpoints; all decisions live in Retention. */
final class RetentionController extends Controller {
    public function __construct(private Retention $retention, private Identity $identity) {}
    private function uid(Request $r): int {
        $u = $r->attributes->get('player');
        $this->identity->eligible($u);
        return (int) $u->id;
    }
    private function noStore(array $payload) {
        return response()->json($payload)
            ->header('Cache-Control', 'private, no-store, max-age=0');
    }
    public function state(Request $r) {
        return $this->noStore($this->retention->state($this->uid($r)));
    }
    public function buyFreeze(Request $r) {
        return $this->noStore($this->retention->buyFreeze(
            $this->uid($r), (string) $r->attributes->get('operation_key')));
    }
    public function applyFreeze(Request $r) {
        return $this->noStore($this->retention->applyFreeze($this->uid($r)));
    }
    public function repairStreak(Request $r) {
        return $this->noStore($this->retention->repairStreak(
            $this->uid($r), (string) $r->attributes->get('operation_key')));
    }
    public function league(Request $r) {
        return $this->noStore($this->retention->league($this->uid($r)));
    }
    public function events(Request $r) {
        $this->uid($r);
        return $this->noStore($this->retention->events());
    }
    public function seasonPass(Request $r) {
        return $this->noStore($this->retention->seasonPass($this->uid($r)));
    }
    public function claimSeasonTier(Request $r) {
        $d = $r->validate([
            'tier' => 'required|integer|between:1,50',
            'track' => 'required|in:free,premium',
        ]);
        return $this->noStore($this->retention->claimSeasonTier(
            $this->uid($r), (int) $d['tier'], $d['track']));
    }
    public function buySeasonPremium(Request $r) {
        return $this->noStore($this->retention->buySeasonPremium($this->uid($r)));
    }
}
