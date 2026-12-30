import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'journey_background.dart';
import 'journey_path_painter.dart';
import 'world_unlock_cinematic.dart';
import 'worlds_models.dart';

/// Worlds / Journey Map screen (MEGA wave, worker 3/10).
///
/// Winding bezier path over a parallax code-drawn landscape, Arabic RTL,
/// locked / current / completed nodes with stars, weather tint variants,
/// tap-bounce + detail sheet, auto-scroll to the current node, progress
/// header, and an optional world-unlock cinematic overlay.
///
/// Integration contract (see docs/20_MEGA_WORLDS_AR.md):
/// * [nodes] come from the backend (unlocks/stars are server-authoritative);
///   null renders preview data for design review only.
/// * [onPlayNode] is the only way out to gameplay — this screen never
///   grants unlocks, coins or stars itself.
/// * [unlockWorldTitleAr] shows the cinematic once; show it only after the
///   backend has confirmed that world's unlock.
class JourneyMapScreen extends StatefulWidget {
  const JourneyMapScreen({
    super.key,
    this.nodes,
    this.titleAr = 'خريطة الرحلة',
    this.worldTitleAr = 'الوادي الأخضر',
    this.initialWeather = JourneyWeather.sunset,
    this.showWeatherPicker = true,
    this.reducedMotion,
    this.unlockWorldTitleAr,
    this.onPlayNode,
    this.onNodeTap,
    this.onBack,
    this.onWeatherChanged,
    this.onUnlockCinematicFinished,
    this.layout = const JourneyPathLayout(),
  });

  final List<JourneyNodeData>? nodes;
  final String titleAr;
  final String worldTitleAr;
  final JourneyWeather initialWeather;
  final bool showWeatherPicker;

  /// Null = follow the platform setting (MediaQuery.disableAnimations).
  final bool? reducedMotion;

  /// When non-null, the unlock cinematic overlays the map on entry.
  final String? unlockWorldTitleAr;

  final ValueChanged<JourneyNodeData>? onPlayNode;
  final ValueChanged<JourneyNodeData>? onNodeTap;
  final VoidCallback? onBack;
  final ValueChanged<JourneyWeather>? onWeatherChanged;
  final VoidCallback? onUnlockCinematicFinished;
  final JourneyPathLayout layout;

  @override
  State<JourneyMapScreen> createState() => _JourneyMapScreenState();
}

class _JourneyMapScreenState extends State<JourneyMapScreen>
    with SingleTickerProviderStateMixin {
  final _scrollController = ScrollController();
  final _scrollOffset = ValueNotifier<double>(0);
  late final AnimationController _drift;
  late List<JourneyNodeData> _nodes;
  late JourneyWeather _weather;
  bool _showUnlock = false;
  bool _didAutoScroll = false;

  bool get _reduceMotion =>
      widget.reducedMotion ?? MediaQuery.disableAnimationsOf(context);

  @override
  void initState() {
    super.initState();
    _nodes = widget.nodes ?? journeyPreviewNodes();
    _weather = widget.initialWeather;
    _showUnlock = widget.unlockWorldTitleAr != null;
    _drift = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 14),
    );
    _scrollController.addListener(() {
      if (_scrollController.hasClients) {
        _scrollOffset.value = _scrollController.offset;
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_reduceMotion) _drift.repeat();
      _autoScrollToCurrent();
    });
  }

  @override
  void didUpdateWidget(JourneyMapScreen old) {
    super.didUpdateWidget(old);
    if (widget.nodes != old.nodes) {
      _nodes = widget.nodes ?? journeyPreviewNodes();
      _didAutoScroll = false;
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _autoScrollToCurrent());
    }
    if (widget.unlockWorldTitleAr != null &&
        widget.unlockWorldTitleAr != old.unlockWorldTitleAr) {
      _showUnlock = true;
    }
  }

  @override
  void dispose() {
    _drift.dispose();
    _scrollController.dispose();
    _scrollOffset.dispose();
    super.dispose();
  }

  void _autoScrollToCurrent() {
    if (_didAutoScroll || !_scrollController.hasClients || _nodes.isEmpty) {
      return;
    }
    _didAutoScroll = true;
    final focus = JourneyPathLayout.focusIndex(_nodes);
    if (focus < 0) return;
    final width = MediaQuery.sizeOf(context).width;
    final center = widget.layout.nodeCenter(focus, _nodes.length, width);
    final viewport = _scrollController.position.viewportDimension;
    final target = (center.dy - viewport * 0.55)
        .clamp(0.0, _scrollController.position.maxScrollExtent);
    if (_reduceMotion ||
        (target - _scrollController.offset).abs() > viewport) {
      _scrollController.jumpTo(target);
    } else {
      _scrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 700),
        curve: Curves.easeInOutCubic,
      );
    }
  }

  void _setWeather(JourneyWeather weather) {
    setState(() => _weather = weather);
    widget.onWeatherChanged?.call(weather);
  }

  Future<void> _openDetail(JourneyNodeData node) async {
    widget.onNodeTap?.call(node);
    if (!mounted) return;
    final play = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => Directionality(
        textDirection: TextDirection.rtl,
        child: _NodeDetailSheet(node: node),
      ),
    );
    if (play == true && node.isPlayable && mounted) {
      widget.onPlayNode?.call(node);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = JourneyPalette.of(_weather);
    final progress = JourneyProgress.fromNodes(_nodes);
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            // Parallax backdrop: rebuilds on scroll/drift only.
            AnimatedBuilder(
              animation: Listenable.merge([_drift, _scrollOffset]),
              builder: (_, __) => JourneyBackground(
                weather: _weather,
                scrollOffset: _scrollOffset.value,
                drift: _reduceMotion ? 0 : _drift.value,
              ),
            ),
            if (_nodes.isEmpty)
              const _EmptyJourney()
            else
              _buildMap(palette),
            _JourneyHeader(
              titleAr: widget.titleAr,
              worldTitleAr: widget.worldTitleAr,
              progress: progress,
              palette: palette,
              weather: _weather,
              showWeatherPicker: widget.showWeatherPicker,
              onWeatherChanged: _setWeather,
              onBack: widget.onBack,
            ),
            if (_showUnlock && widget.unlockWorldTitleAr != null)
              WorldUnlockCinematic(
                worldTitleAr: widget.unlockWorldTitleAr!,
                reducedMotion: _reduceMotion,
                onFinished: () {
                  setState(() => _showUnlock = false);
                  widget.onUnlockCinematicFinished?.call();
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMap(JourneyPalette palette) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = widget.layout.contentHeight(_nodes.length);
        final centers = widget.layout.centers(_nodes.length, width);
        return SingleChildScrollView(
          key: const Key('journey-map-scroll'),
          controller: _scrollController,
          physics: const BouncingScrollPhysics(),
          child: SizedBox(
            width: width,
            height: height,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: JourneyPathPainter(
                      centers: centers,
                      nodes: _nodes,
                      palette: palette,
                      layout: widget.layout,
                    ),
                  ),
                ),
                for (var i = 0; i < _nodes.length; i++)
                  Positioned(
                    left: centers[i].dx - 56,
                    top: centers[i].dy - 56,
                    width: 112,
                    height: 132,
                    child: _JourneyNode(
                      node: _nodes[i],
                      drift: _drift,
                      reducedMotion: _reduceMotion,
                      onTap: () => _openDetail(_nodes[i]),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Header
// ---------------------------------------------------------------------------

class _JourneyHeader extends StatelessWidget {
  const _JourneyHeader({
    required this.titleAr,
    required this.worldTitleAr,
    required this.progress,
    required this.palette,
    required this.weather,
    required this.showWeatherPicker,
    required this.onWeatherChanged,
    required this.onBack,
  });

  final String titleAr;
  final String worldTitleAr;
  final JourneyProgress progress;
  final JourneyPalette palette;
  final JourneyWeather weather;
  final bool showWeatherPicker;
  final ValueChanged<JourneyWeather> onWeatherChanged;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: Container(
          key: const Key('journey-header'),
          margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: BoxDecoration(
            color: palette.headerSurface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
            boxShadow: const [
              BoxShadow(color: Color(0x55000000), blurRadius: 18, offset: Offset(0, 8)),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  if (onBack != null)
                    IconButton(
                      key: const Key('journey-back'),
                      onPressed: onBack,
                      icon: const Icon(Icons.arrow_forward_rounded,
                          color: Color(0xFFF7F4FF)),
                      tooltip: 'رجوع',
                    ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(titleAr,
                            style: const TextStyle(
                                color: Color(0xFFF7F4FF),
                                fontSize: 22,
                                fontWeight: FontWeight.w900)),
                        Text(worldTitleAr,
                            style: const TextStyle(
                                color: Color(0xFFBFB8D6), fontSize: 13)),
                      ],
                    ),
                  ),
                  _HeaderChip(
                    icon: Icons.star_rounded,
                    label: '${progress.starsEarned}/${progress.starsTotal}',
                  ),
                  const SizedBox(width: 8),
                  _HeaderChip(
                    icon: Icons.flag_rounded,
                    label: '${progress.completed}/${progress.total}',
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  key: const Key('journey-progress-bar'),
                  value: progress.fraction,
                  minHeight: 12,
                  backgroundColor: Colors.white.withValues(alpha: 0.18),
                  valueColor: const AlwaysStoppedAnimation(Color(0xFFFFBB31)),
                ),
              ),
              const SizedBox(height: 6),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  'أكملت ${progress.percent}٪ من الرحلة',
                  style: const TextStyle(
                      color: Color(0xFFBFB8D6), fontSize: 12.5),
                ),
              ),
              if (showWeatherPicker) ...[
                const SizedBox(height: 10),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final w in JourneyWeather.values)
                      ChoiceChip(
                        key: Key('journey-weather-${w.name}'),
                        label: Text(w.labelAr),
                        avatar: Icon(w.icon, size: 16),
                        selected: w == weather,
                        onSelected: (_) => onWeatherChanged(w),
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _HeaderChip extends StatelessWidget {
  const _HeaderChip({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: const Color(0xFFFFBB31)),
          const SizedBox(width: 4),
          Text(label,
              style: const TextStyle(
                  color: Color(0xFFF7F4FF), fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Node
// ---------------------------------------------------------------------------

class _JourneyNode extends StatefulWidget {
  const _JourneyNode({
    required this.node,
    required this.drift,
    required this.reducedMotion,
    required this.onTap,
  });

  final JourneyNodeData node;
  final Animation<double> drift;
  final bool reducedMotion;
  final VoidCallback onTap;

  @override
  State<_JourneyNode> createState() => _JourneyNodeState();
}

class _JourneyNodeState extends State<_JourneyNode>
    with SingleTickerProviderStateMixin {
  late final AnimationController _bounce;

  @override
  void initState() {
    super.initState();
    _bounce = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    );
  }

  @override
  void dispose() {
    _bounce.dispose();
    super.dispose();
  }

  Future<void> _handleTap() async {
    if (!widget.reducedMotion) {
      await _bounce.forward(from: 0);
    }
    if (mounted) widget.onTap();
  }

  @override
  Widget build(BuildContext context) {
    final node = widget.node;
    final locked = node.state == JourneyNodeState.locked;
    final current = node.state == JourneyNodeState.current;
    final size = node.isWorldGate ? 84.0 : 72.0;
    final semantics = switch (node.state) {
      JourneyNodeState.locked => '${node.titleAr}، مقفل',
      JourneyNodeState.current => '${node.titleAr}، المستوى الحالي',
      JourneyNodeState.completed =>
        '${node.titleAr}، مكتمل، ${node.stars} من 3 نجوم',
    };
    return Semantics(
      button: true,
      label: semantics,
      child: GestureDetector(
        key: Key('journey-node-${node.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: _handleTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedBuilder(
              animation: Listenable.merge([_bounce, widget.drift]),
              builder: (_, child) {
                final pop = 1 + 0.20 * math.sin(_bounce.value * math.pi);
                final pulse = current && !widget.reducedMotion
                    ? 1 + 0.05 * math.sin(widget.drift.value * math.pi * 8)
                    : 1.0;
                return Transform.scale(scale: pop * pulse, child: child);
              },
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: locked
                      ? const LinearGradient(
                          colors: [Color(0xFF8A93A8), Color(0xFF5A6378)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        )
                      : LinearGradient(
                          colors: [
                            Color.lerp(Colors.white, node.accent, 0.30)!,
                            node.accent,
                            Color.lerp(node.accent, const Color(0xFF23134A), 0.35)!,
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                  border: Border.all(
                    color: current
                        ? const Color(0xFFFFBB31)
                        : Colors.white.withValues(alpha: locked ? 0.5 : 0.95),
                    width: current || node.isWorldGate ? 4.5 : 3,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: (locked ? Colors.black : node.accent)
                          .withValues(alpha: current ? 0.65 : 0.40),
                      blurRadius: current ? 26 : 14,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (node.isWorldGate && !locked)
                      const Positioned(
                        top: 4,
                        child: Icon(Icons.flag_rounded,
                            size: 18, color: Color(0xFFFFBB31)),
                      ),
                    Icon(
                      locked
                          ? Icons.lock_rounded
                          : current
                              ? Icons.play_arrow_rounded
                              : Icons.check_rounded,
                      size: size * 0.44,
                      color: locked
                          ? Colors.white.withValues(alpha: 0.85)
                          : Colors.white,
                    ),
                    Positioned(
                      bottom: 7,
                      child: Text(
                        node.displayCode,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.95),
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 4),
            _StarsRow(stars: node.stars, dimmed: locked),
            Text(
              node.titleAr,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: locked
                    ? Colors.white.withValues(alpha: 0.75)
                    : Colors.white,
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                shadows: const [Shadow(color: Color(0x88000000), blurRadius: 6)],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StarsRow extends StatelessWidget {
  const _StarsRow({required this.stars, this.dimmed = false, this.size = 15});
  final int stars;
  final bool dimmed;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < 3; i++)
          Icon(
            i < stars ? Icons.star_rounded : Icons.star_border_rounded,
            size: size,
            color: i < stars
                ? const Color(0xFFFFBB31)
                : Colors.white.withValues(alpha: dimmed ? 0.35 : 0.55),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Detail sheet + empty state
// ---------------------------------------------------------------------------

class _NodeDetailSheet extends StatelessWidget {
  const _NodeDetailSheet({required this.node});
  final JourneyNodeData node;

  @override
  Widget build(BuildContext context) {
    final locked = node.state == JourneyNodeState.locked;
    return Container(
      key: const Key('journey-node-detail'),
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 20),
      padding: const EdgeInsets.fromLTRB(22, 14, 22, 22),
      decoration: BoxDecoration(
        color: const Color(0xFF23134A),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: node.accent.withValues(alpha: 0.65), width: 1.6),
        boxShadow: const [
          BoxShadow(color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 10)),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 46,
            height: 5,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          const SizedBox(height: 16),
          CircleAvatar(
            radius: 34,
            backgroundColor: locked ? const Color(0xFF5A6378) : node.accent,
            child: Icon(
              locked
                  ? Icons.lock_rounded
                  : node.state == JourneyNodeState.current
                      ? Icons.play_arrow_rounded
                      : Icons.check_rounded,
              size: 34,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '${node.displayCode} · ${node.titleAr}',
            textAlign: TextAlign.center,
            style: const TextStyle(
                color: Color(0xFFF7F4FF),
                fontSize: 23,
                fontWeight: FontWeight.w900),
          ),
          if (node.subtitleAr != null) ...[
            const SizedBox(height: 4),
            Text(node.subtitleAr!,
                style: const TextStyle(color: Color(0xFFBFB8D6), fontSize: 14)),
          ],
          const SizedBox(height: 12),
          _StarsRow(stars: node.stars, dimmed: locked, size: 30),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _DetailStat(
                icon: Icons.timer_rounded,
                label: formatBestTimeAr(node.bestTime),
              ),
              _DetailStat(
                icon: Icons.extension_rounded,
                label: '${node.pieces} قطعة',
              ),
            ],
          ),
          const SizedBox(height: 20),
          if (locked)
            const Text(
              'أكمل المستوى السابق لفتح هذا المستوى 🔒',
              textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xFFBFB8D6), fontSize: 15),
            ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const Key('journey-detail-play'),
              onPressed: locked ? null : () => Navigator.pop(context, true),
              icon: Icon(locked ? Icons.lock_rounded : Icons.play_arrow_rounded),
              label: Text(locked
                  ? 'مقفل'
                  : node.state == JourneyNodeState.completed
                      ? 'العب مرة أخرى'
                      : 'العب الآن'),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF23C41C),
                foregroundColor: const Color(0xFF131030),
                disabledBackgroundColor: Colors.white.withValues(alpha: 0.14),
                disabledForegroundColor: const Color(0xFFBFB8D6),
                minimumSize: const Size(0, 56),
                textStyle:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailStat extends StatelessWidget {
  const _DetailStat({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 19, color: const Color(0xFFFFBB31)),
        const SizedBox(width: 6),
        Text(label,
            style: const TextStyle(
                color: Color(0xFFF7F4FF),
                fontSize: 15,
                fontWeight: FontWeight.w700)),
      ],
    );
  }
}

class _EmptyJourney extends StatelessWidget {
  const _EmptyJourney();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.map_rounded, size: 64, color: Color(0xFFFFBB31)),
            SizedBox(height: 14),
            Text(
              'الرحلة لم تبدأ بعد',
              style: TextStyle(
                  color: Color(0xFFF7F4FF),
                  fontSize: 22,
                  fontWeight: FontWeight.w900),
            ),
            SizedBox(height: 6),
            Text(
              'ستظهر العوالم والمستويات هنا قريبًا.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xFFBFB8D6), fontSize: 15),
            ),
          ],
        ),
      ),
    );
  }
}
