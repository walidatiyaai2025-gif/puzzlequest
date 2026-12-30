/// One banner per screen, ever. A single persistent [AppFooterBanner]
/// instance is repositioned by this policy; screens never create their own
/// AdWidget, so two banners can never be visible at the same time.
enum BannerSlot { none, home, games, gameplayHeader, practice, standard }

enum BannerPosition { header, footer }

class BannerPlacement {
  const BannerPlacement(this.slot, this.position);
  final BannerSlot slot;
  final BannerPosition position;

  bool get visible => slot != BannerSlot.none;

  /// Minimum clear space between the banner and any tappable game control.
  /// Prevents accidental clicks (AdMob invalid-traffic policy).
  static const double safeSpacing = 12;

  /// Proactive rotation interval. Well above AdMob's 30s minimum refresh;
  /// the previous ad stays mounted until its replacement loads.
  static const Duration refreshInterval = Duration(minutes: 9);

  /// Server policy (banner_enabled / remove-ads entitlement) re-check.
  static const Duration policyPollInterval = Duration(minutes: 2);
}

const _noBanner = BannerPlacement(BannerSlot.none, BannerPosition.footer);

/// Resolves the single banner placement for [screenId] (screens.dart ids).
///
/// - 2 home, 3 worlds/games, 4 levels, 45 journey map: footer, below the
///   bottom navigation's reserved area, never overlapping content buttons.
/// - 6 gameplay: header slot above the play field (replacing the header
///   area), separated from controls by [BannerPlacement.safeSpacing];
///   the puzzle tray and buttons stay at the bottom, far from the banner.
/// - 31 tutorial/practice ("اتدرب"): footer.
/// - Splash/auth/consent screens: no banner at all.
/// - Remove-ads owners and server-disabled banners: no banner anywhere;
///   opt-in rewarded ads are unaffected (handled in ad_policy.dart).
BannerPlacement resolveBannerPlacement({
  required int screenId,
  required bool practiceMode,
  required bool removeAdsOwned,
  required bool bannerEnabled,
  required bool authenticated,
  required bool offline,
  required bool liveChallenge,
}) {
  if (removeAdsOwned || !bannerEnabled || !authenticated || offline ||
      liveChallenge) {
    return _noBanner;
  }
  switch (screenId) {
    case 2:
      return const BannerPlacement(BannerSlot.home, BannerPosition.footer);
    case 3:
    case 4:
    case 45:
      return const BannerPlacement(BannerSlot.games, BannerPosition.footer);
    case 6:
      return BannerPlacement(
        practiceMode ? BannerSlot.practice : BannerSlot.gameplayHeader,
        BannerPosition.header,
      );
    case 31:
      return const BannerPlacement(BannerSlot.practice, BannerPosition.footer);
    case 1: // splash
    case 18: // welcome
    case 19: // sign in
    case 20: // register
    case 21: // otp
    case 22: // forgot
    case 23: // reset
    case 24: // guest
    case 40: // consent / privacy options
      return _noBanner;
    default:
      return const BannerPlacement(BannerSlot.standard, BannerPosition.footer);
  }
}
