import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/core/life_motion_policy.dart';
import 'package:puzzlequest_game/widgets/life_effects.dart';

Widget _host(Widget child, {bool disableAnimations = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: const Size(800, 600), disableAnimations: disableAnimations),
        child: Scaffold(body: Center(child: child)),
      ),
    );

void main() {
  group('life quality policy', () {
    LifeQuality resolve({
      bool enabled = true,
      bool reduce = false,
      bool osDisable = false,
      bool lowEnd = false,
    }) =>
        resolveLifeQuality(
          lifeEffectsEnabled: enabled,
          reduceMotion: reduce,
          disableAnimations: osDisable,
          lowEndMode: lowEnd,
        );

    test('full by default, lite on low-end, still on reduced motion', () {
      expect(resolve(), LifeQuality.full);
      expect(resolve(lowEnd: true), LifeQuality.lite);
      expect(resolve(reduce: true), LifeQuality.still);
      expect(resolve(osDisable: true), LifeQuality.still);
    });

    test('off wins over everything; accessibility wins over low-end', () {
      expect(resolve(enabled: false, lowEnd: true), LifeQuality.off);
      expect(resolve(enabled: false, reduce: true), LifeQuality.off);
      expect(resolve(reduce: true, lowEnd: true), LifeQuality.still);
    });

    test('only full/lite animate; only full gets pointer feel', () {
      expect(LifeQuality.full.animates, isTrue);
      expect(LifeQuality.lite.animates, isTrue);
      expect(LifeQuality.still.animates, isFalse);
      expect(LifeQuality.off.animates, isFalse);
      expect(LifeQuality.full.pointerFeel, isTrue);
      expect(LifeQuality.lite.pointerFeel, isFalse);
      expect(LifeQuality.lite.particleBudget,
          lessThan(LifeQuality.full.particleBudget));
    });
  });

  group('pure helpers', () {
    test('parallax offset clamps and sanitizes non-finite input', () {
      expect(clampParallaxOffset(2, -3), (x: 1.0, y: -1.0));
      expect(clampParallaxOffset(0.25, -0.5), (x: 0.25, y: -0.5));
      expect(clampParallaxOffset(double.nan, double.infinity),
          (x: 0.0, y: 0.0));
    });

    test('time-of-day tint phases and bounded alpha', () {
      expect(lifeTintForHour(6).phase, 'dawn');
      expect(lifeTintForHour(12).phase, 'day');
      expect(lifeTintForHour(18).phase, 'dusk');
      expect(lifeTintForHour(23).phase, 'night');
      expect(lifeTintForHour(2).phase, 'night');
      for (var h = 0; h < 24; h++) {
        expect(lifeTintForHour(h).alpha, inInclusiveRange(0, 0.35));
      }
      expect(lifeTintForHour(12).alpha, lessThan(lifeTintForHour(23).alpha));
    });

    test('cell index from anchors, -1 for unusable input', () {
      expect(
          lifeCellIndex(anchorX: 10, anchorY: 10, boardSize: 400, gridSize: 4),
          0);
      expect(
          lifeCellIndex(
              anchorX: 350, anchorY: 150, boardSize: 400, gridSize: 4),
          7);
      expect(
          lifeCellIndex(anchorX: 10, anchorY: 10, boardSize: 0, gridSize: 4),
          -1);
      expect(
          lifeCellIndex(
              anchorX: double.nan, anchorY: 10, boardSize: 400, gridSize: 4),
          -1);
    });

    test('row or column completion detection', () {
      // 4x4: top row completed by cell 3.
      expect(
          completesRowOrColumn(
              gridSize: 4, placedCells: {0, 1, 2, 3}, cell: 3),
          isTrue);
      // First column completed by cell 12.
      expect(
          completesRowOrColumn(
              gridSize: 4, placedCells: {0, 4, 8, 12}, cell: 12),
          isTrue);
      // Scattered pieces complete nothing.
      expect(
          completesRowOrColumn(
              gridSize: 4, placedCells: {0, 1, 5, 10}, cell: 10),
          isFalse);
      // Degenerate grids never burst.
      expect(completesRowOrColumn(gridSize: 1, placedCells: {0}, cell: 0),
          isFalse);
      expect(completesRowOrColumn(gridSize: 4, placedCells: {0}, cell: -1),
          isFalse);
    });
  });

  group('placement feedback hook', () {
    test('light haptic + sound normally, medium on section completion',
        () async {
      final calls = <String>[];
      final feedback = PlacementFeedback(
        hapticLight: () async => calls.add('light'),
        hapticMedium: () async => calls.add('medium'),
        sound: () async => calls.add('sound'),
      );
      await feedback.correct(
          hapticsEnabled: true, soundEnabled: true, sectionComplete: false);
      expect(calls, ['light', 'sound']);
      calls.clear();
      await feedback.correct(
          hapticsEnabled: true, soundEnabled: true, sectionComplete: true);
      expect(calls, ['medium', 'sound']);
      calls.clear();
      await feedback.correct(
          hapticsEnabled: false, soundEnabled: false, sectionComplete: true);
      expect(calls, isEmpty);
    });

    test('feedback failures never throw into gameplay', () async {
      final feedback = PlacementFeedback(
        hapticLight: () async => throw StateError('no motor'),
        sound: () async => throw StateError('no route'),
      );
      await feedback.correct(
          hapticsEnabled: true, soundEnabled: true, sectionComplete: false);
    });
  });

  group('widgets', () {
    testWidgets('tilt follows touch and springs flat; still never tilts',
        (tester) async {
      await tester.pumpWidget(_host(const SizedBox(
        width: 200,
        height: 120,
        child: TiltCard(
          quality: LifeQuality.full,
          child: ColoredBox(color: Colors.blue),
        ),
      )));
      Transform transform() => tester.widget<Transform>(
          find.descendant(
              of: find.byType(TiltCard), matching: find.byType(Transform)));
      // Near-identity: only the perspective entry may be non-zero.
      final initial = transform().transform.storage;
      for (var i = 0; i < 16; i++) {
        final expected = (i % 5 == 0) ? 1.0 : 0.0;
        if (i == 11) continue; // perspective
        expect(initial[i], closeTo(expected, 0.001), reason: 'entry $i');
      }

      final gesture = await tester.startGesture(
          tester.getCenter(find.byType(TiltCard)) + const Offset(80, 40));
      await tester.pump();
      expect(transform().transform, isNot(Matrix4.identity()));

      await gesture.up();
      await tester.pumpAndSettle();
      // Spring settles to identity within float epsilon.
      final settled = transform().transform.storage;
      for (var i = 0; i < 16; i++) {
        final expected = (i % 5 == 0) ? 1.0 : 0.0;
        if (i == 11) continue; // perspective
        expect(settled[i], closeTo(expected, 0.01), reason: 'entry $i');
      }

      await tester.pumpWidget(_host(const SizedBox(
        width: 200,
        height: 120,
        child: TiltCard(
          quality: LifeQuality.still,
          child: ColoredBox(color: Colors.blue),
        ),
      )));
      expect(
          find.descendant(
              of: find.byType(TiltCard), matching: find.byType(Transform)),
          findsNothing);
    });

    testWidgets('parallax layers shift on drag and return on release',
        (tester) async {
      await tester.pumpWidget(_host(const SizedBox(
        width: 300,
        height: 200,
        child: ParallaxLayers(
          quality: LifeQuality.full,
          layers: [
            ParallaxLayer(child: ColoredBox(color: Colors.green)),
            ParallaxLayer(
                depth: 1.7, child: ColoredBox(color: Colors.transparent)),
          ],
        ),
      )));
      Offset layerShift(int index) {
        final transforms = tester
            .widgetList<Transform>(find.descendant(
                of: find.byType(ParallaxLayers),
                matching: find.byType(Transform)))
            .toList();
        // Each layer is translate+scale; take the translates.
        final translates = [
          for (var i = 0; i < transforms.length; i += 2) transforms[i]
        ];
        final m = translates[index].transform;
        return Offset(m.getTranslation().x, m.getTranslation().y);
      }

      expect(layerShift(0), Offset.zero);
      final gesture =
          await tester.startGesture(tester.getCenter(find.byType(ParallaxLayers)));
      await gesture.moveBy(const Offset(60, 0));
      await tester.pump();
      expect(layerShift(0).dx, greaterThan(0));
      // Nearer layer moves further than the background.
      expect(layerShift(1).dx, greaterThan(layerShift(0).dx));

      await gesture.up();
      await tester.pumpAndSettle();
      expect(layerShift(0), Offset.zero);
    });

    testWidgets('village overlay paints, freezes when still, hides when off',
        (tester) async {
      await tester.pumpWidget(_host(const SizedBox(
        width: 320,
        height: 220,
        child: VillageAliveOverlay(quality: LifeQuality.full, hour: 18),
      )));
      await tester.pump(const Duration(milliseconds: 100));
      expect(
          find.descendant(
              of: find.byType(VillageAliveOverlay),
              matching: find.byType(CustomPaint)),
          findsOneWidget);
      // Animated painter (repaint listenable is the running clock).
      final fullPainter = tester
          .widget<CustomPaint>(find.descendant(
              of: find.byType(VillageAliveOverlay),
              matching: find.byType(CustomPaint)))
          .painter as dynamic;
      expect(fullPainter.animated, isTrue);
      expect((fullPainter.clock as Animation<double>).status,
          AnimationStatus.forward);

      await tester.pumpWidget(_host(const SizedBox(
        width: 320,
        height: 220,
        child: VillageAliveOverlay(quality: LifeQuality.still, hour: 18),
      )));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(
          find.descendant(
              of: find.byType(VillageAliveOverlay),
              matching: find.byType(CustomPaint)),
          findsOneWidget);
      // Frozen frame: painter is not animated.
      final stillPainter = tester
          .widget<CustomPaint>(find.descendant(
              of: find.byType(VillageAliveOverlay),
              matching: find.byType(CustomPaint)))
          .painter as dynamic;
      expect(stillPainter.animated, isFalse);

      await tester.pumpWidget(_host(const SizedBox(
        width: 320,
        height: 220,
        child: VillageAliveOverlay(quality: LifeQuality.off, hour: 18),
      )));
      await tester.pump();
      expect(
          find.descendant(
              of: find.byType(VillageAliveOverlay),
              matching: find.byType(CustomPaint)),
          findsNothing);
    });

    testWidgets('visibility gate reports off-screen after scrolling away',
        (tester) async {
      final states = <bool>[];
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ListView(
            controller: scroll,
            children: [
              SizedBox(
                height: 200,
                child: LifeVisibilityGate(
                  onActiveChanged: states.add,
                  builder: (context, active) =>
                      ColoredBox(color: active ? Colors.green : Colors.red),
                ),
              ),
              const SizedBox(height: 2000),
            ],
          ),
        ),
      ));
      await tester.pump();
      // Scroll the 200px gate fully above the viewport but keep it inside
      // the ListView cache extent so it stays mounted and can report.
      scroll.jumpTo(350);
      await tester.pump();
      await tester.pump();
      expect(states, contains(false));
    });

    testWidgets('star burst fires on trigger change only when animating',
        (tester) async {
      Widget burst(int trigger, LifeQuality quality) => _host(SizedBox(
            width: 240,
            height: 240,
            child: StarBurst(trigger: trigger, quality: quality),
          ));
      await tester.pumpWidget(burst(0, LifeQuality.full));
      await tester.pumpWidget(burst(1, LifeQuality.full));
      await tester.pump(const Duration(milliseconds: 200));
      expect(
          find.descendant(
              of: find.byType(StarBurst), matching: find.byType(CustomPaint)),
          findsOneWidget);
      await tester.pumpAndSettle();

      await tester.pumpWidget(burst(2, LifeQuality.still));
      await tester.pump();
      expect(
          find.descendant(
              of: find.byType(StarBurst), matching: find.byType(CustomPaint)),
          findsNothing);
    });

    testWidgets('dragged piece lift scales in full, shadow-only in still',
        (tester) async {
      double liftScale() {
        final transform = tester.widget<Transform>(find.descendant(
            of: find.byType(DraggedPieceLift),
            matching: find.byType(Transform)));
        return transform.transform.getMaxScaleOnAxis();
      }

      await tester.pumpWidget(_host(const DraggedPieceLift(
        quality: LifeQuality.full,
        child: SizedBox(width: 80, height: 80),
      )));
      expect(liftScale(), closeTo(1.07, 0.001));

      await tester.pumpWidget(_host(const DraggedPieceLift(
        quality: LifeQuality.still,
        child: SizedBox(width: 80, height: 80),
      )));
      expect(liftScale(), closeTo(1.0, 0.001));

      await tester.pumpWidget(_host(const DraggedPieceLift(
        quality: LifeQuality.off,
        child: SizedBox(width: 80, height: 80),
      )));
      expect(
          find.descendant(
              of: find.byType(DraggedPieceLift),
              matching: find.byType(Transform)),
          findsNothing);
    });
  });
}
