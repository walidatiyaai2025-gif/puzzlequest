import 'dart:async';
import 'package:flutter/material.dart';
import '../core/audio_service.dart';
import '../core/daily_challenge_policy.dart';
import '../core/guide_policy.dart';
import '../core/models.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../widgets/guide_overlay.dart';
import '../widgets/pq_widgets.dart';
import '../features/haptics/haptics.dart' as mega_haptics;

/// Daily challenge (Arabic-first, RTL).
///
/// One server-selected published puzzle per UTC day, identical for every
/// player, played as a single timed attempt. This screen only renders
/// server state (`GET daily-challenge`), asks the server to start/resume
/// (`POST daily-challenge/start`, inside gameplay), claims the
/// server-computed reward (`POST daily-challenge/claim`) and shows the
/// server leaderboard. It never picks a level, a score or a prize.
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
  bool _loading = true, _busy = false;
  String? _error, _notice;

  DailyChallengeView get _view => DailyChallengeView(_state);

  @override void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final state = await s.api.get('daily-challenge');
      final board = await s.api.get('daily-challenge/leaderboard?scope=$_scope');
      if (!mounted) return;
      setState(() { _state = state; _board = board; _loading = false; });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = s.tr('تعذر تحميل تحدي اليوم. تحقق من الاتصال وحاول مجددًا.',
            'Could not load today\'s challenge. Check your connection and retry.');
      });
    }
  }

  Future<void> _claim(String? dateUtc) async {
    if (_busy || s.offline) return;
    setState(() { _busy = true; _notice = null; _error = null; });
    try {
      final result = await s.api.post('daily-challenge/claim',
          dateUtc == null ? <String, dynamic>{} : {'date_utc': dateUtc});
      if (!mounted) return;
      if (result['state'] is Map) _state = obj(result['state']);
      final reward = obj(result['reward']);
      unawaited(PqAudio.instance.playSfx(PqSfx.dailyComplete));
      unawaited(mega_haptics.HapticsService.instance.dailyChallengeComplete());
      setState(() => _notice = s.tr(
          'مبروك! استلمت ${dailyRewardLabel(reward, true)}',
          'Congratulations! You claimed ${dailyRewardLabel(reward, false)}'));
      unawaited(s.refreshPlayer().catchError((_) {}));
      await _load();
    } catch (_) {
      if (mounted) {
        setState(() => _error = s.tr('تعذر استلام المكافأة. حاول مجددًا.',
            'Could not claim the reward. Please retry.'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _levelTitle(Map<String, dynamic> level) {
    final title = localized(level['title'], s.arabic);
    return title.isNotEmpty ? title : '${level['display_code'] ?? ''}';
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
          const SizedBox(height: 12),
          if (_loading)
            const Center(child: Padding(padding: EdgeInsets.all(32),
                child: CircularProgressIndicator(color: PQColors.gold)))
          else if (!view.enabled)
            PQEmpty(text: s.tr('تحدي اليوم غير متاح حاليًا.',
                'The daily challenge is not available right now.'), retry: _load)
          else if (!view.available)
            PQEmpty(text: s.tr('لا يوجد لغز منشور متاح لتحدي اليوم بعد.',
                'No published puzzle is available for today\'s challenge yet.'),
                retry: _load)
          else ...[
            if (view.guideTipDue)
              GuideTipTrigger(session: s, context: GuideContext.dailyChallenge,
                  when: true,
                  onAction: () => widget.onPlay('${level['id']}')),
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
                  onPressed: s.offline ? null : () => widget.onPlay('${level['id']}'),
                )
              else if (view.resumable)
                PQAction(
                  label: s.tr('أكمل محاولتك', 'Resume your attempt'),
                  icon: Icons.play_arrow_rounded,
                  onPressed: s.offline ? null : () => widget.onPlay('${level['id']}'),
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
                  PQAction(
                    label: s.tr(
                        'استلم مكافأتك: ${dailyRewardLabel(obj(entry['reward']), true)}',
                        'Claim your reward: ${dailyRewardLabel(obj(entry['reward']), false)}'),
                    icon: Icons.redeem_rounded,
                    loading: _busy,
                    onPressed: _busy || s.offline ? null : () => _claim(null),
                  )
                else
                  Text(s.tr('استلمت مكافأة اليوم. عد غدًا لتحدٍّ جديد!',
                          'Today\'s reward claimed. Come back tomorrow!'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: PQColors.muted)),
              ] else if (view.timedOut)
                Text(s.tr('انتهى وقت محاولة اليوم. عد غدًا لتحدٍّ جديد!',
                        'Today\'s attempt timed out. Come back tomorrow!'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: PQColors.danger,
                        fontWeight: FontWeight.bold)),
            ])),
            // Unclaimed rewards from earlier days (e.g. finished after
            // midnight UTC) stay claimable; the server decides amounts.
            for (final date in view.pendingClaimDates)
              if (date != view.dateUtc)
                Padding(padding: const EdgeInsets.only(top: 8),
                  child: PQAction(
                    label: s.tr('استلم مكافأة $date', 'Claim reward for $date'),
                    icon: Icons.redeem_rounded, outlined: true, loading: _busy,
                    onPressed: _busy || s.offline ? null : () => _claim(date),
                  )),
            if (_notice != null) ...[
              const SizedBox(height: 12),
              Text(_notice!, textAlign: TextAlign.center,
                  style: const TextStyle(color: PQColors.success,
                      fontWeight: FontWeight.bold, fontSize: 16)),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center,
                  style: const TextStyle(color: PQColors.danger)),
            ],
            PQSectionTitle(text: s.tr('مكافآت النجوم', 'Star rewards')),
            for (final tier in view.rewardTiers)
              Padding(padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(children: [
                  Text('${'★' * number(tier['rating']).clamp(0, 3)}',
                      style: const TextStyle(color: PQColors.gold)),
                  const SizedBox(width: 10),
                  Text(dailyRewardLabel(tier, s.arabic)),
                ])),
            Text(s.tr('وتزيد المكافأة مع استمرار سلسلة الأيام المتتالية.',
                    'Rewards grow with your consecutive-day streak.'),
                style: const TextStyle(color: PQColors.muted, fontSize: 12)),
            PQSectionTitle(text: s.tr('ترتيب اليوم', 'Today\'s ranking')),
            Row(children: [
              Expanded(child: PQAction(
                label: s.tr('العالمي', 'Global'),
                outlined: _scope != 'global',
                onPressed: () { _scope = 'global'; return _load(); },
              )),
              const SizedBox(width: 10),
              Expanded(child: PQAction(
                label: s.tr('الأصدقاء', 'Friends'),
                outlined: _scope != 'friends',
                onPressed: () { _scope = 'friends'; return _load(); },
              )),
            ]),
            const SizedBox(height: 8),
            if (arr(_board['rows']).isEmpty)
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
