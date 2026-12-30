import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

/// Privacy-respecting gameplay analytics queue (wave 3, worker C).
///
/// Only the allowlisted event names below are ever queued, with only the
/// allowlisted scalar properties in [sanitizeProperties] — no names,
/// emails, device ids, advertising ids or free text. The server stamps
/// the existing player account id from the bearer token; this client
/// never sends an identity. Players can opt out in settings: disabling
/// drops the persisted queue immediately and stops all collection.
///
/// Delivery is best-effort and offline-safe: events persist in
/// SharedPreferences, flush in batches on size/interval/app-pause, and
/// each event carries a client UUID so a retried batch deduplicates
/// server-side instead of double-counting. Analytics must never block
/// or break gameplay, so every failure here is swallowed.
class GameplayAnalytics {
  GameplayAnalytics({
    required Future<void> Function(List<Map<String, dynamic>> events) send,
    Future<SharedPreferences> Function()? preferences,
    String Function()? idGenerator,
    DateTime Function()? clock,
  })  : _send = send,
        _preferences = preferences ?? SharedPreferences.getInstance,
        _idGenerator = idGenerator ?? (() => const Uuid().v4()),
        _clock = clock ?? DateTime.now;

  /// Mirror of App\Services\GameplayAnalytics::EVENTS — keep both lists
  /// identical (tools/contracts/test_pq_analytics_contract.py enforces
  /// it). Taxonomy + funnel definitions: docs/qa/PQ_ANALYTICS_TAXONOMY.md.
  static const Set<String> allowedEvents = {
    'session_start',
    'session_end',
    'level_start',
    'level_complete',
    'level_abandon',
    'hint_offered',
    'hint_used',
    'ad_shown',
    'ad_claimed',
    'wheel_spin',
    'mission_completed',
    'mission_claim',
    'daily_challenge_start',
    'daily_challenge_complete',
    'daily_challenge_abandon',
    'streak_extended',
    'streak_broken',
    'village_visited',
    'village_building_upgraded',
  };

  /// Mirror of the server property allowlist
  /// (App\Services\GameplayAnalytics::PROPERTIES). Anything else is
  /// dropped on device before it can leave the phone.
  static const Set<String> _idProperties = {
    'level_id',
    'world_id',
    'ad_kind',
    'mission_type',
    'building_id',
  };
  static const Map<String, (int, int)> _intProperties = {
    'piece_count': (1, 1000),
    'duration_ms': (0, 86400000),
    'stars': (0, 3),
    'progress_pct': (0, 100),
    'streak_days': (0, 3650),
    'previous_streak_days': (0, 3650),
    'building_level': (0, 100),
    'days_since_first_seen': (0, 3650),
  };
  static const Map<String, Set<String>> _enumProperties = {
    'mission_period': {'daily', 'weekly', 'monthly', 'event'},
    'hint_source': {'balance', 'ad', 'coins', 'free'},
    'session_source': {
      'cold_start',
      'resume',
      'notification',
      'deep_link',
      'unknown',
    },
  };

  /// Per-event property allowlist, mirror of the server's
  /// EVENT_PROPERTIES: a known property on the wrong event is dropped
  /// here instead of poisoning the batch with a server 422.
  static const Map<String, Set<String>> eventProperties = {
    'session_start': {'days_since_first_seen', 'session_source', 'streak_days'},
    'session_end': {'duration_ms', 'days_since_first_seen'},
    'level_start': {'level_id', 'world_id', 'piece_count'},
    'level_complete': {
      'level_id',
      'world_id',
      'piece_count',
      'duration_ms',
      'stars',
    },
    'level_abandon': {
      'level_id',
      'world_id',
      'piece_count',
      'duration_ms',
      'progress_pct',
    },
    'hint_offered': {'level_id', 'world_id', 'piece_count', 'hint_source'},
    'hint_used': {
      'level_id',
      'world_id',
      'piece_count',
      'hint_source',
      'progress_pct',
    },
    'ad_shown': {'ad_kind', 'level_id', 'world_id'},
    'ad_claimed': {'ad_kind', 'level_id', 'world_id'},
    'wheel_spin': <String>{},
    'mission_completed': {'mission_type', 'mission_period'},
    'mission_claim': {'mission_type', 'mission_period'},
    'daily_challenge_start': {
      'level_id',
      'world_id',
      'piece_count',
      'streak_days',
    },
    'daily_challenge_complete': {
      'level_id',
      'world_id',
      'piece_count',
      'duration_ms',
      'stars',
      'streak_days',
    },
    'daily_challenge_abandon': {
      'level_id',
      'world_id',
      'piece_count',
      'duration_ms',
      'progress_pct',
      'streak_days',
    },
    'streak_extended': {'streak_days', 'previous_streak_days'},
    'streak_broken': {'streak_days', 'previous_streak_days'},
    'village_visited': {'world_id', 'building_id'},
    'village_building_upgraded': {'world_id', 'building_id', 'building_level'},
  };
  static final RegExp _idPattern =
      RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_-]{0,95}$');

  static const String queueKey = 'puzzlequest.analytics_queue.v1';
  static const int batchSize = 20;
  static const int maxQueued = 500;
  static const Duration flushInterval = Duration(seconds: 60);

  final Future<void> Function(List<Map<String, dynamic>> events) _send;
  final Future<SharedPreferences> Function() _preferences;
  final String Function() _idGenerator;
  final DateTime Function() _clock;

  bool _enabled = true;
  bool get enabled => _enabled;

  final List<Map<String, dynamic>> _queue = [];
  bool _restored = false;
  Future<void>? _flushInFlight;
  Timer? _timer;

  int get queuedCount => _queue.length;

  /// Drop anything outside the allowlists. Pass [event] to also enforce
  /// the per-event allowlist (track/restore always do); without it only
  /// the global property shapes are checked.
  static Map<String, dynamic> sanitizeProperties(
      Map<String, dynamic> properties,
      [String? event]) {
    final allowedForEvent =
        event == null ? null : (eventProperties[event] ?? const <String>{});
    final clean = <String, dynamic>{};
    for (final entry in properties.entries) {
      if (allowedForEvent != null && !allowedForEvent.contains(entry.key)) {
        continue;
      }
      final value = entry.value;
      if (_idProperties.contains(entry.key)) {
        if (value is String && _idPattern.hasMatch(value)) {
          clean[entry.key] = value;
        }
      } else if (_intProperties.containsKey(entry.key)) {
        final (min, max) = _intProperties[entry.key]!;
        if (value is int && value >= min && value <= max) {
          clean[entry.key] = value;
        }
      } else if (_enumProperties.containsKey(entry.key)) {
        if (value is String && _enumProperties[entry.key]!.contains(value)) {
          clean[entry.key] = value;
        }
      }
      // Unknown keys are silently dropped, never sent.
    }
    return clean;
  }

  /// Restore the persisted queue (call once at startup). Events queued
  /// by a previous process flush on the next interval/pause.
  Future<void> restore() async {
    if (_restored) return;
    _restored = true;
    try {
      final prefs = await _preferences();
      final raw = prefs.getString(queueKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      for (final item in decoded) {
        if (item is Map) {
          final event = Map<String, dynamic>.from(item);
          if (allowedEvents.contains(event['name']) &&
              event['id'] is String &&
              event['occurred_at'] is int) {
            event['properties'] = sanitizeProperties(
                event['properties'] is Map
                    ? Map<String, dynamic>.from(event['properties'] as Map)
                    : const {},
                event['name'] as String);
            _queue.add(event);
          }
        }
      }
      _trim();
    } catch (_) {
      // A corrupt queue is discarded, never a startup failure.
      _queue.clear();
    }
  }

  /// Opt-out: disabling clears memory + persisted queue immediately.
  Future<void> setEnabled(bool value) async {
    _enabled = value;
    if (!value) {
      _timer?.cancel();
      _timer = null;
      _queue.clear();
      try {
        final prefs = await _preferences();
        await prefs.remove(queueKey);
      } catch (_) {}
    }
  }

  /// Drop queued events without changing the opt-in choice (logout /
  /// account switch, so events are never attributed to another player).
  Future<void> clear() async {
    _queue.clear();
    try {
      final prefs = await _preferences();
      await prefs.remove(queueKey);
    } catch (_) {}
  }

  void track(String name,
      [Map<String, dynamic> properties = const {}]) {
    if (!_enabled || !allowedEvents.contains(name)) return;
    _queue.add({
      'id': _idGenerator(),
      'name': name,
      'occurred_at': _clock().toUtc().millisecondsSinceEpoch,
      'properties': sanitizeProperties(properties, name),
    });
    _trim();
    unawaited(_persist());
    if (_queue.length >= batchSize) {
      unawaited(flush());
    } else {
      _timer ??= Timer(flushInterval, () {
        _timer = null;
        unawaited(flush());
      });
    }
  }

  void _trim() {
    // Bounded on-device storage: oldest events drop first.
    while (_queue.length > maxQueued) {
      _queue.removeAt(0);
    }
  }

  Future<void> _persist() async {
    try {
      final prefs = await _preferences();
      if (_queue.isEmpty) {
        await prefs.remove(queueKey);
      } else {
        await prefs.setString(queueKey, jsonEncode(_queue));
      }
    } catch (_) {}
  }

  /// Send queued events in batches. Single-flight; a transport failure
  /// keeps the queue for the next attempt (offline-safe). The sender
  /// signals a permanent rejection by throwing [AnalyticsRejected],
  /// which drops that batch so a poison event cannot block the queue.
  Future<void> flush() {
    if (!_enabled || _queue.isEmpty) {
      _timer?.cancel();
      _timer = null;
      return Future.value();
    }
    final inFlight = _flushInFlight;
    if (inFlight != null) return inFlight;
    late final Future<void> task;
    task = _flush().whenComplete(() {
      if (identical(_flushInFlight, task)) _flushInFlight = null;
    });
    _flushInFlight = task;
    return task;
  }

  Future<void> _flush() async {
    while (_enabled && _queue.isNotEmpty) {
      final batch = _queue.take(batchSize).toList();
      try {
        await _send(batch);
      } on AnalyticsRejected {
        // Server refused this batch permanently (e.g. 422): drop it.
      } catch (_) {
        return; // Offline / transient: retry on next flush trigger.
      }
      // Remove exactly what was sent; events tracked meanwhile stay.
      final sentIds = batch.map((e) => e['id']).toSet();
      _queue.removeWhere((e) => sentIds.contains(e['id']));
      await _persist();
    }
    if (_queue.isEmpty) {
      _timer?.cancel();
      _timer = null;
    }
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
  }
}

/// Thrown by the sender when the server permanently rejects a batch.
class AnalyticsRejected implements Exception {
  const AnalyticsRejected();
}
