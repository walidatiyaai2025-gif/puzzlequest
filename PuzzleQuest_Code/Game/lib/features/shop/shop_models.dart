/// Mega shop / wallet redesign — data models (UI only).
///
/// SERVER-AUTHORITATIVE ECONOMY: nothing in this feature grants currency,
/// items, or entitlements, and nothing here invents a real price. Every
/// amount, price label, balance, and offer comes from the caller (the
/// server catalog / store product list). The only bundled values are the
/// clearly-flagged [ShopCatalog.placeholder] defaults used for layout
/// previews and tests; the UI shows a "بيانات تجريبية" badge whenever
/// [ShopCatalog.isPlaceholder] is true, and purchase buttons still only
/// fire callbacks — the host must refuse placeholder purchases.
library;

/// In-game currencies shown in the shop. Real-money prices are never
/// modelled as numbers the UI can act on; they arrive as a pre-formatted
/// [ShopPrice.label] from the store/server.
/// [hints] is the live second resource; there is no gems currency in
/// the server economy, so server catalogs must use [hints], never gems.
enum ShopCurrency { coins, gems, hints }

extension ShopCurrencyAr on ShopCurrency {
  String get labelAr => switch (this) {
        ShopCurrency.coins => 'عملة',
        ShopCurrency.gems => 'جوهرة',
        ShopCurrency.hints => 'تلميح',
      };
  String get pluralAr => switch (this) {
        ShopCurrency.coins => 'عملات',
        ShopCurrency.gems => 'جواهر',
        ShopCurrency.hints => 'تلميحات',
      };
}

/// How an item is paid for.
enum ShopPriceKind {
  /// Paid with in-game coins (server checks and deducts the balance).
  coins,

  /// Paid with in-game gems (server checks and deducts the balance).
  gems,

  /// Paid with real money through the platform store. [ShopPrice.label]
  /// is the store-localised string; the UI never computes it.
  realMoney,

  /// Already owned / not purchasable (e.g. remove-ads after purchase).
  owned,
}

/// A price exactly as supplied by the server catalog or the platform store.
class ShopPrice {
  const ShopPrice._(this.kind, {this.amount = 0, this.label = ''});

  const ShopPrice.coins(int amount)
      : this._(ShopPriceKind.coins, amount: amount);
  const ShopPrice.gems(int amount)
      : this._(ShopPriceKind.gems, amount: amount);

  /// [label] must be the store-provided localised price string
  /// (e.g. from the platform product details), never a client invention.
  const ShopPrice.realMoney(String label)
      : this._(ShopPriceKind.realMoney, label: label);
  const ShopPrice.owned() : this._(ShopPriceKind.owned);

  final ShopPriceKind kind;

  /// Coin/gem cost for [ShopPriceKind.coins]/[ShopPriceKind.gems].
  final int amount;

  /// Store-localised label for [ShopPriceKind.realMoney].
  final String label;

  bool get isInGame =>
      kind == ShopPriceKind.coins || kind == ShopPriceKind.gems;

  /// Arabic display text. Real-money labels are shown verbatim.
  String get displayAr => switch (kind) {
        ShopPriceKind.coins => '$amount عملة',
        ShopPriceKind.gems => '$amount جوهرة',
        ShopPriceKind.realMoney => label,
        ShopPriceKind.owned => 'مملوك',
      };
}

/// One purchasable pack of coins or gems.
class ShopPack {
  const ShopPack({
    required this.id,
    required this.titleAr,
    required this.currency,
    required this.amount,
    required this.price,
    this.bonusAmount = 0,
    this.badgeAr,
    this.serverBestValue = false,
    this.unitPriceValue,
  });

  /// Stable catalog id handed back to the purchase callback.
  final String id;
  final String titleAr;
  final ShopCurrency currency;

  /// Base currency granted by the server on a confirmed purchase.
  final int amount;

  /// Extra currency the server adds (shown as "+N إضافية"). Display only.
  final int bonusAmount;
  final ShopPrice price;

  /// Optional server-supplied ribbon text (e.g. "الأكثر مبيعًا").
  final String? badgeAr;

  /// Server explicitly marked this pack as best value.
  final bool serverBestValue;

  /// Numeric price in a common unit (e.g. store price value) supplied by
  /// the host purely so the UI can rank value-for-money. Never displayed
  /// and never used to charge anything.
  final double? unitPriceValue;

  int get totalAmount => amount + bonusAmount;

  /// Currency received per unit of price; null when not rankable.
  double? get valueRatio {
    final p = unitPriceValue;
    if (p == null || p <= 0) return null;
    return totalAmount / p;
  }
}

/// A featured bundle shown in the hero carousel.
class HeroBundle {
  const HeroBundle({
    required this.id,
    required this.titleAr,
    required this.contentsAr,
    required this.price,
    this.oldPriceLabelAr,
    this.tagAr,
  });

  final String id;
  final String titleAr;

  /// Human-readable contents lines from the server (display only).
  final List<String> contentsAr;
  final ShopPrice price;

  /// Optional struck-through comparison label supplied by the server.
  /// The UI never fabricates a discount.
  final String? oldPriceLabelAr;
  final String? tagAr;
}

/// A time-limited offer. [endsAt] is the server-provided deadline; the
/// countdown is display-only and expiry merely disables the button —
/// the server remains the authority on whether a purchase is accepted.
class LimitedOffer {
  const LimitedOffer({
    required this.id,
    required this.titleAr,
    required this.contentsAr,
    required this.price,
    required this.endsAt,
  });

  final String id;
  final String titleAr;
  final List<String> contentsAr;
  final ShopPrice price;
  final DateTime endsAt;

  Duration remaining(DateTime now) => endsAt.difference(now);
  bool isExpired(DateTime now) => !endsAt.isAfter(now);
}

/// Piggy-bank state as reported by the server.
class PiggyBankState {
  const PiggyBankState({
    required this.storedCoins,
    required this.capacity,
    this.claimPrice,
    this.alreadyClaimed = false,
  });

  final int storedCoins;
  final int capacity;

  /// Price to crack the bank open, if the server charges one.
  final ShopPrice? claimPrice;
  final bool alreadyClaimed;

  /// Fill fraction in 0..1 (clamped; capacity 0 means empty).
  double get fillFraction =>
      capacity <= 0 ? 0 : (storedCoins / capacity).clamp(0.0, 1.0);

  bool get isFull => capacity > 0 && storedCoins >= capacity;
  bool get canClaim => !alreadyClaimed && storedCoins > 0;
}

/// Remove-ads entitlement as reported by the server/store.
class RemoveAdsInfo {
  const RemoveAdsInfo({required this.price, this.owned = false});

  final ShopPrice price;
  final bool owned;
}

/// The whole catalog the shop renders. Built by the host from the server
/// response; [ShopCatalog.placeholder] exists only for previews/tests.
class ShopCatalog {
  const ShopCatalog({
    this.heroBundles = const [],
    this.coinPacks = const [],
    this.gemPacks = const [],
    this.limitedOffers = const [],
    this.piggyBank,
    this.removeAds,
    this.isPlaceholder = false,
  });

  final List<HeroBundle> heroBundles;
  final List<ShopPack> coinPacks;
  final List<ShopPack> gemPacks;
  final List<LimitedOffer> limitedOffers;
  final PiggyBankState? piggyBank;
  final RemoveAdsInfo? removeAds;

  /// True only for [ShopCatalog.placeholder]. The UI badges the screen
  /// and the host must not fulfil purchases from a placeholder catalog.
  final bool isPlaceholder;

  /// PLACEHOLDER catalog — invented amounts/prices for layout preview and
  /// tests ONLY. Never ship this as a real catalog: every price label is
  /// marked "تجريبي" and [isPlaceholder] forces an on-screen badge.
  factory ShopCatalog.placeholder({DateTime? now}) {
    final base = now ?? DateTime.now();
    return ShopCatalog(
      isPlaceholder: true,
      heroBundles: const [
        HeroBundle(
          id: 'placeholder_hero_starter',
          titleAr: 'حزمة البداية الذهبية (تجريبية)',
          contentsAr: ['عملات + جواهر + تلميحات', 'محتوى تجريبي للعرض فقط'],
          price: ShopPrice.realMoney('سعر تجريبي'),
          tagAr: 'عرض مميز',
        ),
        HeroBundle(
          id: 'placeholder_hero_village',
          titleAr: 'حزمة بناء القرية (تجريبية)',
          contentsAr: ['موارد بناء + عملات', 'محتوى تجريبي للعرض فقط'],
          price: ShopPrice.coins(0),
          tagAr: 'جديد',
        ),
      ],
      coinPacks: const [
        ShopPack(
          id: 'placeholder_coins_small',
          titleAr: 'كومة عملات (تجريبية)',
          currency: ShopCurrency.coins,
          amount: 100,
          price: ShopPrice.realMoney('سعر تجريبي'),
          unitPriceValue: 1,
        ),
        ShopPack(
          id: 'placeholder_coins_medium',
          titleAr: 'صندوق عملات (تجريبي)',
          currency: ShopCurrency.coins,
          amount: 550,
          bonusAmount: 50,
          price: ShopPrice.realMoney('سعر تجريبي'),
          unitPriceValue: 5,
        ),
        ShopPack(
          id: 'placeholder_coins_large',
          titleAr: 'كنز عملات (تجريبي)',
          currency: ShopCurrency.coins,
          amount: 1400,
          bonusAmount: 200,
          price: ShopPrice.realMoney('سعر تجريبي'),
          unitPriceValue: 10,
        ),
      ],
      gemPacks: const [
        ShopPack(
          id: 'placeholder_gems_small',
          titleAr: 'حفنة جواهر (تجريبية)',
          currency: ShopCurrency.gems,
          amount: 10,
          price: ShopPrice.coins(0),
          unitPriceValue: 1,
        ),
        ShopPack(
          id: 'placeholder_gems_large',
          titleAr: 'صندوق جواهر (تجريبي)',
          currency: ShopCurrency.gems,
          amount: 60,
          bonusAmount: 10,
          price: ShopPrice.coins(0),
          unitPriceValue: 5,
        ),
      ],
      limitedOffers: [
        LimitedOffer(
          id: 'placeholder_limited',
          titleAr: 'عرض نهاية الأسبوع (تجريبي)',
          contentsAr: const ['محتوى تجريبي للعرض فقط'],
          price: const ShopPrice.realMoney('سعر تجريبي'),
          endsAt: base.add(const Duration(hours: 5, minutes: 30)),
        ),
      ],
      piggyBank: const PiggyBankState(storedCoins: 320, capacity: 500),
      removeAds: const RemoveAdsInfo(
        price: ShopPrice.realMoney('سعر تجريبي'),
      ),
    );
  }
}

/// Id of the best-value pack in [packs], or null when none can be ranked.
///
/// A server flag ([ShopPack.serverBestValue]) wins; otherwise packs are
/// ranked by [ShopPack.valueRatio] and the highest wins. Ties keep the
/// first pack. Packs without a rankable ratio are ignored.
String? bestValuePackId(List<ShopPack> packs) {
  for (final pack in packs) {
    if (pack.serverBestValue) return pack.id;
  }
  String? bestId;
  var bestRatio = -1.0;
  for (final pack in packs) {
    final ratio = pack.valueRatio;
    if (ratio != null && ratio > bestRatio) {
      bestRatio = ratio;
      bestId = pack.id;
    }
  }
  return bestId;
}

/// Whether [balanceCoins]/[balanceGems] cover an in-game [price].
/// Real-money and owned prices are always "affordable" from the UI's
/// point of view — the store/server decides.
bool canAfford(ShopPrice price,
    {required int balanceCoins, required int balanceGems}) {
  return switch (price.kind) {
    ShopPriceKind.coins => balanceCoins >= price.amount,
    ShopPriceKind.gems => balanceGems >= price.amount,
    ShopPriceKind.realMoney || ShopPriceKind.owned => true,
  };
}

/// Shortfall for an in-game price (0 when affordable / not in-game).
int shortfall(ShopPrice price,
    {required int balanceCoins, required int balanceGems}) {
  return switch (price.kind) {
    ShopPriceKind.coins =>
      price.amount > balanceCoins ? price.amount - balanceCoins : 0,
    ShopPriceKind.gems =>
      price.amount > balanceGems ? price.amount - balanceGems : 0,
    ShopPriceKind.realMoney || ShopPriceKind.owned => 0,
  };
}

/// Arabic countdown text for a remaining [duration], e.g.
/// "يتبقى ٢ يوم و٣ ساعات" style using Western digits for clarity:
/// "يتبقى 2 يوم 03:04:05" / "يتبقى 04:05" / "انتهى العرض".
String countdownLabelAr(Duration duration) {
  if (duration <= Duration.zero) return 'انتهى العرض';
  final days = duration.inDays;
  final hours = duration.inHours % 24;
  final minutes = duration.inMinutes % 60;
  final seconds = duration.inSeconds % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  final clock = '${two(hours)}:${two(minutes)}:${two(seconds)}';
  if (days > 0) return 'يتبقى $days يوم و$clock';
  return 'يتبقى $clock';
}

/// Kinds of wallet-history entries (server-reported).
enum WalletEntryKind {
  purchase,
  reward,
  mission,
  wheel,
  piggyBank,
  refund,
  adjustment,
}

extension WalletEntryKindAr on WalletEntryKind {
  String get labelAr => switch (this) {
        WalletEntryKind.purchase => 'شراء',
        WalletEntryKind.reward => 'مكافأة',
        WalletEntryKind.mission => 'مهمة',
        WalletEntryKind.wheel => 'عجلة الحظ',
        WalletEntryKind.piggyBank => 'حصّالة',
        WalletEntryKind.refund => 'استرداد',
        WalletEntryKind.adjustment => 'تسوية',
      };
}

/// One wallet-history row, exactly as reported by the server.
class WalletEntry {
  const WalletEntry({
    required this.id,
    required this.titleAr,
    required this.kind,
    required this.createdAt,
    this.deltaCoins = 0,
    this.deltaGems = 0,
    this.subtitleAr,
    this.pending = false,
  });

  final String id;
  final String titleAr;
  final WalletEntryKind kind;
  final DateTime createdAt;

  /// Signed deltas: positive = gained, negative = spent.
  final int deltaCoins;
  final int deltaGems;
  final String? subtitleAr;

  /// Server has not finalised this entry yet (shown with a clock badge).
  final bool pending;

  bool get isGain => deltaCoins > 0 || deltaGems > 0;
  bool get isSpend => deltaCoins < 0 || deltaGems < 0;
}

/// History filter chips (client-side filtering of already-loaded rows).
enum WalletHistoryFilter { all, gains, spends }

extension WalletHistoryFilterAr on WalletHistoryFilter {
  String get labelAr => switch (this) {
        WalletHistoryFilter.all => 'الكل',
        WalletHistoryFilter.gains => 'المكاسب',
        WalletHistoryFilter.spends => 'المصروفات',
      };

  bool accepts(WalletEntry entry) => switch (this) {
        WalletHistoryFilter.all => true,
        WalletHistoryFilter.gains => entry.isGain,
        WalletHistoryFilter.spends => entry.isSpend,
      };
}
