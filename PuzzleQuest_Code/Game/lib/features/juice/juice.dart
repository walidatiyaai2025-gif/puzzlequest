/// MEGA wave "gameplay juice" — barrel export.
///
/// Integrators import only this file:
/// `import '../features/juice/juice.dart';`
/// (path relative to lib/game/gameplay.dart).
///
/// Hook points and wiring are documented in docs/21_MEGA_JUICE_AR.md.
/// Everything exported here is presentation only: no scoring authority,
/// no journal/server writes, no new assets or dependencies.
library;

export 'juice_effects.dart';
export 'juice_events.dart';
export 'juice_overlay.dart';
export 'juice_policy.dart';
export 'juice_win.dart';
