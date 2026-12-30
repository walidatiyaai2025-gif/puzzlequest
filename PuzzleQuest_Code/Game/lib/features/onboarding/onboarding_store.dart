import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'onboarding_policy.dart';

/// Persistence for onboarding progress + upgraded-Noor tip history.
///
/// Same pattern as the wave-3 guide: one JSON blob per concern in
/// SharedPreferences, best-effort (corrupt/unavailable storage must
/// never break first launch), injectable for tests. This is local
/// presentation state only — no account, reward or progress data.
abstract interface class OnboardingStore {
  Future<OnboardingProgress> loadProgress();
  Future<void> saveProgress(OnboardingProgress progress);
  Future<NoorTipHistory> loadTipHistory();
  Future<void> saveTipHistory(NoorTipHistory history);
}

class SharedPrefsOnboardingStore implements OnboardingStore {
  const SharedPrefsOnboardingStore();

  static const progressKey = 'puzzlequest.onboarding.v1';
  static const tipHistoryKey = 'puzzlequest.noor.tips_v1';

  @override
  Future<OnboardingProgress> loadProgress() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(progressKey);
      if (raw == null) return const OnboardingProgress();
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return OnboardingProgress.fromJson(
            decoded.map((k, v) => MapEntry('$k', v)));
      }
    } catch (_) {
      // Fall through to a fresh first-run progress.
    }
    return const OnboardingProgress();
  }

  @override
  Future<void> saveProgress(OnboardingProgress progress) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(progressKey, jsonEncode(progress.toJson()));
    } catch (_) {
      // Best-effort: the tutorial still works for this session.
    }
  }

  @override
  Future<NoorTipHistory> loadTipHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(tipHistoryKey);
      if (raw == null) return NoorTipHistory();
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return NoorTipHistory.fromJson(
            decoded.map((k, v) => MapEntry('$k', v)));
      }
    } catch (_) {
      // Quiet-fresh history.
    }
    return NoorTipHistory();
  }

  @override
  Future<void> saveTipHistory(NoorTipHistory history) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(tipHistoryKey, jsonEncode(history.toJson()));
    } catch (_) {
      // Best-effort anti-nag state.
    }
  }
}

/// In-memory store for tests and previews.
class MemoryOnboardingStore implements OnboardingStore {
  MemoryOnboardingStore({
    OnboardingProgress progress = const OnboardingProgress(),
    NoorTipHistory? tipHistory,
  })  : _progress = progress,
        _tipHistory = tipHistory ?? NoorTipHistory();

  OnboardingProgress _progress;
  NoorTipHistory _tipHistory;

  OnboardingProgress get progress => _progress;
  NoorTipHistory get tipHistory => _tipHistory;

  @override
  Future<OnboardingProgress> loadProgress() async => _progress;

  @override
  Future<void> saveProgress(OnboardingProgress progress) async {
    _progress = progress;
  }

  @override
  Future<NoorTipHistory> loadTipHistory() async => _tipHistory;

  @override
  Future<void> saveTipHistory(NoorTipHistory history) async {
    _tipHistory = history;
  }
}
