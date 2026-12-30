import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'events_models.dart';

/// Season pass track (تذكرة الموسم): free + premium reward rows per tier.
///
/// Presentation only. XP, premium ownership and claim flags are
/// server-provided via [state]; tapping a glowing claim button fires
/// [onClaim] and the host must ask the server to grant and then rebuild
/// with fresh state — this widget never marks anything claimed locally.
/// [onUnlockPremium] opens the host's purchase flow (outside this UI).
class SeasonPassScreen extends StatelessWidget {
  const SeasonPassScreen({
    super.key,
    required this.state,
    required this.now,
    this.onClaim,
    this.onUnlockPremium,
    this.onBack,
  });

  final SeasonPassState state;
  final DateTime now;

  /// (tier, premium) — host performs the server claim.
  final void Function(SeasonTier tier, bool premium)? onClaim;
  final VoidCallback? onUnlockPremium;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: PQColors.background,
        appBar: AppBar(
          backgroundColor: PQColors.surface,
          foregroundColor: PQColors.white,
          title: Text(state.seasonTitleAr),
          leading: onBack == null
              ? null
              : IconButton(
                  icon: const Icon(Icons.arrow_back), onPressed: onBack),
        ),
        body: ListView(
          padding: const EdgeInsets.all(PQSpace.x4),
          children: [
            _header(),
            const SizedBox(height: PQSpace.x4),
            const Row(
              children: [
                Expanded(
                  child: Text('المسار المجاني',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: PQColors.muted, fontWeight: FontWeight.bold)),
                ),
                SizedBox(width: 56),
                Expanded(
                  child: Text('المسار المميز',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: PQColors.gold, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
            const SizedBox(height: PQSpace.x2),
            for (final tier in state.tiers) _tierRow(tier),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    final remaining = state.endsAt.difference(now);
    return Container(
      padding: const EdgeInsets.all(PQSpace.x4),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [PQColors.primary, PQColors.surface],
        ),
        borderRadius: BorderRadius.circular(PQRadii.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.emoji_events, color: PQColors.gold),
              const SizedBox(width: PQSpace.x2),
              Expanded(
                child: Text(
                  'المستوى ${state.currentTier} من ${state.tiers.length}',
                  style: const TextStyle(
                    color: PQColors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              if (state.claimableCount > 0)
                Chip(
                  label: Text('${state.claimableCount} جائزة جاهزة'),
                  backgroundColor: PQColors.gold,
                ),
            ],
          ),
          const SizedBox(height: PQSpace.x3),
          ClipRRect(
            borderRadius: BorderRadius.circular(PQRadii.small),
            child: LinearProgressIndicator(
              key: const Key('season-xp-progress'),
              value: state.progressToNextTier,
              minHeight: 12,
              backgroundColor: PQColors.background,
              valueColor: const AlwaysStoppedAnimation(PQColors.gold),
            ),
          ),
          const SizedBox(height: PQSpace.x2),
          Text(
            state.isMaxed
                ? 'أكملت كل مستويات الموسم! نقاط الخبرة: ${state.currentXp}'
                : 'نقاط الخبرة: ${state.currentXp} • يتبقى ${state.xpToNextTier} للمستوى التالي',
            style: const TextStyle(color: PQColors.white),
          ),
          Text(
            remaining.isNegative
                ? 'انتهى الموسم'
                : 'ينتهي الموسم خلال ${formatCountdownAr(remaining)}',
            style: const TextStyle(color: PQColors.muted),
          ),
          if (!state.premiumOwned) ...[
            const SizedBox(height: PQSpace.x3),
            FilledButton.icon(
              key: const Key('season-unlock-premium'),
              onPressed: onUnlockPremium,
              icon: const Icon(Icons.lock_open),
              label: const Text('افتح المسار المميز'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _tierRow(SeasonTier tier) {
    final unlocked = state.isUnlocked(tier);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: PQSpace.x1),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(child: _rewardCard(tier, premium: false)),
          SizedBox(
            width: 56,
            child: Column(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: unlocked ? PQColors.gold : PQColors.surface,
                    border: Border.all(
                      color: unlocked ? PQColors.gold : PQColors.muted,
                      width: 2,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '${tier.tier}',
                    style: TextStyle(
                      color: unlocked ? PQColors.background : PQColors.muted,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Text('${tier.xpRequired} XP',
                    style:
                        const TextStyle(color: PQColors.muted, fontSize: 11)),
              ],
            ),
          ),
          Expanded(child: _rewardCard(tier, premium: true)),
        ],
      ),
    );
  }

  Widget _rewardCard(SeasonTier tier, {required bool premium}) {
    final reward = premium ? tier.premiumReward : tier.freeReward;
    final claim = state.claimStateFor(tier, premium: premium);
    final claimable = claim == TierClaimState.claimable;
    return Container(
      padding: const EdgeInsets.all(PQSpace.x3),
      decoration: BoxDecoration(
        color: PQColors.surface,
        borderRadius: BorderRadius.circular(PQRadii.card),
        border: Border.all(
          color: claimable
              ? PQColors.gold
              : (premium ? PQColors.primary : PQColors.muted),
          width: claimable ? 2 : 1,
        ),
        boxShadow: claimable
            ? const [
                BoxShadow(
                    color: PQColors.gold, blurRadius: 14, spreadRadius: 1),
              ]
            : null,
      ),
      child: Column(
        children: [
          Icon(_rewardIcon(reward.kind),
              color: premium ? PQColors.gold : PQColors.white),
          const SizedBox(height: PQSpace.x1),
          Text(reward.labelAr,
              textAlign: TextAlign.center,
              style: const TextStyle(color: PQColors.white)),
          const SizedBox(height: PQSpace.x2),
          _claimButton(tier, premium: premium, claim: claim),
        ],
      ),
    );
  }

  Widget _claimButton(
    SeasonTier tier, {
    required bool premium,
    required TierClaimState claim,
  }) {
    switch (claim) {
      case TierClaimState.claimable:
        return FilledButton(
          key: Key('season-claim-${tier.tier}-${premium ? 'premium' : 'free'}'),
          onPressed: onClaim == null ? null : () => onClaim!(tier, premium),
          child: const Text('استلم'),
        );
      case TierClaimState.claimed:
        return const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.check_circle, color: PQColors.success, size: 18),
            SizedBox(width: 4),
            Text('تم الاستلام', style: TextStyle(color: PQColors.success)),
          ],
        );
      case TierClaimState.premiumLocked:
        return const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.lock, color: PQColors.gold, size: 18),
            SizedBox(width: 4),
            Text('مميز', style: TextStyle(color: PQColors.gold)),
          ],
        );
      case TierClaimState.locked:
        return const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.lock_outline, color: PQColors.muted, size: 18),
            SizedBox(width: 4),
            Text('مقفل', style: TextStyle(color: PQColors.muted)),
          ],
        );
    }
  }

  IconData _rewardIcon(SeasonRewardKind kind) => switch (kind) {
        SeasonRewardKind.coins => Icons.monetization_on,
        SeasonRewardKind.hints => Icons.lightbulb,
        SeasonRewardKind.gems => Icons.diamond,
        SeasonRewardKind.item => Icons.card_giftcard,
      };
}
