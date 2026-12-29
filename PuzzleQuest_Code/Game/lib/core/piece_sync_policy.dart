import 'dart:math' as math;

/// Pure decision logic for piece-placement sync (wave 2).
///
/// Placement is optimistic and durable locally first (PlacementJournal);
/// this policy only decides *when* the queued events are sent, how failures
/// are retried silently, and when a manual retry affordance may appear.
/// It never decides rewards, wallet, or completion: the server does.
enum PieceSyncFailureKind {
  /// Network drop, timeout, 429, or 5xx: retry silently with backoff.
  transient,

  /// Server state temporarily rejects placement sync (attempt paused,
  /// challenge not started/finished, clock expired). The queued events are
  /// still valid; wait for the state to change instead of hammering or
  /// blaming the player with a manual retry button.
  deferred,

  /// 401/403: retrying with the same credentials cannot succeed. Stop
  /// auto-retry until the session is re-authenticated/recovered.
  auth,

  /// Any other 4xx (validation/conflict): auto-retry will not fix it, but
  /// the local journal is preserved untouched for recovery/support.
  permanent,
}

class PieceSyncPolicy {
  const PieceSyncPolicy();

  /// Quiet period after a placement before sending, so a burst of pieces
  /// coalesces into one request instead of one POST per piece.
  static const Duration coalesceDelay = Duration(milliseconds: 700);

  /// Upper bound on coalescing: even during continuous placement the first
  /// unsynced event is sent within this window.
  static const Duration coalesceMaxWait = Duration(milliseconds: 2500);

  static const Duration backoffBase = Duration(seconds: 1);
  static const Duration backoffCap = Duration(seconds: 30);

  /// Manual retry is a last resort: only after this many consecutive
  /// transient failures, or a failure streak this old, or a confirmed
  /// offline state with repeated failures, or a permanent failure.
  static const int manualRetryMinFailures = 5;
  static const Duration manualRetryMinStreak = Duration(seconds: 45);
  static const int manualRetryOfflineFailures = 2;

  /// Exponential backoff with full jitter: delay in
  /// [base/2, min(cap, base * 2^(failures-1))] scaled by [jitter] in [0,1).
  /// A server-provided Retry-After ([retryAfterSeconds]) is a floor.
  Duration retryDelay({
    required int consecutiveFailures,
    required double jitter,
    int? retryAfterSeconds,
  }) {
    final failures = math.max(1, consecutiveFailures);
    final shift = math.min(failures - 1, 10);
    final ceilingMs = math.min(
      backoffCap.inMilliseconds,
      backoffBase.inMilliseconds * (1 << shift),
    );
    final j = jitter.isFinite ? jitter.clamp(0.0, 0.999999).toDouble() : 0.0;
    var ms = (ceilingMs * (0.5 + 0.5 * j)).round();
    if (retryAfterSeconds != null && retryAfterSeconds > 0) {
      ms = math.max(ms, retryAfterSeconds * 1000);
    }
    return Duration(milliseconds: ms);
  }

  PieceSyncFailureKind classify({required int status, String? code}) {
    if (status == 401 || status == 403) return PieceSyncFailureKind.auth;
    if (status == 0 || status == 408 || status == 429 || status >= 500) {
      return PieceSyncFailureKind.transient;
    }
    if (status == 409 &&
        const {
          'attempt_not_playing',
          'challenge_waiting_for_both_players',
          'challenge_already_finished',
          'attempt_timed_out',
          'offline_ticket_expired',
        }.contains(code)) {
      return PieceSyncFailureKind.deferred;
    }
    // Session-changed/closed (499) is not a sync failure at all; treat as
    // deferred so it never counts toward the manual-retry streak.
    if (status == 499) return PieceSyncFailureKind.deferred;
    return PieceSyncFailureKind.permanent;
  }

  /// Whether the manual "Retry Piece Sync" button may be shown. Normal
  /// in-flight sync, a fresh failure, and deferred (paused) states must
  /// never surface it; silent auto-retry owns those cases.
  bool showManualRetry({
    required bool hasPendingEvents,
    required int consecutiveFailures,
    required Duration? failureStreakAge,
    required bool confirmedOffline,
    required PieceSyncFailureKind? lastFailureKind,
  }) {
    if (!hasPendingEvents || consecutiveFailures <= 0) return false;
    if (lastFailureKind == PieceSyncFailureKind.permanent) return true;
    if (lastFailureKind == PieceSyncFailureKind.deferred ||
        lastFailureKind == PieceSyncFailureKind.auth) {
      return false;
    }
    if (confirmedOffline &&
        consecutiveFailures >= manualRetryOfflineFailures) {
      return true;
    }
    if (consecutiveFailures >= manualRetryMinFailures) return true;
    if (failureStreakAge != null && failureStreakAge >= manualRetryMinStreak) {
      return true;
    }
    return false;
  }

  /// Parse a Retry-After payload value (seconds form; HTTP-date values are
  /// handled by the read coordinator in api.dart and arrive non-numeric).
  int? retryAfterSeconds(Object? raw) {
    if (raw is num) return raw > 0 ? raw.ceil() : null;
    final parsed = int.tryParse('${raw ?? ''}'.trim());
    return (parsed != null && parsed > 0) ? parsed : null;
  }
}
