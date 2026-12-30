# 20 — MEGA: العوالم / خريطة الرحلة (Worlds / Journey Map)

عامل 3/10 في موجة MEGA. تحوّل بصري ضخم: خريطة رحلة عربية RTL بمسار متعرّج
(Bezier) فوق منظر طبيعي مرسوم بالكود بالكامل — بدون أي أصول صور جديدة
وبدون تعديل أي ملف موجود.

## الملفات الجديدة فقط (Disjoint)

| الملف | الدور |
|---|---|
| `PuzzleQuest_Code/Game/lib/features/worlds/worlds.dart` | Barrel — الاستيراد الوحيد للمدمج |
| `.../worlds/worlds_models.dart` | النماذج + هندسة المسار + لوحات الطقس + بيانات معاينة |
| `.../worlds/journey_map_screen.dart` | الشاشة: هيدر تقدّم، عقد، ورقة تفاصيل، تمرير تلقائي |
| `.../worlds/journey_background.dart` | خلفية Parallax: جبال/سحاب/شمس/قمر/نجوم/مطر خفيف |
| `.../worlds/journey_path_painter.dart` | رسم المسار المتعرّج (شريط ذهبي + متقطع للمقفل) |
| `.../worlds/world_unlock_cinematic.dart` | سينمائية فتح عالم: تكبير + توهج + كونفيتي خفيف |
| `PuzzleQuest_Code/Game/test/worlds_models_test.dart` | اختبارات وحدة (تقدّم/هندسة/طقس/تنسيق) |
| `PuzzleQuest_Code/Game/test/worlds_journey_map_test.dart` | اختبارات ويدجت (نقر/قفل/طقس/سينمائية/تمرير) |
| `docs/20_MEGA_WORLDS_AR.md` | هذا الملف |

لم يُعدَّل: `main.dart`، أي شاشة موجودة، `pubspec.yaml`، أي ملف في
`lib/core|game|screens|widgets`.

## ما تم تنفيذه

- **مسار متعرّج**: `CustomPainter` بمنحنيات Cubic Bezier بين مراكز العقد
  (هندسة نقية في `JourneyPathLayout` قابلة للاختبار). المقاطع المُجتازة
  شريط ذهبي متوهج بنقاط خطوات، والمقاطع نحو المقفل متقطعة باهتة.
- **عقد**: مقفل (قفل رمادي) / حالي (نبض + إطار ذهبي + ▶) / مكتمل (✓) مع
  نجوم 0–3 وكود العرض (`1-6`) وعنوان عربي. بوابات العوالم أكبر مع علم 🚩.
- **Parallax**: طبقات جبال بعيدة/قريبة بقمم ثلجية وسحاب منجرف وأرضية،
  كل طبقة تتحرك بنسبة مختلفة من إزاحة التمرير.
- **طقس/موسم**: `day / sunset / night / rain` — تدرّجات سماء ولوحات كاملة
  (شمس، غروب، قمر ونجوم متلألئة، مطر خفيف رخيص الأداء) + منتقي شرائح.
- **سينمائية فتح عالم**: بوابة تتكبر بـ ElasticOut فوق توهج شعاعي وكونفيتي
  خفيف، عنوان عربي، زر «هيا نستكشف!» و«تخطي»، نقر في أي مكان يتخطى،
  إغلاق تلقائي اختياري، وReduced-Motion = ظهور ثابت بلا كونفيتي.
- **نقر العقدة**: ارتداد (Bounce/Pop) ثم ورقة تفاصيل سفلية: نجوم، أفضل
  وقت، عدد القطع، وزر لعب («العب الآن»/«العب مرة أخرى» — المكتمل يبقى
  قابلًا للإعادة). المقفل يشرح شرط الفتح وزرّه معطّل.
- **تمرير تلقائي** للعقدة الحالية عند الفتح (قفز للبعيد، تحريك للقريب).
- **هيدر تقدّم**: عنوان + عالم + نجوم/أعلام + شريط تقدّم + نسبة مئوية.
- حالة فارغة عربية، Semantics عربية لكل عقدة، RTL قسري داخل الشاشة،
  وبيانات معاينة افتراضية (`journeyPreviewNodes`) للعرض المستقل.

## خطافات المدمج (Integrator Hooks)

```dart
import 'package:puzzlequest_game/features/worlds/worlds.dart';

// 1) ابْنِ العقد من بيانات الخادم (الفتح/النجوم سلطة الخادم — عرض فقط):
final nodes = levels.map((l) => JourneyNodeData(
  id: l.levelId,              // level_006_green_valley كما هو
  titleAr: l.titleAr,
  displayCode: l.displayCode, // 1-6
  state: l.unlocked
      ? (l.completed ? JourneyNodeState.completed : JourneyNodeState.current)
      : JourneyNodeState.locked,
  stars: l.bestStars,         // 0..3 من الخادم
  bestTime: l.bestTime,
  pieces: l.pieces,
  isWorldGate: l.isFirstInWorld,
)).toList();

// 2) اعرض الشاشة واربط الخروج الوحيد للعب:
JourneyMapScreen(
  nodes: nodes,
  worldTitleAr: world.titleAr,
  initialWeather: JourneyWeather.sunset, // أو حسب وقت الجهاز/الموسم
  onPlayNode: (node) => openLevel(node.id),   // ← التوجيه عند المدمج
  onBack: () => Navigator.pop(context),
  onWeatherChanged: (w) => savePref(w.name),  // اختياري
  // 3) سينمائية الفتح: فقط بعد تأكيد الخادم لفتح العالم:
  unlockWorldTitleAr: justUnlockedWorld?.titleAr,
  onUnlockCinematicFinished: () => clearJustUnlockedFlag(),
)
```

ملاحظات ربط:
- لا حاجة لأي اعتماد جديد في `pubspec.yaml` (Flutter Material فقط).
- الخط يرث ثيم التطبيق (Tajawal) تلقائيًا؛ الألوان مطابقة لتوكنز التصميم
  المعتمدة (`0xFF23134A` سطح، `0xFFFFBB31` ذهبي، `0xFF23C41C` أخضر فعل).
- `reducedMotion: null` (الافتراضي) يتبع إعداد المنصة
  (`MediaQuery.disableAnimations`)؛ مرّر قيمة صريحة لفرضها.
- `showWeatherPicker: false` لإخفاء منتقي الطقس إن قاد الطقسَ الموسمُ/الوقت.
- للمعاينة الفورية بلا خادم: `const JourneyMapScreen()` وحده يكفي.

## ثوابت محفوظة

- الفتح/النجوم/العملات سلطة الخادم: الشاشة تعرض ولا تمنح شيئًا؛
  `onPlayNode` نية لعب فقط، والسينمائية عرض بعد تأكيد الخادم.
- المستويات المكتملة قابلة للإعادة («العب مرة أخرى»).
- `world_id`/`level_id`/`display_code` تُمرَّر حرفيًا دون ترجمة.
- لا إعادة تلوين لأي فن Raster معتمد — كل شيء رسم كودي أصلي.

## التحقق والحدود

- لا Flutter/Dart في بيئة العامل: الاختبارات مكتوبة ولم تُشغَّل؛ أُجريت
  فحوص بنيوية فقط (توازن أقواس، مفاتيح اختبار، عدم لمس ملفات موجودة).
  بوابة القبول: `flutter analyze` + `flutter test test/worlds_*` عند المدمج.
- الأداء: المطر/الكونفيتي بأعداد منخفضة وبذور ثابتة؛ الخلفية تُعاد
  رسمها عبر `ValueNotifier` منفصل فلا تُبنى العقد مع كل إطار تمرير.
- لم يُتحقق بصريًا على جهاز؛ يُنصح بلقطة معاينة (`JourneyMapScreen()`
  الافتراضية) قبل الربط بالخادم.
