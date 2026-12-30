import 'package:flutter/material.dart';

import '../../core/guide_policy.dart';
import '../../core/life_motion_policy.dart';
import '../../core/theme.dart';
import 'social_models.dart';
import 'social_shared.dart';

/// صندوق الهدايا الواردة مع حركة استلام.
///
/// الحركة تبدأ عند الضغط، لكن علامة «تم الاستلام» لا تظهر إلا بعد أن
/// يعيد [SocialCallbacks.onClaimGift] قيمة `true` (تأكيد الخادم بإضافة
/// الهدية للمحفظة/المخزون). عند الفشل تعود البطاقة كما كانت مع تنبيه.
class SocialGiftsTab extends StatefulWidget {
  const SocialGiftsTab({
    super.key,
    this.gifts = const [],
    this.callbacks = const SocialCallbacks(),
    this.quality = LifeQuality.full,
  });

  final List<SocialGift> gifts;
  final SocialCallbacks callbacks;
  final LifeQuality quality;

  @override
  State<SocialGiftsTab> createState() => _SocialGiftsTabState();
}

enum _ClaimPhase { idle, claiming, confirmed }

class _SocialGiftsTabState extends State<SocialGiftsTab> {
  final _phases = <String, _ClaimPhase>{};
  String? _notice;

  IconData _iconFor(SocialGiftKind kind) => switch (kind) {
        SocialGiftKind.coins => Icons.monetization_on,
        SocialGiftKind.life => Icons.favorite,
        SocialGiftKind.booster => Icons.rocket_launch,
        SocialGiftKind.mystery => Icons.card_giftcard,
      };

  Future<void> _claim(SocialGift gift) async {
    final claim = widget.callbacks.onClaimGift;
    if (claim == null || gift.claimed) return;
    if ((_phases[gift.id] ?? _ClaimPhase.idle) != _ClaimPhase.idle) return;
    setState(() {
      _phases[gift.id] = _ClaimPhase.claiming;
      _notice = null;
    });
    var confirmed = false;
    try {
      confirmed = await claim(gift);
    } catch (_) {
      confirmed = false;
    }
    if (!mounted) return;
    setState(() {
      _phases[gift.id] =
          confirmed ? _ClaimPhase.confirmed : _ClaimPhase.idle;
      _notice = confirmed
          ? 'استلمت هدية ${gift.senderName} 🎉'
          : 'تعذّر استلام الهدية. تحقق من الاتصال وحاول مجددًا.';
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.gifts.isEmpty) {
      return SocialEmptyState(
        title: 'صندوق الهدايا فارغ',
        message:
            'لا هدايا جديدة الآن. أرسل هدية لصديق من تبويب الأصدقاء، '
            'وغالبًا سيردّ لك الجميل!',
        expression: GuideExpression.sleepy,
        quality: widget.quality,
      );
    }
    final unclaimed = widget.gifts.where((g) => !g.claimed).length;
    // غير المستلمة أولًا، مع الحفاظ على ترتيب الخادم داخل كل مجموعة.
    final ordered = [
      ...widget.gifts.where((g) => !g.claimed),
      ...widget.gifts.where((g) => g.claimed),
    ];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
          child: Row(
            children: [
              const Icon(Icons.inbox, color: PQColors.gold, size: 20),
              const SizedBox(width: 8),
              Text(
                unclaimed == 0
                    ? 'استلمت كل هداياك'
                    : '${socialArabicDigits(unclaimed)} هدية بانتظارك',
                style: const TextStyle(
                  color: PQColors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
        if (_notice != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child:
                Text(_notice!, style: const TextStyle(color: PQColors.gold)),
          ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: ordered.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, index) => _giftCard(ordered[index]),
          ),
        ),
      ],
    );
  }

  Widget _giftCard(SocialGift gift) {
    final phase = _phases[gift.id] ?? _ClaimPhase.idle;
    final done = gift.claimed || phase == _ClaimPhase.confirmed;
    final animate = widget.quality.animates;
    return Opacity(
      opacity: done ? 0.65 : 1,
      child: SocialCard(
        highlight: !done,
        child: Row(
          children: [
            // أيقونة الهدية: تنبض أثناء الاستلام وتقفز عند التأكيد.
            TweenAnimationBuilder<double>(
              tween: Tween(
                begin: 1,
                end: phase == _ClaimPhase.confirmed
                    ? 1.35
                    : phase == _ClaimPhase.claiming
                        ? 1.18
                        : 1,
              ),
              duration: animate
                  ? const Duration(milliseconds: 380)
                  : Duration.zero,
              curve: Curves.elasticOut,
              builder: (context, scale, child) =>
                  Transform.scale(scale: scale, child: child),
              child: Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: PQColors.gold.withValues(alpha: 0.2),
                ),
                child: Icon(
                  done ? Icons.check_circle : _iconFor(gift.kind),
                  color: done ? PQColors.success : PQColors.gold,
                  size: 28,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'هدية من ${gift.senderName}',
                    style: const TextStyle(
                      color: PQColors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    [
                      gift.kind.arabicLabel,
                      if (gift.amountLabel != null) gift.amountLabel!,
                    ].join(' · '),
                    style: const TextStyle(color: PQColors.gold),
                  ),
                  if (gift.message != null && gift.message!.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        '«${gift.message}»',
                        style: const TextStyle(color: PQColors.muted),
                      ),
                    ),
                  Text(
                    [
                      if (gift.receivedLabel != null) gift.receivedLabel!,
                      if (gift.expiresLabel != null && !done)
                        gift.expiresLabel!,
                    ].join(' · '),
                    style:
                        const TextStyle(color: PQColors.muted, fontSize: 12),
                  ),
                ],
              ),
            ),
            FilledButton(
              onPressed: done ||
                      phase == _ClaimPhase.claiming ||
                      widget.callbacks.onClaimGift == null
                  ? null
                  : () => _claim(gift),
              child: phase == _ClaimPhase.claiming
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(done ? 'تم الاستلام' : 'استلام'),
            ),
          ],
        ),
      ),
    );
  }
}
