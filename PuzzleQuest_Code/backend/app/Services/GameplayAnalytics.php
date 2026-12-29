<?php
namespace App\Services;

use App\Support\Json;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Illuminate\Support\Str;

/**
 * Privacy-respecting gameplay analytics (wave 3, worker C).
 *
 * Allowlist-only ingestion: unknown event names and unknown property
 * keys reject the whole batch (422), so a future client bug can never
 * smuggle free text or identifiers into storage. The only identity
 * stored is the existing player account id, stamped server-side from
 * the bearer token by the controller — the client never sends a name,
 * email, device id or advertising id. Analytics never influences
 * rewards, wallet, progress or unlocks; it is read-only reporting.
 */
final class GameplayAnalytics {
    /** The complete set of event names the server will ever accept. */
    public const EVENTS = [
        'level_start', 'level_complete', 'level_abandon', 'hint_used',
        'ad_shown', 'ad_claimed', 'wheel_spin', 'mission_claim',
        'daily_challenge_start', 'daily_challenge_complete',
    ];

    /**
     * Allowlisted properties with their validation shape. `level_id` and
     * `world_id` are promoted to columns for funnel queries; the rest
     * stay in the JSON `properties` column. All values are bounded
     * scalars — no free text.
     */
    public const PROPERTIES = [
        'level_id' => 'id',
        'world_id' => 'id',
        'piece_count' => 'int:1:1000',
        'duration_ms' => 'int:0:86400000',
        'stars' => 'int:0:3',
        'ad_kind' => 'id',
        'mission_type' => 'id',
    ];

    public function enabled(): bool {
        return (bool) config('analytics.enabled', true);
    }

    public function retentionDays(): int {
        return max(1, min(365, (int) config('analytics.retention_days', 90)));
    }

    public function maxBatch(): int {
        return max(1, min(100, (int) config('analytics.max_batch', 50)));
    }

    /**
     * Validate and store one batch for an authenticated player.
     * Retried offline batches deduplicate on (user_id, client_event_id).
     *
     * @param  mixed  $events  decoded `events` payload from the client
     * @return array{accepted:int,duplicates:int}
     */
    public function ingest(int $userId, mixed $events): array {
        if (!$this->enabled()) Json::fail('analytics_disabled', 503);
        if (!is_array($events) || $events === [] || !array_is_list($events)
            || count($events) > $this->maxBatch()) {
            Json::fail('analytics_batch_invalid', 422);
        }
        $now = CarbonImmutable::now('UTC');
        $earliest = $now->subDays($this->retentionDays());
        $rows = [];
        foreach ($events as $event) {
            $rows[] = $this->validateEvent($userId, $event, $now, $earliest);
        }
        // insertOrIgnore: a replayed queue entry is a duplicate, not an
        // error, and must never double-count in the funnel.
        $inserted = DB::table('gameplay_analytics_events')->insertOrIgnore($rows);
        return ['accepted' => $inserted, 'duplicates' => count($rows) - $inserted];
    }

    private function validateEvent(int $userId, mixed $event,
        CarbonImmutable $now, CarbonImmutable $earliest): array {
        if (!is_array($event)) Json::fail('analytics_event_invalid', 422);
        foreach (array_keys($event) as $key) {
            if (!in_array($key, ['id', 'name', 'occurred_at', 'properties'], true)) {
                Json::fail('analytics_event_invalid', 422);
            }
        }
        $name = $event['name'] ?? null;
        if (!is_string($name) || !in_array($name, self::EVENTS, true)) {
            Json::fail('analytics_event_unknown', 422);
        }
        $id = $event['id'] ?? null;
        if (!is_string($id) || !Str::isUuid($id)) {
            Json::fail('analytics_event_invalid', 422);
        }
        $occurred = $this->parseOccurredAt($event['occurred_at'] ?? null);
        if ($occurred === null || $occurred->greaterThan($now->addMinutes(5))
            || $occurred->lessThan($earliest)) {
            Json::fail('analytics_event_invalid', 422);
        }
        $properties = $event['properties'] ?? [];
        if (!is_array($properties)) Json::fail('analytics_event_invalid', 422);
        $clean = [];
        foreach ($properties as $key => $value) {
            $shape = self::PROPERTIES[$key] ?? null;
            if ($shape === null) Json::fail('analytics_property_unknown', 422);
            $clean[$key] = $this->validateProperty($shape, $value);
        }
        $levelId = $clean['level_id'] ?? null;
        $worldId = $clean['world_id'] ?? null;
        unset($clean['level_id'], $clean['world_id']);
        return [
            'user_id' => $userId,
            'client_event_id' => strtolower($id),
            'event' => $name,
            'level_id' => $levelId,
            'world_id' => $worldId,
            'properties' => $clean === [] ? null : Json::encode($clean),
            'occurred_at' => $occurred->format('Y-m-d H:i:s'),
            'created_at' => $now->format('Y-m-d H:i:s'),
        ];
    }

    private function parseOccurredAt(mixed $value): ?CarbonImmutable {
        if (is_int($value)) {
            // Epoch milliseconds from the client queue.
            try {
                return CarbonImmutable::createFromTimestamp(intdiv($value, 1000), 'UTC');
            } catch (\Throwable $e) {
                return null;
            }
        }
        if (is_string($value) && $value !== '') {
            try {
                return CarbonImmutable::parse($value)->setTimezone('UTC');
            } catch (\Throwable $e) {
                return null;
            }
        }
        return null;
    }

    private function validateProperty(string $shape, mixed $value): int|string {
        if ($shape === 'id') {
            if (!is_string($value)
                || !preg_match('/^[a-zA-Z0-9][a-zA-Z0-9_-]{0,95}$/D', $value)) {
                Json::fail('analytics_property_invalid', 422);
            }
            return $value;
        }
        [, $min, $max] = explode(':', $shape);
        if (!is_int($value) || $value < (int) $min || $value > (int) $max) {
            Json::fail('analytics_property_invalid', 422);
        }
        return $value;
    }

    /**
     * Aggregate-only summary for the owner admin page. No per-player
     * rows ever leave this method.
     *
     * @return array{days:int,retention_days:int,per_day:list<array>,
     *               totals:array<string,int>,funnel:array<string,mixed>,
     *               top_abandon_levels:list<array>}
     */
    public function summary(int $days = 14): array {
        $days = max(1, min(90, $days));
        $since = CarbonImmutable::now('UTC')->subDays($days - 1)->startOfDay();
        $base = fn () => DB::table('gameplay_analytics_events')
            ->where('occurred_at', '>=', $since->format('Y-m-d H:i:s'));

        $perDay = [];
        for ($i = 0; $i < $days; $i++) {
            $date = $since->addDays($i)->format('Y-m-d');
            $perDay[$date] = ['date' => $date, 'players' => 0,
                'counts' => array_fill_keys(self::EVENTS, 0)];
        }
        $rows = $base()
            ->selectRaw('DATE(occurred_at) as day, event, COUNT(*) as n, '
                .'COUNT(DISTINCT user_id) as players')
            ->groupBy('day', 'event')->get();
        $playersPerDay = $base()
            ->selectRaw('DATE(occurred_at) as day, COUNT(DISTINCT user_id) as players')
            ->groupBy('day')->pluck('players', 'day');
        foreach ($rows as $row) {
            if (!isset($perDay[$row->day])) continue;
            $perDay[$row->day]['counts'][$row->event] = (int) $row->n;
        }
        foreach ($playersPerDay as $day => $players) {
            if (isset($perDay[$day])) $perDay[$day]['players'] = (int) $players;
        }

        $totals = array_fill_keys(self::EVENTS, 0);
        foreach ($perDay as $day) {
            foreach ($day['counts'] as $event => $n) $totals[$event] += $n;
        }
        $starts = $totals['level_start'];
        $funnel = [
            'level_start' => $starts,
            'level_complete' => $totals['level_complete'],
            'level_abandon' => $totals['level_abandon'],
            'complete_rate_pct' => $starts > 0
                ? round(100 * $totals['level_complete'] / $starts, 1) : null,
            'abandon_rate_pct' => $starts > 0
                ? round(100 * $totals['level_abandon'] / $starts, 1) : null,
            'daily_challenge_start' => $totals['daily_challenge_start'],
            'daily_challenge_complete' => $totals['daily_challenge_complete'],
            'ad_shown' => $totals['ad_shown'],
            'ad_claimed' => $totals['ad_claimed'],
        ];

        $topAbandon = $base()->where('event', 'level_abandon')
            ->whereNotNull('level_id')
            ->selectRaw('level_id, COUNT(*) as abandons')
            ->groupBy('level_id')->orderByDesc('abandons')->limit(10)->get()
            ->map(function ($row) use ($base) {
                $starts = (int) $base()->where('event', 'level_start')
                    ->where('level_id', $row->level_id)->count();
                $completes = (int) $base()->where('event', 'level_complete')
                    ->where('level_id', $row->level_id)->count();
                return [
                    'level_id' => $row->level_id,
                    'abandons' => (int) $row->abandons,
                    'starts' => $starts,
                    'completes' => $completes,
                    'abandon_rate_pct' => $starts > 0
                        ? round(100 * (int) $row->abandons / $starts, 1) : null,
                ];
            })->all();

        return [
            'days' => $days,
            'retention_days' => $this->retentionDays(),
            'per_day' => array_values($perDay),
            'totals' => $totals,
            'funnel' => $funnel,
            'top_abandon_levels' => $topAbandon,
        ];
    }

    /**
     * Delete events past the retention window. Bounded per call so the
     * minute housekeeping tick stays cheap; safe before the migration
     * has run (returns 0 when the table does not exist yet).
     */
    public function prune(int $limit = 5000): int {
        if (!Schema::hasTable('gameplay_analytics_events')) return 0;
        $cutoff = CarbonImmutable::now('UTC')
            ->subDays($this->retentionDays())->format('Y-m-d H:i:s');
        // MySQL supports DELETE ... LIMIT; SQLite does not, so delete by
        // a bounded id subquery that works on both.
        $ids = DB::table('gameplay_analytics_events')
            ->where('occurred_at', '<', $cutoff)
            ->orderBy('occurred_at')->limit(max(1, $limit))->pluck('id');
        if ($ids->isEmpty()) return 0;
        return DB::table('gameplay_analytics_events')->whereIn('id', $ids)->delete();
    }
}
