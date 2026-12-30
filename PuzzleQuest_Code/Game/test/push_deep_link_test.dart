import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/core/push_service.dart';

void main() {
  group('PushDeepLink.parse', () {
    test('retention payloads route to their allowlisted screens', () {
      final daily = PushDeepLink.parse({
        'screen': 'daily_challenge', 'kind': 'daily_ready',
        'logical_id': 'abc', 'retention_logical_id': '2026-12-29',
        'date_utc': '2026-12-29',
      });
      expect(daily.screen, 'daily_challenge');
      expect(daily.kind, 'daily_ready');
      expect(daily.ids['date_utc'], '2026-12-29');

      final streak = PushDeepLink.parse({
        'screen': 'daily_challenge', 'kind': 'streak_risk',
        'date_utc': '2026-12-29', 'streak_days': '6',
      });
      expect(streak.ids['streak_days'], '6');

      final village = PushDeepLink.parse({
        'screen': 'village', 'kind': 'village_done', 'scene_id': 'scene-1',
      });
      expect(village.screen, 'village');
      expect(village.ids['scene_id'], 'scene-1');
    });

    test('unknown screen or kind/screen mismatch falls back to inbox', () {
      expect(PushDeepLink.parse({'screen': 'admin'}).screen, 'inbox');
      expect(PushDeepLink.parse({}).screen, 'inbox');
      expect(
        PushDeepLink.parse({'screen': 'village', 'kind': 'daily_ready'}).screen,
        'inbox',
      );
      expect(
        PushDeepLink.parse({'screen': 'daily_challenge', 'kind': 'promo'}).screen,
        'inbox',
      );
    });

    test('unsafe id values are dropped, not routed', () {
      final link = PushDeepLink.parse({
        'screen': 'village', 'kind': 'village_done',
        'scene_id': '../../etc/passwd', 'date_utc': '29-12-2026',
        'world_id': 'green_valley',
      });
      expect(link.ids.containsKey('scene_id'), isFalse);
      expect(link.ids.containsKey('date_utc'), isFalse);
      expect(link.ids['world_id'], 'green_valley');
    });
  });

  group('quiet hours / retention foreground policy', () {
    test('quiet window is [22:00, 08:00) local', () {
      expect(PushService.isQuietHour(DateTime(2026, 12, 29, 22)), isTrue);
      expect(PushService.isQuietHour(DateTime(2026, 12, 29, 7, 59)), isTrue);
      expect(PushService.isQuietHour(DateTime(2026, 12, 29, 8)), isFalse);
      expect(PushService.isQuietHour(DateTime(2026, 12, 29, 21, 59)), isFalse);
    });

    test('retention kinds never banner over the foreground game', () async {
      for (final kind in ['daily_ready', 'streak_risk', 'village_done']) {
        expect(PushService.isRetentionKind(kind), isTrue);
        expect(
          await PushService.showForegroundOnAndroid(
            title: 'PuzzleQuest', body: 'x', kind: kind,
            now: DateTime(2026, 12, 29, 12),
          ),
          isFalse,
        );
      }
      expect(PushService.isRetentionKind(null), isFalse);
      expect(PushService.isRetentionKind('invitation'), isFalse);
    });
  });
}
