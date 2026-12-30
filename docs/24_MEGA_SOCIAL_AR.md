# 24 — مركز التواصل الاجتماعي (MEGA wave 7/10)

شاشة اجتماعية عربية RTL كاملة الواجهة: أصدقاء، هدايا، تحديات، نادٍ،
دوري. **واجهة وcallbacks فقط** — لا اتصال بالخادم، لا منح محلي، لا
تعديل على أي شاشة أو ملف قائم في هذه الموجة.

## الملفات (جديدة فقط)

كلها تحت `PuzzleQuest_Code/Game/lib/features/social/`:

| الملف | المحتوى |
|---|---|
| `social.dart` | نقطة استيراد واحدة (barrel) |
| `social_models.dart` | النماذج + `SocialCallbacks` + منطق نقي (cooldown، مناطق الدوري، شارات، أرقام عربية) |
| `social_hub_screen.dart` | `SocialHubScreen` — خمسة تبويبات مع شارات عددية وزر تحديث |
| `social_friends_tab.dart` | قائمة الأصدقاء: نقطة اتصال، مستوى، زر هدية بعدّاد cooldown، زر تحدٍّ، دعوة |
| `social_gifts_tab.dart` | صندوق الهدايا مع حركة استلام (نبض/قفزة) لا تكتمل إلا بتأكيد الخادم |
| `social_challenges_tab.dart` | واردة (قبول/رفض)، جارية/صادرة، نتائج سباقات بشريط نقاط متحرك |
| `social_club_tab.dart` | بطاقة النادي، هدف أسبوعي بشريط تقدّم متحرك، أعضاء مرتّبون بالميداليات |
| `social_league_tab.dart` | جدول دوري بمناطق صعود/أمان/هبوط، أسهم تغيّر مركز متحركة، صف اللاعب مثبّت أسفل الشاشة |
| `social_shared.dart` | صورة رمزية بالأحرف + نقطة اتصال، بطاقة، شارة مستوى، حالة فارغة مع نور |

اختبارات: `PuzzleQuest_Code/Game/test/social_models_test.dart` و
`test/social_hub_widget_test.dart`.

## عقد البيانات (constructor)

`SocialHubScreen` يستقبل كل شيء من المضيف مع قيم افتراضية فارغة،
فيعمل فورًا بحالات فارغة مع نور قبل توفّر الخادم:

```dart
import 'package:puzzlequest_game/features/social/social.dart';

SocialHubScreen(
  friends: [SocialFriend(id: '…', name: 'سارة', level: 12,
      isOnline: true, nextGiftAt: DateTime.parse('…'))],
  gifts: [SocialGift(id: '…', senderName: 'ليلى',
      kind: SocialGiftKind.coins, amountLabel: '٥٠ عملة')],
  challenges: [SocialChallenge(id: '…', opponentName: 'عمر',
      direction: SocialChallengeDirection.incoming)],
  club: SocialClub(id: '…', name: 'نادي النجوم', members: […],
      weeklyGoalPoints: 1000, weeklyEarnedPoints: 750),
  leagueEntries: [SocialLeagueEntry(id: '…', name: 'أنا', rank: 8,
      points: 900, previousRank: 11, isMe: true)],
  leagueConfig: SocialLeagueConfig(leagueName: 'الدوري الذهبي',
      promotionCount: 3, demotionCount: 3),
  callbacks: SocialCallbacks(
    onSendGift: (friend) async => /* POST … */ true,
    onClaimGift: (gift) async => /* POST … */ true,
    onAcceptChallenge: (c) async => true,
    onDeclineChallenge: (c) async => true,
    onChallengeFriend: (friend) { /* تنقّل */ },
    onInviteFriend: () { /* مشاركة رابط */ },
    onOpenClub: () { /* صفحة نادٍ/بحث */ },
    onRefresh: () async { /* إعادة تحميل */ },
  ),
)
```

قواعد العقد:

- كل إجراء يغيّر الحالة يعيد `Future<bool>`: `true` = أكّد الخادم.
  الواجهة لا تُظهر «أُرسلت/تم الاستلام/قبلت» قبل التأكيد، وعند
  `false` أو استثناء تعود كما كانت مع تنبيه عربي.
- callback فارغ (`null`) = الزر معطّل بصريًا. لا تنفيذ وهمي أبدًا.
- المبالغ/النقاط/النصوص الجاهزة (`amountLabel`، `stakeLabel`،
  `lastSeenLabel`…) تأتي من الخادم/المضيف؛ الواجهة لا تحسب مكافأة.
- `now` قابل للحقن لعدّادات cooldown (افتراضيًا وقت الجهاز).
- `quality` (`LifeQuality`) يتحكم بالحركة: `still/off` يوقف الحركات
  (احترام تقليل الحركة)، ونور تظهر في كل الحالات الفارغة.

## خطافات التركيب المطلوبة من المضيف (خارج هذه الموجة)

1. مسار/زر يفتح `SocialHubScreen` (مثلًا من الشاشة الرئيسية أو شريط
   التنقّل) — لم يُمسّ `main.dart` ولا أي شاشة قائمة عمدًا.
2. طبقة بيانات تحوّل ردود الخادم إلى نماذج `social_models.dart`
   وتعيد بناء الشاشة بعد كل إجراء مؤكد (أو تستدعي `onRefresh`).
3. `onChallengeFriend` يفتح تدفّق إنشاء التحدي/اختيار المراحل،
   و`onInviteFriend` يفتح مشاركة رابط الدعوة، و`onOpenClub` يفتح
   صفحة النادي الكاملة أو البحث عن نادٍ.
4. شارة المركز على زر الفتح يمكن حسابها بـ `socialBadgeCount(...)`.

## واجهات خادم مطلوبة (غير موجودة بعد — للباك إند)

كلها يجب أن تكون server-authoritative وidempotent (مفتاح عدم تكرار
لكل إجراء) كما في باقي المشروع:

| الحاجة | اقتراح |
|---|---|
| قائمة الأصدقاء + حالة الاتصال + `next_gift_at` | `GET social/friends` |
| إرسال هدية (يبدأ cooldown على الخادم) | `POST social/friends/{id}/gift` |
| صندوق الهدايا الواردة | `GET social/gifts` |
| استلام هدية (إضافة للمحفظة/المخزون ذرّيًا) | `POST social/gifts/{id}/claim` |
| التحديات الواردة/الصادرة/المنتهية ونتائجها | `GET social/challenges` |
| قبول/رفض تحدٍّ وإنشاء تحدٍّ جديد | `POST social/challenges/{id}/accept|decline`، `POST social/challenges` |
| نادي اللاعب: أعضاء، هدف أسبوعي وتقدّمه | `GET social/club` |
| جدول الدوري: ترتيب، نقاط، مركز سابق، مناطق صعود/هبوط، نهاية الأسبوع | `GET social/league` |

ملاحظات للباك إند: حالة «متصل الآن» تحتاج heartbeat/آخر ظهور؛
حسم نتائج السباقات ومكافآتها على الخادم فقط؛ صعود/هبوط الدوري
ومكافأة هدف النادي تُمنح من الخادم في نهاية الأسبوع لا من العميل.

## حدود هذه الموجة

- لا بحث عن أصدقاء/نوادٍ، لا محادثة، لا إشعارات فورية داخل الشاشة.
- الصور الرمزية أحرف مرسومة بالكود (لا أصول صور ولا روابط خارجية).
- عدّاد cooldown يُعرض عند البناء ولا يتحدّث كل ثانية (يُحدَّث مع
  إعادة البناء/`onRefresh`) حتى لا نضيف مؤقّتات دائمة.
- الاختبارات مكتوبة لكن لم تُشغَّل هنا (لا Flutter/Dart في بيئة
  العامل)؛ يلزم تشغيل `flutter test test/social_models_test.dart
  test/social_hub_widget_test.dart` و`flutter analyze` عند الدمج.
