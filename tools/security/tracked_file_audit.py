#!/usr/bin/env python3
"""Filename-only audit of git-tracked files for PuzzleQuest Phase 0.

This tool NEVER opens tracked file contents, so it cannot print secret or
PII values. It classifies paths returned by ``git ls-files`` (or supplied
paths) into:

* ``delete_from_tracking`` -- runtime DB data, secret-bearing filenames,
  machine-local config, and generated junk that should not be tracked.
* ``review`` -- archives / release binaries / downloaded tools that may be
  intentional (e.g. Git LFS release artifacts or Studio example fixtures)
  and need an owner decision rather than automatic removal.

Usage:
    python3 tools/security/tracked_file_audit.py [--root DIR] [--json]
    python3 tools/security/tracked_file_audit.py --fail-on high

Exit code is 0 unless ``--fail-on`` is given and a finding at or above that
severity exists (then 1), or git cannot be run (then 2).
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
from dataclasses import asdict, dataclass
from pathlib import Path

SEVERITY_ORDER = {"low": 0, "medium": 1, "high": 2, "critical": 3}

# Templates that are safe to track despite a secret-looking name.
ALLOWLISTED_BASENAMES = {".env.example", ".env.testing.example"}

_MARIADB_BASENAME = re.compile(
    r"^(ibdata\d*|ib_logfile\d+|ibtmp\d*|aria_log(\.\d+|_control)?|"
    r"ib_buffer_pool|multi-master\.info|db\.opt)$",
    re.IGNORECASE,
)
_MARIADB_EXTS = {".frm", ".ibd", ".mad", ".mai", ".csm", ".myi", ".myd"}
_KEY_EXTS = {".pem", ".key", ".p8", ".p12", ".pfx", ".jks", ".keystore",
             ".mobileprovision"}
_DB_DUMP_EXTS = {".sql", ".sqlite", ".sqlite3", ".db", ".pqb", ".bak",
                 ".dump"}
_GENERATED_BASENAMES = {"desktop.ini", ".ds_store", "thumbs.db"}
_GENERATED_DIRS = {"__pycache__", ".dart_tool", ".gradle", ".venv", "venv",
                   "node_modules", "vendor", ".pytest_cache", ".idea",
                   ".next", ".turbo", "build", "dist", "htmlcov"}
_GENERATED_EXTS = {".pyc", ".pyo", ".pid"}
_LOCAL_CONFIG_BASENAMES = {"local.properties", "key.properties"}
_FIREBASE_BASENAMES = {"google-services.json", "googleservice-info.plist"}
_SECRET_TOKEN = re.compile(
    r"(^|[._-])(secret|secrets|credential|credentials|private[_-]?key|"
    r"passwd)([._-]|$)",
    re.IGNORECASE,
)
_PII_EXPORT = re.compile(
    r"(users?|players?|accounts?|emails?|phones?)[._-]"
    r"(export|dump|backup|list)",
    re.IGNORECASE,
)
_REVIEW_EXTS = {".apk", ".aab", ".ipa", ".zip", ".rar", ".7z", ".idsig"}


@dataclass(frozen=True)
class Finding:
    path: str
    category: str
    severity: str
    action: str  # "delete_from_tracking" or "review"
    reason: str


def classify_path(path: str) -> Finding | None:
    """Classify one tracked path by name only. Returns None if clean."""
    norm = path.replace("\\", "/").strip("/")
    parts = norm.split("/")
    base = parts[-1]
    lower = base.lower()
    ext = Path(lower).suffix
    # Compound suffixes such as .sql.gz
    if lower.endswith(".sql.gz"):
        ext = ".sql"

    if lower in ALLOWLISTED_BASENAMES:
        return None

    # 1. Runtime database data directories / MariaDB-MySQL data files.
    if "mysql-test" in parts or _MARIADB_BASENAME.match(base) \
            or ext in _MARIADB_EXTS:
        return Finding(norm, "runtime_database", "critical",
                       "delete_from_tracking",
                       "MariaDB/MySQL runtime data directory or data file; "
                       "system tables may hold credential hashes and test "
                       "databases may hold PII (contents not inspected)")

    # 2. Secret-bearing filenames.
    if lower == ".env" or lower.startswith(".env."):
        return Finding(norm, "secret_filename", "critical",
                       "delete_from_tracking",
                       "environment file; only .env.example templates may "
                       "be tracked")
    if ext in _KEY_EXTS or lower.startswith(("id_rsa", "id_ed25519")):
        return Finding(norm, "secret_filename", "critical",
                       "delete_from_tracking",
                       "private key / signing material filename")
    if lower in _FIREBASE_BASENAMES:
        return Finding(norm, "secret_filename", "high",
                       "delete_from_tracking",
                       "Firebase client config already covered by root "
                       ".gitignore but still tracked; contains project "
                       "API identifiers (contents not inspected)")
    if _SECRET_TOKEN.search(base):
        return Finding(norm, "secret_filename", "high",
                       "delete_from_tracking",
                       "filename contains a secret/credential token")

    # 3. Database dumps / backups and PII exports.
    if ext in _DB_DUMP_EXTS:
        return Finding(norm, "database_dump", "high",
                       "delete_from_tracking",
                       "database dump/backup filename")
    if _PII_EXPORT.search(base):
        return Finding(norm, "pii_filename", "high",
                       "delete_from_tracking",
                       "filename suggests an export of user/player data")

    # 4. Machine-local configuration.
    if lower in _LOCAL_CONFIG_BASENAMES:
        return Finding(norm, "local_config", "high",
                       "delete_from_tracking",
                       "machine-local config (SDK paths / signing "
                       "properties); regenerated per developer machine")
    if norm.endswith(".tools/database-test.json"):
        return Finding(norm, "local_config", "high",
                       "delete_from_tracking",
                       "local test-database config under .tools; may hold "
                       "local DB credentials (contents not inspected)")

    # 5. Generated artifacts.
    if lower in _GENERATED_BASENAMES or ext in _GENERATED_EXTS \
            or any(part in _GENERATED_DIRS for part in parts[:-1]):
        return Finding(norm, "generated_artifact", "medium",
                       "delete_from_tracking",
                       "OS/build/tool generated artifact")

    # 6. Review-only: possibly intentional binaries, archives, tools.
    if lower == "composer.phar":
        return Finding(norm, "downloaded_tool", "low", "review",
                       "downloaded Composer binary; reproducible from "
                       "upstream, but CI may depend on the tracked copy")
    if norm.startswith("PuzzleQuest_Code/.tools/") and ext == ".php":
        return Finding(norm, "local_tool_script", "low", "review",
                       "helper script under .tools; confirm it holds no "
                       "hard-coded local credentials before keeping")
    if ext in _REVIEW_EXTS:
        return Finding(norm, "archive_or_release_binary", "low", "review",
                       "archive/release binary; may be an intentional "
                       "Git LFS artifact or fixture")

    return None


def audit_paths(paths: list[str]) -> list[Finding]:
    """Audit paths, de-duplicated and sorted by severity then path."""
    findings: dict[str, Finding] = {}
    for path in paths:
        finding = classify_path(path)
        if finding is not None:
            findings[finding.path] = finding
    return sorted(
        findings.values(),
        key=lambda f: (-SEVERITY_ORDER[f.severity], f.path),
    )


def tracked_paths(root: Path) -> list[str]:
    out = subprocess.run(
        ["git", "-C", str(root), "ls-files"],
        check=True, capture_output=True, text=True,
    )
    return [line for line in out.stdout.splitlines() if line.strip()]


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", default=".",
                        help="repository root (default: current directory)")
    parser.add_argument("--json", action="store_true",
                        help="emit findings as JSON")
    parser.add_argument("--fail-on", choices=sorted(SEVERITY_ORDER),
                        help="exit 1 if any finding is at/above severity")
    args = parser.parse_args(argv)

    try:
        paths = tracked_paths(Path(args.root))
    except (OSError, subprocess.CalledProcessError) as exc:
        print(f"error: could not list tracked files: {exc}", file=sys.stderr)
        return 2

    findings = audit_paths(paths)
    if args.json:
        print(json.dumps(
            {"tracked_files": len(paths),
             "findings": [asdict(f) for f in findings]},
            indent=2, ensure_ascii=False))
    else:
        print(f"tracked files: {len(paths)}  findings: {len(findings)}")
        for f in findings:
            print(f"{f.severity.upper():8} {f.action:22} "
                  f"{f.category:26} {f.path}")

    if args.fail_on:
        threshold = SEVERITY_ORDER[args.fail_on]
        if any(SEVERITY_ORDER[f.severity] >= threshold for f in findings):
            return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
