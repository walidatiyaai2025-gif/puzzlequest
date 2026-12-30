# 18 — الاهتزاز الكامل (Mega Haptics)

طلب وليد حرفيًا: «وبعدين عايزك تزود لي احساس الاهتزاز لما يحصل failure لما
ال puzzle ما تجيش في مكانها مظبوط وشوف الاماكن فين اللي ممكن نزود فيها
موضوع الاهتزاز» — مع موافقة شاملة على كل الشغل.

الحالة: **منفَّذ في المصدر (ملفات جديدة فقط)، غير موصَّل بعد بنقاط
اللعب، وغير مُتحقَّق على جهاز**. عامل الاهتزاز (1/10) ممنوع من تعديل أي
ملف موجود حتى لا يتعارض مع باقي العمال؛ هذا المستند يعطي المُدمِج كل
نقطة توصيل بسطر واحد جاهز.

الوضع قبل هذا العمل: اهتزاز واحد ضعيف فقط — `HapticFeedback.selectionClick`
عند الوضع الخاطئ في `gameplay.dart` (نفس إحساس أي نقرة)، ونبضة خفيفة/
متوسطة عند الوضع الصحيح عبر `PlacementFeedback`. لا تمييز بين الفشل
والنجاح باللمس. الآن لكل لحظة في اللعبة «لغة اهتزاز» مميزة.

## الملفات الجديدة

| الملف | الدور |
|---|---|
| `PuzzleQuest_Code/Game/lib/features/haptics/haptic_pattern.dart` | سياسة نقية (بلا Flutter): الأحداث، الأنماط، التصعيد، تقليل الحركة، بوابة الخنق/الأولوية، متعقّبات المغناطيس/الكومبو/العجلة |
| `PuzzleQuest_Code/Game/lib/features/haptics/haptics_service.dart` | `HapticsService`: تشغيل، إعدادات محفوظة، سلّم بدائل |
| `PuzzleQuest_Code/Game/lib/features/haptics/haptics_widgets.dart` | `HapticsSettingsTile` (مفتاح + سلايدر قوة مع معاينة) و`HapticTapArea` |
| `PuzzleQuest_Code/Game/lib/features/haptics/haptics.dart` | استيراد واحد للمُدمِج |
| `.../haptics/native/PuzzleQuestHaptics.kt` + `.swift` + `README_WIRING_AR.md` | معالجا Android (`VibrationEffect`) وiOS (CoreHaptics) — جدد، توصيلهما موثّق هناك |
| `PuzzleQuest_Code/Game/test/haptics_pattern_test.dart` | اختبارات الأنماط والبوابة والمتعقّبات |
| `PuzzleQuest_Code/Game/test/haptics_service_test.dart` | اختبارات الخدمة والبدائل وحفظ الإعدادات |

لا تبعيات جديدة في `pubspec.yaml`، ولا تعديل لأي ملف موجود.

## سلّم التشغيل (الأفضل أولًا)

1. قناة أصلية `puzzlequest/haptics`: نبضات بقوة حقيقية لكل نبضة
   (Android amplitudes / iOS CoreHaptics). تحتاج توصيل المُدمِج
   (انظر `native/README_WIRING_AR.md` + صلاحية `VIBRATE` في Android).
2. `HapticFeedback` في Flutter: نبضة لكل نبضة نمط، القوة تُترجم
   selection/light/medium/heavy مع الحفاظ على الفجوات. **هذا ما يعمل
   فور توصيل نقاط اللعب حتى قبل التوصيل الأصلي.**
3. `SystemSound` (click/alert) لو فشل ما سبق. كل الأخطاء تُبتلع:
   الاهتزاز لا يكسر اللعب أبدًا ولا يمس أي حالة خادم (عملات/نجوم/محاولات).

## كل لحظات الاهتزاز وأنماطها

القوة 0..1، المدد بالمللي ثانية. الأولوية: حرجة = لا تُبتلع أبدًا.

| اللحظة | النمط | الأولوية | تهدئة |
|---|---|---|---|
| **وضع خاطئ (failure)** | **خبطتين تقال: 90ms@0.95 ثم فجوة 70 ثم 140ms@1.0** — الثانية أقوى وأطول، مستحيل تتلخبط مع نقرة الصح | حرجة | — |
| وضع صحيح (snap) | نقرة حادة واحدة 35ms@0.55 | عادية | 90ms |
| قرب المغناطيس (near-snap) | نبضة ريشة 18ms@0.28 مرة واحدة عند دخول منطقة الجذب | منخفضة | 450ms |
| مسك قطعة (pickup) | 25ms@0.40 | منخفضة | 120ms |
| إفلات/رجوع للصينية (drop) | 30ms@0.32 ثم 20ms@0.20 | منخفضة | 120ms |
| كومبو (سلسلة صح متتالية) | 1–4 نبضات تصعد قوة وعددًا مع مستوى السلسلة (نافذة 4 ثوانٍ، الخطأ يكسرها) | عالية | 150ms |
| قطعة ذهبية | بريق صاعد 3 نبضات + هبوط دافئ 90ms@0.90 | عالية | 300ms |
| اكتمال صف/عمود | 45ms@0.70 ثم 80ms@0.90 | عالية | 250ms |
| فوز + نجوم | نبضة صاعدة لكل نجمة (فجوة 160ms) + خبطة ختامية 160ms@1.0 عند 3 نجوم | حرجة | — |
| عجلة الحظ أثناء اللف | تكة 12ms@0.30 عند عبور كل قطاع | منخفضة | 55ms |
| هبوط جائزة العجلة | صعودتان، والجائزة الكبيرة ثالثة ختامية 170ms@1.0 | عالية | 400ms |
| نقرة زر | 15ms@0.35 | منخفضة | 40ms |
| خطأ/اهتزاز رفض | تعثّر: 3 خبطات متساوية 45ms@0.80 (مختلف عن خبطتي الفشل) | عالية | 350ms |
| بدء تحدي يومي | 40ms@0.55 ثم 70ms@0.75 | عادية | 500ms |
| إكمال/استلام تحدي يومي | صعود ثلاثي ينتهي 140ms@1.0 | حرجة | — |
| استلام هدية | صعود ثلاثي ناعم ينتهي 90ms@0.85 | عالية | 400ms |
| ترقية دوري (league) | سلم احتفالي 4 نبضات ينتهي 180ms@1.0 | حرجة | — |
| نجاح شراء | 40ms@0.60 ثم 90ms@0.85 | عالية | 400ms |
| فشل شراء | هابط: 110ms@0.95 ثم 80ms@0.60 | عالية | 400ms |

## الإعدادات وتقليل الحركة والبطارية

- **المفتاح**: يعيد استخدام مفتاح الجلسة الموجود
  `puzzlequest.haptics_enabled` — مفتاح الإعدادات الحالي يظل يعمل.
- **القوة**: مفتاح جديد `puzzlequest.haptics_intensity` (0..1، افتراضي
  1.0). أدنى إعداد يظل محسوسًا (مضاعف 0.35) والأعلى أقوى قليلًا من
  الأنماط المؤلفة (1.3، مقصوص عند 1.0 لكل نبضة).
- **تقليل الحركة** (`puzzlequest.reduce_motion` الموجود): يُسكت
  الزخرفي (أزرار/تكات عجلة/مغناطيس/مسك)، ويخفف الباقي، لكن الفشل
  والفوز يحتفظان بشكلهما كاملًا بقوة أهدأ (×0.6) لأنهما معلومة لا زخرفة.
- **الخنق والدمج**: تهدئة لكل حدث + حظر أثناء نمط جارٍ لأولوية مساوية
  أو أقل؛ الأعلى يقاطع؛ **الحرج (فشل/فوز/تحدي يومي/ترقية) يلعب دائمًا**
  مهما كان. هذا يحمي البطارية ويمنع «رعشة» المغناطيس والعجلة.

## نقاط التوصيل للمُدمِج (ملف + حدث + سطر واحد)

استيراد واحد في كل ملف يُوصَّل:
`import 'package:puzzlequest_game/features/haptics/haptics.dart';`
(المسارات نسبية حسب مكان الملف.) كل الأسطر `unawaited(...)` ولا تنتظر.

### تهيئة وإعدادات

| الملف/المكان | الحدث | السطر |
|---|---|---|
| `lib/main.dart` قبل/بعد `runApp` (سطر 28) | تحميل الإعدادات | `unawaited(HapticsService.instance.loadSettings());` |
| `lib/core/session.dart` داخل `_applyAudioSettings()` (سطر 114) وبعد تحميل الإعدادات (~465) وداخل `setHapticsEnabled`/`setReduceMotion` | مزامنة المفتاح وتقليل الحركة | `HapticsService.instance.applySessionSettings(enabled: hapticsEnabled, reducedMotion: reduceMotion);` |
| `lib/screens/screens.dart` إعدادات (~3011، بعد مفتاح الاهتزاز الحالي) | سلايدر القوة | `PQCard(child: HapticsSettingsTile(arabic: s.arabic, showToggle: false))` |

### اللعب — `lib/game/gameplay.dart`

| المكان | الحدث | السطر |
|---|---|---|
| `_acceptPiece` فرع الرفض (~1575) — **استبدل** سطر `HapticFeedback.selectionClick()` الحالي | **وضع خاطئ** | `unawaited(HapticsService.instance.wrongPlacement());` |
| `_acceptPiece` بعد نجاح الوضع، بجوار `PlacementFeedback.standard.correct(...)` (~1612) — ويُفضّل إيقاف اهتزاز `PlacementFeedback` (`hapticsEnabled: false`) حتى لا يتضاعف | وضع صحيح/كومبو تلقائيًا | `unawaited(HapticsService.instance.correctSnap());` |
| نفس المكان عند `sectionComplete == true` | اكتمال صف/عمود | `unawaited(HapticsService.instance.sectionComplete());` |
| نفس المكان لو القطعة ذهبية (لا توجد قطع ذهبية في العميل حاليًا — عند إضافتها) | قطعة ذهبية | `unawaited(HapticsService.instance.goldenPiece());` |
| `onDragStarted` (~2201) بجوار صوت `piecePick` | مسك قطعة | `unawaited(HapticsService.instance.dragPickup());` |
| `onDragEnd` (~2209) عند `_acceptedDragPiece != piece.id` | إفلات/رجوع | `unawaited(HapticsService.instance.dragDrop());` |
| أثناء السحب (يحتاج تتبع موضع السحب مقابل هدف القطعة — غير موجود حاليًا؛ عند إضافته مرّر المسافة والعتبة بنفس وحدات `manifest.threshold`) | قرب المغناطيس | `unawaited(HapticsService.instance.nearSnap(distance: d, threshold: manifest.threshold));` |
| `_initialize` بعد نجاح `daily-challenge/start` (~651، `playable == true`) | بدء تحدي يومي | `unawaited(HapticsService.instance.dailyChallengeStart());` |

ملحوظة كومبو: `correctSnap()` وحده يدير السلسلة (نافذة 4 ثوانٍ) ويصعّد
تلقائيًا من القطعة الثانية؛ `wrongPlacement()` يكسرها. لا حالة إضافية
في شاشة اللعب.

### الشاشات

| الملف/المكان | الحدث | السطر |
|---|---|---|
| `lib/screens/screens.dart` `_completionView` (~2219، عند أول عرض للنتيجة — احذر إعادة البناء: ضعه في `initState`/حارس مرة واحدة أو عند استلام النتيجة ~2173) | فوز + نجوم | `unawaited(HapticsService.instance.winStars(rating));` |
| `lib/widgets/pq_widgets.dart` `PQAction.build` بجوار `PqAudio...buttonTap` (~55) — يغطي كل الأزرار دفعة واحدة | نقرة زر | `unawaited(HapticsService.instance.buttonTap());` |
| `lib/screens/wheel_screen.dart` مستمع `_spinController` (~37) | تكات العجلة | `unawaited(HapticsService.instance.wheelAngle(angleRadians: value, segmentCount: _segments.length));` |
| `lib/screens/wheel_screen.dart` `_revealSpin` بعد `_animateTo` (~108) بجوار `wheelWin` | هبوط الجائزة | `unawaited(HapticsService.instance.wheelPrize(bigPrize: number(prize['coins']) >= 500));` (العتبة اختيار مُدمِج) |
| `lib/screens/daily_challenge_screen.dart` `_claim` عند النجاح بجوار `dailyComplete` (~70) | إكمال تحدي يومي | `unawaited(HapticsService.instance.dailyChallengeComplete());` |
| `lib/screens/screens.dart` `_confirmPurchase` (~2972): نجاح `mutate('shop/purchases')` / فشلها (يحتاج فصل try/catch عن `_perform`) | نجاح/فشل شراء | `unawaited(HapticsService.instance.purchaseSuccess());` / `...purchaseFailure());` |
| `lib/screens/screens.dart` `_perform` (~355) عند عرض خطأ للمستخدم | خطأ/رفض | `unawaited(HapticsService.instance.errorShake());` |
| استلام مهمة (~2595) أو أي استلام مكافأة/هدية من البريد عند إضافتها (لا هدايا/دوري في العميل حاليًا) | هدية | `unawaited(HapticsService.instance.giftReceive());` |
| عند ظهور ترقية دوري في استجابة الخادم (غير موجودة في العميل حاليًا) | ترقية دوري | `unawaited(HapticsService.instance.leaguePromotion());` |

## حدود وصدق التحقق

- بيئة العامل بلا Flutter/Dart/Android SDK/Xcode: **لم يُبنَ ولم تُشغَّل
  الاختبارات ولم يُجرَّب على جهاز**. الاختبارات مكتوبة (أنماط، بوابة،
  متعقّبات، بدائل، حفظ إعدادات) وتحتاج تشغيل CI/محلي:
  `flutter test test/haptics_pattern_test.dart test/haptics_service_test.dart`
  و`flutter analyze lib/features/haptics`.
- الكود الأصلي Kotlin/Swift مراجَع بنيويًا فقط؛ توصيله يحتاج بناء
  Android/iOS وتحقق جهاز (قوة النبضات، صلاحية VIBRATE، CoreHaptics).
- إحساس الأنماط نفسه (هل الخبطتان «تقال» بما يكفي؟) حكم جهاز حقيقي
  وذوق وليد — الأرقام في `haptic_pattern.dart` سهلة الضبط في مكان واحد.
- لا تغيير خادم/قاعدة بيانات/API. الاهتزاز عرض فقط.
