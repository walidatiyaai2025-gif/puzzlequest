<?php
namespace App\Http\Controllers;
use App\Services\{Identity, Variety};
use Illuminate\Http\Request;

/**
 * Gameplay variety API (docs/29_VARIETY_AR.md). Kept out of
 * GameController so the feature ships as additive files; all authority
 * lives in App\Services\Variety. Mutations sit in the `operation`
 * middleware group (idempotency-key) like every other reward write.
 */
final class VarietyController extends Controller {
    public function __construct(private Variety $variety, private Identity $identity) {}
    private function player(Request $r): object {
        $u = $r->attributes->get('player');
        $this->identity->eligible($u);
        return $u;
    }
    public function state(Request $r) {
        return response()->json($this->variety->state($this->player($r)->id))
            ->header('Cache-Control', 'private, no-store, max-age=0');
    }
    public function album(Request $r) {
        return response()->json($this->variety->album($this->player($r)->id))
            ->header('Cache-Control', 'private, no-store, max-age=0');
    }
    public function claimAlbumWorld(Request $r, string $world) {
        return response()->json(
            $this->variety->claimAlbumWorld($this->player($r)->id, $world));
    }
    public function village(Request $r) {
        return response()->json($this->variety->village($this->player($r)->id))
            ->header('Cache-Control', 'private, no-store, max-age=0');
    }
    public function advanceVillage(Request $r, string $building) {
        $d = $r->validate(['expected_stage' => 'required|integer|between:0,4']);
        return response()->json($this->variety->advanceVillage(
            $this->player($r)->id, $building, $d['expected_stage']));
    }
    public function claimMystery(Request $r, string $id) {
        return response()->json(
            $this->variety->claimMystery($this->player($r)->id, $id));
    }
    public function assist(Request $r, string $id) {
        $d = $r->validate(['kind' => 'required|in:hint,tray']);
        return response()->json(
            $this->variety->assist($this->player($r)->id, $id, $d['kind']));
    }
}
