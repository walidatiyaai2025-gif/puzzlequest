import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/core/banner_placement.dart';
import 'package:puzzlequest_game/widgets/persistent_banner_layout.dart';

BannerPlacement resolve(int id,
        {bool practice = false,
        bool removeAds = false,
        bool enabled = true,
        bool auth = true,
        bool offline = false,
        bool live = false}) =>
    resolveBannerPlacement(
      screenId: id,
      practiceMode: practice,
      removeAdsOwned: removeAds,
      bannerEnabled: enabled,
      authenticated: auth,
      offline: offline,
      liveChallenge: live,
    );

void main() {
  test('home, games and journey use the footer slot', () {
    for (final id in [2, 3, 4, 45]) {
      expect(resolve(id).position, BannerPosition.footer, reason: 'id $id');
      expect(resolve(id).visible, isTrue);
    }
    expect(resolve(2).slot, BannerSlot.home);
    expect(resolve(3).slot, BannerSlot.games);
  });

  test('gameplay uses the header slot, away from bottom controls', () {
    final play = resolve(6);
    expect(play.slot, BannerSlot.gameplayHeader);
    expect(play.position, BannerPosition.header);
    expect(resolve(6, practice: true).slot, BannerSlot.practice);
    expect(resolve(6, practice: true).position, BannerPosition.header);
  });

  test('practice/train screen uses the footer slot', () {
    expect(resolve(31).slot, BannerSlot.practice);
    expect(resolve(31).position, BannerPosition.footer);
  });

  test('remove-ads, disabled, offline, live challenge and auth screens '
      'show no banner', () {
    for (final id in [2, 3, 6, 31]) {
      expect(resolve(id, removeAds: true).visible, isFalse);
      expect(resolve(id, enabled: false).visible, isFalse);
      expect(resolve(id, offline: true).visible, isFalse);
      expect(resolve(id, live: true).visible, isFalse);
      expect(resolve(id, auth: false).visible, isFalse);
    }
    for (final id in [1, 18, 19, 20, 21, 24, 40]) {
      expect(resolve(id).visible, isFalse, reason: 'auth id $id');
    }
  });

  test('refresh policy stays above the AdMob minimum', () {
    expect(BannerPlacement.refreshInterval.inSeconds, greaterThanOrEqualTo(60));
    expect(BannerPlacement.safeSpacing, greaterThanOrEqualTo(8));
  });

  testWidgets('header banner sits above body with a safe gap, one banner only',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: PersistentBannerLayout(
        header: SizedBox(
            key: ValueKey('banner'), height: 50, child: ColoredBox(color: Colors.black)),
        body: SizedBox.expand(key: ValueKey('page-body')),
      )),
    ));
    expect(find.byKey(const ValueKey('banner')), findsOneWidget);
    final bannerBottom =
        tester.getBottomLeft(find.byKey(const ValueKey('banner'))).dy;
    final bodyTop = tester.getTopLeft(find.byKey(const ValueKey('page-body'))).dy;
    expect(bodyTop - bannerBottom,
        greaterThanOrEqualTo(BannerPlacement.safeSpacing));
  });
}
