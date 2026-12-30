<?php
namespace App\Http\Controllers;

use App\Services\SocialWave4;
use Illuminate\Http\Request;

/** Wave 4 social endpoints; all amounts/scores are server-decided. */
final class SocialWave4Controller extends Controller {
    public function __construct(private SocialWave4 $social) {}
    private function u(Request $request): object { return $request->attributes->get('player'); }
    private function noStore(array $payload) {
        return response()->json($payload)->header('Cache-Control', 'private, no-store');
    }
    public function leaderboard(Request $r) {
        return $this->noStore($this->social->leaderboard($this->u($r)));
    }
    public function gifts(Request $r) {
        return $this->noStore($this->social->gifts($this->u($r)));
    }
    public function sendGift(Request $r, int $id) {
        $d = $r->validate(['kind' => 'required|in:coins,hints']);
        return $this->noStore($this->social->sendGift($this->u($r), $id, $d['kind']));
    }
    public function club(Request $r) {
        return $this->noStore($this->social->club($this->u($r)));
    }
    public function createClub(Request $r) {
        $d = $r->validate(['name' => 'required|string|min:3|max:40']);
        return $this->noStore($this->social->createClub($this->u($r), $d['name']));
    }
    public function joinClub(Request $r) {
        $d = $r->validate(['code' => 'required|string|size:8']);
        return $this->noStore($this->social->joinClub($this->u($r), $d['code']));
    }
    public function leaveClub(Request $r) {
        return $this->noStore($this->social->leaveClub($this->u($r)));
    }
    public function claimClubWeekly(Request $r) {
        return $this->noStore($this->social->claimClubWeekly($this->u($r)));
    }
    public function shareCard(Request $r) {
        $d = $r->validate(['challenge_id' => 'sometimes|uuid']);
        return $this->noStore($this->social->shareCard(
            $this->u($r), $d['challenge_id'] ?? null));
    }
}
