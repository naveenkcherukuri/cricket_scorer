import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/match.dart';
import '../models/player.dart';
import '../models/team.dart';

/// Where club data goes when the app is showing a club instead of this
/// phone's own data. [push] is called after every change.
abstract class CloudSink {
  void push(AppState state);

  /// Whether this user may delete (or abandon) [matchId] in the club: the
  /// owner, or whoever started it.
  bool canDelete(String matchId);
}

/// Single source of truth for players, teams and matches. On its own data
/// everything is persisted as JSON in SharedPreferences; while a club is
/// open ([inCloud]) the data mirrors the club and changes go to the cloud,
/// leaving this phone's saved data untouched.
class AppState extends ChangeNotifier {
  static const _kPlayers = 'players';
  static const _kTeams = 'teams';
  static const _kCurrentMatch = 'currentMatch';
  static const _kHistory = 'matchHistory';

  final List<Player> players = [];
  final List<Team> teams = [];
  final List<CricketMatch> history = [];
  CricketMatch? currentMatch;

  /// Other club members' matches being scored right now (club mode only).
  final List<CricketMatch> liveMatches = [];

  CloudSink? _cloud;
  bool get inCloud => _cloud != null;

  /// A club viewer: can follow and browse, not change anything.
  bool readOnly = false;

  /// Set while scoring must wait (e.g. offline in a club with several
  /// scorers, where two phones could otherwise score over each other).
  String? scoringBlockedReason;

  bool _loaded = false;
  bool get loaded => _loaded;

  SharedPreferences? _prefs;

  /// Set when something could not be read back; the app still starts with
  /// whatever was readable, and the unreadable data is kept under a
  /// `<key>.corrupt` copy instead of being overwritten.
  String? loadError;

  Future<void> load() async {
    if (_cloud != null) return; // a club is open: its data comes from there
    try {
      _prefs = await SharedPreferences.getInstance();
      // A club opened while this was loading: its data wins.
      if (_cloud != null) return;
      final p = _prefs!;
      players
        ..clear()
        ..addAll(_decodeList(p, _kPlayers, Player.fromJson));
      teams
        ..clear()
        ..addAll(_decodeList(p, _kTeams, Team.fromJson));
      history
        ..clear()
        ..addAll(_decodeList(p, _kHistory, CricketMatch.fromJson));
      final cm = p.getString(_kCurrentMatch);
      try {
        currentMatch = cm == null
            ? null
            : CricketMatch.fromJson(jsonDecode(cm) as Map<String, dynamic>);
      } catch (e) {
        _keepCorrupt(p, _kCurrentMatch, cm!, e);
        currentMatch = null;
      }
      // Career stats are always derived from history, so a save interrupted
      // between writing players and history can never count a match twice.
      recomputeStats();
    } catch (e) {
      loadError = 'Could not open saved data: $e';
    } finally {
      _loaded = true;
      notifyListeners();
    }
  }

  /// Decodes a stored list item by item, skipping (and keeping a copy of)
  /// anything unreadable rather than losing the whole list.
  List<T> _decodeList<T>(
    SharedPreferences p,
    String key,
    T Function(Map<String, dynamic>) fromJson,
  ) {
    final raw = p.getString(key);
    if (raw == null) return [];
    final List items;
    try {
      items = jsonDecode(raw) as List;
    } catch (e) {
      _keepCorrupt(p, key, raw, e);
      return [];
    }
    final out = <T>[];
    var bad = false;
    for (final item in items) {
      try {
        out.add(fromJson(Map<String, dynamic>.from(item as Map)));
      } catch (_) {
        bad = true;
      }
    }
    if (bad) _keepCorrupt(p, key, raw, 'some entries could not be read');
    return out;
  }

  void _keepCorrupt(SharedPreferences p, String key, String raw, Object e) {
    loadError = 'Some saved data could not be read ($key)';
    debugPrint('AppState: $key unreadable: $e');
    p.setString('$key.corrupt', raw);
  }

  Future<void> _save() async {
    final p = _prefs;
    if (p == null) return;
    await p.setString(
      _kPlayers,
      jsonEncode(players.map((e) => e.toJson()).toList()),
    );
    await p.setString(
      _kTeams,
      jsonEncode(teams.map((e) => e.toJson()).toList()),
    );
    // History is the bulk of the data and changes only when a match is
    // filed, imported or deleted, so it is not rewritten on every ball.
    if (_historyDirty) {
      _historyDirty = false;
      await p.setString(
        _kHistory,
        jsonEncode(history.map((e) => e.toJson()).toList()),
      );
    }
    if (currentMatch == null) {
      await p.remove(_kCurrentMatch);
    } else {
      await p.setString(_kCurrentMatch, jsonEncode(currentMatch!.toJson()));
    }
  }

  /// Persists and notifies. Called after any mutation, including in-match
  /// scoring so a crash never loses more than the last tap.
  void commit() {
    notifyListeners();
    final cloud = _cloud;
    if (cloud != null) {
      cloud.push(this);
      return;
    }
    if (_switching) return;
    // Never let one failed write stop every later save.
    _pendingSave = _pendingSave.then((_) => _save()).catchError((Object e) {
      _historyDirty = true;
      saveError = 'Could not save: $e';
      debugPrint('AppState: save failed: $e');
    });
  }

  bool _historyDirty = false;

  /// The most recent save failure, if any.
  String? saveError;

  Future<void> _pendingSave = Future.value();

  /// Completes once every commit issued so far has been written to disk.
  Future<void> get saved => _pendingSave;

  // ------------------------------------------------------------ clubs

  /// Switches to a club's data, which then arrives through [applyCloud].
  /// This phone's own saved data is not touched.
  Future<void> attachCloud(CloudSink sink, {bool readOnly = false}) async {
    await _pendingSave; // let any personal save finish first
    _cloud = sink;
    this.readOnly = readOnly;
    players.clear();
    teams.clear();
    history.clear();
    liveMatches.clear();
    currentMatch = null;
    loadError = null;
    notifyListeners();
  }

  /// Back to this phone's own data.
  Future<void> detachCloud() async {
    // Until the phone's own data is loaded back, nothing may be saved:
    // the lists still hold the club's data.
    _switching = true;
    _cloud = null;
    readOnly = false;
    scoringBlockedReason = null;
    liveMatches.clear();
    try {
      await load();
    } finally {
      _switching = false;
    }
  }

  bool _switching = false;

  /// Replaces the in-memory data with the club's latest, without pushing it
  /// back. Pass only what changed; [setCurrent] distinguishes "no match" from
  /// "unchanged".
  void applyCloud({
    List<Player>? players,
    List<Team>? teams,
    List<CricketMatch>? history,
    List<CricketMatch>? live,
    bool setCurrent = false,
    CricketMatch? current,
  }) {
    if (players != null) {
      this.players
        ..clear()
        ..addAll(players);
      _sortPlayers();
    }
    if (teams != null) {
      this.teams
        ..clear()
        ..addAll(teams);
    }
    if (history != null) {
      this.history
        ..clear()
        ..addAll(history);
    }
    if (live != null) {
      liveMatches
        ..clear()
        ..addAll(live);
    }
    if (setCurrent) currentMatch = current;
    if (players != null || history != null) recomputeStats();
    _loaded = true;
    notifyListeners();
  }

  static String newId() =>
      '${DateTime.now().microsecondsSinceEpoch}${UniqueKey().hashCode}';

  // -------------------------------------------------------------- players

  Player? playerById(String id) {
    for (final p in players) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// A registered player's name; for a deleted player, the name saved in
  /// the scorecards they played in.
  String playerName(String id) {
    final p = playerById(id);
    if (p != null) return p.name;
    for (final m in [?currentMatch, ...history]) {
      final n = m.playerNames[id];
      if (n != null) return n;
    }
    return '?';
  }

  bool nameTaken(String name, {String? exceptId}) {
    final n = name.trim().toLowerCase();
    return players.any((p) => p.id != exceptId && p.name.toLowerCase() == n);
  }

  /// Returns null on success, or an error message.
  String? addPlayer(String name) {
    final n = name.trim();
    if (n.isEmpty) return 'Name cannot be empty';
    if (nameTaken(n)) return 'A player named "$n" already exists';
    players.add(Player(id: newId(), name: n));
    players.sort(
      (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    );
    commit();
    return null;
  }

  String? renamePlayer(Player player, String name) {
    final n = name.trim();
    if (n.isEmpty) return 'Name cannot be empty';
    if (nameTaken(n, exceptId: player.id)) {
      return 'A player named "$n" already exists';
    }
    player.name = n;
    players.sort(
      (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    );
    commit();
    return null;
  }

  /// Saved teams that include [playerId].
  List<Team> teamsWithPlayer(String playerId) =>
      teams.where((t) => t.playerIds.contains(playerId)).toList();

  /// Whether [playerId] is in the match being scored.
  bool inCurrentMatch(String playerId) =>
      currentMatch?.playerNames.containsKey(playerId) ?? false;

  void deletePlayer(Player player) {
    players.remove(player);
    for (final t in teams) {
      t.playerIds.remove(player.id);
    }
    commit();
  }

  // ---------------------------------------------------------------- teams

  Team? teamById(String id) {
    for (final t in teams) {
      if (t.id == id) return t;
    }
    return null;
  }

  String? validateTeam(
    String name,
    List<String> playerIds, {
    String? exceptId,
  }) {
    final n = name.trim();
    if (n.isEmpty) return 'Team name cannot be empty';
    if (teams.any(
      (t) => t.id != exceptId && t.name.toLowerCase() == n.toLowerCase(),
    )) {
      return 'A team named "$n" already exists';
    }
    if (playerIds.length < Team.minPlayers ||
        playerIds.length > Team.maxPlayers) {
      return 'A team needs ${Team.minPlayers}–${Team.maxPlayers} players';
    }
    return null;
  }

  String? saveTeam({
    Team? existing,
    required String name,
    required List<String> playerIds,
  }) {
    final err = validateTeam(name, playerIds, exceptId: existing?.id);
    if (err != null) return err;
    if (existing == null) {
      teams.add(
        Team(id: newId(), name: name.trim(), playerIds: List.of(playerIds)),
      );
    } else {
      existing.name = name.trim();
      existing.playerIds = List.of(playerIds);
    }
    commit();
    return null;
  }

  void deleteTeam(Team team) {
    teams.remove(team);
    commit();
  }

  // -------------------------------------------------------------- matches

  /// Squads may share one player, who then plays for both sides; more than
  /// that is refused. Returns why, or null.
  String? commonPlayersProblem(List<String> a, List<String> b) {
    final shared = a.where(b.contains).toList();
    if (shared.length <= CricketMatch.maxCommonPlayers) return null;
    return '${shared.map(playerName).join(', ')} are in both teams. Only one '
        'player can play for both sides';
  }

  CricketMatch startMatch({
    required Team teamA,
    required Team teamB,
    required int overs,
    required MatchType type,
    required String battingFirstId,
    int? chaseTarget,
    String? tossWinnerId,
    bool? tossChoseBat,
  }) {
    final problem = commonPlayersProblem(teamA.playerIds, teamB.playerIds);
    if (problem != null) throw ArgumentError(problem);
    final ids = {...teamA.playerIds, ...teamB.playerIds};
    final m = CricketMatch(
      id: newId(),
      createdAt: DateTime.now(),
      teamAId: teamA.id,
      teamBId: teamB.id,
      overs: overs,
      type: type,
      chaseTarget: chaseTarget,
      battingFirstId: battingFirstId,
      tossWinnerId: tossWinnerId,
      tossChoseBat: tossChoseBat,
      teamNames: {teamA.id: teamA.name, teamB.id: teamB.name},
      playerNames: {for (final id in ids) id: playerName(id)},
      teamPlayers: {
        teamA.id: List.of(teamA.playerIds),
        teamB.id: List.of(teamB.playerIds),
      },
    );
    m.startNextInnings();
    currentMatch = m;
    commit();
    return m;
  }

  /// Applies career stats once and moves the match to history.
  void finishMatch() {
    var m = currentMatch;
    if (m == null) return;
    if (history.any((h) => h.id == m!.id)) {
      // Already filed (e.g. it arrived in a copy from the host while this
      // phone held the live copy): never store or count it twice.
      currentMatch = null;
      commit();
      return;
    }
    m = adoptMatch(m);
    if (!m.statsApplied) {
      _applyStats(m);
      m.statsApplied = true;
    }
    history.insert(0, m);
    _historyDirty = true;
    currentMatch = null;
    commit();
  }

  /// Saves [m] (the finished current match) and starts a new match between
  /// the same sides in the same format, with [battingFirstId] batting first.
  /// Saved teams play with their current squads; one-off sides keep the
  /// squad they had, minus any player since deleted. Returns null on
  /// success, or why not (nothing is saved then).
  String? startRematch(
    CricketMatch m, {
    required String battingFirstId,
    int? overs,
    int? chaseTarget,
  }) {
    if (!identical(m, currentMatch) || !m.isComplete) {
      return 'The match is not over yet';
    }
    final o = overs ?? m.overs;
    if (o < 1 || o > 50) return 'Overs must be between 1 and 50';
    final target = chaseTarget ?? m.chaseTarget;
    if (m.type == MatchType.chaseTarget &&
        (target == null || target < 1 || target > o * 36)) {
      return 'Enter a target that can be reached in $o overs';
    }
    if (battingFirstId != m.teamAId && battingFirstId != m.teamBId) {
      return 'That team is not in this match';
    }
    Team side(String id) {
      for (final t in teams) {
        if (t.id == id) return t;
      }
      return Team(
        id: id,
        name: m.teamName(id),
        playerIds: [
          for (final p in m.teamPlayers[id] ?? const <String>[])
            if (playerById(p) != null) p,
        ],
      );
    }

    final a = side(m.teamAId);
    final b = side(m.teamBId);
    for (final t in [a, b]) {
      if (t.playerIds.length < Team.minPlayers) {
        return '${t.name} now has fewer than ${Team.minPlayers} players. '
            'Set up the next match from New match.';
      }
    }
    final shared = commonPlayersProblem(a.playerIds, b.playerIds);
    if (shared != null) return '$shared. Set up the next match from New match.';
    final type = m.type;
    finishMatch();
    startMatch(
      teamA: a,
      teamB: b,
      overs: o,
      type: type,
      battingFirstId: battingFirstId,
      chaseTarget: type == MatchType.chaseTarget ? target : null,
    );
    return null;
  }

  /// Makes a match that came from another device refer to this device's
  /// players. Unknown player ids are matched to local players by name
  /// (case-insensitive) or registered fresh, and every reference in the
  /// match is rewritten. Matches created here are returned unchanged.
  CricketMatch adoptMatch(CricketMatch m, [ImportResult? r]) {
    final map = <String, String>{};
    final before = players.length;
    for (final e in m.playerNames.entries) {
      if (playerById(e.key) != null) continue;
      map[e.key] = _localPlayerFor(e.value, r);
    }
    if (map.isEmpty) return m;
    if (players.length != before) _sortPlayers();
    return CricketMatch.fromJson(
      _remapIds(m.toJson(), map) as Map<String, dynamic>,
    );
  }

  static dynamic _remapIds(dynamic v, Map<String, String> map) {
    if (v is String) return map[v] ?? v;
    if (v is List) return [for (final e in v) _remapIds(e, map)];
    if (v is Map) {
      return {
        for (final e in v.entries)
          _remapIds(e.key, map) as String: _remapIds(e.value, map),
      };
    }
    return v;
  }

  /// Whether [m] may be deleted or abandoned here (always, on this phone's
  /// own data; in a club, by the owner or whoever started it).
  bool canDeleteMatch(CricketMatch m) => _cloud?.canDelete(m.id) ?? true;

  /// Can score [currentMatch]: always on this phone's own data; in a club,
  /// scorers can, and so can a viewer the match was handed to (in a club
  /// the current match is always the one this user is scoring).
  bool get canScoreCurrent => !readOnly || (inCloud && currentMatch != null);

  /// How long a match must have been going before it can be discarded
  /// from the home screen.
  static const discardAfter = Duration(hours: 1);

  /// Whether [m] is an unfinished match started at least [discardAfter]
  /// ago that this user may throw away (see [canDeleteMatch]).
  bool canDiscardStale(CricketMatch m, {DateTime? now}) =>
      !m.isComplete &&
      canDeleteMatch(m) &&
      (now ?? DateTime.now()).difference(m.createdAt) >= discardAfter;

  /// Drops the current match without saving it or recording any stats.
  void abandonMatch() {
    currentMatch = null;
    commit();
  }

  /// Removes a match and its contribution to career stats.
  void deleteHistory(CricketMatch m) {
    history.remove(m);
    recomputeStats();
    commit();
  }

  /// Career stats are always the sum of the matches in [history].
  void recomputeStats() {
    _historyDirty = true;
    for (final p in players) {
      p.stats.reset();
    }
    for (final m in history.reversed) {
      _applyStats(m);
      m.statsApplied = true;
    }
  }

  // ---------------------------------------------------- import and export

  static const backupVersion = 1;

  /// This phone's own saved players, teams and match history, read
  /// straight from storage (so it works while a club is open, when the
  /// in-memory lists hold the club's data), in the backup format.
  Future<Map<String, dynamic>> localBackup() async {
    final p = await SharedPreferences.getInstance();
    List<dynamic> read(String key) {
      try {
        return (jsonDecode(p.getString(key) ?? '[]') as List?) ?? const [];
      } catch (_) {
        return const [];
      }
    }

    return {
      'app': 'cricket_scorer',
      'version': backupVersion,
      'players': read(_kPlayers),
      'teams': read(_kTeams),
      'history': read(_kHistory),
    };
  }

  /// Everything on this phone, for a backup file.
  Map<String, dynamic> exportJson() => {
    'app': 'cricket_scorer',
    'version': backupVersion,
    'exportedAt': DateTime.now().toIso8601String(),
    'players': players.map((e) => e.toJson()).toList(),
    'teams': teams.map((e) => e.toJson()).toList(),
    'history': history.map((e) => e.toJson()).toList(),
  };

  /// Merges players (by name) and teams (by name) from another phone.
  /// Stats are not copied: they come from matches in history.
  ImportResult importRegistry(Map<String, dynamic> json) {
    final r = ImportResult();
    final map = <String, String>{};
    for (final pj in (json['players'] as List? ?? const [])) {
      final j = Map<String, dynamic>.from(pj as Map);
      final name = (j['name'] as String? ?? '').trim();
      final id = j['id'] as String?;
      if (name.isEmpty || id == null) continue;
      map[id] = _localPlayerFor(name, r);
    }
    for (final tj in (json['teams'] as List? ?? const [])) {
      final j = Map<String, dynamic>.from(tj as Map);
      final name = (j['name'] as String? ?? '').trim();
      if (name.isEmpty) continue;
      final ids = <String>[];
      for (final id in (j['playerIds'] as List? ?? const []).cast<String>()) {
        final local = map[id];
        if (local != null && !ids.contains(local)) ids.add(local);
      }
      if (ids.length < Team.minPlayers) continue;
      Team? existing;
      for (final t in teams) {
        if (t.name.toLowerCase() == name.toLowerCase()) {
          existing = t;
          break;
        }
      }
      if (existing == null) {
        teams.add(Team(id: newId(), name: name, playerIds: ids));
        r.teamsAdded++;
      } else {
        // Merge rosters: never drop a local member.
        final merged = [...existing.playerIds];
        for (final id in ids) {
          if (merged.length >= Team.maxPlayers) break;
          if (!merged.contains(id)) merged.add(id);
        }
        if (merged.length != existing.playerIds.length) {
          existing.playerIds = merged;
          r.teamsUpdated++;
        }
      }
    }
    if (r.playersAdded > 0) _sortPlayers();
    commit();
    return r;
  }

  /// Merges a backup made with [exportJson]: players and teams by name,
  /// matches by id, then career stats are recomputed from the combined
  /// history. Nothing already on this phone is removed.
  ImportResult importBackup(Map<String, dynamic> json) {
    if (json['app'] != 'cricket_scorer') {
      throw const FormatException('Not a Cricket Scorer backup');
    }
    // Parse every match before changing anything, so a bad file is
    // rejected whole instead of half-imported.
    final parsed = <CricketMatch>[];
    try {
      for (final mj in (json['history'] as List? ?? const [])) {
        parsed.add(CricketMatch.fromJson(Map<String, dynamic>.from(mj as Map)));
      }
    } catch (_) {
      throw const FormatException('The backup has a match that cannot be read');
    }
    final r = importRegistry(json);
    for (var m in parsed) {
      if (history.any((h) => h.id == m.id)) continue;
      m = adoptMatch(m, r);
      history.add(m);
      r.matchesAdded++;
    }
    history.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    // A live copy of a match that is now filed in history is finished.
    if (currentMatch != null && history.any((h) => h.id == currentMatch!.id)) {
      currentMatch = null;
    }
    recomputeStats();
    commit();
    return r;
  }

  /// Local player id for [name], registering the player if needed.
  String _localPlayerFor(String name, [ImportResult? r]) {
    final lower = name.trim().toLowerCase();
    for (final p in players) {
      if (p.name.toLowerCase() == lower) return p.id;
    }
    final p = Player(id: newId(), name: name.trim());
    players.add(p);
    r?.playersAdded++;
    return p.id;
  }

  void _sortPlayers() => players.sort(
    (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
  );

  void _applyStats(CricketMatch m) {
    // A set: a player listed in both squads still played one match.
    for (final id in {...m.teamPlayers.values.expand((e) => e)}) {
      playerById(id)?.stats.matches++;
    }
    // Super overs decide the match but, as in official records, do not count
    // towards career figures.
    for (final inn in m.mainInnings) {
      for (final b in inn.balls) {
        final s = b.wicket == null || b.fielderId == null
            ? null
            : playerById(b.fielderId!)?.stats;
        switch (b.wicket) {
          case WicketType.caught when s != null:
            s.catches++;
          case WicketType.runOut when s != null:
            s.runOuts++;
          case WicketType.stumped when s != null:
            s.stumpings++;
          default:
            break;
        }
      }
      for (final f in inn.batterFigures.values) {
        final s = playerById(f.playerId)?.stats;
        if (s == null) continue;
        s.innings++;
        s.runs += f.runs;
        s.balls += f.balls;
        s.fours += f.fours;
        s.sixes += f.sixes;
        if (f.runs > s.highest) s.highest = f.runs;
        if (!f.isOut) s.notOuts++;
      }
      for (final f in inn.bowlerFigures.values) {
        final s = playerById(f.playerId)?.stats;
        if (s == null) continue;
        s.ballsBowled += f.balls;
        s.runsConceded += f.runs;
        s.wickets += f.wickets;
        final better =
            f.wickets > s.bestWickets ||
            (f.wickets == s.bestWickets &&
                (s.bestRuns < 0 || f.runs < s.bestRuns));
        if (better) {
          s.bestWickets = f.wickets;
          s.bestRuns = f.runs;
        }
      }
    }
  }
}

/// Tally of what an import changed, for a one-line summary.
class ImportResult {
  int playersAdded = 0;
  int teamsAdded = 0;
  int teamsUpdated = 0;
  int matchesAdded = 0;

  bool get isEmpty =>
      playersAdded == 0 &&
      teamsAdded == 0 &&
      teamsUpdated == 0 &&
      matchesAdded == 0;

  String get summary {
    if (isEmpty) return 'Nothing new to add';
    String n(int c, String w) => '$c $w${c == 1 ? '' : 's'}';
    final bits = <String>[
      if (playersAdded > 0) n(playersAdded, 'player'),
      if (teamsAdded > 0) n(teamsAdded, 'team'),
      if (teamsUpdated > 0) '${n(teamsUpdated, 'team')} updated',
      if (matchesAdded > 0) n(matchesAdded, 'match'),
    ];
    return 'Added ${bits.join(', ')}';
  }
}
