# PuzzleQuest Phase 0 — Tracked-File Security Audit

- Date: 2026-12-29
- Branch: `feature/puzzlequest-daily-retention`
- Audited HEAD: `7d03cb3736fa36727a7d7e8a1e22514db2284411`
- Tracked files audited: 4901
- Findings: 160 (142 delete-from-tracking, 18 owner-review)
- Tool: `tools/security/tracked_file_audit.py` (tests: `tools/security/test_tracked_file_audit.py`, 10/10 passing)

## Method and limits

Filename-only audit of `git ls-files` output. **No tracked file contents
were opened, and no secret or PII values are printed in this report or by
the tool.** Classifications are therefore filename-risk judgments, not
proof of what any file contains. Per `AGENTS.md` invariant 9 the repo is
currently public and real `.env`, keys, MariaDB data dirs, DB dumps, user
uploads and tokens must never be committed — anything below should be
treated as already exposed until the owner decides otherwise.

Regenerate at any time:

```bash
python3 tools/security/tracked_file_audit.py            # human-readable
python3 tools/security/tracked_file_audit.py --json     # machine-readable
python3 tools/security/tracked_file_audit.py --fail-on medium   # CI gate
python3 -m unittest tools.security.test_tracked_file_audit
```

## Headline findings

1. **CRITICAL — a full MariaDB runtime data directory is tracked:**
   `PuzzleQuest_Code/.tools/mysql-test/` (102 files, ~123.1 MiB), including
   InnoDB system tablespace/redo logs (`ibdata1`, `ib_logfile0/1`,
   `ibtmp1`), Aria logs, the `mysql` system schema (`user.frm`,
   `global_priv.*`, `columns_priv.*`, `db.*`, … — system tables that
   normally hold account/privilege data and password hashes), plus test
   schemas `pq_backend_tests`, `pq_install_tests`, `test`,
   `performance_schema`, a server error log (`GCC.err`), a PID file and
   `my.ini`. Contents were not inspected; exposure of any credentials or
   test PII inside cannot be ruled out from filenames alone.
2. **HIGH — Firebase client configs tracked despite existing ignore
   rules:** `google-services.json` and `GoogleService-Info.plist` match
   root `.gitignore` lines 17–18, but ignore rules never untrack files
   that are already committed. These normally contain project API
   identifiers; restrict the associated API keys in Google Cloud/Firebase
   regardless of the deletion decision.
3. **HIGH — machine-local config tracked:**
   `PuzzleQuest_Code/Game/android/local.properties` (per-machine SDK
   paths) and `PuzzleQuest_Code/.tools/database-test.json` (local
   test-database config; may hold local DB credentials — not inspected).
4. **MEDIUM — 36 generated `desktop.ini` files** tracked under
   `PuzzleQuest_Code/Game/` (Windows Explorer artifacts, no source value).
5. **Clean checks (filename level):** zero tracked `.env*` files (not even
   examples), zero private-key/signing filenames (`.pem/.key/.p8/.p12/
   .pfx/.jks/.keystore/.mobileprovision`, `id_rsa*`, `id_ed25519*`), zero
   SQL/SQLite/DB dump or backup files outside the MySQL data directory,
   and zero user/player export-style filenames. Secret-token filename
   matches were all legitimate source/design names (`design_tokens…`,
   `StudioToken.php`, `22_Forgot_Password/…`, `23_Reset_Password/…`) and
   are deliberately not flagged; the test suite locks that in.

## Exact deletion list (delete from tracking — NOT yet deleted)

142 paths. Nothing was deleted by this audit; removal needs the
owner's go-ahead because it rewrites what future clones receive and, for
real exposure remediation, history too (see Remediation).


### A. Runtime MariaDB/MySQL data directory — CRITICAL (102 paths, 129,117,536 bytes ≈ 123.1 MiB on disk)

```text
PuzzleQuest_Code/.tools/mysql-test/GCC.err
PuzzleQuest_Code/.tools/mysql-test/GCC.pid
PuzzleQuest_Code/.tools/mysql-test/aria_log.00000001
PuzzleQuest_Code/.tools/mysql-test/aria_log_control
PuzzleQuest_Code/.tools/mysql-test/ib_buffer_pool
PuzzleQuest_Code/.tools/mysql-test/ib_logfile0
PuzzleQuest_Code/.tools/mysql-test/ib_logfile1
PuzzleQuest_Code/.tools/mysql-test/ibdata1
PuzzleQuest_Code/.tools/mysql-test/ibtmp1
PuzzleQuest_Code/.tools/mysql-test/multi-master.info
PuzzleQuest_Code/.tools/mysql-test/my.ini
PuzzleQuest_Code/.tools/mysql-test/mysql/column_stats.MAD
PuzzleQuest_Code/.tools/mysql-test/mysql/column_stats.MAI
PuzzleQuest_Code/.tools/mysql-test/mysql/column_stats.frm
PuzzleQuest_Code/.tools/mysql-test/mysql/columns_priv.MAD
PuzzleQuest_Code/.tools/mysql-test/mysql/columns_priv.MAI
PuzzleQuest_Code/.tools/mysql-test/mysql/columns_priv.frm
PuzzleQuest_Code/.tools/mysql-test/mysql/db.MAD
PuzzleQuest_Code/.tools/mysql-test/mysql/db.MAI
PuzzleQuest_Code/.tools/mysql-test/mysql/db.frm
PuzzleQuest_Code/.tools/mysql-test/mysql/event.MAD
PuzzleQuest_Code/.tools/mysql-test/mysql/event.MAI
PuzzleQuest_Code/.tools/mysql-test/mysql/event.frm
PuzzleQuest_Code/.tools/mysql-test/mysql/func.MAD
PuzzleQuest_Code/.tools/mysql-test/mysql/func.MAI
PuzzleQuest_Code/.tools/mysql-test/mysql/func.frm
PuzzleQuest_Code/.tools/mysql-test/mysql/general_log.CSM
PuzzleQuest_Code/.tools/mysql-test/mysql/general_log.CSV
PuzzleQuest_Code/.tools/mysql-test/mysql/general_log.frm
PuzzleQuest_Code/.tools/mysql-test/mysql/global_priv.MAD
PuzzleQuest_Code/.tools/mysql-test/mysql/global_priv.MAI
PuzzleQuest_Code/.tools/mysql-test/mysql/global_priv.frm
PuzzleQuest_Code/.tools/mysql-test/mysql/gtid_slave_pos.frm
PuzzleQuest_Code/.tools/mysql-test/mysql/gtid_slave_pos.ibd
PuzzleQuest_Code/.tools/mysql-test/mysql/help_category.MAD
PuzzleQuest_Code/.tools/mysql-test/mysql/help_category.MAI
PuzzleQuest_Code/.tools/mysql-test/mysql/help_category.frm
PuzzleQuest_Code/.tools/mysql-test/mysql/help_keyword.MAD
PuzzleQuest_Code/.tools/mysql-test/mysql/help_keyword.MAI
PuzzleQuest_Code/.tools/mysql-test/mysql/help_keyword.frm
PuzzleQuest_Code/.tools/mysql-test/mysql/help_relation.MAD
PuzzleQuest_Code/.tools/mysql-test/mysql/help_relation.MAI
PuzzleQuest_Code/.tools/mysql-test/mysql/help_relation.frm
PuzzleQuest_Code/.tools/mysql-test/mysql/help_topic.MAD
PuzzleQuest_Code/.tools/mysql-test/mysql/help_topic.MAI
PuzzleQuest_Code/.tools/mysql-test/mysql/help_topic.frm
PuzzleQuest_Code/.tools/mysql-test/mysql/index_stats.MAD
PuzzleQuest_Code/.tools/mysql-test/mysql/index_stats.MAI
PuzzleQuest_Code/.tools/mysql-test/mysql/index_stats.frm
PuzzleQuest_Code/.tools/mysql-test/mysql/innodb_index_stats.frm
PuzzleQuest_Code/.tools/mysql-test/mysql/innodb_index_stats.ibd
PuzzleQuest_Code/.tools/mysql-test/mysql/innodb_table_stats.frm
PuzzleQuest_Code/.tools/mysql-test/mysql/innodb_table_stats.ibd
PuzzleQuest_Code/.tools/mysql-test/mysql/plugin.MAD
PuzzleQuest_Code/.tools/mysql-test/mysql/plugin.MAI
PuzzleQuest_Code/.tools/mysql-test/mysql/plugin.frm
PuzzleQuest_Code/.tools/mysql-test/mysql/proc.MAD
PuzzleQuest_Code/.tools/mysql-test/mysql/proc.MAI
PuzzleQuest_Code/.tools/mysql-test/mysql/proc.frm
PuzzleQuest_Code/.tools/mysql-test/mysql/procs_priv.MAD
PuzzleQuest_Code/.tools/mysql-test/mysql/procs_priv.MAI
PuzzleQuest_Code/.tools/mysql-test/mysql/procs_priv.frm
PuzzleQuest_Code/.tools/mysql-test/mysql/proxies_priv.MAD
PuzzleQuest_Code/.tools/mysql-test/mysql/proxies_priv.MAI
PuzzleQuest_Code/.tools/mysql-test/mysql/proxies_priv.frm
PuzzleQuest_Code/.tools/mysql-test/mysql/roles_mapping.MAD
PuzzleQuest_Code/.tools/mysql-test/mysql/roles_mapping.MAI
PuzzleQuest_Code/.tools/mysql-test/mysql/roles_mapping.frm
PuzzleQuest_Code/.tools/mysql-test/mysql/servers.MAD
PuzzleQuest_Code/.tools/mysql-test/mysql/servers.MAI
PuzzleQuest_Code/.tools/mysql-test/mysql/servers.frm
PuzzleQuest_Code/.tools/mysql-test/mysql/slow_log.CSM
PuzzleQuest_Code/.tools/mysql-test/mysql/slow_log.CSV
PuzzleQuest_Code/.tools/mysql-test/mysql/slow_log.frm
PuzzleQuest_Code/.tools/mysql-test/mysql/table_stats.MAD
PuzzleQuest_Code/.tools/mysql-test/mysql/table_stats.MAI
PuzzleQuest_Code/.tools/mysql-test/mysql/table_stats.frm
PuzzleQuest_Code/.tools/mysql-test/mysql/tables_priv.MAD
PuzzleQuest_Code/.tools/mysql-test/mysql/tables_priv.MAI
PuzzleQuest_Code/.tools/mysql-test/mysql/tables_priv.frm
PuzzleQuest_Code/.tools/mysql-test/mysql/time_zone.MAD
PuzzleQuest_Code/.tools/mysql-test/mysql/time_zone.MAI
PuzzleQuest_Code/.tools/mysql-test/mysql/time_zone.frm
PuzzleQuest_Code/.tools/mysql-test/mysql/time_zone_leap_second.MAD
PuzzleQuest_Code/.tools/mysql-test/mysql/time_zone_leap_second.MAI
PuzzleQuest_Code/.tools/mysql-test/mysql/time_zone_leap_second.frm
PuzzleQuest_Code/.tools/mysql-test/mysql/time_zone_name.MAD
PuzzleQuest_Code/.tools/mysql-test/mysql/time_zone_name.MAI
PuzzleQuest_Code/.tools/mysql-test/mysql/time_zone_name.frm
PuzzleQuest_Code/.tools/mysql-test/mysql/time_zone_transition.MAD
PuzzleQuest_Code/.tools/mysql-test/mysql/time_zone_transition.MAI
PuzzleQuest_Code/.tools/mysql-test/mysql/time_zone_transition.frm
PuzzleQuest_Code/.tools/mysql-test/mysql/time_zone_transition_type.MAD
PuzzleQuest_Code/.tools/mysql-test/mysql/time_zone_transition_type.MAI
PuzzleQuest_Code/.tools/mysql-test/mysql/time_zone_transition_type.frm
PuzzleQuest_Code/.tools/mysql-test/mysql/transaction_registry.frm
PuzzleQuest_Code/.tools/mysql-test/mysql/transaction_registry.ibd
PuzzleQuest_Code/.tools/mysql-test/mysql/user.frm
PuzzleQuest_Code/.tools/mysql-test/performance_schema/db.opt
PuzzleQuest_Code/.tools/mysql-test/pq_backend_tests/db.opt
PuzzleQuest_Code/.tools/mysql-test/pq_install_tests/db.opt
PuzzleQuest_Code/.tools/mysql-test/test/db.opt
```

### B. Secret-bearing filenames — HIGH (2 paths)

```text
PuzzleQuest_Code/Game/android/app/google-services.json
PuzzleQuest_Code/Game/ios/Runner/GoogleService-Info.plist
```

### C. Machine-local config — HIGH (2 paths)

```text
PuzzleQuest_Code/.tools/database-test.json
PuzzleQuest_Code/Game/android/local.properties
```

### D. Generated OS artifacts — MEDIUM (36 paths)

```text
PuzzleQuest_Code/Game/assets/branding/desktop.ini
PuzzleQuest_Code/Game/assets/config/desktop.ini
PuzzleQuest_Code/Game/assets/design/art/backgrounds/desktop.ini
PuzzleQuest_Code/Game/assets/design/art/buildings/desktop.ini
PuzzleQuest_Code/Game/assets/design/art/buildings/stages/desktop.ini
PuzzleQuest_Code/Game/assets/design/art/characters/avatars/desktop.ini
PuzzleQuest_Code/Game/assets/design/art/characters/desktop.ini
PuzzleQuest_Code/Game/assets/design/art/desktop.ini
PuzzleQuest_Code/Game/assets/design/art/rewards/desktop.ini
PuzzleQuest_Code/Game/assets/design/art/worlds/desktop.ini
PuzzleQuest_Code/Game/assets/design/desktop.ini
PuzzleQuest_Code/Game/assets/design/ui/desktop.ini
PuzzleQuest_Code/Game/assets/design/ui/icons/desktop.ini
PuzzleQuest_Code/Game/assets/design/ui/progress/desktop.ini
PuzzleQuest_Code/Game/assets/design/ui/tutorial/desktop.ini
PuzzleQuest_Code/Game/assets/desktop.ini
PuzzleQuest_Code/Game/assets/fonts/desktop.ini
PuzzleQuest_Code/Game/assets/images/desktop.ini
PuzzleQuest_Code/Game/assets/puzzles/desktop.ini
PuzzleQuest_Code/Game/assets/puzzles/level_001/16_pieces/desktop.ini
PuzzleQuest_Code/Game/assets/puzzles/level_001/desktop.ini
PuzzleQuest_Code/Game/assets/puzzles/level_002_windmill_spring/16_pieces/desktop.ini
PuzzleQuest_Code/Game/assets/puzzles/level_002_windmill_spring/desktop.ini
PuzzleQuest_Code/Game/assets/puzzles/level_003_snow_castle/36_pieces/desktop.ini
PuzzleQuest_Code/Game/assets/puzzles/level_003_snow_castle/desktop.ini
PuzzleQuest_Code/Game/assets/puzzles/level_004_sky_balloon/64_pieces/desktop.ini
PuzzleQuest_Code/Game/assets/puzzles/level_004_sky_balloon/desktop.ini
PuzzleQuest_Code/Game/assets/puzzles/level_005_autumn_tree/100_pieces/desktop.ini
PuzzleQuest_Code/Game/assets/puzzles/level_005_autumn_tree/desktop.ini
PuzzleQuest_Code/Game/assets/ui/buttons/desktop.ini
PuzzleQuest_Code/Game/assets/ui/desktop.ini
PuzzleQuest_Code/Game/lib/core/desktop.ini
PuzzleQuest_Code/Game/lib/desktop.ini
PuzzleQuest_Code/Game/lib/game/desktop.ini
PuzzleQuest_Code/Game/lib/screens/desktop.ini
PuzzleQuest_Code/Game/lib/widgets/desktop.ini
```

## Owner-review list (possibly intentional — do not auto-delete)

18 paths: Git LFS release APKs and their `.idsig` signatures,
Studio example/export ZIP fixtures, the cPanel setup ZIP, `backend/app.rar`,
the downloaded `composer.phar` (3,820,169 bytes; reproducible upstream but
CI may depend on the tracked copy), and `.tools/database-setup.php`
(confirm it holds no hard-coded local credentials before keeping it).
Archive/APK paths are ~130-byte Git LFS pointers in the working tree
(`.gitattributes` routes `*.zip/*.rar/*.apk` through LFS), so their risk is
repo hygiene/provenance, not embedded secrets visible by filename.

```text

PuzzleQuest_Code/.tools/composer.phar
PuzzleQuest_Code/.tools/database-setup.php
PuzzleQuest_Code/PuzzleQuest_Studio/examples/PuzzleQuest-Laravel-level_006_green_valley-76f26f79.zip
PuzzleQuest_Code/PuzzleQuest_Studio/examples/PuzzleQuest-green-valley-1-6-7e84d884.zip
PuzzleQuest_Code/PuzzleQuest_Studio/examples/PuzzleQuest-green-valley-1-6-e9c5d371.zip
PuzzleQuest_Code/PuzzleQuest_Studio/examples/PuzzleQuest_Green_Valley_Level_6_100_Pieces_v1.0.4.zip
PuzzleQuest_Code/PuzzleQuest_Studio/examples/PuzzleQuest_Green_Valley_Level_6_100_Pieces_v1.0.5.zip
PuzzleQuest_Code/PuzzleQuest_Studio/examples/PuzzleQuest_Green_Valley_Level_6_100_Pieces_v1.0.6.zip
PuzzleQuest_Code/PuzzleQuest_Studio/examples/PuzzleQuest_Green_Valley_Level_6_100_Pieces_v1.0.7.zip
PuzzleQuest_Code/PuzzleQuest_Studio/examples/PuzzleQuest_Green_Valley_Level_6_100_Pieces_v1.0.8.zip
PuzzleQuest_Code/backend/app.rar
PuzzleQuest_Design_FINAL/Levels/Export/PuzzleQuest-Laravel-level_006_green_valley-6cb6811d-worldfix-f7a60e73.zip
PuzzleQuest_Design_FINAL/Levels/Export/PuzzleQuest-Laravel-level_006_green_valley-6cb6811d.zip
Releases/PuzzleQuest-1.2.0-build6-test-release.apk
Releases/PuzzleQuest-1.2.0-build6-test-release.apk.idsig
Releases/PuzzleQuest-1.2.0-build7-test-release.apk
Releases/PuzzleQuest-1.2.0-build7-test-release.apk.idsig
cPanel_Setup/PuzzleQuest-Setup-v1.0.2-cPanel-Subdomain.zip

```

## Ignore-rule changes made by this audit

- Root `.gitignore`: added MariaDB/MySQL runtime patterns
  (`**/.tools/mysql-test/`, `ibdata*`, `ib_logfile*`, `aria_log*`,
  `*.frm/*.ibd/*.MAD/*.MAI/*.CSM`, `db.opt`, SQLite journal/WAL/SHM),
  `PuzzleQuest_Code/.tools/database-test.json`, and machine-local/OS
  patterns (`local.properties`, `key.properties`, `desktop.ini`,
  `.DS_Store`, `Thumbs.db`, `*.pyc/*.pyo/*.pid/*.log`).
- Created `PuzzleQuest_Code/.gitignore` mirroring the highest-risk
  patterns next to the code that generates them.
- Verified with `git check-ignore -v --no-index` that the MySQL data dir,
  `database-test.json`, `local.properties`, `desktop.ini` and
  `google-services.json` now match ignore rules. **This only stops new
  files being added; the 142 paths above stay tracked until removed.**

## Remediation sequence (owner decision required)

1. Approve removal, then `git rm -r --cached` (keep local copies) or
   `git rm -r` (delete) for the 142 paths above, in one scoped commit.
2. Treat anything inside `mysql-test/` and `database-test.json` as
   exposed: rotate any local/test DB passwords that were ever used with
   that data directory, and never reuse them in production. Restrict
   Firebase/Google API keys by app/bundle ID and API.
3. Decide on history purge (`git filter-repo` + coordinated force-push):
   deletion in a new commit does not remove the ~123 MiB data directory
   or configs from earlier commits/clones of a public repo. This is the
   only step that actually ends exposure, and it rewrites shared history,
   so it needs explicit owner scheduling.
4. Add the CI gate `python3 tools/security/tracked_file_audit.py
   --fail-on medium` after step 1 so runtime DB/generated/secret
   filenames cannot be re-tracked. (Review-level archives stay allowed.)
5. Re-run this audit and record the new counts here.

## Scope compliance

This audit touched only: root `.gitignore`, `PuzzleQuest_Code/.gitignore`
(new), `tools/security/tracked_file_audit.py`,
`tools/security/test_tracked_file_audit.py`, and this report. No files
were deleted, no file contents of flagged paths were read, and no other
programmer's shared-tree changes were modified.
