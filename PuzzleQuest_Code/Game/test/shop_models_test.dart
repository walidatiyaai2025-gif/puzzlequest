import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/features/shop/shop_models.dart';

ShopPack _pack(String id, int amount,
        {int bonus = 0, double? unit, bool best = false}) =>
    ShopPack(
      id: id,
      titleAr: id,
      currency: ShopCurrency.coins,
      amount: amount,
      bonusAmount: bonus,
      price: const ShopPrice.realMoney('label'),
      unitPriceValue: unit,
      serverBestValue: best,
    );

void main() {
  group('bestValuePackId', () {
    test('ranks by total amount per unit price, bonus included', () {
      final packs = [
        _pack('small', 100, unit: 1), // 100/unit
        _pack('medium', 550, bonus: 50, unit: 5), // 120/unit
        _pack('large', 1400, bonus: 200, unit: 10), // 160/unit
      ];
      expect(bestValuePackId(packs), 'large');
    });

    test('server flag wins over computed ratio', () {
      final packs = [
        _pack('flagged', 10, unit: 10, best: true),
        _pack('better-ratio', 1000, unit: 1),
      ];
      expect(bestValuePackId(packs), 'flagged');
    });

    test('unrankable packs yield null; ties keep the first', () {
      expect(bestValuePackId([_pack('a', 10), _pack('b', 20)]), isNull);
      expect(
        bestValuePackId([_pack('a', 100, unit: 1), _pack('b', 200, unit: 2)]),
        'a',
      );
      expect(bestValuePackId(const []), isNull);
    });
  });

  group('affordability', () {
    test('in-game prices compare against the matching balance', () {
      expect(
          canAfford(const ShopPrice.coins(50),
              balanceCoins: 50, balanceGems: 0),
          isTrue);
      expect(
          canAfford(const ShopPrice.coins(51),
              balanceCoins: 50, balanceGems: 999),
          isFalse);
      expect(
          canAfford(const ShopPrice.gems(3),
              balanceCoins: 999, balanceGems: 2),
          isFalse);
    });

    test('real-money and owned prices are never blocked by balance', () {
      expect(
          canAfford(const ShopPrice.realMoney('x'),
              balanceCoins: 0, balanceGems: 0),
          isTrue);
      expect(
          canAfford(const ShopPrice.owned(),
              balanceCoins: 0, balanceGems: 0),
          isTrue);
    });

    test('shortfall is exact and floored at zero', () {
      expect(
          shortfall(const ShopPrice.coins(120),
              balanceCoins: 45, balanceGems: 0),
          75);
      expect(
          shortfall(const ShopPrice.coins(10),
              balanceCoins: 45, balanceGems: 0),
          0);
      expect(
          shortfall(const ShopPrice.realMoney('x'),
              balanceCoins: 0, balanceGems: 0),
          0);
    });
  });

  group('countdownLabelAr', () {
    test('formats clock, days, and expiry in Arabic', () {
      expect(countdownLabelAr(const Duration(hours: 1, minutes: 2, seconds: 3)),
          'يتبقى 01:02:03');
      expect(
          countdownLabelAr(
              const Duration(days: 2, hours: 3, minutes: 4, seconds: 5)),
          'يتبقى 2 يوم و03:04:05');
      expect(countdownLabelAr(Duration.zero), 'انتهى العرض');
      expect(countdownLabelAr(const Duration(seconds: -5)), 'انتهى العرض');
    });
  });

  group('piggy bank state', () {
    test('fill fraction clamps and claim gating works', () {
      const half = PiggyBankState(storedCoins: 250, capacity: 500);
      expect(half.fillFraction, 0.5);
      expect(half.canClaim, isTrue);
      expect(half.isFull, isFalse);

      const over = PiggyBankState(storedCoins: 900, capacity: 500);
      expect(over.fillFraction, 1.0);
      expect(over.isFull, isTrue);

      const empty = PiggyBankState(storedCoins: 0, capacity: 500);
      expect(empty.canClaim, isFalse);

      const claimed =
          PiggyBankState(storedCoins: 10, capacity: 500, alreadyClaimed: true);
      expect(claimed.canClaim, isFalse);

      const zeroCap = PiggyBankState(storedCoins: 10, capacity: 0);
      expect(zeroCap.fillFraction, 0);
      expect(zeroCap.isFull, isFalse);
    });
  });

  group('placeholder catalog', () {
    test('is flagged and every real-money label is marked تجريبي', () {
      final catalog = ShopCatalog.placeholder(now: DateTime(2026, 12, 29));
      expect(catalog.isPlaceholder, isTrue);
      final prices = <ShopPrice>[
        for (final b in catalog.heroBundles) b.price,
        for (final p in catalog.coinPacks) p.price,
        for (final p in catalog.gemPacks) p.price,
        for (final o in catalog.limitedOffers) o.price,
        catalog.removeAds!.price,
      ];
      for (final price in prices) {
        if (price.kind == ShopPriceKind.realMoney) {
          expect(price.label, contains('تجريبي'),
              reason: 'placeholder price must be clearly marked');
        }
      }
      // Placeholder in-game prices are zero so nothing looks chargeable.
      for (final price in prices) {
        if (price.isInGame) expect(price.amount, 0);
      }
    });

    test('limited offer deadline derives from injected now', () {
      final now = DateTime(2026, 12, 29, 12);
      final catalog = ShopCatalog.placeholder(now: now);
      expect(catalog.limitedOffers.single.isExpired(now), isFalse);
      expect(
          catalog.limitedOffers.single
              .isExpired(now.add(const Duration(days: 1))),
          isTrue);
    });
  });

  group('wallet history filter', () {
    WalletEntry entry(int coins, int gems) => WalletEntry(
          id: 'e$coins-$gems',
          titleAr: 'x',
          kind: WalletEntryKind.reward,
          createdAt: DateTime(2026),
          deltaCoins: coins,
          deltaGems: gems,
        );

    test('gains/spends classify by signed deltas', () {
      expect(WalletHistoryFilter.gains.accepts(entry(10, 0)), isTrue);
      expect(WalletHistoryFilter.gains.accepts(entry(-10, 0)), isFalse);
      expect(WalletHistoryFilter.spends.accepts(entry(0, -2)), isTrue);
      expect(WalletHistoryFilter.all.accepts(entry(0, 0)), isTrue);
      expect(WalletHistoryFilter.gains.accepts(entry(0, 0)), isFalse);
    });
  });
}
