import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'achievements_grid.dart';
import 'avatar_frame.dart';
import 'badge_detail_sheet.dart';
import 'collection_album.dart';
import 'frame_picker.dart';
import 'profile_models.dart';
import 'profile_theme.dart';
import 'share_card.dart';
import 'stats_dashboard.dart';

/// Full profile screen: avatar + selectable frames, stats dashboard,
/// achievements grid and collection album, in Arabic RTL.
///
/// All data arrives via [data]; every mutation is a callback for the host:
/// frame selection ([onFrameSelected]), achievement claiming
/// ([onClaimAchievement] — server-authoritative, never granted here) and
/// sharing ([onShareCardPng] receives rendered PNG bytes). When callbacks are
/// null the corresponding actions are disabled/hidden gracefully.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.data,
    this.avatarImage,
    this.onFrameSelected,
    this.onLockedFrameTap,
    this.onClaimAchievement,
    this.onShareCardPng,
    this.showAppBar = true,
  });

  final ProfileData data;
  final ImageProvider<Object>? avatarImage;
  final ValueChanged<AvatarFrameOption>? onFrameSelected;
  final ValueChanged<AvatarFrameOption>? onLockedFrameTap;
  final ValueChanged<ProfileAchievement>? onClaimAchievement;

  /// Receives PNG bytes of the share card when the player confirms sharing.
  final ValueChanged<Uint8List>? onShareCardPng;
  final bool showAppBar;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _showFramePicker = false;

  ProfileData get data => widget.data;

  Future<void> _openSharePreview() async {
    final boundaryKey = GlobalKey();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: ProfilePalette.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          title: const Text(
            'بطاقة المشاركة',
            style: TextStyle(
              color: ProfilePalette.white,
              fontWeight: FontWeight.w900,
            ),
          ),
          content: SingleChildScrollView(
            child: RepaintBoundary(
              key: boundaryKey,
              child: ProfileShareCard(
                data: data,
                avatarImage: widget.avatarImage,
                width: 300,
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('إغلاق'),
            ),
            FilledButton.icon(
              onPressed: widget.onShareCardPng == null
                  ? null
                  : () async {
                      final bytes = await captureShareCardPng(boundaryKey);
                      if (!dialogContext.mounted) return;
                      Navigator.of(dialogContext).pop();
                      if (bytes != null) widget.onShareCardPng!(bytes);
                    },
              icon: const Icon(Icons.share_rounded, size: 18),
              label: const Text('مشاركة'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final claimReady = data.claimReadyCount;
    final body = Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF2A1660), ProfilePalette.background],
          ),
        ),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            _ProfileHeader(
              data: data,
              avatarImage: widget.avatarImage,
              onAvatarTap: () =>
                  setState(() => _showFramePicker = !_showFramePicker),
              onShareTap: _openSharePreview,
            ),
            AnimatedCrossFade(
              duration: const Duration(milliseconds: 280),
              crossFadeState: _showFramePicker
                  ? CrossFadeState.showSecond
                  : CrossFadeState.showFirst,
              firstChild: const SizedBox(width: double.infinity),
              secondChild: Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const ProfileSectionTitle(
                      title: 'اختر إطار صورتك',
                      icon: Icons.filter_frames_rounded,
                    ),
                    const SizedBox(height: 8),
                    AvatarFramePicker(
                      frames: data.frames,
                      selected: data.selectedFrame,
                      initials: data.initials,
                      image: widget.avatarImage,
                      onSelected: widget.onFrameSelected,
                      onLockedTap: widget.onLockedFrameTap ??
                          (option) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  option.unlockHint ??
                                      'هذا الإطار مقفل حاليًا',
                                ),
                              ),
                            );
                          },
                    ),
                  ],
                ),
              ),
            ),
            if (claimReady > 0) ...[
              const SizedBox(height: 16),
              _ClaimReadyBanner(count: claimReady),
            ],
            const SizedBox(height: 22),
            const ProfileSectionTitle(
              title: 'إحصائياتي',
              icon: Icons.bar_chart_rounded,
            ),
            const SizedBox(height: 10),
            StatsDashboard(stats: data.stats),
            const SizedBox(height: 22),
            ProfileSectionTitle(
              title: 'الإنجازات',
              icon: Icons.emoji_events_rounded,
              trailing: Text(
                '${data.unlockedAchievementCount} / ${data.achievements.length}',
                style: const TextStyle(
                  color: ProfilePalette.gold,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(height: 10),
            AchievementsGrid(
              achievements: data.achievements,
              onClaim: widget.onClaimAchievement,
              onTap: (achievement) => showBadgeDetailSheet(
                context,
                achievement: achievement,
                onClaim: widget.onClaimAchievement,
              ),
            ),
            const SizedBox(height: 22),
            ProfileSectionTitle(
              title: 'ألبوم الملصقات',
              icon: Icons.collections_bookmark_rounded,
              trailing: Text(
                '${data.unlockedStickers} / ${data.totalStickers}',
                style: const TextStyle(
                  color: ProfilePalette.gold,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(height: 10),
            CollectionAlbum(
              pages: data.collectionPages,
              onStickerTap: (page, sticker) => showStickerDetailSheet(
                context,
                sticker: sticker,
                worldName: page.worldName,
              ),
            ),
          ],
        ),
      ),
    );

    if (!widget.showAppBar) return body;
    return Scaffold(
      backgroundColor: ProfilePalette.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        title: const Text(
          'ملفي الشخصي',
          style: TextStyle(fontWeight: FontWeight.w900),
        ),
      ),
      body: body,
    );
  }
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({
    required this.data,
    required this.avatarImage,
    required this.onAvatarTap,
    required this.onShareTap,
  });

  final ProfileData data;
  final ImageProvider<Object>? avatarImage;
  final VoidCallback onAvatarTap;
  final VoidCallback onShareTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            InkWell(
              onTap: onAvatarTap,
              customBorder: const CircleBorder(),
              child: ProfileAvatar(
                initials: data.initials,
                image: avatarImage,
                frame: data.selectedFrame,
                level: data.level,
                levelProgress: data.levelFraction,
                size: 128,
              ),
            ),
            PositionedDirectional(
              bottom: 6,
              end: -6,
              child: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: ProfilePalette.primary,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: ProfilePalette.background,
                    width: 2,
                  ),
                ),
                child: const Icon(
                  Icons.edit_rounded,
                  size: 15,
                  color: ProfilePalette.white,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Text(
          data.displayName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: ProfilePalette.white,
            fontSize: 26,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 2),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.workspace_premium_rounded,
                size: 17, color: ProfilePalette.gold),
            const SizedBox(width: 4),
            Text(
              data.title,
              style: const TextStyle(
                color: ProfilePalette.gold,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'المستوى ${data.level} — تبقّى '
          '${((1 - data.levelFraction) * 100).round()}٪ للمستوى التالي',
          style: const TextStyle(color: ProfilePalette.muted, fontSize: 13),
        ),
        const SizedBox(height: 14),
        OutlinedButton.icon(
          onPressed: onShareTap,
          icon: const Icon(Icons.share_rounded, size: 18),
          label: const Text('شارك بطاقتي'),
          style: OutlinedButton.styleFrom(
            foregroundColor: ProfilePalette.gold,
            side: const BorderSide(color: ProfilePalette.gold),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          ),
        ),
      ],
    );
  }
}

class _ClaimReadyBanner extends StatelessWidget {
  const _ClaimReadyBanner({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFFFE29A), ProfilePalette.gold],
        ),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          const Icon(Icons.card_giftcard_rounded,
              color: Color(0xFF4A2E00), size: 26),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              count == 1
                  ? 'لديك مكافأة إنجاز جاهزة للاستلام!'
                  : 'لديك $count مكافآت إنجاز جاهزة للاستلام!',
              style: const TextStyle(
                color: Color(0xFF4A2E00),
                fontSize: 15,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
