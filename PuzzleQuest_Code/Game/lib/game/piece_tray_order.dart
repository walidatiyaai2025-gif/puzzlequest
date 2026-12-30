import 'dart:convert';
import 'package:crypto/crypto.dart';

/// Free visual randomization of the initial tray, stable for a specific
/// gameplay attempt. Never changes immutable IDs, anchors or purchase state.
///
/// The shuffle uses its own seeded PRNG instead of `dart:math` Random:
/// Random's seeded sequence is platform/VM-defined, so the same attempt
/// could open with a different tray on another device or after an app
/// update. This xorshift32 + Fisher-Yates sequence is identical everywhere,
/// for every supported size (16/36/64/100 and beyond). Tray order is always
/// board/tray order, never mirrored for RTL — the tray grid is pinned LTR
/// for drag geometry while the surrounding controls follow text direction.
List<String> initialPuzzleTrayOrder(List<String> ids, String attemptId) {
  final original = List<String>.of(ids);
  if (original.length < 2) return original;
  final digest = sha256.convert(utf8.encode(attemptId)).bytes;
  var state = 0;
  for (var i = 0; i < 4; i++) {
    state = ((state << 8) | digest[i]) & 0xFFFFFFFF;
  }
  // xorshift32 must never start at zero.
  if (state == 0) state = 0x9E3779B9;
  int nextInt(int bound) {
    state ^= (state << 13) & 0xFFFFFFFF;
    state &= 0xFFFFFFFF;
    state ^= state >> 17;
    state ^= (state << 5) & 0xFFFFFFFF;
    state &= 0xFFFFFFFF;
    return state % bound;
  }

  final randomized = List<String>.of(ids);
  for (var i = randomized.length - 1; i > 0; i--) {
    final j = nextInt(i + 1);
    final swap = randomized[i];
    randomized[i] = randomized[j];
    randomized[j] = swap;
  }
  if (_sameOrder(randomized, original)) {
    randomized.add(randomized.removeAt(0));
  }
  return randomized;
}

bool _sameOrder(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
