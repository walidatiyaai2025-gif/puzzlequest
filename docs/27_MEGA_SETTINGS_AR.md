# 27 — الإعدادات وإمكانية الوصول والأداء (Mega Wave 10)

إعادة تصميم شاشة الإعدادات + إمكانية وصول + حرّاس أداء، في ملفات جديدة فقط
دون لمس أي شاشة أو ملف قائم. التكامل (ربط الشاشة بالتنقّل) خطوة منفصلة
يقوم بها المدمج عبر الخطافات الموثقة أدناه.

## الملفات الجديدة

كلها تحت `PuzzleQuest_Code/Game/lib/features/settings/`:

| الملف | المحتوى |
|---|---|
| `settings.dart` | Barrel exports |
| `settings_keys.dart` | مفاتيح SharedPreferences القانونية |
| `settings_state.dart` | حالة غير قابلة للتعديل + enums (جودة الرسوم، اللغة، قوة الاهتزاز) + تسلسل |
| `settings_store.dart` | `PqSettingsController` (ChangeNotifier) + مخزن SharedPreferences |
| `performance_policy.dart` | سياسة أداء نقية: ميزانية إطار/جسيمات/كاش صور |
| `accessibility.dart` | علامات عمى الألوان، حجم الخط، تباين WCAG (نقي) |
| `accessibility_widgets.dart` | رسم الأشكال + دليل العلامات + معاينة الخط |
| `offline_banner.dart` | شريط عدم الاتصال + مؤشر الإجراءات المعلّقة |
| `settings_screen.dart` | الشاشة المعاد تصميمها (أقسام، RTL عربي) |

اختبارات: `test/settings_policy_test.dart`، `test/settings_store_test.dart`،
`test/settings_screen_test.dart`.

## أقسام الشاشة

1. **الصوت والاهتزاز**: مفتاح + منزلق للموسيقى، مفتاح + منزلق للمؤثرات،
   مفتاح اهتزاز + منزلق قوة الاهتزاز (مع معاينة اهتزاز فورية عند الإفلات).
2. **الرسوم والأداء**: جودة منخفضة/متوسطة/عالية (SegmentedButton) مع شرح
   أثرها، ومفتاح حيوية القرية.
3. **اللغة والإشعارات**: عربي/English (ينعكس اتجاه RTL فورًا)، إشعارات،
   المرشد نور.
4. **إمكانية الوصول**: منزلق حجم خط 85%–160% مع معاينة حيّة، علامات أشكال
   على القطع + دليل أشكال (دائرة/مثلث/مربع/معيّن/صليب/نجمة/سداسي/قلب)،
   تقليل الحركة، تباين عالٍ.
5. **الحساب والخصوصية**: بطاقة الحساب، الخصوصية والأمان، تحليلات اللعب.
6. **التخزين**: مسح ذاكرة التخزين المؤقت (بتأكيد)، استعادة الافتراضي.
7. **شريط عدم الاتصال** أعلى الشاشة عند انقطاع الاتصال، مع مؤشر
   «N إجراء بانتظار المزامنة» وزر إعادة محاولة.

## مفاتيح التخزين (SharedPreferences)

المفاتيح «القائمة» تُقرأ/تُكتب أصلًا في `lib/core/session.dart` وأُعيد
استخدامها حرفيًا حتى لا تتعارض الشاشة الجديدة مع الجلسة القديمة:

| المفتاح | النوع | الافتراضي | الحالة |
|---|---|---|---|
| `puzzlequest.arabic` | bool | true | قائم |
| `puzzlequest.reduce_motion` | bool | false | قائم |
| `puzzlequest.sound_enabled` | bool | true | قائم (كتم المؤثرات) |
| `puzzlequest.music_enabled` | bool | true | قائم |
| `puzzlequest.music_volume` | double 0..1 | 0.7 | قائم |
| `puzzlequest.sfx_volume` | double 0..1 | 0.9 | قائم |
| `puzzlequest.haptics_enabled` | bool | true | قائم |
| `puzzlequest.life_effects_enabled` | bool | true | قائم |
| `puzzlequest.low_end_mode` | bool | false | قائم (مرآة: جودة منخفضة ⇒ true) |
| `puzzlequest.guide_enabled` | bool | true | قائم |
| `puzzlequest.analytics_enabled` | bool | true | قائم |
| `puzzlequest.haptics_intensity` | double 0..1 | 0.6 | **جديد** |
| `puzzlequest.graphics_quality` | String `low`/`medium`/`high` | `medium` | **جديد** |
| `puzzlequest.font_scale` | double 0.85..1.6 | 1.0 | **جديد** |
| `puzzlequest.colorblind_markers` | bool | false | **جديد** |
| `puzzlequest.high_contrast` | bool | false | **جديد** |
| `puzzlequest.notifications_enabled` | bool | true | **جديد** (تفضيل اللاعب؛ إذن النظام يبقى في push_service) |

عند الترقية: غياب `graphics_quality` مع `low_end_mode=true` ⇒ جودة منخفضة.
سحب المنزلقات يكتب مرة واحدة عند الإفلات (`persist: false` أثناء السحب)،
نفس اصطلاح `Session.setMusicVolume`.

### مواءمة الاهتزاز مع Worker 1

- مفتاح التشغيل: **`puzzlequest.haptics_enabled`** (bool، افتراضي true) —
  القائم أصلًا في الجلسة؛ عند false لا يُطلق أي اهتزاز.
- مفتاح القوة: **`puzzlequest.haptics_intensity`** (double 0..1، افتراضي
  0.6) — جديد في هذه الموجة.
- التحويل: `PqHapticsTier.fromIntensity(v)`: أقل من 0.34 ⇒ `light`
  (lightImpact/selectionClick)، حتى 0.67 ⇒ `medium` (mediumImpact)،
  أعلى ⇒ `strong` (heavyImpact). نقاط النداء في gameplay/life_effects
  تقرأ المفتاحين معًا.

## حرّاس الأداء (سياسة نقية، بلا Flutter)

`pqBudgetFor(quality, {lowMemory})`:

| | منخفضة | متوسطة | عالية |
|---|---|---|---|
| FPS مستهدف | 30 | 60 | 60 |
| جسيمات/انفجار | 12 | 36 | 80 |
| جسيمات متزامنة | 40 | 140 | 320 |
| حركات محيطة متزامنة | 2 | 6 | 12 |
| طبقات بارالاكس | 1 | 2 | 3 |
| Blur | لا | لا | نعم |
| مقياس الخامات | 0.6 | 0.85 | 1.0 |

- `clampParticles(requested, reducedMotion:)` — تقليل الحركة ⇒ صفر دائمًا.
- `PqFrameBudget.classify/missRate` + `pqSuggestedQuality`: اقتراح خفض
  درجة واحدة عند تجاوز 35% من الإطارات للميزانية (≥30 إطارًا)؛ لا يقترح
  رفعًا أبدًا ولا ينزل تحت «منخفضة» — القرار النهائي للاعب.
- `PqImageCachePolicy.forQuality(quality, {deviceMemoryMb})`: 32/64/128MB
  و60/120/220 عنصرًا، بسقف ⅛ ذاكرة الجهاز وحدّين 24–192MB.
- `lowMemory: true` يُنحّف الدرجة خطوة دون تغيير اختيار اللاعب المحفوظ.

## خطافات التكامل (للمدمج — لم تُنفذ هنا التزامًا بالفصل)

1. **التنقّل**: استبدال `_profileSettings` في `screens.dart` بـ
   `PqSettingsScreen(controller: ..., onAccountTap: () => _navigate(26),
   onPrivacyTap: () => _navigate(28), ...)` أو إضافة مسار جديد.
2. **المزامنة مع Session**: مرّر `onChanged` إلى `PqSettingsController`
   ليعكس القيم في `Session` (الصوت/الموسيقى/اللغة/تقليل الحركة/التحليلات)
   أو اجعل Session تقرأ المفاتيح نفسها عند الإقلاع (تفعل أصلًا للقائمة).
3. **حجم الخط**: لفّ التطبيق بـ MediaQuery يضبط
   `textScaler: TextScaler.linear(pqEffectiveTextScale(platformScale: ...,
   fontScale: state.fontScale))`.
4. **كاش الصور**: عند الإقلاع/تغيّر الجودة طبّق
   `PqImageCachePolicy` على `PaintingBinding.instance.imageCache`
   (`maximumSizeBytes`/`maximumSize`).
5. **الجسيمات**: في `life_effects.dart` حدّد أعداد الانفجار بـ
   `budget.clampParticles(n, reducedMotion: state.reducedMotion)`.
6. **علامات القطع**: في gameplay، عند `colorblindMarkers` اختم كل قطعة
   بـ `PqPieceMarkerView(marker: pqMarkerForSlot(colorSlot), ...)`؛ ترتيب
   الأشكال ثابت للأبد (يُضاف ولا يُعاد ترتيبه).
7. **عدم الاتصال**: مرّر `offline: session.offline` وعدد المعلّق من
   offline journal/analytics queue إلى `queuedActions`، و`onRetryConnection`
   إلى فحص الحالة؛ يمكن إعادة استخدام `PqOfflineBanner` في الرئيسية أيضًا.
8. **مسح الكاش**: `onClearCache` يحذف المحتوى المنزّل/الكاش فقط — ممنوع
   لمس الحساب أو التقدّم أو الإعدادات أو الجوائز (سلطة الخادم).
9. **الإشعارات**: `onNotificationsChanged` يطلب/يلغي إذن النظام عبر
   push_service؛ المفتاح المحفوظ تفضيل لاعب فقط.
10. **التباين العالي**: الشاشة تطبّقه داخليًا؛ تعميمه على بقية الشاشات
    عبر `pqBestForeground`/`pqPassesWcagAa` خطوة لاحقة.

## حدود صريحة

- لا تعديل على أي ملف قائم: الشاشة غير مربوطة بالتنقّل بعد، وعلامات
  القطع غير مختومة في gameplay بعد، وميزانيات الأداء غير مطبّقة على
  life_effects بعد — كلها خطافات موثقة أعلاه.
- الإعدادات عرضية فقط: لا تؤثر في النقاط أو المكافآت أو حالة الخادم.
- لم يُشغَّل Flutter/Dart محليًا (غير متاح في بيئة العامل)؛ الاختبارات
  مكتوبة وتحتاج تشغيل CI/جهاز للتحقق الفعلي.
