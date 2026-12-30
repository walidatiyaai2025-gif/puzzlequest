"""Source contract for PuzzleQuest retention push.

Runnable without PHP/Flutter toolchains:
    python3 tools/contracts/test_pq_push_contract.py
(from the repo root)

This pins the cross-language contract between the Laravel service and
the Flutter client: retention kinds, deep-link screens, quiet hours,
frequency caps and opt-in gating must not drift apart. Behavioural
coverage lives in backend/tests/Feature/PushRetentionTest.php and
Game/test/push_deep_link_test.dart.
"""
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2] / "PuzzleQuest_Code"
NOTIFICATIONS = (ROOT / "backend/app/Services/Notifications.php").read_text()
LOCAL_SCHEDULE = (ROOT / "backend/app/Services/LocalSchedule.php").read_text()
FCM = (ROOT / "backend/app/Services/Fcm.php").read_text()
PUSH_SERVICE = (ROOT / "Game/lib/core/push_service.dart").read_text()

RETENTION = {
    "daily_ready": "daily_challenge",
    "streak_risk": "daily_challenge",
    "village_done": "village",
}


def php_retention_map():
    block = re.search(r"public const RETENTION=\[(.*?)\];", NOTIFICATIONS, re.S)
    assert block, "RETENTION const missing"
    return dict(re.findall(r"'(\w+)'\s*=>\s*\['\w+','(\w+)','\d\d:\d\d'\]", block.group(1)))


def dart_retention_map():
    block = re.search(r"retentionScreens=\{(.*?)\};", PUSH_SERVICE, re.S)
    assert block, "retentionScreens missing"
    return dict(re.findall(r"'(\w+)':'(\w+)'", block.group(1)))


class RetentionContractTest(unittest.TestCase):
    def test_kinds_and_screens_match_across_languages(self):
        self.assertEqual(RETENTION, php_retention_map())
        self.assertEqual(RETENTION, dart_retention_map())
        for screen in set(RETENTION.values()):
            self.assertIn(f"'{screen}'", NOTIFICATIONS)   # SCREENS allowlist
            self.assertIn(f"'{screen}'", PUSH_SERVICE)    # client allowlist

    def test_quiet_hours_2200_0800_both_sides(self):
        self.assertIn("QUIET_START_HOUR = 22", LOCAL_SCHEDULE)
        self.assertIn("QUIET_END_HOUR = 8", LOCAL_SCHEDULE)
        self.assertIn("local.hour>=22||local.hour<8", PUSH_SERVICE)
        # Server enforces at dispatch, in the recipient timezone.
        self.assertIn("LocalSchedule::isQuietAt($now,$u->timezone)", NOTIFICATIONS)
        self.assertIn("quiet_hours_outside_grace", NOTIFICATIONS)

    def test_frequency_caps(self):
        self.assertIn("NONCRITICAL_MAX_PER_24H=2", NOTIFICATIONS)
        self.assertIn("RETENTION_MAX_PER_24H=2", NOTIFICATIONS)
        self.assertIn("RETENTION_MAX_PER_KIND_24H=1", NOTIFICATIONS)
        self.assertIn("RETENTION_MIN_GAP_HOURS=3", NOTIFICATIONS)
        for reason in ("rolling_24h_cap", "retention_kind_cap_24h",
                       "retention_cap_24h", "retention_min_gap"):
            self.assertIn(reason, NOTIFICATIONS)

    def test_opt_in_gating_and_no_marketing_consent(self):
        retention = NOTIFICATIONS.split("function retention(")[1].split(
            "private function retentionCopy")[0]
        self.assertIn("($prefs['push']??false)!==true", retention)
        self.assertIn("retention_opt_out", retention)
        # Retention is not marketing: never gated on promotional consent.
        self.assertNotIn("promotional_push", retention)
        # Re-checked at dispatch, not only at enqueue.
        decision = NOTIFICATIONS.split("function decision(")[1].split(
            "private function payloadData")[0]
        self.assertIn("retention_opt_out", decision)
        self.assertIn("retention_already_completed", decision)
        self.assertIn("retention_stale", decision)

    def test_idempotent_enqueue_and_timezone_parking(self):
        self.assertIn("retentionCampaignId", NOTIFICATIONS)
        self.assertIn("insertOrIgnore", NOTIFICATIONS)
        self.assertIn("'waiting_timezone'", NOTIFICATIONS)
        self.assertIn("isValidZone", LOCAL_SCHEDULE)
        # Jittered local mornings/evenings, no same-minute burst.
        self.assertIn("retentionJitter", NOTIFICATIONS)
        self.assertIn("wallTimeOn($dueDay,'09:00'", NOTIFICATIONS)
        self.assertIn("wallTimeOn($today,'19:00'", NOTIFICATIONS)

    def test_deep_link_payload_keys(self):
        payload = NOTIFICATIONS.split("function payloadData(")[1].split(
            "function dispatchDue")[0]
        for key in ("logical_id", "screen", "kind", "retention_logical_id",
                    "date_utc", "streak_days", "scene_id", "building_id",
                    "world_id"):
            self.assertIn(key, payload)
            self.assertIn(key, PUSH_SERVICE)
        # Client falls back to inbox, never an arbitrary route.
        self.assertIn("PushDeepLink(screen:'inbox')", PUSH_SERVICE)

    def test_fcm_known_gaps_still_visible(self):
        # Read-only in this wave; these assertions document (not fix) the
        # gaps reported to the owner: TTL only for test/arena, no
        # collapse key, APNs priority 10 for every message.
        self.assertIn("if($test)$android['ttl']", FCM)
        self.assertNotIn("collapse_key", FCM)
        self.assertIn("'apns-priority'=>'10'", FCM)


if __name__ == "__main__":
    unittest.main()
