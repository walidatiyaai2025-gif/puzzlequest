<?php
/*
 * Daily challenge — owner-tunable economy knobs.
 *
 * One server-selected published puzzle per UTC day, the same for every
 * player. The server alone picks the level (deterministic UTC-date seed
 * over the published catalog, pinned in `daily_challenges` on first use
 * that day), runs the timed attempt through the existing attempts system,
 * ranks the daily leaderboard, and credits the reward below through the
 * wallet with an idempotent reference. The app never sends a level, a
 * score, a streak or a prize.
 *
 * Reward tiers are keyed by the server-computed star rating of the timed
 * attempt (1..3). On top of the tier, a streak bonus adds
 * `streak_bonus_coins_per_day` coins for every consecutive completed day
 * beyond the first, capped at `streak_bonus_cap_coins`.
 */
return [
    'enabled' => env('DAILY_CHALLENGE_ENABLED', true),
    // Do not repeat a level used in the previous N days while another
    // eligible published level exists.
    'avoid_repeat_days' => 14,
    'reward_tiers' => [
        1 => ['coins' => 100, 'hints' => 0],
        2 => ['coins' => 200, 'hints' => 1],
        3 => ['coins' => 300, 'hints' => 2],
    ],
    'streak_bonus_coins_per_day' => 10,
    'streak_bonus_cap_coins' => 100,
    'leaderboard_limit' => 100,
];
