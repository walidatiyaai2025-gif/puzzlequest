# 25 — MEGA: الفعاليات والمواسم وسباق الألغاز (Events / Seasons / Puzzle Rush)

عامل الموجة الضخمة 8/10. كود أصلي، عربي RTL، واجهة + منطق نقي فقط.
**لا منح وهمية:** الجداول وXP والملكية المميزة وحالات الاستلام وكل الجوائز
سلطة الخادم (server-authoritative)؛ هذه الميزة تعرض حالة الخادم وتطلق
callbacks، والخادم وحده يمنح ويعيد التحقق.

## الملفات الجديدة (منفصلة تماماً — لا تعديل على ملفات قائمة)

كلها تحت `PuzzleQuest_Code/Game/lib/features/events/`:

| الملف | المحتوى |
|---|---|
| `events_models.dart` | نماذج نقية: `GameEvent`، تقويم الشهر `buildMonthGrid` (أحد أولاً)، عدّ تنازلي عربي، `SeasonPassState`/`SeasonTier` وحالات الاستلام، `DoubleCoinsState`، عطلة مصر (جمعة–سبت) كتلميح عرض فقط |
| `rush_policy.dart` | محرك سباق نقي: نقاط القطعة × مضاعف السلسلة (نافذة 4ث، سقف ×5)، خصم 3ث للخطأ، +10ث و500 نقطة لإنهاء لغز، مؤقّت/خطر/ملخص ودرجات عرض |
| `event_calendar_screen.dart` | شاشة تقويم: شبكة شهر، نقاط ملوّنة حسب نوع الحدث، إبراز اليوم، تنقّل شهور، قائمة فعاليات اليوم المحدد |
| `season_pass_screen.dart` | مسار تذكرة الموسم: صفّا مجاني/مميز لكل مستوى، عقد مستويات، شريط XP، توهّج زر الاستلام، قفل المميز |
| `limited_event_widgets.dart` | بانر حدث محدود + ورقة تفاصيل بعدّ تنازلي نابض، بانر وشريحة «عملات مضاعفة» |
| `puzzle_rush_screen.dart` | هيكل وضع السباق: شريط مؤقّت، نقاط، مضاعف، شاشة بداية، ملخص نهاية اللعبة؛ اللوحة من المضيف |
| `events.dart` | Barrel export |

اختبارات: `test/events_policy_test.dart`، `test/events_rush_test.dart`،
`test/events_widgets_test.dart` (مكتوبة، غير مشغّلة محلياً — لا Flutter/Dart
في بيئة العامل؛ CI يشغّلها).

## نقاط الربط للمدمج (Hooks — لم تُلمس الشاشات/main/pubspec)

1. **البيانات:** اجلب من الخادم جدول الفعاليات وحالة الموسم ونافذة العملات
   المضاعفة وحوّلها إلى `GameEvent` / `SeasonPassState` / `DoubleCoinsState`
   (الأوقات محلية الجهاز). لا توجد endpoints بعد — تحتاج تصميم API خادم
   (جدول فعاليات، XP موسم، استلام idempotent، شراء مميز، تحقق سباق).
2. **التقويم:** ادفع `EventCalendarScreen(events, today, onEventTap, onBack)`
   من الرئيسية/القائمة؛ `onEventTap` يفتح ورقة التفاصيل أو الشاشة المناسبة.
3. **بانر الرئيسية:** `LimitedEventBanner` لأقرب حدث منتهٍ
   (`liveEventsAt(...).first`) و`onTap` ← `showLimitedEventSheet(...)`؛
   `onJoin` = انضمام/تنقّل عبر الخادم. `DoubleCoinsBanner`/`DoubleCoinsChip`
   في الرئيسية/HUD.
4. **الموسم:** `SeasonPassScreen(state, now, onClaim, onUnlockPremium)`.
   `onClaim(tier, premium)` يجب أن يطلب المنح من الخادم ثم يعيد البناء بحالة
   جديدة — لا تعليم «تم الاستلام» محلياً. `onUnlockPremium` يفتح تدفق الشراء.
5. **السباق:** `PuzzleRushScreen(puzzleBuilder, onFinished, onClaimRewards)`.
   اللوحة المضيفة تستدعي `RushActions.placePiece/registerMistake/completePuzzle`
   مع كل تركيب/خطأ/إنهاء لغز وتحمّل اللغز التالي. `onClaimRewards(summary)`
   يرسل الملخص للخادم؛ يُنصح أن يتحقق الخادم من الجولة (رمز بدء/مدة) قبل
   أي منح، لأن النقاط محسوبة على العميل للعرض.
6. **العملات المضاعفة:** المضاعف يُطبّق خادمياً عند الإيداع؛ الواجهة تعلن
   الجدول فقط. `isEgyptWeekend` تلميح عرض، ليس قاعدة منح.

## حدود صريحة

- لا endpoints خادم ولا جداول DB ولا شراء مميز ولا تحقق سباق — كلها أعمال
  خادم لاحقة؛ الواجهة جاهزة لاستقبالها عبر النماذج والـcallbacks.
- لا أصول فنية جديدة؛ أيقونات Material وألوان `PQColors` المعتمدة فقط.
- الاختبارات مكتوبة وغير مشغّلة محلياً (لا Flutter/Dart)؛ فحوص بنيوية فقط.
- العدّ التنازلي النابض قابل للإيقاف (`tick: false`) للاختبارات والمعاينات.
