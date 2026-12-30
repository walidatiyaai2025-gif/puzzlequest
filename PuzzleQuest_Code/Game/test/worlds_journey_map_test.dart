import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/features/worlds/worlds.dart';

Widget host(Widget child) => MaterialApp(
      home: Directionality(textDirection: TextDirection.rtl, child: child),
    );

List<JourneyNodeData> sample() => const [
      JourneyNodeData(
        id: 'level_001_green_valley',
        titleAr: 'الوادي الأخضر',
        displayCode: '1-1',
        state: JourneyNodeState.completed,
        stars: 3,
        bestTime: Duration(minutes: 1, seconds: 42),
        pieces: 16,
        isWorldGate: true,
      ),
      JourneyNodeData(
        id: 'level_002_green_valley',
        titleAr: 'طاحونة الربيع',
        displayCode: '1-2',
        state: JourneyNodeState.current,
        pieces: 36,
      ),
      JourneyNodeData(
        id: 'level_003_green_valley',
        titleAr: 'قلعة الثلج',
        displayCode: '1-3',
        pieces: 64,
      ),
    ];

void main() {
  testWidgets('renders header, progress and nodes with preview defaults',
      (tester) async {
    await tester.pumpWidget(host(const JourneyMapScreen(reducedMotion: true)));
    await tester.pump();
    expect(find.byKey(const Key('journey-header')), findsOneWidget);
    expect(find.byKey(const Key('journey-progress-bar')), findsOneWidget);
    expect(find.text('خريطة الرحلة'), findsOneWidget);
    expect(find.byKey(const Key('journey-map-scroll')), findsOneWidget);
  });

  testWidgets('tapping current node opens detail sheet and play callback fires',
      (tester) async {
    JourneyNodeData? played;
    await tester.pumpWidget(host(JourneyMapScreen(
      nodes: sample(),
      reducedMotion: true,
      onPlayNode: (n) => played = n,
    )));
    await tester.pump();
    final nodeFinder =
        find.byKey(const Key('journey-node-level_002_green_valley'));
    await tester.ensureVisible(nodeFinder);
    await tester.pump();
    await tester.tap(nodeFinder);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('journey-node-detail')), findsOneWidget);
    expect(find.text('لم يُكمل بعد'), findsOneWidget);
    expect(find.text('36 قطعة'), findsOneWidget);
    await tester.tap(find.byKey(const Key('journey-detail-play')));
    await tester.pumpAndSettle();
    expect(played?.id, 'level_002_green_valley');
  });

  testWidgets('locked node detail explains lock and play is disabled',
      (tester) async {
    var played = false;
    await tester.pumpWidget(host(JourneyMapScreen(
      nodes: sample(),
      reducedMotion: true,
      onPlayNode: (_) => played = true,
    )));
    await tester.pump();
    final locked =
        find.byKey(const Key('journey-node-level_003_green_valley'));
    await tester.ensureVisible(locked);
    await tester.pump();
    await tester.tap(locked);
    await tester.pumpAndSettle();
    expect(find.textContaining('أكمل المستوى السابق'), findsOneWidget);
    final button = tester.widget<FilledButton>(
        find.byKey(const Key('journey-detail-play')));
    expect(button.onPressed, isNull);
    expect(played, isFalse);
  });

  testWidgets('weather picker switches tint and reports callback',
      (tester) async {
    JourneyWeather? picked;
    await tester.pumpWidget(host(JourneyMapScreen(
      nodes: sample(),
      reducedMotion: true,
      initialWeather: JourneyWeather.day,
      onWeatherChanged: (w) => picked = w,
    )));
    await tester.pump();
    await tester.tap(find.byKey(const Key('journey-weather-night')));
    await tester.pump();
    expect(picked, JourneyWeather.night);
    expect(find.byType(JourneyBackground), findsOneWidget);
  });

  testWidgets('empty nodes show Arabic empty state, header still renders',
      (tester) async {
    await tester.pumpWidget(host(const JourneyMapScreen(
      nodes: [],
      reducedMotion: true,
    )));
    await tester.pump();
    expect(find.text('الرحلة لم تبدأ بعد'), findsOneWidget);
    expect(find.byKey(const Key('journey-header')), findsOneWidget);
  });

  testWidgets('unlock cinematic overlays, is skippable, reports finish',
      (tester) async {
    var finished = false;
    await tester.pumpWidget(host(JourneyMapScreen(
      nodes: sample(),
      reducedMotion: true,
      unlockWorldTitleAr: 'قلعة الثلج',
      onUnlockCinematicFinished: () => finished = true,
    )));
    await tester.pump();
    expect(find.byKey(const Key('world-unlock-cinematic')), findsOneWidget);
    expect(find.text('عالم جديد فُتح لك!'), findsOneWidget);
    await tester.tap(find.byKey(const Key('world-unlock-skip')));
    await tester.pump();
    expect(finished, isTrue);
    expect(find.byKey(const Key('world-unlock-cinematic')), findsNothing);
  });

  testWidgets('standalone cinematic continue button finishes once',
      (tester) async {
    var count = 0;
    await tester.pumpWidget(host(WorldUnlockCinematic(
      worldTitleAr: 'منطاد السماء',
      reducedMotion: true,
      autoFinishAfter: null,
      onFinished: () => count++,
    )));
    await tester.pump();
    await tester.tap(find.byKey(const Key('world-unlock-continue')));
    await tester.pump();
    expect(count, 1);
  });

  testWidgets('auto-scrolls so the current node is on screen',
      (tester) async {
    final nodes = [
      for (var i = 0; i < 20; i++)
        JourneyNodeData(
          id: 'level_${i}_green_valley',
          titleAr: 'مستوى ${i + 1}',
          displayCode: '1-${i + 1}',
          state: i < 15
              ? JourneyNodeState.completed
              : i == 15
                  ? JourneyNodeState.current
                  : JourneyNodeState.locked,
          stars: i < 15 ? 3 : 0,
        ),
    ];
    await tester.pumpWidget(host(JourneyMapScreen(
      nodes: nodes,
      reducedMotion: true,
    )));
    await tester.pump();
    final current = find.byKey(const Key('journey-node-level_15_green_valley'));
    expect(current, findsOneWidget);
    final rect = tester.getRect(current);
    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    expect(rect.center.dy, inInclusiveRange(0, screen.height));
  });
}
