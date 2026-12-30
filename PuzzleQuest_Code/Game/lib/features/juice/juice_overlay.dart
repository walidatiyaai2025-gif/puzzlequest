/// MEGA wave "gameplay juice" — controller + board overlay.
///
/// Integrator shape (see docs/21_MEGA_JUICE_AR.md for exact hook points):
///
/// ```dart
/// final _juice = JuiceController();          // in gameplay State
/// // ... in build, above the board inside its Stack:
/// Positioned.fill(child: JuiceOverlay(controller: _juice, quality: quality))
/// // ... at hook points:
/// _juice.onSnap(alignmentX: ax, alignmentY: ay, points: result.points,
///     comboMultiplier: result.multiplierApplied, golden: isGolden);
/// _juice.onWrong();
/// _juice.onSectionComplete(alignmentX: ax, alignmentY: ay,
///     isRow: true, lineIndex: row, gridSize: gridSize);
/// _juice.onWin(stars: serverStars, coins: serverCoins);
/// // dispose: _juice.dispose();
/// ```
///
/// The controller owns only presentation state: a capped list of alive
/// one-shot effects. Firing an event can never change journal, scoring,
/// rewards or server state, and events are dropped (oldest non-win first)
/// rather than stacking painters on low-end devices.
library;

import 'package:flutter/material.dart';

import 'juice_effects.dart';
import 'juice_events.dart';
import 'juice_policy.dart';
import 'juice_win.dart';

/// One alive effect instance in the overlay.
class _ActiveEffect {
  const _ActiveEffect(this.id, this.event);
  final int id;
  final JuiceEvent event;
}

/// Holds alive juice effects and notifies the overlay. Create one per
/// gameplay screen; dispose with the screen.
class JuiceController extends ChangeNotifier {
  JuiceController({LifeQuality quality = LifeQuality.full})
      : _quality = quality;

  LifeQuality _quality;
  final List<_ActiveEffect> _active = <_ActiveEffect>[];
  int _nextId = 0;
  bool _disposed = false;

  /// Current quality; the integrator keeps this in sync with the session
  /// preferences (`lifeQualityOf(...)`). Changing it only affects the
  /// concurrency cap for future events; alive effects finish as started.
  LifeQuality get quality => _quality;
  set quality(LifeQuality value) {
    if (_quality == value) return;
    _quality = value;
    if (value == LifeQuality.off) clear();
  }

  /// Number of alive one-shot effects (for tests / diagnostics).
  int get activeCount => _active.length;

  /// Fire any event. Returns false when the event was dropped (quality
  /// off, or cap reached and nothing droppable). Never throws.
  bool emit(JuiceEvent event) {
    if (_disposed || _quality == LifeQuality.off) return false;
    final cap = juiceMaxConcurrentEffects(_quality);
    if (cap <= 0) return false;
    while (_active.length >= cap) {
      final dropIndex = _active.indexWhere((e) => !e.event.isWin);
      if (dropIndex < 0) {
        // Everything alive is win confetti; only another win may replace.
        if (!event.isWin) return false;
        _active.removeAt(0);
      } else {
        _active.removeAt(dropIndex);
      }
    }
    _active.add(_ActiveEffect(_nextId++, event));
    notifyListeners();
    return true;
  }

  // -- Named hooks (the integrator-facing API) ------------------------------

  /// Piece accepted and durably placed.
  bool onSnap({
    required double alignmentX,
    required double alignmentY,
    bool golden = false,
    int comboMultiplier = 1,
    int points = 0,
  }) =>
      emit(JuiceSnapEvent(
        alignmentX: alignmentX,
        alignmentY: alignmentY,
        golden: golden,
        comboMultiplier: comboMultiplier,
        points: points,
      ));

  /// Drop outside the snap threshold. Also bump the [JuiceShake] trigger
  /// around the board for the shake half.
  bool onWrong({double alignmentX = 0, double alignmentY = 0}) =>
      emit(JuiceWrongEvent(alignmentX: alignmentX, alignmentY: alignmentY));

  /// A full row/column completed.
  bool onSectionComplete({
    required double alignmentX,
    required double alignmentY,
    bool isRow = true,
    int? lineIndex,
    int? gridSize,
  }) =>
      emit(JuiceSectionEvent(
        alignmentX: alignmentX,
        alignmentY: alignmentY,
        isRow: isRow,
        lineIndex: lineIndex,
        gridSize: gridSize,
      ));

  /// Combo multiplier rose to >= x2 (ember pop at the HUD anchor).
  bool onCombo({required int multiplier, required int chain}) =>
      emit(JuiceComboEvent(multiplier: multiplier, chain: chain));

  /// Golden piece snapped (sparkle trail burst).
  bool onGolden({required double alignmentX, required double alignmentY}) =>
      emit(JuiceGoldenEvent(alignmentX: alignmentX, alignmentY: alignmentY));

  /// Streak tier rose.
  bool onStreak({required int streak}) =>
      emit(JuiceStreakEvent(streak: streak));

  /// Verified win (server stars/coins). Confetti over the board; the
  /// stars + coin count-up live in `WinCelebration` in the win dialog.
  bool onWin({required int stars, required int coins}) =>
      emit(JuiceWinEvent(stars: stars, coins: coins));

  /// Remove one finished effect (called by the overlay).
  void dismiss(int id) {
    if (_disposed) return;
    final before = _active.length;
    _active.removeWhere((e) => e.id == id);
    if (_active.length != before) notifyListeners();
  }

  /// Drop every alive effect (pause, restart, leave, quality -> off).
  void clear() {
    if (_disposed || _active.isEmpty) return;
    _active.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _active.clear();
    super.dispose();
  }
}

/// Full-area overlay that renders every alive effect from [controller].
/// Place as the top child of the board `Stack` (inside the board clip if
/// bursts should stay on the board, outside it if they may spill).
/// Ignore-pointer throughout: drags pass straight through.
class JuiceOverlay extends StatelessWidget {
  const JuiceOverlay({
    super.key,
    required this.controller,
    required this.quality,
  });

  final JuiceController controller;
  final LifeQuality quality;

  @override
  Widget build(BuildContext context) {
    if (quality == LifeQuality.off) return const SizedBox.shrink();
    return IgnorePointer(
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          return Stack(
            fit: StackFit.expand,
            children: <Widget>[
              for (final active in controller._active)
                _effectWidget(active),
            ],
          );
        },
      ),
    );
  }

  Widget _effectWidget(_ActiveEffect active) {
    void done() => controller.dismiss(active.id);
    final key = ValueKey<int>(active.id);
    return switch (active.event) {
      JuiceSnapEvent event => SnapBurst(
          key: key,
          event: event,
          quality: quality,
          onComplete: done,
        ),
      JuiceWrongEvent _ => WrongFlash(
          key: key,
          quality: quality,
          onComplete: done,
        ),
      JuiceSectionEvent event => SectionSweep(
          key: key,
          event: event,
          quality: quality,
          onComplete: done,
        ),
      JuiceGoldenEvent event => GoldenSparkleBurst(
          key: key,
          event: event,
          quality: quality,
          onComplete: done,
        ),
      // Combo/streak pops reuse the burst painter at the HUD anchor with
      // the tier colour ring; the persistent meter/flame are HUD widgets.
      JuiceComboEvent event => SnapBurst(
          key: key,
          event: JuiceSnapEvent(
            alignmentX: 0,
            alignmentY: -0.85,
            comboMultiplier: event.multiplier,
          ),
          quality: quality,
          onComplete: done,
        ),
      JuiceStreakEvent event => SnapBurst(
          key: key,
          event: JuiceSnapEvent(
            alignmentX: event.alignmentX,
            alignmentY: event.alignmentY,
            golden: true,
          ),
          quality: quality,
          onComplete: done,
        ),
      JuiceWinEvent event => WinConfetti(
          key: key,
          quality: quality,
          seed: event.seed,
          onComplete: done,
        ),
    };
  }
}
