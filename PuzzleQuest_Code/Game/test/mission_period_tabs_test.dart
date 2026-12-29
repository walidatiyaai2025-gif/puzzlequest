import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:puzzlequest_game/core/api.dart';
import 'package:puzzlequest_game/core/session.dart';
import 'package:puzzlequest_game/core/theme.dart';
import 'package:puzzlequest_game/screens/screens.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
        (call) async => null);
  });

  testWidgets('missions panel splits daily/weekly tabs in Arabic RTL',
      (tester) async {
    Map<String, dynamic> mission(String id, String period, String type,
            String ar, String en, int progress, int target,
            {bool eligible = false, bool claimed = false}) =>
        {
          'id': id, 'period': period, 'type': type,
          'name': {'ar': ar, 'en': en},
          'progress': progress, 'target': target,
          'eligible': eligible, 'claimed': claimed, 'reward_coins': 50,
        };
    final api = ApiClient(client: MockClient((req) async {
      if (req.url.path.endsWith('/missions')) {
        return http.Response(jsonEncode({'missions': [
          mission('daily_coin_collector', 'daily', 'coins_earned',
              'اجمع العملات', 'Coin Collector', 200, 200, eligible: true),
          mission('daily_wheel_spinner', 'daily', 'wheel_spins',
              'أدر عجلة الحظ', 'Wheel Spinner', 0, 1),
          mission('weekly_builder', 'weekly', 'building_upgrades',
              'بنّاء القرية', 'Village Architect', 3, 3,
              eligible: true, claimed: true),
        ], 'events': []}), 200,
            headers: const {'content-type': 'application/json; charset=utf-8'});
      }
      return http.Response('{}', 200);
    }))..token = 'test-token';
    final session = PuzzleSession(client: api)
      ..arabic = true
      ..offline = true
      ..player = {'name': 'Reviewer', 'wallet': {'coins': 0, 'hints': 0}};
    try {
      await tester.runAsync(() => session.fetch('missions', 'missions'));
      await tester.pumpWidget(MaterialApp(
        theme: puzzleTheme(false),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: ScreenPage(session: session, id: 8))));
      await tester.pump(const Duration(milliseconds: 300));

      // Daily tab is the default: daily missions visible, weekly hidden.
      expect(find.text('يومية'), findsOneWidget);
      expect(find.text('أسبوعية'), findsOneWidget);
      expect(find.text('اجمع العملات'), findsOneWidget);
      expect(find.text('أدر عجلة الحظ'), findsOneWidget);
      expect(find.text('بنّاء القرية'), findsNothing);
      // Eligible mission offers claim; ineligible one is locked.
      expect(find.text('تحصيل'), findsOneWidget);
      expect(find.text('مقفل'), findsOneWidget);
      expect(find.text('200 / 200'), findsOneWidget);

      await tester.tap(find.text('أسبوعية'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('بنّاء القرية'), findsOneWidget);
      expect(find.text('اجمع العملات'), findsNothing);
      // Claimed state is shown and not claimable again.
      expect(find.text('تم'), findsOneWidget);
      expect(find.text('تحصيل'), findsNothing);

      await tester.pumpWidget(const SizedBox());
    } finally {
      session.dispose();
    }
  });
}
