"""Static contract for zoom / ghost / zen-vs-timed gameplay modes.

Runs without a Flutter SDK (CI here has none for this checkout): it pins
the cross-file invariants the Dart unit tests in
``PuzzleQuest_Code/Game/test/gameplay_modes_policy_test.dart`` exercise
at runtime, so a careless edit cannot silently break them:

* zen never bypasses a server preview entitlement;
* timed limits stay in sync with ``PuzzleGameplayPolicy`` in models.dart;
* ghost opacity stays capped below opaque and timed starts at the
  historical 0.28 board underlay;
* zoom is bounded (fit floor, piece-count ceiling, pan clamp);
* reduced motion stills animation but keeps user-driven zoom;
* existing call sites keep working (all new params have defaults that
  reproduce the previous behaviour).

Run: python3 -m pytest tools/contracts/test_pq_modes_contract.py
 or: python3 tools/contracts/test_pq_modes_contract.py
"""

import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parents[2]
GAME = ROOT / "PuzzleQuest_Code" / "Game"

POLICY = (GAME / "lib/core/gameplay_modes_policy.dart").read_text()
GUIDES = (GAME / "lib/widgets/puzzle_board_guides.dart").read_text()
PREVIEW = (GAME / "lib/game/timed_preview.dart").read_text()
MODELS = (GAME / "lib/core/models.dart").read_text()
GAMEPLAY = (GAME / "lib/game/gameplay.dart").read_text()


def test_policy_is_pure_dart():
    # Presentation-only: no Flutter, no I/O, no server/reward surface.
    assert "package:flutter" not in POLICY
    for forbidden in ("http", "SharedPreferences", "api.post", "coins"):
        assert forbidden not in POLICY, forbidden


def test_piece_count_difficulty():
    assert "supportedPieceCounts = [16, 36, 64, 100]" in POLICY
    for name in ("relaxed", "classic", "challenge", "expert"):
        assert name in POLICY
    # Ties snap down to the gentler board.
    assert "(candidate - pieceCount).abs() < (best - pieceCount).abs()" in POLICY


def test_timed_limits_mirror_models_policy():
    models = re.search(
        r"durationSeconds\(int pieces\) => pieces<=16\?(\d+):pieces<=32\?(\d+):(\d+)",
        MODELS,
    )
    policy = re.search(
        r"timedLimitSeconds\(int pieceCount\) =>\s*"
        r"pieceCount <= 16 \? (\d+) : pieceCount <= 32 \? (\d+) : (\d+)",
        POLICY,
    )
    assert models and policy, "timed-limit expressions not found"
    assert models.groups() == policy.groups() == ("120", "150", "240")


def test_zen_vs_timed_profile():
    assert "timeLimitSeconds: zen ? null : timedLimitSeconds(pieces)" in POLICY
    assert "previewSeconds: zen ? null : 10" in POLICY
    assert "bool get failsOnTimeout => !isZen" in POLICY
    # Unknown persisted mode must fall back to the stricter timed mode.
    assert "name == GameplayMode.zen.name ? GameplayMode.zen : GameplayMode.timed" in POLICY


def test_zen_never_bypasses_server_entitlement():
    # Unmetered zen requires BOTH zen mode and no issued entitlement.
    assert (
        "bool get _zenLocal=>widget.mode==GameplayMode.zen"
        "&&widget.entitlementId.isEmpty" in PREVIEW
    )
    # The server lifecycle surface is untouched for entitled previews.
    for action in ("'action':'tick'", "'action':'pause'", "'action':'close'"):
        assert action in PREVIEW
    assert "previews/${widget.entitlementId}/lifecycle" in PREVIEW
    assert "attempts/${widget.attemptId}/preview/activate" in PREVIEW


def test_zoom_bounds():
    assert "static const double minScale = 1.0" in POLICY
    assert "static const double absoluteMaxScale = 4.0" in POLICY
    for ceiling in ("=> 2.0", "=> 2.5", "=> 3.0"):
        assert ceiling in POLICY
    # Non-finite scale resets to fit instead of poisoning the transform.
    assert "if (!scale.isFinite) return minScale" in POLICY
    # Pan clamp keeps the board covering the viewport.
    assert "pan.clamp(-overflow, 0)" in POLICY
    # Both zoom surfaces use the policy bounds with zero boundary margin.
    for source in (GUIDES, PREVIEW):
        assert "BoardZoomPolicy.minScale" in source
        assert "BoardZoomPolicy.maxScaleForPieceCount" in source
        assert "boundaryMargin: EdgeInsets.zero" in source or (
            "boundaryMargin:EdgeInsets.zero" in source
        )


def test_ghost_preview_cap_and_defaults():
    assert "static const double maxOpacity = 0.5" in POLICY
    # Timed ghost starts at the board's historical hardcoded underlay.
    assert "mode == GameplayMode.zen ? 0.35 : 0.28" in POLICY
    assert "Opacity(opacity: .28" in GAMEPLAY
    assert "GhostPreviewPolicy.opacity" in GUIDES
    assert "GhostPreviewPolicy.opacity" in PREVIEW
    # Ghost never intercepts touches on the board.
    assert "IgnorePointer" in GUIDES


def test_reduced_motion_stills_animation_keeps_user_zoom():
    assert "reduceMotion || disableAnimations" in POLICY
    assert "reduced ? Duration.zero" in POLICY
    assert "bool get allowsUserZoom => true" in POLICY
    for source in (GUIDES, PREVIEW):
        assert "MediaQuery.disableAnimationsOf(context)" in source
        assert "resolveBoardMotion" in source


def test_backward_compatible_defaults():
    # Existing PuzzleBoardGuides(boardSize:, contours:) call sites keep
    # full-strength, all-contours, unzoomed painting.
    assert "this.opacity = 1" in GUIDES
    assert "this.placedIds = const {}" in GUIDES
    assert "this.zoomScale = 1" in GUIDES
    assert "PuzzleBoardGuides(boardSize:manifest.boardSize" in GAMEPLAY
    # Existing TimedPreview(...) call sites stay timed, opaque, 16-piece.
    assert "this.mode=GameplayMode.timed" in PREVIEW
    assert "this.ghost=false" in PREVIEW
    assert "this.pieceCount=16" in PREVIEW


if __name__ == "__main__":
    failures = 0
    for name, fn in sorted(globals().items()):
        if name.startswith("test_") and callable(fn):
            try:
                fn()
                print(f"PASS {name}")
            except AssertionError as exc:
                failures += 1
                print(f"FAIL {name}: {exc}")
    raise SystemExit(1 if failures else 0)
