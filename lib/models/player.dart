/// A registered player. Names are unique (case-insensitive) across the app.
class Player {
  final String id;
  String name;
  final PlayerStats stats;

  Player({required this.id, required this.name, PlayerStats? stats})
    : stats = stats ?? PlayerStats();

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'stats': stats.toJson(),
  };

  factory Player.fromJson(Map<String, dynamic> j) => Player(
    id: j['id'] as String,
    name: j['name'] as String,
    stats: j['stats'] == null
        ? PlayerStats()
        : PlayerStats.fromJson(j['stats'] as Map<String, dynamic>),
  );
}

/// Career statistics, accumulated when a match is completed.
class PlayerStats {
  int matches;
  int innings;
  int runs;
  int balls;
  int fours;
  int sixes;
  int highest;
  int notOuts;
  int wickets;
  int ballsBowled;
  int runsConceded;
  int bestWickets;
  int bestRuns;

  /// Fielding: catches (including caught-and-bowled), run outs and
  /// stumpings where the fielder was recorded.
  int catches;
  int runOuts;
  int stumpings;

  PlayerStats({
    this.matches = 0,
    this.innings = 0,
    this.runs = 0,
    this.balls = 0,
    this.fours = 0,
    this.sixes = 0,
    this.highest = 0,
    this.notOuts = 0,
    this.wickets = 0,
    this.ballsBowled = 0,
    this.runsConceded = 0,
    this.bestWickets = 0,
    this.bestRuns = -1,
    this.catches = 0,
    this.runOuts = 0,
    this.stumpings = 0,
  });

  /// Zeroes everything, ready for a recompute from match history.
  void reset() {
    matches = 0;
    innings = 0;
    runs = 0;
    balls = 0;
    fours = 0;
    sixes = 0;
    highest = 0;
    notOuts = 0;
    wickets = 0;
    ballsBowled = 0;
    runsConceded = 0;
    bestWickets = 0;
    bestRuns = -1;
    catches = 0;
    runOuts = 0;
    stumpings = 0;
  }

  int get dismissals => innings - notOuts;
  double? get battingAverage => dismissals == 0 ? null : runs / dismissals;
  double get strikeRate => balls == 0 ? 0 : runs * 100 / balls;
  double get economy => ballsBowled == 0 ? 0 : runsConceded * 6 / ballsBowled;
  double? get bowlingAverage => wickets == 0 ? null : runsConceded / wickets;
  String get oversBowled => '${ballsBowled ~/ 6}.${ballsBowled % 6}';
  String get bestBowling => bestRuns < 0 ? '-' : '$bestWickets/$bestRuns';

  Map<String, dynamic> toJson() => {
    'matches': matches,
    'innings': innings,
    'runs': runs,
    'balls': balls,
    'fours': fours,
    'sixes': sixes,
    'highest': highest,
    'notOuts': notOuts,
    'wickets': wickets,
    'ballsBowled': ballsBowled,
    'runsConceded': runsConceded,
    'bestWickets': bestWickets,
    'bestRuns': bestRuns,
    'catches': catches,
    'runOuts': runOuts,
    'stumpings': stumpings,
  };

  factory PlayerStats.fromJson(Map<String, dynamic> j) => PlayerStats(
    matches: j['matches'] ?? 0,
    innings: j['innings'] ?? 0,
    runs: j['runs'] ?? 0,
    balls: j['balls'] ?? 0,
    fours: j['fours'] ?? 0,
    sixes: j['sixes'] ?? 0,
    highest: j['highest'] ?? 0,
    notOuts: j['notOuts'] ?? 0,
    wickets: j['wickets'] ?? 0,
    ballsBowled: j['ballsBowled'] ?? 0,
    runsConceded: j['runsConceded'] ?? 0,
    bestWickets: j['bestWickets'] ?? 0,
    bestRuns: j['bestRuns'] ?? -1,
    catches: j['catches'] ?? 0,
    runOuts: j['runOuts'] ?? 0,
    stumpings: j['stumpings'] ?? 0,
  );
}
