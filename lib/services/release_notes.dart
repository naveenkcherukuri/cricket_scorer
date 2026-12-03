import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One released version's notes, from assets/release_notes.json.
class ReleaseNote {
  final String version;
  final DateTime date;
  final List<String> items;
  const ReleaseNote(this.version, this.date, this.items);

  factory ReleaseNote.fromJson(Map<String, dynamic> j) => ReleaseNote(
    j['version'] as String,
    DateTime.parse(j['date'] as String),
    [for (final i in j['items'] as List) i as String],
  );
}

/// Orders "1.10.0" after "1.9.2". Missing parts count as 0; anything after
/// a "+" or "-" (build numbers, tags) is ignored.
int compareVersions(String a, String b) {
  List<int> parts(String v) => [
    for (final p in v.split(RegExp(r'[+-]')).first.split('.'))
      int.tryParse(p) ?? 0,
  ];
  final x = parts(a), y = parts(b);
  for (var i = 0; i < x.length || i < y.length; i++) {
    final c = (i < x.length ? x[i] : 0).compareTo(i < y.length ? y[i] : 0);
    if (c != 0) return c;
  }
  return 0;
}

/// Parses the notes file, newest version first.
List<ReleaseNote> parseReleaseNotes(String json) => [
  for (final e in jsonDecode(json) as List)
    ReleaseNote.fromJson(e as Map<String, dynamic>),
]..sort((a, b) => compareVersions(b.version, a.version));

/// Notes newer than [lastSeen] up to and including [current], newest first.
List<ReleaseNote> notesBetween(
  List<ReleaseNote> all,
  String lastSeen,
  String current,
) => [
  for (final n in all)
    if (compareVersions(n.version, lastSeen) > 0 &&
        compareVersions(n.version, current) <= 0)
      n,
];

/// Release notes, and which ones this phone hasn't been shown yet.
class ReleaseNotes {
  static const _kLastSeen = 'ui.whatsNewSeen';

  /// The last version before "What's new" existed: phones updating from
  /// it (or anything older) have no record and are treated as coming from
  /// here.
  static const firstTracked = '1.2.2';

  static List<ReleaseNote>? _cache;

  /// All notes, newest first. Empty if the file can't be read.
  static Future<List<ReleaseNote>> all() async {
    if (_cache != null) return _cache!;
    try {
      return _cache = parseReleaseNotes(
        await rootBundle.loadString('assets/release_notes.json'),
      );
    } catch (_) {
      return const [];
    }
  }

  /// Notes to show once after an update, or empty. [hasData] says whether
  /// this phone was already in use: a fresh install has nothing to catch
  /// up on, so it's simply marked as seen. Never throws.
  static Future<List<ReleaseNote>> unseen({required bool hasData}) async {
    try {
      final current = (await PackageInfo.fromPlatform()).version;
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(_kLastSeen);
      final last = stored ?? (hasData ? firstTracked : current);
      if (compareVersions(current, last) <= 0) {
        // Fresh install, or nothing new: just remember this version.
        if (stored != current) await prefs.setString(_kLastSeen, current);
        return const [];
      }
      final notes = notesBetween(await all(), last, current);
      // Recorded now, so it shows once even if the app is closed with the
      // sheet open.
      await prefs.setString(_kLastSeen, current);
      return notes;
    } catch (_) {
      // No version info (e.g. in tests): nothing to show.
      return const [];
    }
  }
}
