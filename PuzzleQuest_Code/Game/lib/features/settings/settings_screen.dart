import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import 'accessibility_widgets.dart';
import 'offline_banner.dart';
import 'performance_policy.dart';
import 'settings_state.dart';
import 'settings_store.dart';

/// Redesigned settings screen (mega wave 10): sound/music/haptics,
/// graphics quality, language, notifications, accessibility
/// (font scale + preview, colorblind markers + legend, reduced motion,
/// high contrast), account/privacy entries, offline banner with queued
/// actions, and storage/cache clearing.
///
/// The screen is self-contained and callback-driven: the integrator
/// supplies a [PqSettingsController] and navigation/cache callbacks
/// (docs/27_MEGA_SETTINGS_AR.md). Arabic-first with full RTL; switching
/// language flips direction immediately.
class PqSettingsScreen extends StatelessWidget {
  const PqSettingsScreen({
    super.key,
    required this.controller,
    this.accountName,
    this.accountSubtitle,
    this.offline = false,
    this.queuedActions = 0,
    this.cacheSizeLabel,
    this.onAccountTap,
    this.onPrivacyTap,
    this.onClearCache,
    this.onRetryConnection,
    this.onNotificationsChanged,
    this.onReplayTutorial,
  });

  final PqSettingsController controller;
  final String? accountName;
  final String? accountSubtitle;
  final bool offline;
  final int queuedActions;

  /// e.g. '٤٢ م.ب' / '42 MB' — computed by the integrator.
  final String? cacheSizeLabel;
  final VoidCallback? onAccountTap;
  final VoidCallback? onPrivacyTap;

  /// Clears downloaded/cached content. Must never delete account data,
  /// progress or settings — integrator contract (docs/27).
  final Future<void> Function()? onClearCache;
  final VoidCallback? onRetryConnection;

  /// Lets the integrator request/revoke OS notification permission.
  final void Function(bool enabled)? onNotificationsChanged;

  /// Replays the interactive onboarding tutorial with Noor.
  /// Null hides the entry (integrator has not wired it).
  final VoidCallback? onReplayTutorial;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final state = controller.state;
        final arabic = state.arabic;
        String t(String ar, String en) => arabic ? ar : en;
        return Directionality(
          textDirection: arabic ? TextDirection.rtl : TextDirection.ltr,
          child: Scaffold(
            backgroundColor: PQColors.background,
            appBar: AppBar(
              backgroundColor: PQColors.background,
              title: Text(t('الإعدادات', 'Settings')),
            ),
            body: ListView(
              padding: const EdgeInsets.all(PQSpace.gutterPhone),
              children: [
                PqOfflineBanner(
                  arabic: arabic,
                  offline: offline,
                  queuedActions: queuedActions,
                  reducedMotion: state.reducedMotion,
                  highContrast: state.highContrast,
                  onRetry: onRetryConnection,
                ),
                _section(context, state, Icons.volume_up_rounded,
                    t('الصوت والاهتزاز', 'Sound & haptics'), [
                  _toggle(
                    icon: Icons.music_note_rounded,
                    title: t('الموسيقى', 'Music'),
                    subtitle: t('موسيقى القرية واللعب والاحتفال',
                        'Village, gameplay and celebration music'),
                    value: state.musicEnabled,
                    onChanged: (v) => unawaited(controller.setMusicEnabled(v)),
                  ),
                  _slider(
                    context,
                    label: t('مستوى الموسيقى', 'Music volume'),
                    value: state.musicVolume,
                    enabled: state.musicEnabled,
                    onChanged: (v) =>
                        unawaited(controller.setMusicVolume(v, persist: false)),
                    onChangeEnd: (v) =>
                        unawaited(controller.setMusicVolume(v)),
                  ),
                  _toggle(
                    icon: Icons.graphic_eq_rounded,
                    title: t('المؤثرات الصوتية', 'Sound effects'),
                    value: state.soundEnabled,
                    onChanged: (v) => unawaited(controller.setSoundEnabled(v)),
                  ),
                  _slider(
                    context,
                    label: t('مستوى المؤثرات', 'Effects volume'),
                    value: state.sfxVolume,
                    enabled: state.soundEnabled,
                    onChanged: (v) =>
                        unawaited(controller.setSfxVolume(v, persist: false)),
                    onChangeEnd: (v) => unawaited(controller.setSfxVolume(v)),
                  ),
                  _toggle(
                    icon: Icons.vibration_rounded,
                    title: t('الاهتزاز عند التفاعل', 'Haptic feedback'),
                    value: state.hapticsEnabled,
                    onChanged: (v) =>
                        unawaited(controller.setHapticsEnabled(v)),
                  ),
                  _slider(
                    context,
                    label: t('قوة الاهتزاز', 'Haptic strength'),
                    value: state.hapticsIntensity,
                    enabled: state.hapticsEnabled,
                    onChanged: (v) => unawaited(
                        controller.setHapticsIntensity(v, persist: false)),
                    onChangeEnd: (v) {
                      unawaited(controller.setHapticsIntensity(v));
                      _previewHaptic(state.copyWith(hapticsIntensity: v));
                    },
                  ),
                ]),
                _section(context, state, Icons.speed_rounded,
                    t('الرسوم والأداء', 'Graphics & performance'), [
                  Padding(
                    padding: const EdgeInsets.all(PQSpace.x4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(t('جودة الرسوم', 'Graphics quality'),
                            style: Theme.of(context).textTheme.titleSmall),
                        const SizedBox(height: PQSpace.x2),
                        SegmentedButton<PqGraphicsQuality>(
                          segments: [
                            for (final quality in PqGraphicsQuality.values)
                              ButtonSegment(
                                value: quality,
                                label: Text(arabic
                                    ? quality.labelAr()
                                    : quality.labelEn()),
                              ),
                          ],
                          selected: {state.graphicsQuality},
                          onSelectionChanged: (selection) => unawaited(
                              controller.setGraphicsQuality(selection.first)),
                        ),
                        const SizedBox(height: PQSpace.x2),
                        Text(
                          _qualityHint(state, arabic),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  _toggle(
                    icon: Icons.auto_awesome_rounded,
                    title: t('روح وحيوية القرية والعوالم',
                        'Village & world life effects'),
                    subtitle: t('بارالاكس وطيور وشخصيات صغيرة',
                        'Parallax, birds and tiny walkers'),
                    value: state.lifeEffectsEnabled,
                    onChanged: (v) =>
                        unawaited(controller.setLifeEffectsEnabled(v)),
                  ),
                ]),
                _section(context, state, Icons.language_rounded,
                    t('اللغة والإشعارات', 'Language & notifications'), [
                  Padding(
                    padding: const EdgeInsets.all(PQSpace.x4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(t('لغة اللعبة', 'Game language'),
                            style: Theme.of(context).textTheme.titleSmall),
                        const SizedBox(height: PQSpace.x2),
                        SegmentedButton<PqAppLanguage>(
                          segments: const [
                            ButtonSegment(
                                value: PqAppLanguage.arabic,
                                label: Text('العربية')),
                            ButtonSegment(
                                value: PqAppLanguage.english,
                                label: Text('English')),
                          ],
                          selected: {state.language},
                          onSelectionChanged: (selection) => unawaited(
                              controller.setLanguage(selection.first)),
                        ),
                      ],
                    ),
                  ),
                  _toggle(
                    icon: Icons.notifications_rounded,
                    title: t('الإشعارات', 'Notifications'),
                    subtitle: t('تنبيهات المكافآت والتحديات اليومية',
                        'Reward and daily-challenge reminders'),
                    value: state.notificationsEnabled,
                    onChanged: (v) {
                      unawaited(controller.setNotificationsEnabled(v));
                      onNotificationsChanged?.call(v);
                    },
                  ),
                  _toggle(
                    icon: Icons.pets_rounded,
                    title: t('المرشد نور', 'Guide character (Noor)'),
                    subtitle: t('نصائح خفيفة من بومة القرية',
                        'Gentle tips from the village owl'),
                    value: state.guideEnabled,
                    onChanged: (v) => unawaited(controller.setGuideEnabled(v)),
                  ),
                  if (onReplayTutorial != null)
                    ListTile(
                      key: const ValueKey('settings-replay-tutorial'),
                      leading: const Icon(Icons.school_rounded,
                          color: PQColors.gold),
                      title: Text(t('إعادة شرح اللعبة مع نور',
                          'Replay the tutorial with Noor')),
                      subtitle: Text(t(
                          'تعلّم السحب والتثبيت والعجلة والمهام خطوة بخطوة',
                          'Drag, snap, wheel and missions, step by step')),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: onReplayTutorial,
                    ),
                ]),
                _section(context, state, Icons.accessibility_new_rounded,
                    t('إمكانية الوصول', 'Accessibility'), [
                  _slider(
                    context,
                    label: t('حجم الخط', 'Font size'),
                    value: state.fontScale,
                    min: pqFontScaleMin,
                    max: pqFontScaleMax,
                    divisions: 15,
                    valueLabel: '${(state.fontScale * 100).round()}%',
                    onChanged: (v) =>
                        unawaited(controller.setFontScale(v, persist: false)),
                    onChangeEnd: (v) => unawaited(controller.setFontScale(v)),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                        PQSpace.x4, 0, PQSpace.x4, PQSpace.x4),
                    child: PqFontScalePreview(
                        arabic: arabic, fontScale: state.fontScale),
                  ),
                  _toggle(
                    icon: Icons.extension_rounded,
                    title: t('علامات أشكال على القطع',
                        'Shape markers on pieces'),
                    subtitle: t(
                        'تمييز القطع بالشكل لا باللون فقط (عمى الألوان)',
                        'Tell pieces apart by shape, not color alone'),
                    value: state.colorblindMarkers,
                    onChanged: (v) =>
                        unawaited(controller.setColorblindMarkers(v)),
                  ),
                  if (state.colorblindMarkers)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                          PQSpace.x4, 0, PQSpace.x4, PQSpace.x4),
                      child: PqMarkerLegend(
                          arabic: arabic,
                          highContrast: state.highContrast),
                    ),
                  _toggle(
                    icon: Icons.motion_photos_off_rounded,
                    title: t('تقليل الحركة', 'Reduce motion'),
                    subtitle: t('إيقاف الحركات والجسيمات غير الضرورية',
                        'Stops non-essential animation and particles'),
                    value: state.reducedMotion,
                    onChanged: (v) =>
                        unawaited(controller.setReducedMotion(v)),
                  ),
                  _toggle(
                    icon: Icons.contrast_rounded,
                    title: t('تباين عالٍ', 'High contrast'),
                    subtitle: t('حدود ونصوص أوضح', 'Clearer borders and text'),
                    value: state.highContrast,
                    onChanged: (v) =>
                        unawaited(controller.setHighContrast(v)),
                  ),
                ]),
                _section(context, state, Icons.person_rounded,
                    t('الحساب والخصوصية', 'Account & privacy'), [
                  ListTile(
                    leading: const Icon(Icons.account_circle_rounded,
                        size: 40, color: PQColors.gold),
                    title: Text(accountName ?? t('حسابي', 'My account')),
                    subtitle: accountSubtitle == null
                        ? null
                        : Text(accountSubtitle!),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: onAccountTap,
                  ),
                  ListTile(
                    leading: const Icon(Icons.security_rounded,
                        color: PQColors.gold),
                    title: Text(t('الخصوصية والأمان', 'Privacy & security')),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: onPrivacyTap,
                  ),
                  _toggle(
                    icon: Icons.insights_rounded,
                    title: t('تحليلات اللعب', 'Gameplay analytics'),
                    subtitle: t(
                        'أحداث مجمّعة لتحسين المراحل، بلا اسم أو بريد',
                        'Aggregated events to improve levels; no name or email'),
                    value: state.analyticsEnabled,
                    onChanged: (v) =>
                        unawaited(controller.setAnalyticsEnabled(v)),
                  ),
                ]),
                _section(context, state, Icons.storage_rounded,
                    t('التخزين', 'Storage'), [
                  ListTile(
                    leading: const Icon(Icons.cleaning_services_rounded,
                        color: PQColors.gold),
                    title: Text(t('مسح ذاكرة التخزين المؤقت',
                        'Clear cached content')),
                    subtitle: Text(cacheSizeLabel == null
                        ? t('لن يتأثر حسابك أو تقدّمك أو إعداداتك',
                            'Your account, progress and settings are kept')
                        : '${t('الحجم الحالي', 'Current size')}: $cacheSizeLabel'),
                    trailing: FilledButton.tonal(
                      onPressed: onClearCache == null
                          ? null
                          : () => unawaited(_confirmClearCache(context)),
                      child: Text(t('مسح', 'Clear')),
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.restart_alt_rounded,
                        color: PQColors.gold),
                    title: Text(t('استعادة الإعدادات الافتراضية',
                        'Reset settings to defaults')),
                    onTap: () => unawaited(_confirmReset(context)),
                  ),
                ]),
                const SizedBox(height: PQSpace.x5),
              ],
            ),
          ),
        );
      },
    );
  }

  String _qualityHint(PqSettingsState state, bool arabic) {
    final budget = pqBudgetFor(state.graphicsQuality);
    return switch (state.graphicsQuality) {
      PqGraphicsQuality.low => arabic
          ? 'الأخف على البطارية والأجهزة الضعيفة (${budget.targetFps} إطار/ثانية).'
          : 'Lightest on battery and older devices (${budget.targetFps} fps).',
      PqGraphicsQuality.medium => arabic
          ? 'توازن بين الجمال والأداء (${budget.targetFps} إطار/ثانية).'
          : 'A balance of beauty and performance (${budget.targetFps} fps).',
      PqGraphicsQuality.high => arabic
          ? 'أجمل المؤثرات والجسيمات (${budget.targetFps} إطار/ثانية).'
          : 'Richest effects and particles (${budget.targetFps} fps).',
    };
  }

  void _previewHaptic(PqSettingsState state) {
    if (!state.hapticsEnabled) return;
    unawaited(switch (state.hapticsTier) {
      PqHapticsTier.light => HapticFeedback.lightImpact(),
      PqHapticsTier.medium => HapticFeedback.mediumImpact(),
      PqHapticsTier.strong => HapticFeedback.heavyImpact(),
    });
  }

  Future<void> _confirmClearCache(BuildContext context) async {
    final arabic = controller.state.arabic;
    String t(String ar, String en) => arabic ? ar : en;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t('مسح ذاكرة التخزين المؤقت؟', 'Clear cached content?')),
        content: Text(t(
            'سيُحذف المحتوى المنزّل مؤقتًا فقط. حسابك وتقدّمك وإعداداتك بأمان.',
            'Only temporarily downloaded content is removed. Your account, progress and settings stay safe.')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(t('إلغاء', 'Cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(t('مسح', 'Clear'))),
        ],
      ),
    );
    if (confirmed == true) await onClearCache?.call();
  }

  Future<void> _confirmReset(BuildContext context) async {
    final arabic = controller.state.arabic;
    String t(String ar, String en) => arabic ? ar : en;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t('استعادة الإعدادات الافتراضية؟',
            'Reset settings to defaults?')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(t('إلغاء', 'Cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(t('استعادة', 'Reset'))),
        ],
      ),
    );
    if (confirmed == true) await controller.resetToDefaults();
  }

  Widget _section(BuildContext context, PqSettingsState state, IconData icon,
      String title, List<Widget> children) {
    // Material (not a decorated Container) so ListTile/SwitchListTile
    // ink and backgrounds paint visibly inside the section card.
    return Container(
      margin: const EdgeInsets.only(bottom: PQSpace.x4),
      child: Material(
        color: state.highContrast
            ? const Color(0xFF000000)
            : PQColors.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(PQRadii.card),
          side: state.highContrast
              ? const BorderSide(color: PQColors.white, width: 2)
              : BorderSide.none,
        ),
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
                PQSpace.x4, PQSpace.x4, PQSpace.x4, PQSpace.x2),
            child: Row(
              children: [
                Icon(icon, color: PQColors.gold, size: 22),
                const SizedBox(width: PQSpace.x2),
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: PQColors.gold,
                      ),
                ),
              ],
            ),
          ),
          ...children,
          const SizedBox(height: PQSpace.x2),
        ],
        ),
      ),
    );
  }

  Widget _toggle({
    required IconData icon,
    required String title,
    String? subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return SwitchListTile(
      secondary: Icon(icon, color: PQColors.muted),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle),
      value: value,
      onChanged: onChanged,
    );
  }

  Widget _slider(
    BuildContext context, {
    required String label,
    required double value,
    double min = 0,
    double max = 1,
    int? divisions,
    bool enabled = true,
    String? valueLabel,
    required ValueChanged<double> onChanged,
    required ValueChanged<double> onChangeEnd,
  }) {
    final clamped = value.clamp(min, max).toDouble();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: PQSpace.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label, style: Theme.of(context).textTheme.bodyMedium),
              Text(
                valueLabel ?? '${(clamped * 100).round()}%',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: PQColors.gold,
                      fontWeight: FontWeight.bold,
                    ),
              ),
            ],
          ),
          Semantics(
            label: label,
            value: valueLabel ?? '${(clamped * 100).round()}%',
            child: Slider(
              value: clamped,
              min: min,
              max: max,
              divisions: divisions,
              onChanged: enabled ? onChanged : null,
              onChangeEnd: enabled ? onChangeEnd : null,
            ),
          ),
        ],
      ),
    );
  }
}
