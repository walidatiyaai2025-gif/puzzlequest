import 'package:flutter/material.dart';

import '../../core/guide_policy.dart';
import '../../core/life_motion_policy.dart';
import '../../core/theme.dart';
import 'social_models.dart';
import 'social_shared.dart';

/// تبويب النادي: بطاقة النادي، الهدف الأسبوعي بشريط تقدّم متحرك،
/// وقائمة الأعضاء مرتّبة بنقاط الأسبوع.
///
/// كل الأرقام من الخادم؛ الشريط يعرض النسبة فقط ولا يمنح مكافأة الهدف.
class SocialClubTab extends StatelessWidget {
  const SocialClubTab({
    super.key,
    this.club,
    this.callbacks = const SocialCallbacks(),
    this.quality = LifeQuality.full,
  });

  /// `null` = اللاعب ليس في نادٍ بعد.
  final SocialClub? club;
  final SocialCallbacks callbacks;
  final LifeQuality quality;

  @override
  Widget build(BuildContext context) {
    final club = this.club;
    if (club == null) {
      return SocialEmptyState(
        title: 'لست في نادٍ بعد',
        message:
            'انضم إلى نادٍ لتتعاون مع الأعضاء على هدف أسبوعي مشترك '
            'وتتقاسموا المكافآت!',
        actionLabel: callbacks.onOpenClub == null ? null : 'ابحث عن نادٍ',
        onAction: callbacks.onOpenClub,
        expression: GuideExpression.happy,
        quality: quality,
      );
    }
    final members = club.membersByPoints;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _clubCard(club),
        const SizedBox(height: 14),
        _weeklyGoal(club),
        const SizedBox(height: 18),
        Text(
          'أعضاء النادي (${socialArabicDigits(members.length)})',
          style: const TextStyle(
            color: PQColors.white,
            fontSize: 17,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 10),
        if (members.isEmpty)
          const SocialCard(
            child: Text(
              'لا أعضاء لعرضهم بعد — ادعُ أصدقاءك للانضمام!',
              style: TextStyle(color: PQColors.muted),
            ),
          )
        else
          for (var i = 0; i < members.length; i++) ...[
            _memberRow(members[i], i + 1),
            const SizedBox(height: 8),
          ],
      ],
    );
  }

  Widget _clubCard(SocialClub club) {
    return SocialCard(
      highlight: true,
      child: Row(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: PQColors.gold.withValues(alpha: 0.2),
              border: Border.all(color: PQColors.gold, width: 2),
            ),
            alignment: Alignment.center,
            child: Text(club.emblemLabel,
                style: const TextStyle(fontSize: 30)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  club.name,
                  style: const TextStyle(
                    color: PQColors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    SocialLevelChip(level: club.level),
                    _stat(Icons.group,
                        '${socialArabicDigits(club.members.length)}/${socialArabicDigits(club.memberCapacity)} عضو'),
                    _stat(Icons.circle,
                        '${socialArabicDigits(club.onlineCount)} متصل'),
                  ],
                ),
              ],
            ),
          ),
          if (callbacks.onOpenClub != null)
            IconButton(
              tooltip: 'صفحة النادي',
              onPressed: callbacks.onOpenClub,
              icon: const Icon(Icons.chevron_left, color: PQColors.gold),
            ),
        ],
      ),
    );
  }

  Widget _stat(IconData icon, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: PQColors.success),
        const SizedBox(width: 4),
        Text(label,
            style: const TextStyle(color: PQColors.muted, fontSize: 13)),
      ],
    );
  }

  Widget _weeklyGoal(SocialClub club) {
    final reached = club.weeklyGoalReached;
    return SocialCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(reached ? Icons.celebration : Icons.flag,
                  color: PQColors.gold),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'الهدف الأسبوعي للنادي',
                  style: TextStyle(
                    color: PQColors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Text(
                '${socialArabicDigits(club.weeklyEarnedPoints)} / '
                '${socialArabicDigits(club.weeklyGoalPoints)} نقطة',
                style: const TextStyle(color: PQColors.gold),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: club.weeklyGoalProgress),
              duration: quality.animates
                  ? const Duration(milliseconds: 800)
                  : Duration.zero,
              curve: Curves.easeOutCubic,
              builder: (context, value, _) => LinearProgressIndicator(
                value: value,
                minHeight: 14,
                backgroundColor: PQColors.white.withValues(alpha: 0.12),
                valueColor: AlwaysStoppedAnimation(
                    reached ? PQColors.success : PQColors.gold),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            reached
                ? 'أنجزتم الهدف! المكافأة تصلكم من الخادم 🎉'
                : [
                    if (club.goalRewardLabel != null)
                      'المكافأة: ${club.goalRewardLabel}',
                    if (club.goalDeadlineLabel != null)
                      club.goalDeadlineLabel!,
                  ].join(' · '),
            style: TextStyle(
                color: reached ? PQColors.success : PQColors.muted),
          ),
        ],
      ),
    );
  }

  Widget _memberRow(SocialClubMember member, int position) {
    final medal = switch (position) {
      1 => '🥇',
      2 => '🥈',
      3 => '🥉',
      _ => null,
    };
    return SocialCard(
      highlight: member.isMe,
      child: Row(
        children: [
          SizedBox(
            width: 34,
            child: Text(
              medal ?? socialArabicDigits(position),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: PQColors.white,
                fontSize: medal == null ? 15 : 20,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          SocialAvatar(
              name: member.name,
              isOnline: member.isOnline,
              highlight: member.isMe),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  member.isMe ? '${member.name} (أنت)' : member.name,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: PQColors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  [
                    'مستوى ${socialArabicDigits(member.level)}',
                    if (member.roleLabel != null) member.roleLabel!,
                    member.isOnline ? 'متصل الآن' : 'غير متصل',
                  ].join(' · '),
                  style:
                      const TextStyle(color: PQColors.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                socialArabicDigits(member.weeklyPoints),
                style: const TextStyle(
                  color: PQColors.gold,
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Text('نقطة هذا الأسبوع',
                  style: TextStyle(color: PQColors.muted, fontSize: 11)),
            ],
          ),
        ],
      ),
    );
  }
}
