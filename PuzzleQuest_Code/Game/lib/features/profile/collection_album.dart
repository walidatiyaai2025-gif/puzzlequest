import 'package:flutter/material.dart';

import 'achievements_grid.dart';
import 'profile_models.dart';
import 'profile_theme.dart';

/// Collection album: one swipeable page per world, each a grid of stickers.
///
/// Unlocked stickers show their glyph on a rarity-gradient disc with a
/// travelling shine sweep (stronger for rarer stickers); locked stickers are
/// dark silhouettes with a «؟». Tapping a sticker reports through
/// [onStickerTap] — ownership itself is server-supplied data.
class CollectionAlbum extends StatefulWidget {
  const CollectionAlbum({
    super.key,
    required this.pages,
    this.onStickerTap,
    this.initialPage = 0,
  });

  final List<CollectionWorldPage> pages;
  final void Function(CollectionWorldPage page, CollectionSticker sticker)?
      onStickerTap;
  final int initialPage;

  @override
  State<CollectionAlbum> createState() => _CollectionAlbumState();
}

class _CollectionAlbumState extends State<CollectionAlbum>
    with SingleTickerProviderStateMixin {
  late final PageController _controller =
      PageController(initialPage: widget.initialPage);
  late final AnimationController _shine = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );
  int _page = 0;

  @override
  void initState() {
    super.initState();
    _page = widget.initialPage;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _shine.stop();
    } else if (!_shine.isAnimating) {
      _shine.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _shine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.pages.isEmpty) {
      return Container(
        decoration: profileCardDecoration(),
        padding: const EdgeInsets.all(24),
        alignment: Alignment.center,
        child: const Text(
          'ألبوم الملصقات فارغ بعد — أكمل العوالم لجمع الملصقات!',
          textAlign: TextAlign.center,
          style: TextStyle(color: ProfilePalette.muted, fontSize: 14),
        ),
      );
    }
    final page = widget.pages[_page.clamp(0, widget.pages.length - 1)];
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                page.worldName,
                style: const TextStyle(
                  color: ProfilePalette.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            Text(
              '${page.unlockedCount} / ${page.stickers.length}',
              style: const TextStyle(
                color: ProfilePalette.gold,
                fontSize: 14,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ProfileProgressBar(
          fraction: page.completion,
          label: '${(page.completion * 100).round()}٪',
          color: ProfilePalette.worldAccent(page.accentSeed),
          height: 18,
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 252,
          child: PageView.builder(
            controller: _controller,
            itemCount: widget.pages.length,
            onPageChanged: (index) => setState(() => _page = index),
            itemBuilder: (context, index) => _AlbumPage(
              page: widget.pages[index],
              shine: _shine,
              onStickerTap: widget.onStickerTap == null
                  ? null
                  : (sticker) =>
                      widget.onStickerTap!(widget.pages[index], sticker),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < widget.pages.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: i == _page ? 22 : 8,
                height: 8,
                decoration: BoxDecoration(
                  color: i == _page
                      ? ProfilePalette.gold
                      : ProfilePalette.muted.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _AlbumPage extends StatelessWidget {
  const _AlbumPage({
    required this.page,
    required this.shine,
    required this.onStickerTap,
  });

  final CollectionWorldPage page;
  final Animation<double> shine;
  final ValueChanged<CollectionSticker>? onStickerTap;

  @override
  Widget build(BuildContext context) {
    final accent = ProfilePalette.worldAccent(page.accentSeed);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            accent.withValues(alpha: 0.35),
            ProfilePalette.card,
          ],
        ),
        border: Border.all(color: accent.withValues(alpha: 0.6)),
      ),
      padding: const EdgeInsets.all(14),
      child: page.stickers.isEmpty
          ? const Center(
              child: Text(
                'لا ملصقات في هذا العالم بعد',
                style: TextStyle(color: ProfilePalette.muted),
              ),
            )
          : GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              itemCount: page.stickers.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 0.78,
              ),
              itemBuilder: (context, index) => _StickerTile(
                sticker: page.stickers[index],
                shine: shine,
                onTap: onStickerTap == null
                    ? null
                    : () => onStickerTap!(page.stickers[index]),
              ),
            ),
    );
  }
}

class _StickerTile extends StatelessWidget {
  const _StickerTile({
    required this.sticker,
    required this.shine,
    required this.onTap,
  });

  final CollectionSticker sticker;
  final Animation<double> shine;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final rarityColor = ProfilePalette.rarity(sticker.rarity);
    return Semantics(
      button: onTap != null,
      label: sticker.unlocked
          ? 'ملصق ${sticker.name}، ${sticker.rarity.arabicLabel}'
          : 'ملصق مقفل، ${sticker.rarity.arabicLabel}',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Column(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                _StickerDisc(sticker: sticker, shine: shine),
                if (sticker.unlocked && sticker.copies > 1)
                  PositionedDirectional(
                    top: -4,
                    end: -4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: ProfilePalette.background,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: rarityColor),
                      ),
                      child: Text(
                        '×${sticker.copies}',
                        style: TextStyle(
                          color: rarityColor,
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              sticker.unlocked ? sticker.name : '؟؟؟',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: sticker.unlocked
                    ? ProfilePalette.white
                    : ProfilePalette.muted,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The sticker disc itself: rarity gradient + travelling shine when unlocked,
/// flat silhouette with «؟» when locked.
class _StickerDisc extends StatelessWidget {
  const _StickerDisc({required this.sticker, required this.shine});

  final CollectionSticker sticker;
  final Animation<double> shine;

  @override
  Widget build(BuildContext context) {
    const size = 58.0;
    if (!sticker.unlocked) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: ProfilePalette.silhouette,
          border: Border.all(
            color: ProfilePalette.rarity(sticker.rarity)
                .withValues(alpha: 0.45),
            width: 2,
          ),
        ),
        alignment: Alignment.center,
        child: Icon(
          profileGlyphIcon(sticker.glyph),
          size: size * 0.5,
          color: ProfilePalette.background.withValues(alpha: 0.85),
        ),
      );
    }
    final shineStrength = switch (sticker.rarity) {
      BadgeRarity.common => 0.10,
      BadgeRarity.rare => 0.22,
      BadgeRarity.epic => 0.34,
      BadgeRarity.legendary => 0.48,
    };
    return AnimatedBuilder(
      animation: shine,
      builder: (context, child) {
        // Sweep a bright band across the disc once per cycle.
        final t = shine.value * 2 - 0.5;
        return Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: ProfilePalette.rarityGradient(sticker.rarity),
            ),
            border: Border.all(
              color: ProfilePalette.white.withValues(alpha: 0.65),
              width: 2,
            ),
            boxShadow: [
              BoxShadow(
                color: ProfilePalette.rarity(sticker.rarity)
                    .withValues(alpha: 0.45),
                blurRadius: 10,
              ),
            ],
          ),
          child: ClipOval(
            child: Stack(
              alignment: Alignment.center,
              children: [
                child!,
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment(-1 + t * 2, -1),
                        end: Alignment(t * 2, 1),
                        colors: [
                          Colors.transparent,
                          Colors.white.withValues(alpha: shineStrength),
                          Colors.transparent,
                        ],
                        stops: const [0.35, 0.5, 0.65],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
      child: Icon(
        profileGlyphIcon(sticker.glyph),
        size: size * 0.5,
        color: ProfilePalette.white,
      ),
    );
  }
}
