import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/life_motion_policy.dart';
import '../../core/theme.dart';
import 'noor.dart';
import 'onboarding_policy.dart';
import 'onboarding_store.dart';

/// First-run interactive tutorial with Noor.
///
/// The player *performs* every core verb on a tiny practice board —
/// drag, snap, hint — then rehearses the daily wheel and a mission
/// claim. Practice actions grant nothing: no coins, spins or rewards
/// exist here, so the server-authoritative economy is untouched.
///
/// * Skippable: «تخطي» ends it forever (replay from Settings/home).
/// * Resumable: the close button pauses; progress is persisted after
///   every step, so killing the app mid-tutorial resumes in place.
/// * Accessible: every drag also works as tap-piece-then-tap-slot,
///   and reduced motion stills Noor, the wheel and transitions.
/// * Arabic RTL first; English mirrors via directional layout.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({
    super.key,
    required this.initialProgress,
    this.store = const SharedPrefsOnboardingStore(),
    this.arabic = true,
    this.reduceMotion = false,
    this.lowEndMode = false,
    this.onFinished,
    this.onSkipped,
    this.onPaused,
  });

  final OnboardingProgress initialProgress;
  final OnboardingStore store;
  final bool arabic;
  final bool reduceMotion;
  final bool lowEndMode;
  final VoidCallback? onFinished;
  final VoidCallback? onSkipped;
  final VoidCallback? onPaused;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  late OnboardingProgress _progress;
  late int _stepIndex;

  /// Practice-board pieces placed so far (0..3; cell 3 is pre-placed).
  int _placed = 0;
  bool _pieceSelected = false;
  bool _hintRevealed = false;
  bool _spun = false;
  double _wheelTurns = 0;
  bool _missionClaimed = false;
  int _misses = 0;

  bool get _arabic => widget.arabic;
  String _t(String ar, String en) => _arabic ? ar : en;
  OnboardingStep get _step => OnboardingStep.values[_stepIndex];

  @override
  void initState() {
    super.initState();
    _progress = widget.initialProgress;
    _stepIndex = _progress.stepIndex;
    // Resuming mid-board: earlier pieces are already in place.
    _placed = switch (_step) {
      OnboardingStep.snap => 1,
      OnboardingStep.hint => 2,
      OnboardingStep.wheel ||
      OnboardingStep.missions ||
      OnboardingStep.finish =>
        3,
      _ => 0,
    };
    if (_progress.status == OnboardingStatus.notStarted) {
      _progress = _progress.pauseAt(_step, now: DateTime.now());
      unawaited(widget.store.saveProgress(_progress));
    }
  }

  bool get _stepDone => switch (_step) {
        OnboardingStep.welcome || OnboardingStep.finish => true,
        OnboardingStep.drag => _placed >= 1,
        OnboardingStep.snap => _placed >= 2,
        OnboardingStep.hint => _placed >= 3,
        OnboardingStep.wheel => _spun,
        OnboardingStep.missions => _missionClaimed,
      };

  Future<void> _save(OnboardingProgress progress) async {
    _progress = progress;
    await widget.store.saveProgress(progress);
  }

  void _next() {
    if (!_stepDone) return;
    if (_step == OnboardingStep.finish) {
      unawaited(_save(_progress.complete(now: DateTime.now())));
      widget.onFinished?.call();
      return;
    }
    final advanced = _progress.advancePast(_step, now: DateTime.now());
    unawaited(_save(advanced));
    setState(() {
      _stepIndex = advanced.stepIndex;
      _pieceSelected = false;
    });
  }

  void _back() {
    if (_stepIndex == 0) return;
    setState(() {
      _stepIndex -= 1;
      _pieceSelected = false;
    });
    unawaited(_save(_progress.pauseAt(_step, now: DateTime.now())));
  }

  void _skip() {
    unawaited(_save(_progress.skip(now: DateTime.now())));
    widget.onSkipped?.call();
  }

  void _pause() {
    unawaited(_save(_progress.pauseAt(_step, now: DateTime.now())));
    widget.onPaused?.call();
  }

  bool get _canPlace =>
      (_step == OnboardingStep.drag ||
          _step == OnboardingStep.snap ||
          (_step == OnboardingStep.hint && _hintRevealed)) &&
      _placed < 3;

  void _placePiece(int slot) {
    if (!_canPlace) return;
    if (slot != _placed) {
      // Gentle miss: Noor encourages, nothing is punished. This is
      // also the repeatedMiss tip situation in the policy.
      setState(() {
        _misses += 1;
        _pieceSelected = false;
      });
      return;
    }
    final wasSnap = _step == OnboardingStep.snap;
    setState(() {
      _placed += 1;
      _pieceSelected = false;
      _misses = 0;
    });
    unawaited(wasSnap
        ? HapticFeedback.mediumImpact()
        : HapticFeedback.selectionClick());
  }

  @override
  Widget build(BuildContext context) {
    final quality = NoorAvatar.qualityOf(
      context,
      reduceMotion: widget.reduceMotion,
      lowEndMode: widget.lowEndMode,
    );
    final text = onboardingStepText(_step);
    return Directionality(
      textDirection: _arabic ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        body: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF2A1660), PQColors.background],
            ),
          ),
          child: SafeArea(
            child: Column(
              children: [
                _header(),
                Expanded(
                  child: SingleChildScrollView(
                    // Board steps: never scroll, so dragging a piece
                    // up can never be stolen by the scroll gesture.
                    physics: _step.interactive &&
                            _step != OnboardingStep.wheel &&
                            _step != OnboardingStep.missions
                        ? const NeverScrollableScrollPhysics()
                        : null,
                    padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        NoorSpeechBubble(
                          expression: _stepDone &&
                                  _step.interactive
                              ? NoorExpression.happy
                              : _step.expression,
                          quality: quality,
                          title: text.title(_arabic),
                          text: _misses >= 2
                              ? _t(
                                  'قربت! بص على القطعة المضيئة في اللوحة، '
                                      'هي دي مكانها.',
                                  'Close! Look at the glowing slot — '
                                      'that is its home.')
                              : text.body(_arabic),
                          semanticsLabel:
                              _t('نور، مرشد اللعبة', 'Noor, the game guide'),
                        ),
                        const SizedBox(height: 20),
                        AnimatedSwitcher(
                          duration: quality.animates
                              ? const Duration(milliseconds: 280)
                              : Duration.zero,
                          child: KeyedSubtree(
                            key: ValueKey('onboarding-body-${_step.name}'),
                            child: _stepBody(quality),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                _footer(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _header() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      child: Row(
        children: [
          IconButton(
            key: const ValueKey('onboarding-close'),
            tooltip: _t('إيقاف مؤقت — أكمل لاحقًا', 'Pause — resume later'),
            onPressed: _pause,
            icon: const Icon(Icons.close_rounded, color: PQColors.muted),
          ),
          Expanded(
            child: Column(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    key: const ValueKey('onboarding-progress'),
                    value: (_stepIndex + 1) / OnboardingStep.values.length,
                    minHeight: 8,
                    backgroundColor: PQColors.surface,
                    valueColor:
                        const AlwaysStoppedAnimation<Color>(PQColors.gold),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _t('خطوة ${_stepIndex + 1} من ${OnboardingStep.values.length}',
                      'Step ${_stepIndex + 1} of ${OnboardingStep.values.length}'),
                  style:
                      const TextStyle(color: PQColors.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          TextButton(
            key: const ValueKey('onboarding-skip'),
            onPressed: _skip,
            child: Text(_t('تخطي', 'Skip'),
                style: const TextStyle(color: PQColors.muted)),
          ),
        ],
      ),
    );
  }

  Widget _footer() {
    final done = _stepDone;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 18),
      child: Row(
        children: [
          if (_stepIndex > 0)
            OutlinedButton(
              key: const ValueKey('onboarding-back'),
              onPressed: _back,
              child: Text(_t('رجوع', 'Back')),
            ),
          const Spacer(),
          if (_step.interactive && !done)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 10),
              child: Text(
                _t('جرّب بنفسك أولًا 👆', 'Try it yourself first'),
                style: const TextStyle(color: PQColors.muted, fontSize: 12.5),
              ),
            ),
          FilledButton(
            key: const ValueKey('onboarding-next'),
            onPressed: done ? _next : null,
            style: FilledButton.styleFrom(
              backgroundColor: PQColors.actionGreen,
              foregroundColor: PQColors.background,
              minimumSize: const Size(132, 52),
              textStyle:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            child: Text(switch (_step) {
              OnboardingStep.welcome => _t('يلا نبدأ!', "Let's start!"),
              OnboardingStep.finish => _t('ابدأ اللعب 🎮', 'Start playing'),
              _ => _t('التالي', 'Next'),
            }),
          ),
        ],
      ),
    );
  }

  Widget _stepBody(LifeQuality quality) {
    return switch (_step) {
      OnboardingStep.welcome => _welcomeBody(quality),
      OnboardingStep.drag ||
      OnboardingStep.snap ||
      OnboardingStep.hint =>
        _boardBody(),
      OnboardingStep.wheel => _wheelBody(quality),
      OnboardingStep.missions => _missionsBody(),
      OnboardingStep.finish => _finishBody(quality),
    };
  }

  Widget _welcomeBody(LifeQuality quality) {
    return Column(
      children: [
        NoorAvatar(
          expression: NoorExpression.excited,
          quality: quality,
          size: 168,
          semanticsLabel: _t('نور ترحب بيك', 'Noor welcomes you'),
        ),
        const SizedBox(height: 10),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          children: [
            for (final (icon, ar, en) in [
              (Icons.pan_tool_alt_rounded, 'اسحب', 'Drag'),
              (Icons.extension_rounded, 'ثبّت', 'Snap'),
              (Icons.lightbulb_rounded, 'تلميح', 'Hint'),
              (Icons.casino_rounded, 'عجلة الحظ', 'Wheel'),
              (Icons.flag_rounded, 'مهام', 'Missions'),
            ])
              Chip(
                avatar: Icon(icon, size: 17, color: PQColors.gold),
                label: Text(_t(ar, en)),
                backgroundColor: PQColors.surface,
                side: BorderSide(
                    color: PQColors.gold.withValues(alpha: 0.4)),
              ),
          ],
        ),
      ],
    );
  }

  static const _pieceIcons = [
    Icons.wb_sunny_rounded,
    Icons.park_rounded,
    Icons.home_rounded,
    Icons.star_rounded,
  ];
  static const _pieceColors = [
    Color(0xFFFFBB31),
    Color(0xFF2EC4B6),
    Color(0xFFF76B87),
    Color(0xFF8F3DF4),
  ];

  Widget _pieceFace(int index, {double size = 74, bool ghost = false}) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            _pieceColors[index].withValues(alpha: ghost ? 0.25 : 1),
            _pieceColors[index]
                .withValues(alpha: ghost ? 0.12 : 0.72),
          ],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: Colors.white.withValues(alpha: ghost ? 0.25 : 0.65),
          width: 2,
        ),
        boxShadow: ghost
            ? null
            : const [
                BoxShadow(
                    color: Colors.black38,
                    blurRadius: 8,
                    offset: Offset(0, 3)),
              ],
      ),
      child: Icon(_pieceIcons[index],
          size: size * 0.48,
          color: Colors.white.withValues(alpha: ghost ? 0.5 : 1)),
    );
  }

  Widget _boardBody() {
    final target = _canPlace ? _placed : -1;
    return Column(
      children: [
        Center(
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: PQColors.surface,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                  color: PQColors.gold.withValues(alpha: 0.45), width: 1.4),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var row = 0; row < 2; row++) ...[
                  if (row > 0) const SizedBox(height: 8),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var col = 0; col < 2; col++) ...[
                        if (col > 0) const SizedBox(width: 8),
                        _slot(row * 2 + col, isTarget: row * 2 + col == target),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        if (_step == OnboardingStep.hint && !_hintRevealed)
          FilledButton.icon(
            key: const ValueKey('onboarding-hint-button'),
            onPressed: () {
              setState(() => _hintRevealed = true);
              unawaited(HapticFeedback.selectionClick());
            },
            icon: const Icon(Icons.lightbulb_rounded),
            label: Text(_t('استخدم التلميح', 'Use the hint')),
            style: FilledButton.styleFrom(
              backgroundColor: PQColors.gold,
              foregroundColor: PQColors.background,
              minimumSize: const Size(190, 52),
              textStyle:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
          )
        else if (_canPlace)
          _trayPiece()
        else if (_stepDone)
          _successNote(_t('أحسنت! القطعة ثبتت في مكانها ✅',
              'Well done! The piece is home.')),
      ],
    );
  }

  Widget _slot(int index, {required bool isTarget}) {
    final filled = index < _placed || index == 3;
    return DragTarget<int>(
      onWillAcceptWithDetails: (details) => _canPlace,
      onAcceptWithDetails: (_) => _placePiece(index),
      builder: (context, candidates, _) {
        final hovering = candidates.isNotEmpty;
        return GestureDetector(
          key: ValueKey('onboarding-slot-$index'),
          onTap: _pieceSelected ? () => _placePiece(index) : null,
          child: Container(
            width: 82,
            height: 82,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: hovering || isTarget
                    ? PQColors.gold
                    : Colors.white.withValues(alpha: 0.18),
                width: hovering || isTarget ? 3 : 1.4,
              ),
              color: isTarget
                  ? PQColors.gold.withValues(alpha: 0.14)
                  : Colors.white.withValues(alpha: 0.04),
            ),
            child: Center(
              child: filled
                  ? _pieceFace(index, size: 74)
                  : _pieceFace(index, size: 74, ghost: true),
            ),
          ),
        );
      },
    );
  }

  Widget _trayPiece() {
    final piece = GestureDetector(
      key: const ValueKey('onboarding-tray-piece'),
      onTap: () => setState(() => _pieceSelected = !_pieceSelected),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: _pieceSelected ? PQColors.gold : Colors.transparent,
            width: 3,
          ),
        ),
        child: _pieceFace(_placed),
      ),
    );
    return Column(
      children: [
        Draggable<int>(
          data: _placed,
          feedback: Material(
            color: Colors.transparent,
            child: _pieceFace(_placed, size: 84),
          ),
          childWhenDragging: Opacity(opacity: 0.3, child: _pieceFace(_placed)),
          child: piece,
        ),
        const SizedBox(height: 6),
        Text(
          _pieceSelected
              ? _t('دلوقتي دوس على مكانها المضيء', 'Now tap its glowing slot')
              : _t('اسحبني 👆 أو دوس عليّا', 'Drag me, or tap me'),
          style: const TextStyle(color: PQColors.muted, fontSize: 13),
        ),
      ],
    );
  }

  Widget _successNote(String text) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Icon(Icons.check_circle_rounded, color: PQColors.success),
        const SizedBox(width: 8),
        Flexible(
          child: Text(text,
              style: const TextStyle(
                  color: PQColors.white, fontWeight: FontWeight.w700)),
        ),
      ],
    );
  }

  Widget _wheelBody(LifeQuality quality) {
    return Column(
      children: [
        Stack(
          alignment: Alignment.center,
          children: [
            AnimatedRotation(
              turns: _wheelTurns,
              duration: quality.animates
                  ? const Duration(milliseconds: 1400)
                  : Duration.zero,
              curve: Curves.easeOutCubic,
              child: CustomPaint(
                size: const Size(210, 210),
                painter: _PracticeWheelPainter(arabic: _arabic),
              ),
            ),
            Container(
              width: 54,
              height: 54,
              decoration: const BoxDecoration(
                color: PQColors.surface,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.casino_rounded,
                  color: PQColors.gold, size: 28),
            ),
            const Positioned(
              top: -2,
              child: Icon(Icons.arrow_drop_down_rounded,
                  color: PQColors.gold, size: 44),
            ),
          ],
        ),
        const SizedBox(height: 18),
        if (!_spun)
          FilledButton.icon(
            key: const ValueKey('onboarding-wheel-spin'),
            onPressed: () {
              setState(() {
                _spun = true;
                _wheelTurns += 2.625;
              });
              unawaited(HapticFeedback.mediumImpact());
            },
            icon: const Icon(Icons.refresh_rounded),
            label: Text(_t('لفّ العجلة', 'Spin the wheel')),
            style: FilledButton.styleFrom(
              backgroundColor: PQColors.gold,
              foregroundColor: PQColors.background,
              minimumSize: const Size(190, 52),
              textStyle:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
          )
        else
          _successNote(_t(
              'دي كانت لفة تدريبية. لفتك المجانية الحقيقية مستنياك كل يوم في الرئيسية!',
              'That was a practice spin. Your real free spin waits '
                  'every day on the home screen!')),
      ],
    );
  }

  Widget _missionsBody() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: PQColors.surface,
        borderRadius: BorderRadius.circular(20),
        border:
            Border.all(color: PQColors.gold.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.flag_rounded, color: PQColors.gold, size: 30),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _t('مهمة اليوم: أكمل أول مرحلة',
                          "Today's mission: finish your first stage"),
                      style: const TextStyle(
                          color: PQColors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 15.5),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _t('تدريبية — المكافآت الحقيقية في صفحة المهام',
                          'Practice — real rewards live in Missions'),
                      style: const TextStyle(
                          color: PQColors.muted, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: _missionClaimed ? 1 : 0.85,
              minHeight: 10,
              backgroundColor: PQColors.background,
              valueColor:
                  const AlwaysStoppedAnimation<Color>(PQColors.success),
            ),
          ),
          const SizedBox(height: 14),
          if (!_missionClaimed)
            FilledButton.icon(
              key: const ValueKey('onboarding-mission-claim'),
              onPressed: () {
                setState(() => _missionClaimed = true);
                unawaited(HapticFeedback.mediumImpact());
              },
              icon: const Icon(Icons.card_giftcard_rounded),
              label: Text(_t('استلم المكافأة', 'Claim reward')),
              style: FilledButton.styleFrom(
                backgroundColor: PQColors.actionGreen,
                foregroundColor: PQColors.background,
                minimumSize: const Size(0, 52),
                textStyle: const TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w800),
              ),
            )
          else
            _successNote(_t('تم الاستلام! كده هتستلم مكافآت مهامك الحقيقية ✅',
                'Claimed! That is how real mission rewards work.')),
        ],
      ),
    );
  }

  Widget _finishBody(LifeQuality quality) {
    return Column(
      children: [
        NoorAvatar(
          expression: NoorExpression.proud,
          quality: quality,
          size: 176,
          semanticsLabel: _t('نور فخورة بيك', 'Noor is proud of you'),
        ),
        const SizedBox(height: 8),
        _successNote(_t('أكملت الشرح كله — القرية مستنياك!',
            'Tutorial complete — the village awaits!')),
      ],
    );
  }
}

/// Original code-drawn practice wheel: 8 coloured segments with coin
/// dots. No numbers are promised — it is a rehearsal, not a reward.
class _PracticeWheelPainter extends CustomPainter {
  const _PracticeWheelPainter({required this.arabic});
  final bool arabic;

  static const _colors = [
    Color(0xFFFFBB31),
    Color(0xFF8F3DF4),
    Color(0xFF2EC4B6),
    Color(0xFFF76B87),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);
    for (var i = 0; i < 8; i++) {
      canvas.drawArc(
        rect,
        i * math.pi / 4,
        math.pi / 4,
        true,
        Paint()
          ..color = _colors[i % _colors.length]
          ..style = PaintingStyle.fill
          ..isAntiAlias = true,
      );
      final angle = (i + 0.5) * math.pi / 4;
      final dot = center +
          Offset(math.cos(angle) * radius * 0.72,
              math.sin(angle) * radius * 0.72);
      canvas.drawCircle(
          dot,
          radius * 0.09,
          Paint()
            ..color = Colors.white.withValues(alpha: 0.9)
            ..style = PaintingStyle.fill);
      canvas.drawCircle(
          dot,
          radius * 0.045,
          Paint()
            ..color = const Color(0xFFFFBB31)
            ..style = PaintingStyle.fill);
    }
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = PQColors.gold
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5,
    );
  }

  @override
  bool shouldRepaint(covariant _PracticeWheelPainter old) =>
      old.arabic != arabic;
}

/// Open the tutorial when it should be seen.
///
/// * First run / paused mid-tutorial: opens (resuming) and returns
///   true. Completed/skipped: does nothing and returns false, so the
///   caller can fall back to the quiet wave-3 welcome tip.
/// * [replay] (Settings / tapping Noor): always restarts from the
///   welcome step and counts the replay.
Future<bool> openOnboarding(
  BuildContext context, {
  required bool arabic,
  required bool reduceMotion,
  bool lowEndMode = false,
  bool replay = false,
  OnboardingStore store = const SharedPrefsOnboardingStore(),
}) async {
  var progress = await store.loadProgress();
  if (!context.mounted) return false;
  if (replay) {
    progress = progress.replay(now: DateTime.now());
    await store.saveProgress(progress);
    if (!context.mounted) return false;
  } else if (!progress.shouldAutoShow) {
    return false;
  }
  final navigator = Navigator.of(context);
  await navigator.push(
    MaterialPageRoute<void>(
      builder: (_) => OnboardingScreen(
        initialProgress: progress,
        store: store,
        arabic: arabic,
        reduceMotion: reduceMotion,
        lowEndMode: lowEndMode,
        onFinished: () => navigator.maybePop(),
        onSkipped: () => navigator.maybePop(),
        onPaused: () => navigator.maybePop(),
      ),
    ),
  );
  return true;
}
