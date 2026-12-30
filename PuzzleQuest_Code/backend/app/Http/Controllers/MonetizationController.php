<?php
namespace App\Http\Controllers;
use App\Services\{Identity, Monetization};
use Illuminate\Http\Request;

/** Fair-monetization endpoints; all decisions live in Monetization. */
final class MonetizationController extends Controller {
    public function __construct(private Monetization $monetization, private Identity $identity) {}
    private function uid(Request $r): int {
        $u = $r->attributes->get('player');
        $this->identity->eligible($u);
        return $u->id;
    }
    public function state(Request $r) {
        return response()->json($this->monetization->state($this->uid($r)))
            ->header('Cache-Control', 'private, no-store, max-age=0');
    }
    public function breakPiggy(Request $r) {
        return response()->json($this->monetization->breakPiggy($this->uid($r)));
    }
    public function declineStarter(Request $r) {
        return response()->json($this->monetization->declineStarter($this->uid($r)));
    }
    public function claimComeback(Request $r) {
        return response()->json($this->monetization->claimComeback($this->uid($r)));
    }
}
