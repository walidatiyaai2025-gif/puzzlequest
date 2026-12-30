"""Static contract for the unified player streak (Programmer 4).

Pins the cross-component field names and invariants shared by the
Laravel service, its migration, the Dart display policy and the
backend feature test, so a rename on one side fails here even when
PHP/Flutter toolchains are unavailable. Run: python3 -m pytest
tools/contracts/test_pq_streak_contract.py  (or plain python3).
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
SERVICE = ROOT / "PuzzleQuest_Code/backend/app/Services/PlayerStreak.php"
MIGRATION = (ROOT / "PuzzleQuest_Code/backend/database/migrations"
             / "2026_12_29_000010_create_player_streaks.php")
BACKEND_TEST = ROOT / "PuzzleQuest_Code/backend/tests/Feature/PlayerStreakTest.php"
POLICY = ROOT / "PuzzleQuest_Code/Game/lib/core/streak_policy.dart"
POLICY_TEST = ROOT / "PuzzleQuest_Code/Game/test/streak_policy_test.dart"

# Payload fields the Dart policy reads; the PHP payload must emit all.
PAYLOAD_FIELDS = [
    "enabled", "timezone", "timezone_confirmed", "local_date",
    "server_now_utc", "next_reset_at", "current_streak", "longest_streak",
    "last_active_date", "today_state", "at_risk", "freeze_balance",
    "freeze_cap", "freeze_available", "freeze_for_date",
    "next_milestone_days", "days_to_next_milestone", "calendar",
]
CALENDAR_DAY_FIELDS = ["date", "weekday", "state", "is_today"]
DAY_STATES = ["active", "frozen", "missed", "today_pending", "future", "empty"]


def read(path):
    assert path.is_file(), f"missing {path.relative_to(ROOT)}"
    return path.read_text(encoding="utf-8")


def test_files_exist_and_braces_balance():
    for path in (SERVICE, MIGRATION, BACKEND_TEST, POLICY, POLICY_TEST):
        text = read(path)
        assert text.count("{") == text.count("}"), path
        assert text.count("(") == text.count(")"), path


def test_migration_tables_and_uniques():
    text = read(MIGRATION)
    for table in ("player_streaks", "player_streak_days",
                  "player_streak_operations"):
        assert f"Schema::create('{table}'" in text
        assert f"Schema::dropIfExists('{table}')" in text
    # Idempotency anchors: one covered day, one operation, per player.
    assert "$t->unique(['user_id', 'local_date'])" in text
    assert "$t->unique(['user_id', 'operation_id'])" in text
    assert "cascadeOnDelete" in text


def test_service_is_server_authoritative():
    text = read(SERVICE)
    for method in ("state", "recordActivity", "applyFreeze", "grantFreezes",
                   "setTimezone", "calendar", "mergeGuest"):
        assert f"function {method}(" in text, method
    # Day boundary from stored timezone + server clock only.
    assert "localDateFor(now('UTC')" in text
    assert "DateTimeZone::listIdentifiers()" in text
    assert "TIMEZONE_CHANGE_COOLDOWN_DAYS = 30" in text
    assert "FREEZE_CAP = 3" in text and "FREEZE_EVERY_DAYS = 7" in text
    # No client-supplied date/streak/balance parameters anywhere.
    assert not re.search(r"function \w+\([^)]*\$date\b", text)
    assert "request(" not in text
    # Freeze error contract.
    for code in ("streak_freeze_not_needed", "streak_freeze_not_eligible",
                 "streak_freeze_unavailable", "streak_operation_conflict",
                 "streak_timezone_invalid", "streak_timezone_change_too_soon",
                 "streak_calendar_month_invalid",
                 "streak_calendar_month_out_of_range"):
        assert code in text, code
    # Writes are transactional with row locks.
    assert text.count("DB::transaction(") >= 6
    assert "lockForUpdate()" in text


def test_payload_fields_match_dart_policy():
    service, policy = read(SERVICE), read(POLICY)
    for field in PAYLOAD_FIELDS:
        assert f"'{field}' =>" in service, f"service missing {field}"
        assert f"state['{field}']" in policy, f"policy missing {field}"
    for field in CALENDAR_DAY_FIELDS:
        assert f"'{field}' =>" in service, f"calendar day missing {field}"
        assert f"raw['{field}']" in policy, f"policy day missing {field}"
    for state in DAY_STATES:
        assert f"'{state}'" in service, f"service day state {state}"


def test_dart_policy_never_computes_today_or_grants():
    policy = read(POLICY)
    assert "DateTime.now" not in policy
    assert "freeze_available" in policy  # server flag verbatim
    assert "class StreakView" in policy and "class StreakDay" in policy


def test_backend_test_covers_contract():
    text = read(BACKEND_TEST)
    for name in ("test_local_day_uses_stored_timezone_not_utc_or_client",
                 "test_timezone_set_validated_and_rate_limited",
                 "test_freeze_bridges_one_missed_day_exactly_once",
                 "test_freeze_after_todays_activity_restores_run",
                 "test_calendar_payload_states",
                 "test_guest_merge_unions_days_and_is_idempotent"):
        assert name in text, name


def test_no_routes_touched_by_this_feature():
    routes = read(ROOT / "PuzzleQuest_Code/backend/routes/api.php")
    assert "PlayerStreak" not in routes  # wiring is a separate, reported step


if __name__ == "__main__":
    failures = 0
    for name, fn in sorted(globals().items()):
        if name.startswith("test_") and callable(fn):
            try:
                fn(); print(f"PASS {name}")
            except AssertionError as exc:
                failures += 1; print(f"FAIL {name}: {exc}")
    sys.exit(1 if failures else 0)
