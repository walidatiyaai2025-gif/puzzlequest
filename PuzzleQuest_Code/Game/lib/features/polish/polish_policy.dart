import 'dart:math' as math;

import '../settings/performance_policy.dart';
import '../settings/settings_state.dart';

/// Pure polish policy (no Flutter imports): screen-state copy, retry
/// backoff, micro-animation specs, coin-flight / star-burst geometry,
/// image-decode sizing, lazy-list thresholds, a 60fps frame guard and
/// accessibility floors. Widgets in `polish_widgets.dart` /
/// `polish_perf.dart` are thin renderers over these rules, so every
/// number below is unit-tested in `test/polish_policy_test.dart`.
///
/// Presentation only: nothing here touches rewards, scoring or any
/// server-authoritative state.

// ---------------------------------------------------------------- states

/// The five states every main screen must design for. `content` is the
/// happy path; the other four are what this wave adds everywhere.
enum PqScreenState { loading, content, empty, error, offline }

/// Main screens covered by the designed-state catalog.
enum PqMainScreen {
  home,
  journey,
  shop,
  social,
  profile,
  events,
  wallet,
  gameplay,
}

/// Designed Arabic-first copy for one (screen, state) pair.
class PqStateCopy {
  const PqStateCopy({
    required this.titleAr,
    required this.titleEn,
    required this.bodyAr,
    required this.bodyEn,
    this.actionAr,
    this.actionEn,
  });

  final String titleAr;
  final String titleEn;
  final String bodyAr;
  final String bodyEn;

  /// Primary action label (retry / explore / reconnect); null = none.
  final String? actionAr;
  final String? actionEn;

  String title(bool arabic) => arabic ? titleAr : titleEn;
  String body(bool arabic) => arabic ? bodyAr : bodyEn;
  String? action(bool arabic) => arabic ? actionAr : actionEn;
}

const _retryAr = 'إعادة المحاولة';
const _retryEn = 'Retry';

/// Copy catalog. Offline copy always reassures that progress is saved
/// on-device (true: offline journal) and never promises a reward.
abstract final class PqStateCatalog {
  static PqStateCopy copyFor(PqMainScreen screen, PqScreenState state) {
    if (state == PqScreenState.content) {
      throw ArgumentError('content has no placeholder copy');
    }
    return switch ((screen, state)) {
      (_, PqScreenState.loading) => const PqStateCopy(
          titleAr: 'جارٍ التحميل…',
          titleEn: 'Loading…',
          bodyAr: 'لحظات ونجهّز لك كل شيء.',
          bodyEn: 'One moment while we get everything ready.',
        ),
      (_, PqScreenState.offline) => const PqStateCopy(
          titleAr: 'أنت غير متصل بالإنترنت',
          titleEn: 'You are offline',
          bodyAr:
              'تقدّمك محفوظ على الجهاز وسيُزامَن تلقائيًا عند عودة الاتصال. يمكنك متابعة اللعب في المراحل المحمّلة.',
          bodyEn:
              'Your progress is saved on this device and will sync when you reconnect. Downloaded stages stay playable.',
          actionAr: _retryAr,
          actionEn: _retryEn,
        ),
      (_, PqScreenState.error) => const PqStateCopy(
          titleAr: 'حدث خطأ غير متوقع',
          titleEn: 'Something went wrong',
          bodyAr: 'لم نفقد أي تقدّم. جرّب مرة أخرى بعد لحظات.',
          bodyEn: 'No progress was lost. Please try again in a moment.',
          actionAr: _retryAr,
          actionEn: _retryEn,
        ),
      (PqMainScreen.home, PqScreenState.empty) => const PqStateCopy(
          titleAr: 'لا توجد عوالم منشورة بعد',
          titleEn: 'No worlds published yet',
          bodyAr: 'عوالم جديدة في الطريق. عد قريبًا لتبدأ المغامرة!',
          bodyEn: 'New worlds are on the way. Come back soon!',
          actionAr: _retryAr,
          actionEn: _retryEn,
        ),
      (PqMainScreen.journey, PqScreenState.empty) => const PqStateCopy(
          titleAr: 'رحلتك تبدأ من هنا',
          titleEn: 'Your journey starts here',
          bodyAr: 'أكمل أول مرحلة لتظهر محطاتك على الخريطة.',
          bodyEn: 'Finish your first stage to light up the map.',
          actionAr: 'ابدأ اللعب',
          actionEn: 'Start playing',
        ),
      (PqMainScreen.shop, PqScreenState.empty) => const PqStateCopy(
          titleAr: 'المتجر فارغ حاليًا',
          titleEn: 'The shop is empty right now',
          bodyAr: 'لا توجد عروض متاحة في الوقت الحالي. عد لاحقًا!',
          bodyEn: 'No offers are available at the moment. Check back later!',
          actionAr: _retryAr,
          actionEn: _retryEn,
        ),
      (PqMainScreen.social, PqScreenState.empty) => const PqStateCopy(
          titleAr: 'لا يوجد أصدقاء بعد',
          titleEn: 'No friends yet',
          bodyAr: 'ادعُ أصدقاءك وتحدَّهم في سباقات البازل.',
          bodyEn: 'Invite friends and challenge them to puzzle races.',
          actionAr: 'دعوة صديق',
          actionEn: 'Invite a friend',
        ),
      (PqMainScreen.profile, PqScreenState.empty) => const PqStateCopy(
          titleAr: 'ملفك بانتظار إنجازاتك',
          titleEn: 'Your profile awaits your wins',
          bodyAr: 'العب مرحلتك الأولى لتظهر نجومك وشاراتك هنا.',
          bodyEn: 'Play your first stage to see stars and badges here.',
          actionAr: 'ابدأ اللعب',
          actionEn: 'Start playing',
        ),
      (PqMainScreen.events, PqScreenState.empty) => const PqStateCopy(
          titleAr: 'لا فعاليات جارية الآن',
          titleEn: 'No live events right now',
          bodyAr: 'فعاليات وجوائز جديدة قادمة قريبًا. تابعنا!',
          bodyEn: 'New events and prizes are coming soon. Stay tuned!',
        ),
      (PqMainScreen.wallet, PqScreenState.empty) => const PqStateCopy(
          titleAr: 'لا حركات بعد',
          titleEn: 'No activity yet',
          bodyAr: 'ستظهر هنا عملاتك وجواهرك التي تكسبها وتنفقها.',
          bodyEn: 'Coins and gems you earn or spend will appear here.',
        ),
      (PqMainScreen.gameplay, PqScreenState.empty) => const PqStateCopy(
          titleAr: 'المرحلة غير متاحة',
          titleEn: 'Stage unavailable',
          bodyAr: 'هذه المرحلة تحتاج إلى تحميل أولًا.',
          bodyEn: 'This stage needs to be downloaded first.',
          actionAr: 'تحميل المرحلة',
          actionEn: 'Download stage',
        ),
      // content is rejected above; unreachable, satisfies exhaustiveness.
      (_, PqScreenState.content) => throw StateError('unreachable'),
    };
  }

  /// Resolve which state to show. Offline wins over error (it explains
  /// the error), error wins over empty (empty data may be the failure),
  /// and loading only shows when there is nothing to display yet —
  /// a refresh over existing content must never blank the screen.
  static PqScreenState resolve({
    required bool loading,
    required bool hasContent,
    required bool hasError,
    required bool offline,
  }) {
    if (hasContent) return PqScreenState.content;
    if (offline) return PqScreenState.offline;
    if (hasError) return PqScreenState.error;
    if (loading) return PqScreenState.loading;
    return PqScreenState.empty;
  }

  /// Skeleton placeholder rows for a loading screen, scaled by tier so
  /// low-end devices don't paint a wall of shimmer.
  static int skeletonCount(PqGraphicsQuality quality) => switch (quality) {
        PqGraphicsQuality.low => 3,
        PqGraphicsQuality.medium => 5,
        PqGraphicsQuality.high => 6,
      };
}

/// Exponential retry backoff with a cap and a give-up point, so a dead
/// server is never hammered by an auto-retrying error screen.
abstract final class PqRetryPolicy {
  static const int maxAutoRetries = 3;
  static const Duration base = Duration(milliseconds: 800);
  static const Duration cap = Duration(seconds: 8);

  /// Delay before retry number [attempt] (0-based), or null when the
  /// auto-retry budget is exhausted (manual retry stays available).
  static Duration? delayForAttempt(int attempt) {
    if (attempt < 0 || attempt >= maxAutoRetries) return null;
    final ms = base.inMilliseconds << attempt;
    return ms >= cap.inMilliseconds ? cap : Duration(milliseconds: ms);
  }
}

// ------------------------------------------------------------ micro-motion

/// Micro-animation durations. Reduced motion collapses every one to
/// zero (instant state change, same information); low tier shortens
/// decorative motion to protect the frame budget.
abstract final class PqMicroMotion {
  static const Duration press = Duration(milliseconds: 90);
  static const Duration cardEntry = Duration(milliseconds: 320);
  static const Duration coinFly = Duration(milliseconds: 750);
  static const Duration starBurst = Duration(milliseconds: 650);
  static const Duration stateSwap = Duration(milliseconds: 240);

  /// Press scale: a subtle 4% squash; 1.0 (none) under reduced motion.
  static double pressScale({bool reducedMotion = false}) =>
      reducedMotion ? 1.0 : 0.96;

  static Duration resolve(
    Duration normal, {
    bool reducedMotion = false,
    PqGraphicsQuality quality = PqGraphicsQuality.medium,
  }) {
    if (reducedMotion) return Duration.zero;
    if (quality == PqGraphicsQuality.low) {
      return Duration(milliseconds: (normal.inMilliseconds * 0.7).round());
    }
    return normal;
  }

  /// Stagger delay for card [index] entering a list. Capped so the
  /// 30th card doesn't wait a second; zero under reduced motion.
  static Duration staggerFor(int index, {bool reducedMotion = false}) {
    if (reducedMotion || index <= 0) return Duration.zero;
    final step = math.min(index, 8);
    return Duration(milliseconds: 45 * step);
  }
}

/// One coin on its flight to the wallet: quadratic-bezier position plus
/// a scale that shrinks as it lands. Pure geometry for the overlay.
class PqCoinFlight {
  const PqCoinFlight({required this.index, required this.total});

  final int index;
  final int total;

  /// Coins shown for a reward: enough to feel rich, capped by tier
  /// particle budget and never more than the reward itself.
  static int coinCount({
    required int rewardCoins,
    required PqPerformanceBudget budget,
    bool reducedMotion = false,
  }) {
    if (reducedMotion || rewardCoins <= 0) return 0;
    return math.min(math.min(rewardCoins, 14), budget.maxParticlesPerBurst);
  }

  /// Per-coin launch delay so they stream instead of teleporting.
  Duration get launchDelay => Duration(milliseconds: 45 * index);

  /// Bezier point at [t] (0..1) from (x0,y0) via a control point lifted
  /// above the midpoint (the arc), to (x1,y1). Coordinates are logical
  /// pixels in overlay space; RTL-agnostic (caller passes real points).
  ({double x, double y}) pointAt(
    double t, {
    required double x0,
    required double y0,
    required double x1,
    required double y1,
  }) {
    final u = t.clamp(0.0, 1.0).toDouble();
    final cx = (x0 + x1) / 2;
    final cy = math.min(y0, y1) - 90; // arc apex above both endpoints
    final a = (1 - u) * (1 - u);
    final b = 2 * (1 - u) * u;
    final c = u * u;
    return (x: a * x0 + b * cx + c * x1, y: a * y0 + b * cy + c * y1);
  }

  /// Scale over the flight: pop in, shrink into the wallet.
  double scaleAt(double t) {
    final u = t.clamp(0.0, 1.0).toDouble();
    if (u < 0.15) return 0.6 + 0.4 * (u / 0.15);
    return 1.0 - 0.55 * ((u - 0.15) / 0.85);
  }
}

/// One star particle in a win burst: direction/speed/size derived
/// deterministically from its index (no RNG, so tests are exact and
/// replays look identical).
class PqStarParticle {
  const PqStarParticle({
    required this.angleRadians,
    required this.distance,
    required this.size,
    required this.spinRadians,
  });

  final double angleRadians;
  final double distance;
  final double size;
  final double spinRadians;

  static List<PqStarParticle> burst({
    required int stars,
    required PqPerformanceBudget budget,
    bool reducedMotion = false,
  }) {
    if (reducedMotion || stars <= 0) return const [];
    // 10 particles per earned star, hard-capped by the tier budget.
    final count = budget.clampParticles(10 * stars.clamp(1, 3));
    return List.generate(count, (i) {
      final angle = (i / count) * 2 * math.pi;
      // Deterministic pseudo-variation from the index (golden ratio).
      final jitter = ((i * 0.6180339887) % 1.0);
      return PqStarParticle(
        angleRadians: angle,
        distance: 56 + 44 * jitter,
        size: 10 + 8 * ((i * 0.3819660113) % 1.0),
        spinRadians: (jitter - 0.5) * math.pi,
      );
    }, growable: false);
  }

  /// Offset at [t]: ease-out travel, gravity sag in the last third.
  ({double x, double y}) offsetAt(double t) {
    final u = t.clamp(0.0, 1.0).toDouble();
    final eased = 1 - (1 - u) * (1 - u);
    final sag = u > 0.66 ? 26 * (u - 0.66) / 0.34 : 0.0;
    return (
      x: math.cos(angleRadians) * distance * eased,
      y: math.sin(angleRadians) * distance * eased + sag,
    );
  }

  double opacityAt(double t) {
    final u = t.clamp(0.0, 1.0).toDouble();
    return (u < 0.7 ? 1.0 : 1.0 - (u - 0.7) / 0.3).clamp(0.0, 1.0).toDouble();
  }
}

// ------------------------------------------------------------- performance

/// Image decode sizing: decode at display size × DPR × tier texture
/// scale, never full-resolution into a thumbnail (the classic Flutter
/// memory/jank trap). Returns null when the display size is unknown
/// (decode full, but the cache policy still bounds total memory).
abstract final class PqDecodeSize {
  static int? cacheDimension({
    required double? displayLogical,
    required double devicePixelRatio,
    required PqPerformanceBudget budget,
  }) {
    if (displayLogical == null || displayLogical <= 0) return null;
    final dpr = devicePixelRatio.isFinite && devicePixelRatio > 0
        ? devicePixelRatio
        : 1.0;
    final px = (displayLogical * dpr * budget.textureScale).ceil();
    // Round up to a multiple of 16 so near-identical sizes share one
    // cache entry instead of thrashing the image cache.
    return ((px + 15) ~/ 16) * 16;
  }
}

/// Lazy-list rules: builder lists everywhere, with a cache extent that
/// pre-builds roughly one extra screen on high tier and almost none
/// on low (memory), plus a load-more trigger distance.
abstract final class PqLazyList {
  static double cacheExtent(PqGraphicsQuality quality) => switch (quality) {
        PqGraphicsQuality.low => 120,
        PqGraphicsQuality.medium => 320,
        PqGraphicsQuality.high => 560,
      };

  /// True when the scroll position is close enough to the end to fetch
  /// the next page (and a fetch isn't already running / exhausted).
  static bool shouldLoadMore({
    required double pixels,
    required double maxScrollExtent,
    required bool hasMore,
    required bool loadingMore,
    double threshold = 400,
  }) {
    if (!hasMore || loadingMore) return false;
    if (maxScrollExtent <= 0) return true; // content shorter than screen
    return pixels >= maxScrollExtent - threshold;
  }
}

/// Rolling 60fps guard: keeps the last [window] frame spans, reports
/// miss rate against the tier budget and whether a downgrade should be
/// *suggested* (never silently applied — the player owns the setting).
class PqFrameGuard {
  PqFrameGuard({this.window = 120});

  final int window;
  final List<Duration> _frames = [];

  int get sampleCount => _frames.length;

  void addFrame(Duration frameTime) {
    if (frameTime <= Duration.zero) return;
    _frames.add(frameTime);
    if (_frames.length > window) _frames.removeAt(0);
  }

  void clear() => _frames.clear();

  double missRate(PqPerformanceBudget budget) =>
      PqFrameBudget.missRate(_frames, budget);

  /// Worst frame in the window (Duration.zero when empty).
  Duration get worstFrame => _frames.fold(
      Duration.zero, (worst, f) => f > worst ? f : worst);

  PqGraphicsQuality suggestedQuality(PqGraphicsQuality current) =>
      pqSuggestedQuality(current, _frames);
}

// ------------------------------------------------------------ accessibility

/// Accessibility floors enforced by the polish widgets.
abstract final class PqA11y {
  /// WCAG / Material minimum touch target (logical px).
  static const double minTouchTarget = 48;

  /// Ensure a target dimension meets the floor.
  static double touchDimension(double requested) =>
      requested.isFinite && requested > minTouchTarget
          ? requested
          : minTouchTarget;

  /// Text-scale clamp for dense game chrome: honour the player's
  /// setting but never let HUD text explode past 1.6× or shrink
  /// below 0.85× (mirrors settings font-scale bounds).
  static double clampTextScale(double scale) {
    if (!scale.isFinite || scale <= 0) return 1.0;
    return scale.clamp(pqFontScaleMin, pqFontScaleMax).toDouble();
  }

  /// Semantics label for a coin/gem balance (screen readers should not
  /// read a bare number next to a decorative icon).
  static String balanceLabel({
    required int coins,
    required int gems,
    required bool arabic,
  }) =>
      arabic
          ? 'رصيدك: $coins عملة و$gems جوهرة'
          : 'Your balance: $coins coins and $gems gems';

  /// Semantics label for an earned-stars row.
  static String starsLabel({required int stars, required bool arabic}) {
    final clamped = stars.clamp(0, 3);
    return arabic
        ? 'حصلت على $clamped من 3 نجوم'
        : 'You earned $clamped of 3 stars';
  }
}
