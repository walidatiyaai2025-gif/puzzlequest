/// Wave-3 guide character ("Noor" the owl) presentation policy.
///
/// Pure Dart on purpose: every anti-nag decision (cooldowns, daily caps,
/// once-ever welcome, stuck detection) is unit-testable without a widget
/// tree. Nothing here can influence scoring, rewards, hints or any
/// server-authoritative state — the guide only *talks*. In particular the
/// stuck tip never grants a hint; it only suggests using the existing
/// hint button, whose economy stays server-owned.
///
/// The mascot art is original and code-drawn (see
/// `lib/widgets/guide_mascot.dart`); there are no external assets.
library;

/// Situations the guide may comment on. [dailyChallenge] has no feature in
/// this base yet: it is a ready hook for that wave — when the daily
/// challenge lands, one `GuideTipTrigger`/`GuideTips.maybeShow` call with
/// this context is all the wiring it needs (caps/text/expression included).
enum GuideContext {
  welcome,
  stuck,
  win,
  wheelReady,
  missionClaimable,
  dailyChallenge,
}

/// Mascot poses/expressions, one per emotional beat.
enum GuideExpression { idle, happy, thinking, sleepy }

/// Tunable anti-nag configuration. Defaults are deliberately quiet:
/// the guide is a companion, not a notification channel.
class GuideConfig {
  const GuideConfig({
    this.stuckAfter = const Duration(seconds: 75),
    this.globalGap = const Duration(seconds: 90),
  });

  /// No correct piece placed for this long (while actively playing)
  /// counts as "stuck". Configurable per call site / tests.
  final Duration stuckAfter;

  /// Minimum quiet time between two different tips. Welcome and win
  /// bypass it (first impression / earned celebration), but still obey
  /// their own caps below.
  final Duration globalGap;

  /// Per-context rules: cooldown between repeats, max shows per local
  /// day, max shows ever (null = no lifetime cap), how long the bubble
  /// stays before auto-dismissing, and its expression.
  GuideRule ruleFor(GuideContext context) => switch (context) {
        GuideContext.welcome => const GuideRule(
            cooldown: Duration.zero,
            maxPerDay: 1,
            maxTotal: 1,
            autoDismiss: Duration(seconds: 12),
            expression: GuideExpression.idle,
          ),
        GuideContext.stuck => const GuideRule(
            cooldown: Duration(minutes: 10),
            maxPerDay: 3,
            autoDismiss: Duration(seconds: 12),
            expression: GuideExpression.thinking,
          ),
        GuideContext.win => const GuideRule(
            cooldown: Duration(minutes: 30),
            maxPerDay: 3,
            autoDismiss: Duration(seconds: 8),
            expression: GuideExpression.happy,
          ),
        GuideContext.wheelReady => const GuideRule(
            cooldown: Duration(hours: 6),
            maxPerDay: 1,
            autoDismiss: Duration(seconds: 10),
            expression: GuideExpression.happy,
          ),
        GuideContext.missionClaimable => const GuideRule(
            cooldown: Duration(hours: 6),
            maxPerDay: 1,
            autoDismiss: Duration(seconds: 10),
            expression: GuideExpression.happy,
          ),
        GuideContext.dailyChallenge => const GuideRule(
            cooldown: Duration(hours: 6),
            maxPerDay: 1,
            autoDismiss: Duration(seconds: 10),
            expression: GuideExpression.idle,
          ),
      };
}

class GuideRule {
  const GuideRule({
    required this.cooldown,
    required this.maxPerDay,
    required this.autoDismiss,
    required this.expression,
    this.maxTotal,
  });
  final Duration cooldown;
  final int maxPerDay;
  final int? maxTotal;
  final Duration autoDismiss;
  final GuideExpression expression;
}

/// What the guide says. Arabic first (the game's primary language),
/// English mirrors it; the overlay picks by the session language.
class GuideTipText {
  const GuideTipText({
    required this.ar,
    required this.en,
    this.actionAr,
    this.actionEn,
  });
  final String ar;
  final String en;

  /// Optional call-to-action label (e.g. "Open the wheel"). The action
  /// itself is supplied by the trigger site; contexts without one are
  /// purely conversational.
  final String? actionAr;
  final String? actionEn;
}

/// Tip copy per context. Stuck rotates through gentle, genuinely useful
/// suggestions (edges first, colour clusters, preview) — never a paid
/// hint grant and never pressure to buy/watch anything.
GuideTipText guideTipText(GuideContext context, {int variant = 0}) {
  switch (context) {
    case GuideContext.welcome:
      return const GuideTipText(
        ar: 'أهلًا بيك في PuzzleQuest! أنا نور، صاحبك في القرية. '
            'اختار مرحلة وابدأ، ولو احتجتني هتلاقيني هنا.',
        en: "Welcome to PuzzleQuest! I'm Noor, your village companion. "
            "Pick a stage and start — I'll be here if you need me.",
      );
    case GuideContext.stuck:
      const variants = [
        GuideTipText(
          ar: 'حاسس إنك وقفت شوية… جرّب تبدأ بقطع الحواف والزوايا، '
              'هي أوضح علامات في الصورة.',
          en: 'Feeling stuck? Try the edge and corner pieces first — '
              'they are the clearest landmarks in the picture.',
        ),
        GuideTipText(
          ar: 'خد نفس وركّز على لون واحد: اجمع القطع اللي شبه بعض '
              'وهتلاقي الصورة بتتكوّن.',
          en: 'Take a breath and follow one colour: group similar '
              'pieces and the picture will start to form.',
        ),
        GuideTipText(
          ar: 'لو حابب، زر التلميح يقدر يدلّك على قطعة، أو شوف الصورة '
              'الكاملة لحظة من زر الصورة.',
          en: 'If you like, the Hint button can point to a piece, or '
              'peek at the full picture for a moment.',
        ),
      ];
      return variants[variant.abs() % variants.length];
    case GuideContext.win:
      return const GuideTipText(
        ar: 'برافو عليك! أكملت الصورة بنجاح. جاهز للمرحلة اللي بعدها؟',
        en: 'Well done! You completed the picture. Ready for the next stage?',
      );
    case GuideContext.wheelReady:
      return const GuideTipText(
        ar: 'عجلة الحظ اليومية جاهزة! لفتك المجانية مستنياك.',
        en: 'The daily wheel is ready! Your free spin is waiting.',
        actionAr: 'افتح العجلة',
        actionEn: 'Open the wheel',
      );
    case GuideContext.missionClaimable:
      return const GuideTipText(
        ar: 'أنجزت مهمة! في مكافأة جاهزة للاستلام في صفحة المهام.',
        en: 'Mission complete! A reward is ready to claim in Missions.',
        actionAr: 'المهام',
        actionEn: 'Missions',
      );
    case GuideContext.dailyChallenge:
      return const GuideTipText(
        ar: 'تحدي اليوم متاح دلوقتي. جرّبه واكسب مكافأة إضافية!',
        en: "Today's challenge is available now. Try it for an extra reward!",
        actionAr: 'ابدأ التحدي',
        actionEn: 'Start challenge',
      );
  }
}

/// Expression for a tip, with one contextual twist: a first-launch
/// welcome late at night is delivered sleepily.
GuideExpression guideExpressionFor(
  GuideContext context, {
  required int localHour,
  GuideConfig config = const GuideConfig(),
}) {
  if (context == GuideContext.welcome && (localHour >= 23 || localHour < 5)) {
    return GuideExpression.sleepy;
  }
  return config.ruleFor(context).expression;
}

/// Persisted show-history for one context.
class GuideContextHistory {
  const GuideContextHistory({
    this.lastShownMs,
    this.dayKey,
    this.countOnDay = 0,
    this.total = 0,
  });
  final int? lastShownMs;

  /// Local `yyyy-mm-dd` the [countOnDay] belongs to.
  final String? dayKey;
  final int countOnDay;
  final int total;

  Map<String, dynamic> toJson() => {
        if (lastShownMs != null) 'last': lastShownMs,
        if (dayKey != null) 'day': dayKey,
        'count': countOnDay,
        'total': total,
      };

  factory GuideContextHistory.fromJson(Map<String, dynamic> json) =>
      GuideContextHistory(
        lastShownMs: json['last'] is int ? json['last'] as int : null,
        dayKey: json['day'] is String ? json['day'] as String : null,
        countOnDay: json['count'] is int ? json['count'] as int : 0,
        total: json['total'] is int ? json['total'] as int : 0,
      );
}

/// Whole guide history: per-context records plus the last tip of any
/// kind (for the global quiet gap). Serialized as one JSON blob in
/// SharedPreferences by the tip service.
class GuideTipHistory {
  GuideTipHistory({Map<GuideContext, GuideContextHistory>? byContext, this.lastAnyMs})
      : byContext = byContext ?? {};

  final Map<GuideContext, GuideContextHistory> byContext;
  final int? lastAnyMs;

  GuideContextHistory of(GuideContext context) =>
      byContext[context] ?? const GuideContextHistory();

  /// Returns a new history recording a show of [context] at [now].
  GuideTipHistory record(GuideContext context, DateTime now) {
    final prev = of(context);
    final day = guideDayKey(now);
    final next = GuideContextHistory(
      lastShownMs: now.millisecondsSinceEpoch,
      dayKey: day,
      countOnDay: prev.dayKey == day ? prev.countOnDay + 1 : 1,
      total: prev.total + 1,
    );
    return GuideTipHistory(
      byContext: {...byContext, context: next},
      lastAnyMs: now.millisecondsSinceEpoch,
    );
  }

  Map<String, dynamic> toJson() => {
        'v': 1,
        if (lastAnyMs != null) 'last_any': lastAnyMs,
        'contexts': {
          for (final e in byContext.entries) e.key.name: e.value.toJson(),
        },
      };

  factory GuideTipHistory.fromJson(Map<String, dynamic> json) {
    final contexts = <GuideContext, GuideContextHistory>{};
    final raw = json['contexts'];
    if (raw is Map) {
      for (final context in GuideContext.values) {
        final value = raw[context.name];
        if (value is Map) {
          contexts[context] = GuideContextHistory.fromJson(
              value.map((k, v) => MapEntry('$k', v)));
        }
      }
    }
    return GuideTipHistory(
      byContext: contexts,
      lastAnyMs: json['last_any'] is int ? json['last_any'] as int : null,
    );
  }
}

/// Local calendar day key, e.g. `2026-12-29`. Local (not UTC) on
/// purpose: "once a day" should match the player's own day boundary.
String guideDayKey(DateTime now) {
  final local = now.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)}';
}

/// The single anti-nag decision. Pure: same inputs, same answer.
///
/// A tip may show only when the guide is enabled, its lifetime cap and
/// daily cap are not exhausted, its per-context cooldown has elapsed,
/// and (except welcome/win) the global quiet gap since the last tip of
/// any kind has elapsed. A clock that moved backwards never unlocks a
/// tip early: negative elapsed time is treated as "not yet".
bool guideMayShow({
  required GuideContext context,
  required bool guideEnabled,
  required GuideTipHistory history,
  required DateTime now,
  GuideConfig config = const GuideConfig(),
}) {
  if (!guideEnabled) return false;
  final rule = config.ruleFor(context);
  final record = history.of(context);
  if (rule.maxTotal != null && record.total >= rule.maxTotal!) return false;
  if (record.dayKey == guideDayKey(now) && record.countOnDay >= rule.maxPerDay) {
    return false;
  }
  final nowMs = now.millisecondsSinceEpoch;
  final last = record.lastShownMs;
  if (last != null && nowMs - last < rule.cooldown.inMilliseconds) {
    return false;
  }
  final bypassGap =
      context == GuideContext.welcome || context == GuideContext.win;
  final lastAny = history.lastAnyMs;
  if (!bypassGap &&
      lastAny != null &&
      nowMs - lastAny < config.globalGap.inMilliseconds) {
    return false;
  }
  return true;
}

/// True when the player has been actively playing without placing a
/// correct piece for at least [GuideConfig.stuckAfter]. Callers own the
/// "actively playing" part (not paused/loading/backgrounded) by only
/// advancing [lastPlacementAt] while play is actually happening.
bool guideIsStuck({
  required DateTime lastPlacementAt,
  required DateTime now,
  GuideConfig config = const GuideConfig(),
}) =>
    now.difference(lastPlacementAt) >= config.stuckAfter;

/// Priority when a tip is already on screen: welcome and win may replace
/// a lesser tip; nothing replaces them, and equal/lesser tips are
/// dropped rather than queued (no backlog of nagging).
int guidePriority(GuideContext context) => switch (context) {
      GuideContext.welcome => 3,
      GuideContext.win => 3,
      GuideContext.missionClaimable => 2,
      GuideContext.wheelReady => 2,
      GuideContext.dailyChallenge => 2,
      GuideContext.stuck => 1,
    };

// ---------------------------------------------------------------------------
// First-time user experience (FTUE): first puzzle in under 60 seconds.
//
// Design contract, enforced by tests + tools/contracts:
// * No account wall, rewarded ad, shop, wheel or mission prompt may stand
//   between first launch and the first draggable piece. Language defaults
//   from the device/session (Arabic first) and is changeable later; the
//   welcome step is a single tap, not a carousel.
// * The whole guided path budgets 53s and the player is *inside* the first
//   puzzle after step 2 (15s budget). Steps 3-5 teach by doing on that
//   real 16-piece board (largest pieces the game ships), never on a fake
//   demo that must be replayed for real.
// * Every step is skippable, progress is persisted after each step, and an
//   interrupted FTUE resumes at the next unfinished step instead of
//   restarting. Returning players who already finished a puzzle never see
//   it. Skipping/completing grants nothing: rewards stay server-owned.
//
// Wiring (owned by main/screens/gameplay, not this file): on first launch
// route straight to the first bundled/unlocked level with
// `FtueProgress.nextStep` driving the guide bubble (GuideTips), call
// `progress.advance(step)` + persist `toJson()` on each real action
// (first drag, first snap, preview/hint open, completion), and honour
// `FtuePlan.requiresAccountBeforeFirstPuzzle == false` by offering guest/
// offline practice instead of a login wall.
// ---------------------------------------------------------------------------

/// Ordered FTUE steps. Declaration order is the teaching order.
enum FtueStep {
  languageAndWelcome,
  startFirstPuzzle,
  dragFirstPiece,
  snapFirstPiece,
  previewOrHint,
  celebrateAndNext,
}

/// One FTUE step: time budget, bilingual copy and whether it may block
/// the puzzle (only the two pre-puzzle steps may, and only briefly).
class FtueStepSpec {
  const FtueStepSpec({
    required this.step,
    required this.budget,
    required this.text,
    required this.skippable,
    required this.blocksPuzzle,
  });
  final FtueStep step;

  /// Target seconds a new player needs for this step. Budgets are a
  /// product contract (sum < 60s), not a countdown shown to the player:
  /// exceeding one never fails, locks or shames anyone.
  final Duration budget;
  final GuideTipText text;
  final bool skippable;
  final bool blocksPuzzle;
}

/// The FTUE plan and its hard limits.
class FtuePlan {
  const FtuePlan();

  /// First board uses the largest pieces the game ships (16), matching
  /// extra-large accessibility mode, so the first success is easy to aim.
  static const int firstPuzzlePieceCount = 16;

  /// Nothing monetised or account-shaped gates the first puzzle.
  static const bool requiresAccountBeforeFirstPuzzle = false;
  static const bool requiresRewardedAdBeforeFirstPuzzle = false;
  static const bool showsShopOrWheelBeforeFirstPuzzle = false;

  /// Hard ceiling for the whole guided path.
  static const Duration maxTotalBudget = Duration(seconds: 60);

  static const List<FtueStepSpec> steps = [
    FtueStepSpec(
      step: FtueStep.languageAndWelcome,
      budget: Duration(seconds: 8),
      skippable: true,
      blocksPuzzle: true,
      text: GuideTipText(
        ar: 'أهلًا بيك في PuzzleQuest! أنا نور. دوس «العب» وهنبدأ أول صورة على طول.',
        en: "Welcome to PuzzleQuest! I'm Noor. Tap Play and we'll start your first picture right away.",
        actionAr: 'العب',
        actionEn: 'Play',
      ),
    ),
    FtueStepSpec(
      step: FtueStep.startFirstPuzzle,
      budget: Duration(seconds: 7),
      skippable: true,
      blocksPuzzle: true,
      text: GuideTipText(
        ar: 'دي أول صورة ليك: ١٦ قطعة كبيرة بس. يلا بينا!',
        en: 'This is your first picture: just 16 big pieces. Let\'s go!',
        actionAr: 'ابدأ الصورة',
        actionEn: 'Start puzzle',
      ),
    ),
    FtueStepSpec(
      step: FtueStep.dragFirstPiece,
      budget: Duration(seconds: 15),
      skippable: true,
      blocksPuzzle: false,
      text: GuideTipText(
        ar: 'اسحب أي قطعة من تحت وحركها فوق اللوحة.',
        en: 'Drag any piece from the tray and move it over the board.',
      ),
    ),
    FtueStepSpec(
      step: FtueStep.snapFirstPiece,
      budget: Duration(seconds: 10),
      skippable: true,
      blocksPuzzle: false,
      text: GuideTipText(
        ar: 'قرّب القطعة من مكانها وهتلزق لوحدها. جرّب قطع الحواف الأول!',
        en: 'Bring the piece near its spot and it will snap in. Try edge pieces first!',
      ),
    ),
    FtueStepSpec(
      step: FtueStep.previewOrHint,
      budget: Duration(seconds: 8),
      skippable: true,
      blocksPuzzle: false,
      text: GuideTipText(
        ar: 'لو وقفت، شوف الصورة الكاملة لحظة أو استخدم التلميح.',
        en: 'If you get stuck, peek at the full picture or use a hint.',
      ),
    ),
    FtueStepSpec(
      step: FtueStep.celebrateAndNext,
      budget: Duration(seconds: 5),
      skippable: true,
      blocksPuzzle: false,
      text: GuideTipText(
        ar: 'برافو! كده عرفت الأساسيات. القرية مستنياك تكملها صورة ورا صورة.',
        en: 'Well done! That is everything you need. The village is waiting, one picture at a time.',
        actionAr: 'كمّل',
        actionEn: 'Continue',
      ),
    ),
  ];

  /// Sum of every step budget (53s with the defaults above).
  static Duration get totalBudget =>
      steps.fold(Duration.zero, (sum, spec) => sum + spec.budget);

  /// Budget until the player is inside the first puzzle (15s): only the
  /// blocking pre-puzzle steps count.
  static Duration get budgetToFirstPuzzle => steps
      .where((spec) => spec.blocksPuzzle)
      .fold(Duration.zero, (sum, spec) => sum + spec.budget);

  static FtueStepSpec specFor(FtueStep step) =>
      steps.firstWhere((spec) => spec.step == step);
}

/// Persisted FTUE progress. Immutable; [advance]/[skip] return the next
/// value to store (SharedPreferences JSON, next to the guide history).
class FtueProgress {
  const FtueProgress({
    this.completedSteps = const {},
    this.startedAtMs,
    this.skipped = false,
  });

  final Set<FtueStep> completedSteps;

  /// First-launch timestamp for the <60s budget check; null until started.
  final int? startedAtMs;
  final bool skipped;

  bool get isComplete =>
      FtueStep.values.every(completedSteps.contains);

  /// Next step to teach, or null when finished/skipped. This is also the
  /// resume point after the app is killed mid-FTUE.
  FtueStep? get nextStep {
    if (skipped || isComplete) return null;
    for (final step in FtueStep.values) {
      if (!completedSteps.contains(step)) return step;
    }
    return null;
  }

  bool get isInsideFirstPuzzle =>
      completedSteps.contains(FtueStep.startFirstPuzzle);

  /// Record a real player action. Idempotent (re-advancing a done step is
  /// a no-op) and order-tolerant (a fast player who snaps before the drag
  /// tip renders still gets credit for both once each action fires).
  FtueProgress advance(FtueStep step, {DateTime? now}) {
    if (skipped || completedSteps.contains(step)) return this;
    return FtueProgress(
      completedSteps: {...completedSteps, step},
      startedAtMs: startedAtMs ?? now?.millisecondsSinceEpoch,
      skipped: skipped,
    );
  }

  /// Skip the rest forever. Skipping is a first-class choice, offered on
  /// every step, and never punished or re-prompted.
  FtueProgress skip() => FtueProgress(
        completedSteps: completedSteps,
        startedAtMs: startedAtMs,
        skipped: true,
      );

  /// Whether the guided path is still inside its 60s budget. Unknown
  /// start time counts as inside (never block a player on missing data).
  bool withinBudget(DateTime now) {
    final started = startedAtMs;
    if (started == null) return true;
    final elapsedMs = now.millisecondsSinceEpoch - started;
    return elapsedMs >= 0 && elapsedMs < FtuePlan.maxTotalBudget.inMilliseconds;
  }

  Map<String, dynamic> toJson() => {
        'v': 1,
        'steps': [for (final step in completedSteps) step.name],
        if (startedAtMs != null) 'started_at_ms': startedAtMs,
        'skipped': skipped,
      };

  /// Tolerant decode: unknown step names are dropped, garbage becomes a
  /// fresh (not skipped, not complete) progress.
  factory FtueProgress.fromJson(Map<String, dynamic> json) {
    final raw = json['steps'];
    final steps = <FtueStep>{};
    if (raw is List) {
      for (final value in raw) {
        for (final step in FtueStep.values) {
          if (step.name == value) steps.add(step);
        }
      }
    }
    return FtueProgress(
      completedSteps: steps,
      startedAtMs:
          json['started_at_ms'] is int ? json['started_at_ms'] as int : null,
      skipped: json['skipped'] == true,
    );
  }
}

/// Whether FTUE should run at all. A player who already completed any
/// puzzle (e.g. reinstalled, or finished before this shipped) is never
/// sent back to school; a disabled guide suppresses the bubbles but the
/// direct-to-first-puzzle routing should still apply.
bool ftueShouldRun({
  required FtueProgress progress,
  required bool hasCompletedAnyPuzzle,
  bool guideEnabled = true,
}) =>
    guideEnabled &&
    !hasCompletedAnyPuzzle &&
    !progress.skipped &&
    !progress.isComplete;

/// Copy for [step] in the player's language (`arabic` mirrors
/// `PuzzleSession.arabic`; direction is RTL iff Arabic).
({String body, String? action, bool isRtl}) ftueStepCopy(
  FtueStep step, {
  required bool arabic,
}) {
  final text = FtuePlan.specFor(step).text;
  return (
    body: arabic ? text.ar : text.en,
    action: arabic ? text.actionAr : text.actionEn,
    isRtl: arabic,
  );
}
