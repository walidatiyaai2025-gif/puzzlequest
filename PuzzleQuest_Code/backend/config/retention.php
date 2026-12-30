<?php
/*
 * Retention loops (wave 4) — owner-tunable economy knobs + kill switches.
 *
 * Server-authoritative like the wheel / daily challenge: the app never
 * sends a streak, an absence length, league points, season XP or a prize.
 * Every reward below is credited through the wallet with an idempotent
 * reference, so a retried request can never pay twice.
 *
 * Kill switches: each feature can be stopped without a deploy either by
 * env (RETENTION_*_ENABLED=false) or at runtime through the existing
 * settings table (keys `retention.enabled`, `retention.streak.enabled`,
 * `retention.comeback.enabled`, `retention.league.enabled`,
 * `retention.season.enabled`, `retention.events.enabled`,
 * `retention.events.double_coins_weekend.enabled`,
 * `retention.events.puzzle_rush.enabled`). A boolean settings value wins
 * over config/env. Turning a switch off blocks new grants/claims; it
 * never revokes anything already credited.
 */
return [
    'enabled' => env('RETENTION_ENABLED', true),

    'streak' => [
        'enabled' => env('RETENTION_STREAK_ENABLED', true),
        // Free freezes granted once per ISO week (UTC), up to the cap.
        'freeze_grant_per_week' => 1,
        'freeze_cap' => 3,
        // Extra freeze purchasable with coins (server-priced).
        'freeze_cost_coins' => 150,
        // Repair a broken streak: pay coins to fill the missed days.
        'repair_cost_coins' => 200,
        'repair_max_gap_days' => 3,
        'repair_min_streak_days' => 2,
    ],

    'comeback' => [
        'enabled' => env('RETENTION_COMEBACK_ENABLED', true),
        // Absence tiers: full UTC days away => one-time welcome-back pack.
        // The highest tier reached is granted, once per absence episode.
        'tiers' => [
            3 => ['coins' => 200, 'hints' => 1],
            7 => ['coins' => 500, 'hints' => 2],
            14 => ['coins' => 1000, 'hints' => 3, 'shuffle_uses' => 1],
        ],
    ],

    'league' => [
        'enabled' => env('RETENTION_LEAGUE_ENABLED', true),
        // Weekly divisions, lowest first. `reward_coins` is paid at
        // settlement to every member who scored points that week.
        'divisions' => [
            ['key' => 'bronze', 'name_ar' => 'البرونزي', 'name_en' => 'Bronze', 'reward_coins' => 50],
            ['key' => 'silver', 'name_ar' => 'الفضي', 'name_en' => 'Silver', 'reward_coins' => 100],
            ['key' => 'gold', 'name_ar' => 'الذهبي', 'name_en' => 'Gold', 'reward_coins' => 200],
            ['key' => 'platinum', 'name_ar' => 'البلاتيني', 'name_en' => 'Platinum', 'reward_coins' => 350],
            ['key' => 'diamond', 'name_ar' => 'الماسي', 'name_en' => 'Diamond', 'reward_coins' => 500],
        ],
        'cohort_size' => 30,
        'promote_top' => 5,
        'relegate_bottom' => 5,
        // Points per completed attempt: rating * star + completion.
        'points_per_star' => 10,
        'points_per_completion' => 5,
    ],

    'season' => [
        'enabled' => env('RETENTION_SEASON_ENABLED', true),
        // Free track only. XP is derived server-side from completed
        // attempts inside the window: rating * xp_per_star + xp_per_completion.
        'id' => 'nile_season_1',
        'name_ar' => 'موسم النيل الأول',
        'name_en' => 'First Nile Season',
        'starts_at' => '2026-12-28T00:00:00Z',
        'ends_at' => '2027-01-25T00:00:00Z',
        'xp_per_star' => 10,
        'xp_per_completion' => 5,
        // level => [cumulative XP required, free-track reward]
        'levels' => [
            1 => ['xp' => 0, 'reward' => ['coins' => 50]],
            2 => ['xp' => 50, 'reward' => ['coins' => 75, 'hints' => 1]],
            3 => ['xp' => 120, 'reward' => ['coins' => 100]],
            4 => ['xp' => 220, 'reward' => ['coins' => 125, 'shuffle_uses' => 1]],
            5 => ['xp' => 350, 'reward' => ['coins' => 150, 'hints' => 1]],
            6 => ['xp' => 520, 'reward' => ['coins' => 200]],
            7 => ['xp' => 730, 'reward' => ['coins' => 250, 'full_image_uses' => 1]],
            8 => ['xp' => 990, 'reward' => ['coins' => 300, 'hints' => 2]],
            9 => ['xp' => 1300, 'reward' => ['coins' => 400, 'shuffle_uses' => 1]],
            10 => ['xp' => 1680, 'reward' => ['coins' => 600, 'hints' => 3]],
        ],
    ],

    'events' => [
        'enabled' => env('RETENTION_EVENTS_ENABLED', true),
        'double_coins_weekend' => [
            'enabled' => env('RETENTION_DOUBLE_COINS_ENABLED', true),
            // ISO weekdays (UTC): 5 = Friday, 6 = Saturday.
            'iso_weekdays' => [5, 6],
            'multiplier' => 2,
        ],
        'puzzle_rush' => [
            'enabled' => env('RETENTION_PUZZLE_RUSH_ENABLED', true),
            'duration_minutes' => 15,
            'max_runs_per_day' => 3,
            // Completed puzzles inside one run => coins (highest tier met).
            'tiers' => [2 => 100, 3 => 250, 5 => 500],
        ],
    ],
];
