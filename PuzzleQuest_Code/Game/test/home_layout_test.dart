import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/core/session.dart';
import 'package:puzzlequest_game/core/theme.dart';
import 'package:puzzlequest_game/screens/screens.dart';

/// Layout contract for the MEGA home (docs/19 + docs/33): the old
/// panorama keys (home-world-carousel, collection strip, side-by-side
/// Play/offline) are gone. The new home is header + world carousel +
/// quick play + daily hub inside MegaHomeScreen, with the mega entry
/// chips (incl. مركز المكافآت), the offline-download CTA and the
/// persistent footer kept by the host below it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/google_mobile_ads'),
            (call) async => null);
  });
  for (final width in [320.0, 390.0]) {
    for (final height in [568.0, 844.0]) {
      for (final arabic in [false, true]) {
        testWidgets('Mega home fits $width x $height, Arabic: $arabic',
            (tester) async {
          tester.view.physicalSize = Size(width, height);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final session = PuzzleSession()..arabic = arabic;
          await tester.pumpWidget(MaterialApp(
              theme: puzzleTheme(arabic),
              home: Directionality(
                  textDirection:
                      arabic ? TextDirection.rtl : TextDirection.ltr,
                  child: ScreenPage(session: session, id: 2))));
          await tester.pump();
          expect(tester.takeException(), isNull);

          // Mega home chrome: wallet chips, world carousel, quick play.
          expect(
              find.byKey(const ValueKey('mega-home-coins')), findsOneWidget);
          expect(
              find.byKey(const ValueKey('mega-home-gems')), findsOneWidget);
          final carousel = find.byKey(const ValueKey('mega-home-carousel'));
          expect(carousel, findsOneWidget);
          final quickPlay =
              find.byKey(const ValueKey('mega-home-quick-play'));
          expect(quickPlay, findsOneWidget);
          expect(find.text('العب الآن'), findsOneWidget);
          // Carousel sits above quick play in the scroll column.
          expect(tester.getBottomLeft(carousel).dy,
              lessThanOrEqualTo(tester.getTopLeft(quickPlay).dy + 2));

          // Host chrome below the mega home: entry chips, offline CTA,
          // persistent footer — each destination labelled once.
          expect(find.text(arabic ? 'مركز المكافآت' : 'Rewards Hub'),
              findsOneWidget);
          final download =
              find.byKey(const ValueKey('download-world-green_valley'));
          expect(download, findsOneWidget);
          expect(find.text(arabic ? 'العبها أوفلاين' : 'Play offline'),
              findsOneWidget);
          final footer = find.byKey(const ValueKey('game-footer'));
          expect(footer, findsOneWidget);
          expect(
              find.descendant(
                  of: footer,
                  matching: find.text(arabic ? 'المتجر' : 'Shop')),
              findsOneWidget);
          expect(
              find.descendant(
                  of: footer,
                  matching: find.text(arabic ? 'المحفظة' : 'Wallet')),
              findsOneWidget);
          expect(tester.getBottomLeft(download).dy,
              lessThanOrEqualTo(tester.getTopLeft(footer).dy + 2));

          await tester.pumpWidget(const SizedBox());
          session.dispose();
        });
      }
    }
  }
}
