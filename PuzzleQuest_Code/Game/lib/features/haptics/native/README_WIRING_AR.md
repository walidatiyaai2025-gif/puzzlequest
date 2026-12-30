# توصيل الاهتزاز الأصلي (Native Haptics) — دليل المُدمِج

الملفات هنا **جديدة وغير موصّلة بعد** (عامل الاهتزاز ممنوع من تعديل
`MainActivity.kt` / `AppDelegate.swift` / `AndroidManifest.xml` لتعارض
الملكية مع باقي العمال). حتى يتم التوصيل، يعمل الاهتزاز تلقائيًا عبر
`HapticFeedback` في Flutter بنفس الأنماط والتوقيتات — التوصيل الأصلي
يضيف فقط التحكم الحقيقي في قوة كل نبضة (amplitude / CoreHaptics).

## Android

1. انسخ `PuzzleQuestHaptics.kt` إلى
   `android/app/src/main/kotlin/com/puzzlequest50sols/com/`
   (نفس حزمة `MainActivity`).
2. في `MainActivity.configureFlutterEngine` (بجوار قناتي
   `puzzlequest/audio` و`puzzlequest/notifications`) أضف سطرًا واحدًا:

   ```kotlin
   PuzzleQuestHaptics.register(this, flutterEngine.dartExecutor)
   ```

3. في `android/app/src/main/AndroidManifest.xml` أضف (صلاحية عادية،
   بلا طلب وقت التشغيل، وبلا تأثير على مراجعة Play):

   ```xml
   <uses-permission android:name="android.permission.VIBRATE" />
   ```

   ملحوظة: الاهتزاز الحالي عبر `HapticFeedback` يعمل بدونها لأنه يمر
   عبر `View.performHapticFeedback`، لكن `Vibrator` المباشر يحتاجها؛
   بدونها يرجع المعالج `false` ويرجع Dart للبديل تلقائيًا.

## iOS

1. انسخ `PuzzleQuestHaptics.swift` إلى `ios/Runner/` وأضفه لهدف Runner
   في Xcode (أو عبر `project.pbxproj` — يحتاج تحقق بناء iOS).
2. في `AppDelegate` بعد إنشاء `FlutterViewController` (بجوار قناة
   `puzzlequest/audio`) أضف:

   ```swift
   PuzzleQuestHaptics.register(with: controller.binaryMessenger)
   ```

   (عدّل اسم المتغير حسب الموجود فعليًا في AppDelegate.)
3. لا صلاحيات مطلوبة. CoreHaptics يعمل على iPhone 8 فأحدث؛ الأقدم
   يرجع تلقائيًا لـ UIKit feedback generators.

## البروتوكول

قناة `puzzlequest/haptics`:

- `playPattern` مع `{event: String, pulses: [{delayMs, durationMs,
  intensity}]}` ويرجع `true` لو تم التنفيذ، `false` لو غير مدعوم
  (فيتولى بديل Dart الأمر).
- `cancel` يوقف النمط الجاري.

## تحقق مطلوب بعد التوصيل (جهاز حقيقي)

- Android: اهتزاز الفشل «خبطتين تقال»، ودرجات القوة محسوسة في
  الكومبو والنجوم، وبلا اهتزاز عند إيقاف الخيار من الإعدادات.
- iOS: نفس الشيء على جهاز يدعم CoreHaptics وجهاز أقدم إن أمكن.
- لا شيء من هذا تم بناؤه أو تجربته في بيئة العامل (لا Flutter/Android
  SDK/Xcode) — الكود مكتوب ومراجَع بنيويًا فقط.
