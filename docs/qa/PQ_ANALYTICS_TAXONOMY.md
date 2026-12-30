# PuzzleQuest Analytics Taxonomy — retention funnel

Status: **implemented in source only** (server allowlist + client queue +
summary math). Caller wiring for the new events, CI runs, and the admin
page rendering of the new funnel/retention keys are separate steps — see
"Wiring checklist" and "Not yet verified". Background: `docs/16_WAVE3_ANALYTICS_AR.md`.

## Audit: gaps found and closed

| Area | Before | Gap | Now |
|---|---|---|---|
| Retention D1/D7/D30 | per-day active players only | no cohort math; could not answer "do players come back?" | `GameplayAnalytics::retention()` exact-day cohorts, included in `summary()` |
| Session | — | no session count/length, no return-source | `session_start`, `session_end` |
| Daily puzzle | `daily_challenge_start/complete` | abandon invisible; no streak context | `daily_challenge_abandon`, `streak_days` on all three |
| Streak | — | streak kept/lost unmeasurable | `streak_extended`, `streak_broken` |
| Missions | `mission_claim` only | no denominator (completed-but-unclaimed invisible) | `mission_completed`, `mission_period` |
| Village | — | village engagement/upgrades unmeasurable | `village_visited`, `village_building_upgraded` |
| Hint | `hint_used` only | no denominator (offered vs taken), no source | `hint_offered`, `hint_source` |
| Payload shape | any allowlisted property on any event | mis-wired caller could pollute funnels; enums were free-form slugs | per-event property allowlist on server **and** client; closed enums; ≤8 properties/event |

Unchanged: opt-out, offline queue + UUID dedupe, 90-day default prune,
server-stamped player id, aggregate-only reporting, analytics never
influences rewards/wallet/unlocks.

## Events (19, closed allowlist)

Server `GameplayAnalytics::EVENTS` and client
`GameplayAnalytics.allowedEvents` must stay identical;
`tools/contracts/test_pq_analytics_contract.py` enforces parity of event
names, property names, per-event properties, and this document.

| Event | Fire when | Properties |
|---|---|---|
| `session_start` | app foreground session begins (cold start or resume after background) | `days_since_first_seen`, `session_source`, `streak_days` |
| `session_end` | app backgrounds / session closes | `duration_ms`, `days_since_first_seen` |
| `level_start` | entering a normal level screen (incl. resume) | `level_id`, `world_id`, `piece_count` |
| `level_complete` | server confirmed level completion | `level_id`, `world_id`, `piece_count`, `duration_ms`, `stars` |
| `level_abandon` | leaving a started, uncompleted level | `level_id`, `world_id`, `piece_count`, `duration_ms`, `progress_pct` |
| `hint_offered` | hint affordance shown in a level | `level_id`, `world_id`, `piece_count`, `hint_source` |
| `hint_used` | hint spent successfully | `level_id`, `world_id`, `piece_count`, `hint_source`, `progress_pct` |
| `ad_shown` | rewarded/interstitial ad actually displayed | `ad_kind`, `level_id`, `world_id` |
| `ad_claimed` | server confirmed ad reward (SSV) | `ad_kind`, `level_id`, `world_id` |
| `wheel_spin` | free wheel spin succeeded | — |
| `mission_completed` | mission goal reached (claimable) | `mission_type`, `mission_period` |
| `mission_claim` | mission reward claimed successfully | `mission_type`, `mission_period` |
| `daily_challenge_start` | entering today's daily puzzle | `level_id`, `world_id`, `piece_count`, `streak_days` |
| `daily_challenge_complete` | server confirmed daily completion | `level_id`, `world_id`, `piece_count`, `duration_ms`, `stars`, `streak_days` |
| `daily_challenge_abandon` | leaving daily puzzle uncompleted | `level_id`, `world_id`, `piece_count`, `duration_ms`, `progress_pct`, `streak_days` |
| `streak_extended` | daily streak incremented | `streak_days`, `previous_streak_days` |
| `streak_broken` | daily streak reset | `streak_days`, `previous_streak_days` |
| `village_visited` | village screen opened | `world_id`, `building_id` |
| `village_building_upgraded` | building upgrade completed | `world_id`, `building_id`, `building_level` |

## Properties (16, bounded scalars only)

| Property | Shape |
|---|---|
| `level_id`, `world_id`, `ad_kind`, `mission_type`, `building_id` | slug `^[a-zA-Z0-9][a-zA-Z0-9_-]{0,95}$` |
| `piece_count` | int 1–1000 |
| `duration_ms` | int 0–86400000 (24h) |
| `stars` | int 0–3 |
| `progress_pct` | int 0–100 |
| `streak_days`, `previous_streak_days` | int 0–3650 |
| `building_level` | int 0–100 |
| `days_since_first_seen` | int 0–3650 |
| `mission_period` | enum `daily` / `weekly` / `monthly` / `event` |
| `hint_source` | enum `balance` / `ad` / `coins` / `free` |
| `session_source` | enum `cold_start` / `resume` / `notification` / `deep_link` / `unknown` |

Rules:

- **No PII, ever**: no name, email, device id, advertising id, location,
  or free text. The only identity stored is the existing player account
  id, stamped server-side from the bearer token; the client sends none.
- A property outside the global allowlist → whole batch rejected 422
  (`analytics_property_unknown`); a known property on the wrong event →
  422 (`analytics_property_not_allowed`); bad shape/enum/range → 422
  (`analytics_property_invalid`). The client drops such properties on
  device instead of poisoning its queue.
- Max 8 properties per event, max batch and queue sizes unchanged
  (server batch cap from `config/analytics.php`, client queue 500).
- `world_id` uses underscores (`green_valley`), per repo invariant.

## Funnel definitions

`summary($days)` returns `totals`, per-day counts + distinct players,
`funnel`, `retention`, and top abandon levels. Rates are `null` (not 0)
when the denominator is 0.

- Level: `complete_rate_pct`, `abandon_rate_pct` over `level_start`
  (starts include resumes — entries, not unique attempts).
- Daily: `daily_complete_rate_pct`, `daily_abandon_rate_pct` over
  `daily_challenge_start`.
- Hint: `hint_conversion_pct` = `hint_used / hint_offered`.
- Missions: `mission_claim_rate_pct` =
  `mission_claim / mission_completed` (unclaimed rewards = 100 − rate).
- Village: `village_upgrade_rate_pct` =
  `village_building_upgraded / village_visited`.
- Session/streak/ad/wheel: raw counts (`session_start`, `session_end`,
  `streak_extended`, `streak_broken`, `ad_shown`, `ad_claimed`).

### Retention D1/D7/D30

`retention([1, 7, 30])` — **exact-day** cohort retention:

- Cohort day = UTC date of the player's first retained analytics event.
- Returned for offset N = any event exactly on cohort day + N (UTC).
- Only **mature** cohorts enter the denominator (cohort day + N ≤ today),
  so young cohorts never deflate the rate.
- Returns per offset: `cohort`, `returned`, `rate_pct`, `reliable`.

Known biases, read before quoting numbers:

1. First *event* is a proxy for first seen. Players who installed before
   analytics shipped, or who opted out then in, get a late cohort day —
   early D1/D7/D30 after rollout will be inflated/mixed. It stabilises
   once cohorts are mostly genuine new players; `days_since_first_seen`
   on `session_start` lets callers cross-check.
2. Pruning deletes raw events past `ANALYTICS_RETENTION_DAYS` (default
   90), shifting first-seen forward for old players. `reliable` is
   `false` when retention ≤ offset; keep retention ≥ 60 days for D30.
3. Opted-out players are invisible to both numerator and denominator.
4. Day boundaries are UTC, not player-local; a late-evening session can
   land in the next cohort day.

## Wiring checklist (callers — not in this change's owned files)

1. Emit `session_start` once per foreground session with
   `days_since_first_seen` (from first-launch date persisted on device),
   `session_source`, current `streak_days`; `session_end` on background
   with `duration_ms`. Do not emit on every screen change.
2. Daily puzzle exit uncompleted → `daily_challenge_abandon` with
   `progress_pct`; streak increment/reset (server-confirmed) →
   `streak_extended` / `streak_broken`.
3. Mission becomes claimable → `mission_completed`; keep existing
   `mission_claim`, add `mission_period` to both.
4. Village screen open → `village_visited`; upgrade success →
   `village_building_upgraded` with the new `building_level`.
5. Hint button shown → `hint_offered`; add `hint_source` to `hint_used`.
6. Admin analytics page: render `funnel` additions + `retention`
   (already in `summary()` payload; page not owned here).
7. Privacy labels: no new data categories (same account id + product
   interaction), so iOS `PrivacyInfo.xcprivacy` / store labels from
   docs/16 remain accurate — re-confirm at submission.

## Not yet verified

- PHP and Flutter/Dart tests extended
  (`GameplayAnalyticsTest`, `gameplay_analytics_test.dart`) but **not run**
  locally — no PHP/Flutter SDK in this environment. CI must run them.
- Python contract `tools/contracts/test_pq_analytics_contract.py` added;
  run with `python3 -m pytest tools/contracts/test_pq_analytics_contract.py`
  (or plain `python3` on the file) in CI.
- No device, staging, or production verification claimed.
