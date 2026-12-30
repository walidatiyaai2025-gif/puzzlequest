import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../core/models.dart';
import '../core/session.dart';
import '../core/social_policy.dart';
import '../core/theme.dart';

/// Wave-4 social panel inside Friends Arena: weekly friends leaderboard,
/// daily friend gifts, club lite with weekly goal, share result card.
///
/// Display only — the server (`social/leaderboard|gifts|club|share-card`)
/// owns every score, amount, cap and claim. Arabic-first; the app shell
/// already sets RTL direction, numbers stay LTR where they are clocks.
class SocialWave4Panel extends StatefulWidget {
  const SocialWave4Panel({super.key, required this.session});
  final PuzzleSession session;
  @override
  State<SocialWave4Panel> createState() => _SocialWave4PanelState();
}

class _SocialWave4PanelState extends State<SocialWave4Panel> {
  SocialView _view = const SocialView();
  bool _loading = true, _acting = false;
  String? _error;
  final _clubName = TextEditingController();
  final _clubCode = TextEditingController();
  PuzzleSession get s => widget.session;

  @override
  void initState() {
    super.initState();
    unawaited(_reload());
  }

  @override
  void dispose() {
    _clubName.dispose();
    _clubCode.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    if (!mounted) return;
    try {
      final r = await Future.wait([
        s.api.get('social/leaderboard'),
        s.api.get('social/gifts'),
        s.api.get('social/club'),
      ]);
      if (mounted) {
        setState(() {
          _view = SocialView(board: r[0], gifts: r[1], clubState: r[2]);
          _loading = false;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = '$e'; });
    }
  }

  Future<void> _act(Future<Map<String, dynamic>> Function() call,
      {String? doneAr, String? doneEn}) async {
    if (_acting || s.offline) return;
    setState(() => _acting = true);
    try {
      await call();
      await _reload();
      if (mounted && doneAr != null) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(s.tr(doneAr, doneEn ?? doneAr))));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('${s.tr('تعذر تنفيذ الطلب', 'Action failed')}: $e')));
      }
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  Widget _panel(String title, Widget child) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            gradient: const LinearGradient(
                colors: [Color(0xFF4B236F), Color(0xFF24144C)]),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: PQColors.gold.withValues(alpha: .6))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title,
              style: const TextStyle(
                  color: PQColors.gold,
                  fontSize: 18,
                  fontWeight: FontWeight.w900)),
          const SizedBox(height: 10),
          child,
        ]),
      );

  Future<void> _gift(Map<String, dynamic> friend) async {
    final id = number(friend['player_id']);
    final kind = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(
                s.tr('🎁 هدية اليوم إلى ${friend['name']}',
                    '🎁 Today\'s gift to ${friend['name']}'),
                style: Theme.of(sheet).textTheme.titleMedium),
            const SizedBox(height: 12),
            Wrap(spacing: 8, children: [
              FilledButton.icon(
                  onPressed: () => Navigator.pop(sheet, 'coins'),
                  icon: const Icon(Icons.monetization_on),
                  label: Text(s.tr('${_view.giftCoins} عملة',
                      '${_view.giftCoins} coins'))),
              FilledButton.icon(
                  onPressed: () => Navigator.pop(sheet, 'hints'),
                  icon: const Icon(Icons.lightbulb),
                  label: Text(s.tr('${_view.giftHints} تلميح',
                      '${_view.giftHints} hint'))),
            ]),
          ]),
        ),
      ),
    );
    if (kind == null || !mounted) return;
    await _act(() => s.api.post('social/friends/$id/gift', {'kind': kind}),
        doneAr: 'تم إرسال الهدية 🎁', doneEn: 'Gift sent 🎁');
  }

  Widget _boardRow(Map<String, dynamic> row) {
    final id = number(row['player_id']);
    final isMe = row['is_me'] == true;
    return Card(
      color: isMe ? const Color(0xFF3A1E63) : const Color(0xFF23123F),
      margin: const EdgeInsets.symmetric(vertical: 3),
      child: ListTile(
        leading: Text(rankLabel(number(row['rank'])),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
        title: Text('${row['name'] ?? ''}${isMe ? s.tr(' (أنت)', ' (you)') : ''}',
            overflow: TextOverflow.ellipsis),
        subtitle: Text(
            '${number(row['score'])} ${s.tr('نقطة', 'pts')} · '
            '${number(row['stars'])} ⭐ · ${number(row['stages'])} '
            '${s.tr('مرحلة', 'stages')}'
            '${row['online'] == true ? ' · 🟢' : ''}'),
        trailing: isMe
            ? null
            : IconButton(
                icon: Icon(Icons.card_giftcard,
                    color: _view.canGift(id) ? PQColors.gold : PQColors.muted),
                tooltip: _view.giftedToday.contains(id)
                    ? s.tr('أرسلت هدية اليوم', 'Gift already sent today')
                    : s.tr('إرسال هدية اليوم', 'Send today\'s gift'),
                onPressed: _acting || !_view.canGift(id)
                    ? null
                    : () => unawaited(_gift(row)),
              ),
      ),
    );
  }

  Widget _clubSection() {
    if (!_view.inClub) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(s.tr('أنشئ ناديًا أو انضم بكود صديق، وحققوا هدفًا أسبوعيًا معًا.',
            'Create a club or join with a friend\'s code and reach a weekly goal together.')),
        const SizedBox(height: 10),
        TextField(
            controller: _clubName,
            maxLength: 40,
            decoration: InputDecoration(
                labelText: s.tr('اسم النادي الجديد', 'New club name'),
                prefixIcon: const Icon(Icons.groups))),
        FilledButton.icon(
            onPressed: _acting
                ? null
                : () => _act(
                    () => s.api.post('social/club', {'name': _clubName.text.trim()}),
                    doneAr: 'تم إنشاء النادي 🎉', doneEn: 'Club created 🎉'),
            icon: const Icon(Icons.add),
            label: Text(s.tr('إنشاء نادي', 'Create club'))),
        const SizedBox(height: 8),
        TextField(
            controller: _clubCode,
            maxLength: 8,
            textCapitalization: TextCapitalization.characters,
            decoration: InputDecoration(
                labelText: s.tr('كود النادي (8 رموز)', 'Club code (8 characters)'),
                prefixIcon: const Icon(Icons.key))),
        OutlinedButton.icon(
            onPressed: _acting
                ? null
                : () => _act(
                    () => s.api.post('social/club/join',
                        {'code': _clubCode.text.trim().toUpperCase()}),
                    doneAr: 'انضممت إلى النادي 🎉', doneEn: 'Joined the club 🎉'),
            icon: const Icon(Icons.group_add),
            label: Text(s.tr('انضمام', 'Join'))),
      ]);
    }
    final club = _view.club, goal = _view.weeklyGoal;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
            child: Text('${club['name']}',
                style: const TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w900),
                overflow: TextOverflow.ellipsis)),
        Text('${number(club['member_count'])}/${number(club['max_members'])} 👥'),
      ]),
      Wrap(spacing: 7, crossAxisAlignment: WrapCrossAlignment.center, children: [
        SelectableText(s.tr('الكود: ${club['code']}', 'Code: ${club['code']}'),
            style: const TextStyle(color: PQColors.gold, fontWeight: FontWeight.bold)),
        TextButton.icon(
            onPressed: () =>
                Clipboard.setData(ClipboardData(text: '${club['code']}')),
            icon: const Icon(Icons.copy),
            label: Text(s.tr('نسخ الكود', 'Copy code'))),
        TextButton.icon(
            onPressed: _acting
                ? null
                : () => _act(() => s.api.post('social/club/leave')),
            icon: const Icon(Icons.exit_to_app),
            label: Text(s.tr('مغادرة', 'Leave'))),
      ]),
      const SizedBox(height: 6),
      Text(s.tr(
          '🎯 الهدف الأسبوعي: ${number(goal['progress_score'])} / ${number(goal['goal_score'])} نقطة',
          '🎯 Weekly goal: ${number(goal['progress_score'])} / ${number(goal['goal_score'])} pts')),
      const SizedBox(height: 6),
      LinearProgressIndicator(
          value: _view.goalPercent / 100,
          minHeight: 10,
          borderRadius: BorderRadius.circular(6),
          color: PQColors.gold,
          backgroundColor: const Color(0xFF170B33)),
      const SizedBox(height: 6),
      Text(s.tr('مساهمتك هذا الأسبوع: ${number(goal['my_contribution'])} نقطة',
          'Your contribution this week: ${number(goal['my_contribution'])} pts'),
          style: const TextStyle(fontSize: 12)),
      if (_view.goalClaimable)
        FilledButton.icon(
            onPressed: _acting
                ? null
                : () => _act(() => s.api.post('social/club/claim-weekly'),
                    doneAr: 'استلمت مكافأة النادي 🎉',
                    doneEn: 'Club reward claimed 🎉'),
            icon: const Icon(Icons.emoji_events),
            label: Text(s.tr(
                'استلام ${number(goal['reward_coins'])} عملة + ${number(goal['reward_hints'])} تلميح',
                'Claim ${number(goal['reward_coins'])} coins + ${number(goal['reward_hints'])} hint')))
      else if (_view.goalClaimed)
        Text(s.tr('✅ استلمت مكافأة هذا الأسبوع', '✅ Weekly reward claimed'))
      else if (_view.goalReached)
        Text(s.tr('تحقق الهدف! العب مرحلة هذا الأسبوع لتستلم المكافأة.',
            'Goal reached! Play a stage this week to claim.')),
      const SizedBox(height: 8),
      for (final m in _view.clubMembers)
        ListTile(
          dense: true,
          leading: CircleAvatar(
              backgroundColor: const Color(0xFF7746B4),
              child: Text('${m['name'] ?? '?'}'.isNotEmpty
                  ? '${m['name']}'.substring(0, 1).toUpperCase()
                  : '?')),
          title: Text(
              '${m['name'] ?? ''}${m['role'] == 'owner' ? ' 👑' : ''}'
              '${m['is_me'] == true ? s.tr(' (أنت)', ' (you)') : ''}',
              overflow: TextOverflow.ellipsis),
          trailing: Text('${number(m['weekly_score'])} ${s.tr('نقطة', 'pts')}'),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
          padding: EdgeInsets.all(18),
          child: Center(child: CircularProgressIndicator(color: PQColors.gold)));
    }
    if (_error != null) {
      return _panel(
          s.tr('🏅 الترتيب والهدايا والنادي', '🏅 Board, gifts & club'),
          Column(children: [
            Text(s.tr('تعذر تحميل البيانات الاجتماعية.',
                'Could not load social data.')),
            TextButton(
                onPressed: _reload,
                child: Text(s.tr('إعادة المحاولة', 'Retry'))),
          ]));
    }
    return Column(children: [
      _panel(
          s.tr('🏅 ترتيب الأصدقاء هذا الأسبوع', '🏅 Friends leaderboard this week'),
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(s.tr(
                'هدايا اليوم المتبقية: ${_view.giftsRemaining} · أرسل ${_view.giftCoins} عملة أو ${_view.giftHints} تلميح لصديق',
                'Gifts left today: ${_view.giftsRemaining} · send ${_view.giftCoins} coins or ${_view.giftHints} hint to a friend'),
                style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 8),
            if (_view.rows.length <= 1)
              Text(s.tr('أضف أصدقاء ليظهر ترتيبكم الأسبوعي هنا.',
                  'Add friends to see your weekly ranking here.'))
            else
              ..._view.rows.map(_boardRow),
            const SizedBox(height: 6),
            OutlinedButton.icon(
                onPressed: _acting
                    ? null
                    : () => unawaited(showShareResultCard(context, s)),
                icon: const Icon(Icons.share),
                label: Text(s.tr('مشاركة بطاقة نتيجتي', 'Share my result card'))),
          ])),
      _panel(s.tr('🛡️ نادي الأصدقاء', '🛡️ Friends club'), _clubSection()),
    ]);
  }
}

/// Fetch the server-composed card (weekly rank, or a completed challenge
/// when [challengeId] is given), render it as an image and share
/// image + server text. Text-only fallback if capture fails.
Future<void> showShareResultCard(BuildContext context, PuzzleSession s,
    {String? challengeId}) async {
  try {
    final data = await s.api.get(challengeId == null
        ? 'social/share-card'
        : 'social/share-card?challenge_id=$challengeId');
    if (!context.mounted) return;
    final card = obj(data['card']);
    final text = '${s.arabic ? data['text_ar'] : data['text_en'] ?? ''}';
    final boundaryKey = GlobalKey();
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        backgroundColor: PQColors.surface,
        content: RepaintBoundary(
          key: boundaryKey,
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
                gradient: const LinearGradient(
                    colors: [Color(0xFF4B236F), Color(0xFF170B33)]),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: PQColors.gold, width: 2)),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('🧩 PuzzleQuest',
                  style: TextStyle(
                      color: PQColors.gold,
                      fontSize: 20,
                      fontWeight: FontWeight.w900)),
              const SizedBox(height: 12),
              for (final line in shareCardLines(card, s.arabic))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Text(line,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: PQColors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold)),
                ),
            ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: Text(s.tr('إغلاق', 'Close'))),
          TextButton.icon(
              onPressed: () async {
                await SharePlus.instance.share(ShareParams(text: text));
              },
              icon: const Icon(Icons.text_fields),
              label: Text(s.tr('مشاركة نص', 'Share text'))),
          FilledButton.icon(
              onPressed: () async {
                try {
                  final boundary = boundaryKey.currentContext
                      ?.findRenderObject() as RenderRepaintBoundary?;
                  final image = await boundary?.toImage(pixelRatio: 3);
                  final bytes =
                      await image?.toByteData(format: ui.ImageByteFormat.png);
                  if (bytes == null) throw StateError('capture failed');
                  final dir = await getTemporaryDirectory();
                  final file = File('${dir.path}/puzzlequest-result-card.png');
                  await file.writeAsBytes(bytes.buffer.asUint8List(),
                      flush: true);
                  await SharePlus.instance.share(ShareParams(
                      files: [XFile(file.path, mimeType: 'image/png')],
                      text: text));
                } catch (_) {
                  await SharePlus.instance.share(ShareParams(text: text));
                }
              },
              icon: const Icon(Icons.image),
              label: Text(s.tr('مشاركة صورة', 'Share image'))),
        ],
      ),
    );
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              '${s.tr('تعذر تجهيز بطاقة النتيجة', 'Could not prepare result card')}: $e')));
    }
  }
}
