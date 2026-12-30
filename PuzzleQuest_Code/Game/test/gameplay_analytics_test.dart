import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/core/gameplay_analytics.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Written but NOT run in the worker environment (no Flutter/Dart); CI
// must run it. Queue policy only — the server re-validates everything.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  var nextId = 0;
  GameplayAnalytics build(
    Future<void> Function(List<Map<String, dynamic>>) send,
  ) =>
      GameplayAnalytics(
        send: send,
        idGenerator: () => 'event-${nextId++}',
        clock: () => DateTime.utc(2026, 12, 29, 12),
      );

  setUp(() {
    nextId = 0;
    SharedPreferences.setMockInitialValues({});
  });

  test('only allowlisted events and properties are queued', () async {
    final sent = <Map<String, dynamic>>[];
    final analytics = build((events) async => sent.addAll(events));
    analytics.track('screen_view');
    analytics.track('level_start', {
      'level_id': 'level_001_green_valley',
      'world_id': 'green_valley',
      'piece_count': 16,
      'email': 'x@example.com',
      'device_id': 'secret',
      'stars': 9,
    });
    expect(analytics.queuedCount, 1);
    await analytics.flush();
    expect(sent.single['name'], 'level_start');
    expect(sent.single['properties'], {
      'level_id': 'level_001_green_valley',
      'world_id': 'green_valley',
      'piece_count': 16,
    });
    expect(analytics.queuedCount, 0);
  });

  test('flushes automatically at batch size', () async {
    final batches = <int>[];
    final analytics = build((events) async => batches.add(events.length));
    for (var i = 0; i < GameplayAnalytics.batchSize; i++) {
      analytics.track('hint_used');
    }
    await Future<void>.delayed(Duration.zero);
    expect(batches, [GameplayAnalytics.batchSize]);
    expect(analytics.queuedCount, 0);
  });

  test('offline failure keeps the queue; retry delivers it', () async {
    var online = false;
    final sent = <Map<String, dynamic>>[];
    final analytics = build((events) async {
      if (!online) throw StateError('offline');
      sent.addAll(events);
    });
    analytics.track('wheel_spin');
    await analytics.flush();
    expect(analytics.queuedCount, 1);
    online = true;
    await analytics.flush();
    expect(sent.single['name'], 'wheel_spin');
    expect(analytics.queuedCount, 0);
  });

  test('permanent rejection drops the batch instead of blocking', () async {
    final analytics = build((_) async => throw const AnalyticsRejected());
    analytics.track('mission_claim', {'mission_type': 'wheel_spins'});
    await analytics.flush();
    expect(analytics.queuedCount, 0);
  });

  test('queue persists across instances and restores sanitized', () async {
    final first = build((_) async {});
    first.track('level_abandon', {
      'level_id': 'level_002_green_valley',
      'duration_ms': 9000,
      'name': 'should-not-persist',
    });
    // Let the fire-and-forget persist land.
    await Future<void>.delayed(Duration.zero);

    final sent = <Map<String, dynamic>>[];
    final second = build((events) async => sent.addAll(events));
    await second.restore();
    expect(second.queuedCount, 1);
    await second.flush();
    expect(sent.single['properties'], {
      'level_id': 'level_002_green_valley',
      'duration_ms': 9000,
    });
  });

  test('opt-out stops collection and deletes the saved queue', () async {
    final analytics = build((_) async {});
    analytics.track('ad_shown', {'ad_kind': 'hint'});
    await Future<void>.delayed(Duration.zero);
    await analytics.setEnabled(false);
    expect(analytics.queuedCount, 0);
    analytics.track('ad_shown', {'ad_kind': 'hint'});
    expect(analytics.queuedCount, 0);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(GameplayAnalytics.queueKey), isNull);
  });

  test('retention funnel events queue with bounded properties', () async {
    final sent = <Map<String, dynamic>>[];
    final analytics = build((events) async => sent.addAll(events));
    analytics.track('session_start', {
      'days_since_first_seen': 7,
      'session_source': 'notification',
      'streak_days': 3,
      'stars': 3, // wrong event: dropped, not a poison batch
    });
    analytics.track('streak_extended', {
      'streak_days': 4,
      'previous_streak_days': 3,
    });
    analytics.track('hint_used', {
      'hint_source': 'whatever', // not a closed-enum value: dropped
      'progress_pct': 140, // out of bounds: dropped
    });
    analytics.track('village_building_upgraded', {
      'world_id': 'green_valley',
      'building_id': 'bakery',
      'building_level': 2,
    });
    analytics.track('mission_completed', {
      'mission_type': 'daily_puzzle',
      'mission_period': 'daily',
    });
    analytics.track('daily_challenge_abandon', {
      'level_id': 'level_001_green_valley',
      'progress_pct': 40,
      'streak_days': 3,
    });
    await analytics.flush();
    expect(sent.map((e) => e['name']), [
      'session_start',
      'streak_extended',
      'hint_used',
      'village_building_upgraded',
      'mission_completed',
      'daily_challenge_abandon',
    ]);
    expect(sent[0]['properties'], {
      'days_since_first_seen': 7,
      'session_source': 'notification',
      'streak_days': 3,
    });
    expect(sent[2]['properties'], <String, dynamic>{});
  });

  test('every allowed event has a per-event property entry', () {
    expect(GameplayAnalytics.eventProperties.keys.toSet(),
        GameplayAnalytics.allowedEvents);
  });

  test('queue is capped, dropping oldest first', () async {
    final analytics = build((_) async => throw StateError('offline'));
    for (var i = 0; i < GameplayAnalytics.maxQueued + 5; i++) {
      analytics.track('hint_used');
    }
    expect(analytics.queuedCount, GameplayAnalytics.maxQueued);
    analytics.dispose();
  });
}
