<?php
/*
 * Gameplay variety — owner-tunable knobs (wave: blocked/variety).
 *
 * Everything here is server-authoritative: the client only displays what
 * App\Services\Variety returns. Combo is computed from server placement
 * timestamps (game_events.created_at), the golden piece and the mystery
 * reward are deterministic hashes of the attempt id, stickers come from
 * verified progress, and village stages are gated on total best stars.
 * Coin payouts were halved in release-prep economy tuning (docs/34):
 * combo cap 15, golden 12, mystery EV ~14.7, album 75. Score bonuses
 * are unchanged; only coin inflation was cut.
 * All coin/hint credits go through Wallet with idempotent references
 * (`variety:*`), so retries can never double-pay.
 */
return [
    'enabled' => env('VARIETY_ENABLED', true),

    // Combo/streak: placements landing in distinct server seconds no more
    // than this far apart extend the chain (batch syncs cannot inflate it:
    // one chain step per second at most). Bonus score/coins are capped.
    'combo_window_seconds' => 8,
    'combo_min_chain' => 3,
    'combo_score_per_step' => 15,
    'combo_score_cap' => 240,
    'combo_coins_per_step' => 1,
    'combo_coins_cap' => 15,

    // Golden piece: one server-picked piece per attempt. Placing it in the
    // first half of the puzzle pays full, later pays half (rounded down).
    'golden_coins' => 12,
    'golden_score' => 100,

    // Mystery box: claimable once per attempt after this fraction of the
    // pieces is placed (server-verified). Reward is hash-picked from this
    // table; the client never chooses or previews the exact prize.
    'mystery_unlock_fraction' => 0.5,
    'mystery_rewards' => [
        ['coins' => 10, 'hints' => 0],
        ['coins' => 20, 'hints' => 0],
        ['coins' => 8, 'hints' => 1],
        ['coins' => 30, 'hints' => 0],
        ['coins' => 15, 'hints' => 1],
        ['coins' => 5, 'hints' => 0, 'shuffle_uses' => 1],
    ],

    // Adaptive difficulty: no verified placement for this long (server
    // clock, attempt playing) makes the player "stuck" and eligible for a
    // free assist offer. At most `assist_max_per_attempt` assists, at
    // least `assist_cooldown_seconds` apart. Assists never touch rating
    // helps (hints_used etc.) and are unavailable in arena/daily/offline.
    'stuck_seconds' => 45,
    'assist_max_per_attempt' => 2,
    'assist_cooldown_seconds' => 60,

    // Collection album: one sticker per published level (earned on first
    // verified completion; a 3-star best upgrades it to golden). Claiming
    // a fully collected world pays this once per world.
    'album_world_reward' => ['coins' => 75, 'hints' => 1],

    // Village progression tied to stars: total best stars required to
    // advance each building TO the keyed stage, on top of the existing
    // level-completion gate and coin price in APPROVED_PRODUCT_RULES.
    // The wallet reference stays `building:<id>:<stage>` (shared with
    // Rewards::upgrade) so the two paths can never double-charge.
    'village_star_gates' => [
        'cottage' => [1 => 1, 2 => 4, 3 => 8, 4 => 12],
        'windmill' => [1 => 3, 2 => 6, 3 => 10, 4 => 15],
    ],
];
