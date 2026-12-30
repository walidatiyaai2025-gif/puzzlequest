/// Pure scoring / timer policy for Puzzle Rush (سباق الألغاز).
///
/// The engine is deterministic and clock-injected: the host feeds elapsed
/// time and placement events, the engine returns points and remaining time.
/// It never touches coins or rewards — the game-over summary is handed to a
/// host callback, and any reward is computed and granted by the server
/// (which should re-validate the run, e.g. against its own start token).
library;

class RushConfig {
  const RushConfig({
    this.durationSeconds = 90,
    this.basePiecePoints = 100,
    this.comboWindowMs = 4000,
    this.maxComboMultiplier = 5,
    this.mistakePenaltySeconds = 3,
    this.bonusSecondsPerPuzzle = 10,
    this.puzzleCompletePoints = 500,
  });

  /// Starting clock.
  final int durationSeconds;

  /// Points for a placed piece before the combo multiplier.
  final int basePiecePoints;

  /// Placements chained within this window grow the combo.
  final int comboWindowMs;

  /// Combo multiplier cap (combo 1 = ×1, combo 2 = ×2, ... capped here).
  final int maxComboMultiplier;

  /// Seconds removed from the clock per mistake.
  final int mistakePenaltySeconds;

  /// Seconds added to the clock per completed puzzle.
  final int bonusSecondsPerPuzzle;

  /// Flat points per completed puzzle.
  final int puzzleCompletePoints;
}

class RushSummary {
  const RushSummary({
    required this.score,
    required this.piecesPlaced,
    required this.mistakes,
    required this.bestCombo,
    required this.puzzlesCompleted,
    required this.accuracy,
    required this.gradeAr,
  });

  final int score;
  final int piecesPlaced;
  final int mistakes;
  final int bestCombo;
  final int puzzlesCompleted;

  /// 0..1 placed / (placed + mistakes); 1 when nothing was attempted.
  final double accuracy;

  /// Display grade only — reward tiers are a server decision.
  final String gradeAr;
}

/// Grade bands for the summary screen (display only).
String rushGradeAr(int score) {
  if (score >= 20000) return 'أسطوري';
  if (score >= 12000) return 'رائع';
  if (score >= 6000) return 'جيد جداً';
  if (score >= 2500) return 'جيد';
  return 'محاولة طيبة';
}

class RushEngine {
  RushEngine({this.config = const RushConfig()});

  final RushConfig config;

  int score = 0;
  int combo = 0;
  int bestCombo = 0;
  int piecesPlaced = 0;
  int mistakes = 0;
  int puzzlesCompleted = 0;

  int _lastPlaceAtMs = -1;
  int _penaltyMs = 0;
  int _bonusMs = 0;

  int get comboMultiplier {
    if (combo <= 0) return 1;
    return combo > config.maxComboMultiplier
        ? config.maxComboMultiplier
        : combo;
  }

  /// Total clock budget including bonuses and penalties.
  Duration get totalBudget => Duration(
        milliseconds: config.durationSeconds * 1000 + _bonusMs - _penaltyMs,
      );

  Duration remainingAt(Duration elapsed) {
    final left = totalBudget - elapsed;
    return left.isNegative ? Duration.zero : left;
  }

  bool isExpiredAt(Duration elapsed) => remainingAt(elapsed) <= Duration.zero;

  /// 0..1 fraction of the starting clock left (for the timer bar). Bonus
  /// time can push the bar back up but never past full.
  double remainingFractionAt(Duration elapsed) {
    final startMs = config.durationSeconds * 1000;
    if (startMs <= 0) return 0;
    return (remainingAt(elapsed).inMilliseconds / startMs)
        .clamp(0.0, 1.0)
        .toDouble();
  }

  bool isInDangerAt(Duration elapsed) =>
      remainingAt(elapsed) <= const Duration(seconds: 10) &&
      !isExpiredAt(elapsed);

  /// Registers a correctly placed piece at [atMs] (ms since run start).
  /// Returns the points awarded. Chaining placements inside the combo
  /// window grows the combo; a late placement restarts it at 1.
  int placePiece({required int atMs}) {
    if (_lastPlaceAtMs >= 0 && atMs - _lastPlaceAtMs <= config.comboWindowMs) {
      combo++;
    } else {
      combo = 1;
    }
    _lastPlaceAtMs = atMs;
    if (combo > bestCombo) bestCombo = combo;
    piecesPlaced++;
    final points = config.basePiecePoints * comboMultiplier;
    score += points;
    return points;
  }

  /// Registers a mistake: breaks the combo and burns clock time.
  void registerMistake() {
    mistakes++;
    combo = 0;
    _lastPlaceAtMs = -1;
    _penaltyMs += config.mistakePenaltySeconds * 1000;
  }

  /// Registers a completed puzzle: flat points plus bonus clock time.
  /// Returns the points awarded.
  int completePuzzle() {
    puzzlesCompleted++;
    _bonusMs += config.bonusSecondsPerPuzzle * 1000;
    score += config.puzzleCompletePoints;
    return config.puzzleCompletePoints;
  }

  double get accuracy {
    final attempts = piecesPlaced + mistakes;
    if (attempts == 0) return 1;
    return piecesPlaced / attempts;
  }

  RushSummary summary() => RushSummary(
        score: score,
        piecesPlaced: piecesPlaced,
        mistakes: mistakes,
        bestCombo: bestCombo,
        puzzlesCompleted: puzzlesCompleted,
        accuracy: accuracy,
        gradeAr: rushGradeAr(score),
      );

  void reset() {
    score = 0;
    combo = 0;
    bestCombo = 0;
    piecesPlaced = 0;
    mistakes = 0;
    puzzlesCompleted = 0;
    _lastPlaceAtMs = -1;
    _penaltyMs = 0;
    _bonusMs = 0;
  }
}
