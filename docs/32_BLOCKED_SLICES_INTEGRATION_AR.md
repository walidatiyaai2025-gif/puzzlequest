# 32 — دمج الشرائح المحجوبة الأربع (Onboarding / Variety / Polish / Fair Monetization)

> الحالة: **مدمج في المصدر محليًا** على قاعدة MEGA `10490b78`.
> الاختبارات مكتوبة لكنها **لم تُشغَّل** (لا PHP ولا Flutter/Dart في بيئة
> الدمج)؛ بوابة التحقق هي CI ثم تجربة وليد على جهاز. لا نشر ولا دفع
> لأي remote في هذه الخطوة.

## الشرائح المدمجة

| الشريحة | الأصل المحلي | التوثيق |
|---|---|---|
| الشرح التفاعلي وترقية نور | `blocked/onboarding` @ `5dc582e` | docs/28 |
| تنويع اللعب | `blocked/variety` @ `ab7c661` | docs/29 |
| التلميع والإحساس الاحترافي | `blocked/polish` @ `0779224` | docs/30 |
| الربح العادل | `blocked/monetization` @ `418451e` | docs/31 |

## تعارضات حُلّت عند الدمج

- `lib/screens/screens.dart`: استيرادات onboarding/variety، وحالة
  الرئيسية (`_varietyState` + `_monetizationState`) واستعلاماتها
  (`variety/state` + `monetization/state`) — الكل محفوظ.
- `lib/main.dart`: استيراد onboarding + كتلة أداء polish — الاثنان محفوظان.
- `backend/routes/api.php`: مسارات variety وmonetization في سطر
  POST الطويل — الاثنان محفوظان، بلا تكرار.
- `backend/app/Services/Game.php`: خطافا variety وpiggy اندمجا تلقائيًا.
- ترقيم التوثيق: كانت الأربع كلها `28_*`؛ صارت 28/29/30/31 بالترتيب
  أعلاه، وحُدّثت كل الإحالات `docs/28` في كود كل شريحة.
- تصادم الهجرات: variety تبقى
  `2026_12_30_000001_create_variety_tables`، وmonetization أُعيد
  ترقيمها إلى `2026_12_30_000002_create_monetization_tables`
  (إضافية فقط، تُشغَّل بعد variety؛ لا تعديل على جداول قائمة).

## توصيلات متابعة نُفّذت في الدمج

- **نصائح نور** (docs/28): `GuideTips.maybeShowNoorTip` +
  `NoorTipTrigger` في `guide_overlay.dart` بنفس تراكب/طابور نصائح
  الموجة الثالثة وسقوف `noorTipMayShow`، ولا تقاطع نصيحة ظاهرة.
  المواقف: ٣ غلطات متتالية وقرب الإكمال (≤٣ قطع) من `gameplay.dart`
  (لا في التنافسي)، الرجوع بعد غياب ٣ أيام+ واستئناف شرح متوقف من
  `main.dart` (مفتاح محلي جديد `puzzlequest.noor.last_seen_ms`)،
  وفتح العوالم من شاشة العوالم. اختبار وحدة جديد في
  `test/onboarding_noor_test.dart`.
- **حالات الشاشات المصممة** (docs/30): `PqScreenStateView` داخل
  `_data` في `screens.dart` لحالات التحميل (هيكل skeleton) والخطأ
  وعدم الاتصال مع زر إعادة المحاولة، بخريطة مسار→شاشة كتالوج.
  نص الخطأ الخام لم يعد يظهر في هذا المسار؛ حالة الخادم غير المتاح
  (`_unavailableRewardData`) كما هي.

## حدود صريحة

- لا تحقق تشغيل: `flutter analyze/test` وPHPUnit وترحيلات قاعدة
  البيانات تنتظر CI/بيئة وليد، ثم تجربة جهاز (سحب فعلي، اهتزاز
  الغلطة بالافتراضي 0.6، RTL، تقليل حركة).
- شاشة variety هي 51؛ لا شاشة جديدة أخرى في هذا الدمج.
- أي دفع/دمج في GitHub ونشر cPanel خطوات لاحقة منفصلة.
