"""Contract for PuzzleQuest snap/tray gameplay logic (Programmer 8).

No Dart SDK is assumed: this mirrors the pure formulas in
PuzzleQuest_Code/Game/lib/game/{puzzle_board,smart_tray,piece_tray_order}.dart
numerically and pins the source-level invariants that keep the 960px board
geometry, manifest snap thresholds and RTL behaviour intact.
Run: python3 -m pytest tools/contracts/test_pq_snap_tray_contract.py
 or: python3 tools/contracts/test_pq_snap_tray_contract.py
"""
import hashlib
import math
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parents[2]
GAME = ROOT / "PuzzleQuest_Code" / "Game" / "lib" / "game"
BOARD = (GAME / "puzzle_board.dart").read_text()
TRAY = (GAME / "smart_tray.dart").read_text()
ORDER = (GAME / "piece_tray_order.dart").read_text()

# Manifest geometry: 960 board, thresholds from bundled manifests.
SIZES = {16: (53, 240), 36: (35, 160), 64: (26, 120), 100: (21, 96)}


def evaluate_snap(distance, threshold, cell):
    attraction = min(cell / 2, max(threshold, threshold * 2.25))
    t = max(0.0, min(1.0, 1 - distance / attraction))
    strength = t * t * (3 - 2 * t)
    return attraction, strength, distance <= threshold


def test_thresholds_within_half_cell_all_sizes():
    for count, (threshold, cell) in SIZES.items():
        assert 960 / math.isqrt(count) == cell
        assert 0 < threshold <= cell / 2, count


def test_magnet_never_widens_acceptance():
    for threshold, cell in SIZES.values():
        attraction, strength, accepted = evaluate_snap(threshold, threshold, cell)
        assert accepted and attraction > threshold
        _, strength, accepted = evaluate_snap(threshold + 0.01, threshold, cell)
        assert not accepted and strength > 0  # pulled, but not accepted
        assert evaluate_snap(cell, threshold, cell)[1] == 0  # no neighbour pull
        assert attraction <= cell / 2


def test_alpha_hit_zone_mirror():
    def hit(u, v, alpha, fallback=0.30):
        if alpha >= 24:
            return True
        return ((u - .5) / fallback) ** 2 + ((v - .5) / fallback) ** 2 <= 1
    assert not hit(0.05, 0.05, 0)      # transparent padded corner
    assert hit(0.5, 0.5, 0)            # centre fallback stays grabbable
    assert hit(0.05, 0.05, 255)        # opaque tab corner


def tray_order(ids, attempt):
    state = int.from_bytes(hashlib.sha256(attempt.encode()).digest()[:4], "big")
    state = state or 0x9E3779B9
    out = list(ids)
    for i in range(len(out) - 1, 0, -1):
        state ^= (state << 13) & 0xFFFFFFFF
        state &= 0xFFFFFFFF
        state ^= state >> 17
        state ^= (state << 5) & 0xFFFFFFFF
        state &= 0xFFFFFFFF
        j = state % (i + 1)
        out[i], out[j] = out[j], out[i]
    if out == list(ids):
        out.append(out.pop(0))
    return out


def test_shuffle_golden_heads_and_permutation():
    heads = {16: "piece_009", 36: "piece_026", 64: "piece_018", 100: "piece_023"}
    for count, head in heads.items():
        ids = [f"piece_{i:03d}" for i in range(count)]
        order = tray_order(ids, "attempt-123")
        assert order[0] == head and sorted(order) == ids and order != ids


def test_source_invariants():
    # Acceptance stays the manifest threshold; magnet is presentation only.
    assert "accepted: distance <= threshold" in BOARD
    assert "threshold * 2.25" in BOARD and "cellSize / 2" in BOARD
    # Square letterbox, never width-only stretch; board never RTL-mirrored.
    assert "math.min(_finite(viewportWidth), _finite(viewportHeight))" in BOARD
    assert "never mirrored for RTL" in BOARD
    # Deterministic render order, not String.hashCode.
    assert "hashCode" not in BOARD.split("Deterministic render order")[1].split(");")[0] \
        or "instead of depending on String.hashCode" in BOARD
    assert "priority:index < 0" in BOARD
    # Alpha hit zones with centre fallback.
    assert "alphaHitZone" in BOARD and "centerFallback = 0.30" in BOARD
    # Tray: edge/colour/similar sorts, corrupt geometry rejected not clamped.
    for token in ("edgesFirst", "cornersFirst", "byRegion", "byColor",
                  "bySimilar", "sortTrayIdsByColor", "sortTrayIdsBySimilarity",
                  "dominantColorArgbFromRgba", "gridSize"):
        assert token in TRAY, token
    assert "piece.anchor[0] >= boardSize" in TRAY
    assert "flat == derivedFlat" in TRAY
    # Cross-platform shuffle, no platform Random.
    assert "xorshift32" in ORDER and "Random(" not in ORDER
    # No geometry mutation: anchors/targets are read, never written, here.
    for src in (BOARD, TRAY, ORDER):
        assert not re.search(r"\.(anchor|target)\[[^\]]+\]\s*=", src)


if __name__ == "__main__":
    for name, fn in sorted(dict(globals()).items()):
        if name.startswith("test_"):
            fn()
            print("PASS", name)
