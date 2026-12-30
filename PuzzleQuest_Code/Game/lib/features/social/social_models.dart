/// نماذج مركز التواصل الاجتماعي (MEGA wave — social hub).
///
/// قواعد صارمة:
/// * هذه الطبقة عرضٌ وبيانات فقط. لا تمنح عملات ولا هدايا ولا نقاطًا.
/// * كل إجراء (إرسال هدية، استلام، قبول تحدٍّ...) يمر عبر callback يملكه
///   المضيف، ويعيد `Future<bool>`: `true` تعني أن الخادم أكّد العملية.
///   الواجهة لا تُظهر نجاحًا قبل هذا التأكيد.
/// * كل البيانات تأتي من المُنشئ (constructor) مع قيم افتراضية فارغة،
///   حتى يمكن تركيب الشاشة قبل توفّر واجهات الخادم (انظر docs/24).
library;

/// صديق واحد في قائمة الأصدقاء.
class SocialFriend {
  const SocialFriend({
    required this.id,
    required this.name,
    this.level = 1,
    this.isOnline = false,
    this.lastSeenLabel,
    this.nextGiftAt,
    this.clubName,
  });

  final String id;
  final String name;

  /// مستوى اللاعب كما يرسله الخادم.
  final int level;

  /// حالة الاتصال الآن (النقطة الخضراء).
  final bool isOnline;

  /// نص جاهز مثل «آخر ظهور قبل ساعة» — يُحسب في المضيف/الخادم.
  final String? lastSeenLabel;

  /// أقرب وقت يمكن فيه إرسال هدية جديدة لهذا الصديق (cooldown).
  /// `null` يعني أن الإرسال متاح الآن.
  final DateTime? nextGiftAt;

  final String? clubName;

  /// المدة المتبقية قبل إمكان إرسال هدية، أو صفر إن كان متاحًا.
  Duration giftCooldown(DateTime now) {
    final at = nextGiftAt;
    if (at == null || !at.isAfter(now)) return Duration.zero;
    return at.difference(now);
  }

  bool canReceiveGift(DateTime now) => giftCooldown(now) == Duration.zero;
}

/// أنواع الهدايا المعروضة (الوصف فقط؛ القيمة يقررها الخادم).
enum SocialGiftKind { coins, life, booster, mystery }

extension SocialGiftKindLabel on SocialGiftKind {
  String get arabicLabel => switch (this) {
        SocialGiftKind.coins => 'عملات',
        SocialGiftKind.life => 'قلب إضافي',
        SocialGiftKind.booster => 'معزّز',
        SocialGiftKind.mystery => 'صندوق مفاجأة',
      };
}

/// هدية واردة في صندوق الهدايا.
class SocialGift {
  const SocialGift({
    required this.id,
    required this.senderName,
    this.kind = SocialGiftKind.mystery,
    this.amountLabel,
    this.message,
    this.receivedLabel,
    this.claimed = false,
    this.expiresLabel,
  });

  final String id;
  final String senderName;
  final SocialGiftKind kind;

  /// نص المقدار كما يرسله الخادم، مثل «٥٠ عملة». لا يُحسب هنا أبدًا.
  final String? amountLabel;
  final String? message;
  final String? receivedLabel;

  /// هل استلمها الخادم سابقًا؟ (تُعرض باهتة ولا تُستلم مجددًا)
  final bool claimed;

  /// مثل «تنتهي خلال يومين» إن وُجدت مهلة.
  final String? expiresLabel;
}

enum SocialChallengeDirection { incoming, outgoing }

enum SocialChallengeStatus {
  pending,
  accepted,
  declined,
  running,
  finished,
  expired,
}

/// تحدٍّ واحد (وارد أو صادر) مع نتيجة سباق اختيارية.
class SocialChallenge {
  const SocialChallenge({
    required this.id,
    required this.opponentName,
    required this.direction,
    this.status = SocialChallengeStatus.pending,
    this.levelLabel,
    this.stakeLabel,
    this.deadlineLabel,
    this.myScore,
    this.opponentScore,
    this.iWon,
  });

  final String id;
  final String opponentName;
  final SocialChallengeDirection direction;
  final SocialChallengeStatus status;

  /// مثل «المرحلة ١٢ — الغابة» أو «سباق ٣ مراحل».
  final String? levelLabel;

  /// نص الرهان/الجائزة كما يقرره الخادم، مثل «الفائز يحصل على ١٠٠ عملة».
  final String? stakeLabel;
  final String? deadlineLabel;

  /// نتيجة السباق بعد الانتهاء (من الخادم فقط).
  final int? myScore;
  final int? opponentScore;

  /// `null` = لم تُحسم بعد أو تعادل غير مؤكد من الخادم.
  final bool? iWon;

  bool get isActionable =>
      direction == SocialChallengeDirection.incoming &&
      status == SocialChallengeStatus.pending;

  bool get hasResult =>
      status == SocialChallengeStatus.finished &&
      myScore != null &&
      opponentScore != null;
}

/// عضو نادٍ واحد.
class SocialClubMember {
  const SocialClubMember({
    required this.id,
    required this.name,
    this.level = 1,
    this.weeklyPoints = 0,
    this.isOnline = false,
    this.isMe = false,
    this.roleLabel,
  });

  final String id;
  final String name;
  final int level;
  final int weeklyPoints;
  final bool isOnline;
  final bool isMe;

  /// مثل «القائد» أو «نائب القائد».
  final String? roleLabel;
}

/// بطاقة النادي وهدفه الأسبوعي.
class SocialClub {
  const SocialClub({
    required this.id,
    required this.name,
    this.emblemLabel = '🏰',
    this.level = 1,
    this.members = const [],
    this.memberCapacity = 30,
    this.weeklyGoalPoints = 0,
    this.weeklyEarnedPoints = 0,
    this.goalRewardLabel,
    this.goalDeadlineLabel,
  });

  final String id;
  final String name;

  /// رمز/إيموجي الشعار كما يختاره النادي (نص فقط، لا أصول خارجية).
  final String emblemLabel;
  final int level;
  final List<SocialClubMember> members;
  final int memberCapacity;

  /// هدف النقاط الأسبوعي وتقدّمه — كلاهما من الخادم.
  final int weeklyGoalPoints;
  final int weeklyEarnedPoints;

  /// نص مكافأة الهدف كما يقررها الخادم.
  final String? goalRewardLabel;
  final String? goalDeadlineLabel;

  /// نسبة إنجاز الهدف بين 0 و1 (للعرض فقط).
  double get weeklyGoalProgress {
    if (weeklyGoalPoints <= 0) return 0;
    return (weeklyEarnedPoints / weeklyGoalPoints).clamp(0.0, 1.0);
  }

  bool get weeklyGoalReached =>
      weeklyGoalPoints > 0 && weeklyEarnedPoints >= weeklyGoalPoints;

  int get onlineCount => members.where((m) => m.isOnline).length;

  /// الأعضاء مرتّبين بنقاط الأسبوع تنازليًا (نسخة جديدة، بلا تعديل الأصل).
  List<SocialClubMember> get membersByPoints {
    final sorted = [...members]
      ..sort((a, b) => b.weeklyPoints.compareTo(a.weeklyPoints));
    return sorted;
  }
}

/// منطقة اللاعب في جدول الدوري.
enum LeagueZone { promotion, safe, demotion }

/// صف واحد في جدول الدوري.
class SocialLeagueEntry {
  const SocialLeagueEntry({
    required this.id,
    required this.name,
    required this.rank,
    this.points = 0,
    this.previousRank,
    this.level = 1,
    this.isMe = false,
    this.isOnline = false,
  });

  final String id;
  final String name;

  /// الترتيب الحالي (1 = الأول) كما يحسبه الخادم.
  final int rank;
  final int points;

  /// ترتيب اللقطة السابقة لإظهار سهم الصعود/الهبوط المتحرك.
  final int? previousRank;
  final int level;
  final bool isMe;
  final bool isOnline;

  /// موجب = صعدت مراكز، سالب = هبطت، صفر/‏null = ثابت أو غير معروف.
  int get rankDelta =>
      previousRank == null ? 0 : previousRank! - rank;
}

/// إعدادات مناطق الصعود والهبوط في الدوري.
class SocialLeagueConfig {
  const SocialLeagueConfig({
    this.leagueName = 'الدوري البرونزي',
    this.promotionCount = 5,
    this.demotionCount = 5,
    this.endsLabel,
    this.rewardLabel,
  });

  final String leagueName;

  /// عدد المراكز الأولى التي تصعد في نهاية الأسبوع.
  final int promotionCount;

  /// عدد المراكز الأخيرة التي تهبط.
  final int demotionCount;

  /// مثل «ينتهي بعد يومين و٣ ساعات».
  final String? endsLabel;

  /// نص مكافأة الصعود كما يقررها الخادم.
  final String? rewardLabel;

  /// منطقة مركزٍ ما داخل جدول حجمه [total].
  /// الصعود له الأولوية عند تداخل المنطقتين في الجداول الصغيرة.
  LeagueZone zoneFor(int rank, int total) {
    if (rank <= promotionCount) return LeagueZone.promotion;
    if (total > 0 && rank > total - demotionCount) {
      return LeagueZone.demotion;
    }
    return LeagueZone.safe;
  }
}

/// كل إجراءات المضيف. أي callback فارغ (`null`) يعني أن الزر معطّل
/// بصريًا — لا تنفيذ وهمي ولا منح محلي أبدًا.
class SocialCallbacks {
  const SocialCallbacks({
    this.onSendGift,
    this.onClaimGift,
    this.onAcceptChallenge,
    this.onDeclineChallenge,
    this.onChallengeFriend,
    this.onInviteFriend,
    this.onOpenClub,
    this.onRefresh,
  });

  /// إرسال هدية لصديق؛ `true` = أكّد الخادم الإرسال وبدأ الـcooldown.
  final Future<bool> Function(SocialFriend friend)? onSendGift;

  /// استلام هدية؛ `true` = أكّد الخادم الإضافة للمحفظة/المخزون.
  final Future<bool> Function(SocialGift gift)? onClaimGift;

  final Future<bool> Function(SocialChallenge challenge)? onAcceptChallenge;
  final Future<bool> Function(SocialChallenge challenge)? onDeclineChallenge;

  /// بدء تحدٍّ جديد ضد صديق (تنقّل/إنشاء عند المضيف).
  final void Function(SocialFriend friend)? onChallengeFriend;

  /// دعوة صديق جديد (مشاركة رابط عند المضيف).
  final void Function()? onInviteFriend;

  /// فتح صفحة النادي الكاملة أو البحث عن نادٍ عند غيابه.
  final void Function()? onOpenClub;

  /// إعادة تحميل بيانات المركز من الخادم.
  final Future<void> Function()? onRefresh;
}

/// تنسيق عربي مختصر لمدة cooldown: «٣ س ١٢ د» / «٤٥ د» / «أقل من دقيقة».
String socialCooldownLabel(Duration remaining) {
  if (remaining <= Duration.zero) return 'الآن';
  final hours = remaining.inHours;
  final minutes = remaining.inMinutes.remainder(60);
  if (hours >= 24) {
    final days = remaining.inDays;
    return days == 1 ? 'يوم' : '$days أيام';
  }
  if (hours > 0) {
    return minutes == 0 ? '$hours س' : '$hours س $minutes د';
  }
  if (minutes > 0) return '$minutes د';
  return 'أقل من دقيقة';
}

/// أرقام عربية مشرقية للعرض (٠١٢٣٤٥٦٧٨٩) مع إبقاء بقية النص كما هو.
String socialArabicDigits(Object value) {
  const eastern = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];
  return value
      .toString()
      .replaceAllMapped(RegExp(r'[0-9]'), (m) => eastern[int.parse(m[0]!)]);
}

/// عدد الشارات: هدايا غير مستلمة + تحديات واردة تنتظر قرارًا.
int socialBadgeCount({
  required List<SocialGift> gifts,
  required List<SocialChallenge> challenges,
}) {
  final unclaimed = gifts.where((g) => !g.claimed).length;
  final pending = challenges.where((c) => c.isActionable).length;
  return unclaimed + pending;
}
