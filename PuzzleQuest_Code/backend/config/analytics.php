<?php
/*
 * Gameplay analytics — owner-tunable knobs (wave 3, worker C).
 *
 * Privacy contract: only the allowlisted event names in
 * App\Services\GameplayAnalytics::EVENTS are ever stored, with only the
 * allowlisted, non-identifying properties in ::PROPERTIES. The server
 * stamps the existing player account id from the bearer token; the client
 * never sends a name, email, device id, advertising id or free text.
 * Players can opt out in the app settings (queue is dropped on device).
 * Rows older than `retention_days` are pruned by `pq:analytics-prune`
 * (also invoked from the `pq:tick` housekeeping path).
 */
return [
    'enabled' => env('ANALYTICS_ENABLED', true),
    // Days of raw events kept before pruning. Clamped to 1..365 in code.
    'retention_days' => (int) env('ANALYTICS_RETENTION_DAYS', 90),
    // Maximum events accepted in one ingestion batch. Clamped to 1..100.
    'max_batch' => (int) env('ANALYTICS_MAX_BATCH', 50),
];
