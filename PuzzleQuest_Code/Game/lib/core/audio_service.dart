import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// PuzzleQuest original music & sound effects (wave-3 audio).
///
/// There is deliberately **no third-party audio plugin** in pubspec.yaml:
/// playback goes through the first-party `puzzlequest/audio` platform
/// channel (Android `MediaPlayer`/`SoundPool`, iOS `AVAudioPlayer`, both
/// implemented next to the existing `puzzlequest/notifications` channel).
/// That keeps the dependency surface unchanged — no unvetted package, no
/// extra native code beyond the two small handlers — at the cost of the
/// richer features a plugin would give (crossfades, gapless playlists,
/// per-stream effects). If those are ever wanted, the decision to adopt a
/// maintained plugin (e.g. just_audio / audioplayers) only has to replace
/// the channel calls in this file; every call site uses [PqAudio].
///
/// If the channel is missing (desktop/web/test host, or a native handler
/// failure), music is silent and SFX degrade to the platform click via
/// [SystemSound] — the same fallback gameplay used before this system.
/// Audio is presentation only: nothing here can affect coins, stars,
/// wallet, attempts or any server-authoritative state, and every failure
/// is swallowed so sound can never break gameplay.

enum PqMusicTrack { home, gameplay, win }

enum PqSfx {
  piecePick,
  placeCorrect,
  placeWrong,
  sectionComplete,
  star,
  coin,
  wheelSpin,
  wheelWin,
  buttonTap,
  missionClaim,
  dailyComplete,
}

/// Bundled asset for each music loop. All files are original procedural
/// synthesis; see `tool/generate_audio.py` and `docs/17_WAVE3_AUDIO_AR.md`.
const Map<PqMusicTrack, String> pqMusicAssets = {
  PqMusicTrack.home: 'assets/sounds/music_home.wav',
  PqMusicTrack.gameplay: 'assets/sounds/music_gameplay.wav',
  PqMusicTrack.win: 'assets/sounds/music_win.wav',
};

const Map<PqSfx, String> pqSfxAssets = {
  PqSfx.piecePick: 'assets/sounds/sfx_piece_pick.wav',
  PqSfx.placeCorrect: 'assets/sounds/sfx_place_correct.wav',
  PqSfx.placeWrong: 'assets/sounds/sfx_place_wrong.wav',
  PqSfx.sectionComplete: 'assets/sounds/sfx_section_complete.wav',
  PqSfx.star: 'assets/sounds/sfx_star.wav',
  PqSfx.coin: 'assets/sounds/sfx_coin.wav',
  PqSfx.wheelSpin: 'assets/sounds/sfx_wheel_spin.wav',
  PqSfx.wheelWin: 'assets/sounds/sfx_wheel_win.wav',
  PqSfx.buttonTap: 'assets/sounds/sfx_button_tap.wav',
  PqSfx.missionClaim: 'assets/sounds/sfx_mission_claim.wav',
  PqSfx.dailyComplete: 'assets/sounds/sfx_daily_complete.wav',
};

/// Which music a numbered screen wants. Splash (1) is silent; gameplay
/// (6) gets the calm loop; level-complete (7) the celebration loop;
/// home/worlds and everything else share the cheerful village loop.
PqMusicTrack? pqMusicForScreenId(int id) => switch (id) {
      1 => null,
      6 => PqMusicTrack.gameplay,
      7 => PqMusicTrack.win,
      _ => PqMusicTrack.home,
    };

double pqClampVolume(double value) =>
    value.isFinite ? value.clamp(0.0, 1.0).toDouble() : 0.0;

/// Sends one method call to the native audio handler. Injectable so the
/// policy logic (gating, ducking, context stack) is unit-testable without
/// a device; the default talks to the `puzzlequest/audio` channel.
typedef PqAudioInvoker = Future<Object?> Function(
    String method, Map<String, Object?> arguments);

class PqAudio {
  PqAudio({PqAudioInvoker? invoker, Future<void> Function()? clickFallback})
      : _invoker = invoker ?? _channelInvoker,
        _clickFallback = clickFallback ??
            (() => SystemSound.play(SystemSoundType.click));

  static final PqAudio instance = PqAudio();

  static const MethodChannel _channel = MethodChannel('puzzlequest/audio');
  static Future<Object?> _channelInvoker(
          String method, Map<String, Object?> arguments) =>
      _channel.invokeMethod<Object?>(method, arguments);

  /// Music is ducked to this fraction while a full-screen ad is showing.
  static const double duckFactor = 0.18;

  final PqAudioInvoker _invoker;
  final Future<void> Function() _clickFallback;

  // Settings (mirrored from PuzzleSession; persisted there).
  bool musicEnabled = true;
  bool sfxEnabled = true;
  double musicVolume = 0.7;
  double sfxVolume = 0.9;

  // Runtime state.
  bool _nativeAvailable = true;
  bool _backgrounded = false;
  bool _voiceHeld = false;
  final Set<Object> _duckOwners = {};
  final List<(Object, PqMusicTrack?)> _contexts = [];
  PqMusicTrack? _playingTrack;
  bool _musicAudible = false;

  @visibleForTesting
  bool get nativeAvailable => _nativeAvailable;
  @visibleForTesting
  PqMusicTrack? get playingTrack => _playingTrack;
  @visibleForTesting
  bool get musicAudible => _musicAudible;
  @visibleForTesting
  bool get ducked => _duckOwners.isNotEmpty;

  /// The track the topmost screen context asks for (null = silence).
  PqMusicTrack? get desiredTrack =>
      _contexts.isEmpty ? null : _contexts.last.$2;

  /// Effective music volume after mute/duck/voice/background policy.
  /// Zero means the native player should be paused, not just quiet.
  double get effectiveMusicVolume {
    if (!musicEnabled || _backgrounded || _voiceHeld) return 0;
    final base = pqClampVolume(musicVolume);
    return ducked ? base * duckFactor : base;
  }

  bool get _sfxAllowed =>
      sfxEnabled && !_backgrounded && !_voiceHeld && sfxVolume > 0;

  /// Apply persisted settings from the session. Safe to call repeatedly;
  /// only real changes reach the native side.
  Future<void> applySettings({
    required bool musicEnabled,
    required bool sfxEnabled,
    required double musicVolume,
    required double sfxVolume,
  }) async {
    this.musicEnabled = musicEnabled;
    this.sfxEnabled = sfxEnabled;
    this.musicVolume = pqClampVolume(musicVolume);
    this.sfxVolume = pqClampVolume(sfxVolume);
    await _syncMusic();
  }

  /// A screen appeared: its music becomes the desired track. Owners are
  /// screen State objects; pushing the same owner twice replaces its track.
  Future<void> pushContext(Object owner, PqMusicTrack? track) async {
    _contexts.removeWhere((entry) => identical(entry.$1, owner));
    _contexts.add((owner, track));
    await _syncMusic();
  }

  /// A screen went away: fall back to the previous screen's music. This
  /// makes pushReplacement (gameplay -> win) and pop (win -> home) both
  /// land on the right loop regardless of init/dispose ordering.
  Future<void> popContext(Object owner) async {
    _contexts.removeWhere((entry) => identical(entry.$1, owner));
    await _syncMusic();
  }

  /// Full-screen ad shown/hidden. Owner-counted so overlapping ad
  /// callbacks can never un-duck early or leave music ducked forever.
  Future<void> setDucked(Object owner, bool ducked) async {
    if (ducked) {
      _duckOwners.add(owner);
    } else {
      _duckOwners.remove(owner);
    }
    await _syncMusic();
  }

  /// App moved to background/foreground: pause music, silence SFX.
  Future<void> setBackgrounded(bool backgrounded) async {
    _backgrounded = backgrounded;
    await _syncMusic();
  }

  /// Arena voice chat holds the audio route: game music pauses and SFX
  /// are gated (mirrors PuzzleSession.gameSoundEnabled).
  Future<void> setVoiceHeld(bool held) async {
    _voiceHeld = held;
    await _syncMusic();
  }

  Future<void> playSfx(PqSfx sfx) async {
    if (!_sfxAllowed) return;
    if (!_nativeAvailable) {
      await _safeClick();
      return;
    }
    final ok = await _send('playSfx', {
      'asset': pqSfxAssets[sfx],
      'volume': pqClampVolume(sfxVolume),
    });
    if (!ok) await _safeClick();
  }

  Future<void> _safeClick() async {
    try {
      await _clickFallback();
    } catch (_) {
      // Decorative only.
    }
  }

  /// Reconcile native playback with [desiredTrack] + policy. Idempotent:
  /// unchanged state sends nothing over the channel.
  Future<void> _syncMusic() async {
    final desired = desiredTrack;
    final volume = effectiveMusicVolume;
    final audible = desired != null && volume > 0;
    if (audible && (_playingTrack != desired || !_musicAudible)) {
      _playingTrack = desired;
      _musicAudible = true;
      await _send('playMusic', {
        'asset': pqMusicAssets[desired],
        'volume': volume,
        'loop': true,
      });
    } else if (audible) {
      await _send('setMusicVolume', {'volume': volume});
    } else if (_musicAudible) {
      _musicAudible = false;
      // Keep _playingTrack so resume restarts the same loop; a different
      // desired track is handled by playMusic above when audible again.
      await _send('pauseMusic', const {});
    }
  }

  Future<bool> _send(String method, Map<String, Object?> arguments) async {
    if (!_nativeAvailable) return false;
    try {
      await _invoker(method, arguments);
      return true;
    } on MissingPluginException {
      _nativeAvailable = false;
      return false;
    } catch (_) {
      // A native audio failure must never surface in gameplay. One
      // failure does not prove the handler is gone, so stay available.
      return false;
    }
  }
}
