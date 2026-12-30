import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'events_models.dart';

/// Dot / accent colour per event kind (approved palette only).
Color eventKindColor(GameEventKind kind) => switch (kind) {
      GameEventKind.season => PQColors.primary,
      GameEventKind.limited => PQColors.danger,
      GameEventKind.doubleCoins => PQColors.gold,
      GameEventKind.puzzleRush => PQColors.success,
      GameEventKind.daily => PQColors.purple,
    };

IconData eventKindIcon(GameEventKind kind) => switch (kind) {
      GameEventKind.season => Icons.emoji_events,
      GameEventKind.limited => Icons.local_fire_department,
      GameEventKind.doubleCoins => Icons.monetization_on,
      GameEventKind.puzzleRush => Icons.timer,
      GameEventKind.daily => Icons.calendar_today,
    };

/// Month calendar of scheduled events (تقويم الفعاليات).
///
/// Pure presentation: [events] and [today] come from the host (server
/// schedule + device clock); tapping an event fires [onEventTap]. Nothing
/// here joins an event or grants a reward.
class EventCalendarScreen extends StatefulWidget {
  const EventCalendarScreen({
    super.key,
    required this.events,
    required this.today,
    this.onEventTap,
    this.onBack,
  });

  final List<GameEvent> events;
  final DateTime today;
  final ValueChanged<GameEvent>? onEventTap;
  final VoidCallback? onBack;

  @override
  State<EventCalendarScreen> createState() => _EventCalendarScreenState();
}

class _EventCalendarScreenState extends State<EventCalendarScreen> {
  late int _year = widget.today.year;
  late int _month = widget.today.month;
  late DateTime _selected =
      DateTime(widget.today.year, widget.today.month, widget.today.day);

  void _shiftMonth(int delta) {
    final next = DateTime(_year, _month + delta, 1);
    setState(() {
      _year = next.year;
      _month = next.month;
    });
  }

  @override
  Widget build(BuildContext context) {
    final days = buildMonthGrid(
      year: _year,
      month: _month,
      today: widget.today,
      events: widget.events,
    );
    final selectedEvents =
        widget.events.where((e) => e.coversDay(_selected)).toList();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: PQColors.background,
        appBar: AppBar(
          backgroundColor: PQColors.surface,
          foregroundColor: PQColors.white,
          title: const Text('تقويم الفعاليات'),
          leading: widget.onBack == null
              ? null
              : IconButton(
                  icon: const Icon(Icons.arrow_back),
                  onPressed: widget.onBack,
                ),
        ),
        body: ListView(
          padding: const EdgeInsets.all(PQSpace.x4),
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  key: const Key('events-prev-month'),
                  icon: const Icon(Icons.chevron_right, color: PQColors.white),
                  tooltip: 'الشهر السابق',
                  onPressed: () => _shiftMonth(-1),
                ),
                Text(
                  '${arabicMonthNames[_month - 1]} $_year',
                  style: const TextStyle(
                    color: PQColors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                IconButton(
                  key: const Key('events-next-month'),
                  icon: const Icon(Icons.chevron_left, color: PQColors.white),
                  tooltip: 'الشهر التالي',
                  onPressed: () => _shiftMonth(1),
                ),
              ],
            ),
            const SizedBox(height: PQSpace.x2),
            Row(
              children: [
                for (final name in arabicWeekdayShort)
                  Expanded(
                    child: Text(
                      name,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: PQColors.muted,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: PQSpace.x2),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: days.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                mainAxisSpacing: 4,
                crossAxisSpacing: 4,
              ),
              itemBuilder: (context, i) => _dayCell(days[i]),
            ),
            const SizedBox(height: PQSpace.x4),
            Text(
              'فعاليات ${_selected.day} ${arabicMonthNames[_selected.month - 1]}',
              style: const TextStyle(
                color: PQColors.white,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: PQSpace.x2),
            if (selectedEvents.isEmpty)
              const Text(
                'لا توجد فعاليات في هذا اليوم.',
                style: TextStyle(color: PQColors.muted),
              )
            else
              for (final event in selectedEvents) _eventRow(event),
          ],
        ),
      ),
    );
  }

  Widget _dayCell(CalendarDay day) {
    final selected = day.date == _selected;
    return InkWell(
      key: Key('events-day-${day.date.year}-${day.date.month}-${day.date.day}'),
      borderRadius: BorderRadius.circular(PQRadii.small),
      onTap: () => setState(() => _selected = day.date),
      child: Container(
        decoration: BoxDecoration(
          color: selected ? PQColors.primary : PQColors.surface,
          borderRadius: BorderRadius.circular(PQRadii.small),
          border: day.isToday
              ? Border.all(color: PQColors.gold, width: 2)
              : null,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              '${day.date.day}',
              style: TextStyle(
                color: day.inMonth ? PQColors.white : PQColors.muted,
                fontWeight: day.isToday ? FontWeight.bold : FontWeight.normal,
              ),
            ),
            const SizedBox(height: 2),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (final event in day.events.take(3))
                  Container(
                    width: 6,
                    height: 6,
                    margin: const EdgeInsets.symmetric(horizontal: 1),
                    decoration: BoxDecoration(
                      color: eventKindColor(event.kind),
                      shape: BoxShape.circle,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _eventRow(GameEvent event) {
    final live = event.isLiveAt(widget.today);
    return Card(
      color: PQColors.surface,
      child: ListTile(
        leading: Icon(eventKindIcon(event.kind),
            color: eventKindColor(event.kind)),
        title: Text(event.titleAr,
            style: const TextStyle(color: PQColors.white)),
        subtitle: Text(
          '${event.kind.labelAr} • ${event.statusLabelAr(widget.today)}'
          '${event.rewardLabelAr.isEmpty ? '' : ' • ${event.rewardLabelAr}'}',
          style: const TextStyle(color: PQColors.muted),
        ),
        trailing: live
            ? const Chip(
                label: Text('جارٍ الآن'),
                backgroundColor: PQColors.success,
              )
            : const Icon(Icons.chevron_left, color: PQColors.muted),
        onTap: widget.onEventTap == null
            ? null
            : () => widget.onEventTap!(event),
      ),
    );
  }
}
