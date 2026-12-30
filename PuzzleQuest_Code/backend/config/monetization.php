<?php
/*
 * Fair monetization knobs (owner-tunable, server-authoritative).
 *
 * APPROVED_PRODUCT_RULES.json keeps real_money_purchases=false, so every
 * price below is in earned in-game coins and every grant is free or
 * coin-paid. Nothing here may invent a store price or a fake grant: if
 * real-money IAP is ever approved it needs its own receipt-verification
 * path, not a flag flip here.
 *
 * A `monetization` row in the settings table (same shape, partial) wins
 * over these defaults at runtime, so prices/caps/A-B weights are
 * server-driven without an app release. Already-granted entitlements,
 * piggy balances and sticky A/B assignments never change retroactively.
 */
return [
    'enabled' => env('MONETIZATION_ENABLED', true),

    // Piggy bank: a fair slice of every completion award is *also* saved
    // into the bank (the wallet award itself is never reduced). Breaking
    // is free once the minimum is reached; a new cycle then starts.
    'piggy' => [
        'accrual_percent' => 10,      // of first/repeat completion coins
        'capacity' => 1000,           // accrual stops at capacity (no loss messaging tricks)
        'min_break' => 200,           // free break allowed from here up
    ],

    // Starter pack timing: only after the player finished a first puzzle
    // (so they know the game) and only inside the opening window. It is
    // never re-shown after purchase or an explicit decline, and the
    // countdown shown is the real server deadline.
    'starter' => [
        'window_hours' => 72,         // from account creation
        'requires_first_completion' => true,
    ],

    // Remove-ads: one permanent coin purchase. Removes banner +
    // interstitial only; opt-in rewarded ads stay available by choice.
    // No subscription, no expiry, no re-charge for owners.
    'remove_ads' => [
        'price_coins' => 5000,
    ],

    // Rewarded-ad frequency caps (server-enforced at request time;
    // grants still require Google SSV). Counts granted + live pending
    // requests for the UTC day so parallel requests cannot bypass caps.
    // offline_download (35 verified ads) and skip_level (up to 16) are
    // exempt: their approved server targets exceed these caps, and
    // capping them would make the mechanics unreachable.
    'rewarded' => [
        'daily_cap' => 30,
        'per_type_daily_cap' => 12,
        'cooldown_seconds' => 20,     // after a granted ad, same type
    ],

    // Churn-risk comeback: returning after a real absence arms one free
    // gift, claimable inside a short honest window, once per absence.
    'comeback' => [
        'absence_days' => 7,
        'claim_window_hours' => 48,
        'coins' => 300,
        'hints' => 2,
    ],

    // Price/offer A/B experiments. Assignment is sticky per player
    // (persisted on first exposure) and the charged price is always the
    // assigned variant's server price. Weights are relative.
    'experiments' => [
        'starter_price' => [
            'variants' => [
                'a' => ['weight' => 50, 'price_coins' => 400],
                'b' => ['weight' => 50, 'price_coins' => 350],
            ],
        ],
        'remove_ads_price' => [
            'variants' => [
                'a' => ['weight' => 50, 'price_coins' => 5000],
                'b' => ['weight' => 50, 'price_coins' => 4500],
            ],
        ],
    ],
];
