import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/haptics_defaults.dart';
import 'haptic_pattern.dart';

/// PuzzleQuest haptics service (mega wave, worker 1/10).
///
/// Playback ladder, best first — no new pubspec dependencies:
/// 1. First-party `puzzlequest/haptics` platform channel (Android
///    `VibrationEffect` waveform with per-pulse amplitude, iOS CoreHaptics
///    transient events). The native handlers ship as NEW files in
///    `native/` next to this file; the integrator registers them in
///    MainActivity/AppDelegate (see docs/18_MEGA_HAPTICS_AR.md).
/// 2. Flutter `HapticFeedback` impacts, one per pulse, intensity-mapped
///    (selection/light/medium/heavy) with the authored gaps preserved.
///    This is what runs until the native handlers are wired, and on any
///    device where the channel is missing.
/// 3. `SystemSound` click/alert if even that throws (desktop/web/test).
///
/// Every failure is swallowed: a missing motor must never break gameplay,
/// and haptics never touch server-authoritative state.
///
/// Settings reuse the existing session keys so the current settings screen
/// keeps working: `puzzlequest.haptics_enabled` (toggle) and
/// `puzzlequest.reduce_motion` (softening). Intensity is new:
/// `puzzlequest.haptics_intensity` (double 0..1, default 0.6 —
/// canonical value in `core/haptics_defaults.dart`, shared with the
/// settings feature; do not re-declare it here).

/// Sends one pattern to the native handler. Returns true when handled.
/// Injectable for tests; the default talks to `puzzlequest/haptics`.
typedef HapticNativeInvoker = Future<bool> Function(HapticPattern pattern);

/// Plays one fallback pulse (default: intensity-mapped [HapticFeedback]).
typedef HapticPulsePlayer = Future<void> Function(HapticPulse pulse);

class HapticsService extends ChangeNotifier {
  HapticsService({
    HapticNativeInvoker? nativeInvoker,
    HapticPulsePlayer? pulsePlayer,
    Future<void> Function(HapticEvent event)? soundFallback,
    int Function()? nowMs,
    Future<void> Function(Duration duration)? delay,
  })  : _nativeInvoker = nativeInvoker ?? _channelInvoker,
        _pulsePlayer = pulsePlayer ?? _defaultPulsePlayer,
        _soundFallback = soundFallback ?? _defaultSoundFallback,
        _nowMs = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch),
        _delay = delay ?? Future<void>.delayed;

  static final HapticsService instance = HapticsService();

  static const MethodChannel _channel = MethodChannel('puzzlequest/haptics');

  // SharedPreferences keys + defaults: single source of truth in
  // core/haptics_defaults.dart (polish wave unification).
  static const String enabledKey = PqHapticsDefaults.enabledKey;
  static const String reduceMotionKey = PqHapticsDefaults.reduceMotionKey;
  static const String intensityKey = PqHapticsDefaults.intensityKey;

  final HapticNativeInvoker _nativeInvoker;
  final HapticPulsePlayer _pulsePlayer;
  final Future<void> Function(HapticEvent event) _soundFallback;
  final int Function() _nowMs;
  final Future<void> Function(Duration duration) _delay;

  final HapticsGate _gate = HapticsGate();
  final ComboTracker comboTracker = ComboTracker();
  final NearSnapTracker nearSnapTracker = NearSnapTracker();
  final WheelTickTracker wheelTickTracker = WheelTickTracker();

  bool _enabled = PqHapticsDefaults.enabled;
  double _intensity = PqHapticsDefaults.intensity;
  bool _reducedMotion = PqHapticsDefaults.reducedMotion;
  bool _nativeAvailable = true;
  int _generation = 0;

  bool get enabled => _enabled;
  double get intensity => _intensity;
  bool get reducedMotion => _reducedMotion;

  /// False after the native channel proved missing; fallback takes over
  /// permanently for the session instead of retrying every buzz.
  @visibleForTesting
  bool get nativeAvailable => _nativeAvailable;

  @visibleForTesting
  int get droppedCount => _gate.droppedCount;

  // ---------------------------------------------------------------- settings

  /// Load persisted settings. Safe to call repeatedly; call once at app
  /// start (integrator hook in main.dart / session load).
  Future<void> loadSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _enabled = prefs.getBool(enabledKey) ?? PqHapticsDefaults.enabled;
      _reducedMotion =
          prefs.getBool(reduceMotionKey) ?? PqHapticsDefaults.reducedMotion;
      _intensity =
          PqHapticsDefaults.normalizeIntensity(prefs.getDouble(intensityKey));
      notifyListeners();
    } catch (_) {
      // Defaults stay; haptics must never block startup.
    }
  }

  /// Mirror live session settings without persisting (PuzzleSession already
  /// persists `hapticsEnabled` / `reduceMotion`). Integrator calls this
  /// wherever the session applies audio settings.
  void applySessionSettings({required bool enabled, required bool reducedMotion}) {
    if (_enabled == enabled && _reducedMotion == reducedMotion) return;
    _enabled = enabled;
    _reducedMotion = reducedMotion;
    if (!enabled) _generation++; // cancel any in-flight fallback pattern
    notifyListeners();
  }

  Future<void> setEnabled(bool value) async {
    _enabled = value;
    if (!value) _generation++;
    notifyListeners();
    try {
      await (await SharedPreferences.getInstance()).setBool(enabledKey, value);
    } catch (_) {}
  }

  /// Intensity slider: pass `persist: false` while dragging, persist on
  /// release — same convention as the music/SFX volume sliders.
  Future<void> setIntensity(double value, {bool persist = true}) async {
    _intensity =
        value.isFinite ? value.clamp(0.0, 1.0).toDouble() : _intensity;
    notifyListeners();
    if (!persist) return;
    try {
      await (await SharedPreferences.getInstance())
          .setDouble(intensityKey, _intensity);
    } catch (_) {}
  }

  Future<void> setReducedMotion(bool value) async {
    _reducedMotion = value;
    notifyListeners();
    try {
      await (await SharedPreferences.getInstance())
          .setBool(reduceMotionKey, value);
    } catch (_) {}
  }

  // ------------------------------------------------------------------- play

  /// Play [event]. Returns true when a buzz was actually emitted, false
  /// when disabled / softened away / coalesced by the gate. Never throws.
  Future<bool> play(
    HapticEvent event, {
    int comboLevel = 0,
    int stars = 0,
    bool bigPrize = false,
  }) async {
    final pattern = HapticsPolicy.resolve(
      event,
      enabled: _enabled,
      userIntensity: _intensity,
      reducedMotion: _reducedMotion,
      comboLevel: comboLevel,
      stars: stars,
      bigPrize: bigPrize,
    );
    if (pattern == null) return false;
    if (_gate.decide(pattern, _nowMs()) != GateDecision.play) return false;
    final generation = ++_generation;
    try {
      if (_nativeAvailable && await _nativeInvoker(pattern)) return true;
    } catch (_) {
      _nativeAvailable = false;
    }
    // Fallback ladder: per-pulse HapticFeedback, then SystemSound.
    try {
      for (final pulse in pattern.pulses) {
        if (generation != _generation || !_enabled) return true;
        if (pulse.delayBeforeMs > 0) {
          await _delay(Duration(milliseconds: pulse.delayBeforeMs));
        }
        if (generation != _generation || !_enabled) return true;
        await _pulsePlayer(pulse);
        if (pulse.durationMs > 0) {
          await _delay(Duration(milliseconds: pulse.durationMs));
        }
      }
      return true;
    } catch (_) {
      try {
        await _soundFallback(event);
      } catch (_) {}
      return true;
    }
  }

  // ------------------------------------------------------- moment shortcuts
  // One-liners for integrator hook points (see docs/18_MEGA_HAPTICS_AR.md).

  /// THE failure buzz: piece did not land in its place. Also breaks combo.
  Future<bool> wrongPlacement() {
    comboTracker.registerWrong();
    nearSnapTracker.reset();
    return play(HapticEvent.wrongPlacement);
  }

  /// Correct snap; escalates to a combo buzz from the 2nd chained piece.
  Future<bool> correctSnap() {
    final level = comboTracker.registerCorrect(_nowMs());
    nearSnapTracker.reset();
    if (level >= 2) return play(HapticEvent.combo, comboLevel: level);
    return play(HapticEvent.correctSnap);
  }

  /// Feed drag distance each move; buzzes once on entering the magnet band.
  Future<bool> nearSnap({required double distance, required double threshold}) {
    if (!nearSnapTracker.update(distance: distance, threshold: threshold)) {
      return Future<bool>.value(false);
    }
    return play(HapticEvent.nearSnapMagnet);
  }

  Future<bool> dragPickup() => play(HapticEvent.dragPickup);
  Future<bool> dragDrop() {
    nearSnapTracker.reset();
    return play(HapticEvent.dragDrop);
  }

  Future<bool> goldenPiece() => play(HapticEvent.goldenPiece);
  Future<bool> sectionComplete() => play(HapticEvent.sectionComplete);
  Future<bool> winStars(int stars) => play(HapticEvent.winStars, stars: stars);

  /// Feed the wheel angle from its animation listener; ticks per segment.
  Future<bool> wheelAngle(
      {required double angleRadians, required int segmentCount}) {
    if (!wheelTickTracker.update(
        angleRadians: angleRadians, segmentCount: segmentCount)) {
      return Future<bool>.value(false);
    }
    return play(HapticEvent.wheelTick);
  }

  Future<bool> wheelPrize({bool bigPrize = false}) {
    wheelTickTracker.reset();
    return play(HapticEvent.wheelPrize, bigPrize: bigPrize);
  }

  Future<bool> buttonTap() => play(HapticEvent.buttonTap);
  Future<bool> errorShake() => play(HapticEvent.errorShake);
  Future<bool> dailyChallengeStart() =>
      play(HapticEvent.dailyChallengeStart);
  Future<bool> dailyChallengeComplete() =>
      play(HapticEvent.dailyChallengeComplete);
  Future<bool> giftReceive() => play(HapticEvent.giftReceive);
  Future<bool> leaguePromotion() => play(HapticEvent.leaguePromotion);
  Future<bool> purchaseSuccess() => play(HapticEvent.purchaseSuccess);
  Future<bool> purchaseFailure() => play(HapticEvent.purchaseFailure);

  // -------------------------------------------------------------- backends

  static Future<bool> _channelInvoker(HapticPattern pattern) async {
    final handled = await _channel.invokeMethod<bool>('playPattern', {
      'event': pattern.event.name,
      'pulses': pattern.pulses.map((p) => p.toChannelMap()).toList(),
    });
    return handled ?? false;
  }

  static Future<void> _defaultPulsePlayer(HapticPulse pulse) {
    final i = pulse.intensity;
    if (i >= 0.8) return HapticFeedback.heavyImpact();
    if (i >= 0.55) return HapticFeedback.mediumImpact();
    if (i >= 0.35) return HapticFeedback.lightImpact();
    return HapticFeedback.selectionClick();
  }

  static Future<void> _defaultSoundFallback(HapticEvent event) {
    final alert = event == HapticEvent.wrongPlacement ||
        event == HapticEvent.errorShake ||
        event == HapticEvent.purchaseFailure;
    return SystemSound.play(
        alert ? SystemSoundType.alert : SystemSoundType.click);
  }
}
