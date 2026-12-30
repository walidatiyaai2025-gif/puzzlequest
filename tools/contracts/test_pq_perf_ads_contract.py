"""Cross-language contract: performance budget + ad/economy policy.

Pins the Dart client policy (mobile_performance_diagnostics.dart,
ad_policy.dart) to the PHP server policy (PerformancePolicy.php, Ads.php)
so the two cannot drift apart silently:

- 100-piece budget: supported geometries, decoded/pack/cache/download
  bounds identical on both sides, and the per-asset bound matches the
  ContentStore download cap that actually enforces it.
- Rewarded ads are optional and SSV-only: requesting an ad grants
  nothing; the hint credit exists only inside the signed SSV callback.
- Interstitial frequency caps are hard ceilings/floors on both sides:
  admin/server settings may tighten, never loosen.
- Hints are earnable without payment (no paywall), with a bounded
  daily rewarded-hint allowance and bounded pending reward rows.

Run: python3 -m pytest tools/contracts/test_pq_perf_ads_contract.py
(or plain unittest). Source-level contract only; behaviour is covered by
the Dart and PHP test suites.
"""

import ast
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CODE = ROOT / "PuzzleQuest_Code"

DIAGNOSTICS = CODE / "Game/lib/core/mobile_performance_diagnostics.dart"
AD_POLICY = CODE / "Game/lib/core/ad_policy.dart"
CONTENT_DART = CODE / "Game/lib/core/content.dart"
PERF_PHP = CODE / "backend/app/Services/PerformancePolicy.php"
ADS_PHP = CODE / "backend/app/Services/Ads.php"
CONTENT_PHP = CODE / "backend/app/Services/Content.php"


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8")


def eval_arith(expr: str) -> int:
    """Evaluate a constant integer expression like 12*1024*1024 safely."""
    tree = ast.parse(expr.strip(), mode="eval")

    def walk(node):
        if isinstance(node, ast.Expression):
            return walk(node.body)
        if isinstance(node, ast.Constant) and isinstance(node.value, int):
            return node.value
        if isinstance(node, ast.BinOp) and isinstance(
            node.op, (ast.Mult, ast.Add, ast.Sub)
        ):
            left, right = walk(node.left), walk(node.right)
            if isinstance(node.op, ast.Mult):
                return left * right
            if isinstance(node.op, ast.Add):
                return left + right
            return left - right
        raise AssertionError(f"non-constant expression: {expr!r}")

    return walk(tree)


def dart_const(source: str, name: str) -> int:
    match = re.search(rf"static const {name}\s*=\s*([0-9][0-9\*\+\- ]*);", source)
    assert match, f"Dart constant {name} not found"
    return eval_arith(match.group(1))


def php_const(source: str, name: str) -> int:
    match = re.search(rf"public const {name}\s*=\s*([0-9][0-9\*\+\- ]*);", source)
    assert match, f"PHP constant {name} not found"
    return eval_arith(match.group(1))


class HundredPieceBudgetContract(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.dart = read(DIAGNOSTICS)
        cls.php = read(PERF_PHP)

    def test_supported_geometries_match_content_validator(self):
        dart = re.search(r"supportedPieceCounts=<int>\[([0-9,]+)\]", self.dart)
        php = re.search(r"SUPPORTED_PIECE_COUNTS=\[([0-9,]+)\]", self.php)
        content = re.search(r"in_array\(\$m\['piece_count'\],\[([0-9,]+)\]", read(CONTENT_PHP))
        self.assertIsNotNone(dart)
        self.assertIsNotNone(php)
        self.assertIsNotNone(content)
        self.assertEqual(dart.group(1), "16,36,64,100")
        self.assertEqual(php.group(1), dart.group(1))
        self.assertEqual(content.group(1), dart.group(1))

    def test_budget_constants_identical_both_sides(self):
        pairs = [
            ("maxPieceCount", "MAX_PIECE_COUNT", 100),
            ("masterEdgePx", "MASTER_EDGE_PX", 960),
            ("frameBudgetMicros", "FRAME_BUDGET_MICROS", 16667),
            ("maxAssetBytes", "MAX_ASSET_BYTES", 20 * 1024 * 1024),
            ("maxLevelPackBytes", "MAX_LEVEL_PACK_BYTES", 12 * 1024 * 1024),
            ("maxContentCacheBytes", "MAX_CONTENT_CACHE_BYTES", 256 * 1024 * 1024),
            ("maxConcurrentDownloads", "MAX_CONCURRENT_DOWNLOADS", 1),
            ("maxDecodedPuzzleBytes", "MAX_DECODED_PUZZLE_BYTES", 16 * 1024 * 1024),
        ]
        for dart_name, php_name, expected in pairs:
            with self.subTest(constant=php_name):
                self.assertEqual(dart_const(self.dart, dart_name), expected)
                self.assertEqual(php_const(self.php, php_name), expected)

    def test_asset_bound_matches_enforcing_download_cap(self):
        content = read(CONTENT_DART)
        match = re.search(r"_maxAssetBytes=([0-9\*]+);", content)
        self.assertIsNotNone(match, "ContentStore asset cap not found")
        self.assertEqual(
            eval_arith(match.group(1)),
            php_const(self.php, "MAX_ASSET_BYTES"),
        )

    def test_hundred_piece_decoded_estimate_within_budget(self):
        # 960x960 master RGBA + 100 pieces at 128x128 RGBA (tab allowance).
        estimate = 960 * 960 * 4 + 100 * 128 * 128 * 4
        self.assertEqual(estimate, 10_240_000)
        self.assertLessEqual(estimate, php_const(self.php, "MAX_DECODED_PUZZLE_BYTES"))
        # 201 downloadable assets at 100 pieces, fetched sequentially.
        self.assertIn("2*self::MAX_PIECE_COUNT+1", self.php)
        self.assertIn("assetCountFor(int pieceCount)=>2*pieceCount+1", self.dart)

    def test_client_payload_carries_budget_additively(self):
        self.assertIn("'budget'=>self::budget()", self.php)
        self.assertIn("'schema_version'=>1", self.php)


class AdEconomyContract(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.dart = read(AD_POLICY)
        cls.php = read(ADS_PHP)

    def test_interstitial_caps_identical_both_sides(self):
        pairs = [
            ("minInterstitialMinutesFloor", "MIN_INTERSTITIAL_MINUTES_FLOOR", 8),
            ("minInterstitialLevelsFloor", "MIN_INTERSTITIAL_LEVELS_FLOOR", 3),
            ("maxInterstitialsPer30MinCeiling", "MAX_INTERSTITIALS_PER_30MIN_CEILING", 3),
            ("maxInterstitialsPerSessionCeiling", "MAX_INTERSTITIALS_PER_SESSION_CEILING", 3),
            ("maxInterstitialsPerDayCeiling", "MAX_INTERSTITIALS_PER_DAY_CEILING", 6),
        ]
        for dart_name, php_name, expected in pairs:
            with self.subTest(constant=php_name):
                self.assertEqual(dart_const(self.dart, dart_name), expected)
                self.assertEqual(php_const(self.php, php_name), expected)

    def test_caps_actually_applied_not_just_declared(self):
        # Server authorisation clamps the admin policy before deciding.
        self.assertIn(
            "$policy=self::interstitialPolicy($this->adConfig->get());", self.php
        )
        # Client refresh clamps the server payload before storing it.
        self.assertIn("final caps=clampInterstitialPolicy(", self.dart)
        # Interstitials never carry an economic reward.
        self.assertIn("'economic_reward'=>false", self.php)

    def test_rewarded_optional_ssv_only_no_hint_paywall(self):
        for flag in (
            "rewardedAdsOptional=true",
            "rewardGrantRequiresSsv=true",
            "hintsEarnableWithoutPayment=true",
        ):
            self.assertIn(flag, self.dart)
        for flag in (
            "REWARDED_ADS_OPTIONAL=true",
            "REWARD_GRANT_REQUIRES_SSV=true",
            "HINTS_EARNABLE_WITHOUT_PAYMENT=true",
        ):
            self.assertIn(flag, self.php)
        self.assertEqual(dart_const(self.dart, "hintsPerRewardedAd"), 1)
        self.assertEqual(php_const(self.php, "HINTS_PER_REWARDED_AD"), 1)
        self.assertEqual(dart_const(self.dart, "maxRewardedHintsPerDay"), 20)
        self.assertEqual(php_const(self.php, "MAX_REWARDED_HINTS_PER_DAY"), 20)
        self.assertEqual(php_const(self.php, "MAX_PENDING_REWARD_REQUESTS"), 12)

    def test_request_grants_nothing_hint_credit_only_in_ssv_callback(self):
        request_start = self.php.index("public function request(")
        callback_start = self.php.index("public function verifyCallback(")
        request_body = self.php[request_start:callback_start]
        # No wallet credit of any kind while merely requesting an ad.
        self.assertNotIn("wallet->change", request_body)
        self.assertIn("'reward_granted'=>false", request_body)
        self.assertIn("'grant_requires_ssv'=>true", request_body)
        self.assertIn("'optional'=>true", request_body)
        # Daily hint cap + pending-row bound guard new requests.
        self.assertIn("hint_ad_daily_cap", request_body)
        self.assertIn("too_many_pending_reward_requests", request_body)
        # The single hint credit lives after the SSV callback entry point.
        credit = "['hints'=>self::HINTS_PER_REWARDED_AD]"
        self.assertEqual(self.php.count(credit), 1)
        self.assertGreater(self.php.index(credit), callback_start)
        # Signature verification precedes any grant in the callback.
        callback_body = self.php[callback_start:]
        self.assertLess(
            callback_body.index("openssl_verify"),
            callback_body.index(credit),
        )


if __name__ == "__main__":
    unittest.main()
