/// Interactive onboarding + upgraded-Noor tip policy (pure Dart).
///
/// Everything here is presentation state only: tutorial progress and
/// how often Noor may speak. Nothing in this file can grant coins,
/// hints, wheel spins or mission rewards — the practice wheel/mission
/// inside the tutorial are explicitly reward-free rehearsals, and the
/// real economy stays server-authoritative.
///
/// Pure Dart on purpose so every rule (first-run gating, resume,
/// skip, anti-nag caps) is unit-testable without a widget tree.
library;

import '../../core/guide_policy.dart';

/// The guided first-run steps, in order. The player *does* each one:
/// drag a piece, feel it snap, spend a (practice) hint, spin a
/// (practice) wheel and claim a (practice) mission.
enum OnboardingStep {
  welcome,
  drag,
  snap,
  hint,
  wheel,
  missions,
  finish,
}

extension OnboardingStepX on OnboardingStep {
  /// Steps that require the player's hands before "next" unlocks.
  bool get interactive => switch (this) {
        OnboardingStep.drag ||
        OnboardingStep.snap ||
        OnboardingStep.hint ||
        OnboardingStep.wheel ||
        OnboardingStep.missions =>
          true,
        OnboardingStep.welcome || OnboardingStep.finish => false,
      };

  NoorExpression get expression => switch (this) {
        OnboardingStep.welcome => NoorExpression.excited,
        OnboardingStep.drag => NoorExpression.curious,
        OnboardingStep.snap => NoorExpression.encouraging,
        OnboardingStep.hint => NoorExpression.thinking,
        OnboardingStep.wheel => NoorExpression.happy,
        OnboardingStep.missions => NoorExpression.proud,
        OnboardingStep.finish => NoorExpression.proud,
      };
}

/// Upgraded Noor expressions. The first four mirror the wave-3
/// [GuideExpression] poses; the rest are new emotional beats painted
/// as code-drawn accents over the same original owl (see noor.dart).
enum NoorExpression {
  idle,
  happy,
  thinking,
  sleepy,
  excited,
  proud,
  curious,
  encouraging,
}

extension NoorExpressionX on NoorExpression {
  /// Base owl pose this expression is built on.
  GuideExpression get base => switch (this) {
        NoorExpression.idle => GuideExpression.idle,
        NoorExpression.happy ||
        NoorExpression.excited ||
        NoorExpression.proud =>
          GuideExpression.happy,
        NoorExpression.thinking || NoorExpression.curious =>
          GuideExpression.thinking,
        NoorExpression.sleepy => GuideExpression.sleepy,
        NoorExpression.encouraging => GuideExpression.idle,
      };

  static NoorExpression fromGuide(GuideExpression expression) =>
      switch (expression) {
        GuideExpression.idle => NoorExpression.idle,
        GuideExpression.happy => NoorExpression.happy,
        GuideExpression.thinking => NoorExpression.thinking,
        GuideExpression.sleepy => NoorExpression.sleepy,
      };
}

enum OnboardingStatus { notStarted, inProgress, completed, skipped }

/// Persisted tutorial progress. Survives process death so a player who
/// closes the app mid-tutorial resumes at the exact step; a player who
/// skips or finishes is never auto-shown it again (replay lives in
/// Settings and by tapping Noor on the home screen).
class OnboardingProgress {
  const OnboardingProgress({
    this.status = OnboardingStatus.notStarted,
    this.stepIndex = 0,
    this.completedSteps = const {},
    this.replayCount = 0,
    this.updatedAtMs,
  });

  static const int schemaVersion = 1;
  static const int stepCount = 7; // OnboardingStep.values.length

  final OnboardingStatus status;

  /// Step to resume at (clamped into range on read).
  final int stepIndex;
  final Set<OnboardingStep> completedSteps;

  /// How many times the player replayed from Settings/home. Replay
  /// never re-arms the first-run auto-show.
  final int replayCount;
  final int? updatedAtMs;

  OnboardingStep get step =>
      OnboardingStep.values[stepIndex.clamp(0, stepCount - 1).toInt()];

  double get fraction => switch (status) {
        OnboardingStatus.completed => 1,
        OnboardingStatus.notStarted => 0,
        _ => (stepIndex.clamp(0, stepCount - 1).toInt()) / (stepCount - 1),
      };

  /// Auto-show on first arrival home: brand-new players, and players
  /// who paused mid-tutorial (resume). Completed/skipped never again.
  bool get shouldAutoShow =>
      status == OnboardingStatus.notStarted ||
      status == OnboardingStatus.inProgress;

  bool get isResumable =>
      status == OnboardingStatus.inProgress && stepIndex > 0;

  OnboardingProgress copyWith({
    OnboardingStatus? status,
    int? stepIndex,
    Set<OnboardingStep>? completedSteps,
    int? replayCount,
    int? updatedAtMs,
  }) =>
      OnboardingProgress(
        status: status ?? this.status,
        stepIndex: (stepIndex ?? this.stepIndex)
            .clamp(0, stepCount - 1)
            .toInt(),
        completedSteps: completedSteps ?? this.completedSteps,
        replayCount: replayCount ?? this.replayCount,
        updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      );

  /// Record that [done] was performed and move to the next step (or
  /// complete the tutorial after the finish step).
  OnboardingProgress advancePast(OnboardingStep done, {DateTime? now}) {
    final completed = {...completedSteps, done};
    final next = done.index + 1;
    if (next >= stepCount) {
      return copyWith(
        status: OnboardingStatus.completed,
        stepIndex: stepCount - 1,
        completedSteps: completed,
        updatedAtMs: now?.millisecondsSinceEpoch,
      );
    }
    return copyWith(
      status: OnboardingStatus.inProgress,
      stepIndex: next,
      completedSteps: completed,
      updatedAtMs: now?.millisecondsSinceEpoch,
    );
  }

  /// Pause (close button): keep the current step for resume. This is
  /// deliberately different from [skip] — pausing is not refusing.
  OnboardingProgress pauseAt(OnboardingStep step, {DateTime? now}) =>
      copyWith(
        status: OnboardingStatus.inProgress,
        stepIndex: step.index,
        updatedAtMs: now?.millisecondsSinceEpoch,
      );

  OnboardingProgress skip({DateTime? now}) => copyWith(
        status: OnboardingStatus.skipped,
        updatedAtMs: now?.millisecondsSinceEpoch,
      );

  OnboardingProgress complete({DateTime? now}) => copyWith(
        status: OnboardingStatus.completed,
        stepIndex: stepCount - 1,
        completedSteps: OnboardingStep.values.toSet(),
        updatedAtMs: now?.millisecondsSinceEpoch,
      );

  /// Explicit replay (Settings / tapping Noor): restart at welcome,
  /// count the replay, and stay in-progress so an interrupted replay
  /// also resumes instead of vanishing.
  OnboardingProgress replay({DateTime? now}) => OnboardingProgress(
        status: OnboardingStatus.inProgress,
        stepIndex: 0,
        completedSteps: const {},
        replayCount: replayCount + 1,
        updatedAtMs: now?.millisecondsSinceEpoch,
      );

  Map<String, dynamic> toJson() => {
        'v': schemaVersion,
        'status': status.name,
        'step': stepIndex,
        'done': [for (final s in completedSteps) s.name],
        'replays': replayCount,
        if (updatedAtMs != null) 'updated': updatedAtMs,
      };

  /// Tolerant decode: unknown/corrupt fields fall back to a fresh
  /// not-started progress rather than crashing first launch.
  factory OnboardingProgress.fromJson(Map<String, dynamic> json) {
    OnboardingStatus? status;
    for (final s in OnboardingStatus.values) {
      if (s.name == json['status']) status = s;
    }
    if (status == null) return const OnboardingProgress();
    final done = <OnboardingStep>{};
    final rawDone = json['done'];
    if (rawDone is List) {
      for (final name in rawDone) {
        for (final step in OnboardingStep.values) {
          if (step.name == name) done.add(step);
        }
      }
    }
    int intOr(Object? v, int fallback) => v is int ? v : fallback;
    return OnboardingProgress(
      status: status,
      stepIndex: intOr(json['step'], 0).clamp(0, stepCount - 1).toInt(),
      completedSteps: done,
      replayCount: intOr(json['replays'], 0).clamp(0, 1 << 30).toInt(),
      updatedAtMs: json['updated'] is int ? json['updated'] as int : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is OnboardingProgress &&
      other.status == status &&
      other.stepIndex == stepIndex &&
      other.replayCount == replayCount &&
      other.completedSteps.length == completedSteps.length &&
      other.completedSteps.containsAll(completedSteps);

  @override
  int get hashCode => Object.hash(
      status, stepIndex, replayCount, Object.hashAllUnordered(completedSteps));
}

/// Arabic-first copy for each tutorial step (English mirrors it).
class OnboardingStepText {
  const OnboardingStepText({
    required this.titleAr,
    required this.titleEn,
    required this.bodyAr,
    required this.bodyEn,
  });
  final String titleAr;
  final String titleEn;
  final String bodyAr;
  final String bodyEn;
  String title(bool arabic) => arabic ? titleAr : titleEn;
  String body(bool arabic) => arabic ? bodyAr : bodyEn;
}

OnboardingStepText onboardingStepText(OnboardingStep step) => switch (step) {
      OnboardingStep.welcome => const OnboardingStepText(
          titleAr: 'أهلًا بيك في PuzzleQuest!',
          titleEn: 'Welcome to PuzzleQuest!',
          bodyAr: 'أنا نور 🦉 صاحبك في القرية. في دقيقة واحدة هعلّمك '
              'تلعب بنفسك: تسحب، تثبّت، وتكسب. جاهز؟',
          bodyEn: "I'm Noor, your village companion. In one minute "
              "I'll teach you by doing: drag, snap, and win. Ready?",
        ),
      OnboardingStep.drag => const OnboardingStepText(
          titleAr: 'اسحب القطعة',
          titleEn: 'Drag the piece',
          bodyAr: 'امسك القطعة الذهبية واسحبها لمكانها المضيء في اللوحة. '
              'تقدر كمان تدوس عليها وبعدين تدوس على مكانها.',
          bodyEn: 'Hold the golden piece and drag it to its glowing '
              'slot. You can also tap the piece, then tap its slot.',
        ),
      OnboardingStep.snap => const OnboardingStepText(
          titleAr: 'التثبيت المغناطيسي',
          titleEn: 'The magnetic snap',
          bodyAr: 'قرّب القطعة من مكانها وسيبها… هتلاقيها بتتثبت لوحدها '
              'مع اهتزازة خفيفة. دي علامة إنها صح!',
          bodyEn: 'Bring the piece near its slot and let go… it snaps '
              'in by itself with a gentle buzz. That means it is right!',
        ),
      OnboardingStep.hint => const OnboardingStepText(
          titleAr: 'زر التلميح',
          titleEn: 'The hint button',
          bodyAr: 'وقفت؟ دوس زر التلميح وهوريك قطعة ومكانها. '
              'جرّبه دلوقتي — ده تلميح تدريبي مجاني.',
          bodyEn: 'Stuck? Tap Hint and I will show you a piece and its '
              'slot. Try it now — this practice hint is free.',
        ),
      OnboardingStep.wheel => const OnboardingStepText(
          titleAr: 'عجلة الحظ اليومية',
          titleEn: 'The daily wheel',
          bodyAr: 'كل يوم ليك لفة مجانية على عجلة الحظ. '
              'لفّ العجلة التدريبية دي عشان تجرب إحساسها.',
          bodyEn: 'Every day you get a free spin on the wheel of '
              'fortune. Spin this practice wheel to feel it.',
        ),
      OnboardingStep.missions => const OnboardingStepText(
          titleAr: 'المهام والمكافآت',
          titleEn: 'Missions & rewards',
          bodyAr: 'العب كل يوم وأنجز مهام يومية وأسبوعية، واستلم '
              'مكافآتها من صفحة المهام. دوس «استلم» للتجربة.',
          bodyEn: 'Play daily, finish daily and weekly missions, and '
              'claim their rewards in Missions. Tap Claim to try.',
        ),
      OnboardingStep.finish => const OnboardingStepText(
          titleAr: 'بقيت جاهز يا بطل!',
          titleEn: 'You are ready, hero!',
          bodyAr: 'كده عرفت الأساسيات كلها. اختار أول مرحلة وابنِ '
              'قريتك قطعة قطعة. أنا هنا لو احتجتني 🦉',
          bodyEn: 'You know the basics now. Pick your first stage and '
              'build your village piece by piece. I am here if you '
              'need me.',
        ),
    };

// ---------------------------------------------------------------------
// Upgraded Noor contextual tips (anti-nag, beyond wave-3 contexts)
// ---------------------------------------------------------------------

/// New situations Noor may comment on. Each is capped hard (see
/// [NoorTipPolicy.ruleFor]): Noor is a companion, not a notification
/// channel, and she never blocks play or pushes purchases/ads.
enum NoorTipContext {
  /// Player dropped pieces wrong several times in a row.
  repeatedMiss,

  /// Board is nearly complete (encouragement, once per day).
  nearComplete,

  /// Returned after several days away.
  welcomeBack,

  /// Tutorial was paused earlier and can be resumed.
  tutorialResume,

  /// First time opening a new world.
  newWorld,
}

class NoorTipRule {
  const NoorTipRule({
    required this.cooldown,
    required this.maxPerDay,
    required this.expression,
    this.maxTotal,
  });
  final Duration cooldown;
  final int maxPerDay;
  final int? maxTotal;
  final NoorExpression expression;
}

class NoorTipPolicy {
  const NoorTipPolicy({
    this.globalGap = const Duration(minutes: 5),
    this.returningAfter = const Duration(days: 3),
  });

  /// Minimum quiet time between any two upgraded-Noor tips.
  final Duration globalGap;

  /// Absence that counts as "welcome back".
  final Duration returningAfter;

  NoorTipRule ruleFor(NoorTipContext context) => switch (context) {
        NoorTipContext.repeatedMiss => const NoorTipRule(
            cooldown: Duration(hours: 2),
            maxPerDay: 2,
            expression: NoorExpression.encouraging,
          ),
        NoorTipContext.nearComplete => const NoorTipRule(
            cooldown: Duration(hours: 4),
            maxPerDay: 1,
            expression: NoorExpression.excited,
          ),
        NoorTipContext.welcomeBack => const NoorTipRule(
            cooldown: Duration(days: 3),
            maxPerDay: 1,
            expression: NoorExpression.happy,
          ),
        NoorTipContext.tutorialResume => const NoorTipRule(
            cooldown: Duration(days: 1),
            maxPerDay: 1,
            maxTotal: 3,
            expression: NoorExpression.curious,
          ),
        NoorTipContext.newWorld => const NoorTipRule(
            cooldown: Duration(hours: 12),
            maxPerDay: 1,
            expression: NoorExpression.curious,
          ),
      };
}

GuideTipText noorTipText(NoorTipContext context) => switch (context) {
      NoorTipContext.repeatedMiss => const GuideTipText(
          ar: 'قربت! جرّب تدوّر على قطع الحواف الأول، وبص على شكل '
              'القطعة مش لونها بس.',
          en: 'Close! Try edge pieces first, and look at the shape, '
              'not only the colour.',
        ),
      NoorTipContext.nearComplete => const GuideTipText(
          ar: 'فاضل حتة صغيرة والصورة تكمل! ركّز، إنت قدها 💪',
          en: 'Just a little left and the picture is complete! '
              'Focus, you have got this.',
        ),
      NoorTipContext.welcomeBack => const GuideTipText(
          ar: 'وحشتني! القرية كانت مستنياك. نكمل من حيث وقفنا؟',
          en: 'I missed you! The village was waiting. Shall we '
              'continue where we left off?',
        ),
      NoorTipContext.tutorialResume => const GuideTipText(
          ar: 'لسه عندنا خطوات صغيرة في الشرح. نكملها بسرعة؟',
          en: 'We still have a few tutorial steps left. '
              'Shall we finish them quickly?',
          actionAr: 'أكمل الشرح',
          actionEn: 'Resume tutorial',
        ),
      NoorTipContext.newWorld => const GuideTipText(
          ar: 'عالم جديد! كل عالم ليه مراحله ومكافآته. بالتوفيق!',
          en: 'A new world! Each world has its own stages and '
              'rewards. Good luck!',
        ),
    };

/// Persisted show-history for upgraded-Noor tips (same shape and
/// day-key convention as the wave-3 guide history).
class NoorTipHistory {
  NoorTipHistory({Map<NoorTipContext, GuideContextHistory>? byContext, this.lastAnyMs})
      : byContext = byContext ?? {};

  final Map<NoorTipContext, GuideContextHistory> byContext;
  final int? lastAnyMs;

  GuideContextHistory of(NoorTipContext context) =>
      byContext[context] ?? const GuideContextHistory();

  NoorTipHistory record(NoorTipContext context, DateTime now) {
    final prev = of(context);
    final day = guideDayKey(now);
    return NoorTipHistory(
      byContext: {
        ...byContext,
        context: GuideContextHistory(
          lastShownMs: now.millisecondsSinceEpoch,
          dayKey: day,
          countOnDay: prev.dayKey == day ? prev.countOnDay + 1 : 1,
          total: prev.total + 1,
        ),
      },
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

  factory NoorTipHistory.fromJson(Map<String, dynamic> json) {
    final contexts = <NoorTipContext, GuideContextHistory>{};
    final raw = json['contexts'];
    if (raw is Map) {
      for (final context in NoorTipContext.values) {
        final value = raw[context.name];
        if (value is Map) {
          contexts[context] = GuideContextHistory.fromJson(
              value.map((k, v) => MapEntry('$k', v)));
        }
      }
    }
    return NoorTipHistory(
      byContext: contexts,
      lastAnyMs: json['last_any'] is int ? json['last_any'] as int : null,
    );
  }
}

/// The single anti-nag decision for upgraded-Noor tips. Pure.
/// A backwards clock never unlocks a tip early.
bool noorTipMayShow({
  required NoorTipContext context,
  required bool guideEnabled,
  required NoorTipHistory history,
  required DateTime now,
  NoorTipPolicy policy = const NoorTipPolicy(),
}) {
  if (!guideEnabled) return false;
  final rule = policy.ruleFor(context);
  final record = history.of(context);
  if (rule.maxTotal != null && record.total >= rule.maxTotal!) return false;
  if (record.dayKey == guideDayKey(now) &&
      record.countOnDay >= rule.maxPerDay) {
    return false;
  }
  final nowMs = now.millisecondsSinceEpoch;
  final last = record.lastShownMs;
  if (last != null && nowMs - last < rule.cooldown.inMilliseconds) {
    return false;
  }
  final lastAny = history.lastAnyMs;
  if (lastAny != null && nowMs - lastAny < policy.globalGap.inMilliseconds) {
    return false;
  }
  return true;
}

/// True when the player returns after at least
/// [NoorTipPolicy.returningAfter] away (and has played before).
bool noorIsReturning({
  required DateTime? lastSeenAt,
  required DateTime now,
  NoorTipPolicy policy = const NoorTipPolicy(),
}) =>
    lastSeenAt != null && now.difference(lastSeenAt) >= policy.returningAfter;
