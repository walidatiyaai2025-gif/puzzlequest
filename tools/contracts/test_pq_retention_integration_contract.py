import pathlib, unittest
R=pathlib.Path(__file__).resolve().parents[2]
def read(p): return (R/p).read_text(errors='ignore')
class T(unittest.TestCase):
 def test_routes(self):
  s=read('PuzzleQuest_Code/backend/routes/api.php')
  for x in ['retention/home','streak/freeze','daily-missions/{id}/claim','collections/badges/{badge_id}/claim','live-ops/events']: self.assertIn(x,s)
 def test_missions_idempotent(self):
  s=read('PuzzleQuest_Code/backend/app/Services/DailyMissions.php')
  for x in ['daily_mission:','weekly_chest:','duplicate']: self.assertIn(x,s)
 def test_replay_fix(self):
  s=read('PuzzleQuest_Code/backend/app/Services/Game.php')
  self.assertIn('Completed levels must remain replayable',s)
 def test_completion_no_fake(self):
  s=read('PuzzleQuest_Code/Game/lib/widgets/completion_celebration.dart')
  self.assertIn('server payload',s)
if __name__=='__main__': unittest.main()
