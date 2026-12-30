import 'package:flutter/material.dart';

import '../core/banner_placement.dart';

/// Hosts the Navigator with a single persistent banner, either in the
/// header slot (gameplay, above the play field) or the footer slot
/// (home/games/practice and other screens). Pages and gameplay must never
/// create their own AdWidget or overlay the banner's touch target, and
/// [header] and [footer] must never both be non-null: one banner per
/// screen. A safe gap separates the banner from tappable controls so
/// accidental clicks cannot happen.
class PersistentBannerLayout extends StatelessWidget {
  const PersistentBannerLayout({
    super.key, required this.body, this.header, this.footer,
  }) : assert(header == null || footer == null,
            'One banner per screen: header and footer are exclusive');

  final Widget body;
  final Widget? header;
  final Widget? footer;

  @override
  Widget build(BuildContext context) => Column(children: [
    if (header != null) ...[
      SafeArea(bottom: false, child: header!),
      const SizedBox(height: BannerPlacement.safeSpacing),
    ],
    Expanded(child: MediaQuery.removePadding(
      context: context,
      // When the banner is present, only its SafeArea owns the system bar.
      // Page-level SafeAreas must not reserve the inset a second time.
      removeTop: header != null,
      removeBottom: footer != null,
      child: body,
    )),
    if (footer != null) ...[
      const SizedBox(height: BannerPlacement.safeSpacing),
      SafeArea(top: false, child: footer!),
    ],
  ]);
}
