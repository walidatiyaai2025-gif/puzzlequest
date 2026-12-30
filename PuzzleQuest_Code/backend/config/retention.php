<?php
/*
 * Retention + social-hub knobs (server-authoritative, owner-tunable).
 * No real-money purchases exist, so every price is earned coins and every
 * grant is free or coin-paid. The client only renders this state; streak
 * days, league points, season XP, gift amounts and club progress are all
 * derived on the server from attempts/friendships it already owns.
 */
return [
    'enabled' => env('RETENTION_ENABLED', true),

    // Daily streak: a freeze is bought ahead and spent to cover exactly
    // one missed day (yesterday); a repair fills yesterday afterwards at
    // a higher coin price inside a short honest window.
    'streak' => [
        'freeze_price_coins' => 150,
        'max_freezes' => 3,
        'repair_price_coins' => 300,
        'repair_window_hours' => 48, // from the end of the missed day
    ],

    // Weekly league: points are the player's best verified score per
    // level this UTC week (same source as leaderboard/weekly). Cohorts
    // are players in the same tier; settlement runs lazily on first read
    // of a new week and pays the promotion reward exactly once.
    'league' => [
        'tiers' => [
            ['id' => 'bronze', 'name_ar' => 'الدوري البرونزي', 'name_en' => 'Bronze League'],
            ['id' => 'silver', 'name_ar' => 'الدوري الفضي', 'name_en' => 'Silver League'],
            ['id' => 'gold', 'name_ar' => 'الدوري الذهبي', 'name_en' => 'Gold League'],
            ['id' => 'diamond', 'name_ar' => 'الدوري الماسي', 'name_en' => 'Diamond League'],
            ['id' => 'legend', 'name_ar' => 'دوري الأساطير', 'name_en' => 'Legend League'],
        ],
        'group_size' => 30,
        'promotion_count' => 5,
        'demotion_count' => 5,
        'promotion_reward_coins' => 200,
        'top_reward_coins' => 500, // rank 1 instead of the promotion reward
    ],

    // Season pass: fixed-length seasons from a fixed epoch so every
    // player shares one calendar. XP is derived from completed attempts
    // inside the season (score/10 + stars*10); premium is a coin price,
    // never a store price, and only ever unlocks the premium track.
    'season' => [
        'epoch' => '2026-01-05', // a Monday, UTC
        'length_days' => 28,
        'premium_price_coins' => 2000,
        'tiers' => [
            ['xp' => 100,  'free' => ['coins' => 50],   'premium' => ['coins' => 150]],
            ['xp' => 250,  'free' => ['hints' => 1],    'premium' => ['coins' => 200]],
            ['xp' => 450,  'free' => ['coins' => 100],  'premium' => ['hints' => 2]],
            ['xp' => 700,  'free' => ['coins' => 150],  'premium' => ['coins' => 300]],
            ['xp' => 1000, 'free' => ['hints' => 2],    'premium' => ['coins' => 400]],
            ['xp' => 1400, 'free' => ['coins' => 200],  'premium' => ['hints' => 3]],
            ['xp' => 1900, 'free' => ['coins' => 250],  'premium' => ['coins' => 500]],
            ['xp' => 2500, 'free' => ['hints' => 3],    'premium' => ['coins' => 650]],
            ['xp' => 3200, 'free' => ['coins' => 400],  'premium' => ['hints' => 5]],
            ['xp' => 4000, 'free' => ['coins' => 600],  'premium' => ['coins' => 1000]],
        ],
    ],

    // Friend gifts: a free daily coin gift to a friend, minted by the
    // server on claim. Cooldown per recipient + a daily send cap bound
    // the mint; the sender never pays and never chooses the amount.
    'gifts' => [
        'coins' => 50,
        'cooldown_hours' => 24,
        'expiry_days' => 7,
        'daily_send_cap' => 20,
    ],

    // Club lite: one club per player, a shared weekly points goal from
    // members' verified weekly scores, one reward claim per member-week.
    'club' => [
        'capacity' => 30,
        'weekly_goal_points' => 5000,
        'goal_reward_coins' => 200,
    ],

    'share_card' => [
        'token_days' => 30,
    ],
];
