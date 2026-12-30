import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/game/piece_tray_order.dart';

void main(){
  goldenVectors();
  test('Initial tray uses a non-sequential deterministic order per attempt',(){
    final pieces=List.generate(36,(i)=>'piece_${i.toString().padLeft(3,'0')}');
    final first=initialPuzzleTrayOrder(pieces,'attempt-123');
    expect(first,isNot(equals(pieces)));
    expect(first.toSet(),equals(pieces.toSet()));
    expect(initialPuzzleTrayOrder(pieces,'attempt-123'),equals(first));
    expect(initialPuzzleTrayOrder(pieces,'another-attempt'),isNot(equals(first)));
    expect(pieces.first,'piece_000');
  });
  test('Empty and single-piece tray are unchanged',(){
    expect(initialPuzzleTrayOrder([], 'a'),isEmpty);
    expect(initialPuzzleTrayOrder(['piece_000'],'b'),['piece_000']);
  });
}
// Golden vectors pin the cross-platform PRNG: dart:math Random(seed) is
// platform-defined, so these exact heads must hold on every device/VM.
void goldenVectors() {
  test('deterministic shuffle golden heads at 16/36/64/100', () {
    const heads = <int, List<String>>{
      16: ['piece_009', 'piece_000', 'piece_002'],
      36: ['piece_026', 'piece_001', 'piece_033'],
      64: ['piece_018', 'piece_028', 'piece_057'],
      100: ['piece_023', 'piece_007', 'piece_001'],
    };
    for (final entry in heads.entries) {
      final pieces =
          List.generate(entry.key, (i) => 'piece_${i.toString().padLeft(3, '0')}');
      final order = initialPuzzleTrayOrder(pieces, 'attempt-123');
      expect(order.take(3).toList(), entry.value, reason: '${entry.key}');
      expect(order.toSet(), pieces.toSet(), reason: '${entry.key}');
      expect(order, isNot(equals(pieces)), reason: '${entry.key}');
      expect(pieces.first, 'piece_000', reason: 'input unmutated');
    }
  });
}
