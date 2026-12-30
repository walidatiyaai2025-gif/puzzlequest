import 'package:flutter/material.dart';

import '../../core/theme.dart';

/// Offline-mode polish: a calm, non-blocking banner plus a queued-actions
/// indicator. Presentation only — the integrator passes connectivity and
/// the pending-sync count (offline journal / analytics queue) and owns
/// retry; nothing here touches rewards or server state.
///
/// Reduced motion: the banner appears instantly (zero-duration
/// animation) and the queued icon never pulses.
class PqOfflineBanner extends StatelessWidget {
  const PqOfflineBanner({
    super.key,
    required this.arabic,
    required this.offline,
    this.queuedActions = 0,
    this.reducedMotion = false,
    this.highContrast = false,
    this.onRetry,
  });

  final bool arabic;
  final bool offline;

  /// Actions saved on-device waiting to sync (placements, claims...).
  final int queuedActions;
  final bool reducedMotion;
  final bool highContrast;
  final VoidCallback? onRetry;

  String _t(String ar, String en) => arabic ? ar : en;

  @override
  Widget build(BuildContext context) {
    final duration =
        reducedMotion ? Duration.zero : const Duration(milliseconds: 260);
    return AnimatedSwitcher(
      duration: duration,
      child: !offline
          ? const SizedBox.shrink(key: ValueKey('online'))
          : Container(
              key: const ValueKey('offline'),
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: PQSpace.x3),
              padding: const EdgeInsets.symmetric(
                horizontal: PQSpace.x4,
                vertical: PQSpace.x3,
              ),
              decoration: BoxDecoration(
                color: highContrast
                    ? const Color(0xFF000000)
                    : PQColors.surface,
                borderRadius: BorderRadius.circular(PQRadii.card),
                border: Border.all(
                  color: PQColors.gold,
                  width: highContrast ? 2.5 : 1.2,
                ),
              ),
              child: Row(
                children: [
                  const Icon(Icons.cloud_off_rounded,
                      color: PQColors.gold, size: 28),
                  const SizedBox(width: PQSpace.x3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _t('أنت غير متصل بالإنترنت', 'You are offline'),
                          style: Theme.of(context)
                              .textTheme
                              .titleSmall
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          queuedActions > 0
                              ? _t(
                                  'تقدّمك محفوظ على الجهاز وسيُزامَن عند عودة الاتصال.',
                                  'Progress is saved on this device and will sync when you reconnect.')
                              : _t(
                                  'يمكنك متابعة اللعب، وتقدّمك محفوظ على الجهاز.',
                                  'Keep playing — your progress is saved on this device.'),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        if (queuedActions > 0) ...[
                          const SizedBox(height: PQSpace.x2),
                          PqQueuedActionsIndicator(
                            arabic: arabic,
                            queuedActions: queuedActions,
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (onRetry != null)
                    TextButton.icon(
                      onPressed: onRetry,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: Text(_t('إعادة المحاولة', 'Retry')),
                    ),
                ],
              ),
            ),
    );
  }
}

/// Pill showing how many actions are queued for sync. Hidden at zero.
class PqQueuedActionsIndicator extends StatelessWidget {
  const PqQueuedActionsIndicator({
    super.key,
    required this.arabic,
    required this.queuedActions,
  });

  final bool arabic;
  final int queuedActions;

  @override
  Widget build(BuildContext context) {
    if (queuedActions <= 0) return const SizedBox.shrink();
    final label = arabic
        ? '$queuedActions إجراء بانتظار المزامنة'
        : '$queuedActions action${queuedActions == 1 ? '' : 's'} waiting to sync';
    return Semantics(
      label: label,
      child: Container(
        padding: const EdgeInsets.symmetric(
            horizontal: PQSpace.x3, vertical: PQSpace.x1),
        decoration: BoxDecoration(
          color: PQColors.gold.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: PQColors.gold.withValues(alpha: 0.6)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.sync_rounded, size: 16, color: PQColors.gold),
            const SizedBox(width: PQSpace.x1),
            Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: PQColors.gold,
                    fontWeight: FontWeight.bold,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}
