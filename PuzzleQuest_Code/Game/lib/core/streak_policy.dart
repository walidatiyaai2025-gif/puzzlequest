import 'models.dart';

/// Pure display policy for the unified player streak.
///
/// The server owns the timezone, the local date, the streak count, the
/// freeze balance and the calendar (PlayerStreak service); this file
/// only turns that payload into labels and button availability so it
/// can be unit-tested without widgets. Nothing here computes "today"
/// from the device clock, predicts a reward, or decides that a freeze
/// may be spent — [freezeAvailable] mirrors the server flag verbatim.
class StreakDay {
  const StreakDay(this.raw);
  final Map<String, dynamic> raw;

  String get date => '${raw['date'] ?? ''}';
  int get weekday => number(raw['weekday']); // ISO 1=Mon .. 7=Sun
  String get state => '${raw['state'] ?? 'empty'}';
  bool get isToday => raw['is_today'] == true;
  bool get active => state == 'active';
  bool get frozen => state == 'frozen';
  bool get missed => state == 'missed';
  bool get future => state == 'future';
  bool get covered => active || frozen;
}

class StreakView {
  const StreakView(this.state);
  final Map<String, dynamic> state;

  bool get enabled => state['enabled'] == true;
  String get timezone => '${state['timezone'] ?? 'UTC'}';
  bool get timezoneConfirmed => state['timezone_confirmed'] == true;

  /// Server-computed local date in [timezone]; never the device date.
  String get localDate => '${state['local_date'] ?? ''}';
  String get serverNowUtc => '${state['server_now_utc'] ?? ''}';
  String get nextResetAt => '${state['next_reset_at'] ?? ''}';
  int get currentStreak => number(state['current_streak']);
  int get longestStreak => number(state['longest_streak']);
  String get lastActiveDate => '${state['last_active_date'] ?? ''}';
  String get todayState => '${state['today_state'] ?? 'pending'}';
  bool get todayDone => todayState == 'active';
  bool get atRisk => state['at_risk'] == true;
  int get freezeBalance => number(state['freeze_balance']);
  int get freezeCap => number(state['freeze_cap']);
  bool get freezeAvailable => enabled && state['freeze_available'] == true;
  String get freezeForDate => '${state['freeze_for_date'] ?? ''}';
  int get nextMilestoneDays => number(state['next_milestone_days'], 7);
  int get daysToNextMilestone => number(state['days_to_next_milestone']);

  Map<String, dynamic> get calendar => obj(state['calendar']);
  String get calendarMonth => '${calendar['month'] ?? ''}';
  List<StreakDay> get calendarDays =>
      arr(calendar['days']).map((e) => StreakDay(obj(e))).toList();

  /// 0..1 progress from the previous milestone to the next one.
  double get milestoneProgress {
    if (nextMilestoneDays <= 0 || daysToNextMilestone <= 0) return 0;
    final span = nextMilestoneDays - (nextMilestoneDays - 7);
    if (span <= 0) return 0;
    final done = span - daysToNextMilestone;
    return (done / span).clamp(0.0, 1.0);
  }

  String headline(bool arabic) {
    if (currentStreak <= 0) {
      return arabic ? 'ابدأ سلسلتك اليوم' : 'Start your streak today';
    }
    if (todayDone) {
      return arabic
          ? 'سلسلة $currentStreak يوم — أحسنت!'
          : '$currentStreak-day streak — done for today!';
    }
    if (atRisk) {
      return arabic
          ? 'سلسلة $currentStreak يوم في خطر — العب اليوم!'
          : '$currentStreak-day streak at risk — play today!';
    }
    return arabic
        ? 'سلسلة $currentStreak يوم متتالٍ'
        : '$currentStreak-day streak';
  }

  String freezeLabel(bool arabic) => arabic
      ? 'تجميد السلسلة ($freezeBalance/$freezeCap)'
      : 'Streak freeze ($freezeBalance/$freezeCap)';

  String milestoneLabel(bool arabic) => arabic
      ? 'بعد $daysToNextMilestone يوم: تجميد إضافي'
      : 'In $daysToNextMilestone days: +1 freeze';
}
