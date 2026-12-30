import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/core/theme.dart';
import 'package:puzzlequest_game/features/shop/shop.dart';

Widget _host(Widget child, {bool disableAnimations = false}) => MaterialApp(
      theme: puzzleTheme(true),
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: disableAnimations),
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(body: child),
        ),
      ),
    );

void _tallViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(900, 3200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

MegaShopScreen _screen({
  ShopCatalog? catalog,
  int coins = 100,
  int gems = 5,
  void Function(ShopPack)? onPack,
  VoidCallback? onWheel,
  DateTime Function()? now,
}) {
  return MegaShopScreen(
    catalog: catalog ?? ShopCatalog.placeholder(now: DateTime(2026, 12, 29)),
    balanceCoins: coins,
    balanceGems: gems,
    onPurchasePack: onPack ?? (_) {},
    onPurchaseBundle: (_) {},
    onPurchaseLimitedOffer: (_) {},
    onClaimPiggyBank: () async => true,
    onPurchaseRemoveAds: () {},
    onOpenWheel: onWheel,
    onOpenMissions: () {},
    reduceMotion: true,
    // Past the placeholder offer deadline: no live countdown timer
    // is left pending at test end.
    now: now ?? () => DateTime(2026, 12, 30),
  );
}

void main() {
  testWidgets('placeholder catalog is badged and sections render',
      (tester) async {
    _tallViewport(tester);
    await tester.pumpWidget(_host(_screen()));
    expect(find.byKey(const ValueKey('shop-placeholder-badge')), findsOne);
    expect(find.text('بيانات تجريبية للعرض فقط — الأسعار والمحتوى الحقيقي يأتي من الخادم.'),
        findsOne);
    expect(find.text('حزم مميزة'), findsOne);
    expect(find.text('حزم العملات'), findsOne);
    expect(find.text('حزم الجواهر'), findsOne);
    expect(find.text('حصّالة العملات'), findsNWidgets(2)); // section + card
    expect(find.text('إزالة الإعلانات'), findsOne);
    expect(find.text('سجل المحفظة'), findsOne);
    expect(find.text('لا توجد حركات بعد'), findsOne);
  });

  testWidgets('best-value ribbon marks exactly one pack per grid',
      (tester) async {
    _tallViewport(tester);
    await tester.pumpWidget(_host(_screen()));
    // One in the coin grid (large pack), one in the gem grid.
    expect(find.text('الأفضل قيمة'), findsNWidgets(2));
  });

  testWidgets('tapping a pack fires the purchase callback with its id',
      (tester) async {
    _tallViewport(tester);
    String? boughtId;
    await tester.pumpWidget(_host(_screen(onPack: (p) => boughtId = p.id)));
    await tester.tap(find.text('كومة عملات (تجريبية)'));
    await tester.pump();
    // Tap lands on the card; the price pill is the purchase target.
    final pill = find.descendant(
      of: find.ancestor(
          of: find.text('كومة عملات (تجريبية)'),
          matching: find.byType(Stack)),
      matching: find.byType(PricePill),
    );
    await tester.tap(pill);
    await tester.pump();
    expect(boughtId, 'placeholder_coins_small');
  });

  testWidgets('insufficient balance opens earn sheet instead of buying',
      (tester) async {
    _tallViewport(tester);
    var bought = false;
    var wheelOpened = false;
    final catalog = ShopCatalog(
      coinPacks: const [
        ShopPack(
          id: 'pricey',
          titleAr: 'حزمة غالية',
          currency: ShopCurrency.coins,
          amount: 10,
          price: ShopPrice.coins(999),
        ),
      ],
    );
    await tester.pumpWidget(_host(_screen(
      catalog: catalog,
      coins: 40,
      onPack: (_) => bought = true,
      onWheel: () => wheelOpened = true,
    )));
    expect(find.byKey(const ValueKey('shop-placeholder-badge')), findsNothing);
    await tester.tap(find.byType(PricePill));
    await tester.pumpAndSettle();
    expect(bought, isFalse);
    expect(find.text('رصيدك لا يكفي'), findsOne);
    expect(find.textContaining('ينقصك 959'), findsOne);
    await tester.tap(find.byKey(const ValueKey('shop-earn-wheel')));
    await tester.pumpAndSettle();
    expect(wheelOpened, isTrue);
    expect(find.text('رصيدك لا يكفي'), findsNothing);
  });

  testWidgets('limited offer countdown ticks and expiry disables purchase',
      (tester) async {
    var now = DateTime(2026, 12, 29, 12);
    var bought = false;
    final offer = LimitedOffer(
      id: 'flash',
      titleAr: 'عرض خاطف',
      contentsAr: const ['محتوى'],
      price: const ShopPrice.coins(10),
      endsAt: now.add(const Duration(seconds: 90)),
    );
    await tester.pumpWidget(_host(LimitedOfferCard(
      offer: offer,
      now: () => now,
      onPurchase: (_) => bought = true,
    )));
    expect(find.text('يتبقى 00:01:30'), findsOne);
    now = now.add(const Duration(seconds: 31));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('يتبقى 00:00:59'), findsOne);
    now = now.add(const Duration(minutes: 2));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('انتهى العرض'), findsOne);
    await tester.tap(find.byType(PricePill));
    await tester.pump();
    expect(bought, isFalse);
  });

  testWidgets('piggy bank: fill shown, crack only after server success',
      (tester) async {
    var claims = 0;
    await tester.pumpWidget(_host(PiggyBankWidget(
      state: const PiggyBankState(storedCoins: 320, capacity: 500),
      onClaim: () async {
        claims++;
        return true;
      },
    )));
    expect(find.textContaining('320 من 500'), findsOne);
    await tester.tap(find.byKey(const ValueKey('shop-piggy-claim')));
    await tester.pumpAndSettle();
    expect(claims, 1);
    expect(find.text('تم فتح الحصّالة'), findsOne);
    expect(find.byKey(const ValueKey('shop-piggy-claim')), findsNothing);
  });

  testWidgets('piggy bank stays intact when the host refuses the claim',
      (tester) async {
    await tester.pumpWidget(_host(PiggyBankWidget(
      state: const PiggyBankState(storedCoins: 320, capacity: 500),
      onClaim: () async => false,
    )));
    await tester.tap(find.byKey(const ValueKey('shop-piggy-claim')));
    await tester.pumpAndSettle();
    expect(find.text('حصّالة العملات'), findsOne);
    expect(find.byKey(const ValueKey('shop-piggy-claim')), findsOne);
  });

  testWidgets('purchase success view (reduced motion) dismisses via button',
      (tester) async {
    var done = false;
    await tester.pumpWidget(_host(PurchaseSuccessView(
      messageAr: 'أُضيفت 500 عملة إلى رصيدك.',
      reduceMotion: true,
      onDone: () => done = true,
    )));
    expect(find.text('تم الشراء بنجاح!'), findsOne);
    expect(find.text('أُضيفت 500 عملة إلى رصيدك.'), findsOne);
    await tester.tap(find.byKey(const ValueKey('shop-success-done')));
    expect(done, isTrue);
  });

  testWidgets('remove-ads card explains scope and offers restore',
      (tester) async {
    var restored = false;
    await tester.pumpWidget(_host(RemoveAdsCard(
      info: const RemoveAdsInfo(price: ShopPrice.realMoney('label')),
      onPurchase: () {},
      onRestore: () => restored = true,
    )));
    expect(find.textContaining('يُزيل الإعلانات البينية والبانر'), findsOne);
    expect(find.textContaining('إعلانات المكافآت الاختيارية'), findsOne);
    await tester.tap(find.text('استعادة المشتريات'));
    expect(restored, isTrue);
  });

  testWidgets('remove-ads owned state hides the price', (tester) async {
    await tester.pumpWidget(_host(RemoveAdsCard(
      info: const RemoveAdsInfo(price: ShopPrice.owned(), owned: true),
      onPurchase: () {},
    )));
    expect(find.text('الإعلانات مُزالة'), findsOne);
    expect(find.byType(PricePill), findsNothing);
  });

  testWidgets('wallet history filters gains and spends, shows pending',
      (tester) async {
    _tallViewport(tester);
    final entries = [
      WalletEntry(
        id: '1',
        titleAr: 'مكافأة مهمة',
        kind: WalletEntryKind.mission,
        createdAt: DateTime(2026, 12, 29, 10, 5),
        deltaCoins: 50,
      ),
      WalletEntry(
        id: '2',
        titleAr: 'شراء تلميحات',
        kind: WalletEntryKind.purchase,
        createdAt: DateTime(2026, 12, 29, 11),
        deltaCoins: -30,
        pending: true,
      ),
    ];
    await tester.pumpWidget(_host(SingleChildScrollView(
      child: WalletHistoryList(entries: entries),
    )));
    expect(find.text('مكافأة مهمة'), findsOne);
    expect(find.text('شراء تلميحات'), findsOne);
    expect(find.textContaining('قيد التأكيد'), findsOne);

    await tester.tap(find.byKey(const ValueKey('shop-history-filter-gains')));
    await tester.pump();
    expect(find.text('مكافأة مهمة'), findsOne);
    expect(find.text('شراء تلميحات'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('shop-history-filter-spends')));
    await tester.pump();
    expect(find.text('مكافأة مهمة'), findsNothing);
    expect(find.text('شراء تلميحات'), findsOne);
  });

  testWidgets('hero carousel renders bundles and page dots',
      (tester) async {
    String? boughtId;
    await tester.pumpWidget(_host(HeroBundleCarousel(
      bundles: ShopCatalog.placeholder().heroBundles,
      reduceMotion: true,
      onPurchase: (b) => boughtId = b.id,
    )));
    expect(find.byKey(const ValueKey('shop-hero-carousel')), findsOne);
    expect(find.text('حزمة البداية الذهبية (تجريبية)'), findsOne);
    await tester.tap(find.byType(PricePill).first);
    await tester.pump();
    expect(boughtId, 'placeholder_hero_starter');
  });
}
