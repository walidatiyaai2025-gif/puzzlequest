"""Static convergence-matrix checks (PR #49), runnable without PHP/Flutter.

These mirror contracts asserted properly by the Dart/PHP suites; they exist
so a machine with only Python can still catch a deleted test file, a
softened failure-haptics pattern, or a vanished route. They are NOT a
substitute for `flutter test` / `php artisan test` in CI.
Run: python3 -m unittest test_convergence_matrix -v   (from this folder)
"""
import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[3]  # repo root
GAME = ROOT / "PuzzleQuest_Code" / "Game"
BACKEND = ROOT / "PuzzleQuest_Code" / "backend"


def read(path):
    return path.read_text(encoding="utf-8", errors="ignore")


class ConvergenceMatrixTest(unittest.TestCase):
    def test_failure_haptics_is_heavy_double_thump(self):
        src = read(GAME / "lib/features/haptics/haptic_pattern.dart")
        m = re.search(
            r"case HapticEvent\.wrongPlacement:.*?pulses: \[p\((\d+), ([\d.]+)\), "
            r"p\((\d+), ([\d.]+), (\d+)\)\]",
            src, re.S)
        self.assertIsNotNone(m, "wrongPlacement pattern not found")
        d1, i1, d2, i2, gap = m.groups()
        self.assertGreater(int(d2), int(d1))          # second hit longer
        self.assertGreater(float(i2), float(i1))      # second hit stronger
        self.assertGreater(int(gap), 0)               # audible/tactile gap
        self.assertIn("HapticPriority.critical", src.split(
            "case HapticEvent.wrongPlacement:")[1][:400])

    def test_area_test_files_exist(self):
        dart = {p.name for p in (GAME / "test").glob("*_test.dart")}
        for name in ["home_mega_home_test.dart", "haptics_pattern_test.dart",
                     "haptics_service_test.dart", "shop_mega_test.dart",
                     "social_hub_widget_test.dart", "daily_challenge_test.dart",
                     "reconnect_auto_sync_test.dart",
                     "convergence_matrix_test.dart"]:
            self.assertIn(name, dart)
        php = {p.name for p in (BACKEND / "tests/Feature").glob("*Test.php")}
        for name in ["WheelTest.php", "DailyChallengeTest.php",
                     "DoubleRewardTest.php", "FriendsArenaTest.php",
                     "PieceSyncIdempotencyTest.php",
                     "ConvergenceAdsRetentionTest.php"]:
            self.assertIn(name, php)

    def test_backend_routes_for_convergence_areas(self):
        routes = read(BACKEND / "routes/api.php")
        for needle in ["ads/ssv", "rewards/wheel/spin", "daily-challenge",
                       "shop/purchases", "social/friends",
                       "attempts/{id}/offline/sync", "rewards/daily/claim"]:
            self.assertIn(needle, routes)

    def test_retention_social_backend_landed(self):
        # Worker 2 (docs/33) landed these after worker 4 wrote the gap
        # check; now assert routes + feature tests + client adapter exist.
        routes = read(BACKEND / "routes/api.php")
        for needle in ["social/gifts", "social/club", "social/league",
                       "retention/state", "season-pass"]:
            self.assertIn(needle, routes)
        self.assertTrue((BACKEND / "tests/Feature"
                         / "RetentionSocialRoutesTest.php").exists())
        self.assertTrue((GAME / "test"
                         / "retention_social_api_test.dart").exists())
        lib = read(GAME / "lib/screens/screens.dart")
        self.assertIn("RetentionSocialApi", lib,
                      "adapter must stay mounted in _megaSocial/_megaEvents")

    def test_manual_checklist_doc_covers_required_areas(self):
        doc = read(ROOT / "docs/34_CONVERGENCE_TEST_MATRIX_AR.md")
        for needle in ["double-thump", "العجلة", "التحدي اليومي", "أوفلاين",
                       "مضاعفة", "المتجر", "الهدايا", "النادي", "الدوري",
                       "تجميد السلسلة", "RTL"]:
            self.assertIn(needle, doc)


if __name__ == "__main__":
    unittest.main()
