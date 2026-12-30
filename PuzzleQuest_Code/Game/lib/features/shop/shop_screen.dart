/// Mega shop screen: balance bar, hero-bundle carousel, limited offers
/// with countdown, piggy bank, coin/gem pack grids, remove-ads card,
/// and wallet history — Arabic RTL, reduced-motion aware.
///
/// UI ONLY. The host supplies the server catalog + balances and owns
/// every purchase through the callbacks below. When an in-game price
/// exceeds the balance, the insufficient-funds sheet is shown instead
/// of firing the purchase callback. A placeholder catalog is badged
/// on-screen and must never be fulfilled by the host.
import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'piggy_bank_widget.dart';
import 'shop_models.dart';
import 'shop_overlays.dart';
import 'shop_widgets.dart';
import 'wallet_history.dart';

/// Purchase callbacks receive the catalog item; the host confirms with
/// the server/store and, on success, may call [showPurchaseSuccess].
typedef ShopPurchaseCallback<T> = void Function(T item);

class MegaShopScreen extends StatelessWidget {
  const MegaShopScreen({
    super.key,
    required this.catalog,
    required this.balanceCoins,
    required this.balanceGems,
    required this.onPurchasePack,
    required this.onPurchaseBundle,
    required this.onPurchaseLimitedOffer,
    required this.onClaimPiggyBank,
    required this.onPurchaseRemoveAds,
    this.walletHistory = const [],
    this.historyHasMore = false,
    this.historyLoadingMore = false,
    this.onLoadMoreHistory,
    this.onRestorePurchases,
    this.onOpenWheel,
    this.onOpenMissions,
    this.reduceMotion,
    this.now,
    this.showAppBar = true,
    this.secondCurrency = ShopCurrency.gems,
    this.coinPacksTitleAr = 'حزم العملات',
    this.gemPacksTitleAr = 'حزم الجواهر',
  });

  final ShopCatalog catalog;
  final int balanceCoins;
  final int balanceGems;
  final ShopPurchaseCallback<ShopPack> onPurchasePack;
  final ShopPurchaseCallback<HeroBundle> onPurchaseBundle;
  final ShopPurchaseCallback<LimitedOffer> onPurchaseLimitedOffer;

  /// Return true only after the server confirms the piggy-bank claim.
  final Future<bool> Function() onClaimPiggyBank;
  final VoidCallback onPurchaseRemoveAds;

  final List<WalletEntry> walletHistory;
  final bool historyHasMore;
  final bool historyLoadingMore;
  final VoidCallback? onLoadMoreHistory;
  final VoidCallback? onRestorePurchases;

  /// Earn routes for the insufficient-funds sheet.
  final VoidCallback? onOpenWheel;
  final VoidCallback? onOpenMissions;

  final bool? reduceMotion;

  /// Injectable clock for countdowns (tests).
  final DateTime Function()? now;
  final bool showAppBar;

  /// Live economy: second balance is hints (docs/33), section titles
  /// then name the real packs instead of invented coin/gem packs.
  final ShopCurrency secondCurrency;
  final String coinPacksTitleAr;
  final String gemPacksTitleAr;

  /// Routes a purchase: insufficient in-game balance opens the earn
  /// sheet; otherwise the host callback fires.
  void _guardedPurchase(
      BuildContext context, ShopPrice price, VoidCallback proceed) {
    if (canAfford(price,
        balanceCoins: balanceCoins, balanceGems: balanceGems)) {
      proceed();
    } else {
      showInsufficientFundsSheet(
        context,
        price: price,
        balanceCoins: balanceCoins,
        balanceGems: balanceGems,
        onOpenWheel: onOpenWheel,
        onOpenMissions: onOpenMissions,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final body = Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        color: PQColors.background,
        child: ListView(
          key: const ValueKey('shop-scroll'),
          padding: const EdgeInsets.fromLTRB(
              PQSpace.x4, PQSpace.x3, PQSpace.x4, PQSpace.x6),
          children: [
            WalletBalanceBar(
              balanceCoins: balanceCoins,
              balanceGems: balanceGems,
              secondCurrency: secondCurrency,
            ),
            if (catalog.isPlaceholder) ...[
              const SizedBox(height: PQSpace.x3),
              const _PlaceholderBadge(),
            ],
            if (catalog.heroBundles.isNotEmpty) ...[
              const ShopSectionTitle(
                  titleAr: 'حزم مميزة', icon: Icons.card_giftcard_rounded),
              HeroBundleCarousel(
                bundles: catalog.heroBundles,
                reduceMotion: reduceMotion,
                onPurchase: (bundle) => _guardedPurchase(
                    context, bundle.price, () => onPurchaseBundle(bundle)),
              ),
            ],
            if (catalog.limitedOffers.isNotEmpty) ...[
              const ShopSectionTitle(
                  titleAr: 'عروض لفترة محدودة',
                  icon: Icons.local_fire_department_rounded),
              for (final offer in catalog.limitedOffers) ...[
                LimitedOfferCard(
                  offer: offer,
                  now: now,
                  onPurchase: (o) => _guardedPurchase(
                      context, o.price, () => onPurchaseLimitedOffer(o)),
                ),
                const SizedBox(height: PQSpace.x2),
              ],
            ],
            if (catalog.piggyBank != null) ...[
              const ShopSectionTitle(
                  titleAr: 'حصّالة العملات', icon: Icons.savings_rounded),
              PiggyBankWidget(
                state: catalog.piggyBank!,
                onClaim: onClaimPiggyBank,
                reduceMotion: reduceMotion,
              ),
            ],
            if (catalog.coinPacks.isNotEmpty) ...[
              ShopSectionTitle(
                  titleAr: coinPacksTitleAr,
                  icon: Icons.monetization_on_rounded),
              CurrencyPackGrid(
                packs: catalog.coinPacks,
                onPurchase: (pack) => _guardedPurchase(
                    context, pack.price, () => onPurchasePack(pack)),
              ),
            ],
            if (catalog.gemPacks.isNotEmpty) ...[
              ShopSectionTitle(
                  titleAr: gemPacksTitleAr, icon: Icons.lightbulb_rounded),
              CurrencyPackGrid(
                packs: catalog.gemPacks,
                onPurchase: (pack) => _guardedPurchase(
                    context, pack.price, () => onPurchasePack(pack)),
              ),
            ],
            if (catalog.removeAds != null) ...[
              const ShopSectionTitle(
                  titleAr: 'تجربة بلا إعلانات', icon: Icons.block_rounded),
              RemoveAdsCard(
                info: catalog.removeAds!,
                onPurchase: () => _guardedPurchase(context,
                    catalog.removeAds!.price, onPurchaseRemoveAds),
                onRestore: onRestorePurchases,
              ),
            ],
            const ShopSectionTitle(
                titleAr: 'سجل المحفظة', icon: Icons.receipt_long_rounded),
            WalletHistoryList(
              entries: walletHistory,
              hasMore: historyHasMore,
              loadingMore: historyLoadingMore,
              onLoadMore: onLoadMoreHistory,
            ),
          ],
        ),
      ),
    );
    if (!showAppBar) return body;
    return Scaffold(
      backgroundColor: PQColors.background,
      appBar: AppBar(
        backgroundColor: PQColors.background,
        title: const Text('المتجر'),
        centerTitle: true,
      ),
      body: body,
    );
  }
}

class _PlaceholderBadge extends StatelessWidget {
  const _PlaceholderBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('shop-placeholder-badge'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: PQColors.gold.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(PQRadii.input),
        border: Border.all(color: PQColors.gold),
      ),
      child: const Row(
        children: [
          Icon(Icons.science_outlined, color: PQColors.gold, size: 20),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'بيانات تجريبية للعرض فقط — الأسعار والمحتوى الحقيقي يأتي من الخادم.',
              style: TextStyle(color: PQColors.gold, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
