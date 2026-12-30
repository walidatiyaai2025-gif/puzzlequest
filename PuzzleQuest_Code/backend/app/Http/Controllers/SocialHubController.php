<?php
namespace App\Http\Controllers;
use App\Services\SocialHub;
use Illuminate\Http\Request;

/**
 * Social-hub extras (friends leaderboard, gifts, club lite, share card).
 * Friends/requests/challenges stay in FriendsArenaController.
 */
final class SocialHubController extends Controller {
    public function __construct(private SocialHub $hub) {}
    private function u(Request $r): object { return $r->attributes->get('player'); }
    private function noStore(array $payload) {
        return response()->json($payload)
            ->header('Cache-Control', 'private, no-store, max-age=0');
    }
    public function friendsLeaderboard(Request $r) {
        return $this->noStore($this->hub->friendsLeaderboard($this->u($r)));
    }
    public function gifts(Request $r) {
        return $this->noStore($this->hub->gifts($this->u($r)));
    }
    public function sendGift(Request $r, int $id) {
        return $this->noStore($this->hub->sendGift($this->u($r), $id));
    }
    public function claimGift(Request $r, string $id) {
        return $this->noStore($this->hub->claimGift($this->u($r), $id));
    }
    public function club(Request $r) {
        return $this->noStore($this->hub->club($this->u($r)));
    }
    public function clubs(Request $r) {
        return $this->noStore($this->hub->clubs($this->u($r)));
    }
    public function createClub(Request $r) {
        $d = $r->validate([
            'name' => 'required|string|min:3|max:60',
            'emblem' => 'sometimes|string|max:16',
        ]);
        return $this->noStore($this->hub->createClub(
            $this->u($r), trim($d['name']), $d['emblem'] ?? null));
    }
    public function joinClub(Request $r) {
        $d = $r->validate(['club_id' => 'required|uuid']);
        return $this->noStore($this->hub->joinClub($this->u($r), $d['club_id']));
    }
    public function leaveClub(Request $r) {
        return $this->noStore($this->hub->leaveClub($this->u($r)));
    }
    public function claimClubGoal(Request $r) {
        return $this->noStore($this->hub->claimClubGoal($this->u($r)));
    }
    public function shareCard(Request $r) {
        return $this->noStore($this->hub->shareCard($this->u($r)));
    }
    public function createShareCard(Request $r) {
        return $this->noStore($this->hub->createShareCard($this->u($r)));
    }
    /** Public snapshot read; the unguessable token is the consent. */
    public function publicShareCard(Request $r, string $token) {
        return response()->json($this->hub->publicShareCard($token))
            ->header('Cache-Control', 'private, no-store, max-age=0');
    }
}
