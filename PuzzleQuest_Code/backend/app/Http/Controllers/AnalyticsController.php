<?php
namespace App\Http\Controllers;

use App\Services\GameplayAnalytics;
use Illuminate\Http\Request;

/**
 * Gameplay analytics endpoints (wave 3, worker C).
 *
 * Ingestion sits behind the existing `player` bearer middleware; the
 * player id is stamped from that authenticated account, never taken
 * from the request body. The admin summary follows the owner-only
 * pattern of PerformanceCenterController and exposes aggregates only.
 */
final class AnalyticsController extends Controller {
    public function __construct(private GameplayAnalytics $analytics) {}

    public function ingest(Request $r) {
        $player = $r->attributes->get('player');
        $result = $this->analytics->ingest((int) $player->id, $r->input('events'));
        return response()->json($result)
            ->header('Cache-Control', 'private, no-store, max-age=0');
    }

    public function adminSummary(Request $r) {
        abort_unless($r->attributes->get('admin')->role === 'owner', 403);
        $d = $r->validate([
            'days' => 'nullable|integer|min:1|max:90',
            'lang' => 'nullable|in:ar,en',
        ]);
        $summary = $this->analytics->summary((int) ($d['days'] ?? 14));
        return response()->view('admin.analytics', [
            'summary' => $summary,
            'events' => GameplayAnalytics::EVENTS,
            'ar' => ($d['lang'] ?? 'ar') === 'ar',
        ])->header('Cache-Control', 'private, no-store');
    }
}
