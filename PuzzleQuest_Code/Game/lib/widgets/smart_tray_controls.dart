import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../game/smart_tray.dart';

/// Arabic-first (RTL) smart-tray controls: one horizontally scrolling row
/// of sort chips and highlight chips. Presentation only; the parent owns
/// state, persistence and the piece list. No animation is introduced here,
/// so reduced-motion / low-end modes need no special casing in this widget
/// (the parent gates the tray dimming animation instead).
class SmartTrayControls extends StatelessWidget {
  const SmartTrayControls({
    super.key,
    required this.arabic,
    required this.sort,
    required this.filter,
    required this.onSortChanged,
    required this.onFilterChanged,
    this.enabled = true,
  });

  final bool arabic;
  final TraySort sort;
  final TrayFilter filter;
  final ValueChanged<TraySort> onSortChanged;
  final ValueChanged<TrayFilter> onFilterChanged;
  final bool enabled;

  String _tr(String ar, String en) => arabic ? ar : en;

  @override
  Widget build(BuildContext context) {
    // Explicit direction so Arabic controls read right-to-left even though
    // the piece grid below is pinned LTR for drag geometry.
    return Directionality(
      textDirection: arabic ? TextDirection.rtl : TextDirection.ltr,
      child: SizedBox(
        height: 40,
        child: SingleChildScrollView(
          key: const ValueKey('smart-tray-controls'),
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(children: [
            _label(_tr('ترتيب:', 'Sort:')),
            _sortChip(TraySort.defaultOrder, _tr('الافتراضي', 'Default')),
            _sortChip(TraySort.edgesFirst, _tr('الحواف أولاً', 'Edges first')),
            _sortChip(TraySort.cornersFirst, _tr('الأركان أولاً', 'Corners first')),
            _sortChip(TraySort.byRegion, _tr('حسب المنطقة', 'By region')),
            const SizedBox(width: 10),
            _label(_tr('إبراز:', 'Highlight:')),
            _filterChip(TrayFilter.none, _tr('الكل', 'All')),
            _filterChip(TrayFilter.nextToPlaced, _tr('بجانب المثبتة', 'Next to placed')),
            _filterChip(TrayFilter.corners, _tr('الأركان', 'Corners')),
            _filterChip(TrayFilter.edges, _tr('الحواف', 'Edges')),
            _filterChip(TrayFilter.interior, _tr('الداخل', 'Interior')),
            _filterChip(TrayFilter.topHalf, _tr('الأعلى', 'Top')),
            _filterChip(TrayFilter.bottomHalf, _tr('الأسفل', 'Bottom')),
            _filterChip(TrayFilter.leftHalf, _tr('اليسار', 'Left')),
            _filterChip(TrayFilter.rightHalf, _tr('اليمين', 'Right')),
            if (filter != TrayFilter.none)
              TextButton.icon(
                key: const ValueKey('smart-tray-clear-filter'),
                onPressed: enabled ? () => onFilterChanged(TrayFilter.none) : null,
                icon: const Icon(Icons.clear_rounded, size: 16),
                label: Text(_tr('مسح الإبراز', 'Clear highlight')),
              ),
          ]),
        ),
      ),
    );
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsetsDirectional.only(end: 6),
        child: Text(text,
            style: const TextStyle(
                color: PQColors.gold, fontSize: 12, fontWeight: FontWeight.w700)),
      );

  Widget _sortChip(TraySort value, String label) => _chip(
        key: ValueKey('smart-tray-sort-${value.name}'),
        label: label,
        selected: sort == value,
        onSelected: () => onSortChanged(value),
      );

  Widget _filterChip(TrayFilter value, String label) => _chip(
        key: ValueKey('smart-tray-filter-${value.name}'),
        label: label,
        selected: filter == value,
        onSelected: () => onFilterChanged(value),
      );

  Widget _chip({
    required Key key,
    required String label,
    required bool selected,
    required VoidCallback onSelected,
  }) =>
      Padding(
        padding: const EdgeInsetsDirectional.only(end: 6),
        child: ChoiceChip(
          key: key,
          label: Text(label, style: const TextStyle(fontSize: 12)),
          selected: selected,
          visualDensity: VisualDensity.compact,
          selectedColor: PQColors.gold,
          labelStyle: TextStyle(
              color: selected ? const Color(0xFF23134A) : PQColors.white,
              fontWeight: FontWeight.w700),
          backgroundColor: PQColors.surface,
          side: const BorderSide(color: Color(0xFFECC46F), width: .8),
          showCheckmark: false,
          onSelected: enabled ? (_) => onSelected() : null,
        ),
      );
}
