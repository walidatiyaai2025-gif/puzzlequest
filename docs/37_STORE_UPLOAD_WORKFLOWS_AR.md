# 37 — وركفلوز الرفع على المتاجر (Play + TestFlight) — PuzzleQuest

> طلب وليد: «تمام يلا ظبطها وشغل وركفلوز الرفع عالاستورز».
> الملفان جاهزان في الشجرة، لكن **تشغيلهما فعليًا يحتاج خطوات مالك**
> أدناه — أهمها أن دفع ملفات `.github/workflows/` يحتاج حساب/توكن
> مالك بصلاحية `workflow`؛ التوكن المتاح للوكيل لا يملكها، لذلك
> **الوكيل لم يدفع شيئًا إلى GitHub ولم يشغّل أي workflow**.
> لا قيم أسرار في هذا الملف ولا في الـ workflows — أسماء فقط.

## 1) الملفات

| الملف | الوظيفة |
|---|---|
| `.github/workflows/puzzlequest-play-aab.yml` (موجود سابقًا) | بناء AAB موقعة + تخصيص/حجز `versionCode` (أرضية 30، الرقم 29 مستخدم وممنوع تكراره) + وسم `play-aab-code-N` |
| `.github/workflows/puzzlequest-play-upload.yml` (جديد) | رفع نفس الـ artifact الموقع إلى Google Play — مسار داخلي أولًا |
| `.github/workflows/puzzlequest-ios-testflight.yml` (جديد) | بناء IPA موقعة (توقيع يدوي من الأسرار) ورفعها إلى TestFlight |
| `PuzzleQuest_Code/Game/release/whatsnew/whatsnew-ar` + `whatsnew-en-US` | ملاحظات إصدار Play بالعربية والإنجليزية (≤ 500 حرف لكل لغة) |
| `PuzzleQuest_Code/Game/release/testflight/what-to-test-ar.txt` + `what-to-test-en.txt` | ملاحظات «ما المطلوب اختباره» لـ TestFlight بالعربية والإنجليزية |

قواعد مشتركة: تشغيل يدوي فقط (`workflow_dispatch`)، من فرع `main`
فقط، بـ `expected_sha` كامل (40 حرفًا) مطابق للـ SHA المراجَع،
و`validate_only=true` افتراضيًا (تحقق كامل دون رفع) — أول تشغيل
دائمًا تحقق، ثم إعادة التشغيل بـ `false` للرفع الفعلي.

## 2) Google Play — الترتيب

1. شغّل `puzzlequest-play-aab.yml` على `main` بالـ SHA المدمج
   المختبَر؛ اترك `version_name`/`version_code` فارغين ليخصص
   المخصص تلقائيًا فوق الأرضية 30 وكل وسوم `play-aab-code-N`
   (الرقم 29 محظور في المخصص وفي وركفلو الرفع معًا).
2. شغّل `puzzlequest-play-upload.yml` بـ `expected_sha` نفسه و
   `source_run_id` = رقم تشغيل البناء الناجح، و`track=internal`
   (الافتراضي) و`validate_only=true` أولًا.
   الوركفلو يتحقق: التشغيل المصدر هو وركفلو البناء وناجح وعلى نفس
   الـ SHA، بصمة SHA-256، توقيع AAB (`jar verified`)،
   `versionCode ≥ 30 ≠ 29`، ووجود وسم الحجز `play-aab-code-N`،
   وملاحظات الإصدار AR/EN.
3. أعد التشغيل بـ `validate_only=false` للرفع إلى المسار الداخلي.
4. اختبر النسخة المرفوعة نفسها من Play على جهاز (قائمة docs/34)،
   ثم رقِّها من Play Console: داخلي ← مغلق ← إنتاج تدريجي.
   `track=production` من الوركفلو يتطلب أيضًا
   `confirm_production=true` صراحة — المسار الداخلي أولًا دائمًا.
5. لو رفض Play الرقم لوجود رفع خارجي أعلى: ارفع الأرضية في
   `release/play-store-version.json` قبل أي بناء جديد (docs/09 §3).

### أسرار Play (أسماء فقط — بيئة `play-production`)

- الموجودة لبناء AAB: `ANDROID_KEYSTORE_BASE64`،
  `ANDROID_KEYSTORE_PASSWORD`، `ANDROID_KEY_ALIAS`،
  `ANDROID_KEY_PASSWORD`، `META_APP_ID`، `META_CLIENT_TOKEN`
  (واختياريًا `PUZZLEQUEST_GOOGLE_SERVICES_JSON_BASE64`).
- الجديد للرفع: `PLAY_SERVICE_ACCOUNT_JSON` — JSON حساب خدمة
  Google Cloud مرتبط بـ Play Console بصلاحية إصدار على
  `com.puzzlequest50sols.com` (Play Console ← Users and permissions
  ← دعوة حساب الخدمة ومنحه Release). يُحفظ في GitHub Secrets فقط.

## 3) iOS — TestFlight

1. بوابات docs/36 §4 قبل اختبار خارجي: AdMob iOS حقيقي بدل
   التجريبي في `Info.plist`، `GoogleService-Info.plist` محدّث
   لنفس Bundle ID، حساب Apple Developer وفريق وApp ID بقدرة Push.
2. شغّل `puzzlequest-ios-testflight.yml` على `main` بـ
   `expected_sha` و`build_number ≥ 36` (أعلى من 35، وأعلى من آخر
   رفع TestFlight لنفس الإصدار) و`validate_only=true` أولًا:
   أرشفة موقعة + تصدير IPA + تحقق `altool --validate-app` دون رفع.
3. أعد التشغيل بـ `validate_only=false` للرفع إلى TestFlight،
   ثم في App Store Connect: انتظر المعالجة، عيّن **المجموعة
   الداخلية أولًا**، والصق ملاحظات What-to-Test من
   `release/testflight/` (AR/EN) — الرفع عبر altool لا يضبط
   الملاحظات تلقائيًا. الإرسال لمراجعة App Store خطوة مالك لاحقة.

### أسرار iOS (أسماء فقط — بيئة `ios-testflight`)

- `APPLE_TEAM_ID` — معرّف فريق Apple Developer.
- `IOS_DISTRIBUTION_CERTIFICATE_P12_BASE64` — شهادة Apple
  Distribution بصيغة `.p12` مشفرة Base64.
- `IOS_DISTRIBUTION_CERTIFICATE_PASSWORD` — كلمة سر الـ `.p12`.
- `IOS_PROVISIONING_PROFILE_BASE64` — ملف App Store provisioning
  profile لـ `com.puzzlequest50sols.com` مشفر Base64 (يتحقق
  الوركفلو من Bundle ID والفريق قبل البناء).
- `APP_STORE_CONNECT_API_KEY_ID` و`APP_STORE_CONNECT_ISSUER_ID` و
  `APP_STORE_CONNECT_API_KEY_P8_BASE64` — مفتاح App Store Connect
  API (`.p8` مشفر Base64) بدور App Manager على الأقل للرفع.

## 4) حماية البيئات (Environment protection) — خطوة مالك إلزامية

ذكر `environment:` في YAML **لا ينشئ حماية**؛ GitHub ينشئ البيئة
المذكورة تلقائيًا **دون حماية** عند أول تشغيل. لذلك قبل أول
dispatch لأي من الوركفلوز:

1. GitHub ← Settings ← Environments: أنشئ/افتح `play-production`
   و`ios-testflight`.
2. فعّل **Required reviewers** (وليكن وليد) لكلتيهما، وقيّد
   الفروع المسموحة بـ `main` (Deployment branches).
3. ضع أسرار كل متجر في بيئته فقط، لا في أسرار المستودع العامة.
4. بعدها كل تشغيل يقف عند بوابة موافقة مالك قبل لمس أي سر توقيع.

## 5) ما يلزم من المالك لتشغيل الوركفلوز فعليًا

1. **دفع الملفات إلى GitHub بحساب/توكن مالك بصلاحية `workflow`**
   (الوكيل لا يملكها؛ لا دفع ولا تشغيل من جهته في هذه الشريحة).
2. حماية البيئتين كما في §4 قبل أول تشغيل.
3. إضافة الأسرار بالأسماء في §2/§3 (القيم في GitHub Secrets فقط،
   لا في الشات ولا في المستودع).
4. بوابات المتاجر الخارجية: حساب خدمة Play وربطه، Apple
   Developer/App Store Connect، AdMob iOS وFirebase (docs/36).
5. أول تشغيل لكل وركفلو بـ `validate_only=true`، ثم الرفع
   للمسار/المجموعة الداخلية، واختبار النسخة المرفوعة على جهاز.

حالة التحقق لهذه الشريحة: ملفات مكتوبة وYAML مُتحقق منه محليًا
فقط — **غير مدفوعة، غير مشغّلة، وغير مختبرة على متجر أو جهاز**.
