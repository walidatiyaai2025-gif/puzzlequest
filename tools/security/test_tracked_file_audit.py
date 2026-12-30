#!/usr/bin/env python3
"""Tests for tracked_file_audit (filename-only classification).

Run: python3 -m unittest tools.security.test_tracked_file_audit
 or: python3 tools/security/test_tracked_file_audit.py
"""

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from tracked_file_audit import audit_paths, classify_path  # noqa: E402


class RuntimeDatabaseTest(unittest.TestCase):
    def test_mysql_test_datadir_is_critical_delete(self):
        for path in [
            "PuzzleQuest_Code/.tools/mysql-test/ibdata1",
            "PuzzleQuest_Code/.tools/mysql-test/ib_logfile0",
            "PuzzleQuest_Code/.tools/mysql-test/mysql/user.frm",
            "PuzzleQuest_Code/.tools/mysql-test/mysql/global_priv.MAD",
            "PuzzleQuest_Code/.tools/mysql-test/GCC.pid",
            "PuzzleQuest_Code/.tools/mysql-test/pq_backend_tests/db.opt",
        ]:
            f = classify_path(path)
            self.assertIsNotNone(f, path)
            self.assertEqual(f.category, "runtime_database", path)
            self.assertEqual(f.severity, "critical", path)
            self.assertEqual(f.action, "delete_from_tracking", path)

    def test_mariadb_files_outside_mysql_test(self):
        f = classify_path("somewhere/data/aria_log.00000001")
        self.assertEqual(f.category, "runtime_database")


class SecretFilenameTest(unittest.TestCase):
    def test_env_and_keys(self):
        for path in ["PuzzleQuest_Code/backend/.env",
                     "PuzzleQuest_Code/backend/.env.production",
                     "keys/release.keystore",
                     "certs/AuthKey_ABC.p8",
                     "home/id_rsa"]:
            f = classify_path(path)
            self.assertIsNotNone(f, path)
            self.assertEqual(f.action, "delete_from_tracking", path)

    def test_env_examples_allowed(self):
        self.assertIsNone(classify_path("backend/.env.example"))
        self.assertIsNone(classify_path("backend/.env.testing.example"))

    def test_firebase_configs_flagged(self):
        for path in ["PuzzleQuest_Code/Game/android/app/google-services.json",
                     "PuzzleQuest_Code/Game/ios/Runner/GoogleService-Info.plist"]:
            f = classify_path(path)
            self.assertEqual(f.category, "secret_filename", path)
            self.assertEqual(f.severity, "high", path)

    def test_secret_token_but_no_design_false_positives(self):
        self.assertIsNotNone(classify_path("config/app_secret.json"))
        self.assertIsNotNone(classify_path("config/credentials.json"))
        # Legitimate source/design names must stay clean.
        for path in [
            "PuzzleQuest_Code/Game/assets/config/design_tokens.approved.v1.json",
            "PuzzleQuest_Code/backend/app/Http/Middleware/StudioToken.php",
            "PuzzleQuest_Design_FINAL/01_SCREENS/22_Forgot_Password/DESIGN.json",
            "PuzzleQuest_Design_FINAL/02_DESIGN/DESIGN_TOKENS.json",
            "PuzzleQuest_Code/backend/app/Models/User.php",
            "PuzzleQuest_Code/Game/lib/screens/player_wallet_screen.dart",
        ]:
            self.assertIsNone(classify_path(path), path)


class GeneratedAndLocalTest(unittest.TestCase):
    def test_local_config_and_desktop_ini(self):
        f = classify_path("PuzzleQuest_Code/Game/android/local.properties")
        self.assertEqual(f.category, "local_config")
        f = classify_path("PuzzleQuest_Code/Game/assets/desktop.ini")
        self.assertEqual(f.category, "generated_artifact")
        f = classify_path("PuzzleQuest_Code/.tools/database-test.json")
        self.assertEqual(f.category, "local_config")

    def test_db_dump_and_pii_export(self):
        self.assertEqual(classify_path("backups/prod.sql.gz").category,
                         "database_dump")
        self.assertEqual(classify_path("exports/users_export.csv").category,
                         "pii_filename")


class ReviewOnlyTest(unittest.TestCase):
    def test_archives_and_tools_are_review_not_delete(self):
        for path in ["Releases/PuzzleQuest-1.2.0-build6-test-release.apk",
                     "PuzzleQuest_Code/backend/app.rar",
                     "PuzzleQuest_Code/.tools/composer.phar",
                     "PuzzleQuest_Code/.tools/database-setup.php"]:
            f = classify_path(path)
            self.assertIsNotNone(f, path)
            self.assertEqual(f.action, "review", path)


class AuditPathsTest(unittest.TestCase):
    def test_dedup_sort_and_clean_paths(self):
        findings = audit_paths([
            "README.md",
            "PuzzleQuest_Code/Game/assets/desktop.ini",
            "PuzzleQuest_Code/.tools/mysql-test/ibdata1",
            "PuzzleQuest_Code/.tools/mysql-test/ibdata1",
        ])
        self.assertEqual(len(findings), 2)
        self.assertEqual(findings[0].severity, "critical")
        self.assertEqual(findings[1].category, "generated_artifact")


if __name__ == "__main__":
    unittest.main()
