import '../models/match.dart';

/// One player's part in one saved match (main innings only — super overs are
/// kept out of records, as in official statistics). A player on both sides
/// gets one line per side: their innings for each, kept apart so two
/// innings never add up to one score.
class PlayerMatchLine {
  final CricketMatch match;
  final String playerId;
  final String teamId;
  bool batted = false, out = false, retiredHurt = false;
  int runs = 0, balls = 0, fours = 0, sixes = 0;
  bool bowled = false;
  int wickets = 0, runsConceded = 0, ballsBowled = 0;
  int catches = 0, runOuts = 0, stumpings = 0;

  PlayerMatchLine(this.match, this.playerId, this.teamId);

  /// Played for both sides; this line is their part for [teamId].
  bool get forBothSides => match.isCommon(playerId);

  String get opponent => match.teamName(match.otherTeam(teamId));

  /// "vs Tigers", or for a player on both sides "for Lions vs Tigers".
  String get title => forBothSides
      ? 'for ${match.teamName(teamId)} vs $opponent'
      : 'vs $opponent';

  /// 'won', 'lost', 'tied' or null (single-innings formats, unfinished, or
  /// a player on both sides).
  String? get outcome {
    if (match.type != MatchType.twoInnings || !match.isComplete) return null;
    // Played for both sides: neither won nor lost.
    if (match.isCommon(playerId)) return null;
    final w = match.winnerTeamId;
    if (w == null) return 'tied';
    return w == teamId ? 'won' : 'lost';
  }

  String get battingText => batted ? '$runs${out ? '' : '*'} ($balls)' : 'DNB';
  String get bowlingText => bowled
      ? '$wickets/$runsConceded (${ballsBowled ~/ 6}.${ballsBowled % 6})'
      : '-';
}

class LeaderEntry {
  final String playerId;
  final String value;
  final String? detail;
  final CricketMatch? match;
  const LeaderEntry(this.playerId, this.value, {this.detail, this.match});
}

class TeamRecord {
  final String name;
  int played = 0, won = 0, lost = 0, tied = 0;
  TeamRecord(this.name);
  double get winPercent => played == 0 ? 0 : won * 100 / played;
}

/// One player's results in two-innings matches, the same matches
/// [Records.teamRecords] counts. A match where they played for both sides
/// counts for neither.
class PlayerResult {
  final String playerId;
  String name;
  int played = 0, won = 0, lost = 0, tied = 0;
  PlayerResult(this.playerId, this.name);
  double get winPercent => played == 0 ? 0 : won * 100 / played;
}

/// Records derived from saved matches. Player ids are this phone's ids
/// (history is adopted on import), so lines group by id; teams group by
/// name, since quick sides get a fresh id every match.
class Records {
  final List<CricketMatch> history;

  /// Oldest first.
  late final List<PlayerMatchLine> lines = _lines();

  Records(this.history);

  List<PlayerMatchLine> _lines() {
    final out = <PlayerMatchLine>[];
    for (final m in history.reversed) {
      // Keyed by player, and for a player on both sides by player and side.
      final byPlayer = <String, PlayerMatchLine>{};
      String key(String id, String team) => m.isCommon(id) ? '$id|$team' : id;
      for (final e in m.teamPlayers.entries) {
        for (final id in e.value) {
          byPlayer.putIfAbsent(
            key(id, e.key),
            () => PlayerMatchLine(m, id, e.key),
          );
        }
      }
      for (final inn in m.mainInnings) {
        for (final f in inn.batterFigures.values) {
          final l = byPlayer[key(f.playerId, inn.battingTeamId)];
          if (l == null) continue;
          l.batted = true;
          l.runs += f.runs;
          l.balls += f.balls;
          l.fours += f.fours;
          l.sixes += f.sixes;
          l.out = l.out || f.isOut;
          l.retiredHurt = f.retiredHurt;
        }
        for (final b in inn.balls) {
          final f = b.fielderId;
          if (b.wicket == null || f == null) continue;
          final l = byPlayer[key(f, inn.bowlingTeamId)];
          if (l == null) continue;
          switch (b.wicket!) {
            case WicketType.caught:
              l.catches++;
            case WicketType.runOut:
              l.runOuts++;
            case WicketType.stumped:
              l.stumpings++;
            default:
              break;
          }
        }
        for (final f in inn.bowlerFigures.values) {
          final l = byPlayer[key(f.playerId, inn.bowlingTeamId)];
          if (l == null) continue;
          l.bowled = true;
          l.wickets += f.wickets;
          l.runsConceded += f.runs;
          l.ballsBowled += f.balls;
        }
      }
      out.addAll(byPlayer.values);
    }
    return out;
  }

  /// A player's matches, newest first.
  List<PlayerMatchLine> playerLines(String playerId) =>
      lines.where((l) => l.playerId == playerId).toList().reversed.toList();

  int fifties(String id) => lines
      .where((l) => l.playerId == id && l.runs >= 50 && l.runs < 100)
      .length;
  int hundreds(String id) =>
      lines.where((l) => l.playerId == id && l.runs >= 100).length;
  int threeWickets(String id) => lines
      .where((l) => l.playerId == id && l.wickets >= 3 && l.wickets < 5)
      .length;
  int fiveWickets(String id) =>
      lines.where((l) => l.playerId == id && l.wickets >= 5).length;

  /// Last [n] batting scores, newest first ("23*", "4").
  List<String> recentScores(String id, [int n = 5]) => [
    for (final l in playerLines(id).where((l) => l.batted).take(n))
      '${l.runs}${l.out ? '' : '*'}',
  ];

  List<LeaderEntry> _top(
    Iterable<MapEntry<String, num>> totals,
    String Function(num) fmt, {
    bool ascending = false,
    int n = 10,
    String? Function(String id)? detail,
  }) {
    final list = totals.where((e) => e.value > 0 || ascending).toList()
      ..sort(
        (a, b) =>
            ascending ? a.value.compareTo(b.value) : b.value.compareTo(a.value),
      );
    return [
      for (final e in list.take(n))
        LeaderEntry(e.key, fmt(e.value), detail: detail?.call(e.key)),
    ];
  }

  Map<String, num> _sum(num Function(PlayerMatchLine) f) {
    final m = <String, num>{};
    for (final l in lines) {
      m[l.playerId] = (m[l.playerId] ?? 0) + f(l);
    }
    return m;
  }

  /// Matches played (a player on both sides has two lines for one match).
  int _matches(String id) => {
    for (final l in lines)
      if (l.playerId == id) l.match.id,
  }.length;

  List<LeaderEntry> mostRuns() => _top(
    _sum((l) => l.runs).entries,
    (v) => '$v',
    detail: (id) => '${_matches(id)} mat',
  );

  List<LeaderEntry> mostWickets() => _top(
    _sum((l) => l.wickets).entries,
    (v) => '$v',
    detail: (id) => '${_matches(id)} mat',
  );

  /// Catches, run outs and stumpings together.
  List<LeaderEntry> mostDismissalsAsFielder() => _top(
    _sum((l) => l.catches + l.runOuts + l.stumpings).entries
        .where((e) => e.value > 0),
    (v) => '$v',
    detail: (id) {
      final c = _sum((l) => l.catches)[id] ?? 0;
      final r = _sum((l) => l.runOuts)[id] ?? 0;
      final st = _sum((l) => l.stumpings)[id] ?? 0;
      return [
        if (c > 0) '$c ct',
        if (r > 0) '$r ro',
        if (st > 0) '$st st',
      ].join(' · ');
    },
  );

  List<LeaderEntry> mostSixes() =>
      _top(_sum((l) => l.sixes).entries, (v) => '$v');

  List<LeaderEntry> mostFours() =>
      _top(_sum((l) => l.fours).entries, (v) => '$v');

  /// Best single-match scores.
  List<LeaderEntry> highestScores([int n = 10]) {
    final l = lines.where((l) => l.batted && l.runs > 0).toList()
      ..sort((a, b) {
        final r = b.runs.compareTo(a.runs);
        return r != 0 ? r : a.balls.compareTo(b.balls);
      });
    return [
      for (final x in l.take(n))
        LeaderEntry(
          x.playerId,
          '${x.runs}${x.out ? '' : '*'} (${x.balls})',
          detail: x.title,
          match: x.match,
        ),
    ];
  }

  /// Best single-match bowling: most wickets, then fewest runs.
  List<LeaderEntry> bestBowling([int n = 10]) {
    final l = lines.where((l) => l.bowled && l.wickets > 0).toList()
      ..sort((a, b) {
        final w = b.wickets.compareTo(a.wickets);
        return w != 0 ? w : a.runsConceded.compareTo(b.runsConceded);
      });
    return [
      for (final x in l.take(n))
        LeaderEntry(
          x.playerId,
          '${x.wickets}/${x.runsConceded}',
          detail: x.title,
          match: x.match,
        ),
    ];
  }

  /// Highest career strike rate, among players with at least [minBalls].
  List<LeaderEntry> bestStrikeRate({int minBalls = 30}) {
    final runs = _sum((l) => l.runs), balls = _sum((l) => l.balls);
    return _top(
      {
        for (final id in runs.keys)
          if (balls[id]! >= minBalls && balls[id]! > 0)
            id: runs[id]! * 100 / balls[id]!,
      }.entries,
      (v) => v.toStringAsFixed(1),
      detail: (id) => '${balls[id]} balls',
    );
  }

  /// Lowest career economy, among bowlers with at least [minBalls].
  List<LeaderEntry> bestEconomy({int minBalls = 24}) {
    final runs = _sum((l) => l.runsConceded),
        balls = _sum((l) => l.ballsBowled);
    return _top(
      {
        for (final id in runs.keys)
          if (balls[id]! >= minBalls && balls[id]! > 0)
            id: runs[id]! * 6 / balls[id]!,
      }.entries,
      (v) => v.toStringAsFixed(2),
      ascending: true,
      detail: (id) => '${balls[id]! ~/ 6}.${balls[id]! % 6} ov',
    );
  }

  /// Wins, losses and ties per player, most wins first (then fewest
  /// losses, then name).
  List<PlayerResult> playerResults() {
    final byId = <String, PlayerResult>{};
    final counted = <String>{};
    for (final l in lines) {
      final o = l.outcome;
      if (o == null) continue;
      // One result per player per match.
      if (!counted.add('${l.playerId}|${l.match.id}')) continue;
      final r = byId.putIfAbsent(l.playerId, () => PlayerResult(l.playerId, ''))
        // Lines run oldest first: the newest name wins.
        ..name = l.match.playerName(l.playerId)
        ..played += 1;
      switch (o) {
        case 'won':
          r.won++;
        case 'lost':
          r.lost++;
        default:
          r.tied++;
      }
    }
    return byId.values.toList()..sort((a, b) {
      var c = b.won.compareTo(a.won);
      if (c != 0) return c;
      c = a.lost.compareTo(b.lost);
      return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
  }

  /// Win/loss/tie by team name, two-innings matches only (the other formats
  /// have no opponent result). Most wins first.
  List<TeamRecord> teamRecords() {
    final byName = <String, TeamRecord>{};
    for (final m in history) {
      if (m.type != MatchType.twoInnings || !m.isComplete) continue;
      final w = m.winnerTeamId;
      for (final id in [m.teamAId, m.teamBId]) {
        final r = byName.putIfAbsent(
          m.teamName(id).toLowerCase(),
          () => TeamRecord(m.teamName(id)),
        );
        r.played++;
        if (w == null) {
          r.tied++;
        } else if (w == id) {
          r.won++;
        } else {
          r.lost++;
        }
      }
    }
    return byName.values.toList()..sort((a, b) {
      final w = b.won.compareTo(a.won);
      return w != 0 ? w : a.lost.compareTo(b.lost);
    });
  }
}
