import 'models.dart';

/// Pure display policy for wave-4 social (friends leaderboard, daily
/// gifts, club lite, share result card).
///
/// The server owns every score, rank, amount, cap and claim
/// (`social/leaderboard|gifts|club|share-card`); this file only turns that
/// state into labels and button availability so it can be unit-tested
/// without widgets. Nothing here grants, predicts or caches a reward.
class SocialView {
  const SocialView({this.board = const {}, this.gifts = const {},
      this.clubState = const {}});
  final Map<String, dynamic> board;
  final Map<String, dynamic> gifts;
  final Map<String, dynamic> clubState;

  List<Map<String, dynamic>> get rows =>
      arr(board['rows']).map(obj).toList();
  Map<String, dynamic> get me => obj(board['me']);
  int get friendsCount => number(board['friends_count']);

  int get giftCoins => number(obj(gifts['amounts'])['coins']);
  int get giftHints => number(obj(gifts['amounts'])['hints']);
  int get giftsRemaining => number(gifts['remaining_today']);
  Set<int> get giftedToday => arr(gifts['sent_to'])
      .map((g) => number(obj(g)['player_id'])).toSet();

  /// A gift button is live only while the server says sends remain and
  /// this friend has not already received today's gift from me.
  bool canGift(int playerId) =>
      giftsRemaining > 0 && !giftedToday.contains(playerId);

  Map<String, dynamic> get club => obj(clubState['club']);
  bool get inClub => club.isNotEmpty;
  List<Map<String, dynamic>> get clubMembers =>
      arr(club['members']).map(obj).toList();
  Map<String, dynamic> get weeklyGoal => obj(club['weekly_goal']);
  bool get goalReached => weeklyGoal['reached'] == true;
  bool get goalClaimable => weeklyGoal['claimable'] == true;
  bool get goalClaimed => weeklyGoal['claimed'] == true;
  int get goalPercent => number(weeklyGoal['percent']).clamp(0, 100).toInt();
}

/// Podium medal for ranks 1-3, plain `#n` afterwards (RTL-safe: the
/// number stays LTR inside Arabic text via the surrounding widget).
String rankLabel(int rank) => switch (rank) {
      1 => '🥇',
      2 => '🥈',
      3 => '🥉',
      _ => '#$rank',
    };

/// `m:ss` for a race elapsed time; `—` when the server sent none.
String formatRaceClock(dynamic elapsedMs) {
  if (elapsedMs is! num) return '—';
  final totalSeconds = (elapsedMs / 1000).floor().clamp(0, 359999);
  return '${totalSeconds ~/ 60}:${(totalSeconds % 60).toString().padLeft(2, '0')}';
}

/// Lines rendered on the share result card image. Every value comes from
/// the server `card` payload; missing numbers render as `—`, never 0,
/// so a card can never claim a result the server did not send.
List<String> shareCardLines(Map<String, dynamic> card, bool arabic) {
  String tr(String ar, String en) => arabic ? ar : en;
  String value(dynamic v) => v == null ? '—' : '$v';
  if (card['kind'] == 'challenge') {
    final outcome = '${card['outcome'] ?? ''}';
    return [
      switch (outcome) {
        'win' => tr('🏆 فزت في تحدي الأصدقاء!', '🏆 I won a friends challenge!'),
        'loss' => tr('🧩 تحدي أصدقاء في PuzzleQuest',
            '🧩 A friends challenge in PuzzleQuest'),
        _ => tr('🤝 تعادل في تحدي الأصدقاء!', '🤝 A friends-challenge draw!'),
      },
      '${value(card['player_name'])} ${value(card['my_score'])} '
          '· ${formatRaceClock(card['my_elapsed_ms'])}',
      '${tr('ضد', 'vs')} ${value(card['opponent_name'])} '
          '${value(card['opponent_score'])} '
          '· ${formatRaceClock(card['opponent_elapsed_ms'])}',
      if (number(card['reward_coins']) > 0)
        tr('المكافأة: ${card['reward_coins']} عملة',
            'Reward: ${card['reward_coins']} coins'),
    ];
  }
  return [
    tr('🏅 ترتيبي الأسبوعي بين الأصدقاء', '🏅 My weekly friends rank'),
    '#${value(card['rank'])} · ${value(card['score'])} '
        '${tr('نقطة', 'pts')} · ${value(card['stars'])} ⭐',
    '${value(card['stages'])} ${tr('مرحلة مكتملة', 'stages completed')}',
  ];
}
