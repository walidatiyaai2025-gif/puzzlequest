import 'package:flutter/material.dart';

import '../../core/guide_policy.dart';
import '../../core/life_motion_policy.dart';
import '../../core/theme.dart';
import 'social_models.dart';
import 'social_shared.dart';

/// جدول الدوري الأسبوعي: منطقة صعود، منطقة آمنة، منطقة هبوط،
/// أسهم تغيّر الترتيب المتحركة، وصف اللاعب مثبّت أسفل الشاشة دائمًا.
///
/// الترتيب والنقاط والمناطق كما يقررها الخادم؛ هنا عرض فقط.
class SocialLeagueTab extends StatelessWidget {
  const SocialLeagueTab({
    super.key,
    this.entries = const [],
    this.config = const SocialLeagueConfig(),
    this.quality = LifeQuality.full,
  });

  final List<SocialLeagueEntry> entries;
  final SocialLeagueConfig config;
  final LifeQuality quality;

  List<SocialLeagueEntry> get _sorted =>
      [...entries]..sort((a, b) => a.rank.compareTo(b.rank));

  SocialLeagueEntry? get _me {
    for (final e in entries) {
      if (e.isMe) return e;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      return SocialEmptyState(
        title: 'الدوري لم يبدأ بعد',
        message:
            'العب مراحل هذا الأسبوع لتجمع النقاط وتدخل جدول الدوري، '
            'واصعد إلى دوري أعلى!',
        expression: GuideExpression.thinking,
        quality: quality,
      );
    }
    final sorted = _sorted;
    final me = _me;
    return Column(
      children: [
        _header(),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            itemCount: sorted.length,
            itemBuilder: (context, index) {
              final entry = sorted[index];
              final zone = config.zoneFor(entry.rank, sorted.length);
              final previousZone = index == 0
                  ? null
                  : config.zoneFor(sorted[index - 1].rank, sorted.length);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (zone != previousZone) _zoneDivider(zone),
                  _entryRow(entry, zone, pinned: false),
                  const SizedBox(height: 8),
                ],
              );
            },
          ),
        ),
        if (me != null) ...[
          const Divider(height: 1, color: PQColors.gold),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '📌 مركزك الحالي',
                  style: TextStyle(
                    color: PQColors.gold,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                _entryRow(
                  me,
                  config.zoneFor(me.rank, sorted.length),
                  pinned: true,
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _header() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
      child: Row(
        children: [
          const Icon(Icons.emoji_events, color: PQColors.gold, size: 24),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  config.leagueName,
                  style: const TextStyle(
                    color: PQColors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  [
                    if (config.endsLabel != null) config.endsLabel!,
                    if (config.rewardLabel != null) config.rewardLabel!,
                  ].join(' · '),
                  style: const TextStyle(color: PQColors.muted, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _zoneDivider(LeagueZone zone) {
    final (label, color, icon) = switch (zone) {
      LeagueZone.promotion => (
          'منطقة الصعود — أول ${socialArabicDigits(config.promotionCount)} يصعدون',
          PQColors.success,
          Icons.trending_up,
        ),
      LeagueZone.safe => ('المنطقة الآمنة', PQColors.muted, Icons.remove),
      LeagueZone.demotion => (
          'منطقة الهبوط — آخر ${socialArabicDigits(config.demotionCount)} يهبطون',
          PQColors.danger,
          Icons.trending_down,
        ),
    };
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 8),
      child: Row(
        children: [
          Icon(icon, size: 17, color: color),
          const SizedBox(width: 6),
          Text(label,
              style: TextStyle(color: color, fontWeight: FontWeight.bold)),
          const SizedBox(width: 10),
          Expanded(child: Divider(color: color.withValues(alpha: 0.4))),
        ],
      ),
    );
  }

  Widget _entryRow(SocialLeagueEntry entry, LeagueZone zone,
      {required bool pinned}) {
    final zoneColor = switch (zone) {
      LeagueZone.promotion => PQColors.success,
      LeagueZone.safe => PQColors.muted,
      LeagueZone.demotion => PQColors.danger,
    };
    final medal = switch (entry.rank) {
      1 => '🥇',
      2 => '🥈',
      3 => '🥉',
      _ => null,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: entry.isMe
            ? PQColors.gold.withValues(alpha: 0.16)
            : PQColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: entry.isMe
              ? PQColors.gold
              : zoneColor.withValues(alpha: 0.45),
          width: entry.isMe ? 1.8 : 1,
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 40,
            child: Text(
              medal ?? socialArabicDigits(entry.rank),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: PQColors.white,
                fontSize: medal == null ? 17 : 22,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          SocialAvatar(
            name: entry.name,
            isOnline: entry.isOnline,
            size: 42,
            highlight: entry.isMe,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.isMe ? '${entry.name} (أنت)' : entry.name,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: PQColors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  'مستوى ${socialArabicDigits(entry.level)}',
                  style:
                      const TextStyle(color: PQColors.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          _rankDeltaChip(entry),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                socialArabicDigits(entry.points),
                style: const TextStyle(
                  color: PQColors.gold,
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Text('نقطة',
                  style: TextStyle(color: PQColors.muted, fontSize: 11)),
            ],
          ),
        ],
      ),
    );
  }

  /// سهم تغيّر الترتيب: ينزلق ويظهر بحركة عند تغيّر المركز.
  Widget _rankDeltaChip(SocialLeagueEntry entry) {
    final delta = entry.rankDelta;
    if (delta == 0) {
      return const Tooltip(
        message: 'المركز ثابت',
        child: Icon(Icons.remove, size: 18, color: PQColors.muted),
      );
    }
    final up = delta > 0;
    final color = up ? PQColors.success : PQColors.danger;
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(up ? Icons.arrow_upward : Icons.arrow_downward,
              size: 14, color: color),
          Text(
            socialArabicDigits(delta.abs()),
            style: TextStyle(color: color, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
    return Semantics(
      container: true,
      label: up
          ? 'صعد ${socialArabicDigits(delta)} مراكز'
          : 'هبط ${socialArabicDigits(delta.abs())} مراكز',
      child: ExcludeSemantics(
        child: TweenAnimationBuilder<double>(
        // يبدأ منزاحًا عكس اتجاه الحركة ثم يستقر في مكانه.
        tween: Tween(begin: up ? 10.0 : -10.0, end: 0),
        duration: quality.animates
            ? const Duration(milliseconds: 550)
            : Duration.zero,
        curve: Curves.easeOutBack,
        builder: (context, offset, child) => Transform.translate(
          offset: Offset(0, offset),
          child: Opacity(
            opacity: (1 - offset.abs() / 14).clamp(0.0, 1.0),
            child: child,
          ),
        ),
        child: chip,
        ),
      ),
    );
  }
}
