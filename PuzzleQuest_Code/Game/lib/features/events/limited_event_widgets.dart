import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'event_calendar_screen.dart';
import 'events_models.dart';

/// Ticking countdown label. Rebuilds once per second while [target] is in
/// the future; pass [tick] false in tests / static previews.
class CountdownText extends StatefulWidget {
  const CountdownText({
    super.key,
    required this.target,
    required this.now,
    this.prefixAr = 'ينتهي خلال',
    this.tick = true,
    this.style,
  });

  final DateTime target;

  /// Clock source (injectable for tests).
  final DateTime Function() now;
  final String prefixAr;
  final bool tick;
  final TextStyle? style;

  @override
  State<CountdownText> createState() => _CountdownTextState();
}

class _CountdownTextState extends State<CountdownText> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.tick) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() {});
        if (!widget.target.isAfter(widget.now())) _timer?.cancel();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.target.difference(widget.now());
    final text = left <= Duration.zero
        ? 'انتهى الحدث'
        : '${widget.prefixAr} ${formatCountdownAr(left)}';
    return Text(text, style: widget.style);
  }
}

/// Home-screen banner for a limited-time event (حدث محدود).
///
/// Tap fires [onTap] (host usually opens [showLimitedEventSheet]); the
/// banner itself joins nothing and grants nothing.
class LimitedEventBanner extends StatelessWidget {
  const LimitedEventBanner({
    super.key,
    required this.event,
    required this.now,
    this.onTap,
    this.tick = true,
  });

  final GameEvent event;
  final DateTime Function() now;
  final VoidCallback? onTap;
  final bool tick;

  @override
  Widget build(BuildContext context) {
    final current = now();
    final live = event.isLiveAt(current);
    final accent = eventKindColor(event.kind);
    return Directionality(
      textDirection: TextDirection.rtl,
      child: InkWell(
        key: Key('limited-banner-${event.id}'),
        borderRadius: BorderRadius.circular(PQRadii.card),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(PQSpace.x4),
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: [accent, PQColors.surface]),
            borderRadius: BorderRadius.circular(PQRadii.card),
            boxShadow: live
                ? [BoxShadow(color: accent, blurRadius: 16, spreadRadius: 1)]
                : null,
          ),
          child: Row(
            children: [
              Icon(eventKindIcon(event.kind), color: PQColors.white, size: 36),
              const SizedBox(width: PQSpace.x3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(event.titleAr,
                        style: const TextStyle(
                          color: PQColors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        )),
                    if (event.subtitleAr.isNotEmpty)
                      Text(event.subtitleAr,
                          style: const TextStyle(color: PQColors.white)),
                    CountdownText(
                      target: live ? event.endsAt : event.startsAt,
                      now: now,
                      prefixAr: live ? 'ينتهي خلال' : 'يبدأ خلال',
                      tick: tick,
                      style: const TextStyle(
                          color: PQColors.gold, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ),
              if (event.rewardLabelAr.isNotEmpty)
                Chip(
                  label: Text(event.rewardLabelAr),
                  backgroundColor: PQColors.gold,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Detail sheet body for a limited-time event. [onJoin] is the host's
/// server join/navigation action; rewards listed are server-written labels.
class LimitedEventDetailSheet extends StatelessWidget {
  const LimitedEventDetailSheet({
    super.key,
    required this.event,
    required this.now,
    this.rewardLinesAr = const [],
    this.onJoin,
    this.tick = true,
  });

  final GameEvent event;
  final DateTime Function() now;

  /// Server-written reward lines, e.g. `المركز الأول: ١٠٠٠ عملة`.
  final List<String> rewardLinesAr;
  final VoidCallback? onJoin;
  final bool tick;

  @override
  Widget build(BuildContext context) {
    final current = now();
    final live = event.isLiveAt(current);
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Padding(
        padding: const EdgeInsets.all(PQSpace.x4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(eventKindIcon(event.kind),
                    color: eventKindColor(event.kind), size: 32),
                const SizedBox(width: PQSpace.x2),
                Expanded(
                  child: Text(event.titleAr,
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.bold)),
                ),
                Chip(label: Text(event.statusLabelAr(current))),
              ],
            ),
            if (event.subtitleAr.isNotEmpty) ...[
              const SizedBox(height: PQSpace.x2),
              Text(event.subtitleAr),
            ],
            const SizedBox(height: PQSpace.x3),
            Row(
              children: [
                const Icon(Icons.schedule, size: 18),
                const SizedBox(width: PQSpace.x1),
                CountdownText(
                  target: live ? event.endsAt : event.startsAt,
                  now: now,
                  prefixAr: live ? 'ينتهي خلال' : 'يبدأ خلال',
                  tick: tick,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ],
            ),
            if (rewardLinesAr.isNotEmpty) ...[
              const SizedBox(height: PQSpace.x3),
              const Text('الجوائز',
                  style: TextStyle(fontWeight: FontWeight.bold)),
              for (final line in rewardLinesAr)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.card_giftcard),
                  title: Text(line),
                ),
            ],
            const SizedBox(height: PQSpace.x4),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: Key('limited-join-${event.id}'),
                onPressed: live ? onJoin : null,
                child: Text(live ? 'شارك الآن' : 'لم يبدأ بعد'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens [LimitedEventDetailSheet] as a modal bottom sheet.
Future<void> showLimitedEventSheet(
  BuildContext context, {
  required GameEvent event,
  required DateTime Function() now,
  List<String> rewardLinesAr = const [],
  VoidCallback? onJoin,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) => LimitedEventDetailSheet(
      event: event,
      now: now,
      rewardLinesAr: rewardLinesAr,
      onJoin: onJoin,
    ),
  );
}

/// Double-coins weekend visuals (عملات مضاعفة): full banner for home and a
/// compact chip for HUDs. The multiplier is applied by the server when it
/// credits rewards; these widgets only advertise the server schedule.
class DoubleCoinsBanner extends StatelessWidget {
  const DoubleCoinsBanner({
    super.key,
    required this.state,
    required this.now,
    this.onTap,
  });

  final DoubleCoinsState state;
  final DateTime now;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final active = state.isActiveAt(now);
    return Directionality(
      textDirection: TextDirection.rtl,
      child: InkWell(
        key: const Key('double-coins-banner'),
        borderRadius: BorderRadius.circular(PQRadii.card),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(PQSpace.x4),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: active
                  ? const [PQColors.gold, PQColors.primary]
                  : const [PQColors.surface, PQColors.background],
            ),
            borderRadius: BorderRadius.circular(PQRadii.card),
            border: Border.all(color: PQColors.gold, width: active ? 2 : 1),
            boxShadow: active
                ? const [
                    BoxShadow(
                        color: PQColors.gold, blurRadius: 18, spreadRadius: 1),
                  ]
                : null,
          ),
          child: Row(
            children: [
              const Icon(Icons.monetization_on,
                  color: PQColors.white, size: 40),
              const SizedBox(width: PQSpace.x3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      active
                          ? '${state.titleAr} — عطلة نهاية الأسبوع!'
                          : state.titleAr,
                      style: const TextStyle(
                        color: PQColors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(state.statusLabelAr(now),
                        style: const TextStyle(color: PQColors.white)),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: PQSpace.x3, vertical: PQSpace.x1),
                decoration: BoxDecoration(
                  color: PQColors.background,
                  borderRadius: BorderRadius.circular(PQRadii.small),
                ),
                child: Text(state.badgeLabelAr,
                    style: const TextStyle(
                      color: PQColors.gold,
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    )),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact double-coins chip for in-game HUDs; renders nothing when the
/// window is neither active nor upcoming.
class DoubleCoinsChip extends StatelessWidget {
  const DoubleCoinsChip({super.key, required this.state, required this.now});

  final DoubleCoinsState state;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    if (!state.isActiveAt(now) && !state.isUpcomingAt(now)) {
      return const SizedBox.shrink();
    }
    final active = state.isActiveAt(now);
    return Chip(
      key: const Key('double-coins-chip'),
      avatar: const Icon(Icons.monetization_on, size: 18),
      label: Text(active
          ? 'عملات ${state.badgeLabelAr}'
          : 'عملات ${state.badgeLabelAr} قريباً'),
      backgroundColor: active ? PQColors.gold : PQColors.surface,
      labelStyle: TextStyle(
          color: active ? PQColors.background : PQColors.muted,
          fontWeight: FontWeight.bold),
    );
  }
}
