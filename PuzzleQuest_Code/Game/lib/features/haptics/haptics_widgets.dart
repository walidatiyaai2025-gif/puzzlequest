import 'dart:async';

import 'package:flutter/material.dart';

import 'haptics_service.dart';

/// Drop-in widgets for the integrator (mega haptics). Material-only on
/// purpose: no import of screens/theme, so this feature stays disjoint
/// from the other parallel workers' files. Wrap in the app's PQCard at
/// the call site if the card look is wanted.

/// Settings block: haptics on/off switch + intensity slider with a live
/// preview buzz (the failure double-thump, so the player feels exactly
/// what they are tuning). Persists through [HapticsService]; the toggle
/// writes the same `puzzlequest.haptics_enabled` key PuzzleSession uses,
/// so either control stays in sync after reload. If the integrator keeps
/// the existing session switch, place only the slider half by using
/// [showToggle] = false.
class HapticsSettingsTile extends StatelessWidget {
  const HapticsSettingsTile({
    super.key,
    this.arabic = true,
    this.showToggle = true,
    this.service,
  });

  final bool arabic;
  final bool showToggle;

  /// Injectable for tests/previews; defaults to the singleton.
  final HapticsService? service;

  @override
  Widget build(BuildContext context) {
    final haptics = service ?? HapticsService.instance;
    return ListenableBuilder(
      listenable: haptics,
      builder: (context, _) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showToggle)
            SwitchListTile(
              value: haptics.enabled,
              title: Text(arabic ? 'الاهتزاز عند التفاعل' : 'Haptic feedback'),
              subtitle: Text(arabic
                  ? 'اهتزاز عند وضع القطعة خطأ أو صح، والمكافآت والأزرار'
                  : 'Buzz on wrong/right placement, rewards and buttons'),
              onChanged: (value) {
                unawaited(haptics.setEnabled(value));
                if (value) unawaited(haptics.correctSnap());
              },
            ),
          ListTile(
            title: Text(arabic ? 'قوة الاهتزاز' : 'Haptic intensity'),
            trailing: Text('${(haptics.intensity * 100).round()}%'),
          ),
          Slider(
            value: haptics.intensity,
            min: 0,
            max: 1,
            onChanged: haptics.enabled
                ? (v) => unawaited(haptics.setIntensity(v, persist: false))
                : null,
            onChangeEnd: haptics.enabled
                ? (v) {
                    unawaited(haptics.setIntensity(v));
                    // Preview the signature failure buzz at the new strength.
                    unawaited(haptics.wrongPlacement());
                  }
                : null,
          ),
        ],
      ),
    );
  }
}

/// Wraps any tappable child so pressing it emits the button-tap buzz.
/// Uses a translucent [Listener] so it never steals the child's gestures;
/// the buzz fires on pointer-down, matching the feel of a physical key.
class HapticTapArea extends StatelessWidget {
  const HapticTapArea({super.key, required this.child, this.service});

  final Widget child;
  final HapticsService? service;

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) =>
          unawaited((service ?? HapticsService.instance).buttonTap()),
      child: child,
    );
  }
}
