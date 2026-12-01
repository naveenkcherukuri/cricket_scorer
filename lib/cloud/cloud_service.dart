import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/widgets.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/match.dart';
import '../models/player.dart';
import '../models/team.dart';
import '../services/app_state.dart';
import 'app_check_admin.dart';
import 'club_sync.dart';
import 'presence.dart';

enum ClubRole { owner, scorer, viewer }

extension ClubRoleLabel on ClubRole {
  String get label => switch (this) {
    ClubRole.owner => 'Owner',
    ClubRole.scorer => 'Scorer',
    ClubRole.viewer => 'Viewer',
  };

  bool get canScore => this != ClubRole.viewer;
}

/// A text field from a club document, or '' if it is missing or not text.
String _str(Object? v) => v is String ? v : '';

ClubRole _role(Object? v) =>
    ClubRole.values.where((r) => r.name == v).firstOrNull ?? ClubRole.viewer;

class ClubSummary {
  final String id;
  final String name;
  const ClubSummary(this.id, this.name);
}

/// Someone asking to score a match (the scorer can hand it over).
class ScoreRequest {
  final String uid;
  final String matchId;
  final String name;

  /// Server time it was made (null while that is pending).
  final DateTime? at;
  const ScoreRequest(this.uid, this.matchId, this.name, this.at);
  String get label => name.isNotEmpty ? name.split(' ').first : 'Someone';
}

/// Someone who entered a club's code and is waiting for the owner.
class JoinRequest {
  final String uid;
  final String name;
  final String email;
  const JoinRequest(this.uid, this.name, this.email);
  String get label => name.isNotEmpty ? name : email;
}

class ClubMember {
  final String uid;
  final String name;
  final String email;
  final ClubRole role;
  const ClubMember(this.uid, this.name, this.email, this.role);
}

/// Google sign-in and clubs. While a club is open, [AppState] shows the
/// club's players, teams and matches (through [ClubSync]); otherwise it
/// shows this phone's own data, exactly as before sign-in existed.
class CloudService extends ChangeNotifier with WidgetsBindingObserver {
  CloudService(this.state, {FirebaseAuth? auth, FirebaseFirestore? db})
    : enabled = true,
      _auth = auth ?? FirebaseAuth.instance,
      _db = db ?? FirebaseFirestore.instance;

  /// For builds or tests without Firebase: sign-in is simply unavailable.
  CloudService.disabled(this.state) : enabled = false, _auth = null, _db = null;

  final AppState state;
  final bool enabled;
  final FirebaseAuth? _auth;
  final FirebaseFirestore? _db;

  static const _kActiveClub = 'cloud.activeClub';

  User? user;
  List<ClubSummary> clubs = [];

  /// The open club, or null for this phone's own data.
  ClubSummary? activeClub;
  String? inviteCode;
  String? ownerUid;
  List<ClubMember> members = [];
  ClubRole? myRole;

  bool busy = false;
  String? error;

  /// A one-off message for the screens (e.g. "You've joined RCB"), until
  /// [clearInfo].
  String? info;

  // ------------------------------------------------------------- access

  /// The app's administrator: decides who may create clubs. (The same
  /// address is checked by the security rules.)
  static const adminEmail = 'chnk.naveen@gmail.com';

  bool get isAppAdmin => (user?.email ?? '').toLowerCase() == adminEmail;

  /// This account may create clubs (the admin, or approved by them).
  bool canCreateClubs = false;

  /// For the admin: accounts allowed to create clubs.
  List<String> approvedEmails = [];
  StreamSubscription<Object?>? _approvedSub;

  /// For the admin: phones approved in App Check (null until loaded, since
  /// loading asks Google for permission the first time).
  List<ApprovedPhone>? approvedPhones;
  AppCheckAdmin? _appCheck;

  /// Clubs this account asked to join, still waiting for the owner.
  List<ClubSummary> pendingClubs = [];
  final _pendingSubs = <String, List<StreamSubscription<Object?>>>{};

  /// For the open club's owner: people waiting to be let in.
  List<JoinRequest> joinRequests = [];
  StreamSubscription<Object?>? _requestsSub;

  /// Connected to Firestore (data confirmed by the server, not the cache).
  bool online = true;

  /// This phone has club changes the server hasn't confirmed yet.
  bool pendingWrites = false;

  /// More than one member can score: then two phones could score the same
  /// match, so scoring needs a live connection to stay in step.
  bool get sharedScoring => members.where((m) => m.role.canScore).length > 1;

  /// One line for the UI, or null when no club is open.
  String? get syncLabel {
    if (activeClub == null) return null;
    if (!online) {
      return sharedScoring
          ? 'Offline · scoring pauses until you reconnect'
          : 'Offline · saved on this phone, syncs when back online';
    }
    return pendingWrites ? 'Syncing…' : 'All changes synced';
  }

  void _setStatus({required bool online, required bool pending}) {
    if (this.online == online && pendingWrites == pending) return;
    this.online = online;
    pendingWrites = pending;
    _updateBlocking();
    notifyListeners();
  }

  /// Offline + several scorers: pause scoring so two phones can't score
  /// the same match out of step. On your own, offline scoring is fine and
  /// syncs later.
  void _updateBlocking() {
    final reason = activeClub != null && !online && sharedScoring
        ? 'No internet. Your club has more than one scorer, so scoring '
              'pauses until you reconnect, to keep everyone in step.'
        : null;
    if (state.scoringBlockedReason != reason) {
      state.scoringBlockedReason = reason;
      state.applyCloud(); // refresh screens
    }
  }

  ClubSync? _sync;
  StreamSubscription<Object?>? _authSub, _userSub, _clubSub, _membersSub;
  bool _googleReady = false;

  // ------------------------------------------------------------ presence

  /// Who has each of the open club's matches open right now.
  Map<String, MatchPresence> _presence = {};
  List<({String id, Map<String, dynamic> data})> _presenceDocs = [];
  StreamSubscription<Object?>? _presenceSub;
  Timer? _heartbeat;

  /// Re-checks freshness so someone whose phone died drops off the count.
  Timer? _presenceTick;

  /// Screens that have a match open: (matchId, scoring?). The strongest
  /// claim wins, so scoring + a scorecard opened on top still counts as
  /// scoring.
  final _claims = <Object, ({String matchId, bool scoring})>{};
  ({String matchId, bool scoring})? _published;

  /// Name of [matchId]'s scorer, from the club's member list.
  String? scorerName(String matchId) {
    final uid = _sync?.mirror.scorerOf(matchId);
    if (uid == null) return null;
    final m = members.where((m) => m.uid == uid).firstOrNull;
    if (m == null) return null;
    return m.name.isNotEmpty ? m.name : m.email;
  }

  bool isMyMatch(String matchId) =>
      user != null && _sync?.mirror.scorerOf(matchId) == user!.uid;

  MatchPresence presenceFor(String matchId) =>
      _presence[matchId] ?? MatchPresence.empty;

  /// Anyone other than this user has [matchId] open (so balls should be
  /// written at once).
  bool othersOn(String matchId) {
    final u = user;
    return u == null || presenceFor(matchId).othersThan(u.uid);
  }

  /// Marks [matchId] as open on this phone, scoring or watching, until
  /// [releasePresence] is called with the returned token.
  Object claimPresence(String matchId, {required bool scoring}) {
    final token = Object();
    _claims[token] = (matchId: matchId, scoring: scoring);
    _publishPresence();
    return token;
  }

  void updatePresence(Object token, String matchId, {required bool scoring}) {
    if (!_claims.containsKey(token)) return;
    _claims[token] = (matchId: matchId, scoring: scoring);
    _publishPresence();
  }

  void releasePresence(Object token) {
    if (_claims.remove(token) != null) _publishPresence();
  }

  void _publishPresence({bool heartbeat = false}) {
    final u = user;
    final club = activeClub;
    if (!enabled || u == null || club == null) return;
    ({String matchId, bool scoring})? want;
    for (final c in _claims.values) {
      if (want == null || (c.scoring && !want.scoring)) want = c;
    }
    if (!heartbeat && want == _published) return;
    _published = want;
    final ref = _clubRef(club.id).collection('presence').doc(u.uid);
    if (want == null) {
      _heartbeat?.cancel();
      _heartbeat = null;
      _send(ref.delete());
      return;
    }
    _send(
      ref.set({
        'matchId': want.matchId,
        'role': want.scoring ? 'scoring' : 'viewing',
        'name': _clip(u.displayName ?? u.email ?? '', 60),
        'at': FieldValue.serverTimestamp(),
      }),
    );
    _heartbeat ??= Timer.periodic(
      const Duration(seconds: 30),
      (_) => _publishPresence(heartbeat: true),
    );
  }

  void _onPresence(QuerySnapshot<Map<String, dynamic>> q) {
    _presenceDocs = [
      for (final d in q.docs)
        (
          id: d.id,
          data: {
            ...d.data(),
            if (d.data()['at'] is Timestamp)
              'at': (d.data()['at'] as Timestamp).toDate(),
          },
        ),
    ];
    _recomputePresence();
  }

  /// Names as the members list has them (a presence document's own name
  /// could say anything).
  List<({String id, Map<String, dynamic> data})> _withMemberNames(
    List<({String id, Map<String, dynamic> data})> docs,
  ) {
    final names = {for (final m in members) m.uid: m.name};
    return [
      for (final d in docs)
        (
          id: d.id,
          data: {
            ...d.data,
            if (names[d.id]?.isNotEmpty == true) 'name': names[d.id],
          },
        ),
    ];
  }

  static String _clip(String s, int max) =>
      s.length <= max ? s : s.substring(0, max);

  void _recomputePresence() {
    final before = _presence;
    _presence = presenceByMatch(
      _withMemberNames(_presenceDocs),
      DateTime.now(),
    );
    // Someone just opened the match being scored here: send held-back balls.
    final cur = state.currentMatch;
    if (cur != null &&
        !(before[cur.id]?.othersThan(user?.uid ?? '') ?? false) &&
        othersOn(cur.id)) {
      _sync?.flush();
    }
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Never leave balls unsent when the app goes to the background.
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _sync?.flush();
    }
  }

  bool get signedIn => user != null;
  bool get isOwner => user != null && ownerUid == user!.uid;

  FirebaseFirestore get db => _db!;
  DocumentReference<Map<String, dynamic>> _clubRef(String id) =>
      db.collection('clubs').doc(id);

  Future<void> init() async {
    if (!enabled) return;
    WidgetsBinding.instance.addObserver(this);
    _authSub = _auth!.authStateChanges().listen(_onUser);
    // Open the last club straight away (from Firestore's offline cache) so
    // the phone's own data never flashes up first.
    final u = _auth.currentUser;
    if (u != null) {
      user = u;
      final prefs = await SharedPreferences.getInstance();
      final id = prefs.getString(_kActiveClub);
      if (id != null) await _openClub(id, name: '');
    }
  }

  void _onUser(User? u) {
    if (u?.uid == user?.uid && _userSub != null) return;
    user = u;
    _userSub?.cancel();
    _userSub = null;
    clubs = [];
    _stopAccess();
    if (u == null) {
      unawaited(_closeClub());
    } else {
      _watchAccess(u);
      _userSub = db.collection('users').doc(u.uid).snapshots().listen((d) {
        final raw = d.data()?['clubs'];
        clubs = [
          if (raw is Map)
            for (final e in raw.entries) ClubSummary('${e.key}', '${e.value}'),
        ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        final pending = d.data()?['pending'];
        pendingClubs = [
          if (pending is Map)
            for (final e in pending.entries)
              if (!clubs.any((c) => c.id == '${e.key}'))
                ClubSummary('${e.key}', '${e.value}'),
        ];
        _watchPending(u);
        // Fill in the name of a club opened from the cache at start-up.
        final a = activeClub;
        if (a != null && a.name.isEmpty) {
          activeClub = clubs.where((c) => c.id == a.id).firstOrNull ?? a;
        }
        notifyListeners();
      }, onError: (Object e) => _fail('Could not load your clubs: $e'));
    }
    notifyListeners();
  }

  // -------------------------------------------- access, join requests

  void _watchAccess(User u) {
    if (isAppAdmin) {
      canCreateClubs = true;
      _approvedSub = db.collection('approved').snapshots().listen((q) {
        approvedEmails = [for (final d in q.docs) d.id]..sort();
        notifyListeners();
      }, onError: (Object _) {});
      return;
    }
    final email = (u.email ?? '').toLowerCase();
    canCreateClubs = false;
    if (email.isEmpty) return;
    _approvedSub = db.collection('approved').doc(email).snapshots().listen((d) {
      canCreateClubs = d.exists;
      notifyListeners();
    }, onError: (Object _) {});
  }

  void _stopAccess() {
    _approvedSub?.cancel();
    _approvedSub = null;
    approvedEmails = [];
    canCreateClubs = false;
    for (final subs in _pendingSubs.values) {
      for (final s in subs) {
        s.cancel();
      }
    }
    _pendingSubs.clear();
    pendingClubs = [];
  }

  static final _emailPattern = RegExp(r'^[^@\s/]+@[^@\s/]+\.[^@\s/]+$');

  /// Admin: lets [email] create clubs.
  Future<void> approveEmail(String email) => _run(() async {
    final e = email.trim().toLowerCase();
    if (!_emailPattern.hasMatch(e) || e.length > 320) {
      throw const _UserError('That doesn\'t look like an email address');
    }
    await db
        .collection('approved')
        .doc(e)
        .set({'addedAt': FieldValue.serverTimestamp()})
        .timeout(
          const Duration(seconds: 20),
          onTimeout: () => throw const _UserError('No connection. Try again.'),
        );
  });

  /// Admin: [email] may no longer create clubs (their clubs stay).
  Future<void> revokeEmail(String email) => _run(() async {
    await db.collection('approved').doc(email).delete();
  });

  /// Follows each pending request until the owner approves (then the club
  /// is added and opened) or declines it.
  void _watchPending(User u) {
    final ids = {for (final c in pendingClubs) c.id};
    for (final id in _pendingSubs.keys.toList()) {
      if (!ids.contains(id)) {
        for (final s in _pendingSubs.remove(id)!) {
          s.cancel();
        }
      }
    }
    for (final c in pendingClubs) {
      if (_pendingSubs.containsKey(c.id)) continue;
      final member = _clubRef(c.id).collection('members').doc(u.uid);
      final request = _clubRef(c.id).collection('requests').doc(u.uid);
      final userDoc = db.collection('users').doc(u.uid);
      var done = false;
      Future<void> approved() async {
        if (done) return;
        done = true;
        _send(
          userDoc.update({
            'clubs.${c.id}': c.name,
            'pending.${c.id}': FieldValue.delete(),
          }),
        );
        info = 'You\'re in! ${c.name} approved your request.';
        notifyListeners();
        if (activeClub == null) await openClub(c.id);
      }

      Future<void> requestGone() async {
        if (done) return;
        // Approval adds the member and removes the request together; check
        // with the server before calling it a "no".
        final bool m;
        try {
          m = (await member.get(const GetOptions(source: Source.server)))
              .exists;
        } catch (_) {
          return; // offline: decide later
        }
        if (done) return;
        if (m) return approved();
        done = true;
        _send(userDoc.update({'pending.${c.id}': FieldValue.delete()}));
        info = 'Your request to join ${c.name} was declined.';
        notifyListeners();
      }

      _pendingSubs[c.id] = [
        member.snapshots().listen((d) {
          if (d.exists) approved();
        }, onError: (Object _) {}),
        request.snapshots().listen((d) {
          if (!d.exists && !d.metadata.isFromCache) requestGone();
        }, onError: (Object _) {}),
      ];
    }
  }

  /// Takes back a request that hasn't been answered yet.
  Future<void> cancelRequest(String clubId) => _run(() async {
    final u = user!;
    _send(_clubRef(clubId).collection('requests').doc(u.uid).delete());
    _send(
      db.collection('users').doc(u.uid).update({
        'pending.$clubId': FieldValue.delete(),
      }),
    );
  });

  /// Owner: let [r] in, as a viewer.
  Future<void> approveRequest(JoinRequest r) => _run(() async {
    final id = activeClub!.id;
    final b = db.batch()
      ..set(_clubRef(id).collection('members').doc(r.uid), {
        'role': ClubRole.viewer.name,
        'name': _clip(r.name, 100),
        'email': _clip(r.email, 320),
      })
      ..delete(_clubRef(id).collection('requests').doc(r.uid));
    await b.commit().timeout(
      const Duration(seconds: 20),
      onTimeout: () => throw const _UserError('No connection. Try again.'),
    );
  });

  /// Owner: turn [r] away.
  Future<void> declineRequest(JoinRequest r) => _run(() async {
    _send(_clubRef(activeClub!.id).collection('requests').doc(r.uid).delete());
  });

  void _watchRequests(String clubId, bool Function() stale) {
    if (isOwner && _requestsSub == null) {
      _requestsSub = _clubRef(clubId)
          .collection('requests')
          .snapshots()
          .listen((q) {
            if (stale()) return;
            joinRequests = [
              for (final d in q.docs)
                JoinRequest(
                  d.id,
                  _str(d.data()['name']),
                  _str(d.data()['email']),
                ),
            ];
            notifyListeners();
          }, onError: (Object _) {});
    } else if (!isOwner && _requestsSub != null) {
      _requestsSub!.cancel();
      _requestsSub = null;
      joinRequests = [];
    }
  }

  // ------------------------------------------------ approved phones (admin)

  AppCheckAdmin get _phones {
    final o = Firebase.app().options;
    return _appCheck ??= AppCheckAdmin(
      appId: o.appId,
      projectNumber: o.messagingSenderId,
      projectId: o.projectId,
      accessToken: _adminAccessToken,
    );
  }

  String? _lastAccessToken;

  /// An access token for managing App Check, from the admin's own Google
  /// account (asks for permission the first time).
  Future<String> _adminAccessToken({bool retry = false}) async {
    final g = GoogleSignIn.instance;
    if (!_googleReady) {
      await g.initialize();
      _googleReady = true;
    }
    if (retry && _lastAccessToken != null) {
      await g.authorizationClient.clearAuthorizationToken(
        accessToken: _lastAccessToken!,
      );
    }
    var account = await g.attemptLightweightAuthentication();
    if (account == null || account.email.toLowerCase() != adminEmail) {
      account = await g.authenticate();
    }
    if (account.email.toLowerCase() != adminEmail) {
      throw const _UserError(
        'Choose the admin\'s Google account ($adminEmail)',
      );
    }
    final authz = await account.authorizationClient.authorizeScopes(const [
      AppCheckAdmin.scope,
    ]);
    return _lastAccessToken = authz.accessToken;
  }

  Future<void> _phoneCall(
    Future<void> Function(AppCheckAdmin a) f,
  ) => _run(() async {
    if (!isAppAdmin) throw const _UserError('Only the app admin can do that');
    try {
      await f(_phones);
    } on AppCheckAdminError catch (e) {
      throw _UserError(e.message);
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        throw const _UserError('Permission wasn\'t given, so nothing changed');
      }
      rethrow;
    }
  });

  /// Admin: loads the approved phones.
  Future<void> loadApprovedPhones() =>
      _phoneCall((a) async => approvedPhones = await a.list());

  /// Admin: lets the phone with [code] use the club data.
  Future<void> approvePhone(String label, String code) => _phoneCall((a) async {
    await a.add(label, code);
    approvedPhones = await a.list();
    info = '${label.trim().isEmpty ? 'Phone' : label.trim()} approved';
  });

  /// Admin: that phone can no longer use the club data.
  Future<void> removePhone(ApprovedPhone p) => _phoneCall((a) async {
    await a.remove(p);
    approvedPhones = await a.list();
  });

  void clearInfo() {
    info = null;
    notifyListeners();
  }

  // ------------------------------------------------------------- sign-in

  Future<void> signIn() => _run(() async {
    final g = GoogleSignIn.instance;
    if (!_googleReady) {
      await g.initialize();
      _googleReady = true;
    }
    final account = await g.authenticate();
    final idToken = account.authentication.idToken;
    if (idToken == null) throw StateError('Google did not return a sign-in');
    await _auth!.signInWithCredential(
      GoogleAuthProvider.credential(idToken: idToken),
    );
  });

  Future<void> signOut() => _run(() async {
    await _closeClub();
    await _auth!.signOut();
    try {
      await GoogleSignIn.instance.signOut();
    } catch (_) {}
  });

  // --------------------------------------------------------------- clubs

  static const _codeChars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  /// Eight characters without look-alikes (no O/0, I/1): about a
  /// trillion possibilities, too many to guess. Older clubs' six-character
  /// codes keep working.
  static const codeLength = 8;
  static String _newCode() {
    final r = Random.secure();
    return List.generate(
      codeLength,
      (_) => _codeChars[r.nextInt(_codeChars.length)],
    ).join();
  }

  Future<String> _freeCode() async {
    for (var i = 0; i < 5; i++) {
      final code = _newCode();
      // From the server, never the cache: offline this fails straight away
      // instead of creating a club that would only appear later.
      final taken = await db
          .collection('invites')
          .doc(code)
          .get(const GetOptions(source: Source.server));
      if (!taken.exists) return code;
    }
    throw StateError('Could not make an invite code, try again');
  }

  /// Creates a club with you as owner. With [bringLocal], this phone's
  /// players, teams and matches become the club's starting data.
  Future<void> createClub(String name, {bool bringLocal = false}) =>
      _run(() async {
        final u = user!;
        if (!canCreateClubs) {
          throw _UserError(
            'Your account (${u.email}) isn\'t approved to create clubs yet. '
            'Ask the app admin to approve it.',
          );
        }
        final n = name.trim();
        final code = await _freeCode();
        final club = db.collection('clubs').doc();
        final b = db.batch()
          ..set(club, {
            'name': n,
            'ownerUid': u.uid,
            'inviteCode': code,
            'createdAt': DateTime.now().toUtc().toIso8601String(),
          })
          ..set(club.collection('members').doc(u.uid), {
            'role': 'owner',
            'name': _clip(u.displayName ?? '', 100),
            'email': _clip(u.email ?? '', 320),
          })
          ..set(db.collection('invites').doc(code), {
            'clubId': club.id,
            'clubName': n,
          })
          ..set(db.collection('users').doc(u.uid), {
            'clubs': {club.id: n},
          }, SetOptions(merge: true));
        await b.commit().timeout(
          const Duration(seconds: 20),
          onTimeout: () => throw const _UserError(
            'The connection dropped while creating the club. Check your '
            'clubs list in a moment before trying again.',
          ),
        );

        // Take a copy before switching: AppState is about to show the club.
        final copy = bringLocal && !state.inCloud ? _Snapshot.of(state) : null;
        await _openClub(club.id, name: n, seed: copy);
      });

  Future<void> joinClub(String code) => _run(() async {
    final u = user!;
    final c = code.trim().toUpperCase();
    // Firestore document ids can't contain '/'; codes are letters/digits.
    if (!RegExp(r'^[A-Z0-9]{6,8}$').hasMatch(c)) {
      throw const _UserError('No club has that code. Check it and try again.');
    }
    final invite = await db
        .collection('invites')
        .doc(c)
        .get(const GetOptions(source: Source.server));
    final clubId = invite.data()?['clubId'];
    if (clubId is! String) {
      throw const _UserError('No club has that code. Check it and try again.');
    }
    final name = invite.data()?['clubName'] as String? ?? 'Club';
    final me = _clubRef(clubId).collection('members').doc(u.uid);
    final already = await me.get().then((d) => d.exists, onError: (_) => false);
    if (!already) {
      // Ask the owner; the app joins by itself once they approve.
      await _clubRef(clubId)
          .collection('requests')
          .doc(u.uid)
          .set({
            'name': _clip(u.displayName ?? '', 100),
            'email': _clip(u.email ?? '', 320),
            'inviteCode': c,
            'at': FieldValue.serverTimestamp(),
          })
          .timeout(
            const Duration(seconds: 20),
            onTimeout: () => throw const _UserError(
              'The connection dropped while asking to join. Try again.',
            ),
          );
      _send(
        db.collection('users').doc(u.uid).set({
          'pending': {clubId: name},
        }, SetOptions(merge: true)),
      );
      info =
          'Request sent to $name. You\'ll join automatically once the owner '
          'approves.';
      return;
    }
    _send(
      db.collection('users').doc(u.uid).set({
        'clubs': {clubId: name},
      }, SetOptions(merge: true)),
    );
    await _openClub(clubId, name: name);
  });

  /// Opens a club, or this phone's own data when [clubId] is null.
  Future<void> openClub(String? clubId) => _run(() async {
    if (clubId == null) {
      await _closeClub();
    } else {
      final c = clubs.where((c) => c.id == clubId).firstOrNull;
      await _openClub(clubId, name: c?.name ?? '');
    }
  });

  /// Opening and closing clubs run one at a time, so two quick switches
  /// can't leave the first club's listeners feeding the app.
  Future<void> _transitions = Future.value();
  Future<void> _serial(Future<void> Function() f) {
    final next = _transitions.then((_) => f());
    _transitions = next.catchError((Object _) {});
    return next;
  }

  Future<void> _openClub(
    String clubId, {
    required String name,
    _Snapshot? seed,
  }) => _serial(() => _openClubNow(clubId, name: name, seed: seed));

  Future<void> _closeClub() => _serial(_closeClubNow);

  Future<void> _openClubNow(
    String clubId, {
    required String name,
    _Snapshot? seed,
  }) async {
    await _stopSync();
    final u = user;
    if (u == null) return;
    final gen = ++_gen;
    bool stale() => gen != _gen;
    void gone(Object e) {
      if (!stale()) _clubGone(clubId, e);
    }

    activeClub = ClubSummary(clubId, name);
    members = [];
    myRole = null;
    final sync = ClubSync(
      db: db,
      clubId: clubId,
      uid: u.uid,
      state: state,
      onError: (msg) {
        if (!stale()) _fail(msg);
      },
      onStatus: ({required online, required pending}) {
        if (!stale()) _setStatus(online: online, pending: pending);
      },
      realtime: othersOn,
      isOwner: () => isOwner,
      onScorerChanged: (id, from, to) {
        if (!stale()) _onScorerChanged(id, from, to);
      },
    );
    online = true;
    pendingWrites = false;
    _sync = sync;
    await state.attachCloud(sync, readOnly: true); // until the role is known
    if (seed != null) {
      // Upload this phone's data as the club's starting point.
      state.applyCloud(
        players: seed.players,
        teams: seed.teams,
        history: seed.history,
        setCurrent: true,
        current: seed.current,
      );
      sync.push(state);
    }
    sync.start();

    _clubSub = _clubRef(clubId).snapshots().listen((d) {
      if (stale()) return;
      final data = d.data();
      if (data == null) return;
      inviteCode = data['inviteCode'] as String?;
      ownerUid = data['ownerUid'] as String?;
      if (ownerUid == u.uid && myRole == null) {
        // The owner can score even before the members list has loaded
        // (e.g. opening the club offline for the first time).
        myRole = ClubRole.owner;
        state.readOnly = false;
        state.applyCloud();
      }
      activeClub = ClubSummary(clubId, data['name'] as String? ?? name);
      _watchRequests(clubId, stale);
      notifyListeners();
    }, onError: gone);
    _presence = {};
    _presenceDocs = [];
    _published = null;
    _presenceSub = _clubRef(clubId)
        .collection('presence')
        .snapshots()
        .listen((q) {
          if (!stale()) _onPresence(q);
        }, onError: (_) {});
    // Re-publish any open match for this club, and expire stale presence.
    _publishPresence();
    _watchScoreRequests(clubId, stale);
    _presenceTick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!stale()) _recomputePresence();
    });
    _membersSub = _clubRef(clubId)
        .collection('members')
        .snapshots()
        .listen((q) {
          if (stale()) return;
          members = [
            for (final d in q.docs)
              ClubMember(
                d.id,
                _str(d.data()['name']),
                _str(d.data()['email']),
                _role(d.data()['role']),
              ),
          ]..sort((a, b) => a.role.index.compareTo(b.role.index));
          _recomputePresence(); // names come from here
          final me = members.where((m) => m.uid == u.uid).firstOrNull;
          if (me == null && q.docs.isNotEmpty) {
            gone('You are no longer a member of this club');
            return;
          }
          myRole = me?.role ?? (ownerUid == u.uid ? ClubRole.owner : null);
          _updateBlocking();
          state.readOnly = !(myRole?.canScore ?? false);
          state.applyCloud(); // refresh screens for the role
          notifyListeners();
        }, onError: gone);

    try {
      final prefs = await SharedPreferences.getInstance();
      // Not if the club was closed meanwhile (e.g. we were removed).
      if (!stale()) await prefs.setString(_kActiveClub, clubId);
    } catch (_) {}
    notifyListeners();
  }

  /// Removed from the club (or it is otherwise unreadable): back to this
  /// phone's data, and drop the club from your list.
  void _clubGone(String clubId, Object e) {
    _fail(e is String ? e : 'This club is not available to you any more');
    final u = user;
    if (u != null) {
      _send(
        db.collection('users').doc(u.uid).update({
          'clubs.$clubId': FieldValue.delete(),
        }),
      );
    }
    unawaited(_closeClub());
  }

  /// Fires a write without waiting for the server: offline it is applied to
  /// the local cache now and sent when back online. Failures are reported.
  void _send(Future<void> write) {
    write.catchError((Object e) {
      _fail(
        e is FirebaseException && e.code == 'permission-denied'
            ? 'You don\'t have permission to do that'
            : 'Could not save to the club: $e',
      );
    });
  }

  /// Bumped whenever a club is opened or closed, so callbacks from a club
  /// that has since been closed are ignored.
  int _gen = 0;

  Future<void> _stopSync() async {
    _sync?.flush();
    // Leaving the club: drop our presence there.
    final u = user, club = activeClub;
    if (u != null && club != null && _published != null) {
      _send(_clubRef(club.id).collection('presence').doc(u.uid).delete());
    }
    _published = null;
    _heartbeat?.cancel();
    _heartbeat = null;
    _presenceTick?.cancel();
    _presenceTick = null;
    await _presenceSub?.cancel();
    _presenceSub = null;
    _presence = {};
    await _clubSub?.cancel();
    await _membersSub?.cancel();
    _clubSub = _membersSub = null;
    await _requestsSub?.cancel();
    _requestsSub = null;
    joinRequests = [];
    await _scoreRequestsSub?.cancel();
    _scoreRequestsSub = null;
    _scoreRequests = [];
    await _sync?.stop();
    _sync = null;
  }

  Future<void> _closeClubNow() async {
    _gen++;
    final wasOpen = activeClub != null || state.inCloud;
    await _stopSync();
    activeClub = null;
    inviteCode = null;
    ownerUid = null;
    members = [];
    myRole = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kActiveClub);
    } catch (_) {}
    if (wasOpen) await state.detachCloud();
    notifyListeners();
  }

  void setRole(String uid, ClubRole role) {
    final club = activeClub;
    if (club == null) return;
    _send(
      _clubRef(club.id)
          .collection('members')
          .doc(uid)
          .update({'role': role.name}),
    );
  }

  void removeMember(String uid) {
    final club = activeClub;
    if (club == null) return;
    _send(_clubRef(club.id).collection('members').doc(uid).delete());
  }

  /// Leaves the open club (not available to its owner).
  Future<void> leaveClub() => _run(() async {
    final u = user!;
    final id = activeClub!.id;
    // Close first: once the membership is gone the club can't be read, and
    // its listeners would only report errors.
    await _closeClub();
    _send(_clubRef(id).collection('members').doc(u.uid).delete());
    _send(
      db.collection('users').doc(u.uid).update({
        'clubs.$id': FieldValue.delete(),
      }),
    );
  });

  /// Merges this phone's own players, teams and match history into the
  /// open club: players and teams by name, matches by id, so nothing is
  /// duplicated and running it again adds nothing. Returns a summary, or
  /// null if it couldn't run. Works offline too (syncs when back online).
  Future<String?> copyLocalIntoClub() async {
    if (activeClub == null || state.readOnly) {
      _fail('Only the club owner and scorers can add data to the club');
      return null;
    }
    String? summary;
    await _run(() async {
      final local = await state.localBackup();
      summary = state.importBackup(local).summary;
    });
    return error == null ? summary : null;
  }

  /// Hands the open club to [newOwnerUid] (an existing member). You stay
  /// in the club as a scorer. Needs a connection.
  Future<void> transferOwnership(String newOwnerUid) => _run(() async {
    final u = user!;
    final id = activeClub!.id;
    if (!isOwner) throw const _UserError('Only the owner can do that');
    // Check with the server first, so this fails cleanly when offline.
    await _clubRef(id).get(const GetOptions(source: Source.server));
    final members = _clubRef(id).collection('members');
    final b = db.batch()
      ..update(_clubRef(id), {'ownerUid': newOwnerUid})
      ..update(members.doc(newOwnerUid), {'role': ClubRole.owner.name})
      ..update(members.doc(u.uid), {'role': ClubRole.scorer.name});
    await b.commit().timeout(
      const Duration(seconds: 20),
      onTimeout: () => throw const _UserError(
        'The connection dropped. Check the members list before trying again.',
      ),
    );
  });

  /// Deletes the open club and everything in it (players, teams, matches,
  /// members, invite code), for everyone. Needs a connection.
  Future<void> deleteClub() => _run(() async {
    final u = user!;
    final club = activeClub!;
    if (!isOwner) throw const _UserError('Only the owner can do that');
    final ref = _clubRef(club.id);
    const server = GetOptions(source: Source.server);
    // Everything to delete, read from the server (fails fast offline).
    final docs = <DocumentReference<Map<String, dynamic>>>[];
    for (final c in ['matches', 'players', 'teams', 'presence', 'requests']) {
      final q = await ref.collection(c).get(server);
      docs.addAll(q.docs.map((d) => d.reference));
    }
    final others = await ref.collection('members').get(server);
    docs.addAll(
      others.docs.where((d) => d.id != u.uid).map((d) => d.reference),
    );
    final code = inviteCode;
    // Stop showing the club before it disappears underneath the app.
    await _closeClub();
    // Empty it first, while still the owner (in chunks: batches hold 500).
    for (var i = 0; i < docs.length; i += 400) {
      final b = db.batch();
      for (final d in docs.skip(i).take(400)) {
        b.delete(d);
      }
      await b.commit().timeout(const Duration(seconds: 30));
    }
    // Then the invite code, our own membership and the club, together.
    final last = db.batch()
      ..delete(ref.collection('members').doc(u.uid))
      ..delete(ref);
    if (code != null) last.delete(db.collection('invites').doc(code));
    await last.commit().timeout(const Duration(seconds: 30));
    _send(
      db.collection('users').doc(u.uid).update({
        'clubs.${club.id}': FieldValue.delete(),
      }),
    );
  });

  /// Replaces the invite code, e.g. after it was shared too widely.
  Future<void> newInviteCode() => _run(() async {
    final id = activeClub!.id;
    final old = inviteCode;
    final code = await _freeCode();
    final b = db.batch()
      ..update(_clubRef(id), {'inviteCode': code})
      ..set(db.collection('invites').doc(code), {
        'clubId': id,
        'clubName': activeClub!.name,
      });
    if (old != null) b.delete(db.collection('invites').doc(old));
    _send(b.commit());
  });

  // ---------------------------------------- who scores: asking, handing over

  /// Requests older than this are ignored (the asker gave up or forgot).
  static const askFresh = Duration(minutes: 10);

  /// How long a request must wait before taking over from an away scorer
  /// (the security rules check the same).
  static const awayAfter = Duration(seconds: 60);

  List<ScoreRequest> _scoreRequests = [];
  StreamSubscription<Object?>? _scoreRequestsSub;

  void _watchScoreRequests(String clubId, bool Function() stale) {
    _scoreRequestsSub = _clubRef(clubId)
        .collection('scoreRequests')
        .snapshots()
        .listen((q) {
          if (stale()) return;
          _scoreRequests = [
            for (final d in q.docs)
              if (d.data()['matchId'] case final String matchId)
                ScoreRequest(
                  d.id,
                  matchId,
                  _str(d.data()['name']),
                  d.data()['at'] is Timestamp
                      ? (d.data()['at'] as Timestamp).toDate()
                      : null,
                ),
          ];
          notifyListeners();
        }, onError: (Object _) {});
  }

  bool _fresh(ScoreRequest r) =>
      r.at == null || DateTime.now().difference(r.at!) < askFresh;

  /// For the scorer: who is asking to score [matchId], oldest first.
  List<ScoreRequest> requestsFor(String matchId) => [
    for (final r in _scoreRequests)
      if (r.matchId == matchId && r.uid != user?.uid && _fresh(r)) r,
  ]..sort((a, b) => (a.at ?? DateTime.now()).compareTo(b.at ?? DateTime.now()));

  /// This user's request to score [matchId], if any.
  ScoreRequest? myAsk(String matchId) => _scoreRequests
      .where((r) => r.uid == user?.uid && r.matchId == matchId && _fresh(r))
      .firstOrNull;

  /// Nobody has [matchId] open as its scorer right now.
  bool scorerAway(String matchId) => presenceFor(matchId).scorers.isEmpty;

  /// Whoever started [m], or the club owner, may take scoring back.
  bool canTakeBack(CricketMatch m) {
    final u = user;
    if (u == null || isMyMatch(m.id)) return false;
    return isOwner || _sync?.mirror.createdByOf(m.id) == u.uid;
  }

  /// Asked over a minute ago and the scorer is away: may take over.
  bool canTakeOverNow(String matchId) {
    final r = myAsk(matchId);
    final at = r?.at;
    return at != null &&
        DateTime.now().difference(at) >= awayAfter &&
        scorerAway(matchId);
  }

  String _matchLabel(String matchId) {
    final s = state;
    final m = [
      ?s.currentMatch,
      ...s.liveMatches,
      ...s.history,
    ].where((m) => m.id == matchId).firstOrNull;
    return m == null
        ? 'the match'
        : '${m.teamName(m.teamAId)} vs ${m.teamName(m.teamBId)}';
  }

  String _memberName(String uid) {
    final m = members.where((m) => m.uid == uid).firstOrNull;
    if (m == null) return 'Someone';
    return m.name.isNotEmpty ? m.name.split(' ').first : m.email;
  }

  void _onScorerChanged(String matchId, String from, String to) {
    final me = user?.uid;
    if (to == me) {
      info = 'You\'re scoring ${_matchLabel(matchId)} now.';
    } else if (from == me) {
      info = '${_memberName(to)} is scoring ${_matchLabel(matchId)} now.';
    } else {
      return;
    }
    notifyListeners();
  }

  void _needOnline(String what) {
    if (!online) throw _UserError('You need a connection to $what');
  }

  DocumentReference<Map<String, dynamic>> _match(String id) =>
      _clubRef(activeClub!.id).collection('matches').doc(id);

  DocumentReference<Map<String, dynamic>> _askRef(String uid) =>
      _clubRef(activeClub!.id).collection('scoreRequests').doc(uid);

  Future<void> _commit(WriteBatch b) => b.commit().timeout(
    const Duration(seconds: 20),
    onTimeout: () => throw const _UserError('No connection. Try again.'),
  );

  /// Asks [m]'s scorer to hand scoring over to you.
  Future<void> askToScore(CricketMatch m) => _run(() async {
    final u = user!;
    if (state.currentMatch != null) {
      throw const _UserError(
        'You\'re scoring a match already. Finish it before asking to score '
        'another.',
      );
    }
    _needOnline('ask to score');
    await _askRef(u.uid)
        .set({
          'matchId': m.id,
          'name': _clip(u.displayName ?? u.email ?? '', 60),
          'at': FieldValue.serverTimestamp(),
        })
        .timeout(
          const Duration(seconds: 20),
          onTimeout: () => throw const _UserError('No connection. Try again.'),
        );
  });

  /// Takes back your request to score.
  Future<void> cancelAsk() => _run(() async {
    _send(_askRef(user!.uid).delete());
  });

  /// Scorer: hands [m] over to the person who asked. Held-back balls go
  /// first (this phone's writes reach the server in order).
  Future<void> handOver(ScoreRequest r) => _run(() async {
    _needOnline('hand over scoring');
    _sync?.flush();
    final b = db.batch()
      ..update(_match(r.matchId), {'scorerUid': r.uid})
      ..delete(_askRef(r.uid));
    await _commit(b);
  });

  /// Scorer: says no to a request.
  Future<void> declineAsk(ScoreRequest r) => _run(() async {
    _send(_askRef(r.uid).delete());
  });

  /// Whoever started [m], or the club owner: score it again, no asking.
  Future<void> takeBack(CricketMatch m) => _run(() async {
    if (state.currentMatch != null) {
      throw const _UserError(
        'You\'re scoring a match already. Finish it first.',
      );
    }
    _needOnline('take back scoring');
    final b = db.batch()..update(_match(m.id), {'scorerUid': user!.uid});
    if (myAsk(m.id) != null) b.delete(_askRef(user!.uid));
    await _commit(b);
  });

  /// After asking, when the scorer has been away for a while.
  Future<void> takeOverAway(CricketMatch m) => _run(() async {
    if (!canTakeOverNow(m.id)) {
      throw const _UserError('The scorer is still around. Wait for them.');
    }
    _needOnline('take over scoring');
    final b = db.batch()
      ..update(_match(m.id), {'scorerUid': user!.uid})
      ..delete(_askRef(user!.uid));
    await _commit(b);
  });

  // ------------------------------------------------------------- helpers

  Future<void> _run(Future<void> Function() f) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      await f();
    } on GoogleSignInException catch (e) {
      if (e.code != GoogleSignInExceptionCode.canceled) {
        _fail('Google sign-in failed: ${e.description ?? e.code.name}');
      }
    } on _UserError catch (e) {
      _fail(e.message);
    } on FirebaseException catch (e) {
      _fail(switch (e.code) {
        'permission-denied' => 'You don\'t have permission to do that',
        'unavailable' => 'No connection. Try again when you are online.',
        _ => e.message ?? e.code,
      });
    } catch (e) {
      _fail('$e');
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  void _fail(String msg) {
    error = msg;
    notifyListeners();
  }

  void clearError() {
    error = null;
    notifyListeners();
  }

  @override
  void dispose() {
    if (enabled) WidgetsBinding.instance.removeObserver(this);
    _authSub?.cancel();
    _userSub?.cancel();
    _stopAccess();
    _stopSync();
    super.dispose();
  }
}

class _UserError implements Exception {
  final String message;
  const _UserError(this.message);
}

/// A copy of this phone's data, taken before a club replaces it on screen.
class _Snapshot {
  final List<Player> players;
  final List<Team> teams;
  final List<CricketMatch> history;
  final CricketMatch? current;
  _Snapshot(this.players, this.teams, this.history, this.current);

  factory _Snapshot.of(AppState s) => _Snapshot(
    List.of(s.players),
    List.of(s.teams),
    List.of(s.history),
    s.currentMatch,
  );
}
