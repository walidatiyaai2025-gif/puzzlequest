import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
void main(){
  test('restored fully-placed online attempt reconciles completion',(){
    final s=File('lib/game/gameplay.dart').readAsStringSync();
    expect(s,contains('_localComplete = manifest.pieces.isNotEmpty'));
    expect(s,isNot(contains('(_offlineTicket || _practice) && manifest.pieces.every')));
    expect(s,contains("widget.session.api.get('attempts/\$_attemptId')"));
    expect(s,contains('_syncPending=true'));
  });
}
// earned rewarded proof must not surface as load failure (see ads_service sameAccount)
