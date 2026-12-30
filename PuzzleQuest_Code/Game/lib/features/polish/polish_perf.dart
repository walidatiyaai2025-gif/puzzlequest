import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../settings/performance_policy.dart';
import '../settings/settings_state.dart';
import 'polish_policy.dart';

/// Performance wiring (polish wave): image-cache sizing applied for
/// real, decode-sized images, lazy builder lists, repaint isolation
/// and a live 60fps frame guard. Policy numbers live in
/// `performance_policy.dart` / `polish_policy.dart` (unit-tested);
/// this file only applies them to Flutter.

/// Apply the tier's image-cache budget to the engine cache. Call at
/// startup and whenever the player changes graphics quality. This is
/// the hook docs/27 described but nothing called — the cache previously
/// ran at Flutter defaults (1000 entries / 100 MB) on every device.
void pqApplyImageCache(
  PqGraphicsQuality quality, {
  int? deviceMemoryMb,
}) {
  final policy = PqImageCachePolicy.forQuality(
    quality,
    deviceMemoryMb: deviceMemoryMb,
  );
  final cache = PaintingBinding.instance.imageCache;
  cache.maximumSizeBytes = policy.maxBytes;
  cache.maximumSize = policy.maxEntries;
}

/// Live frame guard: feeds real [FrameTiming] spans into [PqFrameGuard]
/// and reports (throttled) when sustained jank suggests a lower tier.
/// It never changes the player's setting itself — [onSuggestDowngrade]
/// lets the host show a gentle, dismissible suggestion.
class PqLiveFrameGuard {
  PqLiveFrameGuard({
    required this.quality,
    this.onSuggestDowngrade,
    PqFrameGuard? guard,
  }) : guard = guard ?? PqFrameGuard();

  PqGraphicsQuality quality;
  final void Function(PqGraphicsQuality suggested)? onSuggestDowngrade;
  final PqFrameGuard guard;

  bool _running = false;
  DateTime? _lastSuggestion;

  bool get running => _running;

  void start() {
    if (_running) return;
    _running = true;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  void stop() {
    if (!_running) return;
    _running = false;
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
  }

  void _onTimings(List<FrameTiming> timings) {
    for (final timing in timings) {
      guard.addFrame(timing.totalSpan);
    }
    final suggested = guard.suggestedQuality(quality);
    if (suggested == quality) return;
    final now = DateTime.now();
    // At most one suggestion per minute; reset evidence after firing
    // so the same jank window can't nag repeatedly.
    if (_lastSuggestion != null &&
        now.difference(_lastSuggestion!) < const Duration(minutes: 1)) {
      return;
    }
    _lastSuggestion = now;
    guard.clear();
    onSuggestDowngrade?.call(suggested);
  }
}

/// Decode-sized asset image: decodes at display size × DPR × tier
/// texture scale instead of full resolution, with a designed
/// placeholder/fallback so a missing asset never shows a red error
/// box. Wrap in [RepaintBoundary] via [isolate] for animated parents.
class PqSizedImage extends StatelessWidget {
  const PqSizedImage({
    super.key,
    required this.asset,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.quality = PqGraphicsQuality.medium,
    this.semanticLabel,
    this.isolate = false,
  });

  final String asset;
  final double? width;
  final double? height;
  final BoxFit fit;
  final PqGraphicsQuality quality;

  /// Null = decorative (excluded from semantics).
  final String? semanticLabel;
  final bool isolate;

  @override
  Widget build(BuildContext context) {
    final budget = pqBudgetFor(quality);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final image = Image.asset(
      asset,
      width: width,
      height: height,
      fit: fit,
      cacheWidth: PqDecodeSize.cacheDimension(
        displayLogical: width,
        devicePixelRatio: dpr,
        budget: budget,
      ),
      cacheHeight: PqDecodeSize.cacheDimension(
        displayLogical: height,
        devicePixelRatio: dpr,
        budget: budget,
      ),
      // Fade in instead of popping; gapless so rebuilds don't flicker.
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (wasSynchronouslyLoaded || frame != null) return child;
        return SizedBox(width: width, height: height);
      },
      errorBuilder: (context, error, stack) => Container(
        width: width,
        height: height,
        color: const Color(0xFF23134A),
        child: const Icon(Icons.extension_outlined,
            color: Color(0xFFBFB8D6)),
      ),
    );
    final labelled = semanticLabel == null
        ? ExcludeSemantics(child: image)
        : Semantics(label: semanticLabel, image: true, child: image);
    return isolate ? RepaintBoundary(child: labelled) : labelled;
  }
}

/// Lazy builder list with tier cache extent, per-item repaint
/// isolation and a load-more trigger. Use instead of
/// `ListView(children: [...])` / `SingleChildScrollView(Column(...))`
/// for any list that can grow (friends, history, offers, levels).
class PqLazyListView extends StatelessWidget {
  const PqLazyListView({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.quality = PqGraphicsQuality.medium,
    this.padding,
    this.hasMore = false,
    this.loadingMore = false,
    this.onLoadMore,
    this.controller,
    this.shrinkWrap = false,
    this.physics,
  });

  final int itemCount;
  final Widget Function(BuildContext context, int index) itemBuilder;
  final PqGraphicsQuality quality;
  final EdgeInsetsGeometry? padding;
  final bool hasMore;
  final bool loadingMore;
  final VoidCallback? onLoadMore;
  final ScrollController? controller;
  final bool shrinkWrap;
  final ScrollPhysics? physics;

  @override
  Widget build(BuildContext context) {
    final showFooter = hasMore || loadingMore;
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (onLoadMore != null &&
            PqLazyList.shouldLoadMore(
              pixels: notification.metrics.pixels,
              maxScrollExtent: notification.metrics.maxScrollExtent,
              hasMore: hasMore,
              loadingMore: loadingMore,
            )) {
          onLoadMore!();
        }
        return false;
      },
      child: ListView.builder(
        controller: controller,
        shrinkWrap: shrinkWrap,
        physics: physics,
        padding: padding,
        cacheExtent: PqLazyList.cacheExtent(quality),
        // Automatic keep-alives off: off-screen cards release their
        // layers; state that must survive belongs in the host model.
        addAutomaticKeepAlives: false,
        itemCount: itemCount + (showFooter ? 1 : 0),
        itemBuilder: (context, index) {
          if (showFooter && index == itemCount) {
            return const Padding(
              padding: EdgeInsets.all(16),
              child: Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
              ),
            );
          }
          return RepaintBoundary(child: itemBuilder(context, index));
        },
      ),
    );
  }
}

/// Accessibility text-scale guard for dense chrome: clamps the
/// effective scaler into the settings bounds so a 2.0× system font
/// doesn't shatter the HUD, while body screens keep full scaling.
class PqClampedTextScale extends StatelessWidget {
  const PqClampedTextScale({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final scale = PqA11y.clampTextScale(media.textScaler.scale(1));
    return MediaQuery(
      data: media.copyWith(textScaler: TextScaler.linear(scale)),
      child: child,
    );
  }
}
