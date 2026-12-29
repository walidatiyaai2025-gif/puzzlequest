import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/core/audio_service.dart';

void main() {
  group('catalog', () {
    test('every track and effect maps to a bundled WAV asset', () {
      for (final asset in [...pqMusicAssets.values, ...pqSfxAssets.values]) {
        expect(asset, startsWith('assets/sounds/'));
        expect(asset, endsWith('.wav'));
        final file = File(asset);
        expect(file.existsSync(), isTrue, reason: '$asset must be bundled');
        final bytes = file.readAsBytesSync();
        expect(bytes.length, greaterThan(1000));
        // RIFF/WAVE header, 22050 Hz mono 16-bit (generator contract).
        expect(String.fromCharCodes(bytes.sublist(0, 4)), 'RIFF');
        expect(String.fromCharCodes(bytes.sublist(8, 12)), 'WAVE');
        final rate = bytes[24] |
            bytes[25] << 8 |
            bytes[26] << 16 |
            bytes[27] << 24;
        expect(rate, 22050);
        expect(bytes[22] | bytes[23] << 8, 1); // mono
        expect(bytes[34] | bytes[35] << 8, 16); // 16-bit
      }
      expect(pqMusicAssets.length, PqMusicTrack.values.length);
      expect(pqSfxAssets.length, PqSfx.values.length);
    });

    test('screen ids map to home/gameplay/win/silent music', () {
      expect(pqMusicForScreenId(1), isNull); // splash
      expect(pqMusicForScreenId(2), PqMusicTrack.home);
      expect(pqMusicForScreenId(3), PqMusicTrack.home); // worlds
      expect(pqMusicForScreenId(6), PqMusicTrack.gameplay);
      expect(pqMusicForScreenId(7), PqMusicTrack.win);
      expect(pqMusicForScreenId(43), PqMusicTrack.home); // wheel
      expect(pqMusicForScreenId(44), PqMusicTrack.home); // daily
    });

    test('volumes clamp to 0..1 and reject non-finite values', () {
      expect(pqClampVolume(-1), 0);
      expect(pqClampVolume(2), 1);
      expect(pqClampVolume(0.5), 0.5);
      expect(pqClampVolume(double.nan), 0);
      expect(pqClampVolume(double.infinity), 0);
    });
  });

  group('PqAudio policy', () {
    late List<(String, Map<String, Object?>)> calls;
    late int clicks;
    late PqAudio audio;

    setUp(() {
      calls = [];
      clicks = 0;
      audio = PqAudio(
        invoker: (method, args) async {
          calls.add((method, args));
          return true;
        },
        clickFallback: () async => clicks++,
      );
    });

    test('context stack: home -> gameplay -> win -> back home', () async {
      final home = Object(), game = Object(), win = Object();
      await audio.pushContext(home, PqMusicTrack.home);
      await audio.pushContext(game, PqMusicTrack.gameplay);
      // pushReplacement: win appears before gameplay is disposed.
      await audio.pushContext(win, PqMusicTrack.win);
      await audio.popContext(game);
      expect(audio.desiredTrack, PqMusicTrack.win);
      expect(audio.playingTrack, PqMusicTrack.win);
      await audio.popContext(win);
      expect(audio.desiredTrack, PqMusicTrack.home);
      expect(audio.playingTrack, PqMusicTrack.home);
      final played = calls
          .where((c) => c.$1 == 'playMusic')
          .map((c) => c.$2['asset'])
          .toList();
      expect(played, [
        'assets/sounds/music_home.wav',
        'assets/sounds/music_gameplay.wav',
        'assets/sounds/music_win.wav',
        'assets/sounds/music_home.wav',
      ]);
    });

    test('silent context (splash) pauses music', () async {
      final home = Object(), splash = Object();
      await audio.pushContext(home, PqMusicTrack.home);
      await audio.pushContext(splash, null);
      expect(audio.musicAudible, isFalse);
      expect(calls.last.$1, 'pauseMusic');
      await audio.popContext(splash);
      expect(audio.musicAudible, isTrue);
      expect(calls.last.$1, 'playMusic'); // resume same loop
    });

    test('mute and volume settings gate music and SFX', () async {
      await audio.pushContext(Object(), PqMusicTrack.home);
      await audio.applySettings(
          musicEnabled: false,
          sfxEnabled: false,
          musicVolume: 0.7,
          sfxVolume: 0.9);
      expect(audio.musicAudible, isFalse);
      expect(audio.effectiveMusicVolume, 0);
      calls.clear();
      await audio.playSfx(PqSfx.coin);
      expect(calls, isEmpty);
      expect(clicks, 0);
      await audio.applySettings(
          musicEnabled: true,
          sfxEnabled: true,
          musicVolume: 0.5,
          sfxVolume: 0.25);
      expect(audio.musicAudible, isTrue);
      await audio.playSfx(PqSfx.coin);
      expect(calls.last.$1, 'playSfx');
      expect(calls.last.$2['asset'], 'assets/sounds/sfx_coin.wav');
      expect(calls.last.$2['volume'], 0.25);
    });

    test('ad ducking is owner-counted and restores volume', () async {
      await audio.pushContext(Object(), PqMusicTrack.gameplay);
      final adA = Object(), adB = Object();
      await audio.setDucked(adA, true);
      await audio.setDucked(adB, true);
      expect(audio.effectiveMusicVolume,
          closeTo(0.7 * PqAudio.duckFactor, 1e-9));
      expect(calls.last.$1, 'setMusicVolume');
      await audio.setDucked(adA, false);
      expect(audio.ducked, isTrue); // second ad still showing
      await audio.setDucked(adB, false);
      expect(audio.ducked, isFalse);
      expect(audio.effectiveMusicVolume, 0.7);
    });

    test('background and voice hold pause music and gate SFX', () async {
      await audio.pushContext(Object(), PqMusicTrack.home);
      await audio.setBackgrounded(true);
      expect(audio.musicAudible, isFalse);
      calls.clear();
      await audio.playSfx(PqSfx.buttonTap);
      expect(calls, isEmpty);
      await audio.setBackgrounded(false);
      expect(audio.musicAudible, isTrue);
      await audio.setVoiceHeld(true);
      expect(audio.musicAudible, isFalse);
      await audio.setVoiceHeld(false);
      expect(audio.musicAudible, isTrue);
    });

    test('missing native handler: music silent, SFX click fallback',
        () async {
      final missing = PqAudio(
        invoker: (method, args) async =>
            throw MissingPluginException('no handler'),
        clickFallback: () async => clicks++,
      );
      await missing.pushContext(Object(), PqMusicTrack.home);
      expect(missing.nativeAvailable, isFalse);
      await missing.playSfx(PqSfx.placeCorrect);
      expect(clicks, 1);
    });

    test('native error on SFX falls back to click, stays available',
        () async {
      final flaky = PqAudio(
        invoker: (method, args) async => throw PlatformException(code: 'x'),
        clickFallback: () async => clicks++,
      );
      await flaky.playSfx(PqSfx.star);
      expect(clicks, 1);
      expect(flaky.nativeAvailable, isTrue);
    });
  });
}
