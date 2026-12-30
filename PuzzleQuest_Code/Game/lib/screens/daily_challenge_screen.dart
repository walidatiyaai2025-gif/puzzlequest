import 'dart:async';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../core/audio_service.dart';
import '../core/daily_challenge_policy.dart';
import '../core/guide_policy.dart';
import '../core/models.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../widgets/guide_overlay.dart';
import '../widgets/pq_widgets.dart';

/// Daily challenge (Arabic-first, RTL).
///
/// One server-selected published puzzle per UTC day, identical for every
/// player, played as a single timed attempt. This screen only renders
/// server state (`GET daily-challenge`), asks the server to start/resume
/// (`POST daily-challenge/start`, inside gameplay), claims the
/// server-computed reward (`POST daily-challenge/claim`) and shows the
/// server leaderboard. It never picks a level, a score or a prize.
///
/// Optional server hooks render only when sent: `difficulties[]`
/// (easy/medium/hard options), `calendar[]`/`streak_calendar[]` (streak
/// calendar) and `missions[]`/`mission_hooks[]` (daily-linked missions,
/// display-only here). Absent hooks degrade to the single server level
/// and numeric streak — no invented rows.
class DailyChallengeScreen extends StatefulWidget {
  const DailyChallengeScreen({super.key, required this.session, required this.onPlay});
  final PuzzleSession session;
  final void Function(String levelId) onPlay;
  @override State<DailyChallengeScreen> createState() => _DailyChallengeScreenState();
}

class _DailyChallengeScreenState extends State<DailyChallengeScreen> {
  PuzzleSession get s => widget.session;
  Map<String, dynamic> _state = {};
  Map<String, dynamic> _board = {};
  String _scope = 'global';
  bool _loading = true; // initial load only; refreshes keep content up
  bool _boardLoading = false;
  String? _loadError; // state failed (shown instead of "unavailable")
  String? _boardError; // leaderboard failed (challenge stays usable)
  String? _claimError;
  String? _notice;
  String? _selectedDifficultyKey;

  /// Claim idempotency: one stable operation key per claim date, kept
  /// across retries until the server confirms (success or duplicate),
  /// so a retry after a lost response replays the SAME request and the
  /// reward can only be credited once. [_claimingDate] is '' for
  /// today's claim, a `yyyy-mm-dd` for a pending earlier day.
  final Map<String, String> _claimKeys = {};
  final Set<String> _failedClaimDates = {};
  String? _claimingDate;
  bool get _claimBusy => _claimingDate != null;

  DailyChallengeView get _view => DailyChallengeView(_state);
  bool get _hasState => _state.isNotEmpty;

  @override void initState() {
    super.initState();
    unawaited(_load());
  }

  String _offlineText() => s.tr(
      'أنت غير متصل بالإنترنت. تحدي اليوم يحتاج اتصالًا للبدء والاستلام.',
      'You are offline. The daily challenge needs a connection to play and claim.');

  Future<void> _load() async {
    if (!_hasState && mounted) setState(() => _loading = true);
    if (s.offline) {
      if (!mounted) return;
      setState(() { _loading = false; _loadError = _offlineText(); });
      return;
    }
    // State and leaderboard fail independently: a dead leaderboard must
    // not blank a playable/claimable challenge, and vice versa.
    await Future.wait([_loadState(), _loadBoard()]);
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadState() async {
    try {
      final state = await s.api.get('daily-challenge');
      if (!mounted) return;
      setState(() { _state = state; _loadError = null; });
    } catch (_) {
      if (!mounted) return;
      // Keep any stale state on screen; the error rides as a banner
      // with retry instead of masquerading as "not available".
      setState(() => _loadError = s.tr(
          'تعذر تحميل تحدي اليوم. تحقق من الاتصال وحاول مجددًا.',
          'Could not load today\'s challenge. Check your connection and retry.'));
    }
  }

  Future<void> _loadBoard() async {
    if (mounted) setState(() { _boardLoading = true; _boardError = null; });
    try {
      final board =
          await s.api.get('daily-challenge/leaderboard?scope=$_scope');
      if (!mounted) return;
      setState(() { _board = board; _boardLoading = false; });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _boardLoading = false;
        _boardError = s.tr('تعذر تحميل الترتيب. حاول مجددًا.',
            'Could not load the ranking. Please retry.');
      });
    }
  }

  Future<void> _switchScope(String scope) async {
    if (_scope == scope || _boardLoading) return;
    setState(() => _scope = scope);
    await _loadBoard(); // board only — never blanks the challenge card
  }

  Future<void> _claim(String? dateUtc) async {
    final claimDate = dateUtc ?? '';
    if (_claimBusy || s.offline) return;
    final operationKey =
        _claimKeys.putIfAbsent(claimDate, () => const Uuid().v4());
    setState(() {
      _claimingDate = claimDate;
      _notice = null;
      _claimError = null;
    });
    try {
      final result = await s.api.postWithKey(
          'daily-challenge/claim',
          dateUtc == null ? <String, dynamic>{} : {'date_utc': dateUtc},
          operationKey);
      if (!mounted) return;
      // Confirmed by the server (fresh or duplicate): the key has done
      // its job and must not be reused for a different claim.
      _claimKeys.remove(claimDate);
      _failedClaimDates.remove(claimDate);
      if (result['state'] is Map) _state = obj(result['state']);
      final rewardLabel =
          dailyRewardLabel(obj(result['reward']), s.arabic);
      if (result['duplicate'] == true) {
        // Retry of an already-credited claim: say so plainly instead
        // of celebrating a second payout that never happened.
        setState(() => _notice = s.tr(
            'مكافأة هذا اليوم مستلمة بالفعل — لم تُضف مرة ثانية.',
            'This reward was already claimed — it was not credited twice.'));
      } else {
        unawaited(PqAudio.instance.playSfx(PqSfx.dailyComplete));
        setState(() => _notice = rewardLabel.isEmpty
            ? s.tr('مبروك! استلمت مكافأتك.', 'Congratulations! Reward claimed.')
            : s.tr('مبروك! استلمت $rewardLabel',
                'Congratulations! You claimed $rewardLabel'));
      }
      unawaited(s.refreshPlayer().catchError((_) {}));
      // Refresh in place (no full-screen loading, notice stays up);
      // failures here only add the retry banner, never undo the claim.
      unawaited(_loadState());
      unawaited(_loadBoard());
    } catch (_) {
      if (!mounted) return;
      // Key intentionally retained: the retry button replays the same
      // operation, so even if this request actually landed, the
      // server answers duplicate instead of paying twice.
      _failedClaimDates.add(claimDate);
      setState(() => _claimError = s.tr(
          'تعذر استلام المكافأة. إعادة المحاولة آمنة ولن تُضاعف المكافأة.',
          'Could not claim the reward. Retrying is safe and will not double-pay.'));
    } finally {
      if (mounted) setState(() => _claimingDate = null);
    }
  }

  String _levelTitle(Map<String, dynamic> level) {
    final title = localized(level['title'], s.arabic);
    return title.isNotEmpty ? title : '${level['display_code'] ?? ''}';
  }

  /// The difficulty option currently in effect. Once an attempt exists
  /// the choice is locked to the attempt's difficulty — switching
  /// mid-attempt would break the one-attempt rule.
  DailyDifficultyOption? _activeOption(DailyChallengeView view) {
    final options = view.difficulties;
    if (options.isEmpty) return null;
    if (!view.hasEntry && _selectedDifficultyKey != null) {
      for (final option in options) {
        if (option.key == _selectedDifficultyKey) return option;
      }
    }
    return view.defaultDifficultyOption;
  }

  String _playLevelId(DailyChallengeView view) {
    final option = _activeOption(view);
    if (option != null && option.levelId.isNotEmpty) return option.levelId;
    return '${view.level['id'] ?? ''}';
  }

  Widget _banner(String text, Color color, {VoidCallback? retry}) =>
      Semantics(
        liveRegion: true,
        child: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Column(children: [
            Text(text,
                textAlign: TextAlign.center,
                style: TextStyle(color: color, fontWeight: FontWeight.bold)),
            if (retry != null) ...[
              const SizedBox(height: 8),
              PQAction(
                  label: s.tr('إعادة المحاولة', 'Retry'),
                  icon: Icons.refresh_rounded,
                  outlined: true,
                  onPressed: retry),
            ],
          ]),
        ),
      );

  Widget _difficultyRow(DailyChallengeView view) {
    final options = view.difficulties;
    if (!view.hasDifficultyChoice) {
      final label = dailyDifficultyLabel(view.levelDifficulty, s.arabic);
      if (label.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Center(
          child: Chip(
            avatar: const Icon(Icons.signal_cellular_alt_rounded, size: 16),
            label: Text(s.tr('الصعوبة: $label', 'Difficulty: $label')),
          ),
        ),
      );
    }
    final active = _activeOption(view);
    final locked = view.hasEntry;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(children: [
        Text(
            locked
                ? s.tr('صعوبة محاولتك', 'Your attempt difficulty')
                : s.tr('اختر الصعوبة', 'Choose difficulty'),
            style: const TextStyle(
                color: PQColors.muted, fontSize: 12, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        Row(children: [
          for (final option in options) ...[
            Expanded(
              child: PQAction(
                label: option.pieceCount > 0
                    ? '${dailyDifficultyLabel(option.difficulty, s.arabic)} • ${option.pieceCount}'
                    : dailyDifficultyLabel(option.difficulty, s.arabic),
                outlined: option.key != active?.key,
                onPressed: locked || s.offline || !option.playable
                    ? null
                    : () =>
                        setState(() => _selectedDifficultyKey = option.key),
              ),
            ),
            if (option != options.last) const SizedBox(width: 8),
          ],
        ]),
        if (active != null &&
            dailyRewardLabel(active.reward, s.arabic).isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
                s.tr(
                    'مكافأة ${dailyDifficultyLabel(active.difficulty, true)}: ${dailyRewardLabel(active.reward, true)}',
                    '${dailyDifficultyLabel(active.difficulty, false)} reward: ${dailyRewardLabel(active.reward, false)}'),
                style: const TextStyle(color: PQColors.muted, fontSize: 12)),
          ),
      ]),
    );
  }

  Widget _calendarStrip(DailyChallengeView view) {
    final days = view.calendarDays;
    if (days.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PQSectionTitle(text: s.tr('تقويم السلسلة', 'Streak calendar')),
      Wrap(
        alignment: WrapAlignment.center,
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final day in days)
            Semantics(
              label: s.tr(
                  '${day.dateUtc}: ${switch (day.status) {
                    'claimed' => 'تم الاستلام',
                    'completed' => 'مكتمل',
                    'today' => 'اليوم',
                    'missed' => 'فات',
                    'upcoming' => 'قادم',
                    _ => 'غير معروف',
                  }}',
                  '${day.dateUtc}: ${day.status}'),
              child: Container(
                width: 40,
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: BoxDecoration(
                  color: day.done
                      ? PQColors.success.withValues(alpha: .18)
                      : PQColors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                      color: day.isToday
                          ? PQColors.gold
                          : PQColors.gold.withValues(alpha: .2),
                      width: day.isToday ? 2 : 1),
                ),
                child: Column(children: [
                  Icon(
                    day.done
                        ? Icons.check_circle_rounded
                        : day.status == 'missed'
                            ? Icons.cancel_rounded
                            : day.isToday
                                ? Icons.local_fire_department_rounded
                                : Icons.circle_outlined,
                    size: 16,
                    color: day.done
                        ? PQColors.success
                        : day.status == 'missed'
                            ? PQColors.danger
                            : PQColors.gold,
                  ),
                  Text(day.dateUtc.substring(8),
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(
                          fontSize: 11, fontWeight: FontWeight.bold)),
                ]),
              ),
            ),
        ],
      ),
    ]);
  }

  Widget _missionHooks(DailyChallengeView view) {
    final hooks = view.missionHooks;
    if (hooks.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PQSectionTitle(text: s.tr('مهام مرتبطة باليوم', 'Today\'s missions')),
      for (final hook in hooks)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: PQCard(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    Icon(
                        hook.completed
                            ? Icons.check_circle_rounded
                            : Icons.flag_rounded,
                        color:
                            hook.completed ? PQColors.success : PQColors.gold,
                        size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Text(localized(hook.title, s.arabic),
                            maxLines: 2, overflow: TextOverflow.ellipsis,
                            style:
                                const TextStyle(fontWeight: FontWeight.bold))),
                    if (hook.target > 0)
                      Text('${hook.progress}/${hook.target}',
                          textDirection: TextDirection.ltr,
                          style: const TextStyle(color: PQColors.muted)),
                  ]),
                  if (hook.target > 0) ...[
                    const SizedBox(height: 6),
                    LinearProgressIndicator(
                        value: hook.fraction,
                        color: PQColors.gold,
                        backgroundColor:
                            PQColors.gold.withValues(alpha: .15)),
                  ],
                  if (hook.claimable)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                          s.tr('جاهزة للاستلام من صفحة المهام',
                              'Ready to claim on the missions screen'),
                          style: const TextStyle(
                              color: PQColors.success, fontSize: 12)),
                    )
                  else if (dailyRewardLabel(hook.reward, s.arabic)
                      .isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(dailyRewardLabel(hook.reward, s.arabic),
                          style: const TextStyle(
                              color: PQColors.muted, fontSize: 12)),
                    ),
                ]),
          ),
        ),
    ]);
  }

  Widget _claimButton({
    required String? dateUtc,
    required String label,
    bool outlined = false,
  }) {
    final claimDate = dateUtc ?? '';
    final failed = _failedClaimDates.contains(claimDate);
    return PQAction(
      label: failed
          ? s.tr('إعادة محاولة الاستلام', 'Retry claim')
          : label,
      icon: Icons.redeem_rounded,
      outlined: outlined,
      loading: _claimingDate == claimDate,
      // All claim buttons lock while one is in flight: two dates (or a
      // double-tap) must never race two economic mutations.
      onPressed: _claimBusy || s.offline ? null : () => _claim(dateUtc),
    );
  }

  Widget _boardRow(Map<String, dynamic> row) {
    final mine = number(row['player_id']) == number(s.player['id']);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 3),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: mine ? PQColors.gold.withValues(alpha: .16) : PQColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color: mine ? PQColors.gold : PQColors.gold.withValues(alpha: .2)),
      ),
      child: Row(children: [
        SizedBox(width: 34, child: Text('${number(row['rank'])}',
            textAlign: TextAlign.center,
            style: const TextStyle(color: PQColors.gold, fontWeight: FontWeight.w900))),
        Expanded(child: Text('${row['name'] ?? ''}',
            maxLines: 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(fontWeight: mine ? FontWeight.w900 : FontWeight.w600))),
        Text('${'★' * number(row['rating']).clamp(0, 3)} ',
            style: const TextStyle(color: PQColors.gold)),
        Text(formatDailyElapsed(number(row['elapsed_ms'])),
            textDirection: TextDirection.ltr,
            style: const TextStyle(color: PQColors.muted)),
        const SizedBox(width: 10),
        Text('${number(row['score'])}',
            textDirection: TextDirection.ltr,
            style: const TextStyle(fontWeight: FontWeight.w900)),
      ]),
    );
  }

  @override Widget build(BuildContext context) {
    final view = _view;
    final level = view.level;
    final entry = view.entry;
    final playLevelId = _playLevelId(view);
    final canPlay = !s.offline && playLevelId.isNotEmpty;
    return Directionality(
      textDirection: s.arabic ? TextDirection.rtl : TextDirection.ltr,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(s.tr('تحدي اليوم', 'Daily Challenge'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: PQColors.gold,
                  fontWeight: FontWeight.bold, fontSize: 24)),
          const SizedBox(height: 4),
          Text(s.tr('لغز واحد لكل اللاعبين اليوم — محاولة واحدة مؤقّتة، وترتيب يومي.',
                  'One puzzle for every player today — a single timed attempt and a daily ranking.'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: PQColors.muted, fontSize: 12)),
          if (view.nextResetAt != null)
            Text(
                s.tr(
                    'يتجدد ${view.nextResetAt!.hour.toString().padLeft(2, '0')}:${view.nextResetAt!.minute.toString().padLeft(2, '0')} UTC',
                    'Resets ${view.nextResetAt!.hour.toString().padLeft(2, '0')}:${view.nextResetAt!.minute.toString().padLeft(2, '0')} UTC'),
                textAlign: TextAlign.center,
                textDirection: TextDirection.ltr,
                style: const TextStyle(color: PQColors.muted, fontSize: 11)),
          const SizedBox(height: 12),
          if (_loading && !_hasState)
            const Center(child: Padding(padding: EdgeInsets.all(32),
                child: CircularProgressIndicator(color: PQColors.gold)))
          else if (_loadError != null && !_hasState)
            // A failed/offline load is an error with retry — never the
            // "not available" empty state.
            PQEmpty(text: _loadError!, retry: () => unawaited(_load()))
          else if (!view.enabled)
            PQEmpty(text: s.tr('تحدي اليوم غير متاح حاليًا.',
                'The daily challenge is not available right now.'),
                retry: () => unawaited(_load()))
          else if (!view.available) ...[
            PQEmpty(text: s.tr('لا يوجد لغز منشور متاح لتحدي اليوم بعد.',
                'No published puzzle is available for today\'s challenge yet.'),
                retry: () => unawaited(_load())),
            // No puzzle today must not strand an unclaimed reward from
            // an earlier completed day.
            for (final date in view.pendingClaimDates)
              Padding(padding: const EdgeInsets.only(top: 8),
                child: _claimButton(
                  dateUtc: date,
                  outlined: true,
                  label: s.tr('استلم مكافأة $date', 'Claim reward for $date'),
                )),
            if (_notice != null) _banner(_notice!, PQColors.success),
            if (_claimError != null) _banner(_claimError!, PQColors.danger),
          ]
          else ...[
            if (s.offline)
              _banner(_offlineText(), PQColors.danger,
                  retry: () => unawaited(_load()))
            else if (_loadError != null)
              _banner(_loadError!, PQColors.danger,
                  retry: () => unawaited(_load())),
            if (view.guideTipDue && canPlay)
              GuideTipTrigger(session: s, context: GuideContext.dailyChallenge,
                  when: true,
                  onAction: () => widget.onPlay(playLevelId)),
            PQCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const Icon(Icons.emoji_events_rounded, color: PQColors.gold, size: 28),
                const SizedBox(width: 10),
                Expanded(child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_levelTitle(level),
                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
                  Text(s.tr(
                      'المرحلة ${level['display_code']} • ${number(level['piece_count'])} قطعة • ${formatDailyElapsed(number(level['time_limit_seconds']) * 1000)}',
                      'Level ${level['display_code']} • ${number(level['piece_count'])} pieces • ${formatDailyElapsed(number(level['time_limit_seconds']) * 1000)}'),
                      style: const TextStyle(color: PQColors.muted, fontSize: 12)),
                ])),
              ]),
              _difficultyRow(view),
              const SizedBox(height: 10),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Icon(Icons.local_fire_department_rounded,
                    color: PQColors.gold, size: 20),
                const SizedBox(width: 6),
                Flexible(child: Text(
                    view.completed
                        ? s.tr('سلسلة ${view.streakDays} يوم متتالٍ',
                            '${view.streakDays}-day streak')
                        : s.tr('سلسلة ${view.streakDays} يوم — إكمال اليوم يجعله اليوم ${view.nextStreakDay}',
                            '${view.streakDays}-day streak — finishing today makes day ${view.nextStreakDay}'),
                    style: const TextStyle(fontWeight: FontWeight.bold))),
              ]),
              if (view.wheelStreakDays > 0)
                Text(s.tr('سلسلة عجلة الحظ: ${view.wheelStreakDays} يوم',
                        'Wheel streak: ${view.wheelStreakDays} days'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: PQColors.muted, fontSize: 12)),
              const SizedBox(height: 12),
              if (view.notStarted)
                PQAction(
                  label: s.tr('ابدأ تحدي اليوم', 'Start today\'s challenge'),
                  icon: Icons.play_arrow_rounded,
                  onPressed: canPlay ? () => widget.onPlay(playLevelId) : null,
                )
              else if (view.resumable)
                PQAction(
                  label: s.tr('أكمل محاولتك', 'Resume your attempt'),
                  icon: Icons.play_arrow_rounded,
                  onPressed: canPlay ? () => widget.onPlay(playLevelId) : null,
                )
              else if (view.completed) ...[
                Text(s.tr(
                    'أكملت تحدي اليوم: ${number(entry['score'])} نقطة في ${formatDailyElapsed(number(entry['elapsed_ms']))} ${'★' * number(entry['rating']).clamp(0, 3)}',
                    'You finished today\'s challenge: ${number(entry['score'])} points in ${formatDailyElapsed(number(entry['elapsed_ms']))} ${'★' * number(entry['rating']).clamp(0, 3)}'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: PQColors.success,
                        fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                if (view.claimable)
                  _claimButton(
                    dateUtc: null,
                    label: dailyRewardLabel(obj(entry['reward']), s.arabic)
                            .isEmpty
                        ? s.tr('استلم مكافأتك', 'Claim your reward')
                        : s.tr(
                            'استلم مكافأتك: ${dailyRewardLabel(obj(entry['reward']), true)}',
                            'Claim your reward: ${dailyRewardLabel(obj(entry['reward']), false)}'),
                  )
                else if (view.claimed)
                  Text(s.tr('استلمت مكافأة اليوم. عد غدًا لتحدٍّ جديد!',
                          'Today\'s reward claimed. Come back tomorrow!'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: PQColors.muted))
                else
                  // Completed but neither claimable nor claimed: do not
                  // claim it was paid — offer a state refresh instead.
                  Column(children: [
                    Text(s.tr('جارٍ تأكيد حالة المكافأة من السيرفر…',
                            'Confirming your reward status with the server…'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: PQColors.muted)),
                    const SizedBox(height: 8),
                    PQAction(
                        label: s.tr('تحديث الحالة', 'Refresh status'),
                        icon: Icons.refresh_rounded,
                        outlined: true,
                        onPressed: s.offline
                            ? null
                            : () => unawaited(_loadState())),
                  ]),
              ] else if (view.timedOut)
                Text(s.tr('انتهى وقت محاولة اليوم. عد غدًا لتحدٍّ جديد!',
                        'Today\'s attempt timed out. Come back tomorrow!'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: PQColors.danger,
                        fontWeight: FontWeight.bold))
              else if (view.unknownEntryState)
                Column(children: [
                  Text(s.tr('حالة محاولتك غير معروفة لهذا الإصدار. حدّث الحالة.',
                          'Your attempt status is unknown to this version. Refresh it.'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: PQColors.muted)),
                  const SizedBox(height: 8),
                  PQAction(
                      label: s.tr('تحديث الحالة', 'Refresh status'),
                      icon: Icons.refresh_rounded,
                      outlined: true,
                      onPressed: s.offline
                          ? null
                          : () => unawaited(_loadState())),
                ]),
              if (s.offline &&
                  (view.notStarted || view.resumable || view.claimable))
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_offlineText(),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: PQColors.danger, fontSize: 12)),
                ),
            ])),
            // Unclaimed rewards from earlier days (e.g. finished after
            // midnight UTC) stay claimable; the server decides amounts.
            for (final date in view.pendingClaimDates)
              Padding(padding: const EdgeInsets.only(top: 8),
                child: _claimButton(
                  dateUtc: date,
                  outlined: true,
                  label: s.tr('استلم مكافأة $date', 'Claim reward for $date'),
                )),
            if (_notice != null)
              _banner(_notice!, PQColors.success),
            if (_claimError != null)
              _banner(_claimError!, PQColors.danger),
            _calendarStrip(view),
            _missionHooks(view),
            if (view.rewardTiers.isNotEmpty) ...[
              PQSectionTitle(text: s.tr('مكافآت النجوم', 'Star rewards')),
              for (final tier in view.rewardTiers)
                Padding(padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(children: [
                    Text('${'★' * number(tier['rating']).clamp(0, 3)}',
                        style: const TextStyle(color: PQColors.gold)),
                    const SizedBox(width: 10),
                    Expanded(child: Text(dailyRewardLabel(tier, s.arabic))),
                  ])),
              Text(
                  view.streakBonusCoinsPerDay > 0
                      ? s.tr(
                          'وتزيد المكافأة ${view.streakBonusCoinsPerDay} عملة عن كل يوم متتالٍ بعد الأول، حتى ${view.streakBonusCapCoins} عملة.',
                          'Plus ${view.streakBonusCoinsPerDay} coins per consecutive day after the first, up to ${view.streakBonusCapCoins} coins.')
                      : s.tr('وتزيد المكافأة مع استمرار سلسلة الأيام المتتالية.',
                          'Rewards grow with your consecutive-day streak.'),
                  style: const TextStyle(color: PQColors.muted, fontSize: 12)),
            ],
            PQSectionTitle(text: s.tr('ترتيب اليوم', 'Today\'s ranking')),
            Row(children: [
              Expanded(child: PQAction(
                label: s.tr('العالمي', 'Global'),
                outlined: _scope != 'global',
                onPressed: () => _switchScope('global'),
              )),
              const SizedBox(width: 10),
              Expanded(child: PQAction(
                label: s.tr('الأصدقاء', 'Friends'),
                outlined: _scope != 'friends',
                onPressed: () => _switchScope('friends'),
              )),
            ]),
            const SizedBox(height: 8),
            if (_boardLoading)
              const Center(child: Padding(padding: EdgeInsets.all(16),
                  child: CircularProgressIndicator(color: PQColors.gold)))
            else if (_boardError != null)
              _banner(_boardError!, PQColors.danger,
                  retry: () => unawaited(_loadBoard()))
            else if (arr(_board['rows']).isEmpty)
              Text(s.tr('لا أحد أكمل تحدي اليوم بعد — كن الأول!',
                      'Nobody has finished today\'s challenge yet — be first!'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: PQColors.muted))
            else
              for (final row in arr(_board['rows']).map(obj)) _boardRow(row),
          ],
        ]),
      ),
    );
  }
}
