# PuzzleQuest content cadence (Studio)
- Maintain 30-day Daily Puzzle inventory ahead: image -> Studio ZIP (level.json/manifest.json root, master.png 960x960, {N}_pieces/piece_000.png, {N}_masks_svg/piece_000.svg reciprocal edges) -> Draft -> validate -> device QA -> approve -> publish immutable revision. Never rewrite published art; new art = new revision.
- Weekly: 1 seasonal event document (kind=event, starts_at/ends_at UTC), 1 collection/banner refresh, village scene review.
- Daily selection is server date-seeded over published catalog avoiding repeats; empty difficulty band must surface unavailable, never substitute silently.
- QA each pack at 16/36/64/100, RTL, offline cache, SHA-256 manifest.
