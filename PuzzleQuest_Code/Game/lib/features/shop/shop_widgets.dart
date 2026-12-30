/// Mega shop building blocks: hero-bundle carousel, currency-pack grid
/// with best-value ribbon, limited offers with live countdown, and the
/// remove-ads card. UI only — every purchase is a callback to the host,
/// which owns the server/store flow. Arabic RTL; honours reduced motion
/// (explicit flag or the platform `disableAnimations` setting).
import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'shop_models.dart';

/// True when animations should be suppressed for this subtree.
bool shopReducedMotion(BuildContext context, bool? override) =>
    override ?? MediaQuery.disableAnimationsOf(context);

/// Small coin/gem glyph drawn with icons (no emoji dependence).
class CurrencyIcon extends StatelessWidget {
  const CurrencyIcon({super.key, required this.currency, this.size = 22});
  final ShopCurrency currency;
  final double size;

  @override
  Widget build(BuildContext context) {
    final coins = currency == ShopCurrency.coins;
    return Semantics(
      label: currency.pluralAr,
      image: true,
      child: Icon(
        coins ? Icons.monetization_on_rounded : Icons.diamond_rounded,
        size: size,
        color: coins ? PQColors.gold : const Color(0xFF4DD8E6),
      ),
    );
  }
}

/// Price pill: coin/gem cost with icon, or the verbatim store label.
class PricePill extends StatelessWidget {
  const PricePill({super.key, required this.price, this.onTap});
  final ShopPrice price;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final owned = price.kind == ShopPriceKind.owned;
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (price.kind == ShopPriceKind.coins)
          const CurrencyIcon(currency: ShopCurrency.coins, size: 18),
        if (price.kind == ShopPriceKind.gems)
          const CurrencyIcon(currency: ShopCurrency.gems, size: 18),
        if (owned)
          const Icon(Icons.check_circle_rounded,
              size: 18, color: PQColors.success),
        if (price.isInGame || owned) const SizedBox(width: 6),
        Flexible(
          child: Text(
            price.isInGame ? '${price.amount}' : price.displayAr,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                fontWeight: FontWeight.bold, color: PQColors.white),
          ),
        ),
      ],
    );
    return Semantics(
      button: onTap != null,
      label: 'السعر: ${price.displayAr}',
      child: Material(
        color: owned ? PQColors.surface : PQColors.actionGreen,
        borderRadius: BorderRadius.circular(PQRadii.input),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(PQRadii.input),
          child: Container(
            constraints: const BoxConstraints(minHeight: PQSpace.minTouch),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            alignment: Alignment.center,
            child: content,
          ),
        ),
      ),
    );
  }
}

/// Diagonal corner ribbon (e.g. "الأفضل قيمة").
class ShopRibbon extends StatelessWidget {
  const ShopRibbon({super.key, required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Transform.rotate(
        angle: -0.6,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 3),
          color: PQColors.gold,
          child: Text(
            text,
            maxLines: 1,
            style: const TextStyle(
              color: PQColors.background,
              fontWeight: FontWeight.bold,
              fontSize: 12,
            ),
          ),
        ),
      ),
    );
  }
}

/// Hero-bundle carousel with page dots. Auto-advances only when
/// [autoAdvance] is set and motion is allowed; always swipeable.
class HeroBundleCarousel extends StatefulWidget {
  const HeroBundleCarousel({
    super.key,
    required this.bundles,
    required this.onPurchase,
    this.reduceMotion,
    this.autoAdvance = true,
  });

  final List<HeroBundle> bundles;
  final void Function(HeroBundle bundle) onPurchase;
  final bool? reduceMotion;
  final bool autoAdvance;

  @override
  State<HeroBundleCarousel> createState() => _HeroBundleCarouselState();
}

class _HeroBundleCarouselState extends State<HeroBundleCarousel> {
  final PageController _controller = PageController(viewportFraction: 0.92);
  Timer? _timer;
  int _page = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _restartTimer();
  }

  @override
  void didUpdateWidget(HeroBundleCarousel old) {
    super.didUpdateWidget(old);
    if (old.bundles.length != widget.bundles.length ||
        old.autoAdvance != widget.autoAdvance) {
      _restartTimer();
    }
  }

  void _restartTimer() {
    _timer?.cancel();
    _timer = null;
    if (!widget.autoAdvance || widget.bundles.length < 2) return;
    if (shopReducedMotion(context, widget.reduceMotion)) return;
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted || !_controller.hasClients) return;
      final next = (_page + 1) % widget.bundles.length;
      _controller.animateToPage(next,
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeOutCubic);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.bundles.isEmpty) return const SizedBox.shrink();
    return Column(
      children: [
        SizedBox(
          // Grow with text scaling so 1.3x Arabic never clips (docs/34).
          height: MediaQuery.textScalerOf(context).scale(212).clamp(212.0, 300.0),
          child: PageView.builder(
            key: const ValueKey('shop-hero-carousel'),
            controller: _controller,
            itemCount: widget.bundles.length,
            onPageChanged: (i) => setState(() => _page = i),
            itemBuilder: (context, index) {
              final bundle = widget.bundles[index];
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: _HeroBundleCard(
                  bundle: bundle,
                  onPurchase: () => widget.onPurchase(bundle),
                ),
              );
            },
          ),
        ),
        if (widget.bundles.length > 1) ...[
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < widget.bundles.length; i++)
                AnimatedContainer(
                  duration: shopReducedMotion(context, widget.reduceMotion)
                      ? Duration.zero
                      : const Duration(milliseconds: 250),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: i == _page ? 22 : 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: i == _page ? PQColors.gold : PQColors.muted,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _HeroBundleCard extends StatelessWidget {
  const _HeroBundleCard({required this.bundle, required this.onPurchase});
  final HeroBundle bundle;
  final VoidCallback onPurchase;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [PQColors.primary, PQColors.surface],
        ),
        borderRadius: BorderRadius.circular(PQRadii.card),
        border: Border.all(color: PQColors.gold, width: 1.5),
      ),
      padding: const EdgeInsets.all(PQSpace.x4),
      child: Row(
        children: [
          const Icon(Icons.card_giftcard_rounded,
              size: 64, color: PQColors.gold),
          const SizedBox(width: PQSpace.x3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (bundle.tagAr != null)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: PQColors.gold,
                      borderRadius: BorderRadius.circular(PQRadii.small),
                    ),
                    child: Text(bundle.tagAr!,
                        style: const TextStyle(
                            color: PQColors.background,
                            fontWeight: FontWeight.bold,
                            fontSize: 12)),
                  ),
                const SizedBox(height: 6),
                Text(bundle.titleAr,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold, color: PQColors.white)),
                for (final line in bundle.contentsAr.take(2))
                  Text(line,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: PQColors.muted)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    if (bundle.oldPriceLabelAr != null) ...[
                      Flexible(
                        child: Text(bundle.oldPriceLabelAr!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: PQColors.muted,
                            decoration: TextDecoration.lineThrough,
                          ))),
                      const SizedBox(width: 8),
                    ],
                    Flexible(
                        child: PricePill(
                            price: bundle.price, onTap: onPurchase)),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Grid of coin or gem packs; the best-value pack gets a gold ribbon.
class CurrencyPackGrid extends StatelessWidget {
  const CurrencyPackGrid({
    super.key,
    required this.packs,
    required this.onPurchase,
  });

  final List<ShopPack> packs;
  final void Function(ShopPack pack) onPurchase;

  @override
  Widget build(BuildContext context) {
    if (packs.isEmpty) return const SizedBox.shrink();
    final bestId = bestValuePackId(packs);
    return GridView.builder(
      shrinkWrap: true,
      primary: false,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: packs.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 0.64,
      ),
      itemBuilder: (context, index) {
        final pack = packs[index];
        return _PackCard(
          pack: pack,
          isBestValue: pack.id == bestId,
          onPurchase: () => onPurchase(pack),
        );
      },
    );
  }
}

class _PackCard extends StatelessWidget {
  const _PackCard({
    required this.pack,
    required this.isBestValue,
    required this.onPurchase,
  });
  final ShopPack pack;
  final bool isBestValue;
  final VoidCallback onPurchase;

  @override
  Widget build(BuildContext context) {
    final ribbon = isBestValue ? 'الأفضل قيمة' : pack.badgeAr;
    return Semantics(
      button: true,
      label:
          '${pack.titleAr}، ${pack.totalAmount} ${pack.currency.pluralAr}، السعر ${pack.price.displayAr}'
          '${isBestValue ? '، الأفضل قيمة' : ''}',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(PQRadii.card),
        child: Stack(
          children: [
            Container(
              decoration: BoxDecoration(
                color: PQColors.surface,
                borderRadius: BorderRadius.circular(PQRadii.card),
                border: Border.all(
                  color: isBestValue ? PQColors.gold : PQColors.primary,
                  width: isBestValue ? 2 : 1,
                ),
              ),
              padding: const EdgeInsets.all(PQSpace.x2),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  CurrencyIcon(currency: pack.currency, size: 40),
                  Text('${pack.amount}',
                      style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: PQColors.white)),
                  if (pack.bonusAmount > 0)
                    Text('+${pack.bonusAmount} إضافية',
                        style: const TextStyle(
                            color: PQColors.success,
                            fontWeight: FontWeight.bold,
                            fontSize: 12))
                  else
                    Text(pack.currency.pluralAr,
                        style: const TextStyle(
                            color: PQColors.muted, fontSize: 12)),
                  Text(pack.titleAr,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: PQColors.muted, fontSize: 12)),
                  SizedBox(
                    width: double.infinity,
                    child: PricePill(price: pack.price, onTap: onPurchase),
                  ),
                ],
              ),
            ),
            if (ribbon != null)
              PositionedDirectional(
                top: 10,
                start: -34,
                child: ShopRibbon(text: ribbon),
              ),
          ],
        ),
      ),
    );
  }
}

/// A limited offer with a live (1s) countdown to the server deadline.
/// [now] is injectable for tests. Expiry disables purchase; the server
/// still decides acceptance.
class LimitedOfferCard extends StatefulWidget {
  const LimitedOfferCard({
    super.key,
    required this.offer,
    required this.onPurchase,
    this.now,
  });

  final LimitedOffer offer;
  final void Function(LimitedOffer offer) onPurchase;
  final DateTime Function()? now;

  @override
  State<LimitedOfferCard> createState() => _LimitedOfferCardState();
}

class _LimitedOfferCardState extends State<LimitedOfferCard> {
  Timer? _timer;
  late DateTime _now;

  DateTime _clock() => widget.now?.call() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _now = _clock();
    if (!widget.offer.isExpired(_now)) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _now = _clock());
        if (widget.offer.isExpired(_now)) _timer?.cancel();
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
    final offer = widget.offer;
    final expired = offer.isExpired(_now);
    final remaining = offer.remaining(_now);
    final urgent = !expired && remaining < const Duration(hours: 1);
    return Container(
      decoration: BoxDecoration(
        color: PQColors.surface,
        borderRadius: BorderRadius.circular(PQRadii.card),
        border: Border.all(
            color: urgent ? PQColors.danger : PQColors.primary, width: 1.5),
      ),
      padding: const EdgeInsets.all(PQSpace.x4),
      child: Row(
        children: [
          Icon(Icons.local_fire_department_rounded,
              size: 44,
              color: expired ? PQColors.muted : PQColors.danger),
          const SizedBox(width: PQSpace.x3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(offer.titleAr,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color: PQColors.white)),
                for (final line in offer.contentsAr.take(2))
                  Text(line,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: PQColors.muted)),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(Icons.timer_rounded,
                        size: 16,
                        color: urgent ? PQColors.danger : PQColors.gold),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                      countdownLabelAr(remaining),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      key: ValueKey('shop-countdown-${offer.id}'),
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: expired
                            ? PQColors.muted
                            : urgent
                                ? PQColors.danger
                                : PQColors.gold,
                      ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: PQSpace.x2),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 150),
            child: PricePill(
              price: offer.price,
              onTap: expired ? null : () => widget.onPurchase(offer),
            ),
          ),
        ],
      ),
    );
  }
}

/// Remove-ads card with explicit clarity about what it does and does
/// not remove, owned state, and an optional restore-purchases action.
class RemoveAdsCard extends StatelessWidget {
  const RemoveAdsCard({
    super.key,
    required this.info,
    required this.onPurchase,
    this.onRestore,
  });

  final RemoveAdsInfo info;
  final VoidCallback onPurchase;
  final VoidCallback? onRestore;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: PQColors.surface,
        borderRadius: BorderRadius.circular(PQRadii.card),
        border: Border.all(color: PQColors.primary),
      ),
      padding: const EdgeInsets.all(PQSpace.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.block_rounded,
                  size: 40, color: PQColors.gold),
              const SizedBox(width: PQSpace.x3),
              Expanded(
                child: Text(
                  info.owned ? 'الإعلانات مُزالة' : 'إزالة الإعلانات',
                  style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 17,
                      color: PQColors.white),
                ),
              ),
              if (info.owned)
                const Icon(Icons.check_circle_rounded,
                    color: PQColors.success)
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 150),
                  child: PricePill(price: info.price, onTap: onPurchase),
                ),
            ],
          ),
          const SizedBox(height: PQSpace.x2),
          const _ClarityLine(
            icon: Icons.check_rounded,
            color: PQColors.success,
            text: 'يُزيل الإعلانات البينية والبانر نهائيًا من حسابك.',
          ),
          const _ClarityLine(
            icon: Icons.info_outline_rounded,
            color: PQColors.gold,
            text:
                'تبقى إعلانات المكافآت الاختيارية متاحة فقط إذا اخترتها بنفسك مقابل مكافأة.',
          ),
          const _ClarityLine(
            icon: Icons.devices_rounded,
            color: PQColors.muted,
            text: 'يسري على هذا الحساب عند تسجيل الدخول به على أي جهاز.',
          ),
          if (onRestore != null) ...[
            const SizedBox(height: PQSpace.x2),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: onRestore,
                icon: const Icon(Icons.restore_rounded),
                label: const Text('استعادة المشتريات'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ClarityLine extends StatelessWidget {
  const _ClarityLine(
      {required this.icon, required this.color, required this.text});
  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 6),
          Expanded(
              child: Text(text,
                  style: const TextStyle(color: PQColors.muted))),
        ],
      ),
    );
  }
}

/// Section heading used across the shop.
class ShopSectionTitle extends StatelessWidget {
  const ShopSectionTitle({super.key, required this.titleAr, this.icon});
  final String titleAr;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: PQSpace.x5, bottom: PQSpace.x2),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, color: PQColors.gold, size: 22),
            const SizedBox(width: 6),
          ],
          Expanded(
            child: Text(titleAr,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold, color: PQColors.white)),
          ),
        ],
      ),
    );
  }
}
