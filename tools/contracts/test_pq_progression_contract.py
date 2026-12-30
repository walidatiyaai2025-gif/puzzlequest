"""Progression contract: unlock / replay / world-chapter completion.

Programmer 13 (worlds/progression/replay). Pins the invariants shared by
the pure Dart policy, the Flutter screens and the Laravel authority:

* 1 star completes a level and unlocks its same-world successor;
  3 stars are mastery, never a gate.
* A completed level is always replayable (1/2/3 stars), even after its
  predecessor link is re-pointed or the catalog flag goes stale.
* Worlds are independent chapters; a legacy cross-world predecessor
  frees only a first stage; a broken predecessor locks an uncompleted
  level; unpublished content stays locked and uncounted.
* World/chapter percent is honest: 100 only when every published level
  is complete, 0 when unconfirmed/empty, zero-star rows never count.

Known gaps are @unittest.expectedFailure with the exact coordinator fix
in the docstring: when the shared file is fixed the test turns into an
unexpected success, which fails the suite until the marker is removed.
Run: python3 -m unittest tools.contracts.test_pq_progression_contract
(or directly: python3 tools/contracts/test_pq_progression_contract.py)
"""

import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
GAME = ROOT / "PuzzleQuest_Code" / "Game"
BACKEND = ROOT / "PuzzleQuest_Code" / "backend"


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8")


class ProgressionPolicyContract(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.policy = read(GAME / "lib" / "core" / "progression_policy.dart")
        cls.policy_test = read(GAME / "test" / "progression_policy_test.dart")
        cls.screens = read(GAME / "lib" / "screens" / "screens.dart")
        cls.world_progress = read(GAME / "lib" / "widgets" / "world_progress.dart")
        cls.game_php = read(BACKEND / "app" / "Services" / "Game.php")
        cls.backend_test = read(
            BACKEND / "tests" / "Feature" / "ProgressionTest.php")

    # --- Dart policy -------------------------------------------------
    def test_policy_completion_is_one_star_never_three(self):
        self.assertIn("kProgressionCompletionStars = 1", self.policy)
        self.assertRegex(self.policy,
                         r"bool get completed => stars >= kProgressionCompletionStars")
        self.assertNotRegex(self.policy, r"completed =>[^\n]*>=\s*3")

    def test_policy_replay_outranks_flag_and_predecessor(self):
        self.assertRegex(self.policy,
                         r"bool get replayable => published && completed")
        self.assertRegex(self.policy,
                         r"bool get playable => published && \(serverUnlocked \|\| completed\)")
        # Own completion is checked before any predecessor rule.
        body = self.policy.split("bool progressionUnlocked(")[1]
        self.assertLess(body.index("if (level.completed) return true"),
                        body.index("predecessor.completed"))

    def test_policy_predecessor_and_cross_world_rules(self):
        self.assertIn("if (predecessor == null) return false", self.policy)
        self.assertIn("predecessor.worldId != level.worldId", self.policy)
        self.assertIn("return level.position == 1", self.policy)
        self.assertIn("return predecessor.completed", self.policy)

    def test_policy_honest_percent(self):
        # Floored, capped at 99 until truly complete; 0 unconfirmed/empty.
        self.assertIn("(done * 100) ~/ total", self.policy)
        self.assertIn("floored > 99 ? 99 : floored", self.policy)
        self.assertIn("if (!confirmed || total <= 0 || done <= 0) return 0",
                      self.policy)
        self.assertIn("if (done >= total) return 100", self.policy)
        # Zero-star picture rows never count as completed.
        self.assertIn("(starCount ?? 0) >= 1", self.policy)
        # Chapter is the world unit; no divergent second calculation.
        self.assertIn("progressionForChapter", self.policy)
        self.assertIn("progressionForWorld(levels, chapterWorldId",
                      self.policy)

    def test_policy_tests_cover_the_invariants(self):
        for needle in ("1 and 2 stars complete and replay",
                       "re-pointed predecessor",
                       "broken predecessor link",
                       "cross-world predecessor",
                       "never a rounded-up 100",
                       "zero-star picture rows"):
            self.assertIn(needle, self.policy_test)

    # --- Backend authority (read-only for this programmer) -----------
    def test_backend_predecessor_requires_one_star_not_three(self):
        self.assertIn("where('best_stars','>=',1)", self.game_php)
        self.assertNotRegex(
            self.game_php,
            r"previous->id\)->where\('best_stars','>=',3\)")
        # Catalog progress set uses the same one-star rule.
        self.assertRegex(self.game_php,
                         r"\$progress=\$uid\?DB::table\('progress'\)[^\n]*best_stars','>=',1")

    def test_backend_world_independence_and_broken_link(self):
        self.assertIn("if(!$level->previous_level_id)return true",
                      self.game_php)
        self.assertIn("if(!$previous)return false", self.game_php)
        self.assertIn("$previous->world_id!==$level->world_id",
                      self.game_php)
        self.assertIn("(int)$level->position===1", self.game_php)
        # Published level + revision + world gate comes first.
        self.assertIn(
            "if(!$level->published||!$level->active_revision_id||!$world?->published)return false",
            self.game_php)

    def test_backend_tests_cover_the_invariants(self):
        for needle in ("test_one_or_two_star_predecessor_unlocks_next",
                       "test_completed_level_is_replayable_at_one_star",
                       "test_broken_predecessor_link_locks",
                       "test_cross_world_predecessor_only_frees_first_stage",
                       "test_completed_level_stays_replayable_after_predecessor_relink"):
            self.assertIn(needle, self.backend_test)

    def test_level_grid_tile_allows_replay_of_completed(self):
        self.assertIn("final playable=level.unlocked || stars>0",
                      self.screens)

    # --- Known gaps: exact coordinator fixes --------------------------
    def test_backend_own_completion_keeps_level_unlocked_for_replay(self):
        """BUG: Game::unlocked()/catalog() never check the level's OWN
        progress row, so re-pointing/deleting previous_level_id (or a
        cross-world link on a non-first stage) re-locks a completed
        level for replay, contradicting Game/AGENTS.md ("Completed
        levels must remain replayable") and the level-grid tile, which
        already treats stars>0 as playable.

        Coordinator fix in backend/app/Services/Game.php:
        * unlocked(): after the published/revision/world gate, add
          if(DB::table('progress')->where('user_id',$uid)
               ->where('level_id',$level->id)
               ->where('best_stars','>=',1)->exists())return true;
        * catalog(): OR $progress->has($l->id) into $unlocked.
        Then remove this expectedFailure marker; the PHP regression
        test_completed_level_stays_replayable_after_predecessor_relink
        must pass.
        """
        unlocked_body = self.game_php.split(
            "public function unlocked")[1].split("public function catalog")[0]
        self.assertRegex(
            unlocked_body,
            r"progress'\)->where\('user_id',\$uid\)\s*->where\('level_id',\$level->id\)")
        catalog_body = self.game_php.split(
            "public function catalog")[1].split("$limit=self::")[0]
        self.assertIn("$progress->has($l->id)", catalog_body)

    @unittest.expectedFailure
    def test_level_preview_start_allows_replay_of_completed(self):
        """BUG: the level grid lets a completed level through
        (playable = unlocked || stars>0) but _levelPreview() gates
        Start/offline on level.unlocked alone, so a completed level
        whose catalog flag is stale opens a preview that cannot start.

        Coordinator fix in Game/lib/screens/screens.dart: drive the
        preview from progression_policy (playable/replayable, using the
        collections best_stars already fetched for the grid), i.e.
        onPressed: playable ? ... : null for Start and the offline
        menu item. Then remove this expectedFailure marker.
        """
        preview = self.screens.split("Widget _levelPreview()")[1] \
            .split("Widget _previewArt")[0]
        self.assertNotIn("onPressed: level.unlocked ?", preview)
        self.assertNotIn("enabled: level.unlocked", preview)

    @unittest.expectedFailure
    def test_world_percent_uses_honest_progression_policy(self):
        """GAP: WorldProgress.percent rounds (199/200 shows 100% while
        incomplete) and _completedLevelsFor counts zero-star picture
        rows as completed. Coordinator fix: compute world/chapter
        progress via progression_policy (progressionForWorld +
        completedLevelIdsFromPictures) in screens.dart/world_progress
        .dart, keeping the unconfirmed placeholder behaviour. Then
        remove this expectedFailure marker.
        """
        wired = ("progression_policy" in self.screens
                 or "progression_policy" in self.world_progress)
        self.assertTrue(wired)
        self.assertNotIn("((completed*100)/total).round()",
                         self.world_progress)


if __name__ == "__main__":
    unittest.main(verbosity=2)
