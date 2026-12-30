# 19 — الشاشة الرئيسية الجديدة (Mega Home)

طلب وليد: «لما افتح ال application كده احس ان لا الدنيا اختلفت».
هذه الموجة تضيف شاشة رئيسية جديدة كلياً كملفات جديدة فقط، دون تعديل أي
ملف قائم. التوصيل الفعلي يقوم به المدمج (integrator) بخطوة واحدة موثقة
أدناه.

## الملفات الجديدة

- `PuzzleQuest_Code/Game/lib/features/home/mega_home.dart` — نقطة الاستيراد.
- `.../mega_home_screen.dart` — `MegaHomeScreen`: التجميع الكامل.
- `.../mega_home_background.dart` — خلفية مرسومة بالكود: تدرج سماء متحرك
  ببطء + توهج شمس + نجوم وامضة + ثلاث طبقات تلال Parallax تتحرك مع
  كاروسيل العوالم.
- `.../mega_home_widgets.dart` — شرائح المحفظة، شريط XP بلمعة متحركة
  (واحتفال «مستوى جديد!» عند `justLeveledUp`)، فقاعة ترحيب نور (تعيد
  استخدام `GuideMascot` القائمة)، زر «العب الآن» النابض، بطاقات مهام
  اليوم، لهب السلسلة المرسوم بالكود، Shimmer للتحميل، وحالة فارغة.
- `.../mega_home_models.dart` — عقود البيانات: `MegaHomePlayer`،
  `MegaHomeWorld`، `MegaHomeDaily`، `MegaHomeEvent`.
- `PuzzleQuest_Code/Game/test/home_mega_home_test.dart` — اختبارات Widget.

## ما تعرضه الشاشة

1. ترويسة: اسم اللاعب + شريحتا عملات/جواهر + مستوى وشريط XP.
2. نور البومة بفقاعة ترحيب عربية تتغير حسب الحالة (لفة مجانية / سلسلة
   أيام / ترحيب عادي)، أو نص يمرره المدمج عبر `greeting`.
3. كاروسيل عوالم (PageView) بتصغير/بهتان للبطاقات الجانبية، حلقة تقدم
   بالنسبة المئوية لكل عالم، قفل + تلميح للعوالم المقفلة، ونقاط مؤشر.
4. زر «العب الآن» كبير نابض مع عنوان فرعي (المرحلة التالية).
5. خانة بانر حدث اختيارية (`event`؛ `null` يخفيها).
6. شبكة «مهام اليوم»: عجلة الحظ (شارة «مجاني»)، تحدي اليوم، المهمات
   (تقدم + شارة «جاهز للاستلام»)، سلسلة الأيام بلهب متحرك.
7. دخول متدرج (Staggered) لكل قسم، Shimmer أثناء `loading`، وحالة
   فارغة ودودة عند غياب العوالم المنشورة مع زر إعادة محاولة اختياري.

كل الحركة تنطفئ إلى تركيبة ثابتة عند `reduceMotion: true` أو عند تفعيل
النظام لتعطيل الحركات (`MediaQuery.disableAnimations`). الاتجاه RTL
افتراضياً وقابل للتمرير عبر `textDirection`. كل الفن مرسوم بالكود —
لا أصول صور ولا شخصيات خارجية. الشاشة لا تمنح عملات أو XP أو مكافآت؛
تعرض حالة المدمج فقط وتبلّغ عن اللمسات (الاقتصاد يبقى خادمياً).

## خطاف الدمج (Integrator Hook)

في `lib/screens/screens.dart` استبدل جسم `_homeScreen()` (الحالة 2)
بـ `MegaHomeScreen` مع إبقاء الغلاف الحالي (البانر السفلي،
`GuideTipTrigger`، شريط التنقل) حوله كما هو. مثال توصيل:

```dart
import '../features/home/mega_home.dart';

// داخل _homeScreen بعد تجهيز ids/data الحالية:
return MegaHomeScreen(
  player: MegaHomePlayer(
    name: s.displayName,
    coins: s.coins,
    gems: s.hints,          // لا توجد جواهر في الاقتصاد الحالي
    level: /* من حمولة اللاعب */, xp: /* ... */, xpForNextLevel: /* ... */,
  ),
  gemLabel: 'تلميحات',
  worlds: [
    for (final id in ids)
      MegaHomeWorld(
        id: id,
        title: _homeWorldTitle(id),
        completedLevels: _progressFor(id, data).completed,
        totalLevels: _progressFor(id, data).total,
        // locked/gradient/icon حسب بيانات العالم المنشور
      ),
  ],
  initialWorldIndex: _homeWorldIndex,
  daily: MegaHomeDaily(
    wheelFreeSpin: /* من استعلام العجلة */,
    dailyChallengeDone: /* من استعلام تحدي اليوم */,
    missionsDone: /* ... */, missionsTotal: /* ... */,
    missionsClaimable: /* eligible && !claimed */,
    streakDays: /* من حمولة اللاعب/المهمات */,
  ),
  event: null, // أو MegaHomeEvent عند وجود حدث فعلي من الخادم
  loading: snapshot.connectionState == ConnectionState.waiting,
  quickPlaySubtitle: 'أكمل: ${_homeWorldTitle(active)}',
  onQuickPlay: () => _openHomeWorldLevels(active),
  onWorldTap: (world) => _openHomeWorldLevels(world.id),
  onWorldChanged: (i) => _onHomeSlide(i, fromPicture: true),
  onWheelTap: () => _navigate(43),
  onDailyChallengeTap: () => _navigate(44),
  onMissionsTap: () => _navigate(8),
  onWalletTap: () => _navigate(41),
  onRetryEmpty: () => setState(() {}),
);
```

ملاحظات للمدمج:

- `level/xp/streakDays/wheelFreeSpin` ليست لها getters جاهزة في
  `session.dart` حالياً؛ تُشتق من حمولة اللاعب/استعلامات العجلة
  والمهمات القائمة، أو تبقى بالقيم الافتراضية الآمنة حتى تتوفر.
- `MegaHomeWorld.previewWorlds` للمعاينة والاختبارات فقط — لا تستخدم
  في الإنتاج.
- تدرجات/أيقونات العوالم افتراضية خضراء؛ مرّر تدرجاً لكل عالم من
  بياناته المنشورة لتمييز الثلج/الصحراء بصرياً.
- لا حاجة لأي تعديل في `pubspec.yaml` أو `main.dart`.

## حدود التحقق

بيئة العمل بلا Flutter/Dart: الاختبارات مكتوبة ولم تُشغّل هنا، ولم
يُتحقق بصرياً على جهاز. يلزم قبل الدمج: `flutter analyze` +
`flutter test test/home_mega_home_test.dart` + معاينة جهاز حقيقي
(خصوصاً تجاوزات التخطيط على الشاشات الصغيرة وحركة الـParallax).
