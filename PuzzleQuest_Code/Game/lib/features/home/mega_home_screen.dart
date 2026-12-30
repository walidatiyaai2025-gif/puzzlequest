import 'package:flutter/material.dart';

import 'mega_home_background.dart';
import 'mega_home_models.dart';
import 'mega_home_widgets.dart';

/// Mega home screen — the "first-open wow" surface.
///
/// Self-contained: renders integrator-supplied state (player, worlds,
/// daily hub, optional event) over a code-drawn animated parallax backdrop
/// and reports every tap through callbacks. It grants no currency/XP and
/// reads no session state itself; the integrator wires real data in
/// (see docs/19_MEGA_HOME_AR.md for the hook-up recipe).
///
/// Arabic RTL by default ([textDirection]); all motion collapses to a
/// still composition when [reduceMotion] is true or the OS requests
/// disabled animations.
class MegaHomeScreen extends StatefulWidget {
  const MegaHomeScreen({
    super.key,
    this.player = const MegaHomePlayer(),
    this.worlds = const [],
    this.daily = const MegaHomeDaily(),
    this.event,
    this.loading = false,
    this.initialWorldIndex = 0,
    this.greeting,
    this.quickPlaySubtitle,
    this.gemLabel = 'جواهر',
    this.reduceMotion,
    this.textDirection = TextDirection.rtl,
    this.onQuickPlay,
    this.onWorldTap,
    this.onWorldChanged,
    this.onWheelTap,
    this.onDailyChallengeTap,
    this.onMissionsTap,
    this.onStreakTap,
    this.onEventTap,
    this.onWalletTap,
    this.onNoorTap,
    this.onRetryEmpty,
  });

  final MegaHomePlayer player;
  final List<MegaHomeWorld> worlds;
  final MegaHomeDaily daily;

  /// Event banner slot; null hides the banner.
  final MegaHomeEvent? event;

  /// True while real state loads: shimmer skeletons replace content.
  final bool loading;
  final int initialWorldIndex;

  /// Noor's bubble text; defaults to a name-aware Arabic greeting.
  final String? greeting;
  final String? quickPlaySubtitle;
  final String gemLabel;

  /// Null = follow MediaQuery disableAnimations.
  final bool? reduceMotion;
  final TextDirection textDirection;

  final VoidCallback? onQuickPlay;
  final ValueChanged<MegaHomeWorld>? onWorldTap;
  final ValueChanged<int>? onWorldChanged;
  final VoidCallback? onWheelTap;
  final VoidCallback? onDailyChallengeTap;
  final VoidCallback? onMissionsTap;
  final VoidCallback? onStreakTap;
  final VoidCallback? onEventTap;
  final VoidCallback? onWalletTap;
  final VoidCallback? onNoorTap;
  final VoidCallback? onRetryEmpty;

  @override
  State<MegaHomeScreen> createState() => _MegaHomeScreenState();
}

class _MegaHomeScreenState extends State<MegaHomeScreen>
    with SingleTickerProviderStateMixin {
  late final PageController _pages = PageController(
    viewportFraction: 0.84,
    initialPage: widget.initialWorldIndex.clamp(0, 1 << 30).toInt(),
  );
  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 950),
  );
  int _currentWorld = 0;

  bool get _reduceMotion =>
      widget.reduceMotion ?? MediaQuery.disableAnimationsOf(context);

  @override
  void initState() {
    super.initState();
    _currentWorld = widget.initialWorldIndex;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_reduceMotion) {
      _entrance.value = 1;
    } else if (!_entrance.isAnimating && _entrance.value == 0) {
      _entrance.forward();
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    _entrance.dispose();
    super.dispose();
  }

  /// Staggered fade+rise entrance; identity under reduced motion.
  Widget _stagger(int index, Widget child) {
    if (_reduceMotion) return child;
    final start = (index * 0.09).clamp(0.0, 0.55);
    final animation = CurvedAnimation(
      parent: _entrance,
      curve: Interval(start, (start + 0.45).clamp(0.0, 1.0),
          curve: Curves.easeOutCubic),
    );
    return AnimatedBuilder(
      animation: animation,
      builder: (context, inner) => Opacity(
        opacity: animation.value,
        child: Transform.translate(
          offset: Offset(0, 26 * (1 - animation.value)),
          child: inner,
        ),
      ),
      child: child,
    );
  }

  String get _greeting {
    if (widget.greeting != null) return widget.greeting!;
    final name = widget.player.name.trim();
    if (widget.daily.wheelFreeSpin) {
      return 'أهلاً $name! عجلة الحظ جاهزة بلفّة مجانية اليوم 🎡';
    }
    if (widget.daily.streakDays >= 3) {
      return 'رائع يا $name! سلسلة ${widget.daily.streakDays} أيام متواصلة، لا تكسرها اليوم 🔥';
    }
    return 'أهلاً بعودتك يا $name! جاهز نكمل المغامرة؟';
  }

  @override
  Widget build(BuildContext context) {
    final reduce = _reduceMotion;
    return Directionality(
      textDirection: widget.textDirection,
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedBuilder(
            animation: _pages,
            builder: (context, _) => MegaHomeBackground(
              reduceMotion: reduce,
              parallax: _pages.hasClients && _pages.page != null
                  ? _pages.page!
                  : _currentWorld.toDouble(),
            ),
          ),
          SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
              children: [
                _stagger(0, _header()),
                const SizedBox(height: 16),
                _stagger(
                  1,
                  MegaHomeNoorGreeting(
                    message: _greeting,
                    celebrating: widget.daily.wheelFreeSpin ||
                        widget.player.justLeveledUp,
                    reduceMotion: reduce,
                    onTap: widget.onNoorTap,
                  ),
                ),
                const SizedBox(height: 18),
                _stagger(2, _worldSection(reduce)),
                const SizedBox(height: 18),
                _stagger(
                  3,
                  MegaHomeQuickPlayButton(
                    onTap: widget.loading ? null : widget.onQuickPlay,
                    subtitle: widget.quickPlaySubtitle,
                    reduceMotion: reduce,
                  ),
                ),
                if (widget.event != null) ...[
                  const SizedBox(height: 16),
                  _stagger(4, _eventBanner(widget.event!)),
                ],
                const SizedBox(height: 20),
                _stagger(5, _dailyHub(reduce)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _header() {
    final player = widget.player;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            CircleAvatar(
              radius: 24,
              backgroundColor: Colors.white,
              child: Text(
                player.name.trim().isEmpty
                    ? '؟'
                    : String.fromCharCode(player.name.trim().runes.first),
                style: const TextStyle(
                  fontWeight: FontWeight.w900,
                  fontSize: 20,
                  color: Color(0xFF17452F),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'أهلاً، ${player.name}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                  shadows: [Shadow(color: Colors.black38, blurRadius: 5)],
                ),
              ),
            ),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: MegaHomeWalletChip(
              key: const ValueKey('mega-home-coins'),
              amount: player.coins,
              semanticsLabel: 'العملات',
              onTap: widget.onWalletTap,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: MegaHomeWalletChip(
              key: const ValueKey('mega-home-gems'),
              amount: player.gems,
              semanticsLabel: widget.gemLabel,
              icon: Icons.diamond_rounded,
              gradient: const [Color(0xFF00B4DB), Color(0xFF6A3DF0)],
              onTap: widget.onWalletTap,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        MegaHomeXpBar(player: player, reduceMotion: _reduceMotion),
      ],
    );
  }

  Widget _worldSection(bool reduce) {
    if (widget.loading) {
      return MegaHomeShimmer(
        key: const ValueKey('mega-home-loading'),
        height: 215,
        borderRadius: 28,
        reduceMotion: reduce,
      );
    }
    if (widget.worlds.isEmpty) {
      return MegaHomeEmptyState(
        actionLabel: widget.onRetryEmpty == null ? null : 'إعادة المحاولة',
        onAction: widget.onRetryEmpty,
      );
    }
    return Column(
      children: [
        SizedBox(
          height: MediaQuery.textScalerOf(context).scale(215).clamp(215.0, 300.0),
          child: PageView.builder(
            key: const ValueKey('mega-home-carousel'),
            controller: _pages,
            itemCount: widget.worlds.length,
            onPageChanged: (index) {
              setState(() => _currentWorld = index);
              widget.onWorldChanged?.call(index);
            },
            itemBuilder: (context, index) {
              return AnimatedBuilder(
                animation: _pages,
                builder: (context, child) {
                  var delta = 0.0;
                  if (_pages.hasClients && _pages.page != null) {
                    delta = (_pages.page! - index).abs().clamp(0.0, 1.0);
                  } else if (index != _currentWorld) {
                    delta = 1;
                  }
                  final scale = reduce ? 1.0 : 1 - 0.07 * delta;
                  return Opacity(
                    opacity: 1 - 0.35 * delta,
                    child: Transform.scale(scale: scale, child: child),
                  );
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: _WorldCard(
                    world: widget.worlds[index],
                    onTap: widget.onWorldTap == null
                        ? null
                        : () => widget.onWorldTap!(widget.worlds[index]),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < widget.worlds.length; i++)
              AnimatedContainer(
                duration: reduce
                    ? Duration.zero
                    : const Duration(milliseconds: 250),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: i == _currentWorld ? 22 : 8,
                height: 8,
                decoration: BoxDecoration(
                  color: Colors.white
                      .withValues(alpha: i == _currentWorld ? 1 : 0.45),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _eventBanner(MegaHomeEvent event) {
    return Semantics(
      button: widget.onEventTap != null,
      label: '${event.title}، ${event.subtitle}',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: const ValueKey('mega-home-event'),
          onTap: widget.onEventTap,
          borderRadius: BorderRadius.circular(22),
          child: Ink(
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: event.gradient),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: Colors.white54),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Icon(event.icon, color: Colors.white, size: 38),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          event.title,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 16.5,
                          ),
                        ),
                        if (event.subtitle.isNotEmpty)
                          Text(
                            event.subtitle,
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 12.5),
                          ),
                      ],
                    ),
                  ),
                  MegaHomeBadge(
                    label: event.ctaLabel,
                    color: const Color(0xFFF59E0B),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _dailyHub(bool reduce) {
    final daily = widget.daily;
    if (widget.loading) {
      return Column(
        children: [
          Row(
            children: [
              Expanded(child: MegaHomeShimmer(height: 118, reduceMotion: reduce)),
              const SizedBox(width: 12),
              Expanded(child: MegaHomeShimmer(height: 118, reduceMotion: reduce)),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: MegaHomeShimmer(height: 118, reduceMotion: reduce)),
              const SizedBox(width: 12),
              Expanded(child: MegaHomeShimmer(height: 118, reduceMotion: reduce)),
            ],
          ),
        ],
      );
    }
    Widget card(Widget child) => Expanded(child: SizedBox(height: MediaQuery.textScalerOf(context).scale(128).clamp(128.0, 190.0), child: child));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'مهام اليوم',
          style: TextStyle(
            color: Colors.white,
            fontSize: 17,
            fontWeight: FontWeight.w900,
            shadows: [Shadow(color: Colors.black38, blurRadius: 5)],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            card(MegaHomeDailyCard(
              key: const ValueKey('mega-home-wheel'),
              title: 'عجلة الحظ',
              subtitle: daily.wheelFreeSpin ? 'لفّتك المجانية جاهزة' : 'جرّب حظك اليوم',
              icon: Icons.casino_rounded,
              gradient: const [Color(0xFF6A3DF0), Color(0xFFE5484D)],
              badgeLabel: daily.wheelFreeSpin ? 'مجاني' : null,
              onTap: widget.onWheelTap,
            )),
            const SizedBox(width: 12),
            card(MegaHomeDailyCard(
              key: const ValueKey('mega-home-daily-challenge'),
              title: 'تحدي اليوم',
              subtitle: daily.dailyChallengeDone
                  ? 'أنجزته اليوم ✓ أحسنت!'
                  : daily.dailyChallengeHint,
              icon: daily.dailyChallengeDone
                  ? Icons.check_circle_rounded
                  : Icons.today_rounded,
              gradient: const [Color(0xFF0E7C86), Color(0xFF00C9A7)],
              badgeLabel: daily.dailyChallengeDone ? null : 'جديد',
              onTap: widget.onDailyChallengeTap,
            )),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            card(MegaHomeDailyCard(
              key: const ValueKey('mega-home-missions'),
              title: 'المهمات',
              subtitle: daily.missionsTotal > 0
                  ? 'أنجزت ${daily.missionsDone} من ${daily.missionsTotal}'
                  : 'مهمات جديدة قريباً',
              icon: Icons.flag_rounded,
              gradient: const [Color(0xFFF59E0B), Color(0xFFF97316)],
              badgeLabel:
                  daily.missionsClaimable > 0 ? 'جاهز للاستلام' : null,
              progress: daily.missionsTotal > 0 ? daily.missionsFraction : null,
              onTap: widget.onMissionsTap,
            )),
            const SizedBox(width: 12),
            card(MegaHomeDailyCard(
              key: const ValueKey('mega-home-streak'),
              title: 'سلسلة الأيام',
              subtitle: daily.streakDays > 0
                  ? '${daily.streakDays} يوم متواصل — واصل!'
                  : 'العب اليوم لبدء سلسلتك',
              icon: Icons.local_fire_department_rounded,
              gradient: const [Color(0xFFF97316), Color(0xFFE5484D)],
              iconOverride: MegaHomeStreakFlame(
                days: daily.streakDays,
                reduceMotion: reduce,
              ),
              onTap: widget.onStreakTap,
            )),
          ],
        ),
      ],
    );
  }
}

/// Hero world card: code-drawn gradient scene, big soft icon, progress
/// ring with percent, lock overlay when locked.
class _WorldCard extends StatelessWidget {
  const _WorldCard({required this.world, this.onTap});

  final MegaHomeWorld world;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: onTap != null,
      label: world.locked
          ? '${world.title}، مقفل. ${world.lockHint ?? ''}'
          : '${world.title}، أكملت ${world.completedLevels} من '
              '${world.totalLevels} مرحلة',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey('mega-home-world-${world.id}'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(28),
          child: Ink(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: world.gradient,
              ),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: Colors.white, width: 2),
              boxShadow: const [
                BoxShadow(
                  color: Colors.black38,
                  blurRadius: 18,
                  offset: Offset(0, 8),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(26),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  PositionedDirectional(
                    end: -18,
                    top: -14,
                    child: Icon(
                      world.icon,
                      size: 150,
                      color: Colors.white.withValues(alpha: 0.28),
                    ),
                  ),
                  PositionedDirectional(
                    start: 18,
                    bottom: 16,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          world.title,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 26,
                            fontWeight: FontWeight.w900,
                            shadows: [
                              Shadow(color: Colors.black45, blurRadius: 6),
                            ],
                          ),
                        ),
                        if (world.subtitle.isNotEmpty)
                          Text(
                            world.subtitle,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        const SizedBox(height: 6),
                        Text(
                          world.locked
                              ? (world.lockHint ?? 'مقفل حالياً')
                              : '${world.completedLevels}/${world.totalLevels} مرحلة',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  PositionedDirectional(
                    end: 16,
                    bottom: 16,
                    child: world.locked
                        ? Container(
                            width: 58,
                            height: 58,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: Color(0x66000000),
                            ),
                            child: const Icon(Icons.lock_rounded,
                                color: Colors.white, size: 28),
                          )
                        : _ProgressRing(fraction: world.progress),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProgressRing extends StatelessWidget {
  const _ProgressRing({required this.fraction});

  final double fraction;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 58,
      height: 58,
      child: Stack(
        fit: StackFit.expand,
        children: [
          CircularProgressIndicator(
            value: fraction,
            strokeWidth: 6,
            backgroundColor: Colors.white30,
            valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
          ),
          Center(
            child: Text(
              '${(fraction * 100).round()}%',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
