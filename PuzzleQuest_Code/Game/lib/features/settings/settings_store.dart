import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'settings_keys.dart';
import 'settings_state.dart';

/// Persistence boundary for settings. The app uses
/// [PqSharedPreferencesStore]; tests use an in-memory fake, so the
/// controller logic (clamping, legacy mirroring, reset) is testable
/// without platform channels.
abstract interface class PqSettingsStore {
  Future<Map<String, Object?>> readAll(List<String> keys);
  Future<void> write(String key, Object value);
  Future<void> remove(String key);
}

/// SharedPreferences-backed store — the same pattern `Session` already
/// uses, so both read/write identical keys (see settings_keys.dart).
class PqSharedPreferencesStore implements PqSettingsStore {
  const PqSharedPreferencesStore();

  @override
  Future<Map<String, Object?>> readAll(List<String> keys) async {
    final prefs = await SharedPreferences.getInstance();
    return {for (final key in keys) key: prefs.get(key)};
  }

  @override
  Future<void> write(String key, Object value) async {
    final prefs = await SharedPreferences.getInstance();
    if (value is bool) {
      await prefs.setBool(key, value);
    } else if (value is double) {
      await prefs.setDouble(key, value);
    } else if (value is int) {
      await prefs.setInt(key, value);
    } else if (value is String) {
      await prefs.setString(key, value);
    } else {
      throw ArgumentError.value(value, 'value', 'unsupported setting type');
    }
  }

  @override
  Future<void> remove(String key) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(key);
  }
}

/// Observable settings controller for the redesigned screen.
///
/// Slider drags call the setters with `persist: false` and persist once
/// on release (same convention as `Session.setMusicVolume`), so a drag
/// never spams SharedPreferences. Every setter also fires [onChanged]
/// so the integrator can mirror values into `Session`/audio immediately.
class PqSettingsController extends ChangeNotifier {
  PqSettingsController({
    PqSettingsStore store = const PqSharedPreferencesStore(),
    PqSettingsState initial = const PqSettingsState(),
    this.onChanged,
  })  : _store = store,
        _state = initial;

  final PqSettingsStore _store;

  /// Integrator hook: apply side effects (audio volumes, language,
  /// text scaler, image cache...) whenever the state changes.
  final void Function(PqSettingsState state)? onChanged;

  PqSettingsState _state;
  PqSettingsState get state => _state;

  bool _loaded = false;
  bool get loaded => _loaded;

  Future<void> load() async {
    final values = await _store.readAll(PqSettingsKeys.all);
    _state = PqSettingsState.fromValues(
      readBool: (key) => values[key] is bool ? values[key] as bool : null,
      readDouble: (key) => switch (values[key]) {
        final double v => v,
        final int v => v.toDouble(),
        _ => null,
      },
      readString: (key) =>
          values[key] is String ? values[key] as String : null,
    );
    _unpersisted.clear();
    _loaded = true;
    notifyListeners();
    onChanged?.call(_state);
  }

  /// Keys previewed during a slider drag but not yet persisted.
  final Set<String> _unpersisted = {};

  Future<void> _apply(PqSettingsState next, {bool persist = true}) async {
    final before = _state.toValues();
    final changed = <String>{
      for (final entry in next.toValues().entries)
        if (before[entry.key] != entry.value) entry.key,
    };
    if (changed.isEmpty && _unpersisted.isEmpty) return; // true no-op
    _state = next;
    notifyListeners();
    onChanged?.call(_state);
    if (!persist) {
      _unpersisted.addAll(changed);
      return;
    }
    // Write what changed plus anything a drag preview left unpersisted
    // (includes legacy mirrors when relevant).
    final values = next.toValues();
    for (final key in {...changed, ..._unpersisted}) {
      await _store.write(key, values[key]!);
    }
    _unpersisted.clear();
  }

  /// Persists the current (possibly drag-previewed) state in full.
  /// Call from a slider's `onChangeEnd` as a belt-and-braces flush.
  Future<void> persist() async {
    for (final entry in _state.toValues().entries) {
      await _store.write(entry.key, entry.value);
    }
    _unpersisted.clear();
  }

  Future<void> setLanguage(PqAppLanguage language) =>
      _apply(_state.copyWith(language: language));

  Future<void> setMusicEnabled(bool value) =>
      _apply(_state.copyWith(musicEnabled: value));

  Future<void> setMusicVolume(double value, {bool persist = true}) =>
      _apply(_state.copyWith(musicVolume: value), persist: persist);

  Future<void> setSoundEnabled(bool value) =>
      _apply(_state.copyWith(soundEnabled: value));

  Future<void> setSfxVolume(double value, {bool persist = true}) =>
      _apply(_state.copyWith(sfxVolume: value), persist: persist);

  Future<void> setHapticsEnabled(bool value) =>
      _apply(_state.copyWith(hapticsEnabled: value));

  Future<void> setHapticsIntensity(double value, {bool persist = true}) =>
      _apply(_state.copyWith(hapticsIntensity: value), persist: persist);

  Future<void> setGraphicsQuality(PqGraphicsQuality quality) =>
      _apply(_state.copyWith(graphicsQuality: quality));

  Future<void> setLifeEffectsEnabled(bool value) =>
      _apply(_state.copyWith(lifeEffectsEnabled: value));

  Future<void> setNotificationsEnabled(bool value) =>
      _apply(_state.copyWith(notificationsEnabled: value));

  Future<void> setGuideEnabled(bool value) =>
      _apply(_state.copyWith(guideEnabled: value));

  Future<void> setAnalyticsEnabled(bool value) =>
      _apply(_state.copyWith(analyticsEnabled: value));

  Future<void> setFontScale(double value, {bool persist = true}) =>
      _apply(_state.copyWith(fontScale: value), persist: persist);

  Future<void> setColorblindMarkers(bool value) =>
      _apply(_state.copyWith(colorblindMarkers: value));

  Future<void> setReducedMotion(bool value) =>
      _apply(_state.copyWith(reducedMotion: value));

  Future<void> setHighContrast(bool value) =>
      _apply(_state.copyWith(highContrast: value));

  /// Restores factory defaults and removes every owned key, so the next
  /// load (and the legacy `Session`) sees clean defaults.
  Future<void> resetToDefaults() async {
    _state = const PqSettingsState();
    _unpersisted.clear();
    notifyListeners();
    onChanged?.call(_state);
    for (final key in PqSettingsKeys.all) {
      await _store.remove(key);
    }
  }
}
