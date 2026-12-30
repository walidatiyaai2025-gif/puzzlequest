<?php
$config = [
    'version' => '1.0.41',
    'rules' => json_decode(file_get_contents(base_path('resources/product/APPROVED_PRODUCT_RULES.json')), true),
    'google_client_id' => env('GOOGLE_CLIENT_ID', '669275008728-h75erb2344tipd76enr2fahcd4h5frea.apps.googleusercontent.com'),
    'firebase_project' => env('FIREBASE_PROJECT_ID', 'puzzlequest50sols'),
    'firebase_credentials' => env('FIREBASE_CREDENTIALS'),
    'ad_units' => array_filter(explode(',', env('ADMOB_REWARDED_UNITS', ''))),
    'release_public_key' => env('RELEASE_PUBLIC_KEY'),
    'catalog_signing_key' => env('CATALOG_SIGNING_KEY'),
    'legal_approved' => env('LEGAL_APPROVED', false),
    'delete_enabled' => env('ACCOUNT_DELETION_ENABLED', false),
    'enforce_tls' => env('ENFORCE_HTTPS', true),
    'token_days' => 30,
    // Owner economy knobs (2026-12-29 decision): first completion 500 coins,
    // every repeat completion 50 coins, each doublable once via rewarded SSV.
    // A `repeat_completion_coins` row in the settings table overrides the env
    // default at runtime; already-credited awards never change retroactively.
    'first_completion_coins' => (int) env('FIRST_COMPLETION_COINS', 500),
    'repeat_completion_coins' => (int) env('REPEAT_COMPLETION_COINS', 50),
    // Anti-farming decay (release-prep economy tuning, docs/34): the
    // promised repeat award is paid in full for the first repeats each
    // UTC day, then decays; rewarded-ad doubling mirrors only the
    // first repeats of the day. First completions are unaffected.
    'repeat_full_awards_per_day' => (int) env('REPEAT_FULL_AWARDS_PER_DAY', 5),
    'repeat_decayed_coins' => (int) env('REPEAT_DECAYED_COINS', 10),
    'repeat_double_awards_per_day' => (int) env('REPEAT_DOUBLE_AWARDS_PER_DAY', 2),
    'support_email' => 'info@50sols.com',
 ];
// The installed checkpoint is authoritative, even when a PHP worker has an
// older compiled config script. Keep the literal version as the setup fallback.
$installed = base_path('VERSION');
if (is_file($installed)) {
    $value = trim((string) file_get_contents($installed));
    if (preg_match('/^\d+\.\d+\.\d+$/D', $value)) $config['version'] = $value;
}
return $config;
