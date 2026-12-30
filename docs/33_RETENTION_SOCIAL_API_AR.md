# 33 — واجهات الاحتفاظ والتواصل (Retention + Social API)

عامل التقارب 2/5 على قاعدة `cc55b9b`. اكتشاف مهم: **لم تكن هناك
controllers للاحتفاظ/التواصل في الخادم** — واجهات Flutter (docs/24 و25)
كانت عرضًا وcallbacks فقط، وdocs/24 اقترحت endpoints غير موجودة.
لذلك بُنيت الطبقة الخادمية كاملة (config + migration + services +
controllers + routes + tests) بدل توصيل routes بفراغ.

## ما كان موجودًا أصلًا (لم يُكرَّر)

- تحديات الأصدقاء: `social/challenges*` + الأصدقاء/الطلبات/الحضور
  (`FriendsArenaController`) — كما هي.
- هدية العودة (comeback): `GET monetization/state` +
  `POST monetization/comeback/claim` (`Monetization`) — تظهر قراءةً فقط
  داخل `retention/state`، والاستلام يبقى في مكانه.
- الدوري العام الأسبوعي: `leaderboard/weekly` — نقاط الدوري الجديد
  والأصدقاء والنادي من نفس المصدر (أفضل نتيجة موثّقة لكل مرحلة في
  الأسبوع) فلا تتناقض الجداول.

## Routes الجديدة (كلها تحت `api/v1`، `throttle:api`)

قراءات داخل `player`، وكتابات داخل `player + operation`
(Idempotency-Key إلزامي) كما في باقي المشروع:

| Method | Path | ملاحظات |
|---|---|---|
| GET | `retention/state` | سلسلة + comeback + ملخص دوري + موسم |
| POST | `retention/streak/freeze/buy` | شراء تجميد بعملات (سقف مخزون) |
| POST | `retention/streak/freeze/apply` | تغطية أمس فقط عند وجود فجوة |
| POST | `retention/streak/repair` | إصلاح أمس بعملات داخل نافذة ٤٨ ساعة |
| GET | `social/league` | الدوري الأسبوعي (تسوية كسولة عند أول قراءة) |
| GET | `events` | فعاليات حقيقية فقط: موسم/دوري/تحدي يومي |
| GET | `season-pass` | XP مشتق من المحاولات داخل الموسم |
| POST | `season-pass/claim` | `{tier, track: free\|premium}` |
| POST | `season-pass/premium` | شراء المميز بعملات، مرة لكل موسم |
| GET | `social/leaderboard/friends` | أنا + أصدقائي، نقاط الأسبوع |
| GET | `social/gifts` | صندوق الهدايا + `next_gift_at` لكل صديق |
| POST | `social/friends/{id}/gift` | هدية عملات مجانية، cooldown + سقف يومي |
| POST | `social/gifts/{id}/claim` | إضافة ذرّية للمحفظة، مرة واحدة |
| GET | `social/club` / `social/clubs` | ناديّ / نوادٍ قابلة للانضمام |
| POST | `social/club` | إنشاء `{name, emblem?}` |
| POST | `social/club/join` / `leave` | `{club_id}` / مغادرة (نقل ملكية) |
| POST | `social/club/goal/claim` | مكافأة الهدف الأسبوعي مرة لكل عضو |
| GET/POST | `social/share-card` | بياناتي / إنشاء رابط لقطة عام |
| GET | `share/{token}` | عام بـ throttle؛ الرمز نفسه هو الموافقة |

بوابة الأصدقاء/الهدايا/النادي = نفس بوابة FriendsArena (حساب موثّق
غير ضيف). الاحتفاظ/الموسم/الفعاليات/بطاقة المشاركة متاحة للضيف
المؤهّل. كل منح/خصم عبر مرجع محفظة idempotent + قيد DB فريد.

## العميل

`Game/lib/features/social/retention_social_api.dart` (مصدَّر من
`social.dart`): محوّلات نقية من JSON الخادم إلى نماذج
`social_models.dart`/`events_models.dart` + غلاف `RetentionSocialApi`
بنفس المسارات والحمولات. اختبار العقد:
`Game/test/retention_social_api_test.dart`.
**لم يُركَّب بعد في `screens.dart`** (`_megaSocial`/`_megaEvents` ما
زالتا بحالات فارغة صادقة) — التركيب خطوة مضيف منفصلة حتى لا تتعارض
مع عمال التقارب الآخرين على نفس الملف.

## حدود ومخاطر صريحة

- تسوية الدوري كسولة وتقرأ عضوية المستوى وقت التسوية؛ لاعب سوّى
  مبكرًا قد يغيّر مجموعة لاعب سوّى لاحقًا في نفس الأسبوع. الحل
  الكامل: مهمة مجدولة تسوّي كل اللاعبين دفعة واحدة (غير موجودة في
  الاستضافة المشتركة حاليًا).
- الهدايا تُسكّ عند الاستلام (المُرسل لا يدفع)؛ السكّ محدود بـ
  cooldown لكل صديق وسقف إرسال يومي، وكلها قابلة للضبط في
  `config/retention.php`.
- لا عملات مضاعفة ولا سباق ألغاز خادميًا بعد، لذلك لا يُعلن عنهما في
  `events` — لا جدول وهمي.
- migration برقم `2026_12_30_000003`؛ إن سبقها عامل آخر بنفس الرقم
  عند الدمج تُعاد تسميتها.
- الاختبارات مكتوبة ولم تُشغَّل في بيئة العامل (لا PHP/Flutter)؛
  يلزم `php artisan test --filter=RetentionSocialRoutesTest` و
  `flutter test test/retention_social_api_test.dart` عند الدمج/CI.
