import 'dart:async';

import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Home retention card: daily puzzle CTA, streak flame + freeze,
/// up to three missions with progress, and the weekly chest countdown.
///
/// This widget is presentation-only. It performs no API calls and invents
/// no rewards: every value (including any [RetentionMission.rewardLabel]
/// and [RetentionHomeData.weeklyChestReady]) must come from the
/// server-authoritative state the coordinator passes in, and every action
/// is delegated through a callback. A null callback disables that action.
enum RetentionHomeState {
  /// Server data is available in [RetentionHomeCard.data].
  ready,

  /// No retention data yet (e.g. first launch / nothing scheduled).
  empty,

  /// Offline. When data is also supplied it is shown as last-known state,
  /// but server actions (missions, chest) are disabled until reconnect.
  offline,
}

/// One mission row. [progress] is clamped to `0..target` for display.
class RetentionMission {
  const RetentionMission({
    required this.id,
    required this.title,
    required this.progress,
    required this.target,
    this.completed = false,
    this.claimable = false,
    this.rewardLabel,
  });

  final String id;
  final String title;
  final int progress;
  final int target;

  /// Server-confirmed completion. Display only; never grants anything here.
  final bool completed;

  /// Server-confirmed eligibility to claim. The claim itself happens in
  /// the coordinator via [RetentionHomeCard.onMissionPressed].
  final bool claimable;

  /// Server-supplied reward text, shown verbatim. Null hides the reward;
  /// this widget never fabricates an amount.
  final String? rewardLabel;

  int get clampedProgress =>
      target <= 0 ? 0 : progress.clamp(0, target).toInt();

  double get fraction =>
      target <= 0 ? 0 : clampedProgress / target;
}

/// Immutable view data for [RetentionHomeCard], built by the coordinator
/// from the server response.
class RetentionHomeData {
  const RetentionHomeData({
    this.dailyTitle,
    this.dailySubtitle,
    this.dailyCompleted = false,
    this.streakDays = 0,
    this.streakFreezes = 0,
    this.missions = const <RetentionMission>[],
    this.weeklyChestEndsAt,
    this.weeklyChestReady = false,
    this.weeklyChestProgress,
    this.weeklyChestTarget,
  });

  /// Server-supplied daily puzzle title; null falls back to a generic
  /// localized label (no invented puzzle name).
  final String? dailyTitle;
  final String? dailySubtitle;
  final bool dailyCompleted;

  /// Current streak length in days, and owned streak-freeze count.
  final int streakDays;
  final int streakFreezes;

  /// Shown in order, at most the first three.
  final List<RetentionMission> missions;

  /// When the weekly chest period ends; null hides the countdown.
  final DateTime? weeklyChestEndsAt;

  /// Server-confirmed chest can be opened now. A countdown reaching zero
  /// alone never flips this on — the coordinator must confirm.
  final bool weeklyChestReady;

  /// Optional server-supplied chest progress (e.g. keys earned / needed).
  final int? weeklyChestProgress;
  final int? weeklyChestTarget;
}

class RetentionHomeCard extends StatefulWidget {
  const RetentionHomeCard({
    super.key,
    required this.arabic,
    this.state = RetentionHomeState.ready,
    this.data,
    this.now,
    this.onDailyPressed,
    this.onStreakPressed,
    this.onMissionPressed,
    this.onMissionsPressed,
    this.onWeeklyChestPressed,
    this.onRetryPressed,
  });

  final bool arabic;
  final RetentionHomeState state;
  final RetentionHomeData? data;

  /// Injectable clock for tests/previews. When set, the countdown is
  /// static; otherwise it ticks once a minute (once a second under 1h).
  final DateTime? now;

  final VoidCallback? onDailyPressed;
  final VoidCallback? onStreakPressed;

  /// Called with the mission id; the coordinator decides whether that
  /// means opening missions or claiming a server-eligible reward.
  final ValueChanged<String>? onMissionPressed;

  /// "View all missions" action; hidden when null.
  final VoidCallback? onMissionsPressed;

  /// Only enabled when the server says the chest is ready.
  final VoidCallback? onWeeklyChestPressed;

  /// Retry for the empty/offline states; hidden when null.
  final VoidCallback? onRetryPressed;

  @override
  State<RetentionHomeCard> createState() => _RetentionHomeCardState();
}

class _RetentionHomeCardState extends State<RetentionHomeCard> {
  Timer? _ticker;

  bool get _ar => widget.arabic;
  String _t(String ar, String en) => _ar ? ar : en;

  DateTime get _now => widget.now ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _syncTicker();
  }

  @override
  void didUpdateWidget(RetentionHomeCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTicker();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  void _syncTicker() {
    _ticker?.cancel();
    _ticker = null;
    final endsAt = widget.data?.weeklyChestEndsAt;
    if (widget.now != null ||
        endsAt == null ||
        widget.data?.weeklyChestReady == true) {
      return;
    }
    final remaining = endsAt.difference(DateTime.now());
    if (remaining.isNegative) return;
    _ticker = Timer.periodic(
      remaining < const Duration(hours: 1)
          ? const Duration(seconds: 1)
          : const Duration(minutes: 1),
      (_) {
        if (mounted) setState(() {});
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    return Directionality(
      textDirection: _ar ? TextDirection.rtl : TextDirection.ltr,
      child: Semantics(
        container: true,
        label: _t('بطاقة التحديات اليومية', 'Daily retention card'),
        child: Container(
          padding: const EdgeInsets.all(PQSpace.x4),
          decoration: BoxDecoration(
            color: PQColors.surface,
            borderRadius: BorderRadius.circular(PQRadii.card),
            border: Border.all(
              color: PQColors.gold.withValues(alpha: 0.45),
              width: 1.5,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.state == RetentionHomeState.offline) ...[
                _offlineBanner(),
                const SizedBox(height: PQSpace.x3),
              ],
              if (data == null ||
                  widget.state == RetentionHomeState.empty)
                _placeholder()
              else ...[
                _dailyRow(data),
                const SizedBox(height: PQSpace.x3),
                _streakRow(data),
                if (data.missions.isNotEmpty) ...[
                  const SizedBox(height: PQSpace.x4),
                  _missionsHeader(),
                  const SizedBox(height: PQSpace.x2),
                  for (final mission in data.missions.take(3)) ...[
                    _missionRow(mission),
                    const SizedBox(height: PQSpace.x2),
                  ],
                ],
                const SizedBox(height: PQSpace.x2),
                _weeklyChestRow(data),
              ],
            ],
          ),
        ),
      ),
    );
  }

  bool get _offline => widget.state == RetentionHomeState.offline;

  Widget _offlineBanner() {
    return Semantics(
      liveRegion: true,
      label: _t(
        'أنت غير متصل. تُعرض آخر بيانات معروفة، والمكافآت تحتاج اتصالًا بالخادم.',
        'You are offline. Showing last known data; rewards need a server connection.',
      ),
      child: Row(
          children: [
            const ExcludeSemantics(
              child: Icon(Icons.cloud_off_rounded,
                  color: PQColors.danger, size: 20),
            ),
            const SizedBox(width: PQSpace.x2),
            Expanded(
              child: ExcludeSemantics(
                child: Text(
                  _t('غير متصل — آخر بيانات معروفة',
                      'Offline — last known data'),
                  style: const TextStyle(
                      color: PQColors.muted,
                      fontWeight: FontWeight.w600),
                ),
              ),
            ),
            if (widget.onRetryPressed != null)
              TextButton(
                onPressed: widget.onRetryPressed,
                style: TextButton.styleFrom(
                  minimumSize: const Size(
                      PQSpace.minTouch, PQSpace.minTouch),
                  foregroundColor: PQColors.gold,
                ),
                child: Text(_t('إعادة المحاولة', 'Retry')),
              ),
          ],
        ),
    );
  }

  Widget _placeholder() {
    final offline = _offline;
    final message = offline
        ? _t('لا توجد بيانات محفوظة بعد. اتصل بالإنترنت لعرض تحديات اليوم.',
            'No saved data yet. Connect to see today\'s challenges.')
        : _t('لا توجد تحديات متاحة الآن. عُد لاحقًا!',
            'No challenges available right now. Check back later!');
    return Semantics(
      liveRegion: true,
      label: message,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  offline
                      ? Icons.cloud_off_rounded
                      : Icons.extension_off_rounded,
                  color: PQColors.muted,
                  size: 36,
                ),
                const SizedBox(height: PQSpace.x2),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: PQColors.muted),
                ),
              ],
            ),
          ),
          if (widget.onRetryPressed != null) ...[
            const SizedBox(height: PQSpace.x3),
            FilledButton.icon(
              onPressed: widget.onRetryPressed,
              icon: const Icon(Icons.refresh_rounded),
              label: Text(_t('إعادة المحاولة', 'Retry')),
              style: FilledButton.styleFrom(
                minimumSize:
                    const Size(PQSpace.minTouch, PQSpace.minTouch),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _dailyRow(RetentionHomeData data) {
    final title = data.dailyTitle ??
        _t('لغز اليوم', 'Daily puzzle');
    final subtitle = data.dailyCompleted
        ? _t('اكتمل لغز اليوم — أحسنت!', 'Daily puzzle completed — well done!')
        : (data.dailySubtitle ??
            _t('تحدٍّ جديد بانتظارك اليوم', 'A new challenge awaits today'));
    final cta = data.dailyCompleted
        ? _t('العب مجددًا', 'Play again')
        : _t('العب الآن', 'Play now');
    return Row(
      children: [
        ExcludeSemantics(
          child: Icon(
            data.dailyCompleted
                ? Icons.check_circle_rounded
                : Icons.calendar_today_rounded,
            color: data.dailyCompleted
                ? PQColors.success
                : PQColors.gold,
            size: 32,
          ),
        ),
        const SizedBox(width: PQSpace.x3),
        Expanded(
          child: Semantics(
            label: '$title. $subtitle',
            child: ExcludeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: PQColors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: PQColors.muted),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: PQSpace.x2),
        Semantics(
          button: true,
          enabled: widget.onDailyPressed != null,
          label: '$cta: $title',
          onTap: widget.onDailyPressed,
          child: ExcludeSemantics(
            child: FilledButton(
              onPressed: widget.onDailyPressed,
              style: FilledButton.styleFrom(
                minimumSize:
                    const Size(PQSpace.minTouch, PQSpace.minTouch),
                backgroundColor: PQColors.actionGreen,
                foregroundColor: PQColors.background,
                disabledBackgroundColor:
                    PQColors.muted.withValues(alpha: 0.25),
                disabledForegroundColor: PQColors.muted,
              ),
              child: Text(cta),
            ),
          ),
        ),
      ],
    );
  }

  Widget _streakRow(RetentionHomeData data) {
    final days = data.streakDays < 0 ? 0 : data.streakDays;
    final freezes = data.streakFreezes < 0 ? 0 : data.streakFreezes;
    final label = _t(
      'سلسلة $days يوم، و$freezes تجميد سلسلة متاح',
      '$days day streak, $freezes streak freezes available',
    );
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.local_fire_department_rounded,
          color: days > 0 ? PQColors.gold : PQColors.muted,
          size: 24,
        ),
        const SizedBox(width: PQSpace.x1),
        Text(
          '$days',
          style: const TextStyle(
            color: PQColors.white,
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(width: PQSpace.x1),
        Text(
          _t('يوم متتالٍ', 'day streak'),
          style: const TextStyle(color: PQColors.muted),
        ),
        const SizedBox(width: PQSpace.x4),
        const Icon(Icons.ac_unit_rounded,
            color: PQColors.muted, size: 20),
        const SizedBox(width: PQSpace.x1),
        Text(
          '×$freezes',
          style: const TextStyle(
            color: PQColors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(width: PQSpace.x1),
        Text(
          _t('تجميد', 'freeze'),
          style: const TextStyle(color: PQColors.muted),
        ),
      ],
    );
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Semantics(
        button: widget.onStreakPressed != null,
        enabled: widget.onStreakPressed != null,
        label: label,
        onTap: widget.onStreakPressed,
        child: ExcludeSemantics(
          child: InkWell(
            onTap: widget.onStreakPressed,
            borderRadius: BorderRadius.circular(PQRadii.small),
            child: ConstrainedBox(
              constraints:
                  const BoxConstraints(minHeight: PQSpace.minTouch),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                widthFactor: 1,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: content,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _missionsHeader() {
    return Row(
      children: [
        Expanded(
          child: Text(
            _t('مهام اليوم', "Today's missions"),
            style: const TextStyle(
              color: PQColors.white,
              fontSize: 15,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        if (widget.onMissionsPressed != null)
          TextButton(
            onPressed: _offline ? null : widget.onMissionsPressed,
            style: TextButton.styleFrom(
              minimumSize:
                  const Size(PQSpace.minTouch, PQSpace.minTouch),
              foregroundColor: PQColors.gold,
              disabledForegroundColor: PQColors.muted,
            ),
            child: Text(_t('عرض الكل', 'View all')),
          ),
      ],
    );
  }

  Widget _missionRow(RetentionMission mission) {
    final progress = mission.clampedProgress;
    final target = mission.target < 0 ? 0 : mission.target;
    final status = mission.completed
        ? _t('اكتملت', 'Completed')
        : mission.claimable
            ? _t('جاهزة للتحصيل', 'Ready to claim')
            : '$progress/$target';
    final semanticsLabel = _t(
      'مهمة ${mission.title}: $progress من $target، $status'
      '${mission.rewardLabel == null ? '' : '، المكافأة ${mission.rewardLabel}'}',
      'Mission ${mission.title}: $progress of $target, $status'
      '${mission.rewardLabel == null ? '' : ', reward ${mission.rewardLabel}'}',
    );
    final enabled = !_offline && widget.onMissionPressed != null;
    return Semantics(
      button: enabled,
      enabled: enabled,
      label: semanticsLabel,
      value: '$progress/$target',
      onTap: enabled ? () => widget.onMissionPressed!(mission.id) : null,
      child: ExcludeSemantics(
        child: InkWell(
          onTap: enabled
              ? () => widget.onMissionPressed!(mission.id)
              : null,
          borderRadius: BorderRadius.circular(PQRadii.small),
          child: ConstrainedBox(
            constraints:
                const BoxConstraints(minHeight: PQSpace.minTouch),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      mission.completed
                          ? Icons.check_circle_rounded
                          : mission.claimable
                              ? Icons.redeem_rounded
                              : Icons.flag_rounded,
                      color: mission.completed
                          ? PQColors.success
                          : mission.claimable
                              ? PQColors.gold
                              : PQColors.muted,
                      size: 20,
                    ),
                    const SizedBox(width: PQSpace.x2),
                    Expanded(
                      child: Text(
                        mission.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            const TextStyle(color: PQColors.white),
                      ),
                    ),
                    if (mission.rewardLabel != null) ...[
                      const SizedBox(width: PQSpace.x2),
                      Text(
                        mission.rewardLabel!,
                        style: const TextStyle(
                          color: PQColors.gold,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                    const SizedBox(width: PQSpace.x2),
                    Text(
                      status,
                      style: TextStyle(
                        color: mission.claimable && !_offline
                            ? PQColors.gold
                            : PQColors.muted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: PQSpace.x1),
                LinearProgressIndicator(
                  value: mission.fraction,
                  minHeight: 6,
                  backgroundColor:
                      PQColors.muted.withValues(alpha: 0.25),
                  valueColor: AlwaysStoppedAnimation<Color>(
                    mission.completed
                        ? PQColors.success
                        : PQColors.gold,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _countdownText(Duration remaining) {
    if (remaining.isNegative || remaining == Duration.zero) {
      return _t('انتهى العدّ — بانتظار تأكيد الخادم',
          'Countdown ended — awaiting server confirmation');
    }
    final days = remaining.inDays;
    final hours = remaining.inHours % 24;
    final minutes = remaining.inMinutes % 60;
    final seconds = remaining.inSeconds % 60;
    if (days > 0) {
      return _t('يتبقى $days يوم و$hours ساعة',
          '$days d $hours h remaining');
    }
    if (hours > 0) {
      return _t('يتبقى $hours ساعة و$minutes دقيقة',
          '$hours h $minutes m remaining');
    }
    if (minutes > 0) {
      return _t('يتبقى $minutes دقيقة و$seconds ثانية',
          '$minutes m $seconds s remaining');
    }
    return _t('يتبقى $seconds ثانية', '$seconds s remaining');
  }

  Widget _weeklyChestRow(RetentionHomeData data) {
    final ready = data.weeklyChestReady && !_offline;
    final endsAt = data.weeklyChestEndsAt;
    final countdown = data.weeklyChestReady
        ? _t('الصندوق جاهز للفتح', 'Chest is ready to open')
        : endsAt == null
            ? _t('لا يوجد موعد محدد بعد', 'No schedule yet')
            : _countdownText(endsAt.difference(_now));
    final progress = data.weeklyChestProgress;
    final target = data.weeklyChestTarget;
    final hasProgress =
        progress != null && target != null && target > 0;
    final clamped = hasProgress
        ? progress.clamp(0, target).toInt()
        : 0;
    final label = _t(
      'الصندوق الأسبوعي: $countdown'
      '${hasProgress ? '، التقدم $clamped من $target' : ''}',
      'Weekly chest: $countdown'
      '${hasProgress ? ', progress $clamped of $target' : ''}',
    );
    return Row(
      children: [
        const ExcludeSemantics(
          child: Icon(Icons.inventory_2_rounded,
              color: PQColors.gold, size: 28),
        ),
        const SizedBox(width: PQSpace.x3),
        Expanded(
          child: Semantics(
            label: label,
            value: hasProgress ? '$clamped/$target' : null,
            child: ExcludeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _t('الصندوق الأسبوعي', 'Weekly chest'),
                    style: const TextStyle(
                      color: PQColors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    countdown,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: PQColors.muted),
                  ),
                  if (hasProgress) ...[
                    const SizedBox(height: PQSpace.x1),
                    LinearProgressIndicator(
                      value: clamped / target,
                      minHeight: 6,
                      backgroundColor:
                          PQColors.muted.withValues(alpha: 0.25),
                      valueColor:
                          const AlwaysStoppedAnimation<Color>(
                              PQColors.gold),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        if (data.weeklyChestReady) ...[
          const SizedBox(width: PQSpace.x2),
          Semantics(
            button: true,
            enabled: ready && widget.onWeeklyChestPressed != null,
            label: _t('افتح الصندوق الأسبوعي', 'Open weekly chest'),
            onTap: ready ? widget.onWeeklyChestPressed : null,
            child: ExcludeSemantics(
              child: FilledButton(
                onPressed:
                    ready ? widget.onWeeklyChestPressed : null,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(
                      PQSpace.minTouch, PQSpace.minTouch),
                  backgroundColor: PQColors.gold,
                  foregroundColor: PQColors.background,
                  disabledBackgroundColor:
                      PQColors.muted.withValues(alpha: 0.25),
                  disabledForegroundColor: PQColors.muted,
                ),
                child: Text(_t('افتح', 'Open')),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
