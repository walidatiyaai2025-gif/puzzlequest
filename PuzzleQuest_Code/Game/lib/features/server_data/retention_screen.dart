/// Retention hub (مركز المكافآت): one Arabic RTL entry point to the
/// daily reward, wheel, missions, daily challenge, achievements,
/// season and weekend bonus. Presentation only — state comes from
/// `GET retention` via [RetentionData], every tap routes to the screen
/// that owns the action, and nothing is granted here.
import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'server_data_models.dart';

class RetentionScreen extends StatelessWidget {
  const RetentionScreen({
    super.key,
    required this.data,
    this.loading = false,
    this.onDailyReward,
    this.onWheel,
    this.onMissions,
    this.onDailyChallenge,
    this.onAchievements,
    this.onEvents,
    this.onWeekendClaim,
    this.onBack,
  });

  final RetentionData data;
  final bool loading;
  final VoidCallback? onDailyReward;
  final VoidCallback? onWheel;
  final VoidCallback? onMissions;
  final VoidCallback? onDailyChallenge;
  final VoidCallback? onAchievements;
  final VoidCallback? onEvents;

  /// Claims the weekend bonus on the server; host refreshes [data].
  final VoidCallback? onWeekendClaim;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: PQColors.background,
        appBar: AppBar(
          backgroundColor: PQColors.background,
          foregroundColor: PQColors.white,
          title: const Text('مركز المكافآت'),
          centerTitle: true,
          leading: onBack == null
              ? null
              : IconButton(
                  icon: const Icon(Icons.arrow_back), onPressed: onBack),
        ),
        body: loading
            ? const Center(
                child: CircularProgressIndicator(
                    key: ValueKey('retention-loading')))
            : ListView(
                key: const ValueKey('retention-scroll'),
                padding: const EdgeInsets.all(PQSpace.x4),
                children: [
                  if (data.streakDays > 0)
                    _tile(
                      keyName: 'retention-streak',
                      icon: Icons.local_fire_department_rounded,
                      title: 'سلسلة اللعب: ${data.streakDays} يوم',
                      subtitle: 'العب كل يوم للحفاظ على السلسلة',
                      badge: 0,
                      onTap: onWheel,
                    ),
                  _tile(
                    keyName: 'retention-daily-reward',
                    icon: Icons.card_giftcard_rounded,
                    title: 'المكافأة اليومية',
                    subtitle: data.dailyClaimedToday
                        ? 'استلمتها اليوم — عد غدًا'
                        : 'مكافأة اليوم ${data.dailyNextDay} بانتظارك',
                    badge: data.dailyClaimedToday ? 0 : 1,
                    onTap: onDailyReward,
                  ),
                  _tile(
                    keyName: 'retention-wheel',
                    icon: Icons.donut_large_rounded,
                    title: 'عجلة الحظ اليومية',
                    subtitle: data.wheelFreeSpin
                        ? 'لديك دورة مجانية الآن'
                        : 'الدورة المجانية التالية غدًا',
                    badge: data.wheelFreeSpin ? 1 : 0,
                    onTap: onWheel,
                  ),
                  _tile(
                    keyName: 'retention-missions',
                    icon: Icons.track_changes_rounded,
                    title: 'المهام',
                    subtitle: data.missionsClaimable > 0
                        ? '${data.missionsClaimable} مهمة جاهزة للاستلام'
                        : '${data.missionsTotal} مهمة نشطة',
                    badge: data.missionsClaimable,
                    onTap: onMissions,
                  ),
                  _tile(
                    keyName: 'retention-daily-challenge',
                    icon: Icons.calendar_today_rounded,
                    title: 'تحدي اليوم',
                    subtitle: data.dailyChallengeDone
                        ? 'أنجزت تحدي اليوم'
                        : data.dailyChallengeAvailable
                            ? 'مرحلة اليوم بانتظارك'
                            : 'غير متاح حاليًا',
                    badge: 0,
                    onTap: onDailyChallenge,
                  ),
                  _tile(
                    keyName: 'retention-achievements',
                    icon: Icons.emoji_events_rounded,
                    title: 'الإنجازات',
                    subtitle: data.achievementsClaimable > 0
                        ? '${data.achievementsClaimable} إنجاز جاهز للاستلام'
                        : 'تقدّمك محفوظ على الخادم',
                    badge: data.achievementsClaimable,
                    onTap: onAchievements,
                  ),
                  _tile(
                    keyName: 'retention-season',
                    icon: Icons.workspace_premium_rounded,
                    title: data.seasonTitleAr.isEmpty
                        ? 'موسم الأسبوع'
                        : data.seasonTitleAr,
                    subtitle: 'نقاط الموسم: ${data.seasonXp}',
                    badge: 0,
                    onTap: onEvents,
                  ),
                  if (data.weekendClaimable)
                    _tile(
                      keyName: 'retention-weekend',
                      icon: Icons.weekend_rounded,
                      title: 'مكافأة نهاية الأسبوع',
                      subtitle: 'هدية الأسبوع جاهزة للاستلام الآن',
                      badge: 1,
                      onTap: onWeekendClaim,
                    ),
                ],
              ),
      ),
    );
  }

  Widget _tile({
    required String keyName,
    required IconData icon,
    required String title,
    required String subtitle,
    required int badge,
    required VoidCallback? onTap,
  }) {
    return Card(
      color: PQColors.surface,
      margin: const EdgeInsets.only(bottom: PQSpace.x3),
      child: ListTile(
        key: ValueKey(keyName),
        minTileHeight: PQSpace.minTouch,
        leading: Icon(icon, color: PQColors.gold, size: 30),
        title: Text(title,
            style: const TextStyle(
                color: PQColors.white, fontWeight: FontWeight.bold)),
        subtitle:
            Text(subtitle, style: const TextStyle(color: PQColors.muted)),
        trailing: badge > 0
            ? Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: PQColors.danger,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text('$badge',
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.bold)),
              )
            : const Icon(Icons.chevron_left, color: PQColors.muted),
        onTap: onTap,
      ),
    );
  }
}
