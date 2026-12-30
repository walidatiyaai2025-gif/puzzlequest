/// Profile / achievements / collection feature (Mega wave 5/10).
///
/// Import this barrel to use the whole feature:
///
/// ```dart
/// import 'package:puzzlequest_game/features/profile/profile.dart';
///
/// ProfileScreen(
///   data: profileDataFromServer,
///   onFrameSelected: (frame) => saveFrame(frame.style),
///   onClaimAchievement: (a) => api.claimAchievement(a.id),
///   onShareCardPng: (bytes) => sharePng(bytes),
/// )
/// ```
///
/// The feature is presentation-only: it never grants rewards, unlocks or
/// currency. See `docs/22_MEGA_PROFILE_AR.md` for the data contract and the
/// integration hooks the host app must wire.
library;

export 'achievements_grid.dart';
export 'avatar_frame.dart';
export 'badge_detail_sheet.dart';
export 'collection_album.dart';
export 'frame_picker.dart';
export 'profile_models.dart';
export 'profile_screen.dart';
export 'profile_theme.dart';
export 'share_card.dart';
export 'stats_dashboard.dart';
