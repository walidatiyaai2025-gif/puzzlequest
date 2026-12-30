/// Gameplay variety widgets (docs/29_VARIETY_AR.md): golden-piece banner,
/// mystery-box progress/claim, and the adaptive stuck-offer card.
/// Arabic-first RTL; every value is server state passed in by the caller.
library;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'variety_policy.dart';

/// Compact in-game strip: golden piece status + mystery progress.
/// Hidden entirely when the attempt is not variety-eligible
/// (arena/daily/offline/practice) so competitive screens stay clean.
class VarietyBanner extends StatelessWidget {
  const VarietyBanner({
    super.key,
    required this.view,
    required this.arabic,
    this.onClaimMystery,
    this.busy = false,
  });

  final VarietyAttemptView view;
  final bool arabic;
  final VoidCallback? onClaimMystery;
  final bool busy;

  String _tr(String ar, String en) => arabic ? ar : en;

  @override
  Widget build(BuildContext context) {
    if (!view.present || !view.eligible) return const SizedBox.shrink();
    return Directionality(
      textDirection: arabic ? TextDirection.rtl : TextDirection.ltr,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Row(children: [
          if (view.goldenPieceId != null)
            Expanded(
              child: _chip(
                icon: Icons.star_rounded,
                color: PQColors.gold,
                label: view.goldenPlaced
                    ? _tr('القطعة الذهبية ✓', 'Golden piece ✓')
                    : _tr('ابحث عن القطعة الذهبية المتوهجة',
                        'Find the glowing golden piece'),
              ),
            ),
          const SizedBox(width: 6),
          Expanded(child: _mysteryChip()),
        ]),
      ),
    );
  }

  Widget _chip({required IconData icon, required Color color, required String label}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: PQColors.surface.withValues(alpha: .85),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: .7)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 4),
        Flexible(
          child: Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  color: PQColors.white, fontSize: 11, fontWeight: FontWeight.w700)),
        ),
      ]),
    );
  }

  Widget _mysteryChip() {
    if (view.mysteryClaimed) {
      return _chip(
        icon: Icons.card_giftcard_rounded,
        color: PQColors.success,
        label: _tr('فتحت صندوق المفاجآت ✓', 'Mystery box opened ✓'),
      );
    }
    if (view.mysteryClaimable) {
      return Semantics(
        button: true,
        label: _tr('افتح صندوق المفاجآت', 'Open the mystery box'),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: const ValueKey('variety-mystery-claim'),
            onTap: busy ? null : onClaimMystery,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                    colors: [Color(0xFF8F3DF4), Color(0xFF5B21B6)]),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: PQColors.gold, width: 1.4),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.card_giftcard_rounded,
                    size: 16, color: PQColors.gold),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                      busy
                          ? _tr('جارٍ الفتح…', 'Opening…')
                          : _tr('صندوق مفاجآت جاهز! افتحه',
                              'Mystery box ready! Open it'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: PQColors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w800)),
                ),
              ]),
            ),
          ),
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: PQColors.surface.withValues(alpha: .85),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: PQColors.muted.withValues(alpha: .5)),
      ),
      child: Row(children: [
        const Icon(Icons.card_giftcard_rounded, size: 16, color: PQColors.muted),
        const SizedBox(width: 4),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                  _tr('صندوق المفاجآت ${view.mysteryPlaced}/${view.mysteryThreshold}',
                      'Mystery box ${view.mysteryPlaced}/${view.mysteryThreshold}'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: PQColors.white, fontSize: 11)),
              const SizedBox(height: 3),
              LinearProgressIndicator(
                value: view.mysteryProgress,
                minHeight: 4,
                backgroundColor: Colors.white12,
                color: PQColors.gold,
              ),
            ],
          ),
        ),
      ]),
    );
  }
}

/// Adaptive-difficulty offer shown when the player looks stuck.
/// The server re-verifies stuck-ness and the per-attempt cap; choosing
/// «لاحقًا» simply dismisses locally and never spends anything.
class VarietyStuckOffer extends StatelessWidget {
  const VarietyStuckOffer({
    super.key,
    required this.arabic,
    required this.onHint,
    required this.onTray,
    required this.onDismiss,
    this.busy = false,
  });

  final bool arabic;
  final VoidCallback onHint;
  final VoidCallback onTray;
  final VoidCallback onDismiss;
  final bool busy;

  String _tr(String ar, String en) => arabic ? ar : en;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: arabic ? TextDirection.rtl : TextDirection.ltr,
      child: Container(
        key: const ValueKey('variety-stuck-offer'),
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: PQColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: PQColors.gold.withValues(alpha: .8)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.lightbulb_rounded, color: PQColors.gold, size: 20),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                  _tr('يبدو أنك عالق قليلًا — مساعدة مجانية؟',
                      'Stuck for a bit? Free help?'),
                  style: const TextStyle(
                      color: PQColors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w800)),
            ),
          ]),
          const SizedBox(height: 4),
          Text(
              _tr('تلميح مجاني لا يخصم من نجومك، أو ترتيب الصينية بحيث تظهر قطع الحواف أولًا.',
                  'A free hint that never costs stars, or sort the tray edge-first.'),
              style: const TextStyle(color: PQColors.muted, fontSize: 11)),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: FilledButton.icon(
                key: const ValueKey('variety-assist-hint'),
                onPressed: busy ? null : onHint,
                icon: const Icon(Icons.lightbulb_rounded, size: 16),
                label: Text(_tr('تلميح مجاني', 'Free hint')),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey('variety-assist-tray'),
                onPressed: busy ? null : onTray,
                icon: const Icon(Icons.sort_rounded, size: 16),
                label: Text(_tr('رتّب الصينية', 'Sort tray')),
              ),
            ),
            TextButton(
              onPressed: busy ? null : onDismiss,
              child: Text(_tr('لاحقًا', 'Later')),
            ),
          ]),
        ]),
      ),
    );
  }
}
