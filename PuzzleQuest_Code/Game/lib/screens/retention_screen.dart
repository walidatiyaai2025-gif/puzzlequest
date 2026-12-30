import 'dart:async';
import 'package:flutter/material.dart';
import '../core/models.dart';
import '../core/retention_policy.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../widgets/pq_widgets.dart';

/// Retention loops (Arabic-first, RTL): streak freeze/repair, comeback
/// reward, weekly league, season-pass free track and limited-time
/// events. Renders server state only (`GET retention`); every button
/// names a server-defined claim (`POST retention/...`) and the server
/// decides eligibility and amounts. Opening the screen records today's
/// check-in so the streak reflects the visit.
class RetentionScreen extends StatefulWidget {
  const RetentionScreen({super.key, required this.session});
  final PuzzleSession session;
  @override
  State<RetentionScreen> createState() => _RetentionScreenState();
}

class _RetentionScreenState extends State<RetentionScreen> {
  PuzzleSession get s => widget.session;
  Map<String, dynamic> _state = {};
  bool _loading = true, _busy = false;
  String? _error, _notice;

  RetentionView get _view => RetentionView(_state);

  @override
  void initState() {
    super.initState();
    unawaited(_load(checkin: true));
  }

  Future<void> _load({bool checkin = false}) async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      if (checkin && !s.offline) {
        try { await s.api.post('retention/checkin'); } catch (_) {}
      }
      final state = await s.api.get('retention');
      if (!mounted) return;
      setState(() { _state = state; _loading = false; });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = s.tr('تعذر تحميل المكافآت. تحقق من الاتصال وحاول مجددًا.',
            'Could not load rewards. Check your connection and retry.');
      });
    }
  }

  Future<void> _act(String path, [Map<String, dynamic> body = const {}]) async {
    if (_busy || s.offline) return;
    setState(() { _busy = true; _notice = null; _error = null; });
    try {
      final result = await s.api.post(path, body);
      if (!mounted) return;
      final reward = obj(result['reward']);
      if (reward.isNotEmpty) {
        setState(() => _notice = s.tr(
            'مبروك! استلمت ${retentionRewardLabel(reward, true)}',
            'Congratulations! You claimed ${retentionRewardLabel(reward, false)}'));
      }
      unawaited(s.refreshPlayer().catchError((_) {}));
      await _load();
    } catch (_) {
      if (mounted) {
        setState(() => _error = s.tr('تعذر تنفيذ الطلب. حاول مجددًا.',
            'Could not complete the request. Please retry.'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _section(String title, IconData icon, List<Widget> children) =>
      PQCard(child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Icon(icon, color: PQColors.gold, size: 24),
            const SizedBox(width: 8),
            Expanded(child: Text(title,
                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
          ]),
          const SizedBox(height: 8),
          ...children,
        ],
      ));

  Widget _muted(String text) => Text(text,
      style: const TextStyle(color: PQColors.muted, fontSize: 12));

  @override
  Widget build(BuildContext context) {
    final v = _view;
    return Directionality(
      textDirection: s.arabic ? TextDirection.rtl : TextDirection.ltr,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(s.tr('مكافآت الاستمرارية', 'Retention Rewards'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: PQColors.gold,
                  fontWeight: FontWeight.bold, fontSize: 24)),
          const SizedBox(height: 12),
          if (_loading)
            const Center(child: Padding(padding: EdgeInsets.all(32),
                child: CircularProgressIndicator(color: PQColors.gold)))
          else if (_error != null && _state.isEmpty)
            PQEmpty(text: _error!, retry: () => _load())
          else ...[
            if (_notice != null) ...[
              Text(_notice!, textAlign: TextAlign.center,
                  style: const TextStyle(color: PQColors.gold,
                      fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
            ],
            if (_error != null) ...[
              Text(_error!, textAlign: TextAlign.center,
                  style: const TextStyle(color: PQColors.muted)),
              const SizedBox(height: 8),
            ],
            _section(s.tr('سلسلة الأيام', 'Day Streak'),
                Icons.local_fire_department_rounded, [
              Text(s.tr(
                  'سلسلتك ${v.streakDays} يوم متتالٍ${v.activeToday ? ' — أحسنت، سجّلت اليوم!' : ''}',
                  'Your streak is ${v.streakDays} days${v.activeToday ? ' — today is recorded!' : ''}'),
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              _muted(s.tr(
                  'تجميدات السلسلة: ${v.freezes}/${v.freezeCap} — تُستهلك تلقائيًا لحماية سلسلتك عند غياب يوم.',
                  'Streak freezes: ${v.freezes}/${v.freezeCap} — used automatically to protect your streak.')),
              const SizedBox(height: 8),
              if (v.repair != null) ...[
                Text(s.tr(
                    'انقطعت سلسلة ${number(v.repair!['broken_streak_days'])} يوم. أصلحها مقابل ${number(v.repair!['cost_coins'])} عملة.',
                    'Your ${number(v.repair!['broken_streak_days'])}-day streak broke. Repair it for ${number(v.repair!['cost_coins'])} coins.')),
                const SizedBox(height: 8),
                PQAction(
                  label: s.tr('إصلاح السلسلة', 'Repair streak'),
                  icon: Icons.build_rounded,
                  onPressed: (_busy || s.offline)
                      ? null : () => _act('retention/streak/repair'),
                ),
                const SizedBox(height: 8),
              ],
              if (v.canBuyFreeze)
                PQAction(
                  label: s.tr('شراء تجميد (${v.freezeCostCoins} عملة)',
                      'Buy a freeze (${v.freezeCostCoins} coins)'),
                  icon: Icons.ac_unit_rounded,
                  onPressed: (_busy || s.offline)
                      ? null : () => _act('retention/streak/freeze/buy'),
                ),
            ]),
            const SizedBox(height: 12),
            if (v.comebackPending) ...[
              _section(s.tr('أهلًا بعودتك!', 'Welcome back!'),
                  Icons.card_giftcard_rounded, [
                Text(s.tr(
                    'اشتقنا إليك! مكافأة عودتك بعد ${v.comebackTierDays} أيام: ${retentionRewardLabel(v.comebackReward, true)}',
                    'We missed you! Your ${v.comebackTierDays}-day comeback reward: ${retentionRewardLabel(v.comebackReward, false)}')),
                const SizedBox(height: 8),
                PQAction(
                  label: s.tr('استلام مكافأة العودة', 'Claim comeback reward'),
                  icon: Icons.redeem_rounded,
                  onPressed: (_busy || s.offline)
                      ? null : () => _act('retention/comeback/claim'),
                ),
              ]),
              const SizedBox(height: 12),
            ],
            if (v.leagueEnabled) ...[
              _section(
                  s.tr('الدوري الأسبوعي — القسم ${v.divisionName(true)}',
                      'Weekly League — ${v.divisionName(false)} division'),
                  Icons.emoji_events_rounded, [
                _muted(s.tr(
                    'أفضل ${v.promoteTop} يصعدون للقسم الأعلى، وآخر ${v.relegateBottom} يهبطون. النقاط من إكمال الألغاز هذا الأسبوع.',
                    'Top ${v.promoteTop} are promoted, bottom ${v.relegateBottom} relegated. Points come from puzzles completed this week.')),
                const SizedBox(height: 8),
                for (final raw in v.leagueRows) _leagueRow(obj(raw), v),
              ]),
              const SizedBox(height: 12),
            ],
            _section(
                s.tr('بطاقة الموسم — ${v.seasonName(true)}',
                    'Season Pass — ${v.seasonName(false)}'),
                Icons.confirmation_number_rounded, [
              Text(s.tr(
                  'مستواك ${v.seasonLevel} • نقاط الخبرة ${v.seasonXp}${v.xpToNextLevel != null ? ' • باقي ${v.xpToNextLevel} للمستوى التالي' : ''}',
                  'Level ${v.seasonLevel} • ${v.seasonXp} XP${v.xpToNextLevel != null ? ' • ${v.xpToNextLevel} XP to next level' : ''}'),
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              for (final raw in v.seasonLevels) _seasonRow(obj(raw)),
            ]),
            const SizedBox(height: 12),
            _section(s.tr('فعاليات محدودة الوقت', 'Limited-Time Events'),
                Icons.celebration_rounded, [
              if (v.doubleCoinsActive)
                Text(s.tr(
                    'عطلة العملات المضاعفة نشطة الآن: ×${v.coinMultiplier} على مكافآت الإكمال!',
                    'Double-coins weekend is live: ×${v.coinMultiplier} on completion rewards!'),
                    style: const TextStyle(fontWeight: FontWeight.bold,
                        color: PQColors.gold))
              else
                _muted(s.tr('عملات مضاعفة كل جمعة وسبت.',
                    'Double coins every Friday and Saturday.')),
              const SizedBox(height: 8),
              if (v.rushEnabled) ...[
                Text(s.tr(
                    'سباق الألغاز: أكمل أكبر عدد من الألغاز خلال ${v.rushDurationMinutes} دقيقة (${v.rushRunsToday}/${v.rushMaxRuns} محاولات اليوم).',
                    'Puzzle Rush: complete as many puzzles as you can in ${v.rushDurationMinutes} minutes (${v.rushRunsToday}/${v.rushMaxRuns} runs today).')),
                const SizedBox(height: 8),
                if (v.activeRun != null) ...[
                  Text(s.tr(
                      'محاولة جارية — أكملت ${number(v.activeRun!['completions'])} لغزًا حتى الآن.',
                      'Run in progress — ${number(v.activeRun!['completions'])} puzzles completed so far.')),
                  const SizedBox(height: 8),
                  PQAction(
                    label: s.tr('إنهاء واستلام المكافأة', 'Finish & claim'),
                    icon: Icons.flag_rounded,
                    onPressed: (_busy || s.offline)
                        ? null
                        : () => _act('retention/events/rush/claim',
                            {'run_id': '${v.activeRun!['id']}'}),
                  ),
                ] else if (v.canStartRush)
                  PQAction(
                    label: s.tr('ابدأ سباق الألغاز', 'Start Puzzle Rush'),
                    icon: Icons.timer_rounded,
                    onPressed: (_busy || s.offline)
                        ? null : () => _act('retention/events/rush/start'),
                  ),
              ],
            ]),
          ],
        ]),
      ),
    );
  }

  Widget _leagueRow(Map<String, dynamic> row, RetentionView v) {
    final mine = row['me'] == true;
    final zone = v.leagueZone(number(row['rank']), v.leagueRows.length);
    final zoneColor = zone == 'promotion'
        ? PQColors.gold
        : zone == 'relegation' ? Colors.redAccent : PQColors.muted;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 3),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: mine ? PQColors.gold.withValues(alpha: .16) : PQColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: zoneColor.withValues(alpha: .6)),
      ),
      child: Row(children: [
        SizedBox(width: 34, child: Text('${number(row['rank'])}',
            textAlign: TextAlign.center,
            style: TextStyle(color: zoneColor, fontWeight: FontWeight.w900))),
        Expanded(child: Text('${row['name'] ?? ''}',
            maxLines: 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(fontWeight: mine ? FontWeight.w900 : FontWeight.w600))),
        Text('${number(row['points'])}',
            textDirection: TextDirection.ltr,
            style: const TextStyle(fontWeight: FontWeight.w900)),
      ]),
    );
  }

  Widget _seasonRow(Map<String, dynamic> level) {
    final unlocked = level['unlocked'] == true;
    final claimed = level['claimed'] == true;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 3),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: PQColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color: unlocked ? PQColors.gold : PQColors.gold.withValues(alpha: .2)),
      ),
      child: Row(children: [
        Icon(claimed ? Icons.check_circle_rounded
            : unlocked ? Icons.lock_open_rounded : Icons.lock_rounded,
            color: unlocked ? PQColors.gold : PQColors.muted, size: 20),
        const SizedBox(width: 8),
        Expanded(child: Text(
            s.tr('المستوى ${number(level['level'])} — ${retentionRewardLabel(obj(level['reward']), true)}',
                'Level ${number(level['level'])} — ${retentionRewardLabel(obj(level['reward']), false)}'),
            style: TextStyle(
                fontWeight: unlocked ? FontWeight.w900 : FontWeight.w600,
                color: unlocked ? null : PQColors.muted))),
        if (unlocked && !claimed)
          TextButton(
            onPressed: (_busy || s.offline)
                ? null
                : () => _act('retention/season/claim',
                    {'level': number(level['level'])}),
            child: Text(s.tr('استلام', 'Claim')),
          )
        else
          _muted(claimed
              ? s.tr('تم الاستلام', 'Claimed')
              : s.tr('${number(level['xp_required'])} خبرة',
                  '${number(level['xp_required'])} XP')),
      ]),
    );
  }
}
