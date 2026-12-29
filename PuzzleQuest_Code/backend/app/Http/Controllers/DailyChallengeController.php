<?php
namespace App\Http\Controllers;
use App\Services\{DailyChallenge, Identity};
use Illuminate\Http\Request;

/**
 * Daily challenge API. Kept out of GameController so the feature ships
 * as additive files; all authority lives in App\Services\DailyChallenge.
 */
final class DailyChallengeController extends Controller {
    public function __construct(private DailyChallenge $daily, private Identity $identity) {}
    private function player(Request $r): object {
        $u = $r->attributes->get('player');
        $this->identity->eligible($u);
        return $u;
    }
    public function state(Request $r) {
        return response()->json($this->daily->state($this->player($r)->id))
            ->header('Cache-Control', 'private, no-store, max-age=0');
    }
    public function start(Request $r) {
        return response()->json($this->daily->start($this->player($r)));
    }
    public function claim(Request $r) {
        $d = $r->validate(['date_utc' => 'sometimes|date_format:Y-m-d']);
        return response()->json($this->daily->claim($this->player($r)->id, $d['date_utc'] ?? null));
    }
    public function leaderboard(Request $r) {
        $d = $r->validate([
            'scope' => 'sometimes|in:global,friends',
            'date_utc' => 'sometimes|date_format:Y-m-d',
        ]);
        return response()->json($this->daily->leaderboard(
            $this->player($r)->id, $d['scope'] ?? 'global', $d['date_utc'] ?? null))
            ->header('Cache-Control', 'private, no-store, max-age=0');
    }
}
