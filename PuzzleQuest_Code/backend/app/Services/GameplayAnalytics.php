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
    /**
     * The complete set of event names the server will ever accept.
     * Mirror of GameplayAnalytics.allowedEvents in
     * Game/lib/core/gameplay_analytics.dart — keep both lists identical
     * (tools/contracts/test_pq_analytics_contract.py enforces it).
     * Taxonomy + funnel definitions: docs/qa/PQ_ANALYTICS_TAXONOMY.md.
     */
    public const EVENTS = [
        'session_start', 'session_end',
        'level_start', 'level_complete', 'level_abandon',
        'hint_offered', 'hint_used',
        'ad_shown', 'ad_claimed', 'wheel_spin',
        'mission_completed', 'mission_claim',
        'daily_challenge_start', 'daily_challenge_complete',
        'daily_challenge_abandon',
        'streak_extended', 'streak_broken',
        'village_visited', 'village_building_upgraded',
    ];

    /**
     * Allowlisted properties with their validation shape. `level_id` and
     * `world_id` are promoted to columns for funnel queries; the rest
     * stay in the JSON `properties` column. All values are bounded
     * scalars — no free text, no PII: ids match a short slug pattern,
     * ints have explicit ranges, enums are closed lists.
     */
    public const PROPERTIES = [
        'level_id' => 'id',
        'world_id' => 'id',
        'piece_count' => 'int:1:1000',
        'duration_ms' => 'int:0:86400000',
        'stars' => 'int:0:3',
        'progress_pct' => 'int:0:100',
        'ad_kind' => 'id',
        'mission_type' => 'id',
        'mission_period' => 'enum:daily,weekly,monthly,event',
        'hint_source' => 'enum:balance,ad,coins,free',
        'streak_days' => 'int:0:3650',
        'previous_streak_days' => 'int:0:3650',
        'building_id' => 'id',
        'building_level' => 'int:0:100',
        'days_since_first_seen' => 'int:0:3650',
        'session_source' => 'enum:cold_start,resume,notification,deep_link,unknown',
    ];

    /**
     * Per-event property allowlist: a known property sent on the wrong
     * event (e.g. `stars` on `session_start`) rejects the batch, so
     * payloads stay minimal and funnel queries cannot be polluted by
     * mis-wired callers. Mirror of the client's eventProperties map.
     */
    public const EVENT_PROPERTIES = [
        'session_start' => ['days_since_first_seen', 'session_source', 'streak_days'],
        'session_end' => ['duration_ms', 'days_since_first_seen'],
        'level_start' => ['level_id', 'world_id', 'piece_count'],
        'level_complete' => ['level_id', 'world_id', 'piece_count', 'duration_ms', 'stars'],
        'level_abandon' => ['level_id', 'world_id', 'piece_count', 'duration_ms', 'progress_pct'],
        'hint_offered' => ['level_id', 'world_id', 'piece_count', 'hint_source'],
        'hint_used' => ['level_id', 'world_id', 'piece_count', 'hint_source', 'progress_pct'],
        'ad_shown' => ['ad_kind', 'level_id', 'world_id'],
        'ad_claimed' => ['ad_kind', 'level_id', 'world_id'],
        'wheel_spin' => [],
        'mission_completed' => ['mission_type', 'mission_period'],
        'mission_claim' => ['mission_type', 'mission_period'],
        'daily_challenge_start' => ['level_id', 'world_id', 'piece_count', 'streak_days'],
        'daily_challenge_complete' => ['level_id', 'world_id', 'piece_count', 'duration_ms', 'stars', 'streak_days'],
        'daily_challenge_abandon' => ['level_id', 'world_id', 'piece_count', 'duration_ms', 'progress_pct', 'streak_days'],
        'streak_extended' => ['streak_days', 'previous_streak_days'],
        'streak_broken' => ['streak_days', 'previous_streak_days'],
        'village_visited' => ['world_id', 'building_id'],
        'village_building_upgraded' => ['world_id', 'building_id', 'building_level'],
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
        // Bounded payload: no event legitimately carries more than the
        // widest EVENT_PROPERTIES entry (6 today); 8 leaves headroom.
        if (!is_array($properties) || count($properties) > 8) {
            Json::fail('analytics_event_invalid', 422);
        }
        $allowedForEvent = self::EVENT_PROPERTIES[$name] ?? [];
        $clean = [];
        foreach ($properties as $key => $value) {
            $shape = self::PROPERTIES[$key] ?? null;
            if ($shape === null) Json::fail('analytics_property_unknown', 422);
            if (!in_array($key, $allowedForEvent, true)) {
                Json::fail('analytics_property_not_allowed', 422);
            }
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
        if (str_starts_with($shape, 'enum:')) {
            $options = explode(',', substr($shape, 5));
            if (!is_string($value) || !in_array($value, $options, true)) {
                Json::fail('analytics_property_invalid', 422);
            }
            return $value;
        }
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
     *               retention:array<string,mixed>,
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
        $rate = fn (int $num, int $den): ?float => $den > 0
            ? round(100 * $num / $den, 1) : null;
        $funnel = [
            'level_start' => $starts,
            'level_complete' => $totals['level_complete'],
            'level_abandon' => $totals['level_abandon'],
            'complete_rate_pct' => $rate($totals['level_complete'], $starts),
            'abandon_rate_pct' => $rate($totals['level_abandon'], $starts),
            'daily_challenge_start' => $totals['daily_challenge_start'],
            'daily_challenge_complete' => $totals['daily_challenge_complete'],
            'daily_challenge_abandon' => $totals['daily_challenge_abandon'],
            'daily_complete_rate_pct' => $rate(
                $totals['daily_challenge_complete'],
                $totals['daily_challenge_start']),
            'daily_abandon_rate_pct' => $rate(
                $totals['daily_challenge_abandon'],
                $totals['daily_challenge_start']),
            'hint_offered' => $totals['hint_offered'],
            'hint_used' => $totals['hint_used'],
            'hint_conversion_pct' => $rate(
                $totals['hint_used'], $totals['hint_offered']),
            'mission_completed' => $totals['mission_completed'],
            'mission_claim' => $totals['mission_claim'],
            'mission_claim_rate_pct' => $rate(
                $totals['mission_claim'], $totals['mission_completed']),
            'streak_extended' => $totals['streak_extended'],
            'streak_broken' => $totals['streak_broken'],
            'village_visited' => $totals['village_visited'],
            'village_building_upgraded' => $totals['village_building_upgraded'],
            'village_upgrade_rate_pct' => $rate(
                $totals['village_building_upgraded'],
                $totals['village_visited']),
            'session_start' => $totals['session_start'],
            'session_end' => $totals['session_end'],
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
            'retention' => $this->retention(),
            'top_abandon_levels' => $topAbandon,
        ];
    }

    /**
     * Exact-day cohort retention (D1/D7/D30 by default), aggregate only.
     *
     * Cohort day = the UTC date of a player's first retained analytics
     * event (proxy for first seen — see taxonomy doc for the bias this
     * introduces for pre-analytics installs and opt-outs). A player is
     * "returned" for offset N only if they have any event exactly on
     * cohort day + N. Only mature cohorts count in the denominator:
     * cohort day + N must be today or earlier, so a young cohort never
     * drags the rate down before it had the chance to return.
     *
     * `reliable` is false when the raw-event retention window is not
     * longer than the offset: pruning would have deleted cohort-day
     * events, shifting first-seen forward and corrupting the cohort.
     * Keep ANALYTICS_RETENTION_DAYS >= 60 for a stable D30.
     *
     * @param  list<int>  $offsets
     * @return array{definition:string,offsets:array<int,array{
     *     cohort:int,returned:int,rate_pct:?float,reliable:bool}>}
     */
    public function retention(array $offsets = [1, 7, 30]): array {
        $offsets = array_values(array_unique(array_filter(
            array_map('intval', $offsets),
            fn (int $o): bool => $o >= 1 && $o <= 90)));
        sort($offsets);
        if ($offsets === []) $offsets = [1, 7, 30];

        // One row per (player, active UTC day); cohort math in PHP so
        // the query stays identical on MySQL and SQLite.
        $rows = DB::table('gameplay_analytics_events')
            ->selectRaw('user_id, DATE(occurred_at) as day')
            ->groupBy('user_id', 'day')->get();
        $firstDay = [];
        $activeDays = [];
        foreach ($rows as $row) {
            $uid = (int) $row->user_id;
            $activeDays[$uid][$row->day] = true;
            if (!isset($firstDay[$uid]) || $row->day < $firstDay[$uid]) {
                $firstDay[$uid] = $row->day;
            }
        }

        $today = CarbonImmutable::now('UTC')->startOfDay();
        $result = [];
        foreach ($offsets as $offset) {
            $cohort = 0;
            $returned = 0;
            foreach ($firstDay as $uid => $day) {
                $returnDay = CarbonImmutable::parse($day, 'UTC')
                    ->addDays($offset);
                if ($returnDay->greaterThan($today)) continue;
                $cohort++;
                if (isset($activeDays[$uid][$returnDay->format('Y-m-d')])) {
                    $returned++;
                }
            }
            $result[$offset] = [
                'cohort' => $cohort,
                'returned' => $returned,
                'rate_pct' => $cohort > 0
                    ? round(100 * $returned / $cohort, 1) : null,
                'reliable' => $this->retentionDays() > $offset,
            ];
        }
        return ['definition' => 'exact_day_first_event', 'offsets' => $result];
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
