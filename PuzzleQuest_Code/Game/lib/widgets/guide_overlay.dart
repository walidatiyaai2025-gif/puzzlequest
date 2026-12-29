import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/guide_policy.dart';
import '../core/life_motion_policy.dart';
import '../core/session.dart';
import '../core/theme.dart';
import 'guide_mascot.dart';
import 'life_effects.dart';

/// Wave-3 guide character runtime: tip service, speech-bubble overlay
/// and a declarative trigger widget.
///
/// Integration is deliberately one line per context:
/// * [GuideOverlay] sits once in `main.dart`'s app-level stack;
/// * screens drop a [GuideTipTrigger] where the relevant state is known
///   (wheel free spin, claimable mission, win screen) or call
///   [GuideTips.maybeShow] directly (welcome, stuck timer, and the
///   future daily challenge when that feature lands).
///
/// All anti-nag rules live in `core/guide_policy.dart`; history persists
/// in SharedPreferences under one JSON key, following the existing
/// session-preference pattern. The guide never grants anything — its
/// optional action button only navigates where the trigger site says.

/// One tip currently (or about to be) on screen.
class GuideTip {
  const GuideTip({
    required this.context,
    required this.text,
    required this.expression,
    required this.autoDismiss,
    this.onAction,
  });
  final GuideContext context;
  final GuideTipText text;
  final GuideExpression expression;
  final Duration autoDismiss;
  final VoidCallback? onAction;
}

/// Serializes tip decisions and owns the visible tip.
///
/// A tip is counted against its caps when it is *shown*, not when it is
/// dismissed, so dismissing early never earns a repeat. Lesser tips
/// never interrupt or queue behind a visible one; welcome/win may
/// replace a lesser tip (see [guidePriority]).
class GuideTips {
  GuideTips({
    Future<GuideTipHistory> Function()? loadHistory,
    Future<void> Function(GuideTipHistory)? saveHistory,
    DateTime Function()? now,
    this.config = const GuideConfig(),
  })  : _loadHistory = loadHistory ?? _loadFromPrefs,
        _saveHistory = saveHistory ?? _saveToPrefs,
        _now = now ?? DateTime.now;

  static final GuideTips instance = GuideTips();

  static const historyKey = 'puzzlequest.guide.history_v1';

  final GuideConfig config;
  final Future<GuideTipHistory> Function() _loadHistory;
  final Future<void> Function(GuideTipHistory) _saveHistory;
  final DateTime Function() _now;

  final ValueNotifier<GuideTip?> current = ValueNotifier<GuideTip?>(null);

  Future<void> _queue = Future<void>.value();
  GuideTipHistory? _historyCache;

  static Future<GuideTipHistory> _loadFromPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(historyKey);
      if (raw == null) return GuideTipHistory();
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return GuideTipHistory.fromJson(
            decoded.map((k, v) => MapEntry('$k', v)));
      }
    } catch (_) {
      // Corrupt history must never break the game; start quiet-fresh.
    }
    return GuideTipHistory();
  }

  static Future<void> _saveToPrefs(GuideTipHistory history) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(historyKey, jsonEncode(history.toJson()));
    } catch (_) {
      // Persistence is best-effort anti-nag state, not game state.
    }
  }

  /// Ask to show the tip for [context]. Returns true when it was shown.
  ///
  /// [guideEnabled] is the player's settings toggle; when off this is a
  /// no-op and nothing is recorded, so re-enabling later still allows a
  /// first welcome.
  Future<bool> maybeShow({
    required GuideContext context,
    required bool guideEnabled,
    VoidCallback? onAction,
  }) {
    final completer = Completer<bool>();
    _queue = _queue.then((_) async {
      try {
        completer.complete(await _maybeShow(
          context: context,
          guideEnabled: guideEnabled,
          onAction: onAction,
        ));
      } catch (_) {
        if (!completer.isCompleted) completer.complete(false);
      }
    });
    return completer.future;
  }

  Future<bool> _maybeShow({
    required GuideContext context,
    required bool guideEnabled,
    VoidCallback? onAction,
  }) async {
    if (!guideEnabled) return false;
    final visible = current.value;
    if (visible != null &&
        guidePriority(context) <= guidePriority(visible.context)) {
      return false;
    }
    final history = _historyCache ??= await _loadHistory();
    final now = _now();
    if (!guideMayShow(
      context: context,
      guideEnabled: guideEnabled,
      history: history,
      now: now,
      config: config,
    )) {
      return false;
    }
    final variant = history.of(context).total;
    final updated = history.record(context, now);
    _historyCache = updated;
    await _saveHistory(updated);
    current.value = GuideTip(
      context: context,
      text: guideTipText(context, variant: variant),
      expression: guideExpressionFor(context,
          localHour: now.toLocal().hour, config: config),
      autoDismiss: config.ruleFor(context).autoDismiss,
      onAction: onAction,
    );
    return true;
  }

  /// Dismiss the visible tip (per-tip dismiss). Caps already counted it.
  void dismiss() => current.value = null;

  /// Test seam: forget cached history and any visible tip.
  @visibleForTesting
  void resetForTest() {
    _historyCache = null;
    current.value = null;
    _queue = Future<void>.value();
  }
}

/// Declarative trigger: fires [GuideTips.maybeShow] when [when] first
/// becomes true (and again on each false→true edge; the policy caps
/// decide whether anything actually appears). Renders nothing.
class GuideTipTrigger extends StatefulWidget {
  const GuideTipTrigger({
    super.key,
    required this.session,
    required this.context,
    required this.when,
    this.onAction,
  });

  final PuzzleSession session;
  final GuideContext context;
  final bool when;
  final VoidCallback? onAction;

  @override
  State<GuideTipTrigger> createState() => _GuideTipTriggerState();
}

class _GuideTipTriggerState extends State<GuideTipTrigger> {
  bool _firedForThisEdge = false;
  Timer? _delay;

  void _maybeFire() {
    if (!widget.when) {
      _firedForThisEdge = false;
      _delay?.cancel();
      return;
    }
    if (_firedForThisEdge) return;
    _firedForThisEdge = true;
    // Wheel/mission/daily tips wait a beat so a first-launch welcome
    // (fired from main) lands first instead of replacing — and thereby
    // consuming — them. Win celebrations are immediate.
    final wait = widget.context == GuideContext.win
        ? Duration.zero
        : const Duration(milliseconds: 1200);
    _delay?.cancel();
    _delay = Timer(wait, () {
      if (!mounted || !widget.when) return;
      unawaited(GuideTips.instance.maybeShow(
        context: widget.context,
        guideEnabled: widget.session.guideEnabled,
        onAction: widget.onAction,
      ));
    });
  }

  @override
  void dispose() {
    _delay?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _maybeFire();
  }

  @override
  void didUpdateWidget(covariant GuideTipTrigger oldWidget) {
    super.didUpdateWidget(oldWidget);
    _maybeFire();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// App-level speech bubble + mascot. Place once above the navigator
/// (see `main.dart`); it renders nothing until a tip is shown, and only
/// the bubble itself absorbs touches — the game stays playable around it.
///
/// RTL-safe: anchored with [PositionedDirectional] and laid out in the
/// ambient direction, so in Arabic Noor sits at the start (right) with
/// the bubble flowing leftwards, mirrored in English.
class GuideOverlay extends StatefulWidget {
  const GuideOverlay({super.key, required this.session, this.tips});

  final PuzzleSession session;

  /// Injectable for tests; defaults to [GuideTips.instance].
  final GuideTips? tips;

  @override
  State<GuideOverlay> createState() => _GuideOverlayState();
}

class _GuideOverlayState extends State<GuideOverlay> {
  GuideTips get _tips => widget.tips ?? GuideTips.instance;
  Timer? _autoDismiss;
  GuideTip? _timedTip;

  void _syncTimer(GuideTip? tip) {
    if (identical(tip, _timedTip)) return;
    _timedTip = tip;
    _autoDismiss?.cancel();
    if (tip != null) {
      _autoDismiss = Timer(tip.autoDismiss, () {
        if (mounted && identical(_tips.current.value, tip)) {
          _tips.dismiss();
        }
      });
    }
  }

  @override
  void dispose() {
    _autoDismiss?.cancel();
    super.dispose();
  }

  /// Bottom inset per context: the stuck tip floats above the piece
  /// tray + tool row so it never covers the pieces the player is
  /// choosing between; elsewhere it sits above the bottom navigation.
  double _bottomInset(GuideContext context) =>
      context == GuideContext.stuck ? 296 : 84;

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    if (!session.guideEnabled) {
      // Globally dismissed (settings toggle or the bubble's hide
      // button): clear any visible tip and render nothing.
      if (_tips.current.value != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _tips.dismiss());
      }
      return const SizedBox.shrink();
    }
    // Guide quality: village-life off must not hide Noor (own toggle),
    // but reduced motion stills her and low-end mode thins animation.
    final quality = lifeQualityOf(
      context,
      lifeEffectsEnabled: true,
      reduceMotion: session.reduceMotion,
      lowEndMode: session.lowEndMode,
    );
    final still = !quality.animates;
    return ValueListenableBuilder<GuideTip?>(
      valueListenable: _tips.current,
      builder: (context, tip, _) {
        _syncTimer(tip);
        // Positioned must be a direct Stack child (GuideOverlay is
        // placed in main.dart's app stack), so positioning wraps the
        // AnimatedSwitcher rather than living inside it.
        return PositionedDirectional(
          start: 10,
          end: 10,
          bottom: tip == null ? 84 : _bottomInset(tip.context),
          child: AnimatedSwitcher(
          duration: still
              ? Duration.zero
              : const Duration(milliseconds: 260),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.18),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          ),
            child: tip == null
                ? const SizedBox.shrink(key: ValueKey('guide-none'))
                : _bubble(context, tip, quality),
          ),
        );
      },
    );
  }

  Widget _bubble(BuildContext context, GuideTip tip, LifeQuality quality) {
    final session = widget.session;
    final arabic = session.arabic;
    final text = arabic ? tip.text.ar : tip.text.en;
    final actionLabel = arabic ? tip.text.actionAr : tip.text.actionEn;
    return SafeArea(
      key: ValueKey('guide-tip-${tip.context.name}'),
        top: false,
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                GuideMascot(
                  expression: tip.expression,
                  quality: quality,
                  size: 68,
                  semanticsLabel:
                      session.tr('نور، مرشد اللعبة', 'Noor, the game guide'),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Material(
                    color: PQColors.surface,
                    elevation: 8,
                    shadowColor: Colors.black54,
                    borderRadius: BorderRadius.circular(18),
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                            color: PQColors.gold.withValues(alpha: 0.55),
                            width: 1.2),
                      ),
                      padding: const EdgeInsets.fromLTRB(12, 10, 6, 8),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Semantics(
                                  liveRegion: true,
                                  child: Text(
                                    text,
                                    style: const TextStyle(
                                      color: PQColors.white,
                                      fontSize: 13.5,
                                      height: 1.35,
                                    ),
                                  ),
                                ),
                              ),
                              IconButton(
                                key: const ValueKey('guide-tip-dismiss'),
                                tooltip: session.tr('إغلاق', 'Dismiss'),
                                visualDensity: VisualDensity.compact,
                                constraints: const BoxConstraints.tightFor(
                                    width: 36, height: 36),
                                padding: EdgeInsets.zero,
                                onPressed: _tips.dismiss,
                                icon: const Icon(Icons.close_rounded,
                                    size: 19, color: PQColors.muted),
                              ),
                            ],
                          ),
                          // Wrap, not Row: action + hide labels must
                          // never overflow the bubble on narrow widths.
                          Wrap(
                            children: [
                              if (actionLabel != null && tip.onAction != null)
                                TextButton(
                                  key: const ValueKey('guide-tip-action'),
                                  style: TextButton.styleFrom(
                                    foregroundColor: PQColors.gold,
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 4),
                                  ),
                                  onPressed: () {
                                    final action = tip.onAction;
                                    _tips.dismiss();
                                    action?.call();
                                  },
                                  child: Text(actionLabel,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w800)),
                                ),
                              TextButton(
                                key: const ValueKey('guide-tip-hide'),
                                style: TextButton.styleFrom(
                                  foregroundColor: PQColors.muted,
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 4),
                                ),
                                onPressed: () {
                                  _tips.dismiss();
                                  unawaited(session.setGuideEnabled(false));
                                },
                                child: Text(
                                  session.tr('إخفاء المرشد', 'Hide guide'),
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
    );
  }
}
