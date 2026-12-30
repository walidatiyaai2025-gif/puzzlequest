import 'package:flutter/material.dart';

import 'avatar_frame.dart';
import 'profile_models.dart';
import 'profile_theme.dart';

/// Horizontal picker of code-drawn avatar frames.
///
/// Locked frames are shown dimmed with a lock and their unlock hint; tapping
/// one reports through [onLockedTap] (so the host can explain how to earn it)
/// but never selects it. Selection itself is host state: this widget only
/// calls [onSelected], it does not persist anything.
class AvatarFramePicker extends StatelessWidget {
  const AvatarFramePicker({
    super.key,
    required this.frames,
    required this.selected,
    required this.initials,
    this.image,
    this.onSelected,
    this.onLockedTap,
  });

  final List<AvatarFrameOption> frames;
  final AvatarFrameStyle selected;
  final String initials;
  final ImageProvider<Object>? image;
  final ValueChanged<AvatarFrameOption>? onSelected;
  final ValueChanged<AvatarFrameOption>? onLockedTap;

  @override
  Widget build(BuildContext context) {
    if (frames.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 132,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        itemCount: frames.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final option = frames[index];
          return _FrameChoice(
            option: option,
            initials: initials,
            image: image,
            isSelected: option.style == selected,
            onTap: () {
              if (option.unlocked) {
                onSelected?.call(option);
              } else {
                onLockedTap?.call(option);
              }
            },
          );
        },
      ),
    );
  }
}

class _FrameChoice extends StatelessWidget {
  const _FrameChoice({
    required this.option,
    required this.initials,
    required this.image,
    required this.isSelected,
    required this.onTap,
  });

  final AvatarFrameOption option;
  final String initials;
  final ImageProvider<Object>? image;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final rarityColor = ProfilePalette.rarity(option.rarity);
    return Semantics(
      button: true,
      selected: isSelected,
      label: option.unlocked
          ? 'إطار ${option.name}'
          : 'إطار ${option.name}، مقفل. ${option.unlockHint ?? ''}',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          width: 92,
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
          decoration: BoxDecoration(
            color: isSelected
                ? ProfilePalette.primary.withValues(alpha: 0.28)
                : ProfilePalette.card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isSelected ? ProfilePalette.gold : ProfilePalette.cardBorder,
              width: isSelected ? 2 : 1,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                alignment: Alignment.center,
                children: [
                  Opacity(
                    opacity: option.unlocked ? 1 : 0.45,
                    child: ProfileAvatar(
                      initials: initials,
                      image: image,
                      frame: option.style,
                      size: 62,
                    ),
                  ),
                  if (!option.unlocked)
                    Container(
                      padding: const EdgeInsets.all(5),
                      decoration: const BoxDecoration(
                        color: ProfilePalette.background,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.lock_rounded,
                        size: 16,
                        color: ProfilePalette.gold,
                      ),
                    ),
                  if (isSelected && option.unlocked)
                    const PositionedDirectional(
                      top: 0,
                      end: 0,
                      child: Icon(
                        Icons.check_circle_rounded,
                        size: 20,
                        color: ProfilePalette.success,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                option.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: ProfilePalette.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                option.unlocked
                    ? option.rarity.arabicLabel
                    : (option.unlockHint ?? 'مقفل'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: option.unlocked ? rarityColor : ProfilePalette.muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
