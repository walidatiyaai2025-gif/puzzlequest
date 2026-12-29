import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/core/piece_sync_policy.dart';

void main() {
  const policy = PieceSyncPolicy();

  test('backoff grows exponentially, is jittered, and caps at 30s', () {
    final first = policy.retryDelay(consecutiveFailures: 1, jitter: 0);
    final second = policy.retryDelay(consecutiveFailures: 2, jitter: 0);
    final capped = policy.retryDelay(consecutiveFailures: 20, jitter: 0.999);
    expect(first, const Duration(milliseconds: 500));
    expect(second, const Duration(milliseconds: 1000));
    expect(capped.inMilliseconds, lessThanOrEqualTo(30000));
    expect(capped.inMilliseconds, greaterThan(15000));
    // Jitter spreads retries instead of synchronizing them.
    expect(policy.retryDelay(consecutiveFailures: 3, jitter: 0),
        isNot(policy.retryDelay(consecutiveFailures: 3, jitter: 0.9)));
  });

  test('Retry-After is a floor, never shortened by backoff', () {
    expect(
        policy.retryDelay(
            consecutiveFailures: 1, jitter: 0, retryAfterSeconds: 60),
        const Duration(seconds: 60));
    expect(policy.retryAfterSeconds('45'), 45);
    expect(policy.retryAfterSeconds('Wed, 21 Oct 2015 07:28:00 GMT'), isNull);
    expect(policy.retryAfterSeconds(null), isNull);
  });

  test('failure classification separates transient, deferred, auth', () {
    expect(policy.classify(status: 0), PieceSyncFailureKind.transient);
    expect(policy.classify(status: 503), PieceSyncFailureKind.transient);
    expect(policy.classify(status: 429), PieceSyncFailureKind.transient);
    expect(policy.classify(status: 409, code: 'attempt_not_playing'),
        PieceSyncFailureKind.deferred);
    expect(policy.classify(status: 499), PieceSyncFailureKind.deferred);
    expect(policy.classify(status: 401), PieceSyncFailureKind.auth);
    expect(policy.classify(status: 422, code: 'invalid_snap'),
        PieceSyncFailureKind.permanent);
  });

  test('manual retry stays hidden during normal and fresh sync', () {
    bool show({
      int failures = 0,
      Duration? age,
      bool offline = false,
      PieceSyncFailureKind? kind = PieceSyncFailureKind.transient,
      bool pending = true,
    }) =>
        policy.showManualRetry(
          hasPendingEvents: pending,
          consecutiveFailures: failures,
          failureStreakAge: age,
          confirmedOffline: offline,
          lastFailureKind: kind,
        );
    // Queued/in-flight with no failure: never a button.
    expect(show(), isFalse);
    // First transient failures: silent auto-retry owns them.
    expect(show(failures: 1, age: const Duration(seconds: 2)), isFalse);
    expect(show(failures: 4, age: const Duration(seconds: 20)), isFalse);
    // Paused/deferred and auth states never blame the player.
    expect(show(failures: 9, kind: PieceSyncFailureKind.deferred), isFalse);
    expect(show(failures: 9, kind: PieceSyncFailureKind.auth), isFalse);
    // Persistent failure, confirmed offline, or permanent failure: show.
    expect(show(failures: 5), isTrue);
    expect(show(failures: 2, age: const Duration(seconds: 46)), isTrue);
    expect(show(failures: 2, offline: true), isTrue);
    expect(show(failures: 1, kind: PieceSyncFailureKind.permanent), isTrue);
    // Nothing pending: nothing to retry.
    expect(show(failures: 9, pending: false), isFalse);
  });
}
