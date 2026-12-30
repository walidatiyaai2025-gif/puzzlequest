import 'dart:math' as math;

import 'package:flutter/material.dart';

/// MEGA wave — Worlds / Journey Map (worker 3/10).
///
/// Original, code-drawn feature. No assets, no server calls: the integrator
/// feeds server-authoritative unlocks/stars in through the constructor and
/// receives play intents back through callbacks. Nothing here grants coins,
/// hints or unlocks — it only *displays* state the backend already decided.

/// State of one node on the journey path.
enum JourneyNodeState { locked, current, completed }

/// Weather / season tint variants for the parallax backdrop.
enum JourneyWeather {
  day('نهار', Icons.wb_sunny_rounded),
  sunset('غروب', Icons.wb_twilight_rounded),
  night('ليل', Icons.nightlight_round),
  rain('مطر خفيف', Icons.grain_rounded);

  const JourneyWeather(this.labelAr, this.icon);
  final String labelAr;
  final IconData icon;
}

/// One level/world node. [id] should carry the backend identifiers verbatim
/// (e.g. level_id `level_006_green_valley`, world_id `green_valley`) so the
/// integrator can route [JourneyMapScreen.onPlayNode] without translation.
@immutable
class JourneyNodeData {
  const JourneyNodeData({
    required this.id,
    required this.titleAr,
    required this.displayCode,
    this.state = JourneyNodeState.locked,
    this.stars = 0,
    this.bestTime,
    this.pieces = 16,
    this.isWorldGate = false,
    this.subtitleAr,
    this.accent = const Color(0xFF8F3DF4),
  })  : assert(stars >= 0 && stars <= 3, 'stars must be 0..3'),
        assert(pieces > 0, 'pieces must be positive');

  final String id;
  final String titleAr;

  /// Short code shown on the node, e.g. `1-6` (backend display_code).
  final String displayCode;
  final JourneyNodeState state;

  /// Best stars 0..3 (server-authoritative; display only).
  final int stars;

  /// Best completion time, or null if never finished.
  final Duration? bestTime;
  final int pieces;

  /// True for the first node of a new world — rendered larger with a gate ring.
  final bool isWorldGate;
  final String? subtitleAr;
  final Color accent;

  bool get isPlayable => state != JourneyNodeState.locked;

  JourneyNodeData copyWith({JourneyNodeState? state, int? stars}) =>
      JourneyNodeData(
        id: id,
        titleAr: titleAr,
        displayCode: displayCode,
        state: state ?? this.state,
        stars: stars ?? this.stars,
        bestTime: bestTime,
        pieces: pieces,
        isWorldGate: isWorldGate,
        subtitleAr: subtitleAr,
        accent: accent,
      );
}

/// Aggregated progress for the header. Pure value object — unit-testable.
@immutable
class JourneyProgress {
  const JourneyProgress({
    required this.completed,
    required this.total,
    required this.starsEarned,
    required this.starsTotal,
  });

  factory JourneyProgress.fromNodes(List<JourneyNodeData> nodes) {
    var completed = 0;
    var stars = 0;
    for (final n in nodes) {
      if (n.state == JourneyNodeState.completed) completed++;
      stars += n.stars.clamp(0, 3);
    }
    return JourneyProgress(
      completed: completed,
      total: nodes.length,
      starsEarned: stars,
      starsTotal: nodes.length * 3,
    );
  }

  final int completed;
  final int total;
  final int starsEarned;
  final int starsTotal;

  double get fraction => total == 0 ? 0 : (completed / total).clamp(0.0, 1.0);
  int get percent => (fraction * 100).round();
}

/// Pure layout math for the winding path. Kept Flutter-light (Offset/Size
/// only) so tests can pin geometry without pumping widgets.
///
/// Nodes run bottom → top like classic journey maps: index 0 sits near the
/// bottom of the scroll content, the last node near the top, x swaying on a
/// sine so the bezier path winds left/right. RTL-safe: x is geometric, text
/// direction never flips the path.
class JourneyPathLayout {
  const JourneyPathLayout({
    this.nodeSpacing = 132,
    // Clears the floating progress header so the topmost node is tappable.
    this.topPadding = 232,
    this.bottomPadding = 140,
  });

  final double nodeSpacing;
  final double topPadding;
  final double bottomPadding;

  double contentHeight(int nodeCount) => nodeCount <= 0
      ? topPadding + bottomPadding
      : topPadding + bottomPadding + (nodeCount - 1) * nodeSpacing;

  /// Center of node [index] inside a canvas [width] wide.
  Offset nodeCenter(int index, int nodeCount, double width) {
    final height = contentHeight(nodeCount);
    final y = height - bottomPadding - index * nodeSpacing;
    // Sway: amplitude shrinks on narrow phones so nodes never clip edges.
    final amplitude = math.min(width * 0.27, 120.0);
    final x = width / 2 + math.sin(index * 1.15) * amplitude;
    return Offset(x.clamp(52.0, math.max(52.0, width - 52)), y);
  }

  List<Offset> centers(int nodeCount, double width) =>
      [for (var i = 0; i < nodeCount; i++) nodeCenter(i, nodeCount, width)];

  /// Cubic-bezier control points between two consecutive centers: vertical
  /// handles give the smooth S-curve (no kinks at nodes).
  (Offset, Offset) controlPoints(Offset from, Offset to) {
    final dy = (to.dy - from.dy) * 0.55;
    return (Offset(from.dx, from.dy + dy), Offset(to.dx, to.dy - dy));
  }

  /// Index of the node to auto-scroll to: the current one, else the first
  /// locked one after progress, else the last node. -1 for an empty map.
  static int focusIndex(List<JourneyNodeData> nodes) {
    if (nodes.isEmpty) return -1;
    for (var i = 0; i < nodes.length; i++) {
      if (nodes[i].state == JourneyNodeState.current) return i;
    }
    for (var i = 0; i < nodes.length; i++) {
      if (nodes[i].state == JourneyNodeState.locked) return i;
    }
    return nodes.length - 1;
  }
}

/// Palette per weather variant — sky gradient, far/near mountains, cloud,
/// path and glow. All code-drawn; no raster art is recolored.
@immutable
class JourneyPalette {
  const JourneyPalette({
    required this.skyTop,
    required this.skyBottom,
    required this.farMountain,
    required this.nearMountain,
    required this.cloud,
    required this.pathDone,
    required this.pathLocked,
    required this.glow,
    required this.headerSurface,
  });

  final Color skyTop;
  final Color skyBottom;
  final Color farMountain;
  final Color nearMountain;
  final Color cloud;
  final Color pathDone;
  final Color pathLocked;
  final Color glow;
  final Color headerSurface;

  static JourneyPalette of(JourneyWeather weather) => switch (weather) {
        JourneyWeather.day => const JourneyPalette(
            skyTop: Color(0xFF7EC8F7),
            skyBottom: Color(0xFFE8F7FF),
            farMountain: Color(0xFF9DB8E8),
            nearMountain: Color(0xFF5E8F6E),
            cloud: Color(0xE6FFFFFF),
            pathDone: Color(0xFFFFBB31),
            pathLocked: Color(0xFFB9C6D8),
            glow: Color(0xFFFFE29A),
            headerSurface: Color(0xE623134A),
          ),
        JourneyWeather.sunset => const JourneyPalette(
            skyTop: Color(0xFF5B2A86),
            skyBottom: Color(0xFFFF9E64),
            farMountain: Color(0xFF7A4A8F),
            nearMountain: Color(0xFF3E2A5E),
            cloud: Color(0xCCFFD9C0),
            pathDone: Color(0xFFFFBB31),
            pathLocked: Color(0xFF9A7FB8),
            glow: Color(0xFFFFC46B),
            headerSurface: Color(0xE623134A),
          ),
        JourneyWeather.night => const JourneyPalette(
            skyTop: Color(0xFF131030),
            skyBottom: Color(0xFF2A1B5E),
            farMountain: Color(0xFF3A2A72),
            nearMountain: Color(0xFF1E1547),
            cloud: Color(0x668F7FD6),
            pathDone: Color(0xFFFFBB31),
            pathLocked: Color(0xFF5A4E8F),
            glow: Color(0xFFB79CFF),
            headerSurface: Color(0xE623134A),
          ),
        JourneyWeather.rain => const JourneyPalette(
            skyTop: Color(0xFF4A5E7A),
            skyBottom: Color(0xFF9FB4C8),
            farMountain: Color(0xFF6E8299),
            nearMountain: Color(0xFF42586E),
            cloud: Color(0xCCDFE8F2),
            pathDone: Color(0xFFFFBB31),
            pathLocked: Color(0xFF8FA3B8),
            glow: Color(0xFFCFE6FF),
            headerSurface: Color(0xE623134A),
          ),
      };
}

/// Arabic best-time label: `أفضل وقت: ٢:٠٥` style digits stay Western for
/// scannability (matches display_code convention), words are Arabic.
String formatBestTimeAr(Duration? best) {
  if (best == null) return 'لم يُكمل بعد';
  final m = best.inMinutes;
  final s = best.inSeconds % 60;
  final mm = m.toString().padLeft(2, '0');
  final ss = s.toString().padLeft(2, '0');
  return 'أفضل وقت: $mm:$ss';
}

/// Preview/default data so the screen renders standalone (design review,
/// widget tests, integrator smoke test) before backend wiring exists.
List<JourneyNodeData> journeyPreviewNodes() => const [
      JourneyNodeData(
        id: 'level_001_green_valley',
        titleAr: 'الوادي الأخضر',
        displayCode: '1-1',
        state: JourneyNodeState.completed,
        stars: 3,
        bestTime: Duration(minutes: 1, seconds: 42),
        pieces: 16,
        isWorldGate: true,
        subtitleAr: 'بداية الرحلة',
        accent: Color(0xFF23C41C),
      ),
      JourneyNodeData(
        id: 'level_002_green_valley',
        titleAr: 'طاحونة الربيع',
        displayCode: '1-2',
        state: JourneyNodeState.completed,
        stars: 2,
        bestTime: Duration(minutes: 2, seconds: 5),
        pieces: 16,
        accent: Color(0xFF23C41C),
      ),
      JourneyNodeData(
        id: 'level_003_green_valley',
        titleAr: 'قلعة الثلج',
        displayCode: '1-3',
        state: JourneyNodeState.completed,
        stars: 3,
        bestTime: Duration(minutes: 3, seconds: 11),
        pieces: 36,
        accent: Color(0xFF4AA8E8),
      ),
      JourneyNodeData(
        id: 'level_004_green_valley',
        titleAr: 'منطاد السماء',
        displayCode: '1-4',
        state: JourneyNodeState.current,
        pieces: 64,
        subtitleAr: 'أنت هنا الآن',
        accent: Color(0xFF8F3DF4),
      ),
      JourneyNodeData(
        id: 'level_005_green_valley',
        titleAr: 'شجرة الخريف',
        displayCode: '1-5',
        pieces: 100,
        accent: Color(0xFFF08A24),
      ),
      JourneyNodeData(
        id: 'level_006_green_valley',
        titleAr: 'بوابة العالم التالي',
        displayCode: '1-6',
        pieces: 100,
        isWorldGate: true,
        subtitleAr: 'عالم جديد بانتظارك',
        accent: Color(0xFFFFBB31),
      ),
    ];
