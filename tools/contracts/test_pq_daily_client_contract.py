"""Static contract for the PuzzleQuest daily-challenge Flutter client.

Pins the client side of the daily-retention wiring so a refactor cannot
silently drop: the 3 difficulties, streak/calendar/missions hooks,
offline/empty/error/loading states, RTL AR/EN, and claim-retry
idempotency UI. The server stays authoritative — these tests also pin
that the client invents no calendar/mission/difficulty data when the
server sends none.

Run: python3 -m unittest tools.contracts.test_pq_daily_client_contract
(or directly: python3 tools/contracts/test_pq_daily_client_contract.py)
"""

import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
GAME = ROOT / "PuzzleQuest_Code" / "Game"
SCREEN = (GAME / "lib" / "screens" / "daily_challenge_screen.dart").read_text(
    encoding="utf-8"
)
POLICY = (GAME / "lib" / "core" / "daily_challenge_policy.dart").read_text(
    encoding="utf-8"
)
DART_TEST = (GAME / "test" / "daily_challenge_test.dart").read_text(
    encoding="utf-8"
)


class DailyEndpointsContract(unittest.TestCase):
    def test_server_endpoints_only(self):
        for endpoint in (
            "daily-challenge'",
            "daily-challenge/leaderboard?scope=",
            "daily-challenge/claim",
        ):
            self.assertIn(endpoint, SCREEN)
        # Client never starts/settles an attempt itself; gameplay does.
        self.assertNotIn("daily-challenge/start", SCREEN.replace(
            "`POST daily-challenge/start`, inside gameplay", ""))


class ClaimIdempotencyUiContract(unittest.TestCase):
    def test_stable_operation_key_per_claim_date(self):
        # One key per claim date, created once and retained on failure.
        self.assertIn("final Map<String, String> _claimKeys", SCREEN)
        self.assertIn("_claimKeys.putIfAbsent(claimDate", SCREEN)
        self.assertIn("postWithKey(", SCREEN)
        # Key released only after server confirmation.
        self.assertIn("_claimKeys.remove(claimDate)", SCREEN)
        # A plain post() would mint a fresh key per retry: forbidden here.
        self.assertNotIn("s.api.post('daily-challenge/claim'", SCREEN)

    def test_duplicate_and_retry_are_explained(self):
        self.assertIn("result['duplicate'] == true", SCREEN)
        self.assertIn("already claimed", SCREEN)
        self.assertIn("لم تُضف مرة ثانية", SCREEN)
        self.assertIn("_failedClaimDates", SCREEN)
        self.assertIn("Retry claim", SCREEN)
        self.assertIn("will not double-pay", SCREEN)

    def test_claims_lock_while_one_is_in_flight_and_offline(self):
        self.assertIn("_claimBusy || s.offline", SCREEN)
        self.assertIn("loading: _claimingDate == claimDate", SCREEN)


class StatesContract(unittest.TestCase):
    def test_loading_error_empty_are_distinct(self):
        self.assertIn("CircularProgressIndicator", SCREEN)
        # Load failure renders the error, not "not available".
        self.assertIn("PQEmpty(text: _loadError!", SCREEN)
        self.assertIn("not available right now", SCREEN)
        self.assertIn("No published puzzle is available", SCREEN)
        self.assertIn("Nobody has finished", SCREEN)

    def test_leaderboard_failure_is_isolated(self):
        self.assertIn("_boardError", SCREEN)
        self.assertIn("_loadBoard()", SCREEN)
        self.assertIn("_switchScope", SCREEN)

    def test_offline_is_explicit_and_blocks_actions(self):
        self.assertIn("You are offline", SCREEN)
        self.assertIn("أنت غير متصل", SCREEN)
        self.assertIn("canPlay = !s.offline", SCREEN)

    def test_unknown_and_unconfirmed_entry_states(self):
        self.assertIn("unknownEntryState", POLICY)
        self.assertIn("Confirming your reward status", SCREEN)
        # Completed-but-unconfirmed must not claim it was paid.
        self.assertIn("else if (view.claimed)", SCREEN)

    def test_pending_claim_survives_unavailable_today(self):
        unavailable = SCREEN.split("else if (!view.available)")[1]
        self.assertIn("pendingClaimDates", unavailable.split("else ...[")[0])


class DifficultiesCalendarMissionsContract(unittest.TestCase):
    def test_three_difficulties_from_piece_count(self):
        for token in ("DailyDifficulty.easy", "DailyDifficulty.medium",
                      "DailyDifficulty.hard", "dailyDifficultyForPieces"):
            self.assertIn(token, POLICY)
        for label in ("سهل", "متوسط", "صعب", "Easy", "Medium", "Hard"):
            self.assertIn(label, POLICY)

    def test_optional_hooks_parse_only_when_sent(self):
        for key in ("difficulties", "calendar", "streak_calendar",
                    "missions", "mission_hooks"):
            self.assertIn(f"'{key}'", POLICY)
        # No hard-coded fake rows in the screen.
        self.assertNotRegex(SCREEN, re.compile(r"calendarDays\s*=\s*\["))
        self.assertNotRegex(SCREEN, re.compile(r"missionHooks\s*=\s*\["))
        self.assertIn("days.isEmpty", SCREEN)
        self.assertIn("hooks.isEmpty", SCREEN)
        self.assertIn("hasDifficultyChoice", SCREEN)

    def test_difficulty_choice_locks_after_attempt_starts(self):
        self.assertIn("locked = view.hasEntry", SCREEN)

    def test_streak_and_reset_render_from_server(self):
        for token in ("streak_days", "next_streak_day", "wheel_streak_days",
                      "streak_bonus", "next_reset_at", "pending_claim_dates"):
            self.assertIn(f"'{token}'", POLICY)


class RtlBilingualContract(unittest.TestCase):
    def test_directionality_follows_language(self):
        self.assertIn(
            "textDirection: s.arabic ? TextDirection.rtl : TextDirection.ltr",
            SCREEN,
        )
        # Dates/times/scores stay LTR inside RTL.
        self.assertGreaterEqual(SCREEN.count("TextDirection.ltr"), 4)

    def test_every_visible_string_has_ar_and_en(self):
        # Each s.tr('...', '...') call carries both languages; spot-pin
        # the retention-critical ones.
        for ar, en in (
            ("تحدي اليوم", "Daily Challenge"),
            ("تقويم السلسلة", "Streak calendar"),
            ("مهام مرتبطة باليوم", "Today\\'s missions"),
            ("اختر الصعوبة", "Choose difficulty"),
            ("إعادة محاولة الاستلام", "Retry claim"),
        ):
            self.assertIn(ar, SCREEN)
            self.assertIn(en, SCREEN)


class DartTestsCoverPolicy(unittest.TestCase):
    def test_policy_tests_exist(self):
        for name in ("difficulty derives from piece count",
                     "server difficulties parse",
                     "streak calendar parses",
                     "mission hooks parse",
                     "none invented",
                     "pending claim dates validated"):
            self.assertIn(name, DART_TEST)


if __name__ == "__main__":
    unittest.main()
