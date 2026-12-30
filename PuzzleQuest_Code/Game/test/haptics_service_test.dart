import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/features/haptics/haptics.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late int now;
  late List<HapticPattern> nativeCalls;
  late List<HapticPulse> fallbackPulses;
  late List<HapticEvent> soundFallbacks;
  late bool nativeHandles;
  late bool nativeThrows;
  late bool pulseThrows;

  HapticsService build() => HapticsService(
        nativeInvoker: (pattern) async {
          nativeCalls.add(pattern);
          if (nativeThrows) throw StateError('no channel');
          return nativeHandles;
        },
        pulsePlayer: (pulse) async {
          if (pulseThrows) throw StateError('no motor');
          fallbackPulses.add(pulse);
        },
        soundFallback: (event) async => soundFallbacks.add(event),
        nowMs: () => now,
        delay: (_) async {},
      );

  setUp(() {
    now = 100000;
    nativeCalls = [];
    fallbackPulses = [];
    soundFallbacks = [];
    nativeHandles = true;
    nativeThrows = false;
    pulseThrows = false;
    SharedPreferences.setMockInitialValues({});
  });

  group('HapticsService playback ladder', () {
    test('native handler receives the resolved failure pattern', () async {
      final service = build();
      expect(await service.wrongPlacement(), isTrue);
      expect(nativeCalls.single.event, HapticEvent.wrongPlacement);
      expect(nativeCalls.single.pulses.length, 2);
      expect(fallbackPulses, isEmpty);
    });

    test('missing native channel falls back to per-pulse HapticFeedback',
        () async {
      nativeThrows = true;
      final service = build();
      expect(await service.wrongPlacement(), isTrue);
      expect(service.nativeAvailable, isFalse);
      expect(fallbackPulses.length, 2);
      // Second attempt skips the dead channel entirely.
      now += 1000;
      await service.correctSnap();
      expect(nativeCalls.length, 1);
      expect(fallbackPulses.length, 3);
    });

    test('unhandled native pattern also falls back', () async {
      nativeHandles = false;
      final service = build();
      await service.correctSnap();
      expect(fallbackPulses.length, 1);
      expect(soundFallbacks, isEmpty);
    });

    test('SystemSound is the last resort and nothing ever throws', () async {
      nativeThrows = true;
      pulseThrows = true;
      final service = build();
      expect(await service.wrongPlacement(), isTrue);
      expect(soundFallbacks, [HapticEvent.wrongPlacement]);
    });

    test('disabled service stays silent everywhere', () async {
      final service = build();
      await service.setEnabled(false);
      expect(await service.wrongPlacement(), isFalse);
      expect(await service.winStars(3), isFalse);
      expect(nativeCalls, isEmpty);
    });

    test('gate coalesces rapid button taps but never failure', () async {
      final service = build();
      expect(await service.buttonTap(), isTrue);
      now += 5;
      expect(await service.buttonTap(), isFalse); // cooldown/busy
      expect(await service.wrongPlacement(), isTrue); // critical preempts
      now += 5;
      expect(await service.wrongPlacement(), isTrue);
      expect(service.droppedCount, 1);
    });

    test('correct snaps escalate into combo, wrong placement resets',
        () async {
      final service = build();
      await service.correctSnap();
      now += 500;
      await service.correctSnap();
      now += 500;
      await service.correctSnap();
      expect(nativeCalls.map((p) => p.event), [
        HapticEvent.correctSnap,
        HapticEvent.combo,
        HapticEvent.combo,
      ]);
      expect(nativeCalls[2].peakIntensity,
          greaterThanOrEqualTo(nativeCalls[1].peakIntensity));
      now += 500;
      await service.wrongPlacement();
      now += 500;
      await service.correctSnap();
      expect(nativeCalls.last.event, HapticEvent.correctSnap);
    });

    test('near-snap and wheel helpers are edge-triggered', () async {
      final service = build();
      expect(
          await service.nearSnap(distance: 300, threshold: 100), isFalse);
      expect(await service.nearSnap(distance: 150, threshold: 100), isTrue);
      now += 1000;
      expect(await service.nearSnap(distance: 140, threshold: 100), isFalse);
      expect(nativeCalls.single.event, HapticEvent.nearSnapMagnet);

      const sweep = 6.283185307179586 / 8;
      expect(
          await service.wheelAngle(angleRadians: 0, segmentCount: 8),
          isFalse);
      now += 1000;
      expect(
          await service.wheelAngle(
              angleRadians: sweep * 1.1, segmentCount: 8),
          isTrue);
      expect(nativeCalls.last.event, HapticEvent.wheelTick);
    });

    test('reduced motion via session mirror softens failure, kills ticks',
        () async {
      final service = build();
      service.applySessionSettings(enabled: true, reducedMotion: true);
      expect(await service.buttonTap(), isFalse);
      expect(await service.wrongPlacement(), isTrue);
      expect(nativeCalls.single.pulses.length, 2);
      expect(nativeCalls.single.peakIntensity, lessThan(0.9));
    });
  });

  group('HapticsService settings persistence', () {
    test('loads existing session keys plus new intensity key', () async {
      SharedPreferences.setMockInitialValues({
        'puzzlequest.haptics_enabled': false,
        'puzzlequest.reduce_motion': true,
        'puzzlequest.haptics_intensity': 0.4,
      });
      final service = build();
      await service.loadSettings();
      expect(service.enabled, isFalse);
      expect(service.reducedMotion, isTrue);
      expect(service.intensity, 0.4);
    });

    test('defaults: enabled, canonical 0.6 intensity, no reduced motion', () async {
      final service = build();
      await service.loadSettings();
      expect(service.enabled, isTrue);
      expect(service.intensity, 0.6);
      expect(service.reducedMotion, isFalse);
    });

    test('toggle and intensity persist to the documented keys', () async {
      final service = build();
      await service.setEnabled(false);
      await service.setIntensity(0.25);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('puzzlequest.haptics_enabled'), isFalse);
      expect(prefs.getDouble('puzzlequest.haptics_intensity'), 0.25);
    });

    test('intensity clamps and slider drags can defer persistence',
        () async {
      final service = build();
      await service.setIntensity(2.5, persist: false);
      expect(service.intensity, 1.0);
      await service.setIntensity(-1, persist: false);
      expect(service.intensity, 0.0);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getDouble('puzzlequest.haptics_intensity'), isNull);
    });

    test('intensity setting reaches the played pattern', () async {
      final service = build();
      await service.setIntensity(0);
      await service.correctSnap();
      final soft = nativeCalls.single.peakIntensity;
      now += 1000;
      await service.setIntensity(1);
      await service.correctSnap();
      expect(nativeCalls.last.peakIntensity, greaterThan(soft));
    });
  });
}
