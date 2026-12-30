import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/widgets/retention_home_card.dart';

Widget host(Widget child) => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(width: 360, child: child),
        ),
      ),
    );

RetentionHomeData sampleData({bool chestReady = false}) {
  return RetentionHomeData(
    dailyTitle: 'لغز الحديقة',
    dailySubtitle: '١٦ قطعة',
    streakDays: 5,
    streakFreezes: 2,
    missions: const [
      RetentionMission(
        id: 'm1',
        title: 'أكمل لغزًا',
        progress: 1,
        target: 3,
        rewardLabel: '٥٠ عملة',
      ),
      RetentionMission(
        id: 'm2',
        title: 'استخدم تلميحًا',
        progress: 2,
        target: 2,
        claimable: true,
      ),
      RetentionMission(
        id: 'm3',
        title: 'العب لغز اليوم',
        progress: 1,
        target: 1,
        completed: true,
      ),
      RetentionMission(
        id: 'm4-hidden',
        title: 'مهمة رابعة لا تظهر',
        progress: 0,
        target: 1,
      ),
    ],
    weeklyChestEndsAt: DateTime.utc(2026, 1, 3, 12),
    weeklyChestReady: chestReady,
    weeklyChestProgress: 4,
    weeklyChestTarget: 7,
  );
}

void main() {
  testWidgets('RTL card shows daily CTA, streak+freeze, 3 missions, chest',
      (tester) async {
    var daily = 0;
    var streak = 0;
    final missions = <String>[];
    await tester.pumpWidget(host(RetentionHomeCard(
      arabic: true,
      data: sampleData(),
      now: DateTime.utc(2026, 1, 1, 10),
      onDailyPressed: () => daily++,
      onStreakPressed: () => streak++,
      onMissionPressed: missions.add,
    )));

    final directionality = tester.widget<Directionality>(
      find
          .descendant(
            of: find.byType(RetentionHomeCard),
            matching: find.byType(Directionality),
          )
          .first,
    );
    expect(directionality.textDirection, TextDirection.rtl);

    expect(find.text('لغز الحديقة'), findsOneWidget);
    expect(find.text('العب الآن'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
    expect(find.text('×2'), findsOneWidget);
    expect(find.byIcon(Icons.local_fire_department_rounded),
        findsOneWidget);
    expect(find.byIcon(Icons.ac_unit_rounded), findsOneWidget);

    // Exactly three missions render; the fourth is capped.
    expect(find.text('أكمل لغزًا'), findsOneWidget);
    expect(find.text('جاهزة للتحصيل'), findsOneWidget);
    expect(find.text('مهمة رابعة لا تظهر'), findsNothing);
    // Server-supplied reward label shown verbatim, none invented.
    expect(find.text('٥٠ عملة'), findsOneWidget);

    // Weekly chest countdown from the injected clock: 2d 2h.
    expect(find.text('الصندوق الأسبوعي'), findsOneWidget);
    expect(find.textContaining('يتبقى 2 يوم'), findsOneWidget);
    // Not server-ready: no open action is offered.
    expect(find.text('افتح'), findsNothing);

    await tester.tap(find.text('العب الآن'));
    expect(daily, 1);
    await tester.tap(find.text('5'));
    expect(streak, 1);
    await tester.tap(find.text('استخدم تلميحًا'));
    expect(missions, ['m2']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('semantics expose streak, mission progress and chest',
      (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(RetentionHomeCard(
      arabic: false,
      data: sampleData(),
      now: DateTime.utc(2026, 1, 1, 10),
      onDailyPressed: () {},
      onMissionPressed: (_) {},
    )));
    expect(
      find.bySemanticsLabel(RegExp(r'5 day streak, 2 streak freezes')),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp(r'Mission .* 1 of 3')),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp(r'Weekly chest: .*progress 4 of 7')),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('chest opens only when server-ready, via callback',
      (tester) async {
    var opened = 0;
    await tester.pumpWidget(host(RetentionHomeCard(
      arabic: false,
      data: sampleData(chestReady: true),
      now: DateTime.utc(2026, 1, 4),
      onWeeklyChestPressed: () => opened++,
    )));
    expect(find.text('Chest is ready to open'), findsOneWidget);
    await tester.tap(find.text('Open'));
    expect(opened, 1);
  });

  testWidgets('expired countdown without server-ready offers no claim',
      (tester) async {
    await tester.pumpWidget(host(RetentionHomeCard(
      arabic: false,
      data: sampleData(),
      now: DateTime.utc(2026, 1, 10),
      onWeeklyChestPressed: () {},
    )));
    expect(find.textContaining('awaiting server confirmation'),
        findsOneWidget);
    expect(find.text('Open'), findsNothing);
  });

  testWidgets('empty state shows placeholder and retry callback',
      (tester) async {
    var retries = 0;
    await tester.pumpWidget(host(RetentionHomeCard(
      arabic: true,
      state: RetentionHomeState.empty,
      onRetryPressed: () => retries++,
    )));
    expect(find.textContaining('لا توجد تحديات'), findsOneWidget);
    expect(find.text('العب الآن'), findsNothing);
    await tester.tap(find.text('إعادة المحاولة'));
    expect(retries, 1);
  });

  testWidgets('offline without data shows offline placeholder',
      (tester) async {
    await tester.pumpWidget(host(const RetentionHomeCard(
      arabic: false,
      state: RetentionHomeState.offline,
    )));
    expect(find.textContaining('No saved data yet'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('offline with data disables mission and chest actions',
      (tester) async {
    final missions = <String>[];
    var opened = 0;
    var retries = 0;
    await tester.pumpWidget(host(RetentionHomeCard(
      arabic: false,
      state: RetentionHomeState.offline,
      data: sampleData(chestReady: true),
      now: DateTime.utc(2026, 1, 4),
      onMissionPressed: missions.add,
      onWeeklyChestPressed: () => opened++,
      onRetryPressed: () => retries++,
    )));
    expect(find.textContaining('Offline'), findsOneWidget);
    await tester.tap(find.text('استخدم تلميحًا'));
    expect(missions, isEmpty);
    final openButton = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Open'),
        matching: find.byType(FilledButton),
      ),
    );
    expect(openButton.onPressed, isNull);
    await tester.tap(find.text('Retry'));
    expect(retries, 1);
  });

  testWidgets('null callbacks disable daily CTA; progress is clamped',
      (tester) async {
    await tester.pumpWidget(host(const RetentionHomeCard(
      arabic: false,
      data: RetentionHomeData(
        dailyCompleted: true,
        missions: [
          RetentionMission(
            id: 'over',
            title: 'Over-complete',
            progress: 9,
            target: 3,
          ),
        ],
      ),
    )));
    expect(find.text('Play again'), findsOneWidget);
    final cta = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Play again'),
        matching: find.byType(FilledButton),
      ),
    );
    expect(cta.onPressed, isNull);
    expect(find.text('3/3'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
