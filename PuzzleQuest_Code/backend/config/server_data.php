<?php
/*
 * Server data for the mega UI (docs/33_SERVER_DATA_AR.md).
 *
 * Everything the mega shop / profile / events / social screens render
 * comes from here (or the partial `server_data` settings row, which
 * wins at runtime) plus authoritative DB state. No real-money prices
 * exist (APPROVED_PRODUCT_RULES.json: real_money_purchases=false) and
 * there is no gems currency in the live economy, so shop prices are
 * earned coins and "gems" in the UI are hints, labelled as such.
 * Changing a reward below never re-pays an already-claimed row: every
 * grant rides a unique claims row + idempotent wallet reference.
 */
return [
    'enabled' => env('SERVER_DATA_ENABLED', true),

    // Arabic presentation for the existing coin offers. Prices/grants
    // themselves stay in puzzlequest.rules.store.offers (+ the
    // offer_prices settings override and monetization A/B variants);
    // this map only names them for the mega shop.
    'shop_titles_ar' => [
        'hint_pack' => 'تلميح إضافي',
        'shuffle_pack' => 'خلط إضافي',
        'full_image' => 'عرض الصورة الكاملة',
        'starter_pack' => 'حزمة البداية',
        'remove_ads' => 'إزالة الإعلانات نهائيًا',
        'cosmetic_village_lanterns' => 'فوانيس القرية الذهبية',
        'cosmetic_profile_frame' => 'إطار الملف الملكي',
        'cosmetic_golden_tray' => 'صينية القطع الذهبية',
        'cosmetic_nile_festival' => 'زينة مهرجان النيل',
    ],

    // Cosmetic coin sinks (release-prep economy tuning, docs/34).
    // One-time, permanent, purely cosmetic entitlements priced in
    // earned coins only. Ownership is the existing purchase_once
    // claims row; no gameplay advantage is granted.
    'cosmetic_offers' => [
        ['id' => 'cosmetic_village_lanterns', 'title' => 'Golden Village Lanterns',
         'title_ar' => 'فوانيس القرية الذهبية', 'price_coins' => 2000],
        ['id' => 'cosmetic_profile_frame', 'title' => 'Royal Profile Frame',
         'title_ar' => 'إطار الملف الملكي', 'price_coins' => 3500],
        ['id' => 'cosmetic_golden_tray', 'title' => 'Golden Piece Tray',
         'title_ar' => 'صينية القطع الذهبية', 'price_coins' => 5000],
        ['id' => 'cosmetic_nile_festival', 'title' => 'Nile Festival Decor',
         'title_ar' => 'زينة مهرجان النيل', 'price_coins' => 8000],
    ],

    // Achievement catalogue. `metric` is computed server-side from
    // authoritative tables only (see ServerData::metrics()).
    'achievements' => [
        ['id' => 'first_steps', 'title_ar' => 'الخطوات الأولى',
         'description_ar' => 'أكمل أول لغز لك', 'glyph' => 'puzzle',
         'rarity' => 'common', 'metric' => 'levels_completed',
         'target' => 1, 'reward_coins' => 50],
        ['id' => 'perfect_solver', 'title_ar' => 'الحلّال المثالي',
         'description_ar' => 'احصل على ٣ نجوم في مرحلة', 'glyph' => 'star',
         'rarity' => 'rare', 'metric' => 'perfect_levels',
         'target' => 1, 'reward_coins' => 100],
        ['id' => 'star_collector', 'title_ar' => 'جامع النجوم',
         'description_ar' => 'اجمع ١٠ نجوم', 'glyph' => 'star',
         'rarity' => 'rare', 'metric' => 'stars',
         'target' => 10, 'reward_coins' => 150],
        ['id' => 'puzzle_master', 'title_ar' => 'سيد الألغاز',
         'description_ar' => '٣ مراحل بثلاث نجوم', 'glyph' => 'crown',
         'rarity' => 'epic', 'metric' => 'perfect_levels',
         'target' => 3, 'reward_coins' => 300],
        ['id' => 'explorer_10', 'title_ar' => 'المستكشف',
         'description_ar' => 'أكمل ١٠ مراحل مختلفة', 'glyph' => 'compass',
         'rarity' => 'rare', 'metric' => 'levels_completed',
         'target' => 10, 'reward_coins' => 250],
        ['id' => 'explorer_25', 'title_ar' => 'رحّالة العوالم',
         'description_ar' => 'أكمل ٢٥ مرحلة مختلفة', 'glyph' => 'rocket',
         'rarity' => 'epic', 'metric' => 'levels_completed',
         'target' => 25, 'reward_coins' => 600],
        ['id' => 'star_collector_50', 'title_ar' => 'كنز النجوم',
         'description_ar' => 'اجمع ٥٠ نجمة', 'glyph' => 'gem',
         'rarity' => 'epic', 'metric' => 'stars',
         'target' => 50, 'reward_coins' => 500],
        ['id' => 'daily_7', 'title_ar' => 'المواظب',
         'description_ar' => 'استلم المكافأة اليومية ٧ مرات', 'glyph' => 'flame',
         'rarity' => 'rare', 'metric' => 'daily_claims',
         'target' => 7, 'reward_coins' => 200],
        ['id' => 'missions_10', 'title_ar' => 'منجز المهام',
         'description_ar' => 'أكمل ١٠ مهام', 'glyph' => 'target',
         'rarity' => 'rare', 'metric' => 'missions_claimed',
         'target' => 10, 'reward_coins' => 200],
        ['id' => 'wheel_10', 'title_ar' => 'صديق العجلة',
         'description_ar' => 'أدر عجلة الحظ ١٠ مرات', 'glyph' => 'bolt',
         'rarity' => 'common', 'metric' => 'wheel_spins',
         'target' => 10, 'reward_coins' => 150],
        ['id' => 'friends_3', 'title_ar' => 'الاجتماعي',
         'description_ar' => 'كوّن ٣ صداقات', 'glyph' => 'heart',
         'rarity' => 'rare', 'metric' => 'friends',
         'target' => 3, 'reward_coins' => 200],
        ['id' => 'crown_10000_coins', 'title_ar' => 'التاج الذهبي',
         'description_ar' => 'اكسب ١٠٠٠٠ عملة في مسيرتك', 'glyph' => 'crown',
         'rarity' => 'legendary', 'metric' => 'lifetime_coins',
         'target' => 10000, 'reward_coins' => 1000],
    ],

    // Weekly season (Monday 00:00 UTC -> next Monday). XP is derived
    // from completed attempts inside the window; nothing is stored
    // client-side and tiers pay once per season via claims rows.
    'season' => [
        'title_ar' => 'موسم الأسبوع',
        'xp_per_completion' => 10,
        'xp_per_star' => 5,
        'premium_price_coins' => 1500,
        'tiers' => [
            ['tier' => 1, 'xp_required' => 20,
             'free' => ['coins' => 50], 'premium' => ['coins' => 150]],
            ['tier' => 2, 'xp_required' => 50,
             'free' => ['hints' => 1], 'premium' => ['coins' => 250]],
            ['tier' => 3, 'xp_required' => 100,
             'free' => ['coins' => 100], 'premium' => ['hints' => 3]],
            ['tier' => 4, 'xp_required' => 180,
             'free' => ['coins' => 150], 'premium' => ['shuffle_uses' => 2]],
            ['tier' => 5, 'xp_required' => 300,
             'free' => ['coins' => 250], 'premium' => ['coins' => 750]],
        ],
    ],

    // Deterministic calendar rules. The daily event mirrors the real
    // daily challenge; the weekend event is a claimable bonus window
    // (not a completion multiplier, so nothing is silently promised).
    'events' => [
        'daily_enabled' => true,
        'season_enabled' => true,
        'weekend_enabled' => true,
        'weekend_title_ar' => 'مكافأة نهاية الأسبوع',
        'weekend_reward_coins' => 100,
        'calendar_weeks_ahead' => 4,
    ],

    // Friend gifts: system-funded, capped, one per friend per UTC day.
    'gifts' => [
        'coins' => 25,
        'daily_send_cap' => 10,
        'expiry_days' => 7,
    ],

    // League presentation over the existing weekly leaderboard.
    'league' => [
        'name_ar' => 'دوري الأسبوع',
        'promotion_count' => 5,
        'demotion_count' => 5,
    ],
];
