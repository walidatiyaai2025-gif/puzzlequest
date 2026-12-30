import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/features/profile/profile.dart';

Widget host(Widget child) {
  return MaterialApp(
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );
}

void main() {
  testWidgets('avatar shows initials and level chip', (tester) async {
    await tester.pumpWidget(
      host(
        const ProfileAvatar(
          initials: 'و',
          level: 12,
          levelProgress: 0.5,
          frame: AvatarFrameStyle.royalCrown,
        ),
      ),
    );
    expect(find.text('و'), findsOneWidget);
    expect(find.text('مستوى 12'), findsOneWidget);
  });

  testWidgets('every frame style paints without error', (tester) async {
    for (final style in AvatarFrameStyle.values) {
      await tester.pumpWidget(
        host(ProfileAvatar(initials: 'ب', frame: style, level: 3)),
      );
      expect(tester.takeException(), isNull, reason: '$style');
    }
  });

  testWidgets('frame picker selects unlocked, reports locked separately',
      (tester) async {
    AvatarFrameOption? selected;
    AvatarFrameOption? lockedTapped;
    await tester.pumpWidget(
      host(
        AvatarFramePicker(
          frames: const [
            AvatarFrameOption(
              style: AvatarFrameStyle.classicGold,
              name: 'الذهبي',
            ),
            AvatarFrameOption(
              style: AvatarFrameStyle.royalCrown,
              name: 'الملكي',
              unlocked: false,
              unlockHint: 'يُفتح عند المستوى ٢٠',
            ),
          ],
          selected: AvatarFrameStyle.classicGold,
          initials: 'ب',
          onSelected: (option) => selected = option,
          onLockedTap: (option) => lockedTapped = option,
        ),
      ),
    );

    await tester.tap(find.text('الملكي'));
    await tester.pump();
    expect(selected, isNull);
    expect(lockedTapped?.style, AvatarFrameStyle.royalCrown);

    await tester.tap(find.text('الذهبي'));
    await tester.pump();
    expect(selected?.style, AvatarFrameStyle.classicGold);
  });

  testWidgets('stats dashboard animates to final values', (tester) async {
    await tester.pumpWidget(
      host(
        const StatsDashboard(
          stats: PlayerStats(
            puzzlesSolved: 148,
            totalStars: 402,
            bestTime: Duration(minutes: 1, seconds: 37),
            streakDays: 9,
            accuracy: 0.87,
            perfectSolves: 36,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 1000));
    expect(find.text('148'), findsOneWidget);
    expect(find.text('402'), findsOneWidget);
    expect(find.text('1:37'), findsOneWidget);
    expect(find.text('87٪'), findsOneWidget);
    expect(find.text('لغز مكتمل'), findsOneWidget);
  });

  testWidgets('achievements: claim button only for claim-ready, callback only',
      (tester) async {
    ProfileAchievement? claimed;
    final data = ProfileData.sample();
    await tester.pumpWidget(
      host(
        AchievementsGrid(
          achievements: data.achievements,
          onClaim: (a) => claimed = a,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    // Exactly one claim-ready achievement in the sample data.
    expect(find.text('استلم'), findsOneWidget);
    expect(find.text('تم الاستلام'), findsOneWidget);
    expect(find.text('9 / 14'), findsOneWidget);

    await tester.tap(find.text('استلم'));
    await tester.pump();
    expect(claimed?.id, 'star_collector');
    // The widget must not mutate/grant anything by itself.
    expect(data.achievements[1].state, AchievementState.claimReady);
  });

  testWidgets('badge detail sheet shows reward and forwards claim',
      (tester) async {
    var claims = 0;
    final achievement = ProfileData.sample().achievements[1];
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => FilledButton(
            onPressed: () => showBadgeDetailSheet(
              context,
              achievement: achievement,
              onClaim: (_) => claims++,
            ),
            child: const Text('افتح'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('افتح'));
    await tester.pumpAndSettle();
    expect(find.text('جامع النجوم'), findsOneWidget);
    expect(find.textContaining('المكافأة:'), findsOneWidget);

    await tester.tap(find.text('استلم المكافأة'));
    await tester.pumpAndSettle();
    expect(claims, 1);
  });

  testWidgets('collection album shows world, progress and locked silhouette',
      (tester) async {
    CollectionSticker? tapped;
    await tester.pumpWidget(
      host(
        CollectionAlbum(
          pages: ProfileData.sample().collectionPages,
          onStickerTap: (_, sticker) => tapped = sticker,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('الوادي الأخضر'), findsOneWidget);
    expect(find.text('2 / 3'), findsOneWidget);
    expect(find.text('شجرة الوادي'), findsOneWidget);
    expect(find.text('؟؟؟'), findsOneWidget); // locked castle silhouette
    expect(find.text('×3'), findsOneWidget); // duplicate copies chip

    await tester.tap(find.text('؟؟؟'));
    await tester.pump();
    expect(tapped?.id, 'valley_castle');
  });

  testWidgets('share card renders summary content', (tester) async {
    await tester.pumpWidget(
      host(ProfileShareCard(data: ProfileData.sample())),
    );
    expect(find.text('بطل الألغاز'), findsOneWidget);
    expect(find.text('سيد الوادي الأخضر'), findsOneWidget);
    expect(find.text('402'), findsOneWidget);
    expect(find.textContaining('جمعت 3 من 5'), findsOneWidget);
  });

  testWidgets('profile screen assembles all sections (RTL Arabic)',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: ProfileScreen(data: ProfileData.sample())),
    );
    await tester.pump(const Duration(milliseconds: 1000));
    expect(find.text('ملفي الشخصي'), findsOneWidget);
    expect(find.text('بطل الألغاز'), findsOneWidget);
    expect(find.text('إحصائياتي'), findsOneWidget);
    expect(find.text('لديك مكافأة إنجاز جاهزة للاستلام!'), findsOneWidget);

    // Scroll to the lower sections.
    await tester.scrollUntilVisible(
      find.text('ألبوم الملصقات'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('ألبوم الملصقات'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty states render instead of crashing', (tester) async {
    await tester.pumpWidget(
      host(
        const Column(
          children: [
            AchievementsGrid(achievements: []),
            CollectionAlbum(pages: []),
            StatsDashboard(stats: PlayerStats(), animate: false),
          ],
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('لا إنجازات بعد'), findsOneWidget);
    expect(find.textContaining('ألبوم الملصقات فارغ'), findsOneWidget);
    expect(find.text('—'), findsOneWidget); // no best time yet
  });
}
