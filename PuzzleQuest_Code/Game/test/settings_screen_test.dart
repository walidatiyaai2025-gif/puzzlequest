import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/core/theme.dart';
import 'package:puzzlequest_game/features/settings/offline_banner.dart';
import 'package:puzzlequest_game/features/settings/settings_screen.dart';
import 'package:puzzlequest_game/features/settings/settings_state.dart';
import 'package:puzzlequest_game/features/settings/settings_store.dart';

class _FakeStore implements PqSettingsStore {
  final Map<String, Object?> values = {};
  @override
  Future<Map<String, Object?>> readAll(List<String> keys) async =>
      {for (final key in keys) key: values[key]};
  @override
  Future<void> write(String key, Object value) async => values[key] = value;
  @override
  Future<void> remove(String key) async => values.remove(key);
}

Future<PqSettingsController> _pump(
  WidgetTester tester, {
  PqSettingsState initial = const PqSettingsState(),
  bool offline = false,
  int queuedActions = 0,
  Future<void> Function()? onClearCache,
  void Function(bool)? onNotificationsChanged,
}) async {
  // Tall viewport so the lazy ListView builds every section.
  tester.view.physicalSize = const Size(900, 5200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller =
      PqSettingsController(store: _FakeStore(), initial: initial);
  await tester.pumpWidget(MaterialApp(
    theme: puzzleTheme(initial.arabic),
    home: PqSettingsScreen(
      controller: controller,
      accountName: 'وليد',
      accountSubtitle: 'حساب ضيف',
      offline: offline,
      queuedActions: queuedActions,
      cacheSizeLabel: '42 MB',
      onClearCache: onClearCache,
      onNotificationsChanged: onNotificationsChanged,
    ),
  ));
  await tester.pump();
  return controller;
}

void main() {
  testWidgets('Arabic RTL screen shows every section', (tester) async {
    await _pump(tester);
    expect(find.text('الإعدادات'), findsOneWidget);
    expect(find.text('الصوت والاهتزاز'), findsOneWidget);
    expect(find.text('الرسوم والأداء'), findsOneWidget);
    expect(find.text('اللغة والإشعارات'), findsOneWidget);
    expect(find.text('إمكانية الوصول'), findsOneWidget);
    expect(find.text('الحساب والخصوصية'), findsOneWidget);
    expect(find.text('التخزين'), findsOneWidget);
    // Graphics quality segmented control (Low/Medium/High in Arabic).
    expect(find.text('منخفضة'), findsOneWidget);
    expect(find.text('متوسطة'), findsOneWidget);
    expect(find.text('عالية'), findsOneWidget);
    expect(find.text('العربية'), findsOneWidget);
    expect(find.text('English'), findsOneWidget);
    // Font preview sentence is visible at the chosen scale.
    expect(find.textContaining('قرية الألغاز'), findsOneWidget);
    final directions = tester
        .widgetList<Directionality>(find.ancestor(
            of: find.text('الإعدادات'),
            matching: find.byType(Directionality)))
        .map((d) => d.textDirection);
    expect(directions, contains(TextDirection.rtl));
  });

  testWidgets('toggles and quality selection update the controller',
      (tester) async {
    bool? notifications;
    final controller = await _pump(tester,
        onNotificationsChanged: (v) => notifications = v);
    await tester.tap(find.text('عالية'));
    await tester.pump();
    expect(controller.state.graphicsQuality, PqGraphicsQuality.high);

    await tester.tap(find.text('الإشعارات'));
    await tester.pump();
    expect(controller.state.notificationsEnabled, isFalse);
    expect(notifications, isFalse);

    await tester.tap(find.text('English'));
    await tester.pump();
    expect(controller.state.language, PqAppLanguage.english);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Accessibility'), findsOneWidget);
  });

  testWidgets('colorblind toggle reveals the shape legend', (tester) async {
    final controller = await _pump(tester);
    expect(find.text('دائرة'), findsNothing);
    await tester.tap(find.text('علامات أشكال على القطع'));
    await tester.pump();
    expect(controller.state.colorblindMarkers, isTrue);
    expect(find.text('دائرة'), findsOneWidget);
    expect(find.text('نجمة'), findsOneWidget);
    expect(find.text('قلب'), findsOneWidget);
  });

  testWidgets('offline banner shows queued actions and retry',
      (tester) async {
    await _pump(tester, offline: true, queuedActions: 3);
    expect(find.byType(PqOfflineBanner), findsOneWidget);
    expect(find.text('أنت غير متصل بالإنترنت'), findsOneWidget);
    expect(find.textContaining('3 إجراء بانتظار المزامنة'), findsOneWidget);
  });

  testWidgets('online state hides the banner content', (tester) async {
    await _pump(tester);
    expect(find.text('أنت غير متصل بالإنترنت'), findsNothing);
  });

  testWidgets('clear cache asks first, then fires the callback',
      (tester) async {
    var cleared = 0;
    await _pump(tester, onClearCache: () async => cleared++);
    expect(find.textContaining('42 MB'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'مسح'));
    await tester.pumpAndSettle();
    expect(find.text('مسح ذاكرة التخزين المؤقت؟'), findsOneWidget);
    expect(cleared, 0); // not before confirmation
    await tester.tap(find.widgetWithText(FilledButton, 'مسح').last);
    await tester.pumpAndSettle();
    expect(cleared, 1);
  });

  testWidgets('queued indicator hides at zero', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: PqQueuedActionsIndicator(arabic: true, queuedActions: 0),
      ),
    ));
    expect(find.byIcon(Icons.sync_rounded), findsNothing);
  });
}
