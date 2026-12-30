import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/core/session.dart';
import 'package:puzzlequest_game/core/theme.dart';
import 'package:puzzlequest_game/screens/screens.dart';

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
        testWidgets(
            'Mega home fits $width x $height, Arabic: $arabic',
            (tester) async {
          tester.view.physicalSize = Size(width, height);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final session = PuzzleSession()
            ..arabic = arabic
            ..reduceMotion = true;
          await tester.pumpWidget(MaterialApp(
              theme: puzzleTheme(arabic),
              home: Directionality(
                  textDirection:
                      arabic ? TextDirection.rtl : TextDirection.ltr,
                  child: ScreenPage(session: session, id: 2))));
          await tester.pump();
          expect(tester.takeException(), isNull);

          // Mega home (docs/19): world carousel + quick play above the
          // fold, daily hub reachable by scrolling the home list.
          expect(find.byKey(const ValueKey('mega-home-carousel')),
              findsOneWidget);
          expect(find.byKey(const ValueKey('mega-home-world-green_valley')),
              findsOneWidget);
          // Quick play sits below the carousel; on short screens it is
          // reached by scrolling the home list.
          await tester.scrollUntilVisible(
            find.byKey(const ValueKey('mega-home-quick-play')),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pump();
          expect(find.byKey(const ValueKey('mega-home-quick-play')),
              findsOneWidget);
          expect(tester.takeException(), isNull);

          // Offline-download CTA kept under the new home, with the live
          // server-derived 0/35 progress and an enabled tap target.
          final download =
              find.byKey(const ValueKey('download-world-green_valley'));
          await tester.scrollUntilVisible(
            download,
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pump();
          expect(download, findsOneWidget);
          expect(find.text('0/35'), findsOneWidget);
          expect(find.text(arabic ? 'العبها أوفلاين' : 'Play offline'),
              findsOneWidget);

          // Persistent footer with one label per destination.
          final footer = find.byKey(const ValueKey('game-footer'));
          expect(footer, findsOneWidget);
          expect(find.text(arabic ? 'المحفظة' : 'Wallet'), findsOneWidget);
          expect(find.text(arabic ? 'المتجر' : 'Shop'), findsOneWidget);
          expect(
              tester.getBottomLeft(download).dy,
              lessThanOrEqualTo(tester.getTopLeft(footer).dy + 2));

          // Daily hub is in the scrollable home list.
          await tester.scrollUntilVisible(
            find.byKey(const ValueKey('mega-home-wheel')),
            300,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pump();
          expect(find.byKey(const ValueKey('mega-home-wheel')),
              findsOneWidget);
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(const SizedBox());
          session.dispose();
        });
      }
    }
  }
}
