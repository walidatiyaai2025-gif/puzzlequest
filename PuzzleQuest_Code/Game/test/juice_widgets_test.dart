import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/features/juice/juice.dart';

Widget _host(Widget child, {bool rtl = true}) => MaterialApp(
      home: Directionality(
        textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
        child: Scaffold(body: Center(child: child)),
      ),
    );

Widget _board(Widget overlay) => SizedBox(
      width: 320,
      height: 320,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const ColoredBox(color: Color(0xFF23134A)),
          overlay,
        ],
      ),
    );

void main() {
  group('JuiceOverlay + controller hooks', () {
    testWidgets('onSnap shows burst + floating points, then auto-removes',
        (tester) async {
      final controller = JuiceController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_host(_board(
        JuiceOverlay(controller: controller, quality: LifeQuality.full),
      )));
      expect(controller.activeCount, 0);

      final fired = controller.onSnap(
        alignmentX: 0,
        alignmentY: 0,
        comboMultiplier: 3,
        points: 300,
      );
      expect(fired, isTrue);
      await tester.pump();
      expect(controller.activeCount, 1);
      expect(find.byType(SnapBurst), findsOneWidget);
      expect(find.text('+300  ×3'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();
      expect(controller.activeCount, 0);
      expect(find.byType(SnapBurst), findsNothing);
    });

    testWidgets('onWrong / onSectionComplete / onGolden / onWin render',
        (tester) async {
      final controller = JuiceController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_host(_board(
        JuiceOverlay(controller: controller, quality: LifeQuality.full),
      )));

      controller.onWrong();
      controller.onSectionComplete(
        alignmentX: 0,
        alignmentY: -0.5,
        isRow: true,
        lineIndex: 1,
        gridSize: 4,
      );
      controller.onGolden(alignmentX: 0.5, alignmentY: 0.5);
      controller.onWin(stars: 3, coins: 250);
      await tester.pump();

      expect(find.byType(WrongFlash), findsOneWidget);
      expect(find.byType(SectionSweep), findsOneWidget);
      expect(find.byType(GoldenSparkleBurst), findsOneWidget);
      expect(find.byType(WinConfetti), findsOneWidget);
      expect(controller.activeCount, 4);

      // One-shots finish; confetti (2.8s) finishes last.
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(controller.activeCount, 0);
    });

    testWidgets('concurrency cap drops oldest non-win, never win',
        (tester) async {
      final controller = JuiceController(quality: LifeQuality.lite);
      addTearDown(controller.dispose);
      await tester.pumpWidget(_host(_board(
        JuiceOverlay(controller: controller, quality: LifeQuality.lite),
      )));

      // Lite cap is 3.
      controller.onWin(stars: 2, coins: 100);
      controller.onSnap(alignmentX: 0, alignmentY: 0);
      controller.onSnap(alignmentX: 0.2, alignmentY: 0);
      controller.onSnap(alignmentX: 0.4, alignmentY: 0);
      await tester.pump();
      expect(controller.activeCount, 3);
      expect(find.byType(WinConfetti), findsOneWidget);
      expect(find.byType(SnapBurst), findsNWidgets(2));
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('off quality: emit returns false, overlay paints nothing',
        (tester) async {
      final controller = JuiceController(quality: LifeQuality.off);
      addTearDown(controller.dispose);
      await tester.pumpWidget(_host(_board(
        JuiceOverlay(controller: controller, quality: LifeQuality.off),
      )));
      expect(controller.onSnap(alignmentX: 0, alignmentY: 0), isFalse);
      expect(controller.onWin(stars: 3, coins: 10), isFalse);
      await tester.pump();
      expect(controller.activeCount, 0);
      expect(find.byType(SnapBurst), findsNothing);
    });

    testWidgets('still quality: static frame, no ticker, then removes',
        (tester) async {
      final controller = JuiceController(quality: LifeQuality.still);
      addTearDown(controller.dispose);
      await tester.pumpWidget(_host(_board(
        JuiceOverlay(controller: controller, quality: LifeQuality.still),
      )));
      controller.onSnap(alignmentX: 0, alignmentY: 0, points: 100);
      await tester.pump();
      expect(find.byType(SnapBurst), findsOneWidget);
      // Static hold is 350ms; no animation frames are required.
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(controller.activeCount, 0);
    });

    testWidgets('clear() drops everything (pause/restart/leave)',
        (tester) async {
      final controller = JuiceController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_host(_board(
        JuiceOverlay(controller: controller, quality: LifeQuality.full),
      )));
      controller.onSnap(alignmentX: 0, alignmentY: 0);
      controller.onWrong();
      await tester.pump();
      expect(controller.activeCount, 2);
      controller.clear();
      await tester.pump();
      expect(controller.activeCount, 0);
    });
  });

  group('combo meter', () {
    testWidgets('hidden below x2, shows Arabic tier label at x3',
        (tester) async {
      await tester.pumpWidget(_host(const ComboMeter(
        state: ComboState(chain: 1, lastSnapMs: 0),
        quality: LifeQuality.full,
      )));
      expect(find.byType(LinearProgressIndicator), findsNothing);

      await tester.pumpWidget(_host(const ComboMeter(
        state: ComboState(chain: 3, lastSnapMs: 0),
        quality: LifeQuality.full,
      )));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('×3 كومبو!'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
    });

    testWidgets('decay bar drains and onExpired fires once', (tester) async {
      var expiries = 0;
      await tester.pumpWidget(_host(ComboMeter(
        // x10 window is 2850ms.
        state: const ComboState(chain: 10, lastSnapMs: 0),
        quality: LifeQuality.full,
        onExpired: () => expiries++,
      )));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('×10 أسطوري!'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(expiries, 1);
    });

    testWidgets('still mode: label + static bar, no expiry ticker',
        (tester) async {
      var expiries = 0;
      await tester.pumpWidget(_host(ComboMeter(
        state: const ComboState(chain: 5, lastSnapMs: 0),
        quality: LifeQuality.still,
        staticFraction: 0.4,
        onExpired: () => expiries++,
      )));
      expect(find.text('×5 مذهل!'), findsOneWidget);
      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, 0.4);
      await tester.pump(const Duration(seconds: 10));
      expect(expiries, 0);
    });
  });

  group('ambient widgets', () {
    testWidgets('tension vignette only inside last 30s', (tester) async {
      await tester.pumpWidget(_host(_board(const TimerTensionVignette(
        remainingMs: 45000,
        limitMs: 120000,
        quality: LifeQuality.full,
      ))));
      expect(
          find.descendant(
              of: find.byType(TimerTensionVignette),
              matching: find.byType(CustomPaint)),
          findsNothing);

      await tester.pumpWidget(_host(_board(const TimerTensionVignette(
        remainingMs: 20000,
        limitMs: 120000,
        quality: LifeQuality.full,
      ))));
      await tester.pump(const Duration(milliseconds: 200));
      expect(
          find.descendant(
              of: find.byType(TimerTensionVignette),
              matching: find.byType(CustomPaint)),
          findsOneWidget);

      await tester.pumpWidget(_host(_board(const TimerTensionVignette(
        remainingMs: 20000,
        limitMs: 120000,
        quality: LifeQuality.off,
      ))));
      expect(
          find.descendant(
              of: find.byType(TimerTensionVignette),
              matching: find.byType(CustomPaint)),
          findsNothing);
    });

    testWidgets('golden glow wraps child; off leaves child plain',
        (tester) async {
      await tester.pumpWidget(_host(const GoldenGlow(
        quality: LifeQuality.full,
        child: SizedBox(width: 60, height: 60, child: Text('قطعة')),
      )));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('قطعة'), findsOneWidget);
      expect(find.byType(DecoratedBox), findsOneWidget);

      await tester.pumpWidget(_host(const GoldenGlow(
        quality: LifeQuality.off,
        child: SizedBox(width: 60, height: 60, child: Text('قطعة')),
      )));
      expect(find.byType(DecoratedBox), findsNothing);
    });

    testWidgets('near-complete glow appears only near the end',
        (tester) async {
      Widget glow(int placed) => _host(NearCompleteGlow(
            placed: placed,
            total: 16,
            quality: LifeQuality.full,
            child: const SizedBox(width: 200, height: 200),
          ));
      await tester.pumpWidget(glow(4));
      expect(find.byType(DecoratedBox), findsNothing);
      await tester.pumpWidget(glow(14));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(DecoratedBox), findsOneWidget);
      await tester.pumpWidget(glow(16));
      expect(find.byType(DecoratedBox), findsNothing);
    });

    testWidgets('streak flame hidden below 3, labelled above', (tester) async {
      await tester.pumpWidget(_host(const StreakFlame(
        streak: 2,
        quality: LifeQuality.full,
      )));
      expect(
          find.descendant(
              of: find.byType(StreakFlame),
              matching: find.byType(CustomPaint)),
          findsNothing);

      await tester.pumpWidget(_host(const StreakFlame(
        streak: 9,
        quality: LifeQuality.full,
      )));
      await tester.pump(const Duration(milliseconds: 200));
      expect(
          find.descendant(
              of: find.byType(StreakFlame),
              matching: find.byType(CustomPaint)),
          findsOneWidget);
      expect(find.text('9'), findsOneWidget);
    });

    testWidgets('shake wrapper moves child on trigger, still in still mode',
        (tester) async {
      Widget shake(int trigger, LifeQuality quality) => _host(JuiceShake(
            trigger: trigger,
            quality: quality,
            child: const SizedBox(
              key: ValueKey<String>('board'),
              width: 100,
              height: 100,
            ),
          ));
      await tester.pumpWidget(shake(0, LifeQuality.full));
      final before = tester.getTopLeft(find.byKey(const ValueKey('board')));
      await tester.pumpWidget(shake(1, LifeQuality.full));
      await tester.pump(const Duration(milliseconds: 40));
      final during = tester.getTopLeft(find.byKey(const ValueKey('board')));
      expect(during.dx, isNot(before.dx));
      await tester.pump(const Duration(milliseconds: 500));
      final after = tester.getTopLeft(find.byKey(const ValueKey('board')));
      expect(after.dx, closeTo(before.dx, 0.5));

      await tester.pumpWidget(shake(2, LifeQuality.still));
      await tester.pump(const Duration(milliseconds: 40));
      final stillPos = tester.getTopLeft(find.byKey(const ValueKey('board')));
      expect(stillPos.dx, closeTo(before.dx, 0.5));
    });
  });

  group('win celebration', () {
    testWidgets('stars land sequentially and coins count up to total',
        (tester) async {
      var finished = 0;
      await tester.pumpWidget(_host(SizedBox(
        width: 340,
        child: WinCelebration(
          stars: 3,
          coins: 250,
          quality: LifeQuality.full,
          onFinished: () => finished++,
        ),
      )));
      await tester.pump();
      expect(find.text('أحسنت! أكملت الصورة'), findsOneWidget);
      expect(find.byType(WinConfetti), findsOneWidget);
      // Count-up has not started yet (starts at 25% of 2.8s).
      expect(find.text('+0'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 2900));
      await tester.pump();
      expect(find.text('+250'), findsOneWidget);
      expect(finished, 1);
      expect(find.byIcon(Icons.star_rounded), findsWidgets);
    });

    testWidgets('still mode: final stars + total immediately, no confetti',
        (tester) async {
      var finished = 0;
      await tester.pumpWidget(_host(WinCelebration(
        stars: 2,
        coins: 120,
        quality: LifeQuality.still,
        onFinished: () => finished++,
      )));
      await tester.pump();
      expect(find.byType(WinConfetti), findsNothing);
      expect(find.text('+120'), findsOneWidget);
      expect(find.byIcon(Icons.star_outline_rounded), findsOneWidget);
      expect(finished, 1);
    });

    testWidgets('zero stars / zero coins still renders cleanly',
        (tester) async {
      await tester.pumpWidget(_host(const WinCelebration(
        stars: 0,
        coins: 0,
        quality: LifeQuality.still,
      )));
      await tester.pump();
      expect(find.text('+0'), findsOneWidget);
      expect(find.byIcon(Icons.star_outline_rounded), findsNWidgets(3));
    });
  });
}
