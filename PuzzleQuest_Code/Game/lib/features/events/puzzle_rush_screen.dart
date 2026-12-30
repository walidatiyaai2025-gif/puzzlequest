import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'events_models.dart';
import 'rush_policy.dart';

/// Actions the host puzzle board calls as the player plays. Each one feeds
/// the pure [RushEngine]; the shell owns the clock and HUD.
class RushActions {
  const RushActions({
    required this.placePiece,
    required this.registerMistake,
    required this.completePuzzle,
  });

  /// A piece snapped into place. Returns points awarded (for popups).
  final int Function() placePiece;

  /// A wrong drop: breaks combo, burns clock time.
  final void Function() registerMistake;

  /// Current puzzle finished; host should load the next one.
  final void Function() completePuzzle;
}

enum _RushPhase { ready, running, finished }

/// Puzzle Rush mode shell (سباق الألغاز): timer bar, score, combo and a
/// game-over summary around a host-provided puzzle area.
///
/// Gameplay is entirely the host's: [puzzleBuilder] renders the board and
/// reports placements through [RushActions]. The summary is handed to
/// [onFinished] / [onClaimRewards]; any reward is computed and granted by
/// the server — this shell grants nothing.
class PuzzleRushScreen extends StatefulWidget {
  const PuzzleRushScreen({
    super.key,
    required this.puzzleBuilder,
    this.config = const RushConfig(),
    this.now,
    this.onFinished,
    this.onClaimRewards,
    this.onExit,
  });

  final Widget Function(BuildContext context, RushActions actions)
      puzzleBuilder;
  final RushConfig config;

  /// Clock source (injectable for tests); defaults to [DateTime.now].
  final DateTime Function()? now;

  /// Fired once when the clock expires, with the final summary.
  final ValueChanged<RushSummary>? onFinished;

  /// Host asks the server for the run's reward.
  final ValueChanged<RushSummary>? onClaimRewards;
  final VoidCallback? onExit;

  @override
  State<PuzzleRushScreen> createState() => _PuzzleRushScreenState();
}

class _PuzzleRushScreenState extends State<PuzzleRushScreen> {
  late RushEngine _engine = RushEngine(config: widget.config);
  _RushPhase _phase = _RushPhase.ready;
  DateTime? _startedAt;
  Timer? _ticker;
  int _lastPoints = 0;

  DateTime _now() => widget.now?.call() ?? DateTime.now();

  Duration get _elapsed {
    final start = _startedAt;
    if (start == null) return Duration.zero;
    final d = _now().difference(start);
    return d.isNegative ? Duration.zero : d;
  }

  void _start() {
    setState(() {
      _engine = RushEngine(config: widget.config);
      _phase = _RushPhase.running;
      _startedAt = _now();
      _lastPoints = 0;
    });
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (!mounted || _phase != _RushPhase.running) return;
      if (_engine.isExpiredAt(_elapsed)) {
        _finish();
      } else {
        setState(() {});
      }
    });
  }

  void _finish() {
    _ticker?.cancel();
    setState(() => _phase = _RushPhase.finished);
    widget.onFinished?.call(_engine.summary());
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  RushActions get _actions => RushActions(
        placePiece: () {
          if (_phase != _RushPhase.running) return 0;
          final points = _engine.placePiece(atMs: _elapsed.inMilliseconds);
          setState(() => _lastPoints = points);
          return points;
        },
        registerMistake: () {
          if (_phase != _RushPhase.running) return;
          setState(() {
            _engine.registerMistake();
            _lastPoints = 0;
          });
          if (_engine.isExpiredAt(_elapsed)) _finish();
        },
        completePuzzle: () {
          if (_phase != _RushPhase.running) return;
          setState(() => _lastPoints = _engine.completePuzzle());
        },
      );

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: PQColors.background,
        appBar: AppBar(
          backgroundColor: PQColors.surface,
          foregroundColor: PQColors.white,
          title: const Text('سباق الألغاز'),
          leading: widget.onExit == null
              ? null
              : IconButton(
                  icon: const Icon(Icons.arrow_back),
                  onPressed: widget.onExit),
        ),
        body: switch (_phase) {
          _RushPhase.ready => _readyView(),
          _RushPhase.running => _runningView(),
          _RushPhase.finished => _summaryView(),
        },
      ),
    );
  }

  Widget _readyView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(PQSpace.x5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.timer, color: PQColors.gold, size: 72),
            const SizedBox(height: PQSpace.x3),
            const Text('سباق الألغاز',
                style: TextStyle(
                    color: PQColors.white,
                    fontSize: 28,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: PQSpace.x2),
            Text(
              'ركّب أكبر عدد من القطع خلال ${widget.config.durationSeconds} ثانية. '
              'التركيب المتتالي يرفع المضاعف، وإنهاء لغز يمنحك '
              '${widget.config.bonusSecondsPerPuzzle} ثوانٍ إضافية، '
              'والخطأ يخصم ${widget.config.mistakePenaltySeconds} ثوانٍ.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: PQColors.muted),
            ),
            const SizedBox(height: PQSpace.x5),
            FilledButton.icon(
              key: const Key('rush-start'),
              onPressed: _start,
              icon: const Icon(Icons.play_arrow),
              label: const Text('ابدأ السباق'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _runningView() {
    final elapsed = _elapsed;
    final remaining = _engine.remainingAt(elapsed);
    final danger = _engine.isInDangerAt(elapsed);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(PQSpace.x4),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _hudStat('النقاط', '${_engine.score}'),
                  _hudStat(
                    'المضاعف',
                    '×${_engine.comboMultiplier}',
                    highlight: _engine.combo >= 2,
                  ),
                  _hudStat('الوقت', formatClock(remaining),
                      highlight: danger),
                ],
              ),
              const SizedBox(height: PQSpace.x2),
              ClipRRect(
                borderRadius: BorderRadius.circular(PQRadii.small),
                child: LinearProgressIndicator(
                  key: const Key('rush-timer-bar'),
                  value: _engine.remainingFractionAt(elapsed),
                  minHeight: 14,
                  backgroundColor: PQColors.surface,
                  valueColor: AlwaysStoppedAnimation(
                      danger ? PQColors.danger : PQColors.success),
                ),
              ),
              if (_lastPoints > 0)
                Padding(
                  padding: const EdgeInsets.only(top: PQSpace.x1),
                  child: Text('+$_lastPoints',
                      style: const TextStyle(
                          color: PQColors.gold,
                          fontWeight: FontWeight.bold)),
                ),
            ],
          ),
        ),
        Expanded(child: widget.puzzleBuilder(context, _actions)),
      ],
    );
  }

  Widget _hudStat(String label, String value, {bool highlight = false}) {
    return Column(
      children: [
        Text(label,
            style: const TextStyle(color: PQColors.muted, fontSize: 12)),
        Text(value,
            style: TextStyle(
              color: highlight ? PQColors.danger : PQColors.white,
              fontSize: 22,
              fontWeight: FontWeight.bold,
            )),
      ],
    );
  }

  Widget _summaryView() {
    final s = _engine.summary();
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(PQSpace.x5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.emoji_events, color: PQColors.gold, size: 72),
            const SizedBox(height: PQSpace.x2),
            Text('انتهى الوقت! ${s.gradeAr}',
                style: const TextStyle(
                    color: PQColors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: PQSpace.x4),
            _summaryRow('النقاط', '${s.score}'),
            _summaryRow('قطع مركّبة', '${s.piecesPlaced}'),
            _summaryRow('ألغاز مكتملة', '${s.puzzlesCompleted}'),
            _summaryRow('أفضل سلسلة', '${s.bestCombo}'),
            _summaryRow('أخطاء', '${s.mistakes}'),
            _summaryRow('الدقة', '${(s.accuracy * 100).round()}٪'),
            const SizedBox(height: PQSpace.x5),
            FilledButton.icon(
              key: const Key('rush-claim'),
              onPressed: widget.onClaimRewards == null
                  ? null
                  : () => widget.onClaimRewards!(s),
              icon: const Icon(Icons.card_giftcard),
              label: const Text('استلم الجائزة'),
            ),
            const SizedBox(height: PQSpace.x2),
            OutlinedButton.icon(
              key: const Key('rush-play-again'),
              onPressed: _start,
              icon: const Icon(Icons.replay),
              label: const Text('العب مجدداً'),
            ),
            if (widget.onExit != null)
              TextButton(onPressed: widget.onExit, child: const Text('خروج')),
          ],
        ),
      ),
    );
  }

  Widget _summaryRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: PQSpace.x1),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: PQColors.muted)),
          Text(value,
              style: const TextStyle(
                  color: PQColors.white, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
}
