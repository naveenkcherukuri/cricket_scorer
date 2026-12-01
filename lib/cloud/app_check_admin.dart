import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// One phone allowed through App Check: its debug token as registered in
/// the Firebase project (the code itself is never sent back by Google).
class ApprovedPhone {
  /// Resource name, used to remove it.
  final String name;
  final String label;
  final DateTime? updated;
  const ApprovedPhone(this.name, this.label, this.updated);
}

/// What went wrong talking to App Check, in words for the screen.
class AppCheckAdminError implements Exception {
  final String message;
  const AppCheckAdminError(this.message);
  @override
  String toString() => message;
}

typedef HttpSend = Future<({int status, String body})> Function(
  String method,
  Uri url,
  Map<String, String> headers,
  String? body,
);

/// Approves phones for App Check from inside the app, as the project owner:
/// adds, lists and removes debug tokens through the App Check API, with the
/// owner's own Google access token. Google itself refuses anyone who isn't
/// allowed to manage the project.
class AppCheckAdmin {
  AppCheckAdmin({
    required this.appId,
    required this.projectNumber,
    required this.projectId,
    required this.accessToken,
    HttpSend? send,
  }) : _send = send ?? _httpSend;

  /// Firebase app id, e.g. "1:1234:android:abcd".
  final String appId;
  final String projectNumber;
  final String projectId;

  /// A fresh access token for the scope [scope]; [retry] asks for a new
  /// one after the old one was rejected.
  final Future<String> Function({bool retry}) accessToken;
  final HttpSend _send;

  static const scope = 'https://www.googleapis.com/auth/firebase';

  static final _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    caseSensitive: false,
  );

  /// Whether [code] looks like a phone's verification code.
  static bool validCode(String code) => _uuid.hasMatch(code.trim());

  Uri get _tokens => Uri.parse(
    'https://firebaseappcheck.googleapis.com/v1/projects/$projectNumber/'
    'apps/$appId/debugTokens',
  );

  Future<List<ApprovedPhone>> list() async {
    final out = <ApprovedPhone>[];
    String? page;
    do {
      final url = page == null
          ? _tokens
          : _tokens.replace(queryParameters: {'pageToken': page});
      final j = await _call('GET', url);
      for (final t in (j['debugTokens'] as List?) ?? const []) {
        if (t is! Map) continue;
        out.add(
          ApprovedPhone(
            '${t['name']}',
            '${t['displayName'] ?? 'Phone'}',
            DateTime.tryParse('${t['updateTime']}'),
          ),
        );
      }
      page = j['nextPageToken'] as String?;
    } while (page != null && page.isNotEmpty);
    out.sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
    return out;
  }

  Future<void> add(String label, String code) async {
    final c = code.trim().toUpperCase();
    if (!validCode(c)) {
      throw const AppCheckAdminError(
        'That isn\'t a verification code. It looks like '
        '1A2B3C4D-1234-4ABC-89AB-123456789ABC.',
      );
    }
    final name = label.trim().isEmpty ? 'Phone' : label.trim();
    await _call(
      'POST',
      _tokens,
      body: {
        'displayName': name.length > 60 ? name.substring(0, 60) : name,
        'token': c,
      },
    );
  }

  Future<void> remove(ApprovedPhone p) async {
    // Only ever this app's own tokens.
    if (!p.name.startsWith('projects/') || !p.name.contains('/debugTokens/')) {
      throw const AppCheckAdminError('Unknown phone');
    }
    await _call(
      'DELETE',
      Uri.parse('https://firebaseappcheck.googleapis.com/v1/${p.name}'),
    );
  }

  Future<Map<String, dynamic>> _call(
    String method,
    Uri url, {
    Map<String, Object>? body,
  }) async {
    var retried = false;
    while (true) {
      final token = await accessToken(retry: retried);
      final ({int status, String body}) r;
      try {
        r = await _send(
          method,
          url,
          {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
            'x-goog-user-project': projectId,
          },
          body == null ? null : jsonEncode(body),
        ).timeout(const Duration(seconds: 20));
      } on TimeoutException {
        throw const AppCheckAdminError('No connection. Try again.');
      } on SocketException {
        throw const AppCheckAdminError('No connection. Try again.');
      }
      if (r.status == 401 && !retried) {
        retried = true; // expired: get a fresh token once
        continue;
      }
      if (r.status >= 200 && r.status < 300) {
        if (r.body.trim().isEmpty) return {};
        final j = jsonDecode(r.body);
        return j is Map<String, dynamic> ? j : {};
      }
      throw AppCheckAdminError(_explain(r.status, r.body));
    }
  }

  static String _explain(int status, String body) {
    String detail = '';
    try {
      final j = jsonDecode(body);
      if (j is Map && j['error'] is Map) {
        detail = '${(j['error'] as Map)['message'] ?? ''}';
      }
    } catch (_) {}
    final d = detail.toLowerCase();
    if (status == 409 || d.contains('already exists')) {
      return 'That phone is already approved.';
    }
    if (d.contains('has not been used') || d.contains('is disabled')) {
      return 'App Check isn\'t switched on for this project yet. Open App '
          'Check in the Firebase console once, then try again.';
    }
    if (status == 401 || status == 403) {
      return 'Google refused: only the Firebase project\'s owner can approve '
          'phones.';
    }
    if (status == 404) {
      return 'This app isn\'t registered in App Check yet. In the Firebase '
          'console, register it under App Check › Apps first.';
    }
    if (status == 400 && d.contains('limit')) {
      return 'Too many approved phones. Remove one you no longer use.';
    }
    return detail.isNotEmpty
        ? 'App Check: $detail'
        : 'App Check error ($status). Try again.';
  }

  static Future<({int status, String body})> _httpSend(
    String method,
    Uri url,
    Map<String, String> headers,
    String? body,
  ) async {
    final client = HttpClient();
    try {
      final req = await client.openUrl(method, url);
      headers.forEach(req.headers.set);
      if (body != null) req.add(utf8.encode(body));
      final res = await req.close();
      return (
        status: res.statusCode,
        body: await res.transform(utf8.decoder).join(),
      );
    } finally {
      client.close();
    }
  }
}
