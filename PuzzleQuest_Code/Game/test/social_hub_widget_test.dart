import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/core/life_motion_policy.dart';
import 'package:puzzlequest_game/features/social/social.dart';

Widget _host(Widget child) => MaterialApp(home: child);

void main() {
  final now = DateTime(2026, 12, 29, 12);

  testWidgets('hub shows five Arabic RTL tabs with badges', (tester) async {
    await tester.pumpWidget(_host(SocialHubScreen(
      now: now,
      quality: LifeQuality.still,
      gifts: const [SocialGift(id: 'g1', senderName: 'سارة')],
      challenges: const [
        SocialChallenge(
          id: 'c1',
          opponentName: 'عمر',
          direction: SocialChallengeDirection.incoming,
        ),
      ],
    )));
    await tester.pump();

    for (final label in ['الأصدقاء', 'الهدايا', 'التحديات', 'النادي', 'الدوري']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text('مركز الأصدقاء'), findsOneWidget);
    // شارتا الهدايا والتحديات.
    expect(find.text('١'), findsNWidgets(2));
    final directionality = tester.widget<Directionality>(
      find
          .ancestor(
            of: find.text('مركز الأصدقاء'),
            matching: find.byType(Directionality),
          )
          .first,
    );
    expect(directionality.textDirection, TextDirection.rtl);
  });

  testWidgets('empty friends tab shows Noor empty state', (tester) async {
    await tester.pumpWidget(_host(const SocialHubScreen(
      quality: LifeQuality.still,
    )));
    await tester.pump();
    expect(find.text('لا أصدقاء بعد'), findsOneWidget);
    expect(find.bySemanticsLabel('نور، البومة المرشدة'), findsOneWidget);
  });

  testWidgets('friend gift button respects cooldown and server confirm',
      (tester) async {
    var sends = 0;
    await tester.pumpWidget(_host(SocialHubScreen(
      now: now,
      quality: LifeQuality.still,
      friends: [
        const SocialFriend(
            id: 'f1', name: 'سارة', level: 12, isOnline: true),
        SocialFriend(
          id: 'f2',
          name: 'عمر',
          level: 9,
          nextGiftAt: now.add(const Duration(hours: 2)),
        ),
      ],
      callbacks: SocialCallbacks(
        onSendGift: (_) async {
          sends++;
          return true;
        },
      ),
    )));
    await tester.pump();

    expect(find.text('متصل الآن'), findsOneWidget);
    expect(find.text('مستوى ١٢'), findsOneWidget);
    // زر عمر يعرض العدّاد ومعطّل.
    expect(find.text('٢ س'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'هدية'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(sends, 1);
    expect(find.text('أُرسلت'), findsOneWidget);
  });

  testWidgets('gift claim only marks done after callback confirms',
      (tester) async {
    var confirmed = false;
    await tester.pumpWidget(_host(SocialHubScreen(
      quality: LifeQuality.still,
      initialTab: 1,
      gifts: const [
        SocialGift(
          id: 'g1',
          senderName: 'ليلى',
          kind: SocialGiftKind.coins,
          amountLabel: '٥٠ عملة',
        ),
      ],
      callbacks: SocialCallbacks(
        onClaimGift: (_) async => confirmed,
      ),
    )));
    await tester.pump();
    expect(find.text('هدية من ليلى'), findsOneWidget);

    // فشل الخادم: لا تُعلَّم الهدية كمستلمة.
    await tester.tap(find.widgetWithText(FilledButton, 'استلام'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('تم الاستلام'), findsNothing);
    expect(find.textContaining('تعذّر استلام الهدية'), findsOneWidget);

    // نجاح الخادم: تظهر علامة الاستلام.
    confirmed = true;
    await tester.tap(find.widgetWithText(FilledButton, 'استلام'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('تم الاستلام'), findsOneWidget);
  });

  testWidgets('challenge accept/decline and race result render',
      (tester) async {
    String? decision;
    await tester.pumpWidget(_host(SocialHubScreen(
      quality: LifeQuality.still,
      initialTab: 2,
      challenges: const [
        SocialChallenge(
          id: 'c1',
          opponentName: 'عمر',
          direction: SocialChallengeDirection.incoming,
          levelLabel: 'سباق ٣ مراحل',
        ),
        SocialChallenge(
          id: 'c2',
          opponentName: 'ليلى',
          direction: SocialChallengeDirection.outgoing,
          status: SocialChallengeStatus.finished,
          myScore: 80,
          opponentScore: 60,
          iWon: true,
        ),
      ],
      callbacks: SocialCallbacks(
        onAcceptChallenge: (c) async {
          decision = 'accept:${c.id}';
          return true;
        },
        onDeclineChallenge: (c) async {
          decision = 'decline:${c.id}';
          return true;
        },
      ),
    )));
    await tester.pump();

    expect(find.text('عمر يتحداك!'), findsOneWidget);
    expect(find.text('فزت! 🎉'), findsOneWidget);
    expect(find.text('أنت: ٨٠'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'قبول التحدي'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(decision, 'accept:c1');
    expect(find.textContaining('قبلت تحدي عمر'), findsOneWidget);
  });

  testWidgets('club card, weekly goal and members render', (tester) async {
    await tester.pumpWidget(_host(const SocialHubScreen(
      quality: LifeQuality.still,
      initialTab: 3,
      club: SocialClub(
        id: 'club1',
        name: 'نادي النجوم',
        level: 4,
        weeklyGoalPoints: 1000,
        weeklyEarnedPoints: 750,
        goalRewardLabel: 'صندوق ذهبي',
        members: [
          SocialClubMember(
              id: 'm1', name: 'أنا', weeklyPoints: 300, isMe: true),
          SocialClubMember(
              id: 'm2', name: 'سارة', weeklyPoints: 450, isOnline: true),
        ],
      ),
    )));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));

    expect(find.text('نادي النجوم'), findsOneWidget);
    expect(find.text('الهدف الأسبوعي للنادي'), findsOneWidget);
    expect(find.textContaining('٧٥٠'), findsOneWidget);
    expect(find.text('سارة'), findsOneWidget);
    expect(find.text('أنا (أنت)'), findsOneWidget);
    final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator));
    expect(bar.value, closeTo(0.75, 0.001));
  });

  testWidgets('league zones, rank arrows and pinned player row',
      (tester) async {
    final entries = [
      for (var rank = 1; rank <= 12; rank++)
        SocialLeagueEntry(
          id: 'p$rank',
          name: 'لاعب $rank',
          rank: rank,
          points: 1300 - rank * 50,
          previousRank: rank == 8 ? 11 : rank,
          isMe: rank == 8,
        ),
    ];
    await tester.pumpWidget(_host(SocialHubScreen(
      quality: LifeQuality.still,
      initialTab: 4,
      leagueEntries: entries,
      leagueConfig: const SocialLeagueConfig(
        leagueName: 'الدوري الذهبي',
        promotionCount: 3,
        demotionCount: 3,
      ),
    )));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('الدوري الذهبي'), findsOneWidget);
    expect(find.textContaining('منطقة الصعود'), findsOneWidget);
    // صف اللاعب مثبّت أسفل الشاشة حتى لو كان خارج الجزء المرئي.
    expect(find.text('📌 مركزك الحالي'), findsOneWidget);
    expect(find.text('لاعب 8 (أنت)'), findsWidgets);
    // سهم الصعود +٣.
    expect(find.byIcon(Icons.arrow_upward), findsWidgets);
    expect(find.bySemanticsLabel('صعد ٣ مراكز'), findsWidgets);
  });

  testWidgets('no callbacks means action buttons are disabled',
      (tester) async {
    await tester.pumpWidget(_host(SocialHubScreen(
      now: now,
      quality: LifeQuality.still,
      friends: const [SocialFriend(id: 'f1', name: 'سارة')],
    )));
    await tester.pump();
    final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'هدية'));
    expect(button.onPressed, isNull);
  });
}
