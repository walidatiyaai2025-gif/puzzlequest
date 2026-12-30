# 22 — الملف الشخصي والإنجازات والمجموعة (Mega Wave 5/10)

ميزة عرض فقط (Presentation-only) بالعربية RTL، ملفات جديدة فقط تحت
`PuzzleQuest_Code/Game/lib/features/profile/` دون أي تعديل على الشاشات أو
`main.dart` أو `pubspec.yaml`. كل الإطارات والشارات مرسومة بالكود
(`CustomPainter` + أيقونات Material) — لا أصول صور جديدة.

## الملفات

| الملف | المحتوى |
|---|---|
| `profile.dart` | Barrel export لكل الميزة |
| `profile_models.dart` | نماذج بيانات نقية (بدون Flutter): `ProfileData`, `PlayerStats`, `ProfileAchievement`, `CollectionSticker`, `CollectionWorldPage`, `AvatarFrameOption` + حالة الإنجاز المشتقة وتنسيق الأرقام/الوقت |
| `profile_theme.dart` | ألوان مبنية على `PQColors` المعتمدة، ألوان الندرة، تدرّجات الإطارات، ربط `ProfileGlyph` بأيقونات Material |
| `avatar_frame.dart` | `ProfileAvatar`: صورة/أحرف أولى + إطار مرسوم (ذهبي، تاج ملكي، إكليل غار، نيون، قوس قزح، بدون) + حلقة مستوى وشريحة «مستوى N» |
| `frame_picker.dart` | `AvatarFramePicker`: اختيار الإطار، المقفل يظهر بقفل وتلميح فتح |
| `stats_dashboard.dart` | `StatsDashboard`: عدّادات متحركة (ألغاز، نجوم، أفضل وقت، سلسلة أيام، دقة، حل مثالي) تحترم تقليل الحركة |
| `achievements_grid.dart` | `AchievementsGrid` + `BadgeMedallion` + `ProfileProgressBar`: مقفل/قيد التقدم/جاهز للاستلام (توهّج نابض)/تم الاستلام |
| `badge_detail_sheet.dart` | `showBadgeDetailSheet` و`showStickerDetailSheet` |
| `collection_album.dart` | `CollectionAlbum`: صفحات عوالم قابلة للسحب، ملصقات مقفلة كظلال، لمعان ندرة متحرك، شريحة نسخ «×N» |
| `share_card.dart` | `ProfileShareCard` + `captureShareCardPng(GlobalKey)` لالتقاط PNG |
| `profile_screen.dart` | `ProfileScreen`: تجميع كل ما سبق + معاينة بطاقة المشاركة |

اختبارات: `test/profile_models_test.dart` (منطق نقي) و
`test/profile_widgets_test.dart` (ويدجت). لم تُشغَّل محليًا (لا Flutter في بيئة
العامل) — بوابة التحقق هي CI/جهاز حقيقي.

## عقد البيانات (ما يحتاجه المضيف من الخادم)

كل القيم تأتي من المضيف عبر `ProfileData`؛ الميزة لا تجلب ولا تحفظ شيئًا:

- `displayName`, `title` (اللقب المجهّز), `level`, `levelProgress` (0..1)
- `selectedFrame` + قائمة `frames` مع حالة فتح كل إطار وتلميح فتحه
- `stats`: `puzzlesSolved`, `totalStars`, `bestTime`, `streakDays`,
  `accuracy` (0..1), `perfectSolves`
- `achievements[]`: `id`, عنوان/وصف عربي, `glyph`, `rarity`, `progress`,
  `target`, `claimed` (مؤكد من الخادم), `rewardLabel` (نص عرض فقط)
- `collectionPages[]`: لكل عالم `worldId` (بصيغة `green_valley`) واسم عربي
  و`accentSeed` وملصقات (`unlocked`, `copies`, `hint`, `rarity`)

## خطافات التكامل (Hooks)

```dart
import 'package:puzzlequest_game/features/profile/profile.dart';

ProfileScreen(
  data: profileData,               // من API/الجلسة
  avatarImage: avatarProvider,     // اختياري؛ بدونه تظهر الأحرف الأولى
  onFrameSelected: (f) => api.saveFrame(f.style.name),   // حفظ عند الخادم
  onLockedFrameTap: (f) => showHint(f.unlockHint),       // اختياري
  onClaimAchievement: (a) => api.claimAchievement(a.id), // خادمي + idempotent
  onShareCardPng: (bytes) => sharePng(bytes),            // share_plus عند المضيف
)
```

قواعد ثابتة:

- **الاستلام Callback فقط**: زر «استلم» لا يمنح عملات/تلميحات ولا يغيّر
  الحالة محليًا؛ المضيف ينفّذ المطالبة الخادمية (server-authoritative,
  idempotent) ثم يعيد تمرير بيانات محدّثة (`claimed: true`).
- اختيار الإطار لا يُحفظ داخل الميزة؛ المضيف يحفظه ويعيد البناء.
- المشاركة: الميزة تلتقط PNG فقط؛ فتح ورقة المشاركة مسؤولية المضيف.
- نقطة الدخول في التنقّل (زر/تبويب «ملفي») لم تُضف عمدًا — ملفات جديدة فقط،
  والمدمج يصلها بالشاشة الرئيسية.

## حدود معروفة

- لا تحقق Unity/جهاز؛ اللمعان والنبض يحترمان `disableAnimations`.
- الأحرف الأولى الافتراضية أول حرف من الاسم؛ مرّر `avatarInitials` للتحكم.
- أسماء/أوصاف الإنجازات والملصقات تأتي من المحتوى الخادمي بالعربية؛
  `ProfileData.sample()` بيانات معاينة فقط وليست بيانات لاعب حقيقي.
