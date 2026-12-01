/// Who has a club match open right now: the scorer (editing) and the
/// people watching. Each phone keeps one presence document
/// (`clubs/{club}/presence/{uid}`) fresh with a heartbeat while it has a
/// match open; documents that stop being refreshed drop off.
class PresenceEntry {
  final String uid;
  final String name;
  final String matchId;
  final bool scoring;
  final DateTime at;
  const PresenceEntry({
    required this.uid,
    required this.name,
    required this.matchId,
    required this.scoring,
    required this.at,
  });
}

class MatchPresence {
  final List<PresenceEntry> scorers;
  final List<PresenceEntry> viewers;
  const MatchPresence(this.scorers, this.viewers);

  static const empty = MatchPresence([], []);

  int get viewerCount => viewers.length;

  /// Anyone at all besides [uid] has the match open.
  bool othersThan(String uid) =>
      scorers.any((p) => p.uid != uid) || viewers.any((p) => p.uid != uid);
}

/// How long a presence lasts without a heartbeat (heartbeats every 30 s).
const presenceFresh = Duration(seconds: 90);

/// Groups fresh presence entries by match. [docs] are presence documents as
/// plain data, with `at` already converted to a [DateTime] (or null while a
/// server timestamp is pending, which counts as now).
Map<String, MatchPresence> presenceByMatch(
  List<({String id, Map<String, dynamic> data})> docs,
  DateTime now,
) {
  final scorers = <String, List<PresenceEntry>>{};
  final viewers = <String, List<PresenceEntry>>{};
  for (final d in docs) {
    final match = d.data['matchId'];
    if (match is! String) continue;
    // Null while the server timestamp is pending, which counts as now;
    // anything else that isn't a time is not trusted.
    final rawAt = d.data['at'];
    if (rawAt != null && rawAt is! DateTime) continue;
    final at = rawAt is DateTime ? rawAt : now;
    if (now.difference(at) > presenceFresh) continue;
    // Phone clocks drift a little; far in the future is not believable.
    if (at.difference(now) > const Duration(minutes: 5)) continue;
    final rawName = d.data['name'];
    final e = PresenceEntry(
      uid: d.id,
      name: rawName is String && rawName.trim().isNotEmpty
          ? rawName
          : 'Someone',
      matchId: match,
      scoring: d.data['role'] == 'scoring',
      at: at,
    );
    (e.scoring ? scorers : viewers).putIfAbsent(match, () => []).add(e);
  }
  return {
    for (final id in {...scorers.keys, ...viewers.keys})
      id: MatchPresence(
        scorers[id] ?? const [],
        [...?viewers[id]]..sort((a, b) => a.name.compareTo(b.name)),
      ),
  };
}
