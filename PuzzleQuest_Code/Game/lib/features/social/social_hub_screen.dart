import 'package:flutter/material.dart';

import '../../core/life_motion_policy.dart';
import '../../core/theme.dart';
import 'social_challenges_tab.dart';
import 'social_club_tab.dart';
import 'social_friends_tab.dart';
import 'social_gifts_tab.dart';
import 'social_league_tab.dart';
import 'social_models.dart';

/// مركز التواصل الاجتماعي: أصدقاء، هدايا، تحديات، نادٍ، دوري.
///
/// شاشة عرض وcallbacks فقط — لا اتصال بالخادم ولا منح محلي هنا.
/// المضيف يمرّر البيانات من الخادم عبر المُنشئ ويستقبل الإجراءات عبر
/// [SocialCallbacks]، ويعيد البناء ببيانات محدّثة بعد كل تأكيد.
/// العربية وRTL افتراضيًا مهما كانت لغة التطبيق الحالية لهذه الشاشة.
class SocialHubScreen extends StatefulWidget {
  const SocialHubScreen({
    super.key,
    this.friends = const [],
    this.gifts = const [],
    this.challenges = const [],
    this.club,
    this.leagueEntries = const [],
    this.leagueConfig = const SocialLeagueConfig(),
    this.callbacks = const SocialCallbacks(),
    this.initialTab = 0,
    this.now,
    this.quality = LifeQuality.full,
    this.onBack,
  });

  final List<SocialFriend> friends;
  final List<SocialGift> gifts;
  final List<SocialChallenge> challenges;
  final SocialClub? club;
  final List<SocialLeagueEntry> leagueEntries;
  final SocialLeagueConfig leagueConfig;
  final SocialCallbacks callbacks;

  /// 0 أصدقاء، 1 هدايا، 2 تحديات، 3 نادٍ، 4 دوري.
  final int initialTab;

  /// وقت قابل للحقن (عدّادات الهدايا/الاختبارات).
  final DateTime? now;
  final LifeQuality quality;

  /// زر الرجوع؛ إن غاب يُستخدم `Navigator.maybePop`.
  final VoidCallback? onBack;

  @override
  State<SocialHubScreen> createState() => _SocialHubScreenState();
}

class _SocialHubScreenState extends State<SocialHubScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: 5,
    vsync: this,
    initialIndex: widget.initialTab.clamp(0, 4),
  );
  bool _refreshing = false;

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final refresh = widget.callbacks.onRefresh;
    if (refresh == null || _refreshing) return;
    setState(() => _refreshing = true);
    try {
      await refresh();
    } catch (_) {
      // المضيف مسؤول عن إظهار خطأ التحميل؛ هنا نوقف الدوّار فقط.
    }
    if (mounted) setState(() => _refreshing = false);
  }

  Widget _tab(String label, IconData icon, int badge) {
    return Tab(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 19),
          const SizedBox(width: 5),
          Text(label),
          if (badge > 0) ...[
            const SizedBox(width: 5),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: PQColors.danger,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                socialArabicDigits(badge),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final giftBadge = widget.gifts.where((g) => !g.claimed).length;
    final challengeBadge =
        widget.challenges.where((c) => c.isActionable).length;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: PQColors.background,
        appBar: AppBar(
          backgroundColor: PQColors.background,
          foregroundColor: PQColors.white,
          elevation: 0,
          leading: IconButton(
            tooltip: 'رجوع',
            icon: const Icon(Icons.arrow_back),
            onPressed:
                widget.onBack ?? () => Navigator.of(context).maybePop(),
          ),
          title: const Text(
            'مركز الأصدقاء',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          actions: [
            if (widget.callbacks.onRefresh != null)
              IconButton(
                tooltip: 'تحديث',
                onPressed: _refreshing ? null : _refresh,
                icon: _refreshing
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh),
              ),
          ],
          bottom: TabBar(
            controller: _tabs,
            isScrollable: true,
            tabAlignment: TabAlignment.center,
            labelColor: PQColors.gold,
            unselectedLabelColor: PQColors.muted,
            indicatorColor: PQColors.gold,
            tabs: [
              _tab('الأصدقاء', Icons.people, 0),
              _tab('الهدايا', Icons.card_giftcard, giftBadge),
              _tab('التحديات', Icons.sports_esports, challengeBadge),
              _tab('النادي', Icons.castle, 0),
              _tab('الدوري', Icons.emoji_events, 0),
            ],
          ),
        ),
        body: TabBarView(
          controller: _tabs,
          children: [
            SocialFriendsTab(
              friends: widget.friends,
              callbacks: widget.callbacks,
              now: widget.now,
              quality: widget.quality,
            ),
            SocialGiftsTab(
              gifts: widget.gifts,
              callbacks: widget.callbacks,
              quality: widget.quality,
            ),
            SocialChallengesTab(
              challenges: widget.challenges,
              callbacks: widget.callbacks,
              quality: widget.quality,
            ),
            SocialClubTab(
              club: widget.club,
              callbacks: widget.callbacks,
              quality: widget.quality,
            ),
            SocialLeagueTab(
              entries: widget.leagueEntries,
              config: widget.leagueConfig,
              quality: widget.quality,
            ),
          ],
        ),
      ),
    );
  }
}
