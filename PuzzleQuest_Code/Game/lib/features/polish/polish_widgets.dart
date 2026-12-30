import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../settings/performance_policy.dart';
import '../settings/settings_state.dart';
import 'polish_policy.dart';

/// Designed screen states + micro-animations (polish wave).
///
/// Every widget here: Arabic-first copy from [PqStateCatalog],
/// reduced-motion aware (system `disableAnimations` OR the in-app
/// setting passed in), 48px minimum touch targets, screen-reader
/// semantics, and paint isolation via [RepaintBoundary] where it
/// animates. Presentation only — callbacks belong to the host screen.

bool _noMotion(BuildContext context, bool? reducedMotion) =>
    (reducedMotion ?? false) || MediaQuery.disableAnimationsOf(context);

/// Full-area designed state: loading skeleton / empty / error /
/// offline. Use with [PqStateCatalog.resolve]; render `content`
/// yourself. [onAction] wires the catalog action (retry etc.).
class PqScreenStateView extends StatelessWidget {
  const PqScreenStateView({
    super.key,
    required this.screen,
    required this.state,
    required this.arabic,
    this.onAction,
    this.reducedMotion,
    this.quality = PqGraphicsQuality.medium,
    this.highContrast = false,
    this.queuedActions = 0,
  }) : assert(state != PqScreenState.content);

  final PqMainScreen screen;
  final PqScreenState state;
  final bool arabic;
  final VoidCallback? onAction;
  final bool? reducedMotion;
  final PqGraphicsQuality quality;
  final bool highContrast;

  /// Offline only: actions saved on-device waiting to sync.
  final int queuedActions;

  IconData get _icon => switch (state) {
        PqScreenState.loading => Icons.hourglass_top_rounded,
        PqScreenState.empty => Icons.extension_outlined,
        PqScreenState.error => Icons.cloud_off_rounded,
        PqScreenState.offline => Icons.wifi_off_rounded,
        PqScreenState.content => Icons.check_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final copy = PqStateCatalog.copyFor(screen, state);
    final noMotion = _noMotion(context, reducedMotion);
    final action = copy.action(arabic);
    return Semantics(
      // Announce the state as one unit; the button keeps its own node.
      container: true,
      liveRegion: state == PqScreenState.error ||
          state == PqScreenState.offline,
      label: '${copy.title(arabic)}. ${copy.body(arabic)}',
      child: Center(
        key: ValueKey('pq-state-${screen.name}-${state.name}'),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          // Scrollable: skeleton + copy can exceed short viewports.
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(PQSpace.x5),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (state == PqScreenState.loading)
                  _SkeletonRows(
                    count: PqStateCatalog.skeletonCount(quality),
                    animate: !noMotion,
                    highContrast: highContrast,
                  )
                else
                  Container(
                    width: 84,
                    height: 84,
                    decoration: BoxDecoration(
                      color: highContrast
                          ? Colors.black
                          : PQColors.surface,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: state == PqScreenState.empty
                            ? PQColors.primary
                            : PQColors.gold,
                        width: highContrast ? 2.5 : 1.4,
                      ),
                    ),
                    child: Icon(_icon, size: 40, color: PQColors.gold),
                  ),
                const SizedBox(height: PQSpace.x4),
                ExcludeSemantics(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        copy.title(arabic),
                        textAlign: TextAlign.center,
                        style: Theme.of(context)
                            .textTheme
                            .titleLarge
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: PQSpace.x2),
                      Text(
                        copy.body(arabic),
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: highContrast
                                  ? PQColors.white
                                  : PQColors.muted,
                            ),
                      ),
                      if (state == PqScreenState.offline &&
                          queuedActions > 0) ...[
                        const SizedBox(height: PQSpace.x3),
                        Chip(
                          avatar: const Icon(Icons.sync_rounded, size: 16),
                          label: Text(arabic
                              ? '$queuedActions إجراء بانتظار المزامنة'
                              : '$queuedActions waiting to sync'),
                        ),
                      ],
                    ],
                  ),
                ),
                if (action != null && onAction != null) ...[
                  const SizedBox(height: PQSpace.x5),
                  PqPressable(
                    reducedMotion: reducedMotion,
                    semanticLabel: action,
                    onTap: onAction,
                    child: FilledButton.icon(
                      // PqPressable owns the tap; button is visual only
                      // so press scale + haptics fire exactly once.
                      onPressed: null,
                      icon: const Icon(Icons.refresh_rounded),
                      label: Text(action),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(180, PqA11y.minTouchTarget),
                        disabledBackgroundColor: PQColors.actionGreen,
                        disabledForegroundColor: PQColors.background,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shimmering skeleton rows (static under reduced motion / low tier
/// still paints, just without the moving highlight).
class _SkeletonRows extends StatefulWidget {
  const _SkeletonRows({
    required this.count,
    required this.animate,
    required this.highContrast,
  });

  final int count;
  final bool animate;
  final bool highContrast;

  @override
  State<_SkeletonRows> createState() => _SkeletonRowsState();
}

class _SkeletonRowsState extends State<_SkeletonRows>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void initState() {
    super.initState();
    if (widget.animate) _controller.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant _SkeletonRows old) {
    super.didUpdateWidget(old);
    if (widget.animate && !_controller.isAnimating) {
      _controller.repeat(reverse: true);
    } else if (!widget.animate && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final alpha = widget.animate
              ? 0.35 + 0.3 * _controller.value
              : 0.5;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < widget.count; i++)
                Container(
                  key: ValueKey('pq-skeleton-$i'),
                  height: i == 0 ? 72 : 52,
                  margin: const EdgeInsets.only(bottom: PQSpace.x3),
                  decoration: BoxDecoration(
                    color: (widget.highContrast
                            ? Colors.white
                            : PQColors.surface)
                        .withValues(alpha: alpha),
                    borderRadius: BorderRadius.circular(PQRadii.card),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Button press micro-animation: 4% squash on tap-down, spring back on
/// release, optional haptic hook (host passes `HapticsService.
/// buttonTap`). Guarantees a 48px touch target and button semantics.
class PqPressable extends StatefulWidget {
  const PqPressable({
    super.key,
    required this.child,
    required this.onTap,
    this.semanticLabel,
    this.reducedMotion,
    this.onPressHaptic,
    this.enabled = true,
  });

  final Widget child;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final bool? reducedMotion;
  final VoidCallback? onPressHaptic;
  final bool enabled;

  @override
  State<PqPressable> createState() => _PqPressableState();
}

class _PqPressableState extends State<PqPressable> {
  bool _pressed = false;

  bool get _active => widget.enabled && widget.onTap != null;

  @override
  Widget build(BuildContext context) {
    final noMotion = _noMotion(context, widget.reducedMotion);
    return Semantics(
      button: true,
      enabled: _active,
      label: widget.semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: _active
            ? (_) => setState(() => _pressed = true)
            : null,
        onTapCancel:
            _active ? () => setState(() => _pressed = false) : null,
        onTapUp: _active
            ? (_) => setState(() => _pressed = false)
            : null,
        onTap: _active
            ? () {
                widget.onPressHaptic?.call();
                widget.onTap!();
              }
            : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: PqA11y.minTouchTarget,
            minHeight: PqA11y.minTouchTarget,
          ),
          child: AnimatedScale(
            scale: _pressed
                ? PqMicroMotion.pressScale(reducedMotion: noMotion)
                : 1.0,
            duration: PqMicroMotion.resolve(PqMicroMotion.press,
                reducedMotion: noMotion),
            curve: Curves.easeOut,
            child: Opacity(
              opacity: _active ? 1 : 0.45,
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Card entry: fade + rise with per-index stagger. Plays once; under
/// reduced motion the card is simply present. Wrap list children —
/// pair with a builder list (see `PqLazyListView` in polish_perf).
class PqCardEntry extends StatefulWidget {
  const PqCardEntry({
    super.key,
    required this.index,
    required this.child,
    this.reducedMotion,
    this.quality = PqGraphicsQuality.medium,
  });

  final int index;
  final Widget child;
  final bool? reducedMotion;
  final PqGraphicsQuality quality;

  @override
  State<PqCardEntry> createState() => _PqCardEntryState();
}

class _PqCardEntryState extends State<PqCardEntry>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: PqMicroMotion.cardEntry,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final noMotion = _noMotion(context, widget.reducedMotion);
    if (noMotion) {
      _controller.value = 1;
      return;
    }
    final delay = PqMicroMotion.staggerFor(widget.index);
    Future<void>.delayed(delay, () {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curved =
        CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: curved,
        builder: (context, child) => Opacity(
          opacity: curved.value,
          child: Transform.translate(
            offset: Offset(0, 18 * (1 - curved.value)),
            child: child,
          ),
        ),
        child: widget.child,
      ),
    );
  }
}

/// Coin fly-to-wallet overlay. Host positions it over the whole screen
/// (Stack + Positioned.fill, IgnorePointer inside), passes the reward
/// origin and wallet target in overlay coordinates, and gets
/// [onComplete] when the last coin lands (pulse the wallet then).
/// Reduced motion: completes immediately, no coins — the balance
/// number still updates, which is the information that matters.
class PqCoinFly extends StatefulWidget {
  const PqCoinFly({
    super.key,
    required this.rewardCoins,
    required this.from,
    required this.to,
    this.onComplete,
    this.reducedMotion,
    this.quality = PqGraphicsQuality.medium,
  });

  final int rewardCoins;
  final Offset from;
  final Offset to;
  final VoidCallback? onComplete;
  final bool? reducedMotion;
  final PqGraphicsQuality quality;

  @override
  State<PqCoinFly> createState() => _PqCoinFlyState();
}

class _PqCoinFlyState extends State<PqCoinFly>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: PqMicroMotion.coinFly,
  );
  bool _started = false;
  bool _completed = false;

  void _finish() {
    if (_completed) return;
    _completed = true;
    widget.onComplete?.call();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final budget = pqBudgetFor(widget.quality);
    final count = PqCoinFlight.coinCount(
      rewardCoins: widget.rewardCoins,
      budget: budget,
      reducedMotion: _noMotion(context, widget.reducedMotion),
    );
    if (count == 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _finish());
      return;
    }
    // Total time = flight + last coin's launch delay.
    _controller.duration = PqMicroMotion.coinFly +
        Duration(milliseconds: 45 * (count - 1));
    _controller.forward().whenComplete(_finish);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final budget = pqBudgetFor(widget.quality);
    final count = PqCoinFlight.coinCount(
      rewardCoins: widget.rewardCoins,
      budget: budget,
      reducedMotion: _noMotion(context, widget.reducedMotion),
    );
    if (count == 0) return const SizedBox.shrink();
    return IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final totalMs = _controller.duration!.inMilliseconds;
            return Stack(
              children: [
                for (var i = 0; i < count; i++)
                  _coin(i, count, totalMs),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _coin(int i, int count, int totalMs) {
    final flight = PqCoinFlight(index: i, total: count);
    final elapsedMs = _controller.value * totalMs;
    final local = ((elapsedMs - flight.launchDelay.inMilliseconds) /
            PqMicroMotion.coinFly.inMilliseconds)
        .clamp(0.0, 1.0)
        .toDouble();
    if (local <= 0 || local >= 1) return const SizedBox.shrink();
    final point = flight.pointAt(
      Curves.easeInOut.transform(local),
      x0: widget.from.dx,
      y0: widget.from.dy,
      x1: widget.to.dx,
      y1: widget.to.dy,
    );
    const size = 26.0;
    return Positioned(
      left: point.x - size / 2,
      top: point.y - size / 2,
      child: Transform.scale(
        scale: flight.scaleAt(local),
        child: Container(
          key: ValueKey('pq-coin-$i'),
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: PQColors.gold,
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xFFB97E10), width: 2),
          ),
          child: const Icon(Icons.star_rounded,
              size: 15, color: Color(0xFF7A5200)),
        ),
      ),
    );
  }
}

/// Star burst for win screens: deterministic particles (policy),
/// capped by tier, silent under reduced motion. Decorative — the
/// earned-stars semantics belong to the host's star row
/// ([PqA11y.starsLabel]).
class PqStarBurst extends StatefulWidget {
  const PqStarBurst({
    super.key,
    required this.stars,
    this.size = 220,
    this.reducedMotion,
    this.quality = PqGraphicsQuality.medium,
  });

  final int stars;
  final double size;
  final bool? reducedMotion;
  final PqGraphicsQuality quality;

  @override
  State<PqStarBurst> createState() => _PqStarBurstState();
}

class _PqStarBurstState extends State<PqStarBurst>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: PqMicroMotion.starBurst,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!_noMotion(context, widget.reducedMotion)) {
      _controller.forward();
    } else {
      _controller.value = 1;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final particles = PqStarParticle.burst(
      stars: widget.stars,
      budget: pqBudgetFor(widget.quality),
      reducedMotion: _noMotion(context, widget.reducedMotion),
    );
    if (particles.isEmpty) {
      return SizedBox(width: widget.size, height: widget.size);
    }
    return ExcludeSemantics(
      child: IgnorePointer(
        child: RepaintBoundary(
          child: SizedBox(
            width: widget.size,
            height: widget.size,
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                final t = _controller.value;
                return Stack(
                  children: [
                    for (var i = 0; i < particles.length; i++)
                      _particle(particles[i], i, t),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _particle(PqStarParticle particle, int i, double t) {
    final offset = particle.offsetAt(t);
    final center = widget.size / 2;
    return Positioned(
      left: center + offset.x - particle.size / 2,
      top: center + offset.y - particle.size / 2,
      child: Opacity(
        opacity: particle.opacityAt(t),
        child: Transform.rotate(
          angle: particle.spinRadians * t,
          child: Icon(
            Icons.star_rounded,
            key: ValueKey('pq-burst-star-$i'),
            size: particle.size,
            color: PQColors.gold,
          ),
        ),
      ),
    );
  }
}

/// Animated state swapper: cross-fades between content and a designed
/// state so screens never hard-cut from skeleton to content.
class PqStateSwitcher extends StatelessWidget {
  const PqStateSwitcher({
    super.key,
    required this.state,
    required this.child,
    this.reducedMotion,
  });

  final PqScreenState state;
  final Widget child;
  final bool? reducedMotion;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: PqMicroMotion.resolve(PqMicroMotion.stateSwap,
          reducedMotion: _noMotion(context, reducedMotion)),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      child: KeyedSubtree(
        key: ValueKey('pq-switch-${state.name}'),
        child: child,
      ),
    );
  }
}
