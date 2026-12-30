import 'package:flutter/material.dart';

import '../../core/guide_policy.dart';
import '../../core/life_motion_policy.dart';
import '../../core/theme.dart';
import 'social_models.dart';
import 'social_shared.dart';

/// تبويب الأصدقاء: نقطة اتصال، مستوى، وزر هدية مع عدّاد cooldown.
///
/// إرسال الهدية لا يحدث هنا: الزر يستدعي [SocialCallbacks.onSendGift]
/// ولا يُظهر «أُرسلت» إلا إذا أعاد المضيف `true` (تأكيد الخادم).
class SocialFriendsTab extends StatefulWidget {
  const SocialFriendsTab({
    super.key,
    this.friends = const [],
    this.callbacks = const SocialCallbacks(),
    this.now,
    this.quality = LifeQuality.full,
  });

  final List<SocialFriend> friends;
  final SocialCallbacks callbacks;

  /// وقت قابل للحقن للاختبارات؛ الافتراضي وقت الجهاز عند البناء.
  final DateTime? now;
  final LifeQuality quality;

  @override
  State<SocialFriendsTab> createState() => _SocialFriendsTabState();
}

class _SocialFriendsTabState extends State<SocialFriendsTab> {
  final _busyIds = <String>{};

  /// أصدقاء أكّد الخادم إرسال هدية لهم في هذه الجلسة (حتى التحديث).
  final _sentIds = <String>{};
  String? _notice;

  DateTime get _now => widget.now ?? DateTime.now();

  List<SocialFriend> get _sorted {
    final list = [...widget.friends]
      ..sort((a, b) {
        if (a.isOnline != b.isOnline) return a.isOnline ? -1 : 1;
        return b.level.compareTo(a.level);
      });
    return list;
  }

  Future<void> _send(SocialFriend friend) async {
    final send = widget.callbacks.onSendGift;
    if (send == null || _busyIds.contains(friend.id)) return;
    setState(() {
      _busyIds.add(friend.id);
      _notice = null;
    });
    var confirmed = false;
    try {
      confirmed = await send(friend);
    } catch (_) {
      confirmed = false;
    }
    if (!mounted) return;
    setState(() {
      _busyIds.remove(friend.id);
      if (confirmed) _sentIds.add(friend.id);
      _notice = confirmed
          ? 'أُرسلت هديتك إلى ${friend.name} 🎁'
          : 'تعذّر إرسال الهدية الآن. حاول مجددًا بعد قليل.';
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.friends.isEmpty) {
      return SocialEmptyState(
        title: 'لا أصدقاء بعد',
        message:
            'أنا نور 🦉 ادعُ أصدقاءك للعب معًا، وتبادلوا الهدايا والتحديات!',
        actionLabel:
            widget.callbacks.onInviteFriend == null ? null : 'ادعُ صديقًا',
        onAction: widget.callbacks.onInviteFriend,
        expression: GuideExpression.happy,
        quality: widget.quality,
      );
    }
    final online = widget.friends.where((f) => f.isOnline).length;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
          child: Row(
            children: [
              const Icon(Icons.people, color: PQColors.gold, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${socialArabicDigits(widget.friends.length)} صديقًا · '
                  '${socialArabicDigits(online)} متصل الآن',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: PQColors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              if (widget.callbacks.onInviteFriend != null)
                TextButton.icon(
                  onPressed: widget.callbacks.onInviteFriend,
                  icon: const Icon(Icons.person_add, size: 18),
                  label: const Text('دعوة'),
                ),
            ],
          ),
        ),
        if (_notice != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text(
              _notice!,
              style: const TextStyle(color: PQColors.gold),
            ),
          ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: _sorted.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, index) => _friendCard(_sorted[index]),
          ),
        ),
      ],
    );
  }

  Widget _friendCard(SocialFriend friend) {
    final cooldown = friend.giftCooldown(_now);
    final sent = _sentIds.contains(friend.id);
    final busy = _busyIds.contains(friend.id);
    final canSend = widget.callbacks.onSendGift != null &&
        cooldown == Duration.zero &&
        !sent &&
        !busy;
    return SocialCard(
      child: Row(
        children: [
          SocialAvatar(name: friend.name, isOnline: friend.isOnline),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        friend.name,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: PQColors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: SocialLevelChip(level: friend.level),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  friend.isOnline
                      ? 'متصل الآن'
                      : (friend.lastSeenLabel ?? 'غير متصل'),
                  style: TextStyle(
                    color:
                        friend.isOnline ? PQColors.success : PQColors.muted,
                    fontSize: 13,
                  ),
                ),
                if (friend.clubName != null)
                  Text(
                    '🏰 ${friend.clubName}',
                    style:
                        const TextStyle(color: PQColors.muted, fontSize: 12),
                  ),
              ],
            ),
          ),
          if (widget.callbacks.onChallengeFriend != null)
            IconButton(
              tooltip: 'تحدَّ ${friend.name}',
              onPressed: () => widget.callbacks.onChallengeFriend!(friend),
              icon: const Icon(Icons.sports_esports, color: PQColors.gold),
            ),
          const SizedBox(width: 4),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: FilledButton.icon(
            onPressed: canSend ? () => _send(friend) : null,
            icon: busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(sent ? Icons.check : Icons.card_giftcard, size: 18),
            label: Text(
              sent
                  ? 'أُرسلت'
                  : cooldown > Duration.zero
                      ? socialArabicDigits(socialCooldownLabel(cooldown))
                      : 'هدية',
            ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
