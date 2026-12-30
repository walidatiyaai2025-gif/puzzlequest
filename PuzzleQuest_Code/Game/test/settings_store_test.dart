import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/features/settings/settings_keys.dart';
import 'package:puzzlequest_game/features/settings/settings_state.dart';
import 'package:puzzlequest_game/features/settings/settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeStore implements PqSettingsStore {
  final Map<String, Object?> values = {};
  int writes = 0;

  @override
  Future<Map<String, Object?>> readAll(List<String> keys) async =>
      {for (final key in keys) key: values[key]};

  @override
  Future<void> write(String key, Object value) async {
    writes++;
    values[key] = value;
  }

  @override
  Future<void> remove(String key) async => values.remove(key);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('keys', () {
    test('existing session keys are reused verbatim', () {
      // Must match lib/core/session.dart exactly.
      expect(PqSettingsKeys.arabic, 'puzzlequest.arabic');
      expect(PqSettingsKeys.reduceMotion, 'puzzlequest.reduce_motion');
      expect(PqSettingsKeys.soundEnabled, 'puzzlequest.sound_enabled');
      expect(PqSettingsKeys.musicEnabled, 'puzzlequest.music_enabled');
      expect(PqSettingsKeys.musicVolume, 'puzzlequest.music_volume');
      expect(PqSettingsKeys.sfxVolume, 'puzzlequest.sfx_volume');
      // Worker-1 haptics alignment.
      expect(PqSettingsKeys.hapticsEnabled, 'puzzlequest.haptics_enabled');
      expect(PqSettingsKeys.hapticsIntensity, 'puzzlequest.haptics_intensity');
      expect(PqSettingsKeys.all.toSet().length, PqSettingsKeys.all.length);
    });
  });

  group('state (de)serialization', () {
    test('defaults match the legacy session defaults', () {
      const state = PqSettingsState();
      expect(state.arabic, isTrue);
      expect(state.musicVolume, 0.7);
      expect(state.sfxVolume, 0.9);
      expect(state.hapticsEnabled, isTrue);
      expect(state.graphicsQuality, PqGraphicsQuality.medium);
      expect(state.fontScale, 1.0);
      expect(state.colorblindMarkers, isFalse);
      expect(state.reducedMotion, isFalse);
      expect(state.highContrast, isFalse);
      expect(state.notificationsEnabled, isTrue);
    });

    test('round-trips through the value map incl. legacy mirrors', () {
      const original = PqSettingsState(
        language: PqAppLanguage.english,
        musicEnabled: false,
        musicVolume: 0.25,
        hapticsIntensity: 0.9,
        graphicsQuality: PqGraphicsQuality.low,
        fontScale: 1.4,
        colorblindMarkers: true,
        reducedMotion: true,
        highContrast: true,
        notificationsEnabled: false,
      );
      final values = original.toValues();
      expect(values[PqSettingsKeys.arabic], isFalse);
      expect(values[PqSettingsKeys.lowEndMode], isTrue); // low mirrors legacy
      expect(values[PqSettingsKeys.graphicsQuality], 'low');
      final restored = PqSettingsState.fromValues(
        readBool: (k) => values[k] is bool ? values[k] as bool : null,
        readDouble: (k) => values[k] is double ? values[k] as double : null,
        readString: (k) => values[k] is String ? values[k] as String : null,
      );
      expect(restored, original);
    });

    test('legacy low-end toggle upgrades to low quality; junk falls back',
        () {
      final upgraded = PqSettingsState.fromValues(
        readBool: (k) => k == PqSettingsKeys.lowEndMode ? true : null,
        readDouble: (_) => 42, // out of range -> clamped
        readString: (_) => 'ultra', // unknown -> legacy/default
      );
      expect(upgraded.graphicsQuality, PqGraphicsQuality.low);
      expect(upgraded.musicVolume, 1.0);
      expect(upgraded.fontScale, pqFontScaleMax);
      final fresh = PqSettingsState.fromValues(
        readBool: (_) => null,
        readDouble: (_) => null,
        readString: (_) => null,
      );
      expect(fresh, const PqSettingsState());
    });

    test('copyWith clamps volumes, intensity and font scale', () {
      final state = const PqSettingsState().copyWith(
        musicVolume: 2,
        sfxVolume: -1,
        hapticsIntensity: double.nan,
        fontScale: 0.2,
      );
      expect(state.musicVolume, 1);
      expect(state.sfxVolume, 0);
      expect(state.hapticsIntensity, 0);
      expect(state.fontScale, pqFontScaleMin);
      expect(state.effectiveMusicVolume, 1);
      expect(state.copyWith(musicEnabled: false).effectiveMusicVolume, 0);
    });
  });

  group('controller', () {
    test('load reads persisted values; setters persist only changes',
        () async {
      final store = _FakeStore()
        ..values[PqSettingsKeys.hapticsEnabled] = false
        ..values[PqSettingsKeys.graphicsQuality] = 'high';
      var notifications = 0;
      final controller = PqSettingsController(
        store: store,
        onChanged: (_) => notifications++,
      );
      await controller.load();
      expect(controller.loaded, isTrue);
      expect(controller.state.hapticsEnabled, isFalse);
      expect(controller.state.graphicsQuality, PqGraphicsQuality.high);

      final writesBefore = store.writes;
      await controller.setGraphicsQuality(PqGraphicsQuality.high); // no-op
      expect(store.writes, writesBefore);
      await controller.setGraphicsQuality(PqGraphicsQuality.low);
      expect(store.values[PqSettingsKeys.graphicsQuality], 'low');
      expect(store.values[PqSettingsKeys.lowEndMode], isTrue);
      expect(notifications, greaterThan(1));
    });

    test('slider drag previews without persisting until release', () async {
      final store = _FakeStore();
      final controller = PqSettingsController(store: store);
      await controller.setMusicVolume(0.3, persist: false);
      expect(controller.state.musicVolume, 0.3);
      expect(store.values.containsKey(PqSettingsKeys.musicVolume), isFalse);
      await controller.setMusicVolume(0.3); // release persists
      expect(store.values[PqSettingsKeys.musicVolume], 0.3);
    });

    test('language mirrors to the legacy arabic bool', () async {
      final store = _FakeStore();
      final controller = PqSettingsController(store: store);
      await controller.setLanguage(PqAppLanguage.english);
      expect(store.values[PqSettingsKeys.arabic], isFalse);
      expect(controller.state.arabic, isFalse);
    });

    test('reset restores defaults and removes owned keys', () async {
      final store = _FakeStore();
      final controller = PqSettingsController(store: store);
      await controller.setHighContrast(true);
      await controller.setFontScale(1.5);
      expect(store.values, isNotEmpty);
      await controller.resetToDefaults();
      expect(controller.state, const PqSettingsState());
      expect(store.values, isEmpty);
    });
  });

  group('SharedPreferences store', () {
    test('writes through the real preferences pattern', () async {
      SharedPreferences.setMockInitialValues({
        PqSettingsKeys.hapticsIntensity: 0.85,
        PqSettingsKeys.colorblindMarkers: true,
      });
      final controller = PqSettingsController();
      await controller.load();
      expect(controller.state.hapticsIntensity, 0.85);
      expect(controller.state.hapticsTier, PqHapticsTier.strong);
      expect(controller.state.colorblindMarkers, isTrue);
      await controller.setNotificationsEnabled(false);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(PqSettingsKeys.notificationsEnabled), isFalse);
    });
  });
}
