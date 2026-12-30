<?php
namespace App\Http\Controllers;
use App\Services\{Identity, ServerData};
use Illuminate\Http\Request;

/**
 * Mega-UI server data (docs/33_SERVER_DATA_AR.md). Reads sit in the
 * `player` group; mutations sit in the `operation` group so the
 * idempotency-key middleware replays retries, and ServerData adds
 * unique claims/wallet references as the second line of defence.
 */
final class ServerDataController extends Controller {
    public function __construct(
        private ServerData $data, private Identity $identity) {}
    private function player(Request $r): object {
        $u = $r->attributes->get('player');
        $this->identity->eligible($u);
        return $u;
    }
    private function json(array $payload) {
        return response()->json($payload)
            ->header('Cache-Control', 'private, no-store, max-age=0');
    }
    public function shopCatalog(Request $r) {
        return $this->json($this->data->shopCatalog($this->player($r)->id));
    }
    public function achievements(Request $r) {
        return $this->json($this->data->achievements($this->player($r)->id));
    }
    public function claimAchievement(Request $r, string $id) {
        return response()->json(
            $this->data->claimAchievement($this->player($r)->id, $id));
    }
    public function events(Request $r) {
        return $this->json($this->data->events($this->player($r)->id));
    }
    public function claimSeasonTier(Request $r) {
        $d = $r->validate([
            'tier' => 'required|integer|between:1,50',
            'premium' => 'sometimes|boolean',
        ]);
        return response()->json($this->data->claimSeasonTier(
            $this->player($r)->id, $d['tier'], (bool)($d['premium'] ?? false)));
    }
    public function buySeasonPremium(Request $r) {
        return response()->json($this->data->buySeasonPremium(
            $this->player($r)->id, (string)$r->attributes->get('operation_key')));
    }
    public function claimWeekendBonus(Request $r) {
        return response()->json(
            $this->data->claimWeekendBonus($this->player($r)->id));
    }
    public function socialSummary(Request $r) {
        return $this->json($this->data->socialSummary($this->player($r)));
    }
    public function sendGift(Request $r) {
        $d = $r->validate(['recipient_id' => 'required|integer|min:1']);
        return response()->json(
            $this->data->sendGift($this->player($r), $d['recipient_id']), 201);
    }
    public function claimGift(Request $r, string $id) {
        return response()->json($this->data->claimGift($this->player($r), $id));
    }
    public function retention(Request $r) {
        return $this->json($this->data->retention($this->player($r)->id));
    }
}
