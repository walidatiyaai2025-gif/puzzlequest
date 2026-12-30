<?php
/*
 * Wave 4 social — owner-tunable economy knobs. The server alone decides
 * every amount below; the app only chooses a gift kind, a club name/code
 * and which friend to challenge. All dates are UTC (app timezone).
 */
return [
    'enabled' => env('SOCIAL_WAVE4_ENABLED', true),
    // Daily friend gift: server-minted (sender balance is untouched),
    // fixed amounts, one per ordered pair per day, hard send/receive caps.
    'gift' => [
        'coins' => 20,
        'hints' => 1,
        'send_cap_per_day' => 5,
        'receive_cap_per_day' => 5,
    ],
    // Async same-puzzle friend race reward, settled once per challenge.
    // Anti-farm: at most one rewarded challenge per pair per day and at
    // most `rewarded_cap_per_user_per_day` rewarded challenges per player.
    'challenge_reward' => [
        'winner_coins' => 60,
        'loser_coins' => 15,
        'draw_coins' => 30,
        'rewarded_cap_per_user_per_day' => 3,
    ],
    // Club lite: one club per player, weekly shared score goal. A member
    // may claim once per week across all clubs, only with own contribution.
    'club' => [
        'max_members' => 30,
        'weekly_goal_score' => 5000,
        'weekly_reward_coins' => 100,
        'weekly_reward_hints' => 1,
    ],
    'leaderboard_limit' => 150,
];
