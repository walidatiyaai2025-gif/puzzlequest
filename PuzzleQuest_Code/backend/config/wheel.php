<?php
/*
 * Daily wheel of fortune — owner-tunable economy knobs.
 *
 * The server alone decides every prize: it picks a segment by the weights
 * below (random_int over the total weight) and credits the wallet. The app
 * only animates to the segment index the server returns; it never sends a
 * prize, a weight or a streak value.
 *
 * Streak tiers: `min_streak` is the first streak day (consecutive UTC days
 * with a free spin) that uses that tier's prize table. Keep every tier at
 * the same number of segments so the rendered wheel never changes shape;
 * only the amounts escalate. Weights are relative (they need not sum to
 * 100). A prize must grant coins and/or hints, both >= 0, weight > 0.
 */
return [
    'enabled' => env('WHEEL_ENABLED', true),
    // One free spin per UTC day; the streak counts consecutive UTC days on
    // which the free spin was taken and resets after any missed day.
    'free_spins_per_day' => 1,
    // Extra spins are earned only through a verified AdMob SSV rewarded ad
    // (reward type `wheel_extra_spin`), after today's free spin, capped here.
    'extra_spins_per_day' => 1, // release-prep tuning (docs/34): was 3
    'tiers' => [
        ['min_streak' => 1, 'prizes' => [
            ['id' => 'coins_20',   'label_ar' => '٢٠ عملة',   'label_en' => '20 coins',   'coins' => 20,  'hints' => 0, 'weight' => 30],
            ['id' => 'coins_50',   'label_ar' => '٥٠ عملة',   'label_en' => '50 coins',   'coins' => 50,  'hints' => 0, 'weight' => 25],
            ['id' => 'hint_1',     'label_ar' => 'تلميح',     'label_en' => '1 hint',     'coins' => 0,   'hints' => 1, 'weight' => 15],
            ['id' => 'coins_100',  'label_ar' => '١٠٠ عملة',  'label_en' => '100 coins',  'coins' => 100, 'hints' => 0, 'weight' => 12],
            ['id' => 'coins_30',   'label_ar' => '٣٠ عملة',   'label_en' => '30 coins',   'coins' => 30,  'hints' => 0, 'weight' => 8],
            ['id' => 'coins_150',  'label_ar' => '١٥٠ عملة',  'label_en' => '150 coins',  'coins' => 150, 'hints' => 0, 'weight' => 5],
            ['id' => 'hint_2',     'label_ar' => 'تلميحان',   'label_en' => '2 hints',    'coins' => 0,   'hints' => 2, 'weight' => 3],
            ['id' => 'coins_300',  'label_ar' => '٣٠٠ عملة',  'label_en' => '300 coins',  'coins' => 300, 'hints' => 0, 'weight' => 2],
        ]],
        ['min_streak' => 3, 'prizes' => [
            ['id' => 'coins_30',   'label_ar' => '٣٠ عملة',   'label_en' => '30 coins',   'coins' => 30,  'hints' => 0, 'weight' => 30],
            ['id' => 'coins_75',   'label_ar' => '٧٥ عملة',   'label_en' => '75 coins',   'coins' => 75,  'hints' => 0, 'weight' => 25],
            ['id' => 'hint_1',     'label_ar' => 'تلميح',     'label_en' => '1 hint',     'coins' => 0,   'hints' => 1, 'weight' => 15],
            ['id' => 'coins_150',  'label_ar' => '١٥٠ عملة',  'label_en' => '150 coins',  'coins' => 150, 'hints' => 0, 'weight' => 12],
            ['id' => 'coins_50',   'label_ar' => '٥٠ عملة',   'label_en' => '50 coins',   'coins' => 50,  'hints' => 0, 'weight' => 8],
            ['id' => 'coins_200',  'label_ar' => '٢٠٠ عملة',  'label_en' => '200 coins',  'coins' => 200, 'hints' => 0, 'weight' => 5],
            ['id' => 'hint_2',     'label_ar' => 'تلميحان',   'label_en' => '2 hints',    'coins' => 0,   'hints' => 2, 'weight' => 3],
            ['id' => 'coins_500',  'label_ar' => '٥٠٠ عملة',  'label_en' => '500 coins',  'coins' => 500, 'hints' => 0, 'weight' => 2],
        ]],
        ['min_streak' => 7, 'prizes' => [
            ['id' => 'coins_50',   'label_ar' => '٥٠ عملة',   'label_en' => '50 coins',   'coins' => 50,  'hints' => 0, 'weight' => 30],
            ['id' => 'coins_100',  'label_ar' => '١٠٠ عملة',  'label_en' => '100 coins',  'coins' => 100, 'hints' => 0, 'weight' => 25],
            ['id' => 'hint_1',     'label_ar' => 'تلميح',     'label_en' => '1 hint',     'coins' => 0,   'hints' => 1, 'weight' => 15],
            ['id' => 'coins_200',  'label_ar' => '٢٠٠ عملة',  'label_en' => '200 coins',  'coins' => 200, 'hints' => 0, 'weight' => 12],
            ['id' => 'coins_75',   'label_ar' => '٧٥ عملة',   'label_en' => '75 coins',   'coins' => 75,  'hints' => 0, 'weight' => 8],
            ['id' => 'coins_300',  'label_ar' => '٣٠٠ عملة',  'label_en' => '300 coins',  'coins' => 300, 'hints' => 0, 'weight' => 5],
            ['id' => 'hint_3',     'label_ar' => '٣ تلميحات', 'label_en' => '3 hints',    'coins' => 0,   'hints' => 3, 'weight' => 3],
            ['id' => 'coins_750',  'label_ar' => '٧٥٠ عملة',  'label_en' => '750 coins',  'coins' => 750, 'hints' => 0, 'weight' => 2],
        ]],
        ['min_streak' => 14, 'prizes' => [
            ['id' => 'coins_75',   'label_ar' => '٧٥ عملة',   'label_en' => '75 coins',   'coins' => 75,  'hints' => 0, 'weight' => 30],
            ['id' => 'coins_150',  'label_ar' => '١٥٠ عملة',  'label_en' => '150 coins',  'coins' => 150, 'hints' => 0, 'weight' => 25],
            ['id' => 'hint_2',     'label_ar' => 'تلميحان',   'label_en' => '2 hints',    'coins' => 0,   'hints' => 2, 'weight' => 15],
            ['id' => 'coins_300',  'label_ar' => '٣٠٠ عملة',  'label_en' => '300 coins',  'coins' => 300, 'hints' => 0, 'weight' => 12],
            ['id' => 'coins_100',  'label_ar' => '١٠٠ عملة',  'label_en' => '100 coins',  'coins' => 100, 'hints' => 0, 'weight' => 8],
            ['id' => 'coins_500',  'label_ar' => '٥٠٠ عملة',  'label_en' => '500 coins',  'coins' => 500, 'hints' => 0, 'weight' => 5],
            ['id' => 'hint_3',     'label_ar' => '٣ تلميحات', 'label_en' => '3 hints',    'coins' => 0,   'hints' => 3, 'weight' => 3],
            ['id' => 'coins_1000', 'label_ar' => '١٠٠٠ عملة', 'label_en' => '1000 coins', 'coins' => 1000,'hints' => 0, 'weight' => 2],
        ]],
    ],
];
