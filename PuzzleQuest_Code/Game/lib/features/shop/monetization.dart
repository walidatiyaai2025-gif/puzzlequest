/// Fair monetization UI (piggy bank, starter timing, remove-ads clarity,
/// rewarded caps, comeback gift) — Arabic RTL, server-authoritative.
///
/// Every number, price, deadline and eligibility flag here is parsed from
/// the server `monetization` block (shop response / monetization/state).
/// Nothing is granted, priced or counted locally; buttons only forward
/// taps to host callbacks that call the server. There are no real-money
/// prices: the product rules keep real-money purchases off, and the copy
/// says so plainly instead of implying a store checkout.
library;

import 'package:flutter/material.dart';

import '../../core/theme.dart';

int _int(Object? v) => v is num ? v.toInt() : 0;
bool _bool(Object? v) => v == true;
Map<String, dynamic> _map(Object? v) =>
    v is Map ? v.map((k, value) => MapEntry('$k', value)) : const {};

class MonetizationState {
  const MonetizationState({
    this.enabled = false,
    this.piggyStored = 0,
    this.piggyCapacity = 0,
    this.piggyMinBreak = 0,
    this.piggyCanBreak = false,
    this.starterEligible = false,
    this.starterReason,
    this.starterPriceCoins = 0,
    this.starterWindowEndsAt,
    this.removeAdsOwned = false,
    this.removeAdsPriceCoins = 0,
    this.rewardedDailyCap = 0,
    this.rewardedRemainingToday = 0,
    this.rewardedCooldownSeconds = 0,
    this.comebackEligible = false,
    this.comebackCoins = 0,
    this.comebackHints = 0,
    this.comebackExpiresAt,
  });

  final bool enabled;
  final int piggyStored, piggyCapacity, piggyMinBreak;
  final bool piggyCanBreak;
  final bool starterEligible;
  final String? starterReason;
  final int starterPriceCoins;
  final DateTime? starterWindowEndsAt;
  final bool removeAdsOwned;
  final int removeAdsPriceCoins;
  final int rewardedDailyCap, rewardedRemainingToday, rewardedCooldownSeconds;
  final bool comebackEligible;
  final int comebackCoins, comebackHints;
  final DateTime? comebackExpiresAt;

  double get piggyFill => piggyCapacity <= 0
      ? 0
      : (piggyStored / piggyCapacity).clamp(0.0, 1.0);

  factory MonetizationState.fromJson(Map<String, dynamic> json) {
    final piggy = _map(json['piggy']);
    final starter = _map(json['starter']);
    final removeAds = _map(json['remove_ads']);
    final rewarded = _map(json['rewarded']);
    final comeback = _map(json['comeback']);
    DateTime? parse(Object? v) =>
        v is String ? DateTime.tryParse(v)?.toLocal() : null;
    return MonetizationState(
      enabled: _bool(json['enabled']),
      piggyStored: _int(piggy['stored_coins']),
      piggyCapacity: _int(piggy['capacity']),
      piggyMinBreak: _int(piggy['min_break_coins']),
      piggyCanBreak: _bool(piggy['can_break']),
      starterEligible: _bool(starter['eligible']),
      starterReason: starter['reason']?.toString(),
      starterPriceCoins: _int(starter['price_coins']),
      starterWindowEndsAt: parse(starter['window_ends_at']),
      removeAdsOwned: _bool(removeAds['owned']),
      removeAdsPriceCoins: _int(removeAds['price_coins']),
      rewardedDailyCap: _int(rewarded['daily_cap']),
      rewardedRemainingToday: _int(rewarded['remaining_today']),
      rewardedCooldownSeconds: _int(rewarded['cooldown_seconds']),
      comebackEligible: _bool(comeback['eligible']),
      comebackCoins: _int(comeback['coins']),
      comebackHints: _int(comeback['hints']),
      comebackExpiresAt: parse(comeback['expires_at']),
    );
  }
}

/// Honest Arabic explanation of the starter timing state.
String starterReasonAr(String? reason) => switch (reason) {
      'awaiting_first_completion' =>
        'تظهر بعد إنهاء أول لغز، حتى تعرف اللعبة قبل أي شراء.',
      'expired' => 'انتهت فترة عرض البداية.',
      'purchased' => 'اشتريتها بالفعل — مرة واحدة لكل لاعب.',
      'declined' => 'أخفيتها باختيارك ولن تظهر مجددًا.',
      _ => '',
    };

String _deadlineAr(DateTime? at) {
  if (at == null) return '';
  final left = at.difference(DateTime.now());
  if (left.isNegative) return 'انتهت الفترة';
  if (left.inDays >= 1) return 'يتبقى ${left.inDays} يوم و${left.inHours % 24} ساعة';
  if (left.inHours >= 1) return 'يتبقى ${left.inHours} ساعة و${left.inMinutes % 60} دقيقة';
  return 'يتبقى ${left.inMinutes} دقيقة';
}

class _Card extends StatelessWidget {
  const _Card({required this.icon, required this.title, required this.body,
      this.actionLabel, this.onAction, this.secondaryLabel, this.onSecondary});
  final IconData icon;
  final String title, body;
  final String? actionLabel, secondaryLabel;
  final VoidCallback? onAction, onSecondary;
  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: PQColors.surface,
          borderRadius: BorderRadius.circular(PQRadii.card),
          border: Border.all(color: PQColors.primary),
        ),
        padding: const EdgeInsets.all(PQSpace.x4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon, color: PQColors.gold),
            const SizedBox(width: PQSpace.x2),
            Expanded(child: Text(title,
                style: const TextStyle(fontWeight: FontWeight.bold,
                    fontSize: 16, color: PQColors.white))),
          ]),
          const SizedBox(height: PQSpace.x2),
          Text(body, style: const TextStyle(color: PQColors.muted)),
          if (actionLabel != null || secondaryLabel != null) ...[
            const SizedBox(height: PQSpace.x3),
            Row(children: [
              if (actionLabel != null)
                Expanded(child: FilledButton(
                    onPressed: onAction, child: Text(actionLabel!))),
              if (secondaryLabel != null) ...[
                const SizedBox(width: PQSpace.x2),
                TextButton(onPressed: onSecondary, child: Text(secondaryLabel!)),
              ],
            ]),
          ],
        ]),
      );
}

/// Full fair-monetization section for the shop. Host callbacks call the
/// server; a null callback disables that action.
class MonetizationSection extends StatelessWidget {
  const MonetizationSection({
    super.key,
    required this.state,
    this.onBreakPiggy,
    this.onBuyStarter,
    this.onDeclineStarter,
    this.onBuyRemoveAds,
    this.onClaimComeback,
  });
  final MonetizationState state;
  final VoidCallback? onBreakPiggy, onBuyStarter, onDeclineStarter;
  final VoidCallback? onBuyRemoveAds, onClaimComeback;

  @override
  Widget build(BuildContext context) {
    if (!state.enabled) return const SizedBox.shrink();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Column(
        key: const ValueKey('monetization-section'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (state.comebackEligible) ...[
            _Card(
              icon: Icons.card_giftcard_rounded,
              title: 'هدية العودة 🎁',
              body: 'وحشتنا! هدية مجانية: ${state.comebackCoins} عملة و'
                  '${state.comebackHints} تلميح. ${_deadlineAr(state.comebackExpiresAt)} '
                  'لاستلامها، ومرة واحدة عن كل فترة غياب.',
              actionLabel: 'استلام الهدية مجانًا',
              onAction: onClaimComeback,
            ),
            const SizedBox(height: PQSpace.x3),
          ],
          _Card(
            icon: Icons.savings_rounded,
            title: 'حصّالة العملات',
            body: 'في الحصّالة ${state.piggyStored} من ${state.piggyCapacity} عملة. '
                'تُضاف نسبة من مكافأة كل لغز تنهيه دون أن تنقص مكافأتك، '
                'وفتحها مجاني تمامًا عند ${state.piggyMinBreak} عملة — '
                'لا دفع حقيقي ولا رسوم.',
            actionLabel: state.piggyCanBreak
                ? 'فتح الحصّالة مجانًا (+${state.piggyStored})'
                : 'تُفتح عند ${state.piggyMinBreak} عملة',
            onAction: state.piggyCanBreak ? onBreakPiggy : null,
          ),
          const SizedBox(height: PQSpace.x2),
          LinearProgressIndicator(
            value: state.piggyFill,
            color: PQColors.gold,
            backgroundColor: PQColors.surface,
          ),
          const SizedBox(height: PQSpace.x3),
          if (state.starterEligible || state.starterReason != null) ...[
            _Card(
              icon: Icons.rocket_launch_rounded,
              title: 'حزمة البداية',
              body: state.starterEligible
                  ? 'سعرها ${state.starterPriceCoins} عملة من عملات اللعبة فقط. '
                      '${_deadlineAr(state.starterWindowEndsAt)} من فترة العرض، '
                      'وهي مرة واحدة لكل لاعب.'
                  : starterReasonAr(state.starterReason),
              actionLabel: state.starterEligible
                  ? 'شراء بـ ${state.starterPriceCoins} عملة'
                  : null,
              onAction: state.starterEligible ? onBuyStarter : null,
              secondaryLabel: state.starterEligible ? 'لا، شكرًا' : null,
              onSecondary: state.starterEligible ? onDeclineStarter : null,
            ),
            const SizedBox(height: PQSpace.x3),
          ],
          _Card(
            icon: Icons.block_rounded,
            title: 'إزالة الإعلانات',
            body: state.removeAdsOwned
                ? 'مفعّلة على حسابك نهائيًا: لا بانر ولا إعلانات بينية. '
                    'إعلانات المكافأة الاختيارية تبقى متاحة فقط إذا اخترتها بنفسك.'
                : 'شراء واحد بـ ${state.removeAdsPriceCoins} عملة من عملات اللعبة، '
                    'دائم وبدون اشتراك: يزيل البانر والإعلانات البينية نهائيًا. '
                    'إعلانات المكافأة الاختيارية تبقى متاحة فقط إذا اخترتها بنفسك، '
                    'ولن تُخصم منك أي نقود حقيقية.',
            actionLabel: state.removeAdsOwned
                ? 'مملوكة ✓'
                : 'شراء بـ ${state.removeAdsPriceCoins} عملة',
            onAction: state.removeAdsOwned ? null : onBuyRemoveAds,
          ),
          const SizedBox(height: PQSpace.x3),
          _Card(
            icon: Icons.ondemand_video_rounded,
            title: 'إعلانات المكافأة اختيارية دائمًا',
            body: 'لن تُجبر على مشاهدة إعلان أبدًا. الحد اليومي '
                '${state.rewardedDailyCap} إعلان مكافأة، والمتبقي لك اليوم '
                '${state.rewardedRemainingToday}، مع تهدئة '
                '${state.rewardedCooldownSeconds} ثانية بين إعلانات النوع نفسه.',
          ),
        ],
      ),
    );
  }
}

/// Quiet home banner: only when a comeback gift waits or the piggy bank
/// can be broken. Tapping routes to the shop; nothing is claimed here.
class MonetizationHomeBanner extends StatelessWidget {
  const MonetizationHomeBanner({super.key, required this.state, this.onTap});
  final MonetizationState state;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final text = state.comebackEligible
        ? '🎁 هدية عودة بانتظارك في المتجر — مجانًا'
        : state.piggyCanBreak
            ? '🐷 حصّالتك فيها ${state.piggyStored} عملة جاهزة للفتح مجانًا'
            : null;
    if (!state.enabled || text == null) return const SizedBox.shrink();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: ActionChip(
          key: const ValueKey('monetization-home-banner'),
          avatar: const Icon(Icons.savings_rounded,
              size: 18, color: PQColors.gold),
          label: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
          onPressed: onTap,
        ),
      ),
    );
  }
}
