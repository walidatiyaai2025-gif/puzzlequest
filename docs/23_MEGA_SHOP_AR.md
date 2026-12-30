# 23 — إعادة تصميم المتجر والمحفظة (MEGA Shop/Wallet)

واجهة متجر ومحفظة جديدة بالكامل بالعربية (RTL) في ملفات جديدة فقط:
`PuzzleQuest_Code/Game/lib/features/shop/` — دون أي تعديل على الشاشات أو
`main.dart` أو `pubspec.yaml` الحالية. الدمج في التنقّل خطوة لاحقة يقوم بها
المدمج (integrator) عبر الخطافات الموثقة أدناه.

## المبدأ الحاكم: الاقتصاد بيد الخادم

- الواجهة **لا تمنح** عملات/جواهر/عناصر/امتيازات، ولا تخترع أسعارًا حقيقية.
- كل مبلغ وسعر ورصيد وعرض يأتي من المضيف (كتالوج الخادم / منتجات المتجر).
  أسعار المال الحقيقي تصل كنص مُنسَّق جاهز من المتجر (`ShopPrice.realMoney`)
  وتُعرض حرفيًا؛ الرقم الاختياري `unitPriceValue` لترتيب «الأفضل قيمة» فقط
  ولا يُعرض ولا يُستخدم في أي خصم.
- الكتالوج الوحيد المدمج هو `ShopCatalog.placeholder()` للمعاينة والاختبارات:
  موسوم `isPlaceholder: true`، كل سعر حقيقي فيه يحمل كلمة «تجريبي»، والأسعار
  داخل اللعبة صفر، والشاشة تعرض شارة «بيانات تجريبية للعرض فقط».
  **يجب ألا يُنفَّذ أي شراء من كتالوج تجريبي.**
- الشراء = callback للمضيف؛ المضيف يؤكد مع الخادم/المتجر (بشكل idempotent
  كالمعتاد)، ثم يحدّث الرصيد ويعرض `showPurchaseSuccess` بما منحه الخادم فعلًا.

## المكوّنات

| الملف | المحتوى |
|---|---|
| `shop_models.dart` | نماذج نقية: `ShopCatalog`, `ShopPack`, `HeroBundle`, `LimitedOffer`, `PiggyBankState`, `RemoveAdsInfo`, `WalletEntry` + حسابات نقية (`bestValuePackId`, `canAfford`, `shortfall`, `countdownLabelAr`) |
| `shop_screen.dart` | `MegaShopScreen`: شريط رصيد، كاروسيل حزم، عروض محدودة، حصّالة، شبكتا عملات/جواهر، إزالة إعلانات، سجل محفظة |
| `shop_widgets.dart` | `HeroBundleCarousel` (نقاط صفحات + تقدّم تلقائي اختياري)، `CurrencyPackGrid` (شريط «الأفضل قيمة»)، `LimitedOfferCard` (عدّاد حي كل ثانية)، `RemoveAdsCard` (توضيح النطاق + استعادة)، `PricePill` |
| `piggy_bank_widget.dart` | حصّالة بمستوى امتلاء مرسوم + أنيميشن تشقّق/انفتاح بعد نجاح callback الخادم فقط |
| `shop_overlays.dart` | احتفال نجاح الشراء (نافورة عملات + علامة صح مرسومة) + ورقة «رصيدك لا يكفي» بخيارات كسب (عجلة/مهام) |
| `wallet_history.dart` | سجل محفظة: أيقونات حسب النوع، دلتا موقّعة، شارة «قيد التأكيد»، فلاتر الكل/المكاسب/المصروفات، حالة فارغة، «عرض المزيد» |
| `shop.dart` | barrel export |

## خطافات الدمج (Hooks)

```dart
import 'package:puzzlequest_game/features/shop/shop.dart';

MegaShopScreen(
  catalog: catalogFromServer,          // ShopCatalog مبني من استجابة الخادم
  balanceCoins: session.coins,         // رصيد الخادم
  balanceGems: session.gems,
  onPurchasePack: (pack) => buy(pack.id),            // POST shop/purchases
  onPurchaseBundle: (bundle) => buy(bundle.id),
  onPurchaseLimitedOffer: (offer) => buy(offer.id),
  onClaimPiggyBank: () async => claimPiggyOnServer(), // true فقط بعد تأكيد الخادم
  onPurchaseRemoveAds: () => buyRemoveAds(),
  onRestorePurchases: restorePurchases,               // اختياري
  onOpenWheel: () => navigate(wheel),
  onOpenMissions: () => navigate(missions),
  walletHistory: entriesFromServer,    // List<WalletEntry> الأحدث أولًا
  historyHasMore: hasMore,
  onLoadMoreHistory: loadNextPage,
  reduceMotion: session.reduceMotion,  // اختياري؛ الافتراضي من MediaQuery
)
```

- عند نقص الرصيد داخل اللعبة تظهر ورقة «رصيدك لا يكفي» تلقائيًا بدل تنفيذ
  callback الشراء، مع مقدار النقص وخيارات الكسب (عجلة الحظ/المهام).
- بعد تأكيد الخادم: `showPurchaseSuccess(context, messageAr: '…')` حيث النص
  يصف ما منحه الخادم فعلًا.
- العدّاد التنازلي للعروض المحدودة عرضي فقط؛ انتهاؤه يعطّل الزر، والخادم
  هو الحَكَم في قبول الشراء. `now` قابل للحقن للاختبارات.
- تقليل الحركة: يُحترم علم المضيف و`MediaQuery.disableAnimations` — يوقف
  تقدّم الكاروسيل التلقائي، ويجعل تشقّق الحصّالة واحتفال النجاح فوريين/ثابتين.
- الاتجاه: الشاشة والورقة والحوار يفرضون RTL داخليًا.

## ما يحتاجه الخادم لاحقًا (خارج نطاق هذه الموجة)

حقول كتالوج موسّعة (حزم عملات/جواهر بأسعار متجر، حزم مميزة، عروض بموعد
انتهاء، حالة حصّالة، امتياز إزالة الإعلانات، سجل محفظة مُصفّح). الواجهة
جاهزة لاستقبالها؛ لا تغييرات API في هذه الموجة.

## الاختبارات

- `test/shop_models_test.dart` — حسابات نقية: الأفضل قيمة، القدرة على
  الدفع/النقص، نص العدّاد، امتلاء الحصّالة، وسم الكتالوج التجريبي، فلاتر السجل.
- `test/shop_mega_test.dart` — ويدجت: شارة التجريبي، شريط الأفضل قيمة،
  callback الشراء، ورقة نقص الرصيد، عدّاد حي وانتهاء، تشقّق الحصّالة بعد
  النجاح فقط وبقاؤها عند الرفض، احتفال النجاح بتقليل الحركة، توضيح إزالة
  الإعلانات والاستعادة وحالة الملكية، فلاتر سجل المحفظة، كاروسيل الحزم.

ملاحظة تحقق: بيئة العامل بلا Flutter/Dart، فالاختبارات مكتوبة ولم تُشغَّل
محليًا؛ التحقق البنيوي (أقواس/توازن/مراجعة يدوية) هو ما تم هنا، والتشغيل
الفِعلي على CI/جهاز وليد.
