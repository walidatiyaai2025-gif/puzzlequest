/// Collection album + star-gated village (docs/29_VARIETY_AR.md).
///
/// Renders server state only: `GET variety/album`, `GET variety/village`,
/// claims via `POST variety/album/{world}/claim` and
/// `POST variety/village/{building}/advance` (session.mutate refreshes
/// the wallet). Arabic-first RTL; locked stickers are silhouettes.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import 'variety_policy.dart';

class VarietyScreen extends StatefulWidget {
  const VarietyScreen({super.key, required this.session});
  final PuzzleSession session;
  @override
  State<VarietyScreen> createState() => _VarietyScreenState();
}

class _VarietyScreenState extends State<VarietyScreen> {
  PuzzleSession get s => widget.session;
  List<VarietyAlbumWorld> _worlds = const [];
  List<VarietyBuilding> _buildings = const [];
  int _totalStars = 0;
  bool _loading = true, _busy = false;
  String? _error, _notice;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final album = await s.api.get('variety/album');
      final village = await s.api.get('variety/village');
      if (!mounted) return;
      setState(() {
        _worlds = arr(album['worlds'])
            .map((e) => VarietyAlbumWorld.fromJson(obj(e)))
            .toList();
        _buildings = arr(village['buildings'])
            .map((e) => VarietyBuilding.fromJson(obj(e)))
            .toList();
        _totalStars = number(village['total_stars']);
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = s.tr('تعذّر تحميل الألبوم والقرية. تحقق من الاتصال وحاول مجددًا.',
            'Could not load the album and village. Check your connection.');
      });
    }
  }

  Future<void> _claimWorld(VarietyAlbumWorld world) async {
    if (_busy) return;
    setState(() { _busy = true; _notice = null; });
    try {
      final result =
          await s.mutate('variety/album/${world.worldId}/claim');
      if (!mounted) return;
      final reward = obj(result['reward']);
      setState(() => _notice = result['duplicate'] == true
          ? s.tr('استلمت مكافأة هذا العالم من قبل ✓',
              'You already claimed this world reward ✓')
          : s.tr(
              'مبروك! +${number(reward['coins'])} عملة و+${number(reward['hints'])} تلميح',
              'Congrats! +${number(reward['coins'])} coins, +${number(reward['hints'])} hints'));
      await _load();
    } catch (_) {
      if (mounted) {
        setState(() => _notice = s.tr(
            'لم تكتمل ملصقات هذا العالم بعد.', 'This world is not complete yet.'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _advance(VarietyBuilding building) async {
    if (_busy) return;
    setState(() { _busy = true; _notice = null; });
    try {
      await s.mutate('variety/village/${building.id}/advance',
          {'expected_stage': building.stage});
      if (!mounted) return;
      setState(() => _notice = s.tr('تقدّمت القرية! 🏡', 'Your village grew! 🏡'));
      await _load();
    } catch (_) {
      if (mounted) {
        setState(() => _notice = s.tr(
            'تحقق من النجوم والعملات وإكمال المرحلة المطلوبة.',
            'Check stars, coins and the required level.'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _buildingName(String id) => switch (id) {
        'cottage' => s.tr('الكوخ', 'Cottage'),
        'windmill' => s.tr('الطاحونة', 'Windmill'),
        _ => id,
      };

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: s.arabic ? TextDirection.rtl : TextDirection.ltr,
      child: _loading
          ? const Center(child: CircularProgressIndicator(color: PQColors.gold))
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(_error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: PQColors.white)),
                      const SizedBox(height: 12),
                      FilledButton(
                          onPressed: _load,
                          child: Text(s.tr('إعادة المحاولة', 'Retry'))),
                    ]),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                  children: [
                    Text(s.tr('ألبوم الملصقات', 'Sticker Album'),
                        style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                            color: PQColors.white, fontWeight: FontWeight.w800)),
                    Text(
                        s.tr('ملصق لكل مرحلة تكملها — وثلاث نجوم تجعله ذهبيًا. أكمل عالمًا كاملًا لمكافأة!',
                            'A sticker per completed level — 3 stars makes it golden. Complete a world for a reward!'),
                        style: const TextStyle(color: PQColors.muted, fontSize: 12)),
                    if (_notice != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: PQColors.gold.withValues(alpha: .15),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: PQColors.gold),
                        ),
                        child: Text(_notice!,
                            style: const TextStyle(color: PQColors.white)),
                      ),
                    ],
                    const SizedBox(height: 14),
                    for (final world in _worlds) _worldCard(world),
                    const SizedBox(height: 20),
                    Row(children: [
                      Expanded(
                        child: Text(s.tr('قريتي والنجوم', 'My Village & Stars'),
                            style: Theme.of(context)
                                .textTheme
                                .headlineSmall
                                ?.copyWith(
                                    color: PQColors.white,
                                    fontWeight: FontWeight.w800)),
                      ),
                      const Icon(Icons.star_rounded, color: PQColors.gold),
                      const SizedBox(width: 4),
                      Text('$_totalStars',
                          style: const TextStyle(
                              color: PQColors.white,
                              fontWeight: FontWeight.w800)),
                    ]),
                    Text(
                        s.tr('نجومك تفتح مراحل بناء القرية إلى جانب العملات.',
                            'Your stars unlock village building stages alongside coins.'),
                        style: const TextStyle(color: PQColors.muted, fontSize: 12)),
                    const SizedBox(height: 12),
                    for (final building in _buildings) _buildingCard(building),
                  ],
                ),
    );
  }

  Widget _worldCard(VarietyAlbumWorld world) {
    final title = localized(world.title, s.arabic);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: PQColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
            color: world.complete ? PQColors.gold : Colors.white12,
            width: world.complete ? 1.6 : 1),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(title.isEmpty ? world.worldId : title,
                style: const TextStyle(
                    color: PQColors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w800)),
          ),
          Text('${world.owned}/${world.total}',
              style: const TextStyle(color: PQColors.gold, fontWeight: FontWeight.w800)),
          if (world.golden > 0) ...[
            const SizedBox(width: 8),
            const Icon(Icons.star_rounded, size: 16, color: PQColors.gold),
            Text('${world.golden}',
                style: const TextStyle(color: PQColors.white)),
          ],
        ]),
        const SizedBox(height: 8),
        LinearProgressIndicator(
          value: world.progress,
          minHeight: 6,
          backgroundColor: Colors.white12,
          color: PQColors.gold,
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [for (final sticker in world.stickers) _sticker(sticker)],
        ),
        if (world.rewardClaimable) ...[
          const SizedBox(height: 12),
          FilledButton.icon(
            key: ValueKey('variety-album-claim-${world.worldId}'),
            onPressed: _busy ? null : () => unawaited(_claimWorld(world)),
            icon: const Icon(Icons.card_giftcard_rounded),
            label: Text(s.tr('استلم مكافأة إكمال العالم',
                'Claim world completion reward')),
          ),
        ] else if (world.rewardClaimed) ...[
          const SizedBox(height: 10),
          Text(s.tr('مكافأة العالم مستلمة ✓', 'World reward claimed ✓'),
              style: const TextStyle(color: PQColors.success, fontSize: 12)),
        ],
      ]),
    );
  }

  Widget _sticker(VarietySticker sticker) {
    final title = localized(sticker.title, s.arabic);
    return Semantics(
      label: sticker.owned
          ? '${sticker.displayCode} $title'
          : s.tr('ملصق مقفل ${sticker.displayCode}',
              'Locked sticker ${sticker.displayCode}'),
      child: Container(
        width: 64,
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        decoration: BoxDecoration(
          gradient: sticker.owned
              ? LinearGradient(colors: sticker.golden
                  ? const [Color(0xFFFFD76A), Color(0xFFB8860B)]
                  : const [Color(0xFF8F3DF4), Color(0xFF4C1D95)])
              : null,
          color: sticker.owned ? null : Colors.black38,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color: sticker.golden ? PQColors.gold : Colors.white24),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(
            sticker.owned
                ? (sticker.golden
                    ? Icons.star_rounded
                    : Icons.extension_rounded)
                : Icons.lock_rounded,
            color: sticker.owned ? PQColors.white : PQColors.muted,
            size: 22,
          ),
          const SizedBox(height: 4),
          Text(sticker.owned ? sticker.displayCode : '؟',
              style: TextStyle(
                  color: sticker.owned ? PQColors.white : PQColors.muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w700)),
        ]),
      ),
    );
  }

  Widget _buildingCard(VarietyBuilding building) {
    final name = _buildingName(building.id);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: PQColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.home_rounded, color: PQColors.gold),
          const SizedBox(width: 8),
          Expanded(
            child: Text(name,
                style: const TextStyle(
                    color: PQColors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w800)),
          ),
          // Stage pips 0..4.
          for (var i = 0; i < 5; i++)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 3),
              child: Icon(
                i <= building.stage
                    ? Icons.circle
                    : Icons.circle_outlined,
                size: 12,
                color: i <= building.stage ? PQColors.gold : PQColors.muted,
              ),
            ),
        ]),
        const SizedBox(height: 8),
        if (building.nextStage == null)
          Text(s.tr('مكتمل بالكامل ✓', 'Fully built ✓'),
              style: const TextStyle(color: PQColors.success))
        else ...[
          Row(children: [
            Icon(Icons.star_rounded,
                size: 16,
                color: building.starsMet ? PQColors.success : PQColors.muted),
            const SizedBox(width: 4),
            Text(
                s.tr('نجوم: $_totalStars/${building.starsRequired}',
                    'Stars: $_totalStars/${building.starsRequired}'),
                style: const TextStyle(color: PQColors.white, fontSize: 12)),
            const SizedBox(width: 14),
            const Icon(Icons.monetization_on_rounded,
                size: 16, color: PQColors.gold),
            const SizedBox(width: 4),
            Text('${building.priceCoins}',
                style: const TextStyle(color: PQColors.white, fontSize: 12)),
            const SizedBox(width: 14),
            Icon(
                building.levelCompleted
                    ? Icons.check_circle_rounded
                    : Icons.lock_rounded,
                size: 16,
                color: building.levelCompleted
                    ? PQColors.success
                    : PQColors.muted),
            const SizedBox(width: 4),
            Text(s.tr('المرحلة المطلوبة', 'Required level'),
                style: const TextStyle(color: PQColors.white, fontSize: 12)),
          ]),
          const SizedBox(height: 10),
          FilledButton.icon(
            key: ValueKey('variety-village-advance-${building.id}'),
            onPressed: (_busy || !building.eligible || s.coins < building.priceCoins)
                ? null
                : () => unawaited(_advance(building)),
            icon: const Icon(Icons.construction_rounded),
            label: Text(s.tr('طوّر إلى المرحلة ${building.nextStage}',
                'Upgrade to stage ${building.nextStage}')),
          ),
          if (!building.starsMet)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                  s.tr('اجمع ${building.starsRequired - _totalStars} نجمة أخرى لفتح هذا التطوير.',
                      'Earn ${building.starsRequired - _totalStars} more stars to unlock this.'),
                  style: const TextStyle(color: PQColors.muted, fontSize: 11)),
            ),
        ],
      ]),
    );
  }
}
