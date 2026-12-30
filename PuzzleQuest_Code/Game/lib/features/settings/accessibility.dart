import 'dart:math' as math;
import 'dart:ui' show Color;

import 'settings_state.dart';

/// Accessibility policy: colorblind piece markers, font scaling and
/// high-contrast checks. Pure Dart (only `dart:ui` Color) so every rule
/// is unit tested; the widgets live in `accessibility_widgets.dart`.

/// Shape stamped on a piece when colorblind markers are enabled, so
/// pieces stay distinguishable without relying on hue alone. The mapping
/// from piece color slot -> shape is fixed forever (players learn it);
/// append new shapes, never reshuffle existing ones.
enum PqPieceMarker {
  circle,
  triangle,
  square,
  diamond,
  cross,
  star,
  hexagon,
  heart;

  String labelAr() => switch (this) {
        PqPieceMarker.circle => 'دائرة',
        PqPieceMarker.triangle => 'مثلث',
        PqPieceMarker.square => 'مربع',
        PqPieceMarker.diamond => 'معيّن',
        PqPieceMarker.cross => 'صليب',
        PqPieceMarker.star => 'نجمة',
        PqPieceMarker.hexagon => 'سداسي',
        PqPieceMarker.heart => 'قلب',
      };

  String labelEn() => switch (this) {
        PqPieceMarker.circle => 'Circle',
        PqPieceMarker.triangle => 'Triangle',
        PqPieceMarker.square => 'Square',
        PqPieceMarker.diamond => 'Diamond',
        PqPieceMarker.cross => 'Cross',
        PqPieceMarker.star => 'Star',
        PqPieceMarker.hexagon => 'Hexagon',
        PqPieceMarker.heart => 'Heart',
      };
}

/// Marker for a piece color slot. Slots beyond the legend wrap around
/// deterministically; negative slots are treated as slot 0.
PqPieceMarker pqMarkerForSlot(int colorSlot) {
  final slot = colorSlot < 0 ? 0 : colorSlot;
  return PqPieceMarker.values[slot % PqPieceMarker.values.length];
}

/// One legend row: which shape stands for which piece color slot.
class PqMarkerLegendEntry {
  const PqMarkerLegendEntry({required this.slot, required this.marker});
  final int slot;
  final PqPieceMarker marker;
}

/// Legend for the first [slots] piece colors (default: the full set).
List<PqMarkerLegendEntry> pqMarkerLegend({int slots = 8}) {
  final count = slots.clamp(0, PqPieceMarker.values.length);
  return [
    for (var slot = 0; slot < count; slot++)
      PqMarkerLegendEntry(slot: slot, marker: pqMarkerForSlot(slot)),
  ];
}

/// Representative piece colors used only to render the settings legend.
/// Gameplay keeps its approved artwork; these swatches exist so the
/// legend pairs each shape with a distinct, colorblind-checked hue.
const List<Color> pqLegendSwatches = [
  Color(0xFF3FA7FF), // blue
  Color(0xFFFFB020), // amber
  Color(0xFF39D45E), // green
  Color(0xFFF76B87), // rose
  Color(0xFF8F3DF4), // violet
  Color(0xFF00C2A8), // teal
  Color(0xFFFF7A1A), // orange
  Color(0xFFF7F4FF), // near-white
];

/// Effective text scale = platform scale x player font scale, clamped so
/// layouts never explode: the integrator feeds this into a MediaQuery
/// `TextScaler.linear(...)` override (docs/27).
double pqEffectiveTextScale({
  required double platformScale,
  required double fontScale,
}) {
  final platform = platformScale.isNaN || platformScale <= 0
      ? 1.0
      : platformScale;
  return (platform * clampFontScale(fontScale)).clamp(0.8, 2.0).toDouble();
}

/// WCAG 2.x relative luminance of an sRGB color.
double pqRelativeLuminance(Color color) {
  double channel(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * channel(color.r) +
      0.7152 * channel(color.g) +
      0.0722 * channel(color.b);
}

/// WCAG contrast ratio (1.0 .. 21.0) between two colors.
double pqContrastRatio(Color a, Color b) {
  final la = pqRelativeLuminance(a);
  final lb = pqRelativeLuminance(b);
  final lighter = math.max(la, lb);
  final darker = math.min(la, lb);
  return (lighter + 0.05) / (darker + 0.05);
}

/// High-contrast foreground choice: black or white, whichever contrasts
/// more against [background]. Used for marker stamps and banner text
/// when high contrast is on.
Color pqBestForeground(Color background) {
  const black = Color(0xFF000000);
  const white = Color(0xFFFFFFFF);
  return pqContrastRatio(black, background) >=
          pqContrastRatio(white, background)
      ? black
      : white;
}

/// Whether a foreground/background pair passes WCAG AA for normal text
/// (4.5:1) or large text (3:1).
bool pqPassesWcagAa(Color foreground, Color background,
        {bool largeText = false}) =>
    pqContrastRatio(foreground, background) >= (largeText ? 3.0 : 4.5);
