"""Static contract for PuzzleQuest onboarding/accessibility/offline.

Pins Programmer 16's policy layer so a refactor cannot silently drop:
the <60s first-puzzle FTUE (no account/ad/shop gate), large pieces,
colour-vision cues that never rely on colour alone, reduced motion,
text scaling, AR/EN RTL, and offline resume/reconciliation that can
never duplicate a reward. Rewards stay server-authoritative; these
tests pin that the client journal has no local claim path.

Run: python3 -m unittest tools.contracts.test_pq_accessibility_contract
(or directly: python3 tools/contracts/test_pq_accessibility_contract.py)
"""

import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
GAME = ROOT / "PuzzleQuest_Code" / "Game"
GUIDE = (GAME / "lib" / "core" / "guide_policy.dart").read_text(encoding="utf-8")
ACCESS = (GAME / "lib" / "core" / "accessibility_policy.dart").read_text(
    encoding="utf-8"
)
JOURNAL = (GAME / "lib" / "core" / "offline_journal.dart").read_text(
    encoding="utf-8"
)
DART_TEST = (GAME / "test" / "accessibility_ftue_offline_test.dart").read_text(
    encoding="utf-8"
)


class FtueContract(unittest.TestCase):
    def test_step_budgets_sum_under_sixty_seconds(self):
        budgets = [
            int(s)
            for s in re.findall(r"budget: Duration\(seconds: (\d+)\)", GUIDE)
        ]
        self.assertEqual(len(budgets), 6, "six FTUE steps")
        self.assertLess(sum(budgets), 60)
        # Inside the first puzzle after the two blocking steps.
        self.assertLessEqual(budgets[0] + budgets[1], 15)
        self.assertIn("maxTotalBudget = Duration(seconds: 60)", GUIDE)
        self.assertIn("firstPuzzlePieceCount = 16", GUIDE)

    def test_nothing_gates_the_first_puzzle(self):
        for token in (
            "requiresAccountBeforeFirstPuzzle = false",
            "requiresRewardedAdBeforeFirstPuzzle = false",
            "showsShopOrWheelBeforeFirstPuzzle = false",
        ):
            self.assertIn(token, GUIDE)

    def test_steps_are_skippable_bilingual_and_resumable(self):
        for step in (
            "languageAndWelcome",
            "startFirstPuzzle",
            "dragFirstPiece",
            "snapFirstPiece",
            "previewOrHint",
            "celebrateAndNext",
        ):
            self.assertIn(step, GUIDE)
        self.assertEqual(GUIDE.count("skippable: true"), 6)
        self.assertIn("class FtueProgress", GUIDE)
        self.assertIn("FtueStep? get nextStep", GUIDE)
        self.assertIn("ftueShouldRun", GUIDE)
        self.assertIn("hasCompletedAnyPuzzle", GUIDE)
        # AR + EN copy for the teaching steps.
        for ar, en in (
            ("اسحب أي قطعة", "Drag any piece"),
            ("هتلزق لوحدها", "snap in"),
            ("أول صورة", "first picture"),
        ):
            self.assertIn(ar, GUIDE)
            self.assertIn(en, GUIDE)


class AccessibilityContract(unittest.TestCase):
    def test_policy_is_pure_dart(self):
        self.assertNotIn("package:flutter", ACCESS)
        self.assertNotIn("package:flutter", GUIDE)

    def test_large_pieces_cap_board_but_never_lock_out(self):
        self.assertIn("enum PieceSizePreference { standard, large, extraLarge }",
                      ACCESS)
        self.assertIn("PieceSizePreference.large => 36", ACCESS)
        self.assertIn("PieceSizePreference.extraLarge => 16", ACCESS)
        self.assertIn("explicitChoice", ACCESS)
        for token in ("trayPieceScale", "snapToleranceMultiplier",
                      "minTouchTargetDp"):
            self.assertIn(token, ACCESS)

    def test_colorblind_cues_are_shape_pattern_and_label(self):
        for mode in ("protanopia", "deuteranopia", "tritanopia", "monochrome"):
            self.assertIn(mode, ACCESS)
        for token in ("cueFor", "'check'", "'cross'", "patternCues",
                      "labelAr", "labelEn"):
            self.assertIn(token, ACCESS)
        # Blue-vs-orange axis for protan/deutan, not red-vs-green.
        self.assertIn("0xFF0072B2", ACCESS)
        self.assertIn("0xFFD55E00", ACCESS)

    def test_reduced_motion_and_text_scale(self):
        self.assertIn("systemDisableAnimations", ACCESS)
        self.assertIn("preferences.reduceMotion || systemDisableAnimations",
                      ACCESS)
        self.assertIn("Duration.zero", ACCESS)
        self.assertIn("maxTextScale = 2.0", ACCESS)
        self.assertIn("minTextScale = 0.85", ACCESS)
        self.assertIn("clampUserTextScale", ACCESS)
        self.assertIn("puzzlequest.accessibility.v1", ACCESS)

    def test_ar_en_rtl(self):
        self.assertIn("enum PqLanguage { ar, en }", ACCESS)
        self.assertIn("bool get isRtl => this == PqLanguage.ar", ACCESS)
        self.assertIn("'rtl'", ACCESS)
        self.assertIn("'ltr'", ACCESS)
        self.assertIn("mirrorsInRtl", ACCESS)
        self.assertIn("endSign", ACCESS)
        for ar, en in (
            ("إمكانية الوصول", "Accessibility"),
            ("قطع كبيرة", "Large pieces"),
            ("تقليل الحركة", "Reduce motion"),
            ("حجم النص", "Text size"),
        ):
            self.assertIn(ar, ACCESS)
            self.assertIn(en, ACCESS)


class OfflineReconciliationContract(unittest.TestCase):
    def test_no_local_reward_claim_path(self):
        # The only claim answers in the journal are hard-coded false.
        self.assertGreaterEqual(
            JOURNAL.count("mayClaimRewardLocally => false"), 2)
        self.assertNotIn("mayClaimRewardLocally => true", JOURNAL)
        self.assertIn("pendingServerConfirmation", JOURNAL)
        self.assertIn("discardServerCompleted", JOURNAL)
        self.assertIn("keepForReview", JOURNAL)
        self.assertIn("replayPending", JOURNAL)
        self.assertIn("resumeLocal", JOURNAL)

    def test_replay_reuses_event_ids_and_operation_key(self):
        self.assertIn("replayOperationKey", JOURNAL)
        self.assertIn("'pq-events:$attemptId:$ids'", JOURNAL)
        self.assertIn("pendingBatch", JOURNAL)
        # Dedupe by event and piece on restore/reconcile.
        self.assertIn("seenEvents", JOURNAL)
        self.assertIn("seenPieces", JOURNAL)
        self.assertIn("duplicatePieceIds", JOURNAL)
        self.assertIn("acknowledgedPieceIds", JOURNAL)

    def test_resume_survives_corruption_and_clock_rewind(self):
        self.assertIn("pq.attempt_corrupt.", JOURNAL)
        self.assertIn("recordElapsedMs", JOURNAL)
        self.assertIn("resumeState", JOURNAL)
        self.assertIn("schemaVersion = 2", JOURNAL)
        # Account isolation from the original journal is preserved.
        self.assertIn("AttemptStorage", JOURNAL)
        self.assertIn("visibleActiveKey", JOURNAL)


class DartTestsCoverPolicy(unittest.TestCase):
    def test_policy_tests_exist(self):
        for name in (
            "budgets sum under 60s",
            "no account, ad, shop or wheel gates",
            "large pieces cap the offered board",
            "never rely on colour",
            "reduced motion: in-app OR system wins",
            "text scale combines OS and player",
            "AR is RTL and EN is LTR",
            "replay is idempotent",
            "server-completed discards journal",
            "local completion is only pending",
            "corrupt journal is quarantined",
        ):
            self.assertIn(name, DART_TEST)


if __name__ == "__main__":
    unittest.main()
