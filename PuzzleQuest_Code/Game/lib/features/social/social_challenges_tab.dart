import 'package:flutter/material.dart';

import '../../core/guide_policy.dart';
import '../../core/life_motion_policy.dart';
import '../../core/theme.dart';
import 'social_models.dart';
import 'social_shared.dart';

/// تبويب التحديات: واردة (قبول/رفض)، صادرة وجارية، ونتائج سباقات منتهية.
///
/// القبول والرفض عبر callbacks المضيف؛ لا يتغيّر العرض إلا بعد تأكيد
/// الخادم (`true`). النتائج والنقاط تُعرض كما أرسلها الخادم فقط.
class SocialChallengesTab extends StatefulWidget {
  const SocialChallengesTab({
    super.key,
    this.challenges = const [],
    this.callbacks = const SocialCallbacks(),
    this.quality = LifeQuality.full,
  });

  final List<SocialChallenge> challenges;
  final SocialCallbacks callbacks;
  final LifeQuality quality;

  @override
  State<SocialChallengesTab> createState() => _SocialChallengesTabState();
}

class _SocialChallengesTabState extends State<SocialChallengesTab> {
  final _busyIds = <String>{};

  /// حالة مؤكدة من الخادم في هذه الجلسة حتى يعيد المضيف التحميل.
  final _confirmedStatus = <String, SocialChallengeStatus>{};
  String? _notice;

  SocialChallengeStatus _statusOf(SocialChallenge c) =>
      _confirmedStatus[c.id] ?? c.status;

  Future<void> _decide(SocialChallenge challenge, bool accept) async {
    final action = accept
        ? widget.callbacks.onAcceptChallenge
        : widget.callbacks.onDeclineChallenge;
    if (action == null || _busyIds.contains(challenge.id)) return;
    setState(() {
      _busyIds.add(challenge.id);
      _notice = null;
    });
    var confirmed = false;
    try {
      confirmed = await action(challenge);
    } catch (_) {
      confirmed = false;
    }
    if (!mounted) return;
    setState(() {
      _busyIds.remove(challenge.id);
      if (confirmed) {
        _confirmedStatus[challenge.id] = accept
            ? SocialChallengeStatus.accepted
            : SocialChallengeStatus.declined;
      }
      _notice = confirmed
          ? (accept
              ? 'قبلت تحدي ${challenge.opponentName}! بالتوفيق 🏁'
              : 'رفضت تحدي ${challenge.opponentName}.')
          : 'تعذّر تنفيذ القرار الآن. حاول مجددًا.';
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.challenges.isEmpty) {
      return SocialEmptyState(
        title: 'لا تحديات بعد',
        message:
            'تحدَّ صديقًا في سباق مراحل من تبويب الأصدقاء، '
            'ولنرَ من الأسرع في حل الألغاز!',
        expression: GuideExpression.thinking,
        quality: widget.quality,
      );
    }
    final incoming = widget.challenges
        .where((c) =>
            c.direction == SocialChallengeDirection.incoming &&
            _statusOf(c) == SocialChallengeStatus.pending)
        .toList();
    final active = widget.challenges
        .where((c) =>
            _statusOf(c) == SocialChallengeStatus.accepted ||
            _statusOf(c) == SocialChallengeStatus.running ||
            (c.direction == SocialChallengeDirection.outgoing &&
                _statusOf(c) == SocialChallengeStatus.pending))
        .toList();
    final finished = widget.challenges
        .where((c) =>
            _statusOf(c) == SocialChallengeStatus.finished ||
            _statusOf(c) == SocialChallengeStatus.declined ||
            _statusOf(c) == SocialChallengeStatus.expired)
        .toList();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_notice != null) ...[
          Text(_notice!, style: const TextStyle(color: PQColors.gold)),
          const SizedBox(height: 10),
        ],
        if (incoming.isNotEmpty) ...[
          _sectionTitle('📩 تحديات واردة', incoming.length),
          for (final c in incoming) ...[
            _challengeCard(c),
            const SizedBox(height: 10),
          ],
        ],
        if (active.isNotEmpty) ...[
          _sectionTitle('🏁 جارية وبانتظار الرد', active.length),
          for (final c in active) ...[
            _challengeCard(c),
            const SizedBox(height: 10),
          ],
        ],
        if (finished.isNotEmpty) ...[
          _sectionTitle('🏆 نتائج سابقة', finished.length),
          for (final c in finished) ...[
            _challengeCard(c),
            const SizedBox(height: 10),
          ],
        ],
      ],
    );
  }

  Widget _sectionTitle(String title, int count) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10, top: 6),
      child: Text(
        '$title (${socialArabicDigits(count)})',
        style: const TextStyle(
          color: PQColors.white,
          fontSize: 17,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  String _statusLabel(SocialChallenge c) => switch (_statusOf(c)) {
        SocialChallengeStatus.pending =>
          c.direction == SocialChallengeDirection.incoming
              ? 'بانتظار قرارك'
              : 'بانتظار رد الخصم',
        SocialChallengeStatus.accepted => 'تم القبول — استعد للسباق',
        SocialChallengeStatus.declined => 'تم الرفض',
        SocialChallengeStatus.running => 'السباق جارٍ الآن',
        SocialChallengeStatus.finished => c.iWon == true
            ? 'فزت! 🎉'
            : c.iWon == false
                ? 'فاز الخصم — حظ أوفر في القادم'
                : 'انتهى السباق',
        SocialChallengeStatus.expired => 'انتهت مهلة التحدي',
      };

  Widget _challengeCard(SocialChallenge challenge) {
    final status = _statusOf(challenge);
    final actionable = challenge.direction ==
            SocialChallengeDirection.incoming &&
        status == SocialChallengeStatus.pending;
    final busy = _busyIds.contains(challenge.id);
    return SocialCard(
      highlight: actionable,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SocialAvatar(name: challenge.opponentName),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      challenge.direction ==
                              SocialChallengeDirection.incoming
                          ? '${challenge.opponentName} يتحداك!'
                          : 'تحديك ضد ${challenge.opponentName}',
                      style: const TextStyle(
                        color: PQColors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      _statusLabel(challenge),
                      style: TextStyle(
                        color: status == SocialChallengeStatus.finished &&
                                challenge.iWon == true
                            ? PQColors.success
                            : PQColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.emoji_events, color: PQColors.gold),
            ],
          ),
          if (challenge.levelLabel != null ||
              challenge.stakeLabel != null ||
              challenge.deadlineLabel != null) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (challenge.levelLabel != null)
                  _infoChip(Icons.extension, challenge.levelLabel!),
                if (challenge.stakeLabel != null)
                  _infoChip(Icons.monetization_on, challenge.stakeLabel!),
                if (challenge.deadlineLabel != null)
                  _infoChip(Icons.timer, challenge.deadlineLabel!),
              ],
            ),
          ],
          if (challenge.hasResult) ...[
            const SizedBox(height: 12),
            _raceResult(challenge),
          ],
          if (actionable) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: busy ||
                            widget.callbacks.onAcceptChallenge == null
                        ? null
                        : () => _decide(challenge, true),
                    icon: busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.flag, size: 18),
                    label: const Text('قبول التحدي'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    onPressed: busy ||
                            widget.callbacks.onDeclineChallenge == null
                        ? null
                        : () => _decide(challenge, false),
                    child: const Text('رفض'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _infoChip(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: PQColors.primary.withValues(alpha: 0.22),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: PQColors.gold),
          const SizedBox(width: 5),
          Text(label,
              style: const TextStyle(color: PQColors.white, fontSize: 13)),
        ],
      ),
    );
  }

  /// شريط نتيجة السباق: نسبتا النقطتين كما أرسلهما الخادم (عرض فقط).
  Widget _raceResult(SocialChallenge challenge) {
    final mine = challenge.myScore!;
    final theirs = challenge.opponentScore!;
    final total = mine + theirs;
    final myShare = total <= 0 ? 0.5 : mine / total;
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('أنت: ${socialArabicDigits(mine)}',
                style: const TextStyle(
                    color: PQColors.success, fontWeight: FontWeight.bold)),
            Text(
                '${challenge.opponentName}: ${socialArabicDigits(theirs)}',
                style: const TextStyle(
                    color: PQColors.danger, fontWeight: FontWeight.bold)),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.5, end: myShare),
            duration: widget.quality.animates
                ? const Duration(milliseconds: 650)
                : Duration.zero,
            curve: Curves.easeOutCubic,
            builder: (context, share, _) => Row(
              children: [
                Expanded(
                  flex: (share * 1000).round().clamp(1, 999),
                  child: Container(height: 12, color: PQColors.success),
                ),
                Expanded(
                  flex: ((1 - share) * 1000).round().clamp(1, 999),
                  child: Container(height: 12, color: PQColors.danger),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
