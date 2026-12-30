import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/features/worlds/worlds.dart';

JourneyNodeData node(
  String id,
  JourneyNodeState state, {
  int stars = 0,
}) =>
    JourneyNodeData(
      id: id,
      titleAr: 'مستوى $id',
      displayCode: id,
      state: state,
      stars: stars,
    );

void main() {
  group('JourneyProgress', () {
    test('aggregates completed and stars', () {
      final progress = JourneyProgress.fromNodes([
        node('1-1', JourneyNodeState.completed, stars: 3),
        node('1-2', JourneyNodeState.completed, stars: 2),
        node('1-3', JourneyNodeState.current),
        node('1-4', JourneyNodeState.locked),
      ]);
      expect(progress.completed, 2);
      expect(progress.total, 4);
      expect(progress.starsEarned, 5);
      expect(progress.starsTotal, 12);
      expect(progress.fraction, 0.5);
      expect(progress.percent, 50);
    });

    test('empty map is zero, never NaN', () {
      final progress = JourneyProgress.fromNodes(const []);
      expect(progress.fraction, 0);
      expect(progress.percent, 0);
    });
  });

  group('JourneyPathLayout', () {
    const layout = JourneyPathLayout();

    test('nodes run bottom to top and stay inside the width', () {
      final centers = layout.centers(8, 360);
      for (var i = 1; i < centers.length; i++) {
        expect(centers[i].dy, lessThan(centers[i - 1].dy));
      }
      for (final c in centers) {
        expect(c.dx, inInclusiveRange(52, 360 - 52));
      }
    });

    test('path winds: x is not constant', () {
      final xs = layout.centers(8, 400).map((c) => c.dx).toSet();
      expect(xs.length, greaterThan(3));
    });

    test('content height grows with node count', () {
      expect(layout.contentHeight(10), greaterThan(layout.contentHeight(3)));
      expect(layout.contentHeight(0),
          layout.topPadding + layout.bottomPadding);
    });

    test('bezier control points sit between endpoints vertically', () {
      const from = Offset(100, 500);
      const to = Offset(260, 368);
      final (c1, c2) = layout.controlPoints(from, to);
      expect(c1.dx, from.dx);
      expect(c2.dx, to.dx);
      expect(c1.dy, inInclusiveRange(to.dy, from.dy));
      expect(c2.dy, inInclusiveRange(to.dy, from.dy));
    });

    test('focus index prefers current, then first locked, then last', () {
      expect(
        JourneyPathLayout.focusIndex([
          node('a', JourneyNodeState.completed, stars: 3),
          node('b', JourneyNodeState.current),
          node('c', JourneyNodeState.locked),
        ]),
        1,
      );
      expect(
        JourneyPathLayout.focusIndex([
          node('a', JourneyNodeState.completed, stars: 3),
          node('b', JourneyNodeState.locked),
        ]),
        1,
      );
      expect(
        JourneyPathLayout.focusIndex([
          node('a', JourneyNodeState.completed, stars: 3),
          node('b', JourneyNodeState.completed, stars: 1),
        ]),
        1,
      );
      expect(JourneyPathLayout.focusIndex(const []), -1);
    });
  });

  group('weather palettes and labels', () {
    test('every weather has an Arabic label and a distinct sky', () {
      final skies = <Color>{};
      for (final w in JourneyWeather.values) {
        expect(w.labelAr, isNotEmpty);
        skies.add(JourneyPalette.of(w).skyTop);
      }
      expect(skies.length, JourneyWeather.values.length);
    });

    test('best time formatting (Arabic words, padded clock)', () {
      expect(formatBestTimeAr(null), 'لم يُكمل بعد');
      expect(formatBestTimeAr(const Duration(minutes: 2, seconds: 5)),
          'أفضل وقت: 02:05');
      expect(formatBestTimeAr(const Duration(minutes: 12, seconds: 59)),
          'أفضل وقت: 12:59');
    });
  });

  test('preview data is a sane standalone journey', () {
    final nodes = journeyPreviewNodes();
    expect(nodes.length, greaterThanOrEqualTo(5));
    expect(nodes.where((n) => n.state == JourneyNodeState.current).length, 1);
    expect(nodes.first.isWorldGate, isTrue);
    for (final n in nodes) {
      expect(n.stars, inInclusiveRange(0, 3));
      expect(n.id, contains('green_valley'));
    }
  });

  test('locked nodes are not playable, completed stay replayable', () {
    expect(node('a', JourneyNodeState.locked).isPlayable, isFalse);
    expect(node('a', JourneyNodeState.current).isPlayable, isTrue);
    expect(node('a', JourneyNodeState.completed, stars: 3).isPlayable, isTrue);
  });
}
