# 21 — موجة MEGA: عصارة اللعب (Gameplay Juice)

> طبقة مؤثرات بصرية أصلية بالكامل (رسم برمجي `CustomPainter`) فوق لوحة
> اللعب: انفجار جسيمات عند التثبيت، اهتزاز + وميض أحمر عند الخطأ، مسح
> موجي عند اكتمال صف/عمود، عدّاد كومبو ×2..×10، توهّج القطعة الذهبية،
> توتّر المؤقّت في آخر ٣٠ ثانية، احتفال فوز (كونفيتي + نجوم متتابعة +
> عدّ عملات)، لهب السلسلة، وتوهّج اقتراب الاكتمال.
>
> **قاعدة صارمة:** كل ما هنا عرضي فقط. نقاط الكومبو نقاط عرض لا تُرسل
> للخادم ولا تُضاف للعملات، والنجوم/العملات في احتفال الفوز تأتي من
> نتيجة الخادم الموثّقة كما هي. لا أصول جديدة، لا تبعيات جديدة، لا تعديل
> على أي ملف قائم في هذه الموجة.

## الملفات الجديدة (منفصلة تمامًا)

| الملف | المحتوى |
|---|---|
| `PuzzleQuest_Code/Game/lib/features/juice/juice.dart` | تصدير موحّد (barrel) — المدمج يستورد هذا فقط |
| `.../juice/juice_policy.dart` | سياسات نقية قابلة للاختبار: كومبو/نقاط عرض، ميزانيات جسيمات، توتّر، اقتراب اكتمال، لهب، نجوم/عملات |
| `.../juice/juice_events.dart` | أحداث الخطافات (hooks) المختومة `JuiceEvent` مع تنقية المدخلات |
| `.../juice/juice_effects.dart` | ودجت المؤثرات: `SnapBurst`, `WrongFlash`, `JuiceShake`, `SectionSweep`, `GoldenGlow`, `GoldenSparkleBurst`, `TimerTensionVignette`, `TensionPulse`, `NearCompleteGlow`, `ComboMeter`, `StreakFlame` |
| `.../juice/juice_win.dart` | `WinCelebration`, `WinConfetti`, `SequentialStars`, `CoinCountUp` |
| `.../juice/juice_overlay.dart` | `JuiceController` + `JuiceOverlay` |
| `PuzzleQuest_Code/Game/test/juice_policy_test.dart` | اختبارات السياسات النقية |
| `PuzzleQuest_Code/Game/test/juice_widgets_test.dart` | اختبارات الودجت والخطافات |

## التهيئة (مرة واحدة في شاشة اللعب)

```dart
import '../features/juice/juice.dart';

// داخل State الخاص بـ PuzzleGameplay:
final _juice = JuiceController();
ComboState _combo = ComboState.idle;
int _wrongShakeTrigger = 0;

// الجودة من تفضيلات الجلسة القائمة (نفس مصدر مؤثرات الحياة):
LifeQuality get _juiceQuality => lifeQualityOf(
      context,
      lifeEffectsEnabled: widget.session.lifeEffectsEnabled,
      reduceMotion: widget.session.reduceMotion,
      lowEndMode: widget.session.lowEndMode,
    );

// في build: أعلى ابن داخل Stack اللوحة (نفس مكان StarBurst الحالي)،
// ولفّ اللوحة بـ JuiceShake + NearCompleteGlow:
JuiceShake(
  trigger: _wrongShakeTrigger,
  quality: _juiceQuality,
  child: NearCompleteGlow(
    placed: _journal!.placed.length,
    total: _manifest!.pieces.length,
    quality: _juiceQuality,
    child: boardStack, // يحتوي Positioned.fill(JuiceOverlay(...))
  ),
)

// داخل Stack اللوحة، فوق كل شيء:
Positioned.fill(
  child: JuiceOverlay(controller: _juice, quality: _juiceQuality),
),
Positioned.fill(
  child: TimerTensionVignette(
    remainingMs: _remaining,
    limitMs: _limitMs,
    quality: _juiceQuality,
  ),
),

// في HUD (بجانب المؤقّت):
ComboMeter(
  state: _combo,
  quality: _juiceQuality,
  onExpired: () => setState(() => _combo = ComboState.idle),
),
StreakFlame(streak: _combo.chain, quality: _juiceQuality),
TensionPulse(
  remainingMs: _remaining,
  limitMs: _limitMs,
  quality: _juiceQuality,
  child: timerText,
),

// في dispose:
_juice.dispose();
```

ملاحظات تهيئة:

- حدّث `_juice.quality = _juiceQuality;` عند تغيّر التفضيلات (مثلًا في
  `build` أو مستمع الجلسة) حتى يعمل سقف التزامن بالجودة الصحيحة.
- عند الإيقاف المؤقت/إعادة البدء/المغادرة: `_juice.clear();` وصفّر
  `_combo` حتى لا تعبر مؤثرات من محاولة لأخرى.
- الإحداثيات فضاء `Alignment` ‏(-1..1) مثل انفجار النجوم الحالي:
  `juiceAlignmentAxis(piece.anchor[0], manifest.boardSize)`.

## نقاط الخطافات الدقيقة (أين تُطلق كل حدث)

### 1) `onSnap` — قطعة صحيحة ثُبّتت

في `_acceptPiece` داخل `lib/game/gameplay.dart`، **بعد** نجاح
`_journal!.add(piece)` و`_board!.place(piece)` (أي بعد التثبيت الدائم،
لا عند مجرد الاقتراب)، بجانب استدعاء `PlacementFeedback.standard.correct`
الحالي:

```dart
final snap = comboOnSnap(_combo, nowMs: _activeMs, golden: isGolden);
setState(() => _combo = snap.state);
final ax = juiceAlignmentAxis(piece.anchor[0], manifest.boardSize);
final ay = juiceAlignmentAxis(piece.anchor[1], manifest.boardSize);
_juice.onSnap(
  alignmentX: ax, alignmentY: ay,
  golden: isGolden,
  comboMultiplier: snap.multiplierApplied,
  points: snap.points,
);
if (snap.chainContinued) {
  _juice.onCombo(multiplier: snap.multiplierApplied, chain: snap.state.chain);
}
if (isGolden) _juice.onGolden(alignmentX: ax, alignmentY: ay);
```

- `isGolden`: لا توجد قطع ذهبية في اللعبة حاليًا؛ مرّر `false` حتى
  تُعرَّف القطعة الذهبية في بيانات المستوى. `GoldenGlow` يُلفّ حول
  القطعة الذهبية في الدرج/اللوحة عندما توجد.
- في التحديات التنافسية (`_challenge`) أبقِ الحارس الحالي نفسه
  (`!_challenge`) على الأقل لمؤثرات التوتّر/الكومبو، اتساقًا مع وميض
  اللوحة الحالي وعدالة المنافسة.

### 2) `onWrong` — إسقاط خارج عتبة التثبيت

في فرع الرفض نفسه داخل `_acceptPiece`
(`(candidate - expected).distance > manifest.threshold`)، بجانب صوت/
اهتزاز الخطأ الحاليين:

```dart
setState(() {
  _combo = comboOnWrong(_combo, nowMs: _activeMs);
  _wrongShakeTrigger++;
});
_juice.onWrong();
```

الخطأ ينصّف سلسلة الكومبو (تقريبًا لأسفل) بدل مسحها — أرحم باللاعبين
الصغار وما زال مكلفًا عند المضاعفات العالية.

### 3) `onSectionComplete` — اكتمال صف/عمود

حيث يُحسب `sectionComplete` حاليًا من `completesRowOrColumn` ويُطلق
`_starBurstTrigger++`. يمكن إبقاء انفجار النجوم الحالي وإضافة المسح،
أو استبداله بالمسح (الأخف بصريًا عند التكرار):

```dart
if (sectionComplete) {
  _juice.onSectionComplete(
    alignmentX: ax, alignmentY: ay,
    isRow: /* هل اكتمل صف أم عمود؟ */,
    lineIndex: /* رقم الصف/العمود */,
    gridSize: gridSize,
  );
}
```

`completesRowOrColumn` الحالية تُرجع `bool` فقط؛ إن لم يميّز المدمج
الصف من العمود مرّر `lineIndex: null` فيعمل المسح الموجي وحده دون
تمييز خط. اتجاه المسح يتبع `Directionality` (RTL: من اليمين لليسار).

### 4) `onCombo` — ارتفع المضاعف

كما في مقطع `onSnap` أعلاه (`snap.chainContinued`). عدّاد الكومبو
نفسه ودجت دائم في HUD يُغذّى بـ `_combo`؛ الحدث يضيف نبضة جسيمات عند
مرساة HUD. نافذة الاضمحلال: ٦ ثوانٍ عند ×1 تنقص ٣٥٠ms لكل مستوى حتى
أرضية ٢٫٨٥ ثانية عند ×10. الألوان تتصاعد: أخضر ×2، ذهبي ×4، برتقالي
×6، وردي/أحمر ×8، ماجنتا ×10، مع ملصقات عربية (كومبو!/مذهل!/رائع!/
ناري!/أسطوري!).

### 5) `onStreak` — ارتفعت درجة السلسلة

عندما تتجاوز سلسلة القطع الصحيحة المتتالية (أو أيام السلسلة اليومية)
عتبة درجة جديدة (3/5/8/12 — انظر `juiceStreakFlameTier`):

```dart
if (juiceStreakFlameTier(_combo.chain) >
    juiceStreakFlameTier(previousChain)) {
  _juice.onStreak(streak: _combo.chain);
}
```

`StreakFlame` الدائم في HUD يُغذّى بنفس الرقم.

### 6) `onWin` — فوز موثّق من الخادم فقط

**لا** تُطلق من `_remainingPieces.isEmpty` المحلي. تُطلق من معالج
النتيجة الموثّقة (`_handleServerEvents` عند `state == 'completed'`،
نفس مصدر `_analyticsComplete`) بقيم الخادم:

```dart
_juice.onWin(stars: serverStars, coins: serverCoins);
```

وفي حوار الفوز:

```dart
WinCelebration(
  stars: serverStars,   // تقييم الخادم 0..3
  coins: serverCoins,   // عملات الخادم الممنوحة
  quality: _juiceQuality,
)
```

كونفيتي + نجوم تظهر متتابعة (٠٫٠٨/٠٫٣٠/٠٫٥٢ من المدة) + عدّ عملات
يبدأ بعد هبوط النجوم. عند غياب عملات/نجوم من الخادم مرّر 0 — يُعرض
بشكل سليم دون اختراع مكافأة.

### 7) مؤثرات مستمرة (بلا حدث)

| الودجت | التغذية | السلوك |
|---|---|---|
| `TimerTensionVignette` | `_remaining`, `_limitMs` | فينييت نبض قلب آخر ٣٠ث (تحذير) / ١٥ث (حرج)؛ مخفي فوق ذلك أو بلا حد زمني |
| `TensionPulse` | نفسها حول نص المؤقّت | تكبير نبضي +٤٪/+٧٪ |
| `NearCompleteGlow` | `placed`, `total` | توهّج ذهبي متنفس من ٨٠٪، كامل عند ≤٣ قطع متبقية، ينطفئ عند الاكتمال |
| `GoldenGlow` | حول قطعة ذهبية | نبض حدود/ظل ذهبي + بريق مداري |
| `ComboMeter` / `StreakFlame` | `_combo` / السلسلة | HUD دائم |

## الجودة والحركة المخفّضة والأجهزة الضعيفة

تُعاد استخدام `LifeQuality` القائمة (`full/lite/still/off`) من
`core/life_motion_policy.dart` — لا نظام جودة موازٍ.

| الجودة | الجسيمات | الحركة |
|---|---|---|
| `full` | كاملة (تثبيت ٢٦، مسح ٤٠، ذهبي ١٨، كونفيتي ١٤٠) | كل شيء |
| `lite` (جهاز ضعيف) | ~٤٠٪، سقف تزامن ٣ بدل ٦ | كل شيء أخف وأقصر قليلًا |
| `still` (تقليل حركة/إيقاف أنيميشن النظام) | صفر جسيمات متحركة | إطار ثابت واحد (حلقة/توهّج/نجوم وعملات نهائية فورًا)، بلا أي ticker؛ المعلومات (كومبو، نجوم، عملات) تبقى ظاهرة |
| `off` | صفر | لا شيء يُرسم؛ `emit` يُرجع `false` |

- كل طبقات التراكب `IgnorePointer` ولا تغيّر حجم التخطيط؛ السحب يمر
  خلالها.
- كل رسّام داخل `RepaintBoundary` فلا يُعاد رسم اللوحة تحت الانفجار.
- حقول الجسيمات حتمية ببذرة مشتقة من الحدث: نفس التثبيت ينفجر بنفس
  الشكل، ولا إعادة خلط عند إعادة البناء.
- عند بلوغ سقف التزامن تُسقط أقدم المؤثرات غير الفوز أولًا؛ كونفيتي
  الفوز لا يُسقط أبدًا لصالح انفجار عادي.

## حدود معروفة / ما لم يُتحقق

- **لم تُجمَّع ولم تُشغَّل الاختبارات محليًا**: لا يوجد Flutter/Dart في
  بيئة العامل. الاختبارات مكتوبة وتحتاج تشغيل CI/جهاز حقيقي قبل الدمج.
- لا قطع ذهبية في بيانات اللعبة بعد؛ `GoldenGlow`/حدث الذهبي جاهزان
  بانتظار تعريف القطعة الذهبية في المستوى/الخادم.
- `completesRowOrColumn` لا يميّز صفًا من عمود؛ تمييز الخط الدقيق
  يحتاج حسابًا إضافيًا صغيرًا عند المدمج أو الاكتفاء بالمسح.
- نقاط الكومبو عرضية فقط؛ أي تحويلها لمكافأة حقيقية قرار منتج/خادم
  خارج هذه الموجة ويجب أن يبقى خادمي السلطة.
- الاهتزاز/الصوت يبقيان مسؤولية `PlacementFeedback` الحالي؛ هذه
  الطبقة بصرية فقط ولا تلمس `audio_service`.
