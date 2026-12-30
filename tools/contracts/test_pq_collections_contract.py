"""Collections/mastery contract checks (static, no PHP/Dart runtime).

Run: python3 -m pytest tools/contracts/test_pq_collections_contract.py
 or: python3 tools/contracts/test_pq_collections_contract.py
Paths are resolved relative to the repo root.
"""
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PHP = (ROOT / "PuzzleQuest_Code/backend/app/Services/CollectionsMastery.php").read_text()
DART = (ROOT / "PuzzleQuest_Code/Game/lib/core/collections_mastery_policy.dart").read_text()
RULES = json.loads(
    (ROOT / "PuzzleQuest_Code/backend/resources/product/APPROVED_PRODUCT_RULES.json").read_text()
)


def test_mastery_axes_and_weights():
    # no-hint 40 + speed 40/30/20/10 + piece-tier 10/15/20 = 100 max.
    assert "$noHint ? 40 : 0" in PHP
    for band, points in [("three_star", 40), ("two_star", 30),
                         ("within_limit", 20), ("over_limit", 10)]:
        assert f"'{band}' => {points}" in PHP
    assert "[1 => 10, 2 => 15, 3 => 20]" in PHP
    assert "MASTER_POINTS = 85" in PHP
    # Piece tiers mirror Game::standardTimeLimit bands.
    assert "$pieces <= 16 ? 1 : ($pieces <= 32 ? 2 : 3)" in PHP
    # Small (16-piece) no-hint three-star clear can still master: 40+40+10.
    assert 40 + 40 + 10 >= 85
    # Hinted clear can never master, even large + fastest: 0+40+20 < 85.
    assert 0 + 40 + 20 < 85


def test_mastery_only_from_verified_non_challenge_attempts():
    assert "where('state', 'completed')->where('rank_verified', true)" in PHP
    assert "friend_challenge_runs" in PHP
    assert "daily_challenge_entries" in PHP
    # Album collection is from confirmed progress, not attempts.
    assert "DB::table('progress')" in PHP
    assert "where('best_stars', '>=', 1)" in PHP
    assert "'next_level_id'" in PHP and "'percent'" in PHP


def test_badge_claim_one_time_idempotent_no_economy():
    assert "CLAIM_TYPE = 'badge_claim'" in PHP
    assert "lockForUpdate" in PHP
    assert "'duplicate' => true" in PHP and "'duplicate' => false" in PHP
    assert "badge_not_earned" in PHP and "badge_unknown" in PHP
    assert "'economic_reward' => false" in PHP
    # A claim stamp must never move currency (retry cannot double-pay).
    assert "app(Wallet" not in PHP and "->change(" not in PHP
    assert "DB::table('ledger')" not in PHP
    # Approved legacy badges stay non-economic and are all covered.
    legacy = {e["id"] for e in RULES["achievements"]["entries"]}
    assert legacy == set(RULES["collections"]["badge_achievement_ids"])
    for badge_id in legacy | {"crown_10000_coins"}:
        assert badge_id in PHP, badge_id
        assert all(e["economic_reward"] is False
                   for e in RULES["achievements"]["entries"])


def test_mastery_badge_ids_match_dart_and_php():
    php_ids = set(re.findall(r"'([a-z_]+)'\s*=>\s*\['[A-Z]", PHP))
    assert {"no_hint_solver", "no_hint_master", "speed_solver",
            "speed_master", "big_picture_solver", "album_master",
            "level_master", "mastery_collector"} <= php_ids
    # Dart displays server flags only; it never derives claimability.
    assert "b['claimable'] == true" in DART
    assert "claimable_badge_ids" in DART
    for getter in ["albums", "albumTotals", "masteryLevels", "badges",
                   "claimableBadges", "hasClaimableBadge"]:
        assert getter in DART


def test_no_migration_needed_existing_unique_claims_key():
    migrations = list((ROOT / "PuzzleQuest_Code/backend/database/migrations").glob(
        "2026_12_29_000012*"))
    assert migrations == [], "derived service must not add a drift-prone table"
    base = (ROOT / "PuzzleQuest_Code/backend/database/migrations/"
            "2026_11_25_000001_create_puzzlequest_tables.php").read_text()
    assert "unique(['user_id','type','reference'])" in base


if __name__ == "__main__":
    for name, fn in sorted(dict(globals()).items()):
        if name.startswith("test_"):
            fn()
            print(f"PASS {name}")
