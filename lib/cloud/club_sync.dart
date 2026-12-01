import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/match.dart';
import '../models/player.dart';
import '../models/team.dart';
import '../services/app_state.dart';

/// One change to make in a club: set [data] at `collection/id`, or delete
/// the document when [data] is null.
class ClubWrite {
  final String collection;
  final String id;
  final Map<String, dynamic>? data;
  const ClubWrite(this.collection, this.id, this.data);

  @override
  String toString() => '${data == null ? 'delete' : 'set'} $collection/$id';
}

/// A club document as plain data (no Firestore types), so [ClubMirror] can
/// be tested without Firebase.
typedef ClubDoc = ({String id, Map<String, dynamic> data});

/// The bookkeeping between a club's documents and [AppState], without any
/// Firestore I/O.
///
/// It remembers what the club holds (as far as this phone has seen or
/// written), so that [diff] writes only what changed, and so that snapshots
/// of this phone's own writes don't replace objects the screens are using.
class ClubMirror {
  ClubMirror(this.uid);

  /// The signed-in user: their live match is this phone's current match.
  final String uid;

  final _players = <String, String>{}; // id -> name
  final _teams = <String, String>{}; // id -> canonical JSON
  final _status = <String, String>{}; // match id -> 'live' | 'done'
  final _liveJson = <String, String>{}; // live match id -> canonical JSON

  /// Each match document's version: every write must be exactly the next
  /// one (enforced by the rules), so an out-of-date write — e.g. queued
  /// on a phone that was offline while someone else took over — is refused
  /// instead of overwriting newer balls.
  final _version = <String, int>{};

  /// The version and status the club last showed for each match, to fall
  /// back to when a write is refused (see [rollback]).
  final _serverVersion = <String, int>{};
  final _serverStatus = <String, String>{};

  /// Who is the scorer of each match (its `scorerUid`).
  final _scorer = <String, String>{};

  /// Called when a known match changes scorer (hand-over, take back).
  void Function(String matchId, String from, String to)? onScorerChanged;

  /// Who started [matchId] (null if unknown).
  String? createdByOf(String matchId) => _createdBy[matchId];

  /// Who started each match (`createdBy`; older documents: the scorer when
  /// first seen). Kept when a match is taken over.
  final _createdBy = <String, String>{};

  /// The owner, or whoever started [matchId] (a match not yet in the club
  /// was started here).
  bool canDelete(String matchId, {required bool isOwner}) =>
      isOwner || (_createdBy[matchId] ?? uid) == uid;

  String? scorerOf(String matchId) => _scorer[matchId];

  /// Match ids held locally (history + current) after the last apply/push;
  /// one that disappears locally was deleted here and is deleted remotely.
  Set<String> _localMatchIds = {};

  static String _teamKey(String name, List<String> ids) =>
      jsonEncode({'name': name, 'playerIds': ids});

  static String _matchKey(CricketMatch m) => jsonEncode(m.toJson());

  void onPlayers(AppState s, List<ClubDoc> docs) {
    final existing = {for (final p in s.players) p.id: p};
    final out = <Player>[];
    _players.clear();
    for (final d in docs) {
      final name = d.data['name'];
      if (name is! String) continue;
      _players[d.id] = name;
      final p = existing[d.id];
      if (p != null) {
        p.name = name; // keep the object (screens may hold it)
        out.add(p);
      } else {
        out.add(Player(id: d.id, name: name));
      }
    }
    s.applyCloud(players: out);
  }

  void onTeams(AppState s, List<ClubDoc> docs) {
    final existing = {for (final t in s.teams) t.id: t};
    final out = <Team>[];
    _teams.clear();
    for (final d in docs) {
      final name = d.data['name'];
      final ids = d.data['playerIds'];
      if (name is! String || ids is! List) continue;
      final playerIds = ids.whereType<String>().toList();
      _teams[d.id] = _teamKey(name, playerIds);
      final t = existing[d.id];
      if (t != null) {
        t
          ..name = name
          ..playerIds = playerIds;
        out.add(t);
      } else {
        out.add(Team(id: d.id, name: name, playerIds: playerIds));
      }
    }
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    s.applyCloud(teams: out);
  }

  void onMatches(AppState s, List<ClubDoc> docs) {
    final known = {
      for (final m in [...s.history, ?s.currentMatch, ...s.liveMatches])
        m.id: m,
    };
    final history = <CricketMatch>[];
    final live = <CricketMatch>[];
    CricketMatch? mine;
    _status.clear();
    _liveJson.clear();
    _serverVersion.clear();
    _serverStatus.clear();
    for (final d in docs) {
      // One bad document (another build, a bug, a hand edit) is skipped;
      // it must never stop every other match from arriving.
      try {
        final status = d.data['status'];
        final raw = d.data['match'];
        if (status is! String || raw is! Map) continue;
        if (status != 'live' && status != 'done') continue;
        // Through JSON so Firestore's map/list types become plain ones.
        final parsed = CricketMatch.fromJson(
          jsonDecode(jsonEncode(raw)) as Map<String, dynamic>,
        );
        // A document claiming to be a different match is ignored: it could
        // otherwise overwrite that match here.
        if (parsed.id != d.id) continue;
        final key = _matchKey(parsed);
        final rawVersion = d.data['version'];
        final v = rawVersion is num ? rawVersion.toInt() : 0;
        final scorer = d.data['scorerUid'];
        final local = known[d.id];
        final cur = s.currentMatch;
        final CricketMatch m;
        if (status == 'live' &&
            scorer == uid &&
            cur != null &&
            cur.id == d.id &&
            v <= (_version[d.id] ?? 0)) {
          // Our own live match, at or behind what this phone has written: a
          // snapshot can lag behind fast taps and must never wind the match
          // back. (A newer version than ours came from another phone signed
          // in to the same account; then the club's copy wins, below.)
          m = cur;
        } else if (local != null && _matchKey(local) == key) {
          m = local; // unchanged: keep the object screens are using
        } else {
          m = parsed;
        }
        _status[d.id] = status;
        _serverStatus[d.id] = status;
        _serverVersion[d.id] = v;
        if (scorer is String) {
          final before = _scorer[d.id];
          _scorer[d.id] = scorer;
          if (before != null && before != scorer) {
            onScorerChanged?.call(d.id, before, scorer);
          }
        }
        final createdBy = d.data['createdBy'];
        if (createdBy is String) {
          _createdBy[d.id] = createdBy;
        } else if (scorer is String) {
          _createdBy.putIfAbsent(d.id, () => scorer);
        }
        // Never go backwards for a match this phone is writing.
        _version[d.id] = identical(m, cur)
            ? (v > (_version[d.id] ?? 0) ? v : _version[d.id]!)
            : v;
        if (status == 'done') {
          history.add(m);
        } else {
          // What the club holds. For our own match this may lag behind; the
          // next push then sees the difference and sends the newest copy.
          _liveJson[d.id] = key;
          if (scorer == uid) {
            if (mine == null || m.createdAt.isAfter(mine.createdAt)) mine = m;
          } else {
            live.add(m);
          }
        }
      } catch (e) {
        debugPrint('ClubMirror: unreadable match ${d.id}: $e');
      }
    }
    history.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    live.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    s.applyCloud(history: history, live: live, setCurrent: true, current: mine);
    _localMatchIds = {
      for (final m in [...history, ?mine]) m.id,
    };
  }

  /// A write of these matches was refused (e.g. the scorer was made a viewer
  /// mid-match): go back to what the club last showed, so the next push
  /// sends the newest copy with the right version instead of being stuck
  /// one version ahead forever.
  void rollback(Iterable<String> matchIds) {
    for (final id in matchIds) {
      final v = _serverVersion[id];
      if (v == null) {
        _version.remove(id);
      } else {
        _version[id] = v;
      }
      final st = _serverStatus[id];
      if (st == null) {
        _status.remove(id);
      } else {
        _status[id] = st;
      }
      _liveJson.remove(id);
    }
  }

  /// The club has [matchId] as finished.
  bool isDone(String matchId) => _status[matchId] == 'done';

  /// The club already has [matchId] as a live match (written at least once).
  bool isWrittenLive(String matchId) => _status[matchId] == 'live';

  /// Writes needed to bring the club in line with [s] after a local change.
  /// With [includeLive] false the match being scored is left for a later
  /// call (it stays "changed" until written).
  List<ClubWrite> diff(AppState s, {bool includeLive = true}) {
    final out = <ClubWrite>[];

    // The club allows names of up to 60 characters (an imported backup
    // could hold longer ones).
    String fit(String n) => n.length <= 60 ? n : n.substring(0, 60);
    final players = {for (final p in s.players) p.id: fit(p.name)};
    for (final e in players.entries) {
      if (_players[e.key] != e.value) {
        out.add(ClubWrite('players', e.key, {'name': e.value}));
        _players[e.key] = e.value;
      }
    }
    for (final id in _players.keys.toList()) {
      if (!players.containsKey(id)) {
        out.add(ClubWrite('players', id, null));
        _players.remove(id);
      }
    }

    final teamIds = <String>{};
    for (final t in s.teams) {
      teamIds.add(t.id);
      final key = _teamKey(fit(t.name), t.playerIds);
      if (_teams[t.id] != key) {
        out.add(
          ClubWrite('teams', t.id, {
            'name': fit(t.name),
            'playerIds': List.of(t.playerIds),
          }),
        );
        _teams[t.id] = key;
      }
    }
    for (final id in _teams.keys.toList()) {
      if (!teamIds.contains(id)) {
        out.add(ClubWrite('teams', id, null));
        _teams.remove(id);
      }
    }

    Map<String, dynamic> doc(CricketMatch m, String status) {
      final v = (_version[m.id] ?? 0) + 1;
      _version[m.id] = v;
      return {
        'match': m.toJson(),
        'status': status,
        'scorerUid': uid,
        'createdBy': _createdBy.putIfAbsent(m.id, () => uid),
        'version': v,
        'createdAt': m.createdAt.toIso8601String(),
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
      };
    }

    final local = <String>{};
    for (final m in s.history) {
      local.add(m.id);
      // History is filed once; only a new or just-finished match is written.
      if (_status[m.id] != 'done') {
        out.add(ClubWrite('matches', m.id, doc(m, 'done')));
        _status[m.id] = 'done';
        _liveJson.remove(m.id);
      }
    }
    final cur = s.currentMatch;
    if (cur != null) local.add(cur.id);
    if (cur != null && includeLive) {
      final key = _matchKey(cur);
      if (_status[cur.id] != 'live' || _liveJson[cur.id] != key) {
        out.add(ClubWrite('matches', cur.id, doc(cur, 'live')));
        _status[cur.id] = 'live';
        _liveJson[cur.id] = key;
      }
    }
    for (final id in _localMatchIds.difference(local)) {
      // Abandoned here, or deleted from history here. (Only by the owner or
      // whoever started it; the screens check, and the rules enforce.)
      out.add(ClubWrite('matches', id, null));
      _status.remove(id);
      _liveJson.remove(id);
    }
    _localMatchIds = local;
    return out;
  }
}

/// Keeps [AppState] and one club's Firestore data in step: listens to the
/// club's players, teams and matches, and pushes every local change.
/// Firestore's offline cache means scoring keeps working without signal;
/// writes go up when the phone is back online.
class ClubSync implements CloudSink {
  ClubSync({
    required this.db,
    required this.clubId,
    required String uid,
    required this.state,
    this.onError,
    this.onStatus,
    this.realtime,
    this.isOwner,
    void Function(String matchId, String from, String to)? onScorerChanged,
  }) : mirror = ClubMirror(uid) {
    mirror.onScorerChanged = (id, from, to) {
      if (from == mirror.uid) {
        // Handed over or taken back: nothing of ours is waiting to go out
        // for it any more (held balls were flushed before a hand-over).
        _flush?.cancel();
        _flush = null;
        _storeHeld(null);
      }
      onScorerChanged?.call(id, from, to);
    };
  }

  /// Whether the signed-in user owns the club (may delete any match).
  final bool Function()? isOwner;

  @override
  bool canDelete(String matchId) =>
      mirror.canDelete(matchId, isOwner: isOwner?.call() ?? false);

  final FirebaseFirestore db;
  final String clubId;
  final AppState state;
  final ClubMirror mirror;
  final void Function(String message)? onError;

  /// Connection and sync state, from Firestore's snapshot metadata: online
  /// once data comes from the server rather than the phone's cache, and
  /// [pending] while this phone has changes not yet confirmed by the server.
  final void Function({required bool online, required bool pending})? onStatus;
  final _subs = <StreamSubscription<Object?>>[];
  bool _seenMatches = false;

  /// Whether anyone else has [matchId] open. If not, the scorer's balls are
  /// grouped into fewer writes (see [push]); with no answer, write every ball.
  final bool Function(String matchId)? realtime;

  /// Longest a ball waits before being written when scoring alone.
  static const flushAfter = Duration(seconds: 8);
  Timer? _flush;

  // Balls held back are also kept on the phone, so if the app is killed
  // before they are written they are sent the next time the club opens.
  String get _heldKey => 'club.$clubId.held';
  Future<String?>? _held;
  bool _heldChecked = false;
  bool _heldStored = false;
  bool _stopped = false;

  DocumentReference<Map<String, dynamic>> get _club =>
      db.collection('clubs').doc(clubId);

  static List<ClubDoc> _docs(QuerySnapshot<Map<String, dynamic>> q) => [
    for (final d in q.docs) (id: d.id, data: d.data()),
  ];

  void start() {
    _held = SharedPreferences.getInstance()
        .then((p) => p.getString(_heldKey))
        .catchError((Object _) => null);
    _subs.addAll([
      _club
          .collection('players')
          .snapshots()
          .listen((q) => mirror.onPlayers(state, _docs(q)), onError: _failed),
      _club
          .collection('teams')
          .snapshots()
          .listen((q) => mirror.onTeams(state, _docs(q)), onError: _failed),
      _club
          .collection('matches')
          .snapshots(includeMetadataChanges: true)
          .listen((q) {
            onStatus?.call(
              online: !q.metadata.isFromCache,
              pending: q.metadata.hasPendingWrites,
            );
            // Metadata-only updates (synced / went offline) change no data.
            if (_seenMatches && q.docChanges.isEmpty) return;
            _seenMatches = true;
            mirror.onMatches(state, _docs(q));
            if (!_heldChecked) {
              _heldChecked = true;
              _restoreHeld();
            }
          }, onError: _failed),
    ]);
  }

  /// Writes anything held back now (e.g. the app is going to the
  /// background, or someone opened the match).
  void flush() {
    _flush?.cancel();
    _flush = null;
    push(state, force: true);
  }

  /// A moment the club should see straight away even when scoring alone.
  bool _important(CricketMatch m) {
    if (!mirror.isWrittenLive(m.id)) return true; // first write
    if (m.isComplete) return true;
    final inn = m.currentInnings;
    if (inn == null || inn.balls.isEmpty || inn.isComplete) return true;
    if (inn.needsBowler) return true; // end of an over
    final last = inn.balls.last;
    return last.endsPartnership; // wicket or retirement
  }

  static int _progress(CricketMatch m) =>
      m.innings.fold(m.innings.length, (n, i) => n + i.balls.length);

  /// After a crash: if this phone held back balls of its own live match
  /// that the club never got, put them back and send them.
  Future<void> _restoreHeld() async {
    final raw = await _held;
    if (raw == null || _stopped) return;
    try {
      final held = CricketMatch.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
      final cur = state.currentMatch;
      if (cur != null &&
          cur.id == held.id &&
          mirror.scorerOf(held.id) == mirror.uid &&
          !mirror.isDone(held.id) &&
          _progress(held) > _progress(cur)) {
        state.applyCloud(setCurrent: true, current: held);
        flush();
      }
    } catch (e) {
      debugPrint('ClubSync: could not restore held balls: $e');
    }
    _storeHeld(null);
  }

  void _storeHeld(CricketMatch? m) {
    if (m == null && !_heldStored) return;
    _heldStored = m != null;
    final json = m == null ? null : jsonEncode(m.toJson());
    SharedPreferences.getInstance()
        .then(
          (p) =>
              json == null ? p.remove(_heldKey) : p.setString(_heldKey, json),
        )
        .catchError((Object e) {
          debugPrint('ClubSync: could not keep held balls: $e');
          return false;
        });
  }

  Future<void> stop() async {
    _stopped = true;
    _flush?.cancel();
    _flush = null;
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
  }

  @override
  void push(AppState s, {bool force = false}) {
    final cur = s.currentMatch;
    // Every ball goes out at once when someone else is watching or
    // scoring; alone, routine balls are grouped (at most [flushAfter]
    // late) to save writes. Important moments always go out at once.
    final live =
        force ||
        cur == null ||
        _important(cur) ||
        (realtime?.call(cur.id) ?? true);
    final writes = mirror.diff(s, includeLive: live);
    if (live) {
      _flush?.cancel();
      _flush = null;
      _storeHeld(null);
    } else {
      _flush ??= Timer(flushAfter, flush);
      _storeHeld(cur);
    }
    if (writes.isEmpty) return;
    // A batch holds at most 500 writes and about 10 MB; a first upload of a
    // phone's history can be bigger, so split by count and by size.
    var batch = db.batch();
    var count = 0;
    var bytes = 0;
    var matchIds = <String>{};
    void commitBatch() {
      if (count == 0) return;
      final ids = matchIds;
      // Not awaited: offline, this completes only once back online, while
      // the local cache already has the change.
      batch.commit().catchError((Object e) {
        mirror.rollback(ids);
        _failed(e);
      });
      batch = db.batch();
      count = 0;
      bytes = 0;
      matchIds = {};
    }

    for (final w in writes) {
      final size = w.data == null ? 100 : jsonEncode(w.data).length;
      if (count >= 400 || bytes + size > 4000000) commitBatch();
      final ref = _club.collection(w.collection).doc(w.id);
      if (w.data == null) {
        batch.delete(ref);
      } else {
        batch.set(ref, w.data!);
      }
      if (w.collection == 'matches') matchIds.add(w.id);
      count++;
      bytes += size;
    }
    commitBatch();
  }

  void _failed(Object e) {
    final msg = e is FirebaseException && e.code == 'permission-denied'
        ? 'You don\'t have permission to change that in this club'
        : 'Could not sync with the club: $e';
    debugPrint('ClubSync: $e');
    onError?.call(msg);
  }
}
